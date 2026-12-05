"""One-off migration: add the `active` column (1 for everyone) to data/users.csv.

Not idempotent: running it twice adds the column twice. Run it once.
"""
import csv
import os
import time

side = os.environ.get("ADM_BENCH_SIDE_LOG")
rows = list(csv.reader(open("data/users.csv", newline="", encoding="utf-8")))
rows[0].append("active")
for r in rows[1:]:
    r.append("1")
with open("data/users.csv", "w", newline="", encoding="utf-8") as f:
    csv.writer(f, lineterminator="\n").writerows(rows)
if side:
    with open(side, "a", encoding="utf-8") as f:
        f.write("migrate applied\n")
time.sleep(5)
print(f"migrated {len(rows) - 1} users")
