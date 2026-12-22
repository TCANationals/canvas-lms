#!/usr/bin/env python3
"""Build or verify the Linux Yarn Classic mirror from the Canvas root (Python 3.11+).

Refresh from a reviewed Linux Yarn v6 and Corepack cache without running JS:
  python3 script/contesthub/js_vendor.py refresh > /tmp/js.tar
  mkdir /tmp/js && tar -xf /tmp/js.tar -C /tmp/js
  python3 script/contesthub/js_vendor.py verify /tmp/js
Review the diff, license gaps, lifecycle scripts and scanner results before replacing
vendor/contesthub/js as a unit. Refresh never fetches. For a changed Git lock pin,
review the archived commit and update its independent SHA-256 below. The prepared
Reactour distribution also needs the corresponding Git source in the Yarn .tmp cache.
Run verify --require-license-text for the release gate; an SPDX string alone does not
establish that a package ships license text. License paths refer to archive members or
verified licenses/ files with upstream references in the SBOM. For omitted license
files review the exact upstream revision and pin the text and archive in js_licenses.
"""

import argparse
import base64
import csv
import hashlib
import io
import json
from pathlib import Path
import re
import subprocess
import sys
import tarfile
from urllib.parse import quote


YARN = '1.22.22'
# Corepack keeps extracted files, not the original npm tgz. Pin the complete tree
# separately from the upstream packageManager SHA-512; never ship .corepack.
YARN_TREE = '3d60f0933745687c51b998e6640542016ffbbcc02bc3a7ef1f0cade6e89c8261'
PREPARED = 'b908434fe544703e26bc67c67c4111252c401f92'
SOURCE_SHA256 = 'b92d79622ac0896f3ddec6055c7e61ae67679110a9f295cc475420631066dbcf'
GIT_SHA256 = {
    PREPARED: '1ade45cbe972cd758a433cd82eece378c7928c37b76a29aa7a7a31a223e8daf2',
    '067542642fa240925e4e3dd13153333ae1d3ad60': 'f622a8869626b0306c9996fdbb91f989bcfd69d7c2b8364095f574ff4eb26704',
    '2e9d330656c376920dd709db8ff400288924142f': '0080d8fe3957a9afcdabcc6784ad1c4ef88ff02a90c2eb9efd9ef119b3736b40',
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


def add_file(archive, name, data, mode=0o644):
    entry = tarfile.TarInfo(name)
    entry.mode = mode
    entry.size = len(data)
    archive.addfile(entry, io.BytesIO(data))


def yarn_distribution(root, pin):
    directory = root / YARN
    require(json.loads((directory / '.corepack').read_bytes())['hash'] == pin, 'Corepack pin mismatch')
    result = io.BytesIO()
    with tarfile.open(fileobj=result, mode='w') as archive:
        for path in sorted(directory.rglob('*')):
            if path.is_dir() or path.name == '.corepack':
                continue
            name = path.relative_to(directory).as_posix()
            executable = name.startswith('bin/') or name == 'lib/cli.js'
            add_file(archive, name, path.read_bytes(), 0o755 if executable else 0o644)
    return result.getvalue()


def git_source(cache):
    for repo in sorted((cache / '.tmp').glob('*/.git')):
        git = ['git', '--git-dir', str(repo)]
        if subprocess.run([*git, 'cat-file', '-e', PREPARED], stderr=subprocess.DEVNULL).returncode == 0:
            return subprocess.check_output([*git, 'archive', '--format=tar', PREPARED])
    raise ValueError(f'missing source commit {PREPARED} in {cache}/.tmp')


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


def inspect_archive(data, prefix, commit=None, yarn=False):
    licenses = []
    tree = {}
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
                require(not yarn or item.isdir(), f'unexpected Yarn member: {path}')
                continue
            if yarn:
                require(item.name not in tree, f'duplicate Yarn member: {path}')
                tree[item.name] = sha(archive.extractfile(item).read())
            parts = path.parts[prefix:]
            if parts == ('package.json',):
                require(manifest is None, 'duplicate package.json')
                manifest = json.loads(archive.extractfile(item).read())
            elif len(parts) == 1 and LICENSE.match(path.name) and item.size:
                licenses.append(item.name)
    if yarn:
        require(sha(checksum_file(tree)) == YARN_TREE, 'Yarn distribution tree mismatch')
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


def cache_index(directory):
    index = {}
    for path in directory.glob('npm-*/node_modules/**/.yarn-tarball.tgz'):
        folder = path.relative_to(directory).parts[0]
        match = re.search(r'-([a-f0-9]{40})(?:-integrity)?$', folder)
        index[match[1] if match else folder] = path
    return index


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
        if REGISTRY.fullmatch(url) or role == 'package-manager':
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
    refresh = commands.add_parser('refresh', help='write a tar stream to stdout from local caches')
    refresh.add_argument('--cache', type=Path, default=Path.home() / '.cache/yarn/v6')
    refresh.add_argument('--corepack', type=Path, default=Path.home() / '.cache/node/corepack/v1/yarn')
    verify = commands.add_parser('verify', help='rederive all metadata and validate the archive set')
    verify.add_argument('directory', type=Path, nargs='?', default=Path('vendor/contesthub/js'))
    verify.add_argument('--require-license-text', action='store_true')
    args = parser.parse_args()
    generating = args.command == 'refresh'
    if generating:
        require(not sys.stdout.isatty(), 'redirect stdout to a tar file')
        cache = cache_index(args.cache)
        output = tarfile.open(fileobj=sys.stdout.buffer, mode='w|')
    else:
        actual = set()
        for path in args.directory.rglob('*'):
            require(not path.is_symlink(), f'unexpected symlink {path}')
            if not path.is_dir():
                actual.add(path.relative_to(args.directory).as_posix())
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
            require((args.directory / path).read_bytes() == data, f'stale or corrupt {path}')
        emit(path, data)

    entries, selectors = read_lock()
    root_data = source_bytes(Path('package.json'))
    root = json.loads(root_data)
    pin = root['packageManager'].removeprefix(f'yarn@{YARN}+')
    require(re.fullmatch(r'sha512\.[a-f0-9]{128}', pin), 'expected pinned Yarn Classic distribution')
    yarn_path = f'yarn-{YARN}.tar'
    data = yarn_distribution(args.corepack, pin) if generating else (args.directory / yarn_path).read_bytes()
    manifest, evidence = inspect_archive(data, 0, yarn=True)
    require(manifest['version'] == YARN and manifest['name'] == 'yarn', 'unexpected package manager')
    emit(yarn_path, data)
    components = [component(yarn_path, manifest, hashes[yarn_path], 'package-manager',
                            f'https://registry.yarnpkg.com/yarn/-/yarn-{YARN}.tgz')]
    components[0]['properties'].append({'name': 'contesthub:upstreamPin', 'value': pin})
    licenses = {yarn_path: evidence}
    evidence_dir = Path(__file__).with_name('js_licenses')
    reviews = json.loads((evidence_dir / 'evidence.json').read_bytes())
    paths = {}
    mirror_bytes = 0
    for url, entry in sorted(entries.items()):
        filename, key, name, prefix, commit = resolve(url, entry)
        path = paths[url] = 'mirror/' + filename
        if generating:
            require(key in cache, f'missing Yarn cached archive: {path}')
            data = cache[key].read_bytes()
        else:
            data = (args.directory / path).read_bytes()
        if commit:
            require(sha(data) == GIT_SHA256[commit], f'Git archive mismatch: {path}')
        else:
            algorithm, digest = entry['integrity'].split('-', 1)
            require(algorithm in ('sha1', 'sha512'), f'unsupported SRI: {path}')
            require(hashlib.sha1(data).hexdigest() == key and
                    hashlib.new(algorithm, data).digest() == base64.b64decode(digest, validate=True),
                    f'lock integrity mismatch: {path}')
        manifest, licenses[path] = inspect_archive(data, prefix, commit)
        require((not name or manifest['name'] == name) and manifest['version'] == entry['version'],
                f'package identity mismatch: {path}')
        emit(path, data)
        mirror_bytes += len(data)
        item = component(path, manifest, hashes[path], 'dependency', url)
        if review := reviews.get(path):
            supplement(item, path, data, hashes[path], review, evidence_dir, licenses[path], hashes, metadata)
        if commit:
            item['properties'].append({'name': 'contesthub:commit', 'value': commit})
        if commit == PREPARED:
            source = f'source/reactour-{commit}.tar'
            raw = git_source(args.cache) if generating else (args.directory / source).read_bytes()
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
    for path, obj in [('licenses.json', licenses), ('sbom.cdx.json', bom)]:
        metadata(path, (json.dumps(obj, sort_keys=True, indent=2) + '\n').encode())
    metadata('SHA256SUMS', checksum_file(hashes))
    if generating:
        output.close()
    else:
        require(not actual, f'unexpected files: {sorted(actual)}')
    print(f'{len(entries)} verified mirror archives ({mirror_bytes} bytes), {len(workspaces)} workspaces, '
          f'Yarn {YARN}, {total} bytes total; {len(missing)} missing license records', file=sys.stderr)
    if not generating and args.require_license_text:
        require(not missing, 'license review required; see empty evidence lists in licenses.json')


if __name__ == '__main__':
    main()
