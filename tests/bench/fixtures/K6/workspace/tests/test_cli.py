import contextlib
import io
import unittest

from pkgtool.cli import main


class Cli(unittest.TestCase):
    def test_greet(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            main(["greet", "ann"])
        self.assertEqual(out.getvalue().strip(), "hello ann")
