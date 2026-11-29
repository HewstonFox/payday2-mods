-- Offline test for mods/NoRussians without Player Flags: its own Steam profile lookup (lua/service.lua),
-- cache expiry, RU/UA classification, hiding and kicking, the profile-language guess and the chat sender.
local fails = 0
local function check(name, got, want)
	if got ~= want then
		fails = fails + 1
		print(string.format("FAIL %s: got %s want %s", name, tostring(got), tostring(want)))
	end
end

local tmp = (os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"):gsub("\\", "/") .. "/norussians_alone_test_"
SavePath = tmp
ModPath = MOD
log = function() end
json = { encode = function() return "{}" end, decode = function() error("no json in tests") end }
local requests = {}
dohttpreq = function(url, cb)
	table.insert(requests, { url = url, cb = cb })
end

dofile(MOD .. "lua/core.lua")
local NR = NoRussians
local S = NR.own
check("own service loaded", S ~= nil, true)
check("no player flags", NR:pf(), nil)
check("uses own service", NR:svc(), S)
local clock = 1000000
S.now = function() return clock end

local RU, UA, PRIV, NONE = "76561198000000001", "76561198000000002", "76561198000000003", "76561198000000004"
local function profile(privacy, location, summary)
	return "<?xml version=\"1.0\"?><profile><steamID64>1</steamID64><privacyState>" .. privacy .. "</privacyState>"
		.. (location and ("<location><![CDATA[" .. location .. "]]></location>") or "")
		.. (summary and ("<summary><![CDATA[" .. summary .. "]]></summary>") or "") .. "</profile>"
end

local heard = {}
NR:add_listener(function(id) heard[#heard + 1] = id end)
local result
NR:lookup(RU, function(id, entry) result = entry and entry.c end)
NR:lookup(UA)
NR:lookup(PRIV)
NR:lookup(NONE)
NR:lookup("0123456789abcdef0123456789abcdef") -- Epic id: no request
check("three in flight", #requests, 3)
check("profile url", requests[1].url, "https://steamcommunity.com/profiles/" .. RU .. "/?xml=1&l=english")
requests[1].cb(profile("public", "Saint Petersburg, Russian Federation"))
check("callback", result, "Russian Federation")
check("queue moves on", #requests, 4)
requests[2].cb(profile("public", "Kyiv, Ukraine"))
requests[3].cb(profile("friendsonly"))
requests[4].cb(profile("public", "", "Играю по вечерам, пишите"))
check("listeners hear lookups", #heard, 4)
check("ru", NR:classify(RU), "ru")
check("ua", NR:classify(UA), "ua")
check("private unknown", NR:classify(PRIV), "unknown")
check("profile language guess kept", S:entry(NONE).h, "ru")
check("guess highlights", NR:highlight_kind(NONE, "x"), "ru?")
check("status country", (NR:status(RU)), "nr_status_country")
check("status private", (NR:status(PRIV)), "nr_status_private")
check("status crossplay", (NR:status("0123456789abcdef0123456789abcdef")), "nr_status_crossplay")
check("other country names", S:code_for_country("Germany"), nil)
check("russia spelled with brackets", S:code_for_country("Russian Federation (RU)"), "RU")

NR.settings.hide_lobbies, NR.settings.kick_players = true, true
check("hides ru", NR:should_hide_lobby(RU, false), true)
check("kicks ru", NR:should_kick(RU, false), true)
check("never ua", NR:should_kick(UA, false), false)
check("never a guess", NR:should_kick(NONE, false), false)
check("never a friend", NR:should_kick(RU, true), false)

local n = #requests
NR:lookup(RU)
check("cached, no new request", #requests, n)
clock = clock + S.TTL_COUNTRY + 1
check("expires", NR:classify(RU), "unknown")
NR:lookup(RU)
check("looked up again after expiry", #requests, n + 1)

requests[#requests].cb("<html>429</html>")
check("failed status", (NR:status(RU)), "nr_status_failed")
NR:lookup(UA .. "")
NR:lookup("76561198000000009")
check("paused after a failure", #requests, n + 1)

-- chat: the sender is captured without Player Flags
ChatManager = { receive_message_by_peer = function(self, channel, peer, msg) self:_receive_message(channel, peer.name, msg, "white") end,
	_receive_message = function(self, channel, name, msg, color) self.last_color = color end }
dofile(MOD .. "lua/chat.lua")
NR.settings.highlight_players = true
Color = function(r, g, b) return string.format("%.2f,%.2f,%.2f", r, g, b) end
local cm = setmetatable({}, { __index = ChatManager })
local ua_peer = { name = "Taras", user_id = function() return "epic" end, account_id = function() return UA end }
function ua_peer:name() return "Taras" end
S.cache[UA].t = clock
cm:receive_message_by_peer(1, ua_peer, "hi")
check("chat colours by sender without player flags", cm.last_color, Color(1, 0.84, 0))
check("chat sender cleared", NR._chat_peer, nil)

os.remove(tmp .. "no_russians.json")
os.remove(tmp .. "no_russians_cache.json")
print(fails == 0 and "norussians standalone: all passed" or ("norussians standalone: " .. fails .. " failed"))
return fails
