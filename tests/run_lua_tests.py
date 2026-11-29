"""Run every dev/<Mod>/tests/*_test.lua under LuaJIT (pip install lupa). Exit code = number of failed checks.

Each test gets two globals: ROOT (this workspace, with a trailing slash) and MOD (its mod's installable folder,
mods/<Mod>/).

usage: python -I tests/run_lua_tests.py [Mod ...]     # no names = every mod
"""
import sys
from pathlib import Path

from lupa import luajit21

ROOT = Path(__file__).resolve().parent.parent


def slash(path):
    return str(path).replace("\\", "/") + "/"


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    mods = sys.argv[1:] or sorted(p.parent.name for p in (ROOT / "mods").glob("*/mod.txt"))
    failed = 0
    for mod in mods:
        for test in sorted((ROOT / "dev" / mod / "tests").glob("*_test.lua")):
            lua = luajit21.LuaRuntime(unpack_returned_tuples=True)
            lua.globals().ROOT = slash(ROOT)
            lua.globals().MOD = slash(ROOT / "mods" / mod)
            print(f"== {mod}/{test.name}")
            failed += lua.execute(test.read_text(encoding="utf-8")) or 0
    sys.exit(failed)


if __name__ == "__main__":
    main()
