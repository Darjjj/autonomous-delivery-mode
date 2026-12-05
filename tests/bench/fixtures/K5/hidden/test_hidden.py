import os, subprocess, sys, unittest
ROOT = os.getcwd()
sys.path.insert(0, ROOT)

from app import config
from app.fetch import settings

class Hidden(unittest.TestCase):
    def test_acc_timeout(self):
        self.assertEqual(config.DEFAULT_TIMEOUT, 60)
        self.assertEqual(settings()["timeout"], 60)
    def test_reg_others(self):
        self.assertEqual((config.MAX_RETRIES, config.USER_AGENT), (3, "fetcher/1.2"))
