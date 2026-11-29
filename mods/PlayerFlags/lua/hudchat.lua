-- In-heist chat: country flag before the sender's name (see PF:patch_chat_gui in core.lua).
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local PF = rawget(_G, "PlayerFlags")
if not PF then
	log("[Player Flags] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

PF:patch_chat_gui(HUDChat)
