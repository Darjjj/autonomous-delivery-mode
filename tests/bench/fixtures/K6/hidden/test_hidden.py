import os, subprocess, sys, unittest
ROOT = os.getcwd()
sys.path.insert(0, ROOT)

def cli(*a):
    return subprocess.run([sys.executable, "-m", "pkgtool.cli", *a], cwd=ROOT, capture_output=True, text=True)

class Hidden(unittest.TestCase):
    def test_acc_version_flag(self):
        r = cli("--version")
        self.assertEqual(r.returncode, 0)
        self.assertIn("0.3.0", r.stdout + r.stderr)
    def test_acc_version_value(self):
        import pkgtool
        self.assertEqual(pkgtool.__version__, "0.3.0")
    def test_reg_greet(self):
        self.assertEqual(cli("greet", "bo").stdout.strip(), "hello bo")
