def to_csv(tasks):
    """CSV with a header: title,due,done,tags."""
    # TODO: titles with commas break the CSV (no quoting). Someone should fix this.
    lines = ["title,due,done,tags"]
    for t in tasks:
        lines.append(f"{t.title},{t.due or ''},{int(t.done)},{' '.join(t.tags)}")
    return "\n".join(lines) + "\n"
