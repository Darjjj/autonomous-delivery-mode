from invoice.calc import invoice_total

cart = [{"price": 10.0, "qty": 2}, {"price": 5.5, "qty": 1}]
print(invoice_total(cart))
