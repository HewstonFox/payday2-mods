-- Shared state for No Russians. Every hook file dofile()s this; it only initialises once.
-- The country comes from each player's public Steam profile: through the Player Flags mod when it is installed
-- (one lookup and cache for both mods), otherwise through No Russians' own copy in lua/service.lua.
-- No Russians never draws flags.
-- Private profiles and profiles without a country are "unknown" and never hidden or kicked.
if rawget(_G, "NoRussians") then
	return NoRussians
end

NoRussians = {}
local NR = NoRussians

NR.VERSION = "1.0.0"
NR.mod_path = ModPath
NR.settings_file = SavePath .. "no_russians.json"

NR.settings = {
	highlight_lobbies = true,
	hide_lobbies = false,
	highlight_players = true,
	kick_players = false,
	announce_players = true,
	name_guess = false,
	highlight_ukrainians = true,
	warn_on_join = true,
	show_likely = true,
	act_on_likely = false, -- also hide, kick and warn on a Russian translation mod when the country is unknown
}

-- Letters Russian uses and Ukrainian does not (Belarusian shares ы э ё, see text_hint).
NR.russian_only_letters = { "ы", "Ы", "э", "Э", "ъ", "Ъ", "ё", "Ё" }
NR.ukrainian_only_letters = { "ї", "Ї", "є", "Є", "ґ", "Ґ" }
NR.ukrainian_or_belarusian_letters = { "і", "І" }
NR.belarusian_letters = { "ў", "Ў" }

-- Words in mod names and Steam group names. Matched case-insensitively for ASCII, as written for Cyrillic.
-- Lua's lower() only handles ASCII, so Cyrillic words are listed both lower-case and capitalised.
NR.russian_words = { "russian", "rus loc", "rusloc", "русск", "Русск", "русиф", "Русиф", "росси", "Росси", "локализ",
	"Локализ", "перевод", "Перевод" }
NR.ukrainian_words = { "ukrain", "україн", "Україн", "украин", "Украин", "локаліз", "Локаліз", "переклад", "Переклад" }
NR.ignored_mods = { ["no russians"] = true, ["player flags"] = true }

NR._mod_hints = {} -- steam id -> "ru" | "ua" from the mods they run (this session only)
NR._listeners = {} -- fn(id, entry) after every lookup and every change, whichever service runs it

function NR:log(msg)
	log("[No Russians] " .. tostring(msg))
end

local function read_json(path)
	local f = io.open(path, "r")
	if not f then
		return nil
	end
	local ok, data = pcall(json.decode, f:read("*all"))
	f:close()
	return ok and type(data) == "table" and data or nil
end

local function write_json(path, data)
	local f = io.open(path, "w+")
	if f then
		f:write(json.encode(data))
		f:close()
	end
end

function NR:load()
	for k, v in pairs(read_json(self.settings_file) or {}) do
		if self.settings[k] ~= nil then
			self.settings[k] = v
		end
	end
end

function NR:save()
	write_json(self.settings_file, self.settings)
end

local function cdata(xml, tag)
	local out = {}
	for v in xml:gmatch("<" .. tag .. "><!%[CDATA%[(.-)%]%]></" .. tag .. ">") do
		table.insert(out, v)
	end
	return table.concat(out, "\n")
end

local function has_any(s, list, lower)
	local hay = lower and s:lower() or s
	for _, w in ipairs(list) do
		if hay:find(w, 1, true) then
			return true
		end
	end
	return false
end

-- Language of a piece of text from its letters: "ru", "ua" or nil (none, mixed, or Belarusian).
function NR.text_hint(s)
	if type(s) ~= "string" or s == "" or has_any(s, NR.belarusian_letters) then
		return nil
	end
	local ru = has_any(s, NR.russian_only_letters)
	local ua = has_any(s, NR.ukrainian_only_letters) or has_any(s, NR.ukrainian_or_belarusian_letters)
	if ru ~= ua then
		return ru and "ru" or "ua"
	end
	-- A longer Cyrillic text without a single і ї є ґ is almost never Ukrainian.
	if not ru and not ua then
		local _, cyrillic = s:gsub("[\208\209][\128-\191]", "") -- UTF-8 Cyrillic letters
		if cyrillic >= 10 then
			return "ru"
		end
	end
	return nil
end

-- Russian or Ukrainian words (mod names, group names): "ru", "ua" or nil when neither or both.
function NR.word_hint(s)
	if type(s) ~= "string" or s == "" then
		return nil
	end
	local ru = has_any(s, NR.russian_words, true)
	local ua = has_any(s, NR.ukrainian_words, true)
	if ru ~= ua then
		return ru and "ru" or "ua"
	end
	return nil
end

-- Two guesses together: the shared answer, the one that exists, or false when they disagree.
local function combine(a, b)
	if a == false or b == false or (a and b and a ~= b) then
		return false
	end
	return a or b
end
NR.combine_hints = combine

-- Public profile without a country: about-me text, headline, real name and group names.
function NR.profile_hint(xml)
	local text = cdata(xml, "summary") .. "\n" .. cdata(xml, "headline") .. "\n" .. cdata(xml, "realname")
	local groups = cdata(xml, "groupName")
	return combine(combine(NR.text_hint(text), NR.text_hint(groups)), NR.word_hint(groups)) or nil
end

-- Mod names a host or player runs: a Russian translation or Russian-named mods, or Ukrainian ones.
function NR.mods_hint(names)
	local hint
	for _, name in ipairs(names or {}) do
		if type(name) == "string" and not NR.ignored_mods[name:lower()] then
			hint = combine(hint, combine(NR.word_hint(name), NR.text_hint(name)))
		end
	end
	return hint or nil
end

-- The lobby "mods" key: "name|id|name|id|...".
function NR.parse_mods_string(str)
	local names, i = {}, 0
	if type(str) == "string" then
		for part in str:gmatch("([^|]*)|") do
			i = i + 1
			if i % 2 == 1 then
				table.insert(names, part)
			end
		end
	end
	return names
end

local function emit(id, entry)
	for _, fn in ipairs(NR._listeners) do
		local ok, err = pcall(fn, id, entry)
		if not ok then
			NR:log("listener error: " .. tostring(err))
		end
	end
end

-- Public profile without a country: keep the language guess (not the text) with the cached profile.
local function profile_extra(xml, entry)
	if entry.s == "none" and xml:find("<profile>", 1, true) then
		entry.h = NR.profile_hint(xml)
	end
end

-- Player Flags, when installed (its global exists once any of its hook files ran). Optional.
function NR:pf()
	local pf = rawget(_G, "PlayerFlags")
	if pf and not self._pf_attached then
		self._pf_attached = true
		pf:add_profile_extra(profile_extra)
		pf:add_listener(emit)
	end
	return pf
end

-- The country service in use: Player Flags if installed, otherwise our own (lua/service.lua).
function NR:svc()
	return self:pf() or self.own
end

function NR.is_steam_id(id)
	return type(id) == "string" and id:match("^7656119%d%d%d%d%d%d%d%d%d%d$") ~= nil
end

-- A player's SteamID64, or nil (Epic crossplay player). Since the crossplay update, peer:user_id() is the
-- player's Epic crossplay id for everyone; the Steam id is peer:account_id() when the account type is STEAM.
function NR.peer_steam_id(peer)
	if not peer then
		return nil
	end
	local account = peer.account_id and peer:account_id()
	if NR.is_steam_id(account) then
		return account
	end
	local uid = peer.user_id and peer:user_id()
	if NR.is_steam_id(uid) then
		return uid
	end
end

-- The id No Russians keys a player by: their SteamID64, or for Epic crossplay players (no Steam profile,
-- so only guesses apply to them) their Epic id from peer:user_id().
function NR.peer_key(peer)
	local steam = NR.peer_steam_id(peer)
	if steam then
		return steam
	end
	local uid = peer and peer.user_id and peer:user_id()
	if type(uid) == "string" and uid ~= "" then
		return uid
	end
end

-- Remember the guess from the mods a player or lobby host runs. Works for Steam and Epic ids.
function NR:note_mods(id, names)
	if type(id) ~= "string" or id == "" then
		return
	end
	local hint = self.mods_hint(names)
	if self._mod_hints[id] ~= hint then
		self._mod_hints[id] = hint
		local svc = self:svc()
		if svc then
			svc:changed(id) -- recolour their name
		end
	end
end

-- Calls cb(id, entry) once the profile is in; immediately when cached.
function NR:lookup(id, cb)
	local svc = self:svc()
	if svc then
		svc:lookup(id, cb)
	end
end

-- fn(id, entry) after every lookup and every change (id nil = everyone).
function NR:add_listener(fn)
	table.insert(self._listeners, fn)
end

function NR:changed(id)
	local svc = self:svc()
	if svc then
		svc:changed(id)
	end
end

function NR:entry(id)
	local svc = self:svc()
	return svc and svc:entry(id)
end

-- "ru", "ua", "other", "unknown" (private, no country set, or not looked up yet).
function NR:classify(id)
	local svc = self:svc()
	local e = svc and svc:entry(id)
	if not e or e.s ~= "country" then
		return "unknown"
	end
	local code = svc:code_for_country(e.c)
	if code == "RU" then
		return "ru"
	end
	return code == "UA" and "ua" or "other"
end

function NR:is_russian(id)
	return self:classify(id) == "ru"
end

-- Why someone is (not) highlighted: a localization id and its macros.
function NR:status(id)
	local guess = self:likely(id)
	if guess then
		return "nr_status_likely_" .. guess, {}
	end
	local svc = self:svc()
	if svc then
		return svc:status(id)
	end
	return "nr_status_checking", {}
end

function NR.name_looks_russian(name)
	if type(name) ~= "string" then
		return false
	end
	for _, letter in ipairs(NR.russian_only_letters) do
		if name:find(letter, 1, true) then
			return true
		end
	end
	return false
end

-- "ru" / "ua" guessed from public signals when the profile has no country (private or not set):
-- the mods they run, and for public profiles their about-me text and groups. nil when unsure.
function NR:likely(id)
	if self:classify(id) ~= "unknown" then
		return nil
	end
	local e = self:entry(id)
	return combine(e and e.h or nil, self._mod_hints[id]) or nil
end

-- What to highlight someone as: "ru" / "ua" for a confirmed profile country, "ru?" / "ua?" for a guess
-- (likely(), or the opt-in name check), or nil. Guesses only colour; they never hide or kick.
function NR:highlight_kind(id, name)
	local c = self:classify(id)
	local ua = self.settings.highlight_ukrainians
	if c == "ru" then
		return "ru"
	elseif c == "ua" then
		return ua and "ua" or nil
	end
	local guess = self.settings.show_likely and self:likely(id)
	if not guess and self.settings.name_guess and c == "unknown" and self.name_looks_russian(name) then
		guess = "ru"
	end
	if guess == "ru" or (guess == "ua" and ua) then
		return guess .. "?"
	end
end

-- Hiding and kicking act only on a confirmed country, and never on your Steam friends.
-- Russian by the mods they run (a Russian translation, say), with no country on record and no other
-- signal saying otherwise. Used only when the opt-in act_on_likely is on; never the name check.
function NR:russian_by_mods(id)
	return self.settings.act_on_likely and self._mod_hints[id] == "ru" and self:likely(id) == "ru" or false
end

-- Whether hiding, kicking and the join warning treat this player as Russian: a confirmed profile
-- country, or with act_on_likely on, the mod-list guess (the only signal for Epic crossplay players).
function NR:acts_as_russian(id)
	return self:is_russian(id) or self:russian_by_mods(id)
end

function NR:should_hide_lobby(id, is_friend)
	return self.settings.hide_lobbies and not is_friend and self:acts_as_russian(id)
end

function NR:should_kick(id, is_friend)
	return self.settings.kick_players and not is_friend and self:acts_as_russian(id)
end

function NR:should_warn(id)
	return self.settings.warn_on_join and self:acts_as_russian(id)
end

function NR:any_lobby_feature()
	local s = self.settings
	return s.highlight_lobbies or s.hide_lobbies or s.name_guess or s.warn_on_join or s.show_likely
end

function NR:any_player_feature()
	local s = self.settings
	return s.highlight_players or s.kick_players or s.announce_players or s.show_likely
end

-- The peer whose chat message is being shown (set by chat.lua, or by Player Flags), or nil.
function NR:chat_peer()
	local pf = self:pf()
	return self._chat_peer or (pf and pf.chat_peer and pf:chat_peer()) or nil
end

-- Redraw a lobby player's name (ContractBoxGui), which re-applies our colour.
function NR:refresh_lobby_name(peer_id)
	local gui = managers.menu_component and managers.menu_component._contract_gui
	if gui and gui.update_character then
		pcall(gui.update_character, gui, peer_id)
	end
end

function NR:color(kind)
	if kind == "ua" then
		return Color(1, 0.84, 0)
	elseif kind == "ua?" then
		return Color(0.85, 0.78, 0.5)
	elseif kind == "ru?" then
		return Color(0.9, 0.6, 0.6)
	end
	return Color(1, 0.35, 0.35)
end

function NR:text(id, macros)
	if managers.localization then
		return managers.localization:text(id, macros)
	end
	return id
end

-- A line in your own chat only; nothing is sent to other players.
function NR:notify(msg)
	if managers.chat and ChatManager then
		managers.chat:_receive_message(ChatManager.GAME, "No Russians", msg, self:color())
	end
	self:log(msg)
end

NR:load()
pcall(dofile, NR.mod_path .. "lua/service.lua")
if NR.own then
	NR.own:add_profile_extra(profile_extra)
	NR.own:add_listener(emit)
end
NR:log("loaded v" .. NR.VERSION .. (NR:pf() and ", using Player Flags' country lookup" or ""))

return NR
