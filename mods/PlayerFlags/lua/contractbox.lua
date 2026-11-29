-- Lobby screen: the country flag before each other player's name, or a dimmed "?" flag for a guess.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local PF = rawget(_G, "PlayerFlags")
if not PF then
	log("[Player Flags] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

local alive = PF.alive

local function update_flag(self, peer_id, text, code)
	self._pf_flags = self._pf_flags or {}
	local flag = self._pf_flags[peer_id]
	if flag and (not alive(flag) or flag:name() ~= "pf_flag_" .. tostring(code)) then
		if alive(flag) then
			flag:parent():remove(flag)
		end
		flag = nil
		self._pf_flags[peer_id] = nil
	end
	if not code then
		return
	end
	if not flag then
		flag = PF:make_flag(text:parent(), code, "pf_flag_" .. code, text:h() * 0.55)
		self._pf_flags[peer_id] = flag
	end
	if flag then
		flag:set_visible(text:visible())
		flag:set_right(text:left() - 4)
		flag:set_center_y(text:center_y())
	end
end

Hooks:PostHook(ContractBoxGui, "update_character", "PlayerFlags_LobbyName", function(self, peer_id)
	if not peer_id then
		return
	end
	local text = self._peers and self._peers[peer_id]
	if not alive(text) then
		return
	end
	local s = managers.network:session()
	local peer = s and s:peer(peer_id)
	local code
	if peer and peer ~= s:local_peer() then
		code = PF:flag_code(PF.peer_steam_id(peer), "lobby")
		PF:note("lobby", PF.peer_steam_id(peer), code, peer:name())
	end
	local ok, err = pcall(update_flag, self, peer_id, text, code)
	if not ok then
		PF:log("lobby flag: " .. tostring(err))
	end
end)
