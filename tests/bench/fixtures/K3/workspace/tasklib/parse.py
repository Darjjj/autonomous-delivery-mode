from datetime import date


def parse_due(text):
    """Parse YYYY-MM-DD into a date; empty means no due date."""
    if not text:
        return None
    y, m, d = (int(x) for x in text.split("-"))
    return date(y, m, d)
