DEFAULT_CODES = {"SAVE10": 10, "HALF": 50}


def subtotal(items):
    return round(sum(i["price"] * i["qty"] for i in items), 2)


def apply_discount(total, code, codes):
    if not code:
        return round(total, 2)
    if code not in codes:
        raise ValueError(f"unknown discount code: {code}")
    pct = codes[code]
    return round(total * (1 - pct / 100), 2)


def invoice_total(items, code=None, codes=None):
    """Total of the items after the discount code, if any."""
    codes = DEFAULT_CODES if codes is None else codes
    return apply_discount(subtotal(items), code, codes)
