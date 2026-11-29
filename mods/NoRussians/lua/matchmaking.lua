-- Lobby filter. is_server_ok decides which lobbies Crime.net and quick play may show, so a host with a
-- confirmed Russian profile country is dropped there. Hosts not looked up yet are queued; Crime.net
-- refreshes every few seconds, so a lobby can appear first and disappear once its host's profile is in.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local NR = rawget(_G, "NoRussians")
if not NR then
	log("[No Russians] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

local is_server_ok = NetworkMatchMakingSTEAM.is_server_ok

function NetworkMatchMakingSTEAM:is_server_ok(friends_only, room, attributes_list, is_invite, ...)
	local ok, reason = is_server_ok(self, friends_only, room, attributes_list, is_invite, ...)
	if ok and not is_invite and type(room) == "table" and NR:any_lobby_feature() then
		local host = room.owner_id
		if type(attributes_list) == "table" then
			NR:note_mods(host, NR.parse_mods_string(attributes_list.mods))
		end
		NR:lookup(host)
		if NR:should_hide_lobby(host, self:is_user_friend(host, room.owner_account_id)) then
			return false, 1
		end
	end
	return ok, reason
end
