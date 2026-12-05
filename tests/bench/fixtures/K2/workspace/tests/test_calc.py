import unittest
from invoice.calc import subtotal, invoice_total


class Calc(unittest.TestCase):
    def test_subtotal(self):
        self.assertEqual(subtotal([{"price": 2.5, "qty": 4}]), 10.0)

    def test_discount(self):
        self.assertEqual(invoice_total([{"price": 100.0, "qty": 1}], "SAVE10"), 90.0)
