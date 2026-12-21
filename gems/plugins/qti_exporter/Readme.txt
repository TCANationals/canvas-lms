Classic quiz and question bank imports use the headless QTI 1.2 to 2.1
converter in vendor/qti_migration_tool. Install python3 and python3-lxml in
the Linux runtime image. No separate converter checkout or PATH setup is needed.

Verify the bundled files from that directory with sha256sum -c SHA256SUMS.
To refresh, review the upstream commit and license in provenance.json, then
extract only the paths in SHA256SUMS from the reviewed revision with git archive.
Regenerate SHA256SUMS and its digest in provenance.json, update the commit and
run the QTI migration and Canvas course-copy quiz specs before release.
