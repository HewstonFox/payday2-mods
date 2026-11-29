dofile(ModPath .. "lua/core.lua")

Hooks:Add("LocalizationManagerPostInit", "UkrLoc_MenuStrings", function(loc)
	loc:load_localization_file(UkrLoc.mod_path .. "loc/en.json")
end)

-- Redraw the current menu so its labels pick up the new language (same approach as BeardLib's RefreshCurrentNode).
function UkrLoc:refresh_menu()
	local ok, err = pcall(function()
		local menu = managers.menu:active_menu()
		local node = menu.logic:selected_node()
		menu.renderer:refresh_node(node)
		local item = node:selected_item()
		node:select_item(item and item:name())
		menu.renderer:highlight_item(item)
	end)
	if not ok then
		self:log("menu refresh failed: " .. tostring(err))
	end
end

Hooks:Add("MenuManagerInitialize", "UkrLoc_Menu", function(menu_manager)
	MenuCallbackHandler.ukrloc_toggle = function(self, item)
		local on = item:value() == "on"
		UkrLoc.settings[item:name()] = on
		if item:name() == "enabled" then
			UkrLoc:set_translation(on)
			UkrLoc:refresh_menu()
		end
	end
	MenuCallbackHandler.ukrloc_save = function(self, item)
		UkrLoc:save()
	end
	MenuHelper:LoadFromJsonFile(UkrLoc.mod_path .. "menu/options.json", UkrLoc, UkrLoc.settings)
end)
