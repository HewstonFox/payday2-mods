-- Chat: country flag before the sender's name in the lobby chat (ChatGui) and the in-heist chat
-- (HUDChat, see hudchat.lua). Only your own screen changes.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local PF = rawget(_G, "PlayerFlags")
if not PF then
	log("[Player Flags] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

-- Remember the peer whose message is being shown while receive_message_by_peer runs. The chat GUIs read
-- it, and so can other mods through PF:chat_peer().
local receive_message_by_peer = ChatManager.receive_message_by_peer

function ChatManager:receive_message_by_peer(channel_id, peer, ...)
	local previous = PF._chat_peer
	PF._chat_peer = peer
	local ok, err = pcall(receive_message_by_peer, self, channel_id, peer, ...)
	PF._chat_peer = previous
	if not ok then
		error(err)
	end
end

-- Lobby chat (ChatGui lives in chatmanager.lua too).
PF:patch_chat_gui(ChatGui)
