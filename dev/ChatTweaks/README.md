# Chat Tweaks

SuperBLT mod for PAYDAY 2 that makes the chat input behave like a normal text field. No settings: disable the mod to turn it off. Works in the lobby / Crime.net chat and the in-heist chat, including VanillaHUD Plus's chat.

## Features

| | |
|---|---|
| Word jumps | Ctrl+←/→, works on Cyrillic and any Unicode text |
| Selection | Shift+arrows, Ctrl+Shift+arrows, Shift+Home/End, Ctrl+A |
| Clipboard | Ctrl+C, Ctrl+X, Ctrl+V, Shift+Insert, Ctrl+Insert |
| Deleting | Ctrl+Backspace, Ctrl+Delete delete a word |
| Undo | Ctrl+Z, Ctrl+Y / Ctrl+Shift+Z |
| New lines | Shift+Enter. Up/Down move between lines, Home/End go to the line's start/end, Ctrl+Home/End to the message's |
| Mouse | click places the cursor, drag or Shift+click selects, double click selects a word |
| Chat history | drag over messages with the mouse, then Ctrl+C (lobby chat; heist chat has no cursor) |
| Long messages | up to 500 characters; the box grows to 5 lines, then scrolls with a scrollbar |
| Font | JetBrains Mono for chat, with Roboto Condensed and Noto fallbacks: Ukrainian and all Cyrillic, Greek, accented Latin, currencies (₴ €), arrows, math, symbols and ~1,300 one-colour emoji |

AltGr (Ctrl+Alt) is not treated as Ctrl, so layouts that type ґ with AltGr keep working.

## How it works

- `lua/editor.lua` replaces the chat classes' `key_press` / `enter_text` with a Unicode-aware editor (the game's own `InputUtils` stops word detection at the first non-ASCII character). Shared by `lua/chatgui.lua` (ChatGui) and `lua/hudchat.lua` (HUDChat).
- Priority -10 makes it load after VanillaHUD Plus (priority 1), which replaces HUDChat.
- The chat font is its own asset, `fonts/chattweaks/chat` (registered in `supermod.xml`), loaded at runtime and set only on chat text by swapping `tweak_data.menu.pd2_small_font` while chat UI is built. It never overrides the game's fonts, so it can't clash with font mods. If it fails to load, chat keeps the game font.
- Errors inside the key/text callbacks are logged to `mods/logs` as `[Chat Tweaks] ERROR ...` (the game swallows them otherwise).

## Building

The mod itself is `mods/ChatTweaks/` at the workspace root (installed to `PAYDAY 2/mods/ChatTweaks`); paths above are relative to it. From the
workspace root (`payday2-mods`), with `python` meaning `tools/pyenv/Scripts/python.exe`:

```powershell
python -I dev/ChatTweaks/scripts/build_chat_font.py         # rebuild the chat font (source TTFs in dev/ChatTweaks/fonts)
python -I dev/ChatTweaks/scripts/make_chat_tweaks_icon.py   # rebuild mods/ChatTweaks/icon.png
./build.ps1 -Mods ChatTweaks                            # tests, syntax check, install
```

Offline tests: `dev/ChatTweaks/tests/editor_test.lua` (run by the root `tests/run_lua_tests.py`, which `build.ps1` calls).

## Licenses

Fonts in `mods/ChatTweaks/assets/fonts/chattweaks` and their sources in `dev/ChatTweaks/fonts/` are under the SIL Open Font License; the license files sit next to them.
