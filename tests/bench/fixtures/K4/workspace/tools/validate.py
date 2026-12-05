import json, sys

items = json.load(open("data/items.json", encoding="utf-8"))
lang = json.load(open("lang/en.json", encoding="utf-8"))
ids = [i["id"] for i in items]
errors = []
if ids != sorted(ids):
    errors.append("items not sorted by id")
if len(ids) != len(set(ids)):
    errors.append("duplicate ids")
for i in items:
    if f"item.{i['id']}.name" not in lang:
        errors.append(f"missing name for {i['id']}")
    if i.get("icon") != f"icons/{i['id']}.png":
        errors.append(f"bad icon path for {i['id']}")
print("\n".join(errors) or "ok")
sys.exit(1 if errors else 0)
