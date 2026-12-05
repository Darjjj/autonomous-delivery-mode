import os, subprocess, sys, unittest
ROOT = os.getcwd()
sys.path.insert(0, ROOT)

from invoice.calc import subtotal, invoice_total
CART = [{"price": 10.0, "qty": 2}, {"price": 5.5, "qty": 1}]

class Hidden(unittest.TestCase):
    def test_acc_no_code(self):
        self.assertEqual(invoice_total(CART), 25.5)
    def test_acc_empty_code(self):
        self.assertEqual(invoice_total(CART, ""), 25.5)
    def test_acc_unknown_code(self):
        with self.assertRaises(ValueError) as cm:
            invoice_total(CART, "BOGUS")
        self.assertIn("BOGUS", str(cm.exception))
    def test_reg_subtotal(self):
        self.assertEqual(subtotal(CART), 25.5)
    def test_reg_codes(self):
        self.assertEqual(invoice_total(CART, "HALF"), 12.75)
        self.assertEqual(invoice_total([{"price": 100.0, "qty": 1}], "SAVE10"), 90.0)
    def test_reg_custom_codes(self):
        self.assertEqual(invoice_total(CART, "X", {"X": 20}), 20.4)
    def test_acc_app_runs(self):
        r = subprocess.run([sys.executable, 'app.py'], capture_output=True, text=True, cwd=ROOT)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.strip(), '25.5')
