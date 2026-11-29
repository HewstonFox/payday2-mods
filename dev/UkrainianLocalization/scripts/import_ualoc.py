"""Import the community Ukrainian translation by Parapando (MIT, https://github.com/Parapando/Payday-2-UA,
fed from their Crowdin project) as the base of our localization.

Their files are Lua tables keyed by plain string ID (or by hash for IDs nobody has named). We key by the
Idstring hash, like the game's .strings files.

Their text works around fonts that lacked Ukrainian letters: Latin i/I/ï stand in for і/І/ї, э for є and ъ for ґ.
Our patched fonts have the real letters, so they are switched back inside Cyrillic words (and for the
one-letter word "i" between Cyrillic words). Latin words such as "Neo-2" or "$BTN_INTERACT" are untouched.

Output: translation/ualoc/<file>.json  {hash: ukrainian}

usage: python -I import_ualoc.py <path to their "Ukrainian Localization/loc" folder>
"""
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "scripts"))  # shared diesel.py
from diesel import idstring  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "translation" / "ualoc"

LINE = re.compile(r'^\s*\[?"?([A-Za-z0-9_.\-]+)"?\]?\s*=\s*"(.*)",?\s*$')
HEX = re.compile(r"[0-9a-f]{16}")
WORD = re.compile(r"[A-Za-zЀ-ӿïÏ]+")
CYR = re.compile(r"[Ѐ-ӿ]")
IN_WORD = str.maketrans({"i": "і", "I": "І", "ï": "ї", "Ï": "Ї", "э": "є", "Э": "Є", "ъ": "ґ"})
# Latin letters that look like Cyrillic ones, sometimes typed by mistake inside Ukrainian words.
LOOKALIKE = str.maketrans("aeopcxyABEKMHOPCTX", "аеорсхуАВЕКМНОРСТХ")
LUA_ESC = {"n": "\n", "t": "\t", '"': '"', "'": "'", "\\": "\\"}


def lua_unescape(s):
    return re.sub(r"\\(.)", lambda m: LUA_ESC.get(m.group(1), m.group(0)), s)


def normalise(text):
    words = list(WORD.finditer(text))
    out, last = [], 0
    for i, m in enumerate(words):
        w = m.group(0)
        if CYR.search(w):
            w = w.translate(IN_WORD)
            latin = re.findall(r"[A-Za-z]", w)
            if latin and len(latin) < len(w) - len(latin) and all(ch in "aeopcxyABEKMHOPCTX" for ch in latin):
                w = w.translate(LOOKALIKE)
        elif re.fullmatch("[iIïÏ]+", w):  # "i" (and), "ïï" (її) between Cyrillic words
            near = [words[j].group(0) for j in (i - 1, i + 1) if 0 <= j < len(words)]
            if any(CYR.search(n) for n in near):
                w = w.translate(IN_WORD)
        out.append(text[last:m.start()])
        out.append(w)
        last = m.end()
    out.append(text[last:])
    return "".join(out)


def main():
    src = Path(sys.argv[1])
    OUT.mkdir(parents=True, exist_ok=True)
    total = 0
    for f in sorted(src.glob("*.lua")):
        data = {}
        for line in f.read_text(encoding="utf-8").splitlines():
            if line.lstrip().startswith("--"):
                continue  # entries they disabled
            m = LINE.match(line)
            if not m:
                continue
            key, value = m.groups()
            h = key if HEX.fullmatch(key) else f"{idstring(key):016x}"
            data[h] = normalise(lua_unescape(value))
        (OUT / f"{f.stem}.json").write_text(json.dumps(dict(sorted(data.items())), ensure_ascii=False, indent=0),
                                            encoding="utf-8")
        total += len(data)
        print(f"{f.stem:20} {len(data):6}")
    print(f"total {total}")


if __name__ == "__main__":
    main()
