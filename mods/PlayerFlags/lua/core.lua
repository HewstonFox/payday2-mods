-- Player Flags: looks up the country on each player's public Steam profile
-- (steamcommunity.com/profiles/<id>?xml=1, no API key) and draws its flag next to their name.
-- Other mods (No Russians) use this as their country service: lookup(), country_code(), add_listener().
-- Every hook file dofile()s this; it only initialises once.
if rawget(_G, "PlayerFlags") then
	return PlayerFlags
end

PlayerFlags = {}
local PF = PlayerFlags

PF.VERSION = "1.0.0"
PF.mod_path = ModPath
PF.settings_file = SavePath .. "player_flags.json"
PF.cache_file = SavePath .. "player_flags_cache.json"
PF.FLAG_TEXTURE = "guis/textures/playerflags/flags"

PF.settings = {
	enabled = true, -- draw flags at all
	crimenet = true, -- before lobby host names on Crime.net
	lobby = true, -- before player names in the lobby
	chat = true, -- before names in the lobby and in-heist chat
	hud = true, -- after names on the in-heist teammate panels
	open_profile = true, -- clicking a host name on Crime.net opens their Steam profile
}

PF.TTL_COUNTRY = 2 * 86400 -- profile with a country
PF.TTL_UNKNOWN = 2 * 86400 -- private profile or no country set
PF.RETRY_FAILED = 600 -- request failed or Steam throttled us
PF.PAUSE_ON_FAIL = 30 -- stop the queue for a while after a failure
PF.MAX_IN_FLIGHT = 3

PF.cache = {} -- steam id -> { s = "country" | "none" | "private", c = country, t = os.time(), plus extras }
PF._failed = {} -- steam id -> time of the failure
PF._queue = {}
PF._queued = {}
PF._waiters = {} -- steam id -> callbacks waiting for that lookup
PF._listeners = {} -- called for every finished lookup and every change() call
PF._profile_extras = {} -- fn(xml, entry): other mods add their own fields to a parsed profile
PF._flag_fallbacks = {} -- fn(id) -> code: a flag for players without a known country (e.g. "RU?")
PF._in_flight = 0
PF._pause_until = 0
PF._odd_ids = 0 -- non-Steam ids logged so far
PF._unmapped = {} -- country names already logged as having no code
PF.country_codes = {} -- filled by lua/countries.lua
PF.flag_rects = {} -- filled by lua/flags.lua

function PF:log(msg)
	log("[Player Flags] " .. tostring(msg))
end

function PF:now()
	return os.time()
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

function PF:load()
	for k, v in pairs(read_json(self.settings_file) or {}) do
		if self.settings[k] ~= nil then
			self.settings[k] = v
		end
	end
	-- No Russians before 0.8 kept the same cache under its own name.
	local cache = read_json(self.cache_file) or read_json(SavePath .. "no_russians_cache.json") or {}
	local now = self:now()
	for id, e in pairs(cache) do
		if type(e) == "table" and self:_fresh(e, now) then
			self.cache[id] = e
		end
	end
end

function PF:save()
	write_json(self.settings_file, self.settings)
end

function PF:save_cache()
	write_json(self.cache_file, self.cache)
end

-- Several lookups usually finish together; write the cache once a few seconds later.
function PF:_save_cache_later()
	if DelayedCalls then
		DelayedCalls:Add("PlayerFlags_save_cache", 5, function()
			PF:save_cache()
		end)
	else
		self:save_cache()
	end
end

function PF:clear_cache()
	self.cache = {}
	self._failed = {}
	self:save_cache()
end

function PF.is_steam_id(id)
	return type(id) == "string" and id:match("^7656119%d%d%d%d%d%d%d%d%d%d$") ~= nil
end

-- A player's SteamID64, or nil (Epic crossplay player). Since the crossplay update, peer:user_id() is the
-- player's Epic crossplay id for everyone; the Steam id is peer:account_id() when the account type is STEAM.
function PF.peer_steam_id(peer)
	if not peer then
		return nil
	end
	local account = peer.account_id and peer:account_id()
	if PF.is_steam_id(account) then
		return account
	end
	local uid = peer.user_id and peer:user_id()
	if PF.is_steam_id(uid) then
		return uid
	end
end

local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Profile XML -> cache entry, or nil when the answer is not a profile (throttled, error page, no data).
function PF.parse_profile(xml)
	if type(xml) ~= "string" or xml == "" then
		return nil
	end
	if xml:find("<response>", 1, true) and xml:find("<error>", 1, true) then
		return { s = "none" } -- "The specified profile could not be found."
	end
	if not xml:find("<profile>", 1, true) then
		return nil
	end
	local entry
	local privacy = xml:match("<privacyState>%s*(.-)%s*</privacyState>")
	if privacy ~= "public" then
		entry = { s = "private" }
	else
		local loc = xml:match("<location><!%[CDATA%[(.-)%]%]></location>") or xml:match("<location>(.-)</location>") or ""
		local country = trim(loc:match("([^,]*)$") or "")
		entry = country == "" and { s = "none" } or { s = "country", c = country }
	end
	for _, fn in ipairs(PF._profile_extras) do
		local ok, err = pcall(fn, xml, entry)
		if not ok then
			PF:log("profile extra: " .. tostring(err))
		end
	end
	return entry
end

-- Another mod can add fields to each parsed profile; they are cached with it. Only keep derived values,
-- not the profile text itself.
function PF:add_profile_extra(fn)
	table.insert(self._profile_extras, fn)
end

function PF:_fresh(e, now)
	local ttl = e.s == "country" and self.TTL_COUNTRY or self.TTL_UNKNOWN
	return type(e.t) == "number" and (now or self:now()) - e.t < ttl
end

-- The fresh cache entry for a player, or nil.
function PF:entry(id)
	local e = self.cache[id]
	if e and self:_fresh(e) then
		return e
	end
end

-- Same as normalize() in scripts/build_flags.py, minus accent folding (the table has both forms).
function PF.normalize_country(name)
	return (name:gsub("%b()", ""):lower():gsub("[^a-z]", ""))
end

function PF:code_for_country(name)
	if type(name) ~= "string" then
		return
	end
	local code = self.country_codes[self.normalize_country(name)] or self.country_codes[name]
	if not code and not self._unmapped[name] then
		self._unmapped[name] = true
		self:log("no country code for '" .. name .. "'")
	end
	return code
end

-- Two-letter code of the player's profile country (any country), or nil when unknown.
function PF:country_code(id)
	local e = self:entry(id)
	if not e or e.s ~= "country" then
		return
	end
	return self:code_for_country(e.c) or e.c:sub(1, 3):upper()
end

-- A flag for players without a known country, from another mod; return a code like "RU?" or nil.
function PF:add_flag_fallback(fn)
	table.insert(self._flag_fallbacks, fn)
end

-- The flag to draw for a player: their country code, a fallback's guess, or nil (no flag).
-- `place` ("crimenet", "lobby", "chat", "hud") checks that place's setting too.
function PF:flag_code(id, place)
	if not self.settings.enabled or (place and self.settings[place] == false) then
		return nil
	end
	local code = self:country_code(id)
	if code then
		return code
	end
	for _, fn in ipairs(self._flag_fallbacks) do
		local ok, guess = pcall(fn, id)
		if ok and guess then
			return guess
		end
	end
end

-- What is known about a player, as a localization id and its macros (for the log).
function PF:status(id)
	if not self.is_steam_id(id) then
		return "pf_status_crossplay", {}
	end
	local e = self:entry(id)
	if e then
		if e.s == "country" then
			return "pf_status_country", { COUNTRY = e.c }
		end
		return e.s == "private" and "pf_status_private" or "pf_status_none", {}
	end
	local failed = self._failed[id]
	if failed and self:now() - failed < self.RETRY_FAILED then
		return "pf_status_failed", {}
	end
	return "pf_status_checking", {}
end

-- fn(id, entry) runs after every lookup (entry is nil when it failed) and every change(id).
function PF:add_listener(fn)
	table.insert(self._listeners, fn)
end

-- Tell every listener that what is shown for `id` may have changed (e.g. a fallback learned something).
function PF:changed(id)
	for _, fn in ipairs(self._listeners) do
		local ok, err = pcall(fn, id, self:entry(id))
		if not ok then
			self:log("listener error: " .. tostring(err))
		end
	end
end

function PF:_finish(id, entry)
	local waiters = self._waiters[id]
	self._waiters[id] = nil
	for _, cb in ipairs(waiters or {}) do
		local ok, err = pcall(cb, id, entry)
		if not ok then
			self:log("callback error: " .. tostring(err))
		end
	end
	for _, fn in ipairs(self._listeners) do
		local ok, err = pcall(fn, id, entry)
		if not ok then
			self:log("listener error: " .. tostring(err))
		end
	end
end

-- Calls cb(id, entry) once the country is known. Immediately when cached; entry is nil when the lookup failed.
function PF:lookup(id, cb)
	if not self.is_steam_id(id) then
		-- Crossplay (Epic) players have no Steam profile. Log a few so a format change is visible.
		if id ~= nil and self._odd_ids < 5 then
			self._odd_ids = self._odd_ids + 1
			self:log("not a SteamID, skipped: " .. tostring(id))
		end
		return
	end
	local e = self:entry(id)
	if e then
		if cb then
			cb(id, e)
		end
		return
	end
	local failed = self._failed[id]
	if failed and self:now() - failed < self.RETRY_FAILED then
		return
	end
	if cb then
		self._waiters[id] = self._waiters[id] or {}
		table.insert(self._waiters[id], cb)
	end
	if not self._queued[id] then
		self._queued[id] = true
		table.insert(self._queue, id)
	end
	self:_pump()
end

function PF.profile_url(id)
	return "https://steamcommunity.com/profiles/" .. id .. "/?xml=1&l=english"
end

function PF:_pump()
	local now = self:now()
	if now < self._pause_until then
		if DelayedCalls then
			DelayedCalls:Add("PlayerFlags_resume", self._pause_until - now + 1, function()
				PF:_pump()
			end)
		end
		return
	end
	while self._in_flight < self.MAX_IN_FLIGHT and #self._queue > 0 do
		local id = table.remove(self._queue, 1)
		self._in_flight = self._in_flight + 1
		dohttpreq(self.profile_url(id), function(data)
			PF:_on_response(id, data)
		end)
	end
end

function PF:_on_response(id, data)
	self._in_flight = math.max(self._in_flight - 1, 0)
	self._queued[id] = nil
	local entry = self.parse_profile(data)
	if entry then
		entry.t = self:now()
		self.cache[id] = entry
		self._failed[id] = nil
		self:log("profile " .. id .. ": " .. (entry.c or entry.s))
		self:_save_cache_later()
	else
		self._failed[id] = self:now()
		self._pause_until = self:now() + self.PAUSE_ON_FAIL
		self:log("profile lookup failed for " .. id .. ", pausing lookups")
	end
	self:_finish(id, entry)
	self:_pump()
end

-- The atlas is registered by supermod.xml; make sure the engine has it loaded before a bitmap uses it.
function PF:flag_texture_ready()
	if self._flag_texture_ok == nil then
		local ok, err = pcall(function()
			local name, ids_texture = Idstring(self.FLAG_TEXTURE), Idstring("texture")
			if DB and DB.has and not DB:has(ids_texture, name) then
				error("flag atlas not registered")
			end
			local dyn = managers.dyn_resource
			local drm = rawget(_G, "DynamicResourceManager")
			local pkg = drm and drm.DYN_RESOURCES_PACKAGE
			if dyn and pkg and not dyn:is_resource_ready(ids_texture, name, pkg) then
				dyn:load(ids_texture, name, pkg, nil)
			end
		end)
		self._flag_texture_ok = ok
		self:log("flag atlas " .. (ok and "loaded" or ("not used: " .. tostring(err))))
	end
	return self._flag_texture_ok
end

-- Draws the flag of a two-letter country code as a child panel of `parent`, h pixels tall. A code ending
-- in "?" (a guess) is drawn dimmed with a question mark. Without a flag image (unknown code, atlas not
-- loaded) it draws a dark badge with the code instead.
function PF:make_flag(parent, code, name, h)
	if type(code) ~= "string" or code == "" then
		return
	end
	if code:sub(-1) == "?" then
		local flag = self:make_flag(parent, code:sub(1, -2), name, h)
		if flag then
			flag:set_alpha(0.55)
			flag:text({ text = "?", align = "center", vertical = "center", layer = 4, w = flag:w(), h = flag:h(),
				font = tweak_data.menu.pd2_small_font, font_size = math.floor(h), color = Color(1, 1, 1) })
		end
		return flag
	end
	h = math.max(math.floor(h), 6)
	local r = self.flag_rects[code]
	if r and self:flag_texture_ready() then
		local w = math.floor(h * r[3] / r[4] + 0.5)
		local flag = parent:panel({ name = name, w = w + 2, h = h + 2, layer = 2 })
		flag:rect({ w = w + 2, h = h + 2, color = Color(0.1, 0.1, 0.1), layer = 0 })
		flag:bitmap({ texture = self.FLAG_TEXTURE, texture_rect = { r[1], r[2], r[3], r[4] }, x = 1, y = 1, w = w, h = h, layer = 1 })
		return flag
	end
	local w = math.floor(h * 0.75) * #code
	local flag = parent:panel({ name = name, w = w + 2, h = h + 2, layer = 2 })
	flag:rect({ w = w + 2, h = h + 2, color = Color(0.1, 0.1, 0.1), layer = 0 })
	flag:text({ text = code, x = 1, y = 1, w = w, h = h, align = "center", vertical = "center", layer = 1,
		font = tweak_data.menu.pd2_small_font, font_size = h, color = Color(1, 1, 1) })
	return flag
end

local function gui_alive(o)
	local engine_alive = rawget(_G, "alive")
	if engine_alive then
		return engine_alive(o)
	end
	return o ~= nil
end
PF.alive = gui_alive

-- Chat GUIs (ChatGui in menus, HUDChat in heists) keep their lines as tables whose first entry is the
-- Text. After a player's line is added, draw their flag between the rank icon and the text, and keep it
-- next to the line whenever the chat lays itself out again. PF._chat_peer is set by chat.lua.
function PF:patch_chat_gui(class)
	if not class or class._pf_patched then
		return
	end
	class._pf_patched = true

	local function add_flag(gui)
		local peer = PF._chat_peer
		local code = peer and PF:flag_code(PF.peer_steam_id(peer), "chat")
		if code and gui._messages and not gui._lines then
			return PF._add_vhud_chat_flag(gui, code)
		end
		local entry = code and gui._lines and gui._lines[#gui._lines]
		local line = entry and entry[1]
		if not gui_alive(line) then
			return
		end
		local size = tweak_data.menu.pd2_small_font_size
		local flag = PF:make_flag(line:parent(), code, "pf_chat_flag", size * 0.6)
		if not flag then
			return
		end
		flag:set_x(line:x() + 1)
		line:set_x(flag:right() + 3)
		gui._pf_chat_flags = gui._pf_chat_flags or {}
		table.insert(gui._pf_chat_flags, { line = line, flag = flag, offset = math.floor((size - flag:h()) / 2) })
		gui:_layout_output_panel()
	end

	local function place_flags(gui)
		local list = gui._pf_chat_flags
		for i = #list, 1, -1 do
			local item = list[i]
			if not gui_alive(item.line) then
				if gui_alive(item.flag) then
					item.flag:parent():remove(item.flag)
				end
				table.remove(list, i)
			elseif gui_alive(item.flag) then
				item.flag:set_top(item.line:top() + item.offset)
				item.flag:set_visible(item.line:visible())
			end
		end
	end

	-- Wraps receive_message; repatch() wraps it again when another mod (VanillaHUD Plus) replaced it later.
	local function wrap()
		local receive = class.receive_message
		local function wrapped(self, ...)
			local r = receive(self, ...)
			local ok, err = pcall(add_flag, self)
			if not ok then
				PF:log("chat flag: " .. tostring(err))
			end
			return r
		end
		class.receive_message = wrapped
		class._pf_receive = wrapped
	end
	wrap()
	class._pf_rewrap = wrap

	local layout = class._layout_output_panel
	if layout then
		function class:_layout_output_panel(...)
			local r = layout(self, ...)
			if self._pf_chat_flags then
				pcall(place_flags, self)
			end
			return r
		end
	end
end

-- Logs what a place shows for a player, once per player, place and answer (to check in-game problems).
PF._noted = {}
function PF:note(place, id, code, name)
	local key = place .. "|" .. tostring(id) .. "|" .. tostring(code)
	if not self._noted[key] then
		self._noted[key] = true
		local key2, macros = self:status(id)
		self:log(place .. " " .. tostring(name) .. " (" .. tostring(id) .. "): " .. (code and ("flag " .. code) or "no flag")
			.. ", " .. key2 .. (macros.COUNTRY and (" " .. macros.COUNTRY) or ""))
	end
end

-- VanillaHUD Plus' heist chat keeps each message as a panel (gui._messages[i].panel) with the text "msg"
-- inside; put the flag where the text starts and move the text after it. The flag moves with the panel.
function PF._add_vhud_chat_flag(gui, code)
	local entry = gui._messages[#gui._messages]
	local panel = entry and entry.panel
	local msg = gui_alive(panel) and panel:child("msg")
	if not gui_alive(msg) then
		return
	end
	local line_h = rawget(_G, "HUDChat") and HUDChat.LINE_HEIGHT or msg:font_size()
	local flag = PF:make_flag(panel, code, "pf_chat_flag", line_h * 0.6)
	if not flag then
		return
	end
	flag:set_x(msg:x() + 1)
	flag:set_center_y(line_h / 2)
	local shift = flag:right() + 3 - msg:x()
	msg:set_x(msg:x() + shift)
	msg:set_w(msg:w() - shift)
end

-- Wrap receive_message again on chat classes whose receive_message another mod replaced after us.
function PF:repatch_chat_guis()
	for _, class in ipairs({ rawget(_G, "ChatGui"), rawget(_G, "HUDChat") }) do
		if class and class._pf_rewrap and class.receive_message ~= class._pf_receive then
			class._pf_rewrap()
			self:log("chat: re-attached after another mod replaced receive_message")
		end
	end
end

-- The peer whose chat message is being shown, while ChatManager:receive_message_by_peer runs, else nil.
function PF:chat_peer()
	return self._chat_peer
end

-- Redraw a lobby player's name (ContractBoxGui), which also redraws its flag.
function PF:refresh_lobby_name(peer_id)
	local gui = managers.menu_component and managers.menu_component._contract_gui
	if gui and gui.update_character then
		pcall(gui.update_character, gui, peer_id)
	end
end

function PF:text(id, macros)
	if managers.localization then
		return managers.localization:text(id, macros)
	end
	return id
end

pcall(dofile, PF.mod_path .. "lua/countries.lua")
pcall(dofile, PF.mod_path .. "lua/flags.lua")

PF:load()
PF:log("loaded v" .. PF.VERSION)

return PF
