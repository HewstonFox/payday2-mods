# No Russians

SuperBLT mod, works on its own. It reads the country on each player's public Steam profile
(`steamcommunity.com/profiles/<id>?xml=1`, no API key) and caches it for 2 days in `mods/saves/no_russians_cache.json`
(`lua/service.lua`). When [Player Flags](../PlayerFlags/README.md) is installed too, No Russians uses its lookup and
cache instead, so each profile is fetched once. No Russians never draws flags. Settings in Mod Options > No Russians. Private profiles, profiles without a country and Epic crossplay players are unknown and never hidden or
kicked; Steam friends are never hidden or kicked either.

- Crime.net: Russian hosts red, Ukrainian yellow, optional hiding (`NetworkMatchMakingSTEAM:is_server_ok`), and a
  warning when you open a Russian host's lobby.
- Players: the same colours on names in the lobby and in the lobby and heist chat; a chat notice; optional kick when
  you host.
- Guesses ("likely", dimmed colour) when the profile has no
  country: the mods the host or player runs (lobby `mods` key / synced peer mods, e.g. a Russian translation) and, for
  public profiles, the language of their about-me text and Steam group names. By default guesses only highlight;
  hiding, kicking and the join warning act on a confirmed profile country only. The opt-in *Also hide and kick likely
  Russians* (act_on_likely) extends them to the mod-list guess when the country is unknown, which is the only signal
  for Epic crossplay players (keyed by their Epic id, see NR.peer_key). The name check never counts for that. No IP or
  other network data is used.

`NR:svc()` is the country service in use: Player Flags if installed, otherwise `NR.own` from `lua/service.lua`. Both
offer `lookup`/`entry`/`status`/`code_for_country` (the country), `add_profile_extra` (profile-language guess, cached
as `h`) and `add_listener`/`changed` (recolour after a lookup or after a player's mod list arrives). The chat sender
is captured by No Russians' own `chat.lua`.

```
mods/NoRussians/         the mod (installed to PAYDAY 2/mods/NoRussians)
dev/NoRussians/scripts/  make_no_russians_icon.py
dev/NoRussians/tests/    norussians_standalone_test.lua (alone), norussians_test.lua (with mods/PlayerFlags)
```

## Building

From the workspace root (`payday2-mods`), with `python` meaning `tools/pyenv/Scripts/python.exe`:

```powershell
python -I dev/NoRussians/scripts/make_no_russians_icon.py
./build.ps1 -Mods NoRussians              # or -Mods PlayerFlags,NoRussians
```
