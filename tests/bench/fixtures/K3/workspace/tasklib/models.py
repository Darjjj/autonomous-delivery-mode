from dataclasses import dataclass, field
from datetime import date
from typing import Optional


@dataclass
class Task:
    title: str
    due: Optional[date] = None
    done: bool = False
    tags: list = field(default_factory=list)
