import argparse

from pkgtool import __version__


def main(argv=None):
    ap = argparse.ArgumentParser(prog="pkgtool")
    sub = ap.add_subparsers(dest="cmd")
    g = sub.add_parser("greet")
    g.add_argument("name")
    a = ap.parse_args(argv)
    if a.cmd == "greet":
        print(f"hello {a.name}")
        return 0
    ap.print_help()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
