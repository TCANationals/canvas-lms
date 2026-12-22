"""Exercise the redacted gate without Docker or secret-bearing reports."""

from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import runpy
import tempfile
import unittest


HERE = Path(__file__).resolve().parent
report_secrets = runpy.run_path(str(HERE / 'scan'))['report_secrets']


class SecretReviews(unittest.TestCase):
    def report(self, mode, source, *findings):
        log = StringIO()
        with redirect_stdout(log):
            blocked = report_secrets(mode, source, findings, 100)
        self.assertNotIn('sensitive-canary', log.getvalue())
        summary = json.loads(log.getvalue().splitlines()[-1])
        self.assertEqual(blocked, bool(summary['secrets']))
        return summary['secrets'], summary['reviewed']

    def test_changed_file_and_extra_occurrence_block(self):
        # Public browser site ID, not a server key. Keep the original bytes
        # out of test output even if a source change requires fresh review.
        path = 'public/500.html'
        finding = dict(File='/input/' + path, StartLine=83, RuleID='generic-api-key',
                       Match='sensitive-canary', Secret='sensitive-canary')
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory).resolve()
            target = source / path
            target.parent.mkdir()
            target.write_bytes((HERE.parents[1] / path).read_bytes())
            self.assertEqual(self.report('dir', source, finding, finding), (1, 1))
            with target.open('ab') as stream:
                stream.write(b'\n')
            self.assertEqual(self.report('dir', source, finding), (1, 0))

    def test_history_requires_exact_commit_path_line_and_rule(self):
        reviews = json.loads((HERE / 'secret-reviews.json').read_bytes())['git']
        revision, path, rule, lines = next(iter(reviews.values()))[0]
        finding = dict(File=path, Commit=revision, StartLine=lines[0], RuleID=rule,
                       Match='sensitive-canary', Secret='sensitive-canary')
        changed = [dict(finding, Commit='0' * 40), dict(finding, File='copy/' + path),
                   dict(finding, StartLine=999999), dict(finding, RuleID='other')]
        self.assertEqual(self.report('git', None, finding, *changed), (4, 1))


if __name__ == '__main__':
    unittest.main()
