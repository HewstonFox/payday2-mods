-- hudmanagerpd2 loads after every HUD file, VanillaHUD Plus' teammate panels included, and before the
-- teammate panels are created: the moment to patch VanillaHUD Plus' panels (see hudteammate.lua) and to
-- re-attach the chat flag when VanillaHUD Plus replaced HUDChat:receive_message.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local PF = rawget(_G, "PlayerFlags")
if not PF then
	log("[Player Flags] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

pcall(PF.repatch_chat_guis, PF)

for _, fn in ipairs({ PF.patch_vhud, PF.patch_teammates }) do
	local ok, err = pcall(fn)
	if not ok then
		PF:log("teammate panel patch: " .. tostring(err))
	end
end
