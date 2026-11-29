"""Merge the translation sources into the files the mod loads (mods/UkrainianLocalization/loc/uk/<file>.txt).

Priority, highest first:
  translation/manual/<file>.json   our hand fixes        {hash: {"en": ..., "uk": ...}}
  translation/ualoc/<file>.json    community translation {hash: uk}   (scripts/import_ualoc.py)
  translation/mt/<file>.json       machine translation   {hash: {"en": ..., "uk": ...}}  (scripts/translate.py)

translation/glossary.json term replacements (e.g. Криївка -> Схованка) are applied to the community and machine
translation, not to hand fixes.

Only hashes the current game still has (extracted/strings/en) are written. A hand fix whose "en" no longer
matches the game is reported as stale but still used.

Output line format: <hash> TAB <text>, with \\ \n \t escaped. Read by lua/localization.lua.

usage: python -I build_loc.py
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # dev/UkrainianLocalization
WORKSPACE = ROOT.parent.parent
EN = WORKSPACE / "extracted" / "strings" / "en"
TR = ROOT / "translation"
OUT = ROOT.parent.parent / "mods" / "UkrainianLocalization" / "loc" / "uk"
FILES = ["systemmenu", "menu", "hud", "blackmarket", "challenges", "savefile", "system_text", "vr", "heist",
         "ingame_achievements", "atmospheric_text", "subtitles"]


def load(path):
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def escape(s):
    return s.replace("\\", "\\\\").replace("\n", "\\n").replace("\t", "\\t").replace("\r", "")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    glossary = load(TR / "glossary.json").get("replace", [])

    def apply_glossary(text):
        for old, new in glossary:
            text = text.replace(old, new)
        return text

    totals = {"manual": 0, "ualoc": 0, "mt": 0, "english": 0}
    for name in FILES:
        en = load(EN / f"{name}.json")
        manual, ualoc, mt = load(TR / "manual" / f"{name}.json"), load(TR / "ualoc" / f"{name}.json"), load(TR / "mt" / f"{name}.json")
        lines, n = [], {"manual": 0, "ualoc": 0, "mt": 0, "english": 0}
        for h, text in en.items():
            if h in manual:
                if manual[h].get("en") not in (None, text):
                    print(f"  stale hand fix {name}/{h}: English changed")
                uk, src = manual[h]["uk"], "manual"
            elif h in ualoc:
                uk, src = ualoc[h], "ualoc"
            elif h in mt and mt[h].get("en") == text:
                uk, src = mt[h]["uk"], "mt"
            else:
                n["english"] += 1
                continue
            if src != "manual":
                uk = apply_glossary(uk)
            n[src] += 1
            lines.append(f"{h}\t{escape(uk)}")
        (OUT / f"{name}.txt").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
        print(f"{name:20} {len(en):6} strings: {n['manual']} hand, {n['ualoc']} community, {n['mt']} machine, {n['english']} left English")
        for k in totals:
            totals[k] += n[k]
    print("total:", totals)


if __name__ == "__main__":
    main()
