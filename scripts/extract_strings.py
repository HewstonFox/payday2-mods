"""Dump every English string from PAYDAY 2's .crate archives.

The .strings files store each string ID as its 64-bit Idstring hash, not as text, so the output is
keyed by the hash as 16 lowercase hex digits (the same value the mod compares at runtime).

Output: <out>/<file>.json per strings file (e.g. menu.json, hud.json), {hash_hex: english_text},
plus <out>/_index.json with counts.

usage: python -I extract_strings.py [<game assets dir>] [<out dir>]
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from diesel import DEFAULT_LANGUAGE, Crate, idstring, parse_strings  # noqa: E402

GAME_ASSETS = Path(r"C:\Program Files (x86)\Steam\steamapps\common\PAYDAY 2\assets")
OUT = Path(__file__).resolve().parent.parent / "extracted" / "strings" / "en"

FILES = ["atmospheric_text", "blackmarket", "challenges", "debug", "heist", "hud", "ingame_achievements",
         "menu", "savefile", "subtitles", "system_text", "systemmenu", "vr"]


def main():
    assets = Path(sys.argv[1]) if len(sys.argv) > 1 else GAME_ASSETS
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else OUT
    out.mkdir(parents=True, exist_ok=True)
    ext = idstring("strings")
    names = {idstring("strings/" + f): f for f in FILES}
    found = {}
    for path in sorted(assets.glob("*.crate")):
        if path.name.startswith("movies_"):
            continue
        crate = Crate(path)
        for e in crate.entries:
            if e[0] == ext and e[5] == DEFAULT_LANGUAGE and e[1] in names:
                found[names[e[1]]] = parse_strings(crate.read(e))
    index = {}
    for name in FILES:
        strings = found.get(name)
        if strings is None:
            print(f"warning: strings/{name} not found")
            continue
        data = {f"{h:016x}": t for h, t in sorted(strings.items())}
        (out / f"{name}.json").write_text(json.dumps(data, ensure_ascii=False, indent=0), encoding="utf-8")
        index[name] = len(data)
        print(f"{name:20} {len(data):6}")
    (out / "_index.json").write_text(json.dumps(index, indent=1), encoding="utf-8")
    print(f"total {sum(index.values())} strings -> {out}")


if __name__ == "__main__":
    main()
