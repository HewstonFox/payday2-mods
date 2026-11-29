-- In-heist chat (HUDChat). Chat Tweaks loads after VanillaHUD Plus (lower priority), so this wraps its version
-- when it is installed and the vanilla one otherwise.
dofile(ModPath .. "lua/editor.lua")

local CT = ChatTweaks
CT.patch(HUDChat)

-- Mouse in the input box. Only VanillaHUD Plus gives the heist chat a mouse cursor; its handlers receive
-- coordinates offset by _x_offset/_y_offset, which it subtracts itself.
local IDS_LMB = Idstring("0")

local function world_xy(self, x, y)
	return x - (self._x_offset or 0), y - (self._y_offset or 0)
end

if HUDChat._mouse_press then
	local orig = HUDChat._mouse_press
	function HUDChat:_mouse_press(o, button, x, y, ...)
		if button == IDS_LMB then
			local wx, wy = world_xy(self, x, y)
			if CT.mouse_input_press(self, wx, wy) then
				return
			end
		end
		return orig(self, o, button, x, y, ...)
	end
end

if HUDChat._mouse_move then
	local orig = HUDChat._mouse_move
	function HUDChat:_mouse_move(o, x, y, ...)
		local wx, wy = world_xy(self, x, y)
		if CT.mouse_input_move(self, wx, wy) then
			return
		end
		return orig(self, o, x, y, ...)
	end
end

if HUDChat._mouse_release then
	local orig = HUDChat._mouse_release
	function HUDChat:_mouse_release(o, button, x, y, ...)
		CT.mouse_input_release(self)
		return orig(self, o, button, x, y, ...)
	end
end
