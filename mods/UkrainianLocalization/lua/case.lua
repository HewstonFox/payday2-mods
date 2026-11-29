-- Upper/lower case for Cyrillic letters the engine's utf8.to_upper / utf8.to_lower don't know.
-- The game uppercases most UI text, and the engine only handles the Russian alphabet, so і ї є ґ (and the rest of
-- the Cyrillic block U+0450..U+045F) stayed lowercase or came out broken in capitalized text.
-- Loaded as a pre-hook of lib/entry, before game scripts take local copies of these functions.
if not utf8 or utf8._ct_case_patched then
	return
end
utf8._ct_case_patched = true

local function enc(cp)
	-- All code points here are in U+0400..U+04FF: two-byte UTF-8.
	return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64)
end

local to_upper_map, to_lower_map = {}, {}
local function pair(lower_cp, upper_cp)
	to_upper_map[enc(lower_cp)] = enc(upper_cp)
	to_lower_map[enc(upper_cp)] = enc(lower_cp)
end
for i = 0, 15 do
	pair(0x0450 + i, 0x0400 + i) -- ѐ ё ђ ѓ є ѕ і ї ј љ њ ћ ќ ѝ ў џ
end
pair(0x0491, 0x0490) -- ґ Ґ

-- Two-byte sequences starting with 0xD0..0xD2 cover U+0400..U+04BF.
local PATTERN = "[\208-\210][\128-\191]"

local orig_upper = utf8.to_upper
if orig_upper then
	utf8.to_upper = function(s, ...)
		if type(s) == "string" then
			s = s:gsub(PATTERN, to_upper_map)
		end
		return orig_upper(s, ...)
	end
end

local orig_lower = utf8.to_lower
if orig_lower then
	utf8.to_lower = function(s, ...)
		if type(s) == "string" then
			s = s:gsub(PATTERN, to_lower_map)
		end
		return orig_lower(s, ...)
	end
end
