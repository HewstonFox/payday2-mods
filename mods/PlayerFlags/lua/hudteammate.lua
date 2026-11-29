-- In-heist teammate panels: country flag next to each other player's name. Works with the game's
-- HUDTeammate and with VanillaHUD Plus' own teammate panels (HUDTeammateCustom, see patch_vhud below).
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local PF = rawget(_G, "PlayerFlags")
if not PF then
	log("[Player Flags] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

local alive = PF.alive

-- The flag code for a teammate panel's player (nil for the local player, bots and unknown countries).
local function teammate_code(teammate, place_note)
	local s = managers.network and managers.network:session()
	local peer = teammate._peer_id and s and s:peer(teammate._peer_id)
	if not peer or peer == s:local_peer() then
		return nil
	end
	local id = PF.peer_steam_id(peer)
	local code = PF:flag_code(id, "hud")
	PF:note(place_note, id, code, peer:name())
	return code
end

-- The game's teammate panel: the flag goes after the name text.
local function update_flag(self)
	if self._player_info then
		-- VanillaHUD Plus panel: its name row lays itself out, and our arrange() patch adds the flag.
		if PF._vhud_patched then
			self._player_info:arrange()
		end
		return
	end
	local panel = self._panel
	if not alive(panel) then
		return
	end
	local code = teammate_code(self, "hud")
	local flag = panel:child("pf_flag")
	if alive(flag) and self._pf_flag_code ~= code then
		panel:remove(flag)
		flag = nil
	end
	self._pf_flag_code = code
	local name = panel:child("name")
	if not code or not alive(name) then
		return
	end
	if not alive(flag) then
		flag = PF:make_flag(panel, code, "pf_flag", name:h() * 0.6)
	end
	if flag then
		flag:set_left(name:right() + 3)
		flag:set_center_y(name:center_y())
	end
end

-- Run update_flag after class[method]. Hand-wrapped instead of Hooks:PostHook so it can be applied again
-- when another mod (VanillaHUD Plus) redefines the method after this file ran.
local function wrap_after(class, method)
	local original = class and class[method]
	if not original or original == class["_pf_" .. method] then
		return
	end
	local function wrapped(self, ...)
		local r = original(self, ...)
		pcall(update_flag, self)
		return r
	end
	class[method] = wrapped
	class["_pf_" .. method] = wrapped
end

function PF.patch_teammates()
	wrap_after(HUDTeammate, "set_name")
	wrap_after(HUDTeammate, "set_peer_id")
	wrap_after(rawget(_G, "HUDTeammateCustom"), "set_peer_id")
end
PF.patch_teammates()

-- VanillaHUD Plus replaces the teammate panels with HUDTeammateCustom. Its name row
-- (PlayerInfoComponent.PlayerInfo) is a panel holding the name, character and level texts side by side;
-- after it lays them out, put the flag first and move the texts right.
local function place_vhud_flag(info)
	local panel = info._panel
	if not alive(panel) then
		return
	end
	local code = teammate_code(info._owner or {}, "hud (VanillaHUD Plus)")
	local flag = panel:child("pf_flag")
	if alive(flag) and info._pf_flag_code ~= code then
		panel:remove(flag)
		flag = nil
	end
	info._pf_flag_code = code
	if not code then
		return
	end
	if not alive(flag) then
		flag = PF:make_flag(panel, code, "pf_flag", panel:h() * 0.6)
		if not flag then
			return
		end
	end
	local shift = flag:w() + 3
	for _, component in pairs(info._components or {}) do
		if component:visible() then
			component:set_x(component:x() + shift)
		end
	end
	flag:set_x(0)
	flag:set_center_y(panel:h() / 2)
	if info:set_size(panel:w() + shift, panel:h()) and info._owner then
		info._owner:arrange()
	end
end

function PF.patch_vhud()
	local pic = rawget(_G, "PlayerInfoComponent")
	local info_class = pic and pic.PlayerInfo
	local custom = rawget(_G, "HUDTeammateCustom")
	if PF._vhud_patched or not info_class or not info_class.arrange or not custom then
		return
	end
	PF._vhud_patched = true
	local arrange = info_class.arrange
	function info_class:arrange(...)
		local r = arrange(self, ...)
		local ok, err = pcall(place_vhud_flag, self)
		if not ok then
			PF:log("VanillaHUD Plus flag: " .. tostring(err))
		end
		return r
	end
	PF:log("VanillaHUD Plus teammate panels found")
end

-- A lookup finished, a guess changed or a setting was switched: refresh the teammate panels.
PF:add_listener(function()
	PF.patch_vhud()
	PF.patch_teammates()
	for _, teammate in pairs(managers.hud and managers.hud._teammate_panels or {}) do
		pcall(update_flag, teammate)
	end
end)
