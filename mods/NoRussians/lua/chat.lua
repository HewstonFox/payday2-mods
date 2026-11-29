-- Chat: show a flagged player's name in the highlight colour in the lobby and in-heist chat. Only your own
-- screen changes.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local NR = rawget(_G, "NoRussians")
if not NR then
	log("[No Russians] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end
NR:pf()

-- Whose message is being shown, while receive_message_by_peer runs.
local receive_message_by_peer = ChatManager.receive_message_by_peer

function ChatManager:receive_message_by_peer(channel_id, peer, ...)
	local previous = NR._chat_peer
	NR._chat_peer = peer
	local ok, err = pcall(receive_message_by_peer, self, channel_id, peer, ...)
	NR._chat_peer = previous
	if not ok then
		error(err)
	end
end

local receive_message = ChatManager._receive_message

function ChatManager:_receive_message(channel_id, name, message, color, ...)
	local peer = NR.settings.highlight_players and NR:chat_peer()
	local kind = peer and NR:highlight_kind(NR.peer_key(peer), peer:name())
	if kind then
		color = NR:color(kind)
	end
	return receive_message(self, channel_id, name, message, color, ...)
end
