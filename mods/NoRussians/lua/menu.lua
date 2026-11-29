pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local NR = rawget(_G, "NoRussians")
if not NR then
	log("[No Russians] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end
NR:pf()

Hooks:Add("LocalizationManagerPostInit", "NoRussians_Loc", function(loc)
	-- Ukrainian strings when the Ukrainian Localization mod is installed and switched on.
	loc:load_localization_file(NR.mod_path .. "loc/en.json")
	local ukr = rawget(_G, "UkrLoc")
	if ukr and ukr.settings and ukr.settings.enabled then
		loc:load_localization_file(NR.mod_path .. "loc/uk.json")
	end
end)

Hooks:Add("MenuManagerInitialize", "NoRussians_Menu", function(menu_manager)
	if not NR:pf() then
		NR:log("Player Flags is not installed: No Russians needs it for the Steam profile country and does nothing")
	end

	MenuCallbackHandler.norussians_toggle = function(self, item)
		NR.settings[item:name()] = item:value() == "on"
		local pf = NR:pf()
		if pf then
			pf:changed(nil) -- recolour names on screen
		end
	end

	MenuCallbackHandler.norussians_save = function(self, item)
		NR:save()
	end

	MenuHelper:LoadFromJsonFile(NR.mod_path .. "menu/options.json", NR, NR.settings)
end)
