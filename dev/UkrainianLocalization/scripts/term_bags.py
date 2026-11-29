"""One-off: consistent names for deployable bags and the Dead Drop planning asset.

  Ammo Bag   -> «Сумка з боєприпасами» (was also Аптечка, ящик/мішок з боєприпасами, "патрон")
  Doctor Bag -> «Медична сумка»        (was also Аптечка, Лікарська сумка)
  Dead Drop  -> «Тайник»               (was the calque «Мертва крапля»)

FULL replaces the whole string, SUB applies exact substring replacements. Results go to
translation/manual/<file>.json as hand fixes.

usage: python -I term_bags.py
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # dev/UkrainianLocalization
WORKSPACE = ROOT.parent.parent
EN = WORKSPACE / "extracted" / "strings" / "en"
UK = ROOT.parent.parent / "mods" / "UkrainianLocalization" / "loc" / "uk"
MANUAL = ROOT / "translation" / "manual"

FULL = {
    # Dead Drop planning assets
    "a85ded7acbcc2bdb": "Тайник",
    "1a967452b7c80944": "Придбайте тайник із сумкою з боєприпасами",
    "f35aa31e3c96b2f2": "Придбайте тайник із сумкою з боєприпасами",
    "bb8ed8c87666cc49": "Придбайте тайник із медичною сумкою",
    "5de331474d77c090": "Придбайте тайник із каністрою терміту",
    "acda6fa29aa9fe65": "Придбайте тайник із каністрою бензину",
    "faba1024093ea6a5": "Придбайте тайник із каністрою бензину",
    "1bd890e75210585d": "Сумка з боєприпасами",
    "3435ee06bd22c4a2": "Інсайдер залишає сумку з боєприпасами в потрібному місці. Нею може користуватися вся команда.",
    # names
    "5f63de7b11c1601e": "Сумка з боєприпасами",
    "4a2261429af994d2": "Медична сумка",
    "51bca7ed3e22d0a0": "Медична сумка",
    "fedae45ec172ae0c": "Медична сумка",
    # tips and challenges
    "457388b108782560": "Виберіть сумку з боєприпасами в інвентарі й натисніть $BTN_USE_ITEM;, щоб розмістити її.",
    "b45b2129e23ac01a": "Виберіть сумку з боєприпасами в інвентарі й натисніть $BTN_USE_ITEM;, щоб розмістити її.",
    "83d11a55dd2c989e": "Хороша команда бере на пограбування і сумки з боєприпасами, і медичні сумки.",
    "f5c3e6efb80a258d": "Розмістіть сумки з боєприпасами: ##deploy_ammobag##.",
    "d69b74baa8e554c3": "Виконайте завдання ''Бруклін 10-10'' з початку, розмістивши 8 сумок з боєприпасами в клітці для боєприпасів, на складності OVERKILL або вище.",
}

SUB = {
    "74e950d8775c76d9": [
        ("Після розміщення його не можна переміщати, але ви і ваша команда можете використовувати його",
         "Після розміщення її не можна переміщати, але ви і ваша команда можете користуватися нею"),
        ("Він може повністю поповнити", "Вона може повністю поповнити"),
        ("він зникне", "вона зникне"),
        ("подивившись на мішок з набоями", "подивившись на сумку"),
    ],
    "4752308ba700bca3": [("##$multibasic;## ящики з боєприпасами замість одного", "##$multibasic;## сумки з боєприпасами замість однієї"),
                         ("Кожен ящик з боєприпасами тепер містить", "Кожна сумка з боєприпасами тепер містить")],
    "6d319351d8764ab2": [("##$multibasic;## ящики з боєприпасами замість одного", "##$multibasic;## сумки з боєприпасами замість однієї"),
                         ("Кожен ящик з боєприпасами містить", "Кожна сумка з боєприпасами містить")],
    "a3941f7cc6a67cc4": [("Ящики з боєприпасами, розміщені вами", "Сумки з боєприпасами, розміщені вами"),
                         ("після взаємодії з ним", "після взаємодії з нею")],
    "c92c87ec580fde92": [("розгорнете ящик з боєприпасами", "розмістите сумку з боєприпасами")],
    "fd1515d00a82672f": [("мішки з боєприпасами", "сумки з боєприпасами")],
}


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    where = {}
    for path in EN.glob("[a-z]*.json"):
        for h in json.loads(path.read_text(encoding="utf-8")):
            where[h] = path.stem
    by_file = {}
    for h in set(FULL) | set(SUB):
        by_file.setdefault(where[h], []).append(h)
    for name, hashes in by_file.items():
        en = json.loads((EN / f"{name}.json").read_text(encoding="utf-8"))
        uk = {}
        for line in (UK / f"{name}.txt").read_text(encoding="utf-8").splitlines():
            k, _, v = line.partition("\t")
            uk[k] = v.replace("\\n", "\n").replace("\\t", "\t").replace("\\\\", "\\")
        mpath = MANUAL / f"{name}.json"
        manual = json.loads(mpath.read_text(encoding="utf-8")) if mpath.exists() else {}
        for h in sorted(hashes):
            text = FULL.get(h, uk.get(h, ""))
            for old, new in SUB.get(h, []):
                if old not in text and new not in text:
                    print(f"  NOT FOUND {name}/{h}: {old!r}")
                text = text.replace(old, new)
            manual[h] = {"en": en[h], "uk": text}
            print(f"{name}/{h}: {text[:110]!r}")
        mpath.write_text(json.dumps(dict(sorted(manual.items())), ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
