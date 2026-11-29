-- Players joining your lobby or game: look up their profile country, then redraw their lobby name and flag.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local PF = rawget(_G, "PlayerFlags")
if not PF then
	log("[Player Flags] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

Hooks:PostHook(NetworkManager, "on_peer_added", "PlayerFlags_PeerAdded", function(self, peer, peer_id)
	local uid = peer and PF.peer_steam_id(peer)
	PF:log("player joined: " .. tostring(peer and peer:name()) .. " (steam " .. tostring(uid) .. ")")
	if PF.is_steam_id(uid) then
		PF:lookup(uid)
	end
end)

-- A lookup finished or a guess changed for someone in the session (id nil = everyone): redraw their lobby name.
PF:add_listener(function(id)
	local s = managers.network and managers.network:session()
	for peer_id, peer in pairs(s and s:peers() or {}) do
		if id == nil or PF.peer_steam_id(peer) == id then
			PF:refresh_lobby_name(peer_id)
		end
	end
end)
