-- Shared state. Every hook file dofile()s this first; it only initialises once.
if _G.UkrLoc then
	return _G.UkrLoc
end

UkrLoc = {}
UkrLoc.mod_path = ModPath
UkrLoc.save_file = SavePath .. "ukrainian_localization.json"
UkrLoc.settings = { enabled = true }

function UkrLoc:log(msg)
	log("[Ukrainian Localization] " .. tostring(msg))
end

function UkrLoc:load()
	local f = io.open(self.save_file, "r")
	if f then
		local ok, data = pcall(json.decode, f:read("*all"))
		f:close()
		if ok and type(data) == "table" and type(data.enabled) == "boolean" then
			self.settings.enabled = data.enabled
		end
	end
end

function UkrLoc:save()
	local f = io.open(self.save_file, "w+")
	if f then
		f:write(json.encode(self.settings))
		f:close()
	end
end

UkrLoc:load()
return UkrLoc
