import os, subprocess, sys, unittest
ROOT = os.getcwd()
sys.path.insert(0, ROOT)

import stats

class Hidden(unittest.TestCase):
    def test_acc_odd(self):
        self.assertEqual(stats.median([3, 1, 2]), 2)
    def test_acc_even(self):
        self.assertEqual(stats.median([4, 1, 3, 2]), 2.5)
    def test_acc_empty(self):
        with self.assertRaises(ValueError):
            stats.median([])
    def test_reg_mean(self):
        self.assertEqual(stats.mean([2, 4]), 3)
