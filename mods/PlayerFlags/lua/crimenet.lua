-- Crime.net: the host's country flag before each lobby host name, and clicking the name (or the flag)
-- opens the host's Steam profile in the overlay.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local PF = rawget(_G, "PlayerFlags")
if not PF then
	log("[Player Flags] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end

-- The engine's global alive() checks that a GUI object was not destroyed.
local alive = PF.alive

local function add_flag(job, host_name, code)
	local side = job.side_panel
	local old = side:child("pf_flag")
	if alive(old) then
		if job.pf_flag_code == code then
			return
		end
		side:remove(old) -- e.g. a guess that is now a confirmed country, or flags switched off
	end
	job.pf_flag_code = nil
	if not code then
		if job.pf_name_x then
			host_name:set_x(job.pf_name_x)
		end
		return
	end
	local flag = PF:make_flag(side, code, "pf_flag", host_name:h() * 0.6)
	if not flag then
		return
	end
	job.pf_flag_code = code
	flag:set_center_y(host_name:center_y())
	if job.text_on_right then
		-- Text grows to the right: put the flag where the name starts and move the name after it.
		job.pf_name_x = job.pf_name_x or host_name:x()
		flag:set_x(job.pf_name_x)
		host_name:set_x(flag:right() + 3)
	else
		-- Text is right-aligned against the marker: the flag goes before the name.
		flag:set_right(host_name:left() - 3)
	end
end

local function update(job)
	if not job or not job.pf_server or not alive(job.side_panel) then
		return
	end
	local host_name = job.side_panel:child("host_name")
	if alive(host_name) then
		local ok, err = pcall(add_flag, job, host_name, PF:flag_code(job.host_id, "crimenet"))
		if not ok then
			PF:log("crime.net flag: " .. tostring(err))
		end
	end
end

local create_job_gui = CrimeNetGui._create_job_gui

function CrimeNetGui:_create_job_gui(data, type, ...)
	local job = create_job_gui(self, data, type, ...)
	if type == "server" and job and data then
		job.pf_host_name = data.host_name
		job.pf_server = true
		PF:lookup(data.host_id)
		update(job)
	end
	return job
end

-- update_server_job can lay the host name out again on every refresh, so place the flag again afterwards.
local update_server_job = CrimeNetGui.update_server_job

function CrimeNetGui:update_server_job(data, i, ...)
	local r = update_server_job(self, data, i, ...)
	update(self._jobs and self._jobs[data and data.id or i])
	return r
end

local function open_host_profile(job)
	local id = job.host_id
	if not PF.is_steam_id(id) then
		return false
	end
	local key, macros = PF:status(id)
	PF:log(tostring(job.pf_host_name) .. ": " .. PF:text(key, macros))
	managers.network.account:overlay_activate("url", "https://steamcommunity.com/profiles/" .. id)
	return true
end

local function over_host_name(job, x, y)
	local side = job.side_panel
	if not alive(side) or not side:visible() or side:alpha() < 0.1 then
		return false
	end
	local host_name = side:child("host_name")
	local flag = side:child("pf_flag")
	return (alive(host_name) and host_name:inside(x, y)) or (alive(flag) and flag:inside(x, y)) or false
end

-- Host names sit next to the marker, outside the area that counts as hovering the lobby, so test them directly.
local function host_name_at(gui, x, y)
	if alive(gui._panel) and not gui._panel:inside(x, y) then
		return
	end
	for _, job in pairs(gui._jobs or {}) do
		if job.pf_server then
			local ok, over = pcall(over_host_name, job, x, y)
			if ok and over then
				return job
			end
		end
	end
end

local check_job_pressed = CrimeNetGui.check_job_pressed

-- self._pf_opened_profile tells mods that wrap this (No Russians' join warning) that the click opened a profile.
function CrimeNetGui:check_job_pressed(x, y, ...)
	self._pf_opened_profile = nil
	if PF.settings.open_profile then
		local named = host_name_at(self, x, y)
		if named then
			local ok, opened = pcall(open_host_profile, named)
			if ok and opened then
				self._pf_opened_profile = true
				managers.menu_component:post_event("menu_enter")
				return true
			end
		end
	end
	return check_job_pressed(self, x, y, ...)
end

-- id is nil when everything may have changed (a setting was switched).
PF:add_listener(function(id)
	local gui = managers.menu_component and managers.menu_component._crimenet_gui
	for _, job in pairs(gui and gui._jobs or {}) do
		if job.pf_server and (id == nil or job.host_id == id) then
			update(job)
		end
	end
end)
