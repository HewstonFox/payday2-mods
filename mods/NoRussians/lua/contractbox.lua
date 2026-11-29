-- Lobby screen: colour a flagged player's name (not the level part), red for Russia and yellow for
-- Ukraine (dimmer for a guess). Player Flags, if installed, draws the flag.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local NR = rawget(_G, "NoRussians")
if not NR then
	log("[No Russians] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end
NR:pf()

local alive = rawget(_G, "alive") or function(o)
	return o ~= nil
end

Hooks:PostHook(ContractBoxGui, "update_character", "NoRussians_LobbyName", function(self, peer_id)
	if not peer_id or not NR.settings.highlight_players then
		return
	end
	local text = self._peers and self._peers[peer_id]
	if not alive(text) then
		return
	end
	local s = managers.network:session()
	local peer = s and s:peer(peer_id)
	if peer and peer ~= s:local_peer() then
		local kind = NR:highlight_kind(NR.peer_key(peer), peer:name())
		if kind then
			text:set_range_color(0, utf8.len(peer:name()), NR:color(kind))
		end
	end
end)
