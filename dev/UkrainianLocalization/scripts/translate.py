"""Machine-translate the English strings that the community translation (translation/ualoc) lacks.

Reads extracted/strings/en/<file>.json, writes translation/mt/<file>.json:
    {hash: {"en": english, "uk": ukrainian}}
Entries whose English text did not change are kept, so re-running after a game patch only
translates new or changed strings. Safe to interrupt: progress is saved after every batch.

Game markup is protected before sending: macros ($NAME; / $NAME), "##" colour markers and line
breaks become {0}, {1}... and are restored afterwards. A result that lost or duplicated a
placeholder is dropped (the game then shows English for that string) and reported.

Uses Google Translate's public web endpoint (no key). Only game text is sent.

usage: python -I translate.py [file ...]     (default: every file except debug, UI first)
"""
import json
import re
import sys
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # dev/UkrainianLocalization
WORKSPACE = ROOT.parent.parent
EN = WORKSPACE / "extracted" / "strings" / "en"
MT = ROOT / "translation" / "mt"
BASE = ROOT / "translation" / "ualoc"  # strings the community translation already covers are skipped
ORDER = ["systemmenu", "menu", "hud", "blackmarket", "challenges", "savefile", "system_text", "vr", "heist",
         "ingame_achievements", "atmospheric_text", "subtitles"]

TOKEN = re.compile(r"\$[A-Za-z_][\w-]*;?|##|\r?\n")
BATCH_CHARS = 3500
WORKERS = 4


def protect(text):
    tokens = []

    def sub(m):
        tokens.append(m.group(0))
        return "{%d}" % (len(tokens) - 1)

    return TOKEN.sub(sub, text), tokens


def restore(text, tokens):
    found = re.findall(r"\{\s*(\d+)\s*\}", text)
    if sorted(int(i) for i in found) != list(range(len(tokens))):
        return None
    return re.sub(r"\{\s*(\d+)\s*\}", lambda m: tokens[int(m.group(1))], text)


def gtx(q, tries=6):
    data = urllib.parse.urlencode({"client": "gtx", "sl": "en", "tl": "uk", "dt": "t", "q": q}).encode()
    req = urllib.request.Request("https://translate.googleapis.com/translate_a/single", data=data,
                                 headers={"User-Agent": "Mozilla/5.0"})
    for attempt in range(tries):
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                j = json.loads(r.read().decode("utf-8"))
            return "".join(seg[0] for seg in j[0] if seg[0])
        except Exception as e:  # rate limit or network: back off
            wait = 2 ** attempt * 3
            print(f"  retry in {wait}s: {e}", flush=True)
            time.sleep(wait)
    raise RuntimeError("translation endpoint keeps failing")


def translate_batch(items):
    """items: [(hash, protected, tokens)] -> {hash: uk or None}"""
    out = {}
    joined = "\n".join(p for _, p, _ in items)
    lines = gtx(joined).split("\n") if items else []
    if len(lines) != len(items):  # alignment lost: fall back to one request per string
        lines = [gtx(p) for _, p, _ in items]
    for (h, p, toks), line in zip(items, lines):
        out[h] = restore(line.strip(), toks)
    return out


def batches(todo):
    cur, size = [], 0
    for item in todo:
        if cur and size + len(item[1]) > BATCH_CHARS:
            yield cur
            cur, size = [], 0
        cur.append(item)
        size += len(item[1]) + 1
    if cur:
        yield cur


def run(name):
    en = json.loads((EN / f"{name}.json").read_text(encoding="utf-8"))
    path = MT / f"{name}.json"
    mt = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
    mt = {h: v for h, v in mt.items() if h in en and v.get("en") == en[h]}
    base_path = BASE / f"{name}.json"
    base = json.loads(base_path.read_text(encoding="utf-8")) if base_path.exists() else {}
    todo = []
    for h, text in en.items():
        if h in mt or h in base:
            continue
        if not re.search(r"[A-Za-z]{2}", text):  # numbers, symbols, empty: nothing to translate
            mt[h] = {"en": text, "uk": text}
            continue
        p, toks = protect(text)
        todo.append((h, p, toks))
    print(f"{name}: {len(en)} strings, {len(todo)} to translate", flush=True)
    failed = 0
    done = 0
    with ThreadPoolExecutor(WORKERS) as pool:
        for res in pool.map(translate_batch, list(batches(todo))):
            for h, uk in res.items():
                if uk is None:
                    failed += 1
                    continue
                mt[h] = {"en": en[h], "uk": uk}
            done += len(res)
            path.write_text(json.dumps(dict(sorted(mt.items())), ensure_ascii=False, indent=1), encoding="utf-8")
            print(f"  {name}: {done}/{len(todo)}", flush=True)
    path.write_text(json.dumps(dict(sorted(mt.items())), ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"{name}: done, {failed} dropped (placeholders lost)", flush=True)


def main():
    MT.mkdir(parents=True, exist_ok=True)
    for name in sys.argv[1:] or ORDER:
        run(name)


if __name__ == "__main__":
    main()
