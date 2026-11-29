# PD2 Ukrainian: feature plan

Status (2026-11-29): split into three mods, one folder each (see README): Ukrainian Localization (feature 2, done), Chat Tweaks (feature 1) and No Russians (features 3 and 4). The original stub `PD2Ukrainian` is removed.

## 1. Ukrainian letters in chat (іїєґ show as `_`)

**Likely cause: missing glyphs in the font atlas, not a character filter.**
PAYDAY 2 ships Russian, so its bitmap fonts (`fonts/font_*_mf`, a `.font` glyph table plus a `.texture` atlas inside the bundles) contain А–я and Ёё (U+0401, U+0410–U+044F). The Ukrainian-only letters live in other codepoints that Russian never needs:

| Letter | Codepoint | In Russian set? |
|---|---|---|
| Є є | U+0404 / U+0454 | no |
| І і | U+0406 / U+0456 | no |
| Ї ї | U+0407 / U+0457 | no |
| Ґ ґ | U+0490 / U+0491 | no |

Diesel draws a placeholder for any codepoint that has no glyph, which matches the `_` you see. Windows text input and the network layer both carry UTF-8, so the letters most likely arrive intact.

**How we confirm it (already in the stub):** Mod Options > PD2 Ukrainian > *Chat glyph test* prints a line with Ukrainian and Russian letters into the local chat, and *Chat diagnostics* logs the codepoints of every chat line to `mods/logs`. If the log shows `U+0456` while the screen shows `_`, it is the font. If the log already shows `U+005F`, something upstream strips it and we hook the input instead.

**Fix, in two steps:**
1. *Quick win (Lua only, no assets):* substitute look-alike glyphs the font already has. і→i, І→I, ї→ï, Ї→Ï (Latin, present for French/German), є→е and ґ→г as a lossy fallback. Applied on display, and optionally on send so players without the mod read it too. Feasible in a day.
2. *Proper fix:* extract the game fonts once with a bundle tool (DieselBundleViewer), add the 8 glyphs to each atlas (і/І/ї can be copied from existing glyphs, є/Є/ґ/Ґ need drawing), and override the font assets at load time through SuperBLT's asset loader (or BeardLib, which you already have). Medium effort, mostly art work. Every font used by chat, HUD and menus needs it (roughly 6 to 10 files).

Feasibility: **high**.

## 2. Full Ukrainian localization (toggle in settings)

**Status (2026-11-29): done, in its own mod `UkrainianLocalization/` (v1.3.0), checked in game.** See README "Ukrainian localization". The notes below are the original plan.

The game's language list is hardcoded, so we can't add "Ukrainian" to the native language picker cleanly. Instead the mod's toggle loads a `loc/uk.json` that overrides string IDs through `LocalizationManager:add_localized_strings` (the standard approach for translation mods). It depends on feature 1's proper font fix, otherwise translated text is full of `_`.

Work involved: dump all English string IDs from the bundles once (tens of thousands of strings), translate (machine translation as a first pass, then human review of the UI-visible parts), and keep it updated when the game patches. Strings from other mods stay in their own language. A restart is needed after toggling.

Feasibility: **high technically, large in volume.** Suggest starting with menus and HUD, then heists and dialogue subtitles.

## 3. Hide or highlight Russian lobbies (toggle in settings)

The built-in region filter is Steam's distance filter (close / far / worldwide), not a country, and lobby data carries no country field. What we do get is the host's SteamID for each lobby in Crime.net and the server browser.

Options for getting a country, best first:
- **Steam profile country**: the public profile (`steamcommunity.com/profiles/<id>?xml=1`, no API key) has the location the player set. SuperBLT can make HTTP requests, results get cached per SteamID. Gaps: private profiles, unset location, rate limits on big lobby lists.
- **Steam Web API** `GetPlayerSummaries` returns `loccountrycode` for up to 100 IDs per call, but needs a Steam Web API key that each user would have to paste into settings.
- **Heuristic on names**: lobby or host names with Russian-only letters (ы, э, ъ, ё). Cheap, unreliable, at best a "maybe" highlight.

Hide vs highlight: highlighting is safer while the data is incomplete; hiding should only act on a confirmed country. Lookups are async, so a lobby may appear first and be hidden or tinted a moment later.

Feasibility: **medium.** It works for players with a public profile and a country set, not for everyone.

## 4. Auto-kick and highlight Russian players in your lobby (toggles)

Uses the same country lookup as feature 3, per peer as they join (`peer:user_id()` is the SteamID). Highlighting is a tint or tag on the name in the lobby and chat. Auto-kick only works when you host, using the same host kick the vote menu uses. Unknown country never triggers a kick. A short "kicked: profile country RU" line in local chat keeps it visible to you.

Feasibility: **medium**, with the same data limits as feature 3. Expect misses (no country set, VPN) and occasional false positives (country set wrong).

## Suggested order

1. Run the stub, use *Chat glyph test* and send me the log lines, to confirm the font cause.
2. Chat quick win (substitution).
3. Country lookup service with cache, shared by features 3 and 4. Highlight first, then hide/kick.
4. Font atlas fix.
5. Localization, in chunks.

## Open questions

- For the chat quick win: substitute on send as well (vanilla players then see Latin `i`), or only on display?
- For features 3 and 4: is the public-profile lookup acceptable, or would you rather paste a Steam Web API key for more reliable data?
