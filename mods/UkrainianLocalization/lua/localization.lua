-- Replaces the game's strings by ID with Ukrainian while the mod's toggle is on. Can be switched live.
--
-- The game's .strings files only store each string ID as its Idstring hash, so loc/uk/*.txt is keyed by that
-- hash (16 hex digits). When a string ID is first asked for, its hash is looked up once and, if there is a
-- translation, it is registered with SuperBLT's custom localization. SuperBLT then handles macros ($NL; etc).
-- Strings already overridden by another mod are left alone. Turning the toggle off unregisters what we added.
dofile(ModPath .. "lua/core.lua")

if UkrLoc.loc_installed then
	return
end
UkrLoc.loc_installed = true

local FILES = {
	"systemmenu", "menu", "hud", "blackmarket", "challenges", "savefile", "system_text", "vr", "heist",
	"ingame_achievements", "atmospheric_text", "subtitles",
}

local unescape = { n = "\n", t = "\t", ["\\"] = "\\" }

-- Each line: <16 hex digit hash> TAB <text with \n \t \\ escaped>
local function load_translations(dir)
	local uk, count = {}, 0
	for _, name in ipairs(FILES) do
		local f = io.open(dir .. name .. ".txt", "r")
		if f then
			for line in f:lines() do
				local key, text = line:match("^(%x+)\t(.*)$")
				if key then
					uk[key] = text:gsub("\\(.)", unescape)
					count = count + 1
				end
			end
			f:close()
		end
	end
	return uk, count
end

-- Idstring():key() is expected to print the hash as 16 hex digits, most significant first. Check against a
-- hash computed offline so a different format is caught in the log instead of silently translating nothing.
local KNOWN_ID, KNOWN_KEY = "font", "a16640869d0a18d0"

local function hex16(id)
	local s = tostring(Idstring(id):key()):lower()
	return #s < 16 and (string.rep("0", 16 - #s) .. s) or s
end

local function swap_bytes(s)
	local out = {}
	for i = 15, 1, -2 do
		out[#out + 1] = s:sub(i, i + 1)
	end
	return table.concat(out)
end

local function make_key_fn()
	local k = hex16(KNOWN_ID)
	if k == KNOWN_KEY then
		return hex16
	elseif swap_bytes(k) == KNOWN_KEY then
		return function(id) return swap_bytes(hex16(id)) end
	end
	UkrLoc:log("localization disabled: Idstring key format not recognised (" .. k .. ")")
	return nil
end

local key_of     -- id -> hash key, set at init
local uk         -- hash key -> text, loaded on first enable
local checked = {}  -- ids already looked up since the last switch
local injected = {} -- ids we registered, so they can be removed again

local function ensure_loaded()
	if uk then
		return true
	end
	local t0 = os.clock()
	local count
	uk, count = load_translations(UkrLoc.mod_path .. "loc/uk/")
	UkrLoc:log(string.format("localization: %d Ukrainian strings loaded in %.2fs", count, os.clock() - t0))
	return true
end

-- Switch the translation on or off without a restart. Text already on screen changes when it is redrawn.
function UkrLoc:set_translation(on)
	local loc = managers.localization
	if loc and loc._custom_localizations then
		for id in pairs(injected) do
			if loc._custom_localizations[id] == injected[id] then
				loc._custom_localizations[id] = nil
			end
		end
	end
	injected, checked = {}, {}
	if on and key_of then
		ensure_loaded()
	end
end

Hooks:Add("LocalizationManagerPostInit", "UkrLoc_Strings", function(loc)
	key_of = make_key_fn()
	if not key_of then
		return
	end
	if UkrLoc.settings.enabled then
		ensure_loaded()
	end

	local orig_text = LocalizationManager.text
	function LocalizationManager:text(id, ...)
		if UkrLoc.settings.enabled and uk and type(id) == "string" and not checked[id] then
			checked[id] = true
			local tr = uk[key_of(id)]
			if tr and not self._custom_localizations[id] then
				self._custom_localizations[id] = tr
				injected[id] = tr
			end
		end
		return orig_text(self, id, ...)
	end
end)
