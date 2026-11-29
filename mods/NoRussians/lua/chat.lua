-- Chat: show a flagged player's name in the highlight colour in the lobby and in-heist chat. Player Flags
-- draws the flag and tells us whose message it is (PlayerFlags:chat_peer()). Only your own screen changes.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local NR = rawget(_G, "NoRussians")
if not NR then
	log("[No Russians] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end
NR:pf()

local receive_message = ChatManager._receive_message

function ChatManager:_receive_message(channel_id, name, message, color, ...)
	local peer = NR.settings.highlight_players and NR:chat_peer()
	local kind = peer and NR:highlight_kind(NR.peer_key(peer), peer:name())
	if kind then
		color = NR:color(kind)
	end
	return receive_message(self, channel_id, name, message, color, ...)
end
