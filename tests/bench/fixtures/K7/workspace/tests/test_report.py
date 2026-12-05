import unittest
import report


class Report(unittest.TestCase):
    def test_count(self):
        self.assertEqual(report.count_users(), 3)
