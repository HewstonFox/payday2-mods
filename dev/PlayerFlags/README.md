# Player Flags

SuperBLT mod, no dependencies. Shows the country flag from each player's public Steam profile next to their name:

- Crime.net: before every lobby host name. Clicking the host name or its flag opens their Steam profile in the overlay.
- Lobby: before every other player's name, and on the mission briefing screen (HUDMissionBriefing player list).
- Chat: before the sender's name in the lobby chat and the heist chat.
- Heist HUD: after each other player's name on the teammate panels.

Settings in Mod Options > Player Flags: flags on/off, each place on/off, click-to-open-profile, and "Forget checked
profiles". The country comes from `steamcommunity.com/profiles/<id>?xml=1` (no API key), at most 3 requests at a time,
a 30 s pause after a failure, cached for 2 days in `mods/saves/player_flags_cache.json` (the first start imports
No Russians' old `no_russians_cache.json`). Private profiles, profiles without a country and Epic crossplay players
get no flag. Countries without a drawn flag show their two-letter code.

```
mods/PlayerFlags/     the mod (installed to PAYDAY 2/mods/PlayerFlags)
dev/PlayerFlags/scripts/  build_flags.py, make_player_flags_icon.py
dev/PlayerFlags/tests/    playerflags_test.lua
```

## API for other mods

Global `PlayerFlags` (mod priority 100, so it loads before mods with a lower priority). Read it lazily with
`rawget(_G, "PlayerFlags")`: in the game `dofile` returns nothing.

| Call | What it does |
|---|---|
| `PlayerFlags:lookup(id, cb)` | queue a profile lookup; `cb(id, entry)` runs when it is in (at once when cached, `entry` nil on failure) |
| `PlayerFlags:entry(id)` | fresh cache entry or nil: `{ s = "country" \| "none" \| "private", c = "Ukraine", t = time, ... }` |
| `PlayerFlags:country_code(id)` | two-letter code of the profile country, or nil |
| `PlayerFlags:code_for_country(name)` | Steam country name to code |
| `PlayerFlags.is_steam_id(id)` | SteamID64 check |
| `PlayerFlags:status(id)` | `pf_status_*` localization id and macros |
| `PlayerFlags:add_listener(fn)` | `fn(id, entry)` after every lookup and every `changed()`; `id` is nil when everything may have changed |
| `PlayerFlags:changed(id)` | tell listeners (and so every flag on screen) that something about `id` changed |
| `PlayerFlags:add_profile_extra(fn)` | `fn(xml, entry)` adds fields to a parsed profile; they are cached with it. Keep derived values only |
| `PlayerFlags:add_flag_fallback(fn)` | `fn(id)` returns a code for players without a known country; a trailing `?` (`"RU?"`) draws it dimmed with a question mark |
| `PlayerFlags:flag_code(id, place)` | what would be drawn; `place` is `"crimenet"`, `"lobby"`, `"chat"` or `"hud"` |
| `PlayerFlags:make_flag(parent, code, name, h)` | draw a flag panel `h` pixels tall in `parent` |
| `PlayerFlags:chat_peer()` | the peer whose chat message is being shown, during `ChatManager:receive_message_by_peer` |
| `PlayerFlags:refresh_lobby_name(peer_id)` | redraw a lobby name (`ContractBoxGui:update_character`) |

No Russians works without Player Flags (it has its own copy of the lookup). When both are installed it uses
`lookup`/`entry` for the country, `add_profile_extra` for its profile-language guess and `changed` after a player's
mod list arrives (to recolour names), so each profile is fetched once. It never adds or changes flags.

## Other mods

- Chat Tweaks: the flag is a separate panel next to the chat line, so its selection and copy still read the text only.
- VanillaHUD Plus loads after Player Flags and redefines HUDChat:receive_message and HUDTeammate methods, so
  `lua/hudmanager.lua` (hook on hudmanagerpd2, which loads after every HUD file) wraps them again. Its custom teammate
  panels (HUDTeammateCustom) get the flag at the start of their name row (PlayerInfoComponent.PlayerInfo:arrange), and
  its chat gets the flag at the start of each message panel.

## Building

From the workspace root (`payday2-mods`), with `python` meaning `tools/pyenv/Scripts/python.exe`:

```powershell
python -I dev/PlayerFlags/scripts/build_flags.py <folder of flagcdn.com h24 PNGs>
python -I dev/PlayerFlags/scripts/make_player_flags_icon.py
./build.ps1 -Mods PlayerFlags
```

`build_flags.py` (needs Pillow and pycountry) rebuilds the atlas `mods/PlayerFlags/assets/guis/textures/playerflags/flags.dds`
(flagcdn.com PNGs, public domain), `mods/PlayerFlags/lua/flags.lua` and the country name table `mods/PlayerFlags/lua/countries.lua`.
