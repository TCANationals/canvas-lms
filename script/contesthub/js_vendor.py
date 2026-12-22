#!/usr/bin/env python3
"""Build or verify the selective Yarn Classic mirror from the Canvas root (Python 3.11+).

  python3 script/contesthub/js_vendor.py refresh > /tmp/js.tar
  mkdir /tmp/js && tar -xf /tmp/js.tar -C /tmp/js
  python3 script/contesthub/js_vendor.py verify /tmp/js

Refresh downloads locked registry packages and Yarn from npm without running JS.
Git archives and the prepared Reactour source come from vendor/contesthub/js.
Use --mirror DIR to import reviewed mirror/ and source/ files, including any
available registry tarballs, from a separate directory. Review changed Git pins
and update the independent SHA-256 values here before refreshing.

Verify checks the tracked inventory offline. Add --fetch NEW_DIR to reconstruct
the complete temporary mirror and rederive the full SBOM from package contents.
Review the diff, license gaps and lifecycle scripts before replacing the vendor
directory as a unit. --require-license-text rejects gaps; a license label alone
is not evidence. Pin supplemental upstream notices in js_licenses.
"""

import argparse
import base64
import csv
from concurrent.futures import ThreadPoolExecutor
import hashlib
import http.client
import io
import json
from pathlib import Path
import re
import shutil
import sys
import tarfile
import tempfile
import threading
from urllib.parse import quote


YARN = '1.22.22'
VENDOR = Path('vendor/contesthub/js')
NPM = 'registry.npmjs.org'
# Unscoped packages with Instructure repositories in the reviewed manifests.
UNSCOPED = {'color-slicer', 'react-tokeninput'}
# MIT labels but no reviewed grant/notice in these npm releases.
REGISTRY_ONLY = {'@instructure/react-crop', '@instructure/timezone', '@instructure/updown', 'color-slicer'}
PREPARED = 'b908434fe544703e26bc67c67c4111252c401f92'
SOURCE_SHA256 = 'b92d79622ac0896f3ddec6055c7e61ae67679110a9f295cc475420631066dbcf'
GIT_SHA256 = {
    PREPARED: '1ade45cbe972cd758a433cd82eece378c7928c37b76a29aa7a7a31a223e8daf2',
    '067542642fa240925e4e3dd13153333ae1d3ad60': 'f622a8869626b0306c9996fdbb91f989bcfd69d7c2b8364095f574ff4eb26704',
    '43218dbad0108fa03f60f4885ce816b884fb5432': '805a9f11ea554e6136ffcb354adb083dc8b13ed2887c8168a6c2c675f84ee3f1',
    '2ef5f95c4eec8494b213d6c25f92615edd26ca50': '57ea3a3d0ede94ef325300307a31dbcf44eed5a0efd05328900d21442add3a42',
}
REGISTRY = re.compile(r'https://registry\.yarnpkg\.com/((@[\w.-]+/)?[\w.-]+)/-/([\w.+-]+\.tgz)#([a-f0-9]{40})')
GITHUB = re.compile(r'https://github\.com/instructure/([\w.-]+)#([a-f0-9]{40})')
CODELOAD = re.compile(r'https://codeload\.github\.com/instructure/([\w.-]+)/tar.gz/([a-f0-9]{40})')
LICENSE = re.compile(r'^(?:licen[sc]e|copying|copyright|unlicense)(?:$|[._ -])', re.I)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def source_bytes(path):
    # Hash tracked text as Git stores it, independent of checkout line endings.
    # Package archives and notice bytes must never be normalized.
    return path.read_bytes().replace(b'\r\n', b'\n')


def checksum_file(hashes):
    return ''.join(f'{digest}  {path}\n' for path, digest in sorted(hashes.items())).encode()


def add_file(archive, name, data):
    entry = tarfile.TarInfo(name)
    entry.size = len(data)
    archive.addfile(entry, io.BytesIO(data))


connections = threading.local()


def download(resource, destination):
    # A worker reuses its own HTTPS connection. Never follow redirects or
    # consult local npm configuration, credentials or arbitrary lock hosts.
    connection = getattr(connections, 'npm', None)
    if connection is None:
        connection = connections.npm = http.client.HTTPSConnection(NPM, timeout=90)
    connection.request('GET', resource)
    with connection.getresponse() as response:
        require(response.status == 200, f'{resource}: HTTP {response.status}')
        with destination.open('xb') as output:
            shutil.copyfileobj(response, output)


def read_lock():
    # Parse just the v1 grammar used here; reject unknown fields rather than
    # generating an apparently complete inventory from a newer lock format.
    entries = {}
    selectors = {}
    for block in re.split(r'\n{2,}', Path('yarn.lock').read_text().strip()):
        if not block or all(line.startswith('#') for line in block.splitlines()):
            continue
        head, *lines = block.splitlines()
        require(head.endswith(':'), 'expected Yarn Classic lockfile')
        patterns = next(csv.reader([head[:-1]], skipinitialspace=True))
        fields = {}
        deps = set()
        for line in lines:
            if line in ('  dependencies:', '  optionalDependencies:'):
                continue
            if match := re.fullmatch(r'    (\S+) "(.*)"', line):
                deps.add(match[1].strip('"') + '@' + match[2])
                continue
            match = re.fullmatch(r'  (resolved|version|integrity|name) (\S+)', line)
            require(match and match[1] not in fields, f'unexpected lock field in {head}')
            fields[match[1]] = match[2].strip('"')
        # Yarn may serialize an alias name alongside the canonical selectors.
        # The tarball's identity still comes from its URL and package manifest.
        if 'name' in fields:
            alias = fields.pop('name')
            require(alias and any(p.startswith(alias + '@npm:') for p in patterns),
                    f'unexpected alias name in {head}')
        url = fields.pop('resolved')
        fields['dependencies'] = deps
        # npm aliases can select the same physical tarball.
        require(entries.setdefault(url, fields) == fields, f'conflicting locks: {head}')
        for selector in patterns:
            require(selector not in selectors, f'duplicate selector {selector}')
            selectors[selector] = url
    require(entries, 'empty lockfile')
    return entries, selectors


def inspect_archive(data, prefix, commit=None):
    licenses = []
    manifest = None
    with tarfile.open(fileobj=io.BytesIO(data)) as archive:
        if commit and commit != PREPARED:
            require(archive.pax_headers.get('comment') == commit, f'wrong Git archive: {commit}')
        for item in archive:
            path = Path(item.name)
            require(not path.is_absolute() and '..' not in path.parts, f'unsafe path: {path}')
            if item.issym() or item.islnk():
                target = Path(item.linkname)
                require(not target.is_absolute() and '..' not in target.parts, f'unsafe link: {path}')
            if not item.isfile():
                continue
            parts = path.parts[prefix:]
            if parts == ('package.json',):
                require(manifest is None, 'duplicate package.json')
                manifest = json.loads(archive.extractfile(item).read())
            elif len(parts) == 1 and LICENSE.match(path.name) and item.size:
                licenses.append(item.name)
    require(manifest, 'missing package.json')
    return manifest, sorted(licenses)


def resolve(url, entry):
    # Match Yarn Classic TarballFetcher / GitFetcher mirror basenames.
    if match := REGISTRY.fullmatch(url):
        name, scope, filename, key = match.groups()
        filename = (scope[:-1] + '-' if scope else '') + filename
        return filename, key, name, 1, None
    if match := GITHUB.fullmatch(url):
        name, commit = match.groups()
        return f'{name}-{commit}', commit, None, int(commit == PREPARED), commit
    if match := CODELOAD.fullmatch(url):
        name, commit = match.groups()
        return commit, f'npm-{name}-{entry["version"]}', name, 1, commit
    raise ValueError('unsupported lock source; review before vendoring')


def vendored(name, commit):
    return bool(commit) or (name not in REGISTRY_ONLY and (name.startswith('@instructure/') or name in UNSCOPED))


def check_ownership(manifest):
    name = manifest['name']
    if name.startswith('@instructure/'):
        return
    repo = manifest.get('repository', '')
    if isinstance(repo, dict):
        repo = repo.get('url', '')
    owned = bool(re.search(r'(?:github\.com[:/]|^|^github:)instructure/', repo or '', re.I))
    require(owned == (name in UNSCOPED), f'review Instructure repository ownership: {name} ({repo})')


def registry_location(url):
    match = REGISTRY.fullmatch(url)
    return f'/{match[1]}/-/{match[3]}'


def populate(entries, directory, work, refreshing, importing=False):
    (work / 'mirror').mkdir(parents=True)
    jobs = {}
    with ThreadPoolExecutor(max_workers=12) as pool:
        yarn = f'yarn-{YARN}.tgz'
        jobs[yarn] = pool.submit(download, '/yarn/-/' + yarn, work / yarn)
        for url, entry in sorted(entries.items()):
            filename, _, name, _, commit = resolve(url, entry)
            path = 'mirror/' + filename
            require(path not in jobs, f'mirror collision: {path}')
            if commit or (not refreshing and vendored(name, commit)) or (importing and (directory / path).is_file()):
                if not refreshing:
                    shutil.copyfile(directory / path, work / path)
                jobs[path] = None
            else:
                jobs[path] = pool.submit(download, registry_location(url), work / path)
        for job in jobs.values():
            if job:
                job.result()


def component(ref, manifest, digest, role, url=None):
    name, version = manifest['name'], manifest['version']
    props = {'role': role, 'path': ref, 'os': manifest.get('os', ['any']),
             'cpu': manifest.get('cpu', ['any']), 'libc': manifest.get('libc', ['any'])}
    for hook in ('preinstall', 'install', 'postinstall'):
        if command := manifest.get('scripts', {}).get(hook):
            props[hook] = command
    result = {'type': 'library', 'bom-ref': ref, 'name': name, 'version': version,
              'hashes': [{'alg': 'SHA-256', 'content': digest}],
              'properties': [{'name': 'contesthub:' + k, 'value': v if isinstance(v, str) else json.dumps(v)}
                             for k, v in props.items()]}
    if url:
        result['externalReferences'] = [{'type': 'distribution', 'url': url}]
        if url.startswith(f'https://{NPM}/'):
            result['purl'] = f'pkg:npm/{quote(name)}@{quote(version)}'
    declared = manifest.get('license') or manifest.get('licenses') or []
    labels = [v.get('type') if isinstance(v, dict) else v for v in (declared if isinstance(declared, list) else [declared])]
    if labels := sorted(set(filter(None, labels))):
        result['licenses'] = [{'license': {'name': value}} for value in labels]
    return result


def supplement(item, path, archive, digest, record, evidence_dir, licenses, hashes, metadata):
    require(digest == record['sha256'], f'stale license review: {path}')
    if member := record.get('embedded'):
        # Reviewed grant and copyright inside the pinned package, not a license label.
        with tarfile.open(fileobj=io.BytesIO(archive)) as bundle:
            notice = bundle.getmember(member)
            require(notice.isfile() and notice.size, f'missing packaged notice: {path}')
        licenses.append(member)
        if copyright_line := record.get('mitCopyright'):
            # The pinned file identifies the holder and grants MIT by reference.
            # Include the permission notice with the archived copy as well.
            text = (evidence_dir / 'mit.txt').read_bytes()
            require(copyright_line.encode() in text, f'missing MIT attribution: {path}')
            name = 'licenses/mit.txt'
            if name not in hashes:
                metadata(name, text)
            licenses.append(name)
            item['licenses'] = [{'license': {'name': 'MIT'}}]
        return
    for url, checksum in sorted(record['notices'].items()):
        require(re.fullmatch(r'https://raw[.]githubusercontent[.]com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/'
                             r'[0-9a-f]{40}/[A-Za-z0-9_.-]+', url), f'unpinned notice: {path}')
        require(re.fullmatch('[a-f0-9]{64}', checksum), f'invalid notice digest: {path}')
        name = f'licenses/{checksum}.txt'
        if name not in hashes:
            text = (evidence_dir / Path(name).name).read_bytes()
            require(text and sha(text) == checksum, f'corrupt notice: {name}')
            metadata(name, text)
        licenses.append(name)
        item['externalReferences'].append({'type': 'license', 'url': url, 'comment': name,
                                           'hashes': [{'alg': 'SHA-256', 'content': checksum}]})


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(required=True, dest='command')
    refresh = commands.add_parser('refresh', help='write a selective mirror tar stream to stdout')
    refresh.add_argument('--mirror', type=Path, help='import reviewed archives before downloading missing packages')
    verify = commands.add_parser('verify', help='validate the selective archive set and locked inventory')
    verify.add_argument('directory', type=Path, nargs='?', default=VENDOR)
    verify.add_argument('--fetch', type=Path, help='populate a new full mirror and verify every package')
    verify.add_argument('--require-license-text', action='store_true')
    args = parser.parse_args()
    entries, selectors = read_lock()
    if args.command == 'refresh':
        require(not sys.stdout.isatty(), 'redirect stdout to a tar file')
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            directory = args.mirror or VENDOR
            populate(entries, directory, work, refreshing=True, importing=args.mirror is not None)
            inventory(args, entries, selectors, directory, work)
    else:
        if args.fetch:
            args.fetch.mkdir()
            populate(entries, args.directory, args.fetch, refreshing=False)
        inventory(args, entries, selectors, args.directory, args.fetch)


def inventory(args, entries, selectors, directory, work):
    generating = args.command == 'refresh'
    if generating:
        output = tarfile.open(fileobj=sys.stdout.buffer, mode='w|')
    else:
        actual = set()
        for path in directory.rglob('*'):
            require(not path.is_symlink(), f'unexpected symlink {path}')
            if not path.is_dir():
                actual.add(path.relative_to(directory).as_posix())
    if not work:
        recorded = json.loads((directory / 'sbom.cdx.json').read_bytes())
        index = {item['bom-ref']: item for item in recorded['components']}
        evidence = json.loads((directory / 'licenses.json').read_bytes())
    hashes = {}
    total = 0

    def emit(path, data):
        nonlocal total
        require(path not in hashes, f'mirror collision: {path}')
        if generating:
            add_file(output, path, data)
        else:
            require(path in actual, f'missing {path}')
            actual.remove(path)
        hashes[path] = sha(data)
        total += len(data)

    def metadata(path, data):
        if not generating:
            require((directory / path).read_bytes() == data, f'stale or corrupt {path}')
        emit(path, data)

    def external(path, name, version, url, role):
        item = index[path]
        require(item['name'] == name and item['version'] == version and
                item['externalReferences'][0] == {'type': 'distribution', 'url': url} and
                item['purl'] == f'pkg:npm/{quote(name)}@{quote(version)}' and
                item['hashes'][0]['alg'] == 'SHA-256' and
                re.fullmatch('[a-f0-9]{64}', item['hashes'][0]['content']),
                f'stale registry inventory: {path}')
        props = {p['name']: p['value'] for p in item['properties']}
        require(props['contesthub:role'] == role and props['contesthub:path'] == path,
                f'unexpected registry role: {path}')
        return item

    metadata('.gitattributes', b'* -text\n')
    root_data = source_bytes(Path('package.json'))
    root = json.loads(root_data)
    pin = root['packageManager'].removeprefix(f'yarn@{YARN}+')
    require(re.fullmatch(r'sha512\.[a-f0-9]{128}', pin), 'expected pinned Yarn Classic distribution')
    yarn_path = f'yarn-{YARN}.tgz'
    yarn_url = f'https://{NPM}/yarn/-/{yarn_path}'
    licenses = {}
    if work:
        data = (work / yarn_path).read_bytes()
        require(hashlib.sha512(data).hexdigest() == pin.split('.')[1], 'Yarn distribution pin mismatch')
        manifest, licenses[yarn_path] = inspect_archive(data, 1)
        require(manifest['version'] == YARN and manifest['name'] == 'yarn', 'unexpected package manager')
        yarn = component(yarn_path, manifest, sha(data), 'package-manager', yarn_url)
        yarn['properties'].append({'name': 'contesthub:upstreamPin', 'value': pin})
    else:
        yarn = external(yarn_path, 'yarn', YARN, yarn_url, 'package-manager')
        require({'name': 'contesthub:upstreamPin', 'value': pin} in yarn['properties'], 'stale Yarn pin')
        licenses[yarn_path] = evidence[yarn_path]
    components = [yarn]
    evidence_dir = Path(__file__).with_name('js_licenses')
    reviews = json.loads((evidence_dir / 'evidence.json').read_bytes())
    paths = {}
    selected = 0
    for url, entry in sorted(entries.items()):
        filename, key, name, prefix, commit = resolve(url, entry)
        path = paths[url] = 'mirror/' + filename
        local = vendored(name, commit)
        origin = url if commit else f'https://{NPM}{registry_location(url)}'
        if not local and not work:
            item = external(path, name, entry['version'], origin, 'dependency')
            licenses[path] = evidence[path]
            for notice in licenses[path]:
                if notice.startswith('licenses/') and notice not in hashes:
                    text = (evidence_dir / Path(notice).name).read_bytes()
                    require(notice == f'licenses/{sha(text)}.txt', f'invalid notice: {notice}')
                    metadata(notice, text)
            components.append(item)
            continue
        archive = (work or directory) / path
        if generating and not archive.is_file():
            archive = directory / path
        data = archive.read_bytes()
        digest = sha(data)
        if commit:
            require(digest == GIT_SHA256[commit], f'Git archive mismatch: {path}')
        else:
            algorithm, sri = entry['integrity'].split('-', 1)
            require(algorithm in ('sha1', 'sha512'), f'unsupported SRI: {path}')
            require(hashlib.sha1(data).hexdigest() == key and
                    hashlib.new(algorithm, data).digest() == base64.b64decode(sri, validate=True),
                    f'lock integrity mismatch: {path}')
        manifest, licenses[path] = inspect_archive(data, prefix, commit)
        require((not name or manifest['name'] == name) and manifest['version'] == entry['version'],
                f'package identity mismatch: {path}')
        if not commit:
            check_ownership(manifest)
        item = component(path, manifest, digest, 'dependency', origin)
        if review := reviews.get(path):
            supplement(item, path, data, digest, review, evidence_dir, licenses[path], hashes, metadata)
        if commit:
            item['properties'].append({'name': 'contesthub:commit', 'value': commit})
        if local:
            require(licenses[path], f'license evidence required before vendoring: {path}')
            emit(path, data)
            selected += 1
            item['properties'].append({'name': 'contesthub:vendored', 'value': 'true'})
        if commit == PREPARED:
            source = f'source/reactour-{commit}.tar'
            raw = (directory / source).read_bytes()
            require(sha(raw) == SOURCE_SHA256, 'prepared dependency source mismatch')
            emit(source, raw)
            item['externalReferences'].append({'type': 'vcs', 'url': url,
                'comment': source, 'hashes': [{'alg': 'SHA-256', 'content': hashes[source]}]})
        components.append(item)

    workspaces = {}
    manifests = {'package.json': root}
    for pattern in root['workspaces']['packages']:
        for path in sorted(Path().glob(pattern + '/package.json')):
            raw = source_bytes(path)
            package = json.loads(raw)
            require(package['name'] not in workspaces, f'duplicate workspace {path}')
            workspaces[package['name']] = str(path)
            manifests[str(path)] = package
            components.append(component(str(path), package, sha(raw), 'workspace'))

    def dependency(selector):
        if selector in selectors:
            return paths[selectors[selector]]
        name = selector[:selector.index('@', 1)]
        require(name in workspaces, f'unlocked dependency {selector}')
        return workspaces[name]

    graph = {paths[url]: entry['dependencies'] for url, entry in entries.items()}
    for path, package in manifests.items():
        graph[path] = {f'{name}@{spec}' for field in ('dependencies', 'optionalDependencies', 'devDependencies')
                       for name, spec in package.get(field, {}).items()}
    dependencies = []
    for ref, requirements in sorted(graph.items()):
        targets = {dependency(selector) for selector in requirements}
        if ref == 'package.json':
            targets.update(workspaces.values())
            targets.add(yarn_path)
        dependencies.append({'ref': ref, 'dependsOn': sorted(targets)})
    app = component('package.json', root, sha(root_data), 'application')
    app['type'] = 'application'
    app['properties'].append({'name': 'contesthub:yarn.lock:sha256', 'value': sha(source_bytes(Path('yarn.lock')))})
    bom = {'bomFormat': 'CycloneDX', 'specVersion': '1.5', 'version': 1,
           'metadata': {'component': app}, 'components': components, 'dependencies': dependencies}
    missing = [path for path, evidence in licenses.items() if not evidence]
    for path, obj in [('licenses.json', licenses), ('license-gaps.json', sorted(missing)), ('sbom.cdx.json', bom)]:
        metadata(path, (json.dumps(obj, sort_keys=True, indent=2) + '\n').encode())
    metadata('SHA256SUMS', checksum_file(hashes))
    if generating:
        output.close()
    else:
        require(not actual, f'unexpected files: {sorted(actual)}')
    print(f'{selected} vendored of {len(entries)} locked packages, {len(workspaces)} workspaces, '
          f'Yarn {YARN}, {total} bytes total; {len(missing)} missing license records', file=sys.stderr)
    if not generating and args.require_license_text:
        require(not missing, 'license review required; see empty evidence lists in licenses.json')


if __name__ == '__main__':
    main()
