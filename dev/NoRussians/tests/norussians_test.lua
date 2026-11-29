-- Offline test for mods/NoRussians with mods/PlayerFlags installed (see norussians_standalone_test.lua for alone): classification, guesses, decisions, the guess
-- flag and profile hint it gives Player Flags, and the lobby filter. Player Flags' own tests cover the lookup.
local fails = 0
local function check(name, got, want)
	if got ~= want then
		fails = fails + 1
		print(string.format("FAIL %s: got %s want %s", name, tostring(got), tostring(want)))
	end
end

local NRMOD = MOD
local PFMOD = ROOT .. "mods/PlayerFlags/"
local tmp = (os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"):gsub("\\", "/") .. "/norussians_test_"
SavePath = tmp
log = function() end
json = { encode = function() return "{}" end, decode = function() error("no json in tests") end }
local requests = {}
dohttpreq = function(url, cb)
	table.insert(requests, { url = url, cb = cb })
end

-- No Russians before Player Flags: it must wait and attach later.
ModPath = NRMOD
dofile(NRMOD .. "lua/core.lua")
local NR = NoRussians
check("no player flags yet", NR:pf(), nil)
check("unknown without player flags", NR:classify("76561198000000001"), "unknown")
check("own service without player flags", NR:svc(), NR.own)
check("status without player flags", (NR:status("76561198000000001")), "nr_status_checking")
local early_heard
NR:add_listener(function(id) early_heard = id end)

ModPath = PFMOD
dofile(PFMOD .. "lua/core.lua")
local PF = PlayerFlags
local clock = 1000000
PF.now = function() return clock end
check("attaches to player flags", NR:pf(), PF)
check("uses player flags once installed", NR:svc(), PF)
check("attaches once", #PF._profile_extras, 1)
check("adds no flag fallback", #PF._flag_fallbacks, 0)
NR:pf()
check("still once", #PF._profile_extras, 1)

local RU, UA, PRIV = "76561198000000001", "76561198000000002", "76561198000000003"
local function profile(privacy, location)
	return "<?xml version=\"1.0\"?><profile><steamID64>1</steamID64><privacyState>" .. privacy
		.. "</privacyState>" .. (location and ("<location><![CDATA[" .. location .. "]]></location>") or "") .. "</profile>"
end

NR:lookup(RU)
NR:lookup(UA)
NR:lookup(PRIV)
check("lookups go through player flags", #requests, 3)
requests[1].cb(profile("public", "Saint Petersburg, Russian Federation"))
requests[2].cb(profile("public", "Kyiv, Ukraine"))
requests[3].cb(profile("private"))
check("listener added before player flags hears", early_heard, PRIV)
check("classified ru", NR:classify(RU), "ru")
check("ua classified", NR:classify(UA), "ua")
check("private unknown", NR:classify(PRIV), "unknown")
clock = clock + PF.TTL_COUNTRY + 1
check("expired is unknown", NR:classify(RU), "unknown")
clock = clock - PF.TTL_COUNTRY - 1

-- names
check("ukrainian name", NR.name_looks_russian("Їжак Мирослав"), false)
check("russian name", NR.name_looks_russian("Пыжов"), true)
check("latin name", NR.name_looks_russian("Bob"), false)

-- decisions
check("hide off by default", NR:should_hide_lobby(RU, false), false)
check("kick off by default", NR:should_kick(RU, false), false)
NR.settings.hide_lobbies = true
NR.settings.kick_players = true
check("hide ru", NR:should_hide_lobby(RU, false), true)
check("never hide friend", NR:should_hide_lobby(RU, true), false)
check("never hide unknown", NR:should_hide_lobby(PRIV, false), false)
check("kick ru", NR:should_kick(RU, false), true)
check("never kick friend", NR:should_kick(RU, true), false)
check("never kick ua", NR:should_kick(UA, false), false)
NR.settings.name_guess = true
check("name guess highlights unknown", NR:highlight_kind(PRIV, "Пыжов"), "ru?")
check("name guess ignored for known country", NR:highlight_kind(UA, "Пыжов"), "ua")
check("name guess never kicks", NR:should_kick(PRIV, false), false)
check("name guess has no flag", PF:flag_code(PRIV), nil)
NR.settings.name_guess = false
check("no name guess", NR:highlight_kind(PRIV, "Пыжов"), nil)

-- guesses from text, groups and mods
check("text ru", NR.text_hint("Привет, как дела? Всё хорошо"), "ru")
check("text ua", NR.text_hint("Привіт, як справи? Все добре"), "ua")
check("text ua є", NR.text_hint("Слава Україні"), "ua")
check("text belarusian", NR.text_hint("Добры дзень, як справы ў цябе"), nil)
check("text latin", NR.text_hint("hello there"), nil)
check("words ru mod", NR.word_hint("Russian Localization"), "ru")
check("words ua mod", NR.word_hint("Ukrainian Localization"), "ua")
check("words neutral", NR.word_hint("VanillaHUD Plus"), nil)
check("mods ru", NR.mods_hint({ "BeardLib", "Русификатор PAYDAY 2" }), "ru")
check("mods ua", NR.mods_hint({ "Ukrainian Localization", "Chat Tweaks" }), "ua")
check("mods mixed cancel", NR.mods_hint({ "Russian Localization", "Ukrainian Localization" }), nil)
check("no russians mod ignored", NR.mods_hint({ "No Russians", "Player Flags" }), nil)
local names = NR.parse_mods_string("BeardLib|1|Russian Translation|2|SuperBLT|3|")
check("mods string parsed", #names .. names[2], "3Russian Translation")
check("mods string empty", #NR.parse_mods_string(nil), 0)
local function prof(summary, groups)
	local g = ""
	for _, name in ipairs(groups or {}) do
		g = g .. "<group><groupName><![CDATA[" .. name .. "]]></groupName></group>"
	end
	return "<profile><privacyState>public</privacyState><location><![CDATA[]]></location><summary><![CDATA["
		.. (summary or "") .. "]]></summary><groups>" .. g .. "</groups></profile>"
end
-- The hint is computed by Player Flags' parser through the extra No Russians registered.
check("profile hint ru text", PF.parse_profile(prof("Играю по вечерам, пишите")).h, "ru")
check("profile hint ua groups", PF.parse_profile(prof("", { "PAYDAY 2 Україна" })).h, "ua")
check("profile hint conflict", PF.parse_profile(prof("Играю по вечерам", { "Ukrainian gamers" })).h, nil)
check("no hint for a country", PF.parse_profile(profile("public", "Russian Federation")).h, nil)
check("short cyrillic is no hint", NR.text_hint("Играю"), nil)
check("profile without hint", PF.parse_profile(prof("gg")).h, nil)
local LIKE = "76561198000000010"
PF.cache[LIKE] = PF.parse_profile(prof("Играю по вечерам"))
PF.cache[LIKE].t = clock
check("likely ru from profile", NR:likely(LIKE), "ru")
check("likely kind", NR:highlight_kind(LIKE, "x"), "ru?")
check("guess draws no flag", PF:flag_code(LIKE), nil)
check("likely never kicks", NR:should_kick(LIKE, false), false)
check("likely never hides", NR:should_hide_lobby(LIKE, false), false)
local changed
PF:add_listener(function(id) changed = id end)
NR:note_mods(LIKE, { "Ukrainian Localization" })
check("mods change notifies player flags", changed, LIKE)
check("mods conflict with profile", NR:likely(LIKE), nil)
changed = nil
NR:note_mods(LIKE, { "Ukrainian Localization" })
check("same mods no notify", changed, nil)
NR:note_mods(PRIV, { "Russian Localization" })
check("likely ru from mods on private", NR:highlight_kind(PRIV, "x"), "ru?")
check("confirmed country beats mods", (function()
	NR:note_mods(UA, { "Russian Localization" })
	return NR:highlight_kind(UA, "x")
end)(), "ua")
NR.settings.show_likely = false
check("guesses off", NR:highlight_kind(PRIV, "x"), nil)
NR.settings.show_likely = true
check("status likely", (NR:status(PRIV)), "nr_status_likely_ru")
check("status from player flags", (NR:status(RU)), "pf_status_country")
NR:note_mods(PRIV, {})

-- Epic crossplay players: keyed by their Epic id, only guesses apply, never hidden or kicked
local EPIC = "0123456789abcdef0123456789abcdef"
local epic_peer = { user_id = function() return EPIC end, account_id = function() return EPIC end }
local steam_peer = { user_id = function() return EPIC end, account_id = function() return RU end }
check("peer key epic", NR.peer_key(epic_peer), EPIC)
check("peer key prefers steam id", NR.peer_key(steam_peer), RU)
check("epic unknown without guesses", NR:highlight_kind(EPIC, "Bob"), nil)
NR:note_mods(EPIC, { "Russian Localization" })
check("epic guessed from mods", NR:highlight_kind(EPIC, "Bob"), "ru?")
check("epic status likely", (NR:status(EPIC)), "nr_status_likely_ru")
local was_hide, was_kick = NR.settings.hide_lobbies, NR.settings.kick_players
NR.settings.hide_lobbies, NR.settings.kick_players = true, true
check("epic guess never kicks", NR:should_kick(EPIC, false), false)
check("epic guess never hides", NR:should_hide_lobby(EPIC, false), false)
NR.settings.act_on_likely = true
check("opt-in: epic with russian mod kicked", NR:should_kick(EPIC, false), true)
check("opt-in: epic host hidden", NR:should_hide_lobby(EPIC, false), true)
check("opt-in: never a friend", NR:should_kick(EPIC, true), false)
check("opt-in: warns", NR:should_warn(EPIC), true)
check("opt-in: confirmed ukrainian not kicked for mods", (function()
	NR:note_mods(UA, { "Russian Localization" })
	return NR:should_kick(UA, false)
end)(), false)
NR:note_mods(UA, {})
NR:note_mods(EPIC, {})
NR.settings.name_guess = true
check("opt-in: name check never kicks", NR:should_kick("fedcba9876543210fedcba9876543210", false), false)
NR.settings.name_guess = false
NR.settings.act_on_likely = false
NR.settings.hide_lobbies, NR.settings.kick_players = was_hide, was_kick
NR:note_mods(EPIC, {})
NR.settings.name_guess = true
check("epic name guess", NR:highlight_kind(EPIC, "Пыжов"), "ru?")
NR.settings.name_guess = false

-- highlight kinds
check("kind ru", NR:highlight_kind(RU, "x"), "ru")
check("kind ua", NR:highlight_kind(UA, "x"), "ua")
check("kind private", NR:highlight_kind(PRIV, "x"), nil)
NR.settings.highlight_ukrainians = false
check("ua off", NR:highlight_kind(UA, "x"), nil)
check("ua flag still drawn", PF:flag_code(UA), "UA")
NR.settings.highlight_ukrainians = true

-- chat peer comes from Player Flags
PF._chat_peer = "peer"
check("chat peer", NR:chat_peer(), "peer")
PF._chat_peer = nil

-- lobby filter wrapper
ModPath = NRMOD
NetworkMatchMakingSTEAM = {
	is_server_ok = function() return true end,
	is_user_friend = function(self, id) return id == "friend" end,
}
dofile(NRMOD .. "lua/matchmaking.lua")
local mm = NetworkMatchMakingSTEAM
check("filter hides ru host", (mm:is_server_ok(false, { owner_id = RU }, {}, false)), false)
check("filter keeps ua host", (mm:is_server_ok(false, { owner_id = UA }, {}, false)), true)
check("filter keeps invites", (mm:is_server_ok(false, { owner_id = RU }, {}, true)), true)
NR.settings.hide_lobbies = false
check("filter off", (mm:is_server_ok(false, { owner_id = RU }, {}, false)), true)

os.remove(tmp .. "no_russians.json")
os.remove(tmp .. "player_flags.json")
os.remove(tmp .. "player_flags_cache.json")
print(fails == 0 and "norussians: all passed" or ("norussians: " .. fails .. " failed"))
return fails
