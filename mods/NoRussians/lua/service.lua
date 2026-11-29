-- No Russians' own Steam profile country lookup, used when the Player Flags mod is not installed (with it,
-- No Russians uses Player Flags' lookup instead, so each profile is fetched once). Same interface as the
-- PlayerFlags subset No Russians needs: lookup, entry, status, code_for_country, add_listener, changed,
-- add_profile_extra. The country comes from the public profile XML (steamcommunity.com/profiles/<id>?xml=1).
local NR = rawget(_G, "NoRussians")
if not NR or NR.own then
	return
end

local S = {
	cache_file = SavePath .. "no_russians_cache.json",
	TTL_COUNTRY = 2 * 86400, -- profile with a country
	TTL_UNKNOWN = 2 * 86400, -- private profile or no country set
	RETRY_FAILED = 600, -- request failed or Steam throttled us
	PAUSE_ON_FAIL = 30, -- stop the queue for a while after a failure
	MAX_IN_FLIGHT = 3,
	cache = {}, -- steam id -> { s = "country" | "none" | "private", c = country, t = os.time(), h = guess }
	_failed = {},
	_queue = {},
	_queued = {},
	_waiters = {},
	_listeners = {},
	_extras = {},
	_in_flight = 0,
	_pause_until = 0,
}
NR.own = S

-- Only Russia and Ukraine matter here; Player Flags has the full country table.
S.country_codes = {
	russianfederation = "RU",
	russia = "RU",
	["Россия"] = "RU",
	ukraine = "UA",
	["Україна"] = "UA",
	["Украина"] = "UA",
}

function S:now()
	return os.time()
end

local function read_json(path)
	local f = io.open(path, "r")
	if not f then
		return nil
	end
	local ok, data = pcall(json.decode, f:read("*all"))
	f:close()
	return ok and type(data) == "table" and data or nil
end

function S:load()
	local now = self:now()
	for id, e in pairs(read_json(self.cache_file) or {}) do
		if type(e) == "table" and self:_fresh(e, now) then
			self.cache[id] = e
		end
	end
end

function S:save_cache()
	local f = io.open(self.cache_file, "w+")
	if f then
		f:write(json.encode(self.cache))
		f:close()
	end
end

function S:_save_cache_later()
	if DelayedCalls then
		DelayedCalls:Add("NoRussians_save_cache", 5, function()
			S:save_cache()
		end)
	else
		self:save_cache()
	end
end

function S:_fresh(e, now)
	local ttl = e.s == "country" and self.TTL_COUNTRY or self.TTL_UNKNOWN
	return type(e.t) == "number" and (now or self:now()) - e.t < ttl
end

function S:entry(id)
	local e = self.cache[id]
	if e and self:_fresh(e) then
		return e
	end
end

function S:code_for_country(name)
	if type(name) ~= "string" then
		return
	end
	local key = name:gsub("%b()", ""):lower():gsub("[^a-z]", "")
	return self.country_codes[key] or self.country_codes[name]
end

local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Profile XML -> cache entry, or nil when the answer is not a profile (throttled, error page, no data).
function S.parse_profile(xml)
	if type(xml) ~= "string" or xml == "" then
		return nil
	end
	if xml:find("<response>", 1, true) and xml:find("<error>", 1, true) then
		return { s = "none" } -- "The specified profile could not be found."
	end
	if not xml:find("<profile>", 1, true) then
		return nil
	end
	local entry
	if xml:match("<privacyState>%s*(.-)%s*</privacyState>") ~= "public" then
		entry = { s = "private" }
	else
		local loc = xml:match("<location><!%[CDATA%[(.-)%]%]></location>") or xml:match("<location>(.-)</location>") or ""
		local country = trim(loc:match("([^,]*)$") or "")
		entry = country == "" and { s = "none" } or { s = "country", c = country }
	end
	for _, fn in ipairs(S._extras) do
		pcall(fn, xml, entry)
	end
	return entry
end

function S:add_profile_extra(fn)
	table.insert(self._extras, fn)
end

function S:add_listener(fn)
	table.insert(self._listeners, fn)
end

function S:changed(id)
	for _, fn in ipairs(self._listeners) do
		pcall(fn, id, id and self:entry(id))
	end
end

function S:status(id)
	if not NR.is_steam_id(id) then
		return "nr_status_crossplay", {}
	end
	local e = self:entry(id)
	if e then
		if e.s == "country" then
			return "nr_status_country", { COUNTRY = e.c }
		end
		return e.s == "private" and "nr_status_private" or "nr_status_none", {}
	end
	local failed = self._failed[id]
	if failed and self:now() - failed < self.RETRY_FAILED then
		return "nr_status_failed", {}
	end
	return "nr_status_checking", {}
end

-- Calls cb(id, entry) once the country is known. Immediately when cached; entry is nil when the lookup failed.
function S:lookup(id, cb)
	if not NR.is_steam_id(id) then
		return -- Epic crossplay players have no Steam profile
	end
	local e = self:entry(id)
	if e then
		if cb then
			cb(id, e)
		end
		return
	end
	local failed = self._failed[id]
	if failed and self:now() - failed < self.RETRY_FAILED then
		return
	end
	if cb then
		self._waiters[id] = self._waiters[id] or {}
		table.insert(self._waiters[id], cb)
	end
	if not self._queued[id] then
		self._queued[id] = true
		table.insert(self._queue, id)
	end
	self:_pump()
end

function S:_pump()
	local now = self:now()
	if now < self._pause_until then
		if DelayedCalls then
			DelayedCalls:Add("NoRussians_resume", self._pause_until - now + 1, function()
				S:_pump()
			end)
		end
		return
	end
	while self._in_flight < self.MAX_IN_FLIGHT and #self._queue > 0 do
		local id = table.remove(self._queue, 1)
		self._in_flight = self._in_flight + 1
		dohttpreq("https://steamcommunity.com/profiles/" .. id .. "/?xml=1&l=english", function(data)
			S:_on_response(id, data)
		end)
	end
end

function S:_on_response(id, data)
	self._in_flight = math.max(self._in_flight - 1, 0)
	self._queued[id] = nil
	local entry = self.parse_profile(data)
	if entry then
		entry.t = self:now()
		self.cache[id] = entry
		self._failed[id] = nil
		NR:log("profile " .. id .. ": " .. (entry.c or entry.s))
		self:_save_cache_later()
	else
		self._failed[id] = self:now()
		self._pause_until = self:now() + self.PAUSE_ON_FAIL
		NR:log("profile lookup failed for " .. id .. ", pausing lookups")
	end
	local waiters = self._waiters[id]
	self._waiters[id] = nil
	for _, cb in ipairs(waiters or {}) do
		pcall(cb, id, entry)
	end
	for _, fn in ipairs(self._listeners) do
		pcall(fn, id, entry)
	end
	self:_pump()
end

S:load()
