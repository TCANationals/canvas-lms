# ContestHub Canvas

This competition fork of [Canvas LMS](https://github.com/instructure/canvas-lms)
by Instructure is licensed under [AGPLv3](LICENSE). It is not a general Canvas
upgrade. Start with an empty database and import contest content, **not** an
old Canvas database. The [retained contract](script/contesthub/contract.json)
and [operations guide](doc/contesthub-operations.md) cover supported behavior,
backup, rollback and security maintenance.

## Continuous integration

PRs run two jobs: AMD64 Rails and frontend tests, and security checks
(static analysis, dependency advisories and secrets introduced by PR commits).
Manual runs check the current tree. On Mondays, a separate workflow checks
lockfiles and both vendor SBOMs for new advisories.

[Dependabot](.github/dependabot.yml) checks Bundler, Yarn, Docker and GitHub
Actions weekly. Minor and patch version updates are grouped by ecosystem.
Refresh affected dependency inventories and archives before merging. GitHub
reads this configuration from the default branch.

## Published images

Publishing a GitHub release runs the tests, builds once per platform and
smoke-tests and scans those images. Only after all gates pass does CI publish the tested
Linux AMD64 and ARM64 images to `ghcr.io/tcanationals/canvas-lms`. A push,
tag alone, pull request, draft release or manual workflow run never publishes.

Use a Docker-compatible release tag such as `v1.0.0`. The multi-platform
image is tagged with that version and `sha-<full-commit>`. Platform images
use `sha-<full-commit>-amd64` and `sha-<full-commit>-arm64`. Only GitHub's
latest stable release updates `latest`; prereleases get version and SHA tags
only. Pin deployments to the digest in the publish job summary.

## Build on Linux

Use a clean Git checkout on AMD64 or ARM64, Docker with current BuildKit,
Git, Bash, Python 3.11+, OpenSSL and GNU utilities. Provision pinned OS and
language images on a connected builder first. See the provisioning step in
[CI](.github/workflows/frontend.yml) for the exact Node, PostgreSQL, Redis and MinIO
image digests. Build the base separately and record its immutable ID:

```sh
docker build -t contesthub-base:local - <build/contesthub-base.Dockerfile
export CONTESTHUB_RUBY_BASE=$(docker image inspect --format '{{.Id}}' contesthub-base:local)
export CONTESTHUB_RELEASE_DIR=$(mktemp -d)
```

Build from committed files, not uncommitted edits. Allow HTTPS to npm,
RubyGems and GitHub for third-party dependency setup. All Instructure gems,
packages and Git forks are in `vendor/contesthub` or the source tree. CI
verifies those archives without a network before dependency setup. The
installers verify third-party downloads against the committed inventory,
then use frozen local Bundler and Yarn installs. Asset compilation has no
network. The base uses official Ruby on Ubuntu LTS, not Passenger.

```sh
# On AppArmor hosts, load the reviewed profile as described below first.
bash script/contesthub/ci
bash script/contesthub/build contesthub:candidate
bash script/contesthub/smoke contesthub:candidate
bash script/contesthub/smoke contesthub:candidate s3
```

The smoke test uses a disposable internal network, PostgreSQL and Redis, no
published ports and no live data. It initializes the database, enqueues work,
starts a worker and Puma, and requests the health endpoint, assets and login.
The `s3` run uses a disposable TLS object store to check signed uploads, size
limits, CORS, private downloads, expiry and copied files after an app restart.
It does not replace the browser and isolated AWS checks in the operations guide.

On a private host, build the test image from the same revision. Stage only the
six original `tca-*-export.imscc` inputs in a private Docker volume readable by
UID 9999. Keep inputs and logs out of CI. The drill restores a synthetic contest
and transfers the exports to a second clean installation with no source access:

```sh
git -c core.autocrlf=false archive HEAD | docker build --build-arg RUBY_BASE=contesthub-base:local \
  -f build/contesthub-test.Dockerfile -t contesthub:private-tests -
bash script/contesthub/private_acceptance contesthub:private-tests "$ARCHIVE_VOLUME"
```
CI compares two uncached builds. Compare runtime dependencies and public file
digests, not layer timestamps. Investigate differences before releasing.

## Refresh dependencies separately

Refresh only in trusted, disposable Linux worktrees. Review dependency and
install-hook changes before downloading. Populate Bundler's compact index
and Git caches, including the other Linux architecture's gem checksums. The
[JS supplier](script/contesthub/js_vendor.py) uses npm plus the checked-in
Git sources. Never add private registry credentials to Git.

```sh
set -euo pipefail
stage=$(mktemp -d)
ruby script/contesthub/ruby_supply.rb refresh-online "$stage/ruby"
ruby script/contesthub/ruby_supply.rb verify "$stage/ruby"
mkdir "$stage/js"
python3 script/contesthub/js_vendor.py refresh | tar -C "$stage/js" -xf -
python3 script/contesthub/js_vendor.py verify "$stage/js"
```

Review origins, platform variants, checksums, notices and SBOM changes
before replacing `vendor/contesthub/{ruby,js}` with the corresponding staged
trees. Commit lockfiles, notices, archives and inventories together.
Missing license records are informational, not a build or release gate.
Verification still checks archive integrity and the notices on file.
From a clean checkout, run `python3 -I script/contesthub/scan source` and
`python3 -I script/contesthub/scan image contesthub:candidate`. Use
`scan source --history` for a manual audit from a full clone, or
`scan dependencies` for the weekly dependency check. Provision
scanner images and advisory data with network access; the actual scan containers
have no network. Treat incomplete coverage as a failed gate.

Keep the source and history scans unfiltered. `script/contesthub/secret-reviews.json`
records review decisions by rationale, whole-file SHA-256 (`dir`) or
immutable commit (`git`), exact scanner path, rule and line numbers, including
repeated hits. A changed file or new commit requires fresh review. Never add
a baseline from scan output, paste matched text into logs, or assume that a
test file or old commit is safe. The owner accepted 59 specific historical
matches in 38 upstream Canvas commits without determining credential validity.
That exception does not cover current files or new commits. Other unverified
findings block release: notify the
credential owner privately, revoke or rotate exposed credentials and investigate
use. Preserve Git history. The production build strips only four expired JWT
examples from a checksum-pinned AWS SDK documentation file before image scanning;
review the upstream comments and checksum again on SDK updates.

## Run a reviewed image

Keep configuration outside the checkout. Mount a protected directory read-only
at `/run/canvas`, readable by the image's `docker` user. Use the `production:`
section of the matching `config/*.yml.example` for each file. Supply:

- `database.yml` (PostgreSQL, dedicated role/database), `redis.yml` (private
  Redis URL), `cache_store.yml` (`cache_store: redis_cache_store`),
  `delayed_jobs.yml` (`canvas_queue` workers) and `domain.yml` (hostname,
  `ssl: true`).
- `security.yml` with distinct random encryption and JWT keys. Preserve these
  separately for restore. Never reuse sample or test values.
- `file_store.yml` with `storage: s3` and restricted `amazon_s3.yml` for private
  storage. Check bucket permissions and CORS before accepting submissions.
  `outgoing_mail.yml` must use the regional SES SMTP endpoint for recovery mail.
  Optional `dynamic_settings.yml` must not contain upstream service credentials.

Use a private Docker network with PostgreSQL and Redis. Set `IMAGE` to the
verified local image ID, `NETWORK` to that network and `CONFIG` to the absolute
configuration directory. Inject first-boot admin credentials from a secret
manager; never pass their values as command-line arguments.

```bash
source script/contesthub/sandbox
check_sandbox "$IMAGE"
app=(docker run --pull=never --network "$NETWORK" "${sandbox[@]}"
     -v "$CONFIG:/run/canvas:ro")
# Empty database only. For a compatible subsequent upgrade use db:migrate.
"${app[@]}" --rm -e CANVAS_LMS_ADMIN_EMAIL -e CANVAS_LMS_ADMIN_PASSWORD \
  -e CANVAS_LMS_ACCOUNT_NAME "$IMAGE" bundle exec rake db:initial_setup
"${app[@]}" -d --name canvas-worker "$IMAGE" bundle exec script/delayed_job run
"${app[@]}" -d --name canvas-web "$IMAGE"
```

Route HTTPS through a trusted reverse proxy to `canvas-web:3000`, replacing
forwarded headers and enforcing the configured host. Serve the matching
`contesthub-<revision>.tar.gz` from the release directory at the same origin's
root so the login/footer source offer works. Keep the archive available to all
users of that revision. Check `/health_check.json`, a real queued job and
login through the proxy. Verify sandboxed document conversion on the target
kernel before enabling judging; never grant the app privileged mode. Stop
intake and drain jobs before `docker stop canvas-web canvas-worker`. Follow
the operations guide before any migration, rollback or restore.

### Document isolation

Use a host allowing unprivileged user namespaces. Docker's default AppArmor
profile denies mounts inside Bubblewrap's private namespace. On hosts with
AppArmor enabled, review [the renderer policy](build/contesthub.apparmor)
and install it on the Docker host before running CI, smoke tests or the app:

```sh
sudo install -m 0644 build/contesthub.apparmor /etc/apparmor.d/contesthub-renderer
sudo apparmor_parser --replace /etc/apparmor.d/contesthub-renderer
```

Use AppArmor 4 or newer. The launch scripts select `contesthub-renderer`
only on AppArmor hosts. A missing profile or failed namespace check stops
startup. Never disable host restrictions or substitute an unconfined profile.
[The supplied seccomp profile](build/contesthub-seccomp.json) is
derived from [Moby seccomp v0.2.3](https://github.com/moby/profiles/blob/seccomp/v0.2.3/seccomp/default.json)
([Apache 2.0](build/moby-profiles.LICENSE), upstream SHA-256
`536529b665dd0972c37bfb569f5d4ac8a53592e7b00752bc39ff063ca9864c74`).
The first three rules permit the combined namespace clone, the user namespace
transition and the mount operations needed to isolate document processing.
The mount rules apply to the process tree; dropping **all** capabilities and
setting `no-new-privileges` are mandatory. Do not add `SYS_ADMIN` or disable
seccomp. Recheck the delta against the engine default on each runtime update.
