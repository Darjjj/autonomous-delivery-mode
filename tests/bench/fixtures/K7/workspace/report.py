import csv


def load(path="data/users.csv"):
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def count_users(path="data/users.csv"):
    return len(load(path))
