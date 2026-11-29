-- Mod Options > Player Flags, and the localization strings.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local PF = rawget(_G, "PlayerFlags")
if not PF then
	log("[Player Flags] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

Hooks:Add("LocalizationManagerPostInit", "PlayerFlags_Loc", function(loc)
	-- Ukrainian strings when the Ukrainian Localization mod is installed and switched on.
	loc:load_localization_file(PF.mod_path .. "loc/en.json")
	local ukr = rawget(_G, "UkrLoc")
	if ukr and ukr.settings and ukr.settings.enabled then
		loc:load_localization_file(PF.mod_path .. "loc/uk.json")
	end
end)

Hooks:Add("MenuManagerInitialize", "PlayerFlags_Menu", function(menu_manager)
	MenuCallbackHandler.playerflags_toggle = function(self, item)
		PF.settings[item:name()] = item:value() == "on"
		PF:changed(nil) -- redraw what is on screen
	end

	MenuCallbackHandler.playerflags_save = function(self, item)
		PF:save()
	end

	MenuCallbackHandler.playerflags_clear_cache = function(self, item)
		PF:clear_cache()
		PF:log("country cache cleared")
	end

	MenuHelper:LoadFromJsonFile(PF.mod_path .. "menu/options.json", PF, PF.settings)
end)
