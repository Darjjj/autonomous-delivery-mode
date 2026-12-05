def summary(store):
    tasks = store.all()
    done = sum(t.done for t in tasks)
    return f"{done}/{len(tasks)} done"
