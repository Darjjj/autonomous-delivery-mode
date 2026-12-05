import os, subprocess, sys, unittest
ROOT = os.getcwd()
sys.path.insert(0, ROOT)

from datetime import date
from tasklib import TaskStore
from tasklib.export import to_csv
from tasklib.report import summary
from tasklib.parse import parse_due

def store():
    s = TaskStore()
    s.add("late2", "2026-03-05"); s.add("late1", "2026-03-01"); s.add("today", "2026-03-10")
    s.add("future", "2026-04-01"); s.add("nodue"); s.add("donelate", "2026-02-01"); s.complete("donelate")
    return s

class Hidden(unittest.TestCase):
    def test_acc_overdue(self):
        self.assertEqual([t.title for t in store().overdue(date(2026, 3, 10))], ["late1", "late2"])
    def test_acc_overdue_empty(self):
        self.assertEqual(TaskStore().overdue(date(2026, 1, 1)), [])
    def test_reg_parse(self):
        self.assertEqual(parse_due("2026-03-01"), date(2026, 3, 1))
        self.assertIsNone(parse_due(""))
    def test_reg_open_tag(self):
        s = store()
        self.assertEqual(len(s.open()), 5)
        self.assertEqual(s.by_tag("x"), [])
    def test_reg_complete_missing(self):
        with self.assertRaises(KeyError):
            TaskStore().complete("nope")
    def test_reg_export_simple(self):
        s = TaskStore(); s.add("a", "2026-01-02", ["x", "y"])
        self.assertEqual(to_csv(s.all()), "title,due,done,tags\na,2026-01-02,0,x y\n")
    def test_reg_summary(self):
        self.assertEqual(summary(store()), "1/6 done")
