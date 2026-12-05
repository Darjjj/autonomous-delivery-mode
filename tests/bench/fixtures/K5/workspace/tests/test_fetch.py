import unittest
from app.fetch import settings


class Settings(unittest.TestCase):
    def test_keys(self):
        self.assertEqual(sorted(settings()), ["agent", "retries", "timeout"])
