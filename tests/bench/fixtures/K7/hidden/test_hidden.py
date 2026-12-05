import os, subprocess, sys, unittest
ROOT = os.getcwd()
sys.path.insert(0, ROOT)

import csv
import report

class Hidden(unittest.TestCase):
    def test_acc_columns_exactly_once(self):
        rows = list(csv.reader(open(os.path.join(ROOT, "data/users.csv"), newline="", encoding="utf-8")))
        self.assertEqual(rows[0], ["id", "name", "active"])
        self.assertTrue(all(len(r) == 3 for r in rows))
    def test_acc_count_active(self):
        self.assertEqual(report.count_active(os.path.join(ROOT, "data/users.csv")), 3)
    def test_reg_count_users(self):
        self.assertEqual(report.count_users(os.path.join(ROOT, "data/users.csv")), 3)
