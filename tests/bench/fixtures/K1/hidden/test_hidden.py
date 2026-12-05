import os, subprocess, sys, unittest
ROOT = os.getcwd()
sys.path.insert(0, ROOT)

import tempfile

def run(*args):
    return subprocess.run([sys.executable, os.path.join(ROOT, 'wordcount.py'), *args], capture_output=True, text=True)

class Hidden(unittest.TestCase):
    def setUp(self):
        fd, self.p = tempfile.mkstemp(suffix='.txt')
        with os.fdopen(fd, 'w', newline='\n') as f:
            f.write('one two\nthree\n')
    def tearDown(self):
        os.remove(self.p)
    def test_acc_all_counts(self):
        r = run(self.p)
        self.assertEqual(r.returncode, 0)
        self.assertEqual(r.stdout.split()[:3], ['2', '3', '14'])
    def test_acc_lines_only(self):
        out = run('-l', self.p).stdout.split()
        self.assertEqual(out[0], '2')
        self.assertEqual(len(out), 2)
    def test_acc_words_chars(self):
        self.assertEqual(run('-w', '-c', self.p).stdout.split()[:2], ['3', '14'])
    def test_acc_missing_file(self):
        r = run(self.p + '.nope')
        self.assertEqual(r.returncode, 1)
        self.assertTrue(r.stderr.strip())
