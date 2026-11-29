-- Offline test for mods/UkrainianLocalization/lua/case.lua. The fake engine to_upper only knows ASCII and А..я, like the game.
local fails = 0
local function check(name, got, want)
	if got ~= want then
		fails = fails + 1
		print(string.format("FAIL %s: got %q want %q", name, got, want))
	end
end

local function engine_upper(s)
	s = s:upper()
	-- а..п (D0 B0..D0 BF) -> А..П (D0 90..D0 9F); р..я (D1 80..D1 8F) -> Р..Я (D0 A0..D0 AF)
	s = s:gsub("\208([\176-\191])", function(c) return "\208" .. string.char(c:byte() - 32) end)
	s = s:gsub("\209([\128-\143])", function(c) return "\208" .. string.char(c:byte() + 32) end)
	return s
end
utf8 = { to_upper = engine_upper, to_lower = function(s) return s end }

dofile(MOD .. "lua/case.lua")
check("ukrainian upper", utf8.to_upper("їжак ґанок є і"), "ЇЖАК ҐАНОК Є І")
check("mixed", utf8.to_upper("Київ, Львів"), "КИЇВ, ЛЬВІВ")
check("lower", utf8.to_lower("ЇҐЄІ"), "їґєі")
check("ascii untouched", utf8.to_upper("abc"), "ABC")
print(fails == 0 and "case: all passed" or ("case: " .. fails .. " failed"))
return fails
