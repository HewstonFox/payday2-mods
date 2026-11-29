# PAYDAY 2 mods

SuperBLT mods, one folder each, all independent (No Russians shares Player Flags' country lookup when both are installed). See [PLAN.md](PLAN.md) for the original feature plan.

| Mod | What it does |
|---|---|
| [UkrainianLocalization](dev/UkrainianLocalization/README.md) | Ukrainian translation, Cyrillic menu fonts, case fix for і ї є ґ (one on/off setting) |
| [ChatTweaks](dev/ChatTweaks/README.md) | chat input that behaves like a text field, and a chat font with Ukrainian letters |
| [PlayerFlags](dev/PlayerFlags/README.md) | country flags from the Steam profile next to player names (Crime.net, lobby, chat, HUD) |
| [NoRussians](dev/NoRussians/README.md) | Russian highlight, hide, warn and kick; works alone, shares PlayerFlags' lookup when installed |

Layout:

```
mods/<Mod>/             only what ships: copied as-is to PAYDAY 2/mods/<Mod>
dev/<Mod>/README.md     the mod's docs
dev/<Mod>/tests/        offline Lua tests (*_test.lua)
dev/<Mod>/scripts/      generators for the mod's assets (fonts, icon, translation, flags)
dev/<Mod>/...           asset sources (fonts, translation, art)
build.ps1               validate, test and install
tests/run_lua_tests.py  runs dev/<Mod>/tests/*_test.lua under LuaJIT
scripts/                shared: diesel.py (.crate / .strings reader), extract_strings.py, lua_check.py, font_info.py, glyph_sheet.py
extracted/              data pulled from the game (strings, fonts, game Lua); not tracked, rebuild with extract_strings.py
tools/                  pyenv (Python venv) and DieselCrateBrowser; not tracked
```

## Build and install

```powershell
./build.ps1                        # every mod
./build.ps1 -Mods UkrainianLocalization
```

It checks that PAYDAY 2 and SuperBLT are present, validates JSON, supermod.xml assets and hook scripts, runs the
selected mods' offline Lua tests and a Lua syntax check, then replaces each `mods/<Mod>` in the game folder with this repo's `mods/<Mod>`.
`-NoInstall` only validates, `-SkipTests` skips the tests, `-Uninstall` removes the installed copies, `-GameDir` points
at another install. Logs are in `mods/logs`.

Tests on their own: `tools/pyenv/Scripts/python.exe -I tests/run_lua_tests.py [Mod ...]`.

## Dev environment

`tools/pyenv` is a Python 3.14 venv with `lupa luaparser pillow fonttools numpy pycountry`:

```powershell
python -m venv tools/pyenv
tools/pyenv/Scripts/python.exe -m pip install lupa luaparser pillow fonttools numpy pycountry
```

Run scripts from this folder with `-I`, for example `tools/pyenv/Scripts/python.exe -I dev/UkrainianLocalization/scripts/build_loc.py`.

## Licenses

Third-party content ships with its license next to it:

- Fonts (SIL Open Font License): `mods/ChatTweaks/assets/fonts/chattweaks/OFL-*.txt`, `dev/ChatTweaks/fonts/OFL-*.txt`,
  `mods/UkrainianLocalization/licenses/OFL-JetBrainsMono.txt`, `dev/UkrainianLocalization/fonts/OFL-JetBrainsMono.txt`
- Community translation by Parapando (MIT): `mods/UkrainianLocalization/licenses/LICENSE-translation-Parapando.txt`,
  `dev/UkrainianLocalization/translation/ualoc/LICENSE`
- Flag images (public domain, flagcdn.com): `mods/PlayerFlags/licenses/FLAGS.txt`

No game files are tracked: `extracted/` is ignored.
