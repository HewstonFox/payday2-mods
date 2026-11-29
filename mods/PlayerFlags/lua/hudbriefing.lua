-- Mission briefing (the screen with the plan, assets and description before a heist): country flag
-- before each other player's name in the player list at the bottom.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local PF = rawget(_G, "PlayerFlags")
if not PF then
	log("[Player Flags] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

local alive = PF.alive

local function update_slot(self, peer_id, removed)
	local slots = self._ready_slot_panel
	local slot = alive(slots) and slots:child("slot_" .. tostring(peer_id))
	if not alive(slot) then
		return
	end
	local name, infamy = slot:child("name"), slot:child("infamy")
	if not alive(name) then
		return
	end
	local s = managers.network and managers.network:session()
	local peer = s and s:peer(peer_id)
	local code
	if peer and peer ~= s:local_peer() and not removed then
		local id = PF.peer_steam_id(peer)
		code = PF:flag_code(id, "lobby")
		PF:note("briefing", id, code, peer:name())
	end
	self._pf_flags = self._pf_flags or {}
	self._pf_codes = self._pf_codes or {}
	local flag = self._pf_flags[peer_id]
	if flag and (not alive(flag) or self._pf_codes[peer_id] ~= code) then
		if alive(flag) then
			slot:remove(flag)
		end
		flag = nil
	end
	self._pf_codes[peer_id] = code
	self._pf_flags[peer_id] = flag
	-- Where the game starts the name: after the infamy icon when it shows, else where the icon would be.
	local x = alive(infamy) and (infamy:visible() and infamy:right() or infamy:x()) or name:x()
	if not code then
		name:set_x(x)
		return
	end
	if not flag then
		flag = PF:make_flag(slot, code, "pf_flag", name:h() * 0.6)
		self._pf_flags[peer_id] = flag
	end
	if flag then
		flag:set_x(x + 2)
		flag:set_center_y(name:center_y())
		name:set_x(flag:right() + 3)
	end
end

local function hook(method, peer_id_of, removed)
	if HUDMissionBriefing[method] then
		Hooks:PostHook(HUDMissionBriefing, method, "PlayerFlags_Briefing_" .. method, function(self, ...)
			local ok, err = pcall(update_slot, self, peer_id_of(...), removed)
			if not ok then
				PF:log("briefing flag: " .. tostring(err))
			end
		end)
	end
end

hook("set_player_slot", function(nr) return nr end)
hook("set_slot_joining", function(peer, peer_id) return peer_id end)
hook("remove_player_slot_by_peer_id", function(peer) return peer and peer:id() end, true)

PF:add_listener(function()
	local briefing = managers.hud and managers.hud._hud_mission_briefing
	if not briefing then
		return
	end
	for peer_id = 1, 4 do
		pcall(update_slot, briefing, peer_id)
	end
end)
