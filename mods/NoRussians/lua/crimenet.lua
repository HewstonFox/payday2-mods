-- Crime.net markers: colour the host name and marker of flagged lobbies (red for Russia, yellow for
-- Ukraine), warn when you open a Russian host's lobby, and remove lobbies at once when hiding is on and a
-- lookup comes back Russian. The host's flag and the click-to-open-profile are Player Flags' part.
pcall(dofile, ModPath .. "lua/core.lua")
-- dofile does not pass return values through in the game, so read the global the core sets.
local NR = rawget(_G, "NoRussians")
if not NR then
	log("[No Russians] core failed to load, " .. tostring(ModPath) .. " disabled")
	return
end
NR:pf()

-- The engine's global alive() checks that a GUI object was not destroyed.
local alive = rawget(_G, "alive") or function(o)
	return o ~= nil
end

local function tint(job)
	if not job or not job.nr_server then
		return
	end
	local kind = NR.settings.highlight_lobbies and NR:highlight_kind(job.host_id, job.nr_host_name)
	local color = kind and NR:color(kind)
	if not color then
		return
	end
	if alive(job.side_panel) then
		local host_name = job.side_panel:child("host_name")
		if alive(host_name) then
			host_name:set_color(color)
		end
	end
	if alive(job.marker_panel) then
		local dot = job.marker_panel:child("marker_dot")
		if alive(dot) then
			dot:set_color(color)
		end
	end
end

local create_job_gui = CrimeNetGui._create_job_gui

function CrimeNetGui:_create_job_gui(data, type, ...)
	local job = create_job_gui(self, data, type, ...)
	if type == "server" and job and data then
		job.nr_host_name = data.host_name
		job.nr_server = true
		NR:note_mods(data.host_id, NR.parse_mods_string(data.mods))
		NR:lookup(data.host_id)
		tint(job)
	end
	return job
end

-- update_server_job resets the marker colour on every refresh, so tint again afterwards.
local update_server_job = CrimeNetGui.update_server_job

function CrimeNetGui:update_server_job(data, i, ...)
	local r = update_server_job(self, data, i, ...)
	tint(self._jobs and self._jobs[data and data.id or i])
	return r
end

-- Clicking a Russian host's lobby opens its contract screen with a warning on top.
local function warn(host_name)
	local text = NR:text("nr_warn_text", { NAME = tostring(host_name or "?") })
	if QuickMenu then
		QuickMenu:new(NR:text("nr_warn_title"), text, { { text = NR:text("nr_warn_ok"), is_cancel_button = true } }, true)
	else
		NR:log(text)
	end
end

local check_job_pressed = CrimeNetGui.check_job_pressed

function CrimeNetGui:check_job_pressed(x, y, ...)
	local pressed
	for _, job in pairs(self._jobs or {}) do
		if job.mouse_over == 1 and job.nr_server then
			pressed = job
			break
		end
	end
	local r = check_job_pressed(self, x, y, ...)
	-- Player Flags handled the click itself when it opened the host's Steam profile instead.
	if r and pressed and not self._pf_opened_profile and NR:should_warn(pressed.host_id) then
		pcall(warn, pressed.nr_host_name)
	end
	return r
end

-- id is nil when everything may have changed (a setting was switched).
NR:add_listener(function(id)
	local gui = managers.menu_component and managers.menu_component._crimenet_gui
	if not gui or not gui._jobs then
		return
	end
	for job_id, job in pairs(gui._jobs) do
		if job.nr_server and (id == nil or job.host_id == id) then
			local data = job.server_data or {}
			if NR:should_hide_lobby(job.host_id, data.is_friend) then
				if managers.crimenet and managers.crimenet._active_server_jobs then
					managers.crimenet._active_server_jobs[job_id] = nil
				end
				gui:remove_job(job_id, true)
			else
				tint(job)
			end
		end
	end
end)
