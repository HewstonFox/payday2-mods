"""One-off: make "safe house" consistently "схованка" with agreeing case and gender.

The community text mixed сховище (which also means "vault"), сховок and криївка, and the glossary swap криївка ->
схованка left some masculine agreement behind ("Ваш схованка"). Each fix is a list of exact substring
replacements for one string; results go to translation/manual/<file>.json as hand fixes.

usage: python -I term_safehouse.py
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent  # dev/UkrainianLocalization
WORKSPACE = ROOT.parent.parent
EN = WORKSPACE / "extracted" / "strings" / "en"
UK = ROOT.parent.parent / "mods" / "UkrainianLocalization" / "loc" / "uk"
MANUAL = ROOT / "translation" / "manual"

FIXES = {
    "f55a1c0237676893": [("в Сховку", "у Схованці")],
    "3dcc9ca2cf43d062": [("до безпечного сховища", "до схованки")],
    "5911563605dd1f3b": [("Рейд на безпечне сховище", "Рейд на схованку")],
    "847951e7db33aeb0": [("Рейд на безпечне сховище", "Рейд на схованку")],
    "6d14a0bea7eca708": [("Безпечне сховище - це", "Схованка - це"), ("Безпечне сховище дає", "Схованка дає"),
                         ("у своєму сховищі", "у своєму сховищі"), ("заздрим", "заздрісним")],
    "7165a3a7775751f8": [("в схованка", "у схованку"), ("Розвідайте схованка", "Розвідайте схованку")],
    "a5cf7c0257940414": [("Сховище", "Схованка")],
    "d2dd9b90225d5263": [("Сховище", "Схованка")],
    "b32d4c450c59179c": [("в схованці", "у схованці")],
    "d9453d255e9feaca": [("безпечне сховище", "схованку")],
    "dd12fd3d04292525": [("розгромити безпечне сховище", "розгромити схованку")],
    "e1474dd2707f89c3": [("розгромити безпечне сховище", "розгромити схованку")],
    "fcfcdaa64d974be9": [("у старому, так і в новому Сховищі", "у старій, так і в новій Схованці")],
    "2dfed5c4df67bc83": [("Сховище, яке можна покращити", "Схованка, яку можна покращити")],
    "35ae76cd586d27bc": [("у Сховищі", "у Схованці")],
    "71cbdcac9ebf2fab": [("у Сховищі", "у Схованці")],
    "ecbb3dd39efe1a64": [("у Сховищі", "у Схованці")],
    "ff9532b76c5c4007": [("у Сховищі", "у Схованці")],
    "52241b81693c5f46": [("Захистіть схованка", "Захистіть схованку")],
    "52639201fb155bf0": [("захистіть схованка", "захистіть схованку")],
    "5ca734f39f247e01": [("У Сховку", "У Схованці")],
    "5de93ec5e281f648": [("Ваш схованка піддається", "Ваша схованка піддається")],
    "b20e6f625c5e116d": [("Дохід зі Сховища", "Дохід зі Схованки")],
    "bba30aa1820979c3": [("Покращте своє Сховище.", "Покращте свою Схованку.")],
    "e072dff385a47289": [("поверх Сховища", "поверх Схованки")],
    "ed9f0c158da14103": [("Скинути прокачуваний схованка", "Скинути прокачувану схованку")],
    "3ddc4bb8990e2692": [("схованка міг би", "схованка могла б")],
    "481511ccd81b932a": [("цей схованка", "ця схованка")],
    "49a71655e9908e97": [("на цей проклятий схованка", "на цю кляту схованку")],
    "8771fb86654d8fca": [("Сховище безпечного будинку", "Сховище в схованці")],
    "a856b8c448b67b58": [("твій схованка", "твоя схованка"), ("дай йому деякий час", "дай їй трохи часу"),
                         ("Це не багато", "Тут небагато")],
    "cc033149c7e52afd": [("наскільки він безпечний", "наскільки вона безпечна")],
    "21c8c8862e4e6043": [("не відвідували сховище", "не відвідували схованку")],
    "4dabc9316803b6d7": [("У сховищі", "У схованці")],
    "da03fe9e0308ee11": [("У сховищі", "У схованці")],
    "57a7e5f71eae0664": [("Сховище", "Схованка")],
    "6832ec249b791476": [("до свого сховища", "до своєї схованки")],
    "a2cc398aa735ccd3": [("свій схованка", "свою схованку")],
    "6be5dd0a311ea57a": [("Напад на Схованка", "Напад на схованку")],
    "1ebd6a9d762122ba": [("Рейд на Схованка", "Рейд на схованку")],
    "210d06e5755a385d": [("Рейд на Схованка", "Рейд на схованку")],
    "71185947c90b37a6": [("свій Схованка", "свою Схованку")],
    "844e3e65f6aff27e": [("Це ваш Схованка. Спочатку він виглядає трохи грубо, але ви можете покращити його",
                          "Це ваша Схованка. Спочатку вона виглядає трохи грубо, але ви можете покращити її")],
    "a31ee2f664e0ef9a": [("Захистіть Схованка", "Захистіть схованку")],
    "5ac7f64c46e2dc4f": [("схованка знову безпечний", "схованка знову безпечна")],
    "b674dc826255520f": [("До біса схованка.", "До біса схованку.")],
}


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    where = {}
    for path in EN.glob("[a-z]*.json"):
        for h in json.loads(path.read_text(encoding="utf-8")):
            where[h] = path.stem
    by_file = {}
    for h, reps in FIXES.items():
        by_file.setdefault(where[h], []).append((h, reps))
    for name, items in by_file.items():
        en = json.loads((EN / f"{name}.json").read_text(encoding="utf-8"))
        uk = {}
        for line in (UK / f"{name}.txt").read_text(encoding="utf-8").splitlines():
            k, _, v = line.partition("\t")
            uk[k] = v.replace("\n", "\n").replace("\t", "\t").replace("\\\\", "\\")
        mpath = MANUAL / f"{name}.json"
        manual = json.loads(mpath.read_text(encoding="utf-8")) if mpath.exists() else {}
        for h, reps in items:
            text = uk[h]
            for old, new in reps:
                if old not in text and new not in text:
                    print(f"  NOT FOUND {name}/{h}: {old!r}")
                text = text.replace(old, new)
            manual[h] = {"en": en[h], "uk": text}
            print(f"{name}/{h}: {text[:120]!r}")
        mpath.write_text(json.dumps(dict(sorted(manual.items())), ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
