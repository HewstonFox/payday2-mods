-- Layout fixes for screens where Ukrainian text runs longer than the English layout expects.
dofile(ModPath .. "lua/core.lua")

-- Contract screen: the game scales the briefing so its bottom stays above the modifiers block's *bottom*, so a long
-- briefing can still run under "МОДИФІКАТОРИ" and the lines below it. Shrink the briefing until it ends above the
-- modifiers heading instead.
if CrimeNetContractGui then
	local GAP = 4

	-- The briefing is the panel text whose content is the job's briefing string.
	local function find_briefing(self, panel)
		local job_data = self._node:parameters().menu_component_data
		local narrative = tweak_data.narrative:job_data(job_data.job_id)
		local briefing = managers.localization:text(narrative.briefing_id)
		for _, child in ipairs(panel:children()) do
			if child.text and child.text_rect and child:text() == briefing then
				return child
			end
		end
	end

	Hooks:PostHook(CrimeNetContractGui, "init", "UkrLoc_ContractBriefingFit", function(self)
		if not UkrLoc.settings.enabled then
			return
		end
		local ok, err = pcall(function()
			local panel = self._contract_panel
			local modifiers = panel and panel:child("modifiers_text")
			if not (modifiers and modifiers:visible()) then
				return
			end
			local text = find_briefing(self, panel)
			if not text then
				return
			end
			local limit = modifiers:top() - GAP
			local size = text:font_size()
			for _ = 1, 20 do
				if text:bottom() <= limit then
					break
				end
				size = size * 0.95
				text:set_font_size(size)
				self:make_fine_text(text)
			end
		end)
		if not ok then
			UkrLoc:log("contract layout fix failed: " .. tostring(err))
		end
	end)
end
