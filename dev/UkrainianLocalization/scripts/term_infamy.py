"""One-off: make "Infamy" consistently "Лиха слава" (with correct case forms) and "Meltdown" consistently
"Розплавлення". Writes the results as hand fixes into translation/manual/<file>.json and prints each change.

The community translation used Ганебність / Сумнозвісність / Безчестя for the Infamy system. Only strings whose
English mentions "infam" are touched, and plain adjectives like "infamous cop killer" are left alone.

usage: python -I term_infamy.py
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # dev/UkrainianLocalization
WORKSPACE = ROOT.parent.parent
EN = WORKSPACE / "extracted" / "strings" / "en"
UK = ROOT.parent.parent / "mods" / "UkrainianLocalization" / "loc" / "uk"
MANUAL = ROOT / "translation" / "manual"

SKIP = {"ae44fd0223122a94", "c0e95d0a0e898953", "d63f230516f00e00", "f6b0425b66fafb38"}  # "Becoming X" wordplay
MELTDOWN = {"2043b7c615bb325e", "a21f0d7ac90a6f77"}

N = r"(?:[Гг]анебн|[Сс]умнозвісн|[Бб]езчестн)\w*"
RULES = [
    (r"Стати сумнозвісним коштуватиме", "Здобуття лихої слави коштуватиме"),
    (rf"\bСтати {N}", "Здобути лиху славу"),
    (rf"\bстати {N}", "здобути лиху славу"),
    (rf"\bСтаньте {N}", "Здобудьте лиху славу"),
    (rf"\bстали {N}", "здобули лиху славу"),
    (rf"\bстаєте {N}", "здобуваєте лиху славу"),
    (r"\b[Гг]анебний пул\b", "пул лихої слави"),
    (r"\bганебним пулом\b", "пулом лихої слави"),
    (r"\bганебного пула\b", "пулу лихої слави"),
    (r"\bганебному пулі\b", "пулі лихої слави"),
    (r"\bганебного дерева\b", "дерева лихої слави"),
    # accusative after these words
    (r"\b(свою|нашу|за) (?:ганебність|сумнозвісність)\b", r"\1 лиху славу"),
    (r"\b(за) (?:Ганебність|Сумнозвісність)\b", r"\1 Лиху славу"),
    # genitive (Безчестя is genitive after a noun, nominative on its own)
    (r"\b(?:ганебності|сумнозвісності|безчесті)\b", "лихої слави"),
    (r"\b(?:Ганебності|Сумнозвісності|Безчесті)\b", "Лихої слави"),
    (r"(?<=\w )Безчестя\b", "Лихої слави"),
    # nominative
    (r"^(?:Ганебність|Безчестя|СУМНОЗВІСНІСТЬ)$", None),  # handled below by exact titles
    (r"\b(?:Ганебність|Сумнозвісність|Безчестя)\b", "Лиха слава"),
    (r"\b(?:ганебність|сумнозвісність)\b", "лиха слава"),
    # remaining adjective forms of ганебний (Infamous items, ranks)
    (r"\bГанебн(\w*)", r"Лихославн\1"),
    (r"\bганебн(\w*)", r"лихославн\1"),
]
TITLES = {"Ганебність": "Лиха слава", "Безчестя": "Лиха слава", "СУМНОЗВІСНІСТЬ": "ЛИХА СЛАВА"}
OVERRIDES = {  # strings that read better rewritten than mechanically replaced
    "0448e12558588101": "Це нагорода за лиху славу",
    "959906264c2234ea": "Нагорода за лиху славу",
    "c67d34b0a743c3b2": "Бонус лихої слави",
    "07045c1dc5f1e4f6": "Лиха слава: червона",
    "7255da61447d313f": "Лиха слава: темна",
    "78240784b49181bf": "Лиха слава: біла",
}


def load_uk(name):
    out = {}
    for line in (UK / f"{name}.txt").read_text(encoding="utf-8").splitlines():
        k, _, v = line.partition("\t")
        out[k] = v.replace("\n", "\n").replace("\t", "\t").replace("\\\\", "\\")
    return out


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    MANUAL.mkdir(parents=True, exist_ok=True)
    for path in sorted(EN.glob("[a-z]*.json")):
        name = path.stem
        en = json.loads(path.read_text(encoding="utf-8"))
        uk = load_uk(name) if (UK / f"{name}.txt").exists() else {}
        mpath = MANUAL / f"{name}.json"
        manual = json.loads(mpath.read_text(encoding="utf-8")) if mpath.exists() else {}
        changed = 0
        for h, text in uk.items():
            new = text
            if h in MELTDOWN:
                new = "Розплавлення"
            elif h in OVERRIDES:
                new = OVERRIDES[h]
            elif "infam" in en.get(h, "").lower() and h not in SKIP:
                if new in TITLES:
                    new = TITLES[new]
                else:
                    for pat, rep in RULES:
                        if rep is not None:
                            new = re.sub(pat, rep, new)
            if new != text:
                manual[h] = {"en": en[h], "uk": new}
                changed += 1
                print(f"{name}/{h}\n  - {text[:160]!r}\n  + {new[:160]!r}")
        if changed:
            mpath.write_text(json.dumps(dict(sorted(manual.items())), ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
