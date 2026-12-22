# ContestHub Canvas operations

The first installation starts with an empty database. Import approved contest
materials through the course importer, **not** by restoring the original Canvas
installation. A portable `.imscc` is not a backup: it excludes people, work and
grades. These procedures apply to the new fork and its subsequent releases.
They are operating requirements, not evidence that a release passed them.

## Plan the recovery point

The deployment operator owns backups and restores. Before accepting work,
record a recovery time target, maximum tolerable loss, backup frequency and
retention with the contest owner. Schedule consistent backups within that loss
window, before each migration or storage change, and after grading. Alert on a
missed, incomplete or unverifiable backup. Drill before a contest, after changes
to storage, keys or recovery tooling, and at least quarterly. Measure elapsed
time and recovered cut-off against the targets. If downtime for a frozen copy
cannot meet them, arrange and rehearse coordinated database and object recovery
before opening submissions; this script is not continuous replication.

For each cut-off record UTC time, database identity, schema version, PostgreSQL
version, extensions and locale, file backend and namespace, release commit and
image digest, configuration revision, key **version identifiers**, queue state
and the corresponding ContestHub reconciliation point. Store the recovery
record and authenticated hashes independently of the snapshot. Keep encrypted,
access-logged, immutable copies outside the application's write authority.
Never put these materials, exports or logs with personal data in Git or CI.
Expire copies and scratch data according to retention and legal holds.

Keep decryption capability separately under restricted, audited recovery access.
Escrow the matching Canvas `security.yml` values (including `encryption_key`,
`previous_encryption_keys` where used and ordered `jwt_encryption_keys`), other
required secret versions and access to backup and object KMS keys. See the
[configuration shape](../config/security.yml.example); never use sample values.
Test authorized decryption before retiring old keys. Do not ship keys in the
snapshot or image, share recovery privileges with the web/worker roles, or set
`UPDATE_ENCRYPTION_KEY_HASH` to bypass a mismatch. Stop and recover the correct
keys. Treat even a database-only dump as sensitive.

## Back up a matched pair

1. Put ingress in maintenance mode. Pause ContestHub delivery to Canvas, cron
   and new jobs. Drain active requests, migrations, uploads, postbacks and jobs;
   stop web and workers. Fence other writers, including already signed S3 writes
   and lifecycle changes. Confirm no writes in flight and record pending work.
   `CONTESTHUB_QUIESCED=yes` is an operator assertion, not a lock.
2. For local storage, use the frozen attachment root. For S3, prepare the
   verified offline tree below. Maintain the freeze across both captures.
3. Run the [recovery script](../script/contesthub/recovery) as an unprivileged
   operator on a trusted Linux host with Bash, GNU coreutils, find, awk, cmp,
   GNU tar and matching PostgreSQL clients. Use private encrypted scratch space,
   trusted existing parent directories, separate absolute paths and a fresh
   snapshot name. No links, special files or writable shared parents. Configure
   the intended cluster and role via a protected libpq service and a mode-0600
   `PGPASSFILE`; verify server identity and TLS for remote connections. Pass a
   simple database name, not a connection string. Example from the repo root,
   with `PGSERVICE`, `PGPASSFILE`, `DATABASE`, `FILES` and `SNAPSHOT` set:

   ```bash
   CONTESTHUB_QUIESCED=yes bash script/contesthub/recovery backup \
     "$DATABASE" "$FILES" "$SNAPSHOT"
   (cd "$SNAPSHOT" && sha256sum canvas.dump files.tar | cmp - SHA256SUMS &&
     pg_restore --list canvas.dump >/dev/null && tar -tf files.tar >/dev/null)
   ```

4. Require success from both commands. An interrupted directory is not a
   backup; isolate it and retry with a new name. Authenticate the completed
   `SHA256SUMS` and any object inventory in the separate recovery record, then
   verify the stored copy before releasing the freeze. Resume only one set of
   writers. Record the result and next scheduled drill.

The helper covers **one** PostgreSQL database and one plain tree. It does not
copy roles, grants, server configuration, Redis, other shards/databases,
ContestHub state or bucket policy. Inventory those separately; capture any
additional durable stores at the same boundary. Drain or separately preserve
and reconcile durable queues. Never assume caches are authoritative.

### Private S3 files

The helper neither contacts S3 nor interprets object keys. Under the freeze,
use a read-only backup principal to enumerate **all pages** of the private
Canvas namespace. Record exact keys, current version IDs where available,
lengths, SHA-256 of the actual bytes, content headers, metadata and encryption
requirements. Account for deleted keys; do not resurrect older versions.
Read the recorded versions, verify bytes after writing and reconcile counts,
keys and hashes against a second enumeration and Canvas attachment references.
Do not use ETags as content hashes (multipart uploads and encryption matter).
Stop on missing, changed, unreadable or extra objects; investigate rather than
silently excluding them.

Keep a protected inventory mapping each key/version to a unique safe local
filename outside any user-controlled path scheme. Store that inventory **next
to, not in**, the tree of bytes and bind it to the same recovery record. Never
join raw keys to local paths: dot segments, case, Unicode, repeated separators
and file/directory collisions can change or overwrite data. Preserve zero-byte
objects. Do not execute or render the recovered files.

On restore, verify the inventory and every extracted file before uploading to
an empty isolated private namespace. Recreate exact keys and metadata, approved
encryption, private ACL compatibility for signed forms, restricted CORS origins,
TLS, public-access blocks and least-privilege policies. Do not copy old public
grants. Re-list and read back every object; compare keys, lengths and hashes,
record new version IDs and check any version-specific references. Test signed
browser POST and postback, receipt, own-student and assigned-judge downloads,
expiry, anonymous and unrelated-user denial, and restart persistence. Exercise
isolated AWS S3 before rollout for semantics a simulator cannot establish.

## Restore without overwriting

1. Fence ingress, outbound mail, IdP, provisioning and background dispatch.
   Select a trusted immutable pair and authenticate its recovery record **before**
   invoking any archive tool. Local checksums catch damage, not substitution;
   PostgreSQL dumps can execute code. Never restore a user-supplied archive.
2. Select an isolated compatible cluster and matching release/configuration.
   Check capacity for both the database and extracted files. Provision required
   roles and extension support separately; use a temporary recovery role with
   database creation rights, not the application account. Verify `PGSERVICE`
   again. Both the database name and file destination must be new:

   ```bash
   bash script/contesthub/recovery restore "$NEW_DATABASE" "$NEW_FILES" "$SNAPSHOT"
   ```

   The script checks the pair, stages extraction and creates a database from
   `template0`. Restore omits owners and ACLs. Reinstate reviewed ownership and
   least-privilege grants, revoke temporary access and grant the runtime only
   the necessary file access. Database creation and file publication are **not**
   one transaction. On failure keep both targets offline, record what exists,
   and retry with fresh targets; never drop a live database or overlay files.
3. Configure the recovered database and local tree or verified replacement S3
   namespace together. Use fresh isolated cache/session state. Reconcile restored
   credentials, revoked sessions, expired deployments, staff removals and pending
   intents with current ContestHub authority before access. Inspect queued job
   classes and arguments against the target release while workers are stopped;
   quarantine incompatible or already applied work privately, record IDs and
   reasons, and reconcile or migrate it before dispatch. Do not replay stale
   jobs, duplicate provisioning, or conclude courses during recovery.
4. Check schema, decryption, health, logs, template/course and SIS IDs, roster,
   submission and attachment associations, bytes, rubrics, grade totals and
   grader attribution against independent evidence. Check SAML and logout,
   expired sessions, cross-course denial, API adoption and worker progress
   with isolated identities. Record discrepancies and lost writes since the
   cut-off. Obtain owner approval for reconciliation or loss before cutover.
   Switch database, file backend and image as a unit; enable a single set of
   workers, scheduler and delivery, then traffic. Monitor errors, queue age,
   rejected logins, upload receipts and grade saves. Keep old targets fenced.

### Disposable local drill

Use a fresh migrated **test** database without courses or users, isolated Redis,
test-only keys and `test` storage `local` with `path_prefix` pointing to the
actual test tree ([example](../config/file_store.yml.example)). Run Rails in
the test application environment. Share a private, initially absent absolute
`EVIDENCE` file outside both trees and the snapshot. Never run this fixture on
real records. With no other writers:

```bash
RAILS_ENV=test bundle exec rails runner script/contesthub/recovery_check.rb seed "$EVIDENCE"
```

Run the backup and restore commands above using the test database and file
root. Repoint **both** Rails test database and local storage to the new targets;
make the originals inaccessible, keep the evidence and matching test keys,
and start a fresh runner:

```bash
RAILS_ENV=test bundle exec rails runner script/contesthub/recovery_check.rb verify "$EVIDENCE"
```

Require both exits to succeed and retain sanitized results. The fixture checks
IDs, roster, rubric, grade, submission and attachment bytes. It does not test
S3, login, queued work or operational cutover.

## Release and rollback

Before migrating, retain the last known-good immutable image digest for each
architecture, configuration, matching keys and verified recovery point. Rehearse
the migration and rollback on isolated copies. Record whether the prior image
can read **and write** the new schema, file layout and job payloads. Freeze
writers for incompatible changes. Apply reviewed fork migrations once, not a
fresh installation or seed over existing records. Check health, worker progress,
login, upload/download and a graded submission before reopening.

On failed migration, health regression, authorization failure or data mismatch,
stop rollout and fence writers. Preserve current state for investigation. If
compatibility was proven, revert web, workers, scheduler and configuration to
the recorded digest together; do not roll back to a vulnerable version. If
incompatible, restore the matched pre-change pair into new targets as above or
use a reviewed forward repair. Never assume down migrations recover data.
Reconcile intervening submissions and grades with the owner before switching.
Repeat acceptance checks, record the decision and keep failed targets isolated.

## Security maintenance

The release maintainer assigns a named primary and backup for each release.
Use the [private reporting policy](../SECURITY.md). Keep a restricted finding
register and hand off open items when ownership changes.

- **Daily and on alert:** review private reports, exploited-vulnerability feeds,
  GitHub/OSV and vendor advisories against deployed versions and SBOMs. Escalate
  active exploitation, credential exposure, authorization bypass or risk to
  contest work immediately; do not wait for the regular release window.
- **Weekly:** review dependency update proposals, scanner and advisory database
  freshness, failed jobs and upstream [Canvas changes](https://github.com/instructure/canvas-lms).
  Enable Dependabot for package manifests and Actions, and Renovate for the
  image digests shared by build scripts, scanners, smoke tests and CI. Confirm
  each scanner tag in the adjacent comment matches the proposed digest. If
  either service is unavailable, check the corresponding pins manually.
  Record the last reviewed upstream commit, range, relevant fixes and acceptance
  or rejection rationale. Track retained Instructure gems and JS packages even
  when scanners lack identifiers. Review local changes to authorization, file
  handling, SAML, sessions and grade privacy independently of upstream releases.
- **Monthly and before contests:** schedule reviewed patch releases and check
  support windows for Ubuntu/system packages, Ruby, Rails, Bundler, Node, Yarn,
  PostgreSQL, Redis, build tools, container runtime and base images. Assign
  upgrades before end of support. Review app, API token, database and bucket
  privileges, egress, backup alerts and key/certificate expirations.

### Triage and patch intake

1. Acknowledge privately, assign an owner and due date, and record advisory IDs,
   severity, exploitation evidence, affected commits, images/platforms, package
   paths, data at risk and reachable roles. Reproduce only on disposable synthetic
   fixtures. Check transitive, embedded and build-time copies, not just lockfiles.
   Record evidence for false positives and non-applicability, reviewer, expiry
   and recheck trigger. Missing coverage or stale scan data is not a clean scan.
2. Expedite critical/high and exploited issues on a restricted patch branch;
   contain exposure immediately if a fix is unavailable. For other findings
   record remediation, interim controls and a review deadline. Block release on
   unexplained critical/high findings or unresolved exposure; do not silence
   alerts to pass a gate.
3. Review upstream diffs and provenance, backport only applicable fixes without
   reintroducing removed features, or repair locally. Add a regression that
   fails before the fix and passes after. Update sources, lockfiles, vendored
   Instructure archives, hashes, licenses, inventory and image pins together in a
   reviewed change. No automatic deployment or unreviewed upstream merge.
4. On the exact candidate, require clean registry-backed builds on Linux x86-64 and
   ARM64, dependency and vendored-content scans, final image scans, Rails and
   JS/Ruby static analysis, secret scans and retained workflow/authorization
   tests. Check scanner omissions manually against the inventory. Keep untrusted
   PR execution read-only without secrets; perform signing separately on trusted
   inputs. Record tool/database versions, results and reviewed dispositions.
5. Require independent review, recovery evidence and a rollback decision even
   for expedited releases. Bind the immutable tag, commit, build manifest,
   application and image SBOMs, per-platform digests, corresponding source and
   test evidence together. Sign release/provenance where supported and verify
   before promotion. Notify operators privately, confirm deployed digests and
   regression results, then coordinate disclosure with reporters and upstream.

### Semgrep review: Rails callback exceptions

The `script.contesthub.rails-skipped-authentication` warnings in the
`46cde832` review identify skipped **callbacks**, not necessarily anonymous
access. `ApplicationController` normally loads the principal, checks CSRF
and requires both user and pseudonym. Skipping `require_user` does not skip
`AuthenticationMethods#load_user` or an action's permission checks. Session
requests still need CSRF protection on unsafe methods; see
`Canvas::RequestForgeryProtection#verified_request?` for the separate API
path. The release security reviewer must recheck these decisions before each
release and whenever routes, policies, providers or flags change. Compare the
new scan by controller and action, not line number. These are source-review
dispositions, not test results or scanner exclusions.

**Changed access rules.** Exercise both denial and the normal authenticated
workflow; see the corresponding controller specs, `spec/apis/v1` and the
CSRF cases in `spec/integration/application_spec.rb`.

- **ContentExportsApi** now requires authentication for list, show and create,
  including ZIP jobs on public courses. `content_exports_visible_to`, export
  read permission and `ContentExportApiHelper`'s type-specific create check
  remain necessary. **Quizzes::QuizSubmissions** requires authentication and
  CSRF for submission, backup and recording answers; the attempt token is
  not a substitute. **Quizzes::QuizSubmissionEventsApi** also requires login
  and `record_events`. Check logged-out requests even for practice quizzes.
- **UserLists** no longer exempts searches from CSRF; context enrollment or
  membership permissions and the additional SIS check still apply. **Errors**
  accepts pre-login feedback, not arbitrary edits. Browser POSTs require CSRF;
  only the session's last error can be amended, once, and input is restricted
  to report fields. The request cost and honeypot limit abuse; rate-limit
  ingress and treat narrative, role and environment fields as untrusted.
  Listing and viewing reports require site `view_error_reports`.
- **GraphQL** uses the same `anonymous_call?` condition to skip login and
  select the query. Only an in-app anonymous `execute` with the feature
  enabled and an explicitly public operation in the persisted manifest can
  bypass login. The server loads the query file, not client query text.
  Check an allowed name with different text, no session, and a private course.
- **Info** limits the exception to named actions. Database/shard details now
  require site `manage_site_settings`. Keep health, prognosis, readiness and
  deep probes behind an infrastructure allowlist: JSON reveals deployment
  identifiers and dependency status. Manifest, browser config and help links
  support pre-login pages; message redirects use `AssetSignature`. The test
  error route is not mounted in production.
- **Users** accepts signed avatar keys (`User.user_id_from_avatar_key`) for
  image redirects, not raw IDs. Reporting an avatar now requires login and
  `api_show_user` on the target. **Profile** checks private profiles with
  `require_user_for_private_profile`; `show` requires a password session
  before falling back to settings.
- **Pseudonyms** recovery starts by POST, not GET. The API requires login
  and `manage_user_logins`; the browser gives a generic response. Reset
  links use the expiring code issued by `CommunicationChannel#forgot_password!`
  even for multiple logins. The form and update require an eligible local
  login and an unretired email channel belonging to its user. Update checks
  expiry under lock and rotates the code. **CommunicationChannels** looks up
  an unretired non-push channel by nonce and rejects recovery codes for
  registration. Test expired, replayed, wrong-user and managed-login cases.

**Retained exceptions and conditions.** Keep contest courses, syllabi and
profiles private. Check imported templates and copies before publication;
Canvas read policies can intentionally allow public content. Verify anonymous,
expired-session and unrelated-course denial directly, not just via navigation.

- **Accounts** exposes policy/terms and a course redirect. Course and
  manageable account lists derive from the current user's enrollments and
  adminable accounts, not an anonymous account directory. **Courses** checks
  course read rights for settings, locks, preview and course data. Ping is a
  constant response; invitation handling uses pending enrollment state, not
  permission to create enrollments. **EnrollmentsApi** skips `require_context`
  for bulk temporary status, not login: results are restricted to users
  passing `api_show_user`.
- **AssignmentGroups**, **Assignments**, **ContextModuleItemsApi**,
  **ContextModules**, **WikiPages** and **Quizzes::Quizzes** use course,
  assignment, wiki/page or quiz read policies (including syllabus visibility).
  Module progress for others requires grade visibility; page redirects do
  not grant access to the destination. **Folders** checks `read_files` or
  `read_contents`. **Progress** checks context `read` for status and progress
  `cancel` for cancellation. Preserve denial rather than a login redirect
  for JSON clients.
- **Files** and **FilePreviews** support separate file hosts and signed URLs.
  `AttachmentHelper#access_allowed` checks signed access, associated submission
  or attachment policy. Preview checks both read and download. Thumbnail
  redirects and local thumbnail downloads require permission even when the
  legacy UUID is known. For original downloads, treat legacy
  UUIDs as bearer credentials, not expiring signatures. Disable legacy
  verifier access and test imported links before release. Scrub request URLs
  at ingress; verifier diagnostics must not include tokens.
- **Files** local upload POST intentionally omits session CSRF:
  `Attachment.decode_policy` checks the signed policy, expiry, attachment ID
  and pending state. Completion requires ID, UUID and pending file state,
  and S3 completion checks object details. Capture checks `InstFS.enabled?`
  and a service JWT; leave external storage integrations disabled. The CORS
  preflight returns no file. Test invalid, expired, reused and mismatched
  credentials; do not log policies, completion URLs or cookies.
- **Context** renders `object_snippet` only after checking the snippet HMAC;
  configure a separate file host so the host check isolates embedded content.
  **ContentExports** serves only `CC::Schema.for_version` for anonymous XML
  requests, not a course export. **BrandConfigsApi** redirects to public
  theme JSON. **FeatureFlags** permits mobile environment flags, not changes;
  device detection is not authentication. **EquationImages** redirects
  supplied math to the configured renderer; use a controlled endpoint and
  block external rendering rather than relying on the development default.
- **Login**, **Login::Canvas**, **Login::Saml** and **Login::SamlIdpDiscovery**
  must work before a session exists. Login selects a provider, logout landing
  checks flash state and clearing the file session removes access. Canvas
  checks credentials; restrict local login to recovery operators. Discovery
  selects an active configured provider. SAML uses provider metadata and
  `valid_response?`, then exchanges the ContestHub ticket for student access.
  Configure trusted signing certificates, require audience validation and
  test signed login/logout, replay and expiry. Metadata is public.
- The skips in `spec/controllers/application_controller_spec.rb` and
  `spec/controllers/submissions/show_helper_spec.rb` belong to anonymous
  RSpec controllers for HTTP cost and missing-user rendering, not routes
  in the deployed application.

### Incident response

The on-call operator contains the incident and alerts the release maintainer,
contest owner and responsible security/privacy contacts. Record UTC timeline,
affected releases and scope. Restrict access, preserve encrypted read-only
logs, audit trails, object versions and database evidence with custody records.
Do not paste sensitive requests into tickets. Fence affected writes, sessions,
API access and object policies as needed; stopping web alone does not revoke
signed URLs. Rotate exposed credentials and revoke grants while preserving
required historical decryption capability. Assess unauthorized access and
changes to submissions or grades, including restored or queued writes.

Recover from a verified clean point with a patched image, reconcile records,
repeat access and integrity checks and monitor for recurrence. Coordinate
required notifications through the responsible organization. Document impact,
root cause, containment, release digests and follow-up owners; add the regression
and rehearse any changed recovery procedure before closing the incident.
