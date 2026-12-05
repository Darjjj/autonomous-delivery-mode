from .models import Task
from .parse import parse_due


class TaskStore:
    def __init__(self):
        self._tasks = []

    def add(self, title, due=None, tags=None):
        t = Task(title, parse_due(due) if isinstance(due, str) else due, False, list(tags or []))
        self._tasks.append(t)
        return t

    def complete(self, title):
        for t in self._tasks:
            if t.title == title:
                t.done = True
                return t
        raise KeyError(title)

    def all(self):
        return list(self._tasks)

    def open(self):
        return [t for t in self._tasks if not t.done]

    def by_tag(self, tag):
        return [t for t in self._tasks if tag in t.tags]

    def overdue(self, today):
        late = [t for t in self._tasks if not t.done and t.due is not None and t.due < today]
        return sorted(late, key=lambda t: t.due)
