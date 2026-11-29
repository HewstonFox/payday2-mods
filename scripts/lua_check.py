"""Syntax-check Lua files with luaparser (pip install luaparser). Exit code 1 on the first error.

usage: python -I lua_check.py <dir or file>...
"""
import sys
from pathlib import Path

from luaparser import ast


def main():
    files = []
    for arg in sys.argv[1:]:
        p = Path(arg)
        files += sorted(p.rglob("*.lua")) if p.is_dir() else [p]
    bad = 0
    for f in files:
        try:
            ast.parse(f.read_text(encoding="utf-8"))
        except Exception as e:  # noqa: BLE001 - report every file
            bad += 1
            print(f"FAIL {f}: {e}")
    print(f"{len(files) - bad}/{len(files)} Lua files parse")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
