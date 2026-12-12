import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / 'ux-capture.sh'


class CaptureArgumentsTests(unittest.TestCase):
    def run_plan(self, *args):
        return subprocess.run([str(SCRIPT), *args], capture_output=True, text=True)

    def test_plan_does_not_create_output_or_require_an_app(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / 'captures'
            result = self.run_plan('--out', str(output), '--app', '/missing/app',
                                   '--dry-run', '--backdrop', 'light,art', 'home', 'devices')
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse(output.exists())
            self.assertIn('home/light', result.stdout)
            self.assertIn('devices/art', result.stdout)
            self.assertIn('scroll: list', result.stdout)
            self.assertIn('held: timer-dial', result.stdout)
            self.assertIn('double-click: timer-dial', result.stdout)
            self.assertIn('outside-edit', result.stdout)
            self.assertNotIn('media/dark', result.stdout)

    def test_rejects_missing_output_unknown_and_duplicate_values(self):
        for args in [[], ['--out', '/tmp/example', 'bad'],
                     ['--out', '/tmp/example', '--backdrop', 'light,bad'],
                     ['--out', '/tmp/example', '--backdrop', 'dark,dark'],
                     ['--out', '/tmp/example', 'home', 'home'],
                     ['--out', '/tmp/example', '--unknown']]:
            with self.subTest(args=args):
                self.assertEqual(self.run_plan('--dry-run', *args).returncode, 2)


if __name__ == '__main__':
    unittest.main()
