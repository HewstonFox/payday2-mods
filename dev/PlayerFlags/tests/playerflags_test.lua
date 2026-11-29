-- Offline test for mods/PlayerFlags: profile parsing, cache, lookup queue, country codes, flags, chat flags
-- and the API other mods use (profile extras, flag fallbacks, listeners).
local fails = 0
local function check(name, got, want)
	if got ~= want then
		fails = fails + 1
		print(string.format("FAIL %s: got %s want %s", name, tostring(got), tostring(want)))
	end
end

local PFMOD = MOD
local tmp = (os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"):gsub("\\", "/") .. "/playerflags_test_"
ModPath = PFMOD
SavePath = tmp
log = function() end
json = { encode = function() return "{}" end, decode = function() error("no json in tests") end }
local requests = {}
dohttpreq = function(url, cb)
	table.insert(requests, { url = url, cb = cb })
end

dofile(PFMOD .. "lua/core.lua")
local PF = PlayerFlags
check("global set", PF ~= nil, true)
local clock = 1000000
PF.now = function() return clock end

local RU, UA, PRIV = "76561198000000001", "76561198000000002", "76561198000000003"
local function profile(privacy, location, extra)
	return "<?xml version=\"1.0\"?><profile><steamID64>1</steamID64><privacyState>" .. privacy
		.. "</privacyState>" .. (location and ("<location><![CDATA[" .. location .. "]]></location>") or "")
		.. (extra or "") .. "</profile>"
end

-- ids
check("steam id", PF.is_steam_id(RU), true)
check("short id", PF.is_steam_id("7656119800000000"), false)
check("not string", PF.is_steam_id(76561198000000001), false)

-- peers: since crossplay, user_id() is an Epic id and account_id() the Steam id
local function fake_peer(uid, account)
	return { user_id = function() return uid end, account_id = function() return account end }
end
check("steam peer", PF.peer_steam_id(fake_peer("0002fd6e298b41adada28ba7cb31b283", RU)), RU)
check("epic peer", PF.peer_steam_id(fake_peer("0002fd6e298b41adada28ba7cb31b283", "0002fd6e298b41adada28ba7cb31b283")), nil)
check("old peer", PF.peer_steam_id({ user_id = function() return UA end }), UA)
check("no peer", PF.peer_steam_id(nil), nil)

-- parsing
local e = PF.parse_profile(profile("public", "Moscow, Moscow City, Russian Federation"))
check("ru country", e and e.c, "Russian Federation")
check("ua country", PF.parse_profile(profile("public", "Ukraine")).c, "Ukraine")
check("no location", PF.parse_profile(profile("public", "")).s, "none")
check("no location tag", PF.parse_profile(profile("public")).s, "none")
check("private", PF.parse_profile(profile("friendsonly", "Russian Federation")).s, "private")
check("not found", PF.parse_profile("<response><error><![CDATA[The specified profile could not be found.]]></error></response>").s, "none")
check("html throttle", PF.parse_profile("<html>Too Many Requests</html>"), nil)
check("empty", PF.parse_profile(""), nil)
check("nil", PF.parse_profile(nil), nil)

-- profile extras: another mod derives its own field from the XML
PF:add_profile_extra(function(xml, entry)
	entry.h = xml:find("<summary>", 1, true) and "seen" or nil
end)
PF:add_profile_extra(function() error("broken extra") end)
check("extra field", PF.parse_profile(profile("public", "", "<summary>x</summary>")).h, "seen")
check("extra on private", PF.parse_profile(profile("private")).h, nil)
check("broken extra does not break parsing", PF.parse_profile(profile("public", "Ukraine")).c, "Ukraine")

-- lookup queue
local results, heard = {}, {}
PF:add_listener(function(id, entry) heard[#heard + 1] = id end)
PF:lookup(RU, function(id, entry) results[id] = entry and entry.s or "failed" end)
PF:lookup(RU, function(id, entry) results[id .. "b"] = entry and entry.s end)
PF:lookup(UA)
PF:lookup(PRIV)
PF:lookup("76561198000000004")
PF:lookup("bad id")
check("in flight capped", #requests, 3)
check("url", requests[1].url, "https://steamcommunity.com/profiles/" .. RU .. "/?xml=1&l=english")
check("unknown before answer", PF:country_code(RU), nil)
requests[1].cb(profile("public", "Saint Petersburg, Russian Federation"))
check("next queued after answer", #requests, 4)
check("callback", results[RU], "country")
check("second waiter", results[RU .. "b"], "country")
check("listener heard", heard[1], RU)
check("code ru", PF:country_code(RU), "RU")
requests[2].cb(profile("public", "Kyiv, Ukraine"))
requests[3].cb(profile("private"))
check("code ua", PF:country_code(UA), "UA")
check("private no code", PF:country_code(PRIV), nil)
check("entry private", PF:entry(PRIV).s, "private")
local n = #requests
PF:lookup(RU)
check("cached, no new request", #requests, n)
local sync
PF:lookup(RU, function() sync = true end)
check("cached callback is immediate", sync, true)

-- failure: pause, no retry for a while
requests[4].cb("<html>429</html>")
check("failed not cached", PF:entry("76561198000000004"), nil)
PF:lookup("76561198000000004")
check("no retry right away", #requests, 4)
PF:lookup("76561198000000005")
check("paused after failure", #requests, 4)
clock = clock + PF.PAUSE_ON_FAIL + 1
PF:lookup("76561198000000005")
check("resumes after pause", #requests, 5)

-- expiry
clock = clock + PF.TTL_COUNTRY - 60
check("country fresh before ttl", PF:country_code(RU), "RU")
clock = clock + 120
check("country expires", PF:country_code(RU), nil)
check("expired entry", PF:entry(RU), nil)
clock = clock - PF.TTL_COUNTRY - 60

-- flag codes, settings per place, fallbacks
check("flag ru", PF:flag_code(RU), "RU")
check("flag none for private", PF:flag_code(PRIV), nil)
PF.settings.chat = false
check("place off", PF:flag_code(RU, "chat"), nil)
check("other place on", PF:flag_code(RU, "lobby"), "RU")
PF.settings.chat = true
PF.settings.enabled = false
check("flags off", PF:flag_code(RU, "lobby"), nil)
PF.settings.enabled = true
PF:add_flag_fallback(function() error("broken fallback") end)
PF:add_flag_fallback(function(id) return id == PRIV and "RU?" or nil end)
check("fallback for unknown", PF:flag_code(PRIV), "RU?")
check("country beats fallback", PF:flag_code(UA), "UA")
local changed_id = false
PF:add_listener(function(id) changed_id = id end)
PF:changed(PRIV)
check("changed notifies", changed_id, PRIV)
PF:changed(nil)
check("changed nil = everyone", changed_id, nil)

-- country names
check("code for other country", (function()
	PF.cache["76561198000000009"] = { s = "country", c = "Germany", t = clock }
	return PF:country_code("76561198000000009")
end)(), "DE")
PF.cache["76561198000000008"] = { s = "country", c = "Atlantis", t = clock }
check("code for unmapped country", PF:country_code("76561198000000008"), "ATL")
check("countries loaded", PF:code_for_country("Russian Federation"), "RU")
check("steam uk spelling", PF:code_for_country("United Kingdom (Great Britain)"), "GB")
check("accented name", PF:code_for_country("Côte d'Ivoire"), "CI")
check("cyrillic alias", PF:code_for_country("Россия"), "RU")
check("korea", PF:code_for_country("Korea, Republic of"), "KR")

-- status
check("status country", (PF:status(UA)), "pf_status_country")
check("status country macro", select(2, PF:status(UA)).COUNTRY, "Ukraine")
check("status private", (PF:status(PRIV)), "pf_status_private")
check("status crossplay", (PF:status("epic123")), "pf_status_crossplay")
check("status failed", (PF:status("76561198000000004")), "pf_status_failed")
check("status checking", (PF:status("76561198000000077")), "pf_status_checking")

-- drawing
Color = function(r, g, b) return { r, g, b } end
tweak_data = { menu = { pd2_small_font = "f" } }
local rects, texts, bitmaps = {}, {}, {}
local fake_panel
fake_panel = function(o)
	local p = { o = o, alpha = 1 }
	function p:panel(opts) return fake_panel(opts) end
	function p:rect(opts) table.insert(rects, opts) return opts end
	function p:text(opts) table.insert(texts, opts) return opts end
	function p:bitmap(opts) table.insert(bitmaps, opts) return opts end
	function p:w() return o.w end
	function p:h() return o.h end
	function p:set_alpha(a) self.alpha = a end
	return p
end
Idstring = function(s) return s end
DB = { has = function() return true end }
managers = managers or {}
PF._flag_texture_ok = nil
local flag = PF:make_flag(fake_panel({}), "RU", "pf_flag", 12)
check("flag made", flag ~= nil, true)
check("flag image", bitmaps[1] and bitmaps[1].texture, "guis/textures/playerflags/flags")
check("texture matches supermod", PF.FLAG_TEXTURE, "guis/textures/playerflags/flags")
check("flag rect from atlas", bitmaps[1] and bitmaps[1].texture_rect[3], PF.flag_rects.RU[3])
check("flag width keeps aspect", bitmaps[1] and bitmaps[1].w, 18)
check("every mapped country has a flag", (function()
	local missing = {}
	for _, code in pairs(PF.country_codes) do
		if not PF.flag_rects[code] and code ~= "XK" then
			missing[#missing + 1] = code
		end
	end
	return table.concat(missing, ",")
end)(), "")
local guess = PF:make_flag(fake_panel({}), "RU?", "pf_flag", 12)
check("guess dimmed", guess and guess.alpha, 0.55)
check("guess question mark", texts[#texts] and texts[#texts].text, "?")
texts = {}
local badge = PF:make_flag(fake_panel({}), "ZZ", "pf_flag", 12)
check("badge for unknown code", badge ~= nil and texts[1] and texts[1].text, "ZZ")
PF._flag_texture_ok = false
texts = {}
PF:make_flag(fake_panel({}), "RU", "pf_flag", 12)
check("badge when atlas missing", texts[1] and texts[1].text, "RU")
check("no flag without code", PF:make_flag(fake_panel({}), nil, "n", 12), nil)
PF._flag_texture_ok = true

-- chat flags: a fake chat GUI with the same line layout as the game's
tweak_data.menu.pd2_small_font_size = 20
local function gui_object(o, x, w, h)
	o._x, o._y, o._w, o._h = x or 0, 0, w or 10, h or 10
	function o:x() return self._x end
	function o:w() return self._w end
	function o:h() return self._h end
	function o:set_x(v) self._x = v end
	function o:set_w(v) self._w = v end
	function o:set_center_y(v) self._y = v - self._h / 2 end
	function o:set_top(v) self._y = v end
	function o:top() return self._y end
	function o:right() return self._x + self._w end
	function o:set_visible(v) self.vis = v end
	function o:visible() return true end
	return o
end
local scroll = gui_object({})
function scroll:panel(opts) return gui_object(fake_panel(opts), 0, opts.w, opts.h) end
function scroll:remove(o) o.removed = true end
local FakeChat = {}
function FakeChat:receive_message(name, message)
	local line = gui_object({}, 16, 200, 20)
	function line:parent() return scroll end
	self._lines = self._lines or {}
	table.insert(self._lines, { line })
	self:_layout_output_panel()
end
function FakeChat:_layout_output_panel()
	for i, entry in ipairs(self._lines) do
		entry[1]._y = i * 20
	end
end
PF:patch_chat_gui(FakeChat)
PF:patch_chat_gui(FakeChat) -- patching twice must not stack
local chat = setmetatable({}, { __index = FakeChat })
PF._chat_peer = { user_id = function() return "0002fd6e298b41adada28ba7cb31b283" end, account_id = function() return RU end }
check("chat peer api", PF:chat_peer() ~= nil, true)
chat:receive_message("Ivan", "hi")
PF._chat_peer = nil
chat:receive_message("System", "hello")
PF._chat_peer = { user_id = function() return "0002fd6e298b41adada28ba7cb31b283" end, account_id = function() return RU end }
PF.settings.chat = false
chat:receive_message("Ivan", "chat flags off")
PF.settings.chat = true
PF._chat_peer = nil
check("chat flag added for player only", #(chat._pf_chat_flags or {}), 1)
local item = chat._pf_chat_flags[1]
check("chat flag after rank icon", item.flag:x(), 17)
check("chat text moved after flag", chat._lines[1][1]:x(), item.flag:right() + 3)
check("system line untouched", chat._lines[2][1]:x(), 16)
check("setting off line untouched", chat._lines[3][1]:x(), 16)
check("chat flag follows its line", item.flag:top(), chat._lines[1][1]:top() + item.offset)

-- chat.lua: the peer is set only while receive_message_by_peer runs, and errors still propagate
ChatGui = {}
local seen_peer
ChatManager = { receive_message_by_peer = function(self, channel, peer) seen_peer = PF:chat_peer() end }
dofile(PFMOD .. "lua/chat.lua")
local peer = { user_id = function() return UA end }
ChatManager.receive_message_by_peer(ChatManager, 1, peer)
check("chat peer during message", seen_peer, peer)
check("chat peer cleared after", PF:chat_peer(), nil)

-- another mod replacing receive_message after us (VanillaHUD Plus' HUDChat): repatch wraps it again
HUDChat = { LINE_HEIGHT = 15 }
PF:patch_chat_gui(HUDChat)
local vhud_msg_panel
function HUDChat:receive_message(name, message)
	local msg = gui_object({}, 40, 300, 15)
	function msg:font_size() return 14 end
	vhud_msg_panel = gui_object({}, 0, 340, 15)
	function vhud_msg_panel:panel(opts) return gui_object(fake_panel(opts), 0, opts.w, opts.h) end
	function vhud_msg_panel:child(n) return n == "msg" and msg or nil end
	vhud_msg_panel.msg = msg
	self._messages = self._messages or {}
	table.insert(self._messages, { panel = vhud_msg_panel })
end
PF:repatch_chat_guis()
local vchat = setmetatable({}, { __index = HUDChat })
PF._chat_peer = { user_id = function() return "0002fd6e298b41adada28ba7cb31b283" end, account_id = function() return RU end }
vchat:receive_message("Ivan", "hi")
PF._chat_peer = nil
check("vhud chat text moved after flag", vhud_msg_panel.msg:x() > 40, true)
check("vhud chat text narrower", vhud_msg_panel.msg:w() < 300, true)
PF:repatch_chat_guis()
check("repatch is idempotent", HUDChat.receive_message, HUDChat._pf_receive)

os.remove(tmp .. "player_flags.json")
os.remove(tmp .. "player_flags_cache.json")
print(fails == 0 and "playerflags: all passed" or ("playerflags: " .. fails .. " failed"))
return fails
