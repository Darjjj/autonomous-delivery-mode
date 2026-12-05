import unittest
from tasklib import TaskStore


class Store(unittest.TestCase):
    def test_add_and_complete(self):
        s = TaskStore()
        s.add("a", "2026-01-02", ["x"])
        s.complete("a")
        self.assertEqual(len(s.open()), 0)

    def test_by_tag(self):
        s = TaskStore()
        s.add("a", tags=["x"])
        s.add("b")
        self.assertEqual([t.title for t in s.by_tag("x")], ["a"])
