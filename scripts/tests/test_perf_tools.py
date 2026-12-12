import contextlib
import io
from pathlib import Path
import runpy
import subprocess
import sys
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1] / 'perf'
XML = '''<result><row><time id="t">3000000000</time><duration id="d">40000000</duration><process id="p" fmt="Notchda"/></row><row><time>5000000000</time><duration ref="d"/><process ref="p"/></row></result>'''


class PerfToolsTests(unittest.TestCase):
    def run_tool(self, name, *args):
        output = io.StringIO()
        result = subprocess.CompletedProcess([], 0, stdout=XML, stderr='')
        with patch.object(sys, 'argv', [name, *args]), patch('subprocess.run', return_value=result), contextlib.redirect_stdout(output):
            runpy.run_path(str(ROOT / name), run_name='__main__')
        return output.getvalue()

    def test_ratio_uses_recording_duration_and_resolves_references(self):
        output = self.run_tool('hitch.py', 'sample.trace', '--seconds', '10')
        self.assertIn('hitches=2', output)
        self.assertIn('ratio=8.00ms/s', output)

    def test_no_ratio_is_inferred_from_sparse_events(self):
        self.assertIn('ratio=unavailable', self.run_tool('hitch.py', 'sample.trace'))

    def test_motion_offsets_are_relative_to_trace_start(self):
        output = self.run_tool('motion.py', 'sample.trace', 'sample', '3', '5')
        self.assertIn('3.0s:1/1/max40', output)
        self.assertIn('5.0s:1/1/max40', output)

    def test_stage_filter_accepts_process_name(self):
        output = self.run_tool('stages.py', 'sample.trace', '--process', 'AnotherApp')
        self.assertIn('hitches-updates none', output)
