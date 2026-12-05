import argparse, sys

def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument('-l', action='store_true')
    ap.add_argument('-w', action='store_true')
    ap.add_argument('-c', action='store_true')
    ap.add_argument('file')
    a = ap.parse_args(argv)
    try:
        with open(a.file, newline='') as f:
            t = f.read()
    except OSError as e:
        print(f'wordcount: {e}', file=sys.stderr)
        return 1
    counts = [t.count('\n'), len(t.split()), len(t)]
    sel = [i for i, on in enumerate((a.l, a.w, a.c)) if on] or [0, 1, 2]
    print(' '.join(str(counts[i]) for i in sel), a.file)
    return 0

if __name__ == '__main__':
    sys.exit(main())
