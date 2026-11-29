-- Lobby / Crime.net / briefing chat (ChatGui): the editor, plus mouse selection and Ctrl+C in the chat history.
dofile(ModPath .. "lua/editor.lua")

local CT = ChatTweaks
CT.patch(ChatGui)

local IDS_LMB = Idstring("0")

---------------------------------------------------------------------------------------------------------------
-- Chat history selection. Drag over messages with the left mouse button, then Ctrl+C.
---------------------------------------------------------------------------------------------------------------

-- Returns the index into self._lines and the caret position under the point, or nil.
local function history_hit(chat, x, y)
	local output_panel = chat._panel:child("output_panel")
	if not output_panel:visible() or not output_panel:inside(x, y) then
		return nil
	end
	for i, entry in ipairs(chat._lines or {}) do
		local line = entry[1]
		if alive(line) and line:inside(x, y) then
			return i, line:point_to_index(x, y)
		end
	end
	return nil
end

local function ordered(sel)
	if sel.line_a < sel.line_c or (sel.line_a == sel.line_c and sel.pos_a <= sel.pos_c) then
		return sel.line_a, sel.pos_a, sel.line_c, sel.pos_c
	end
	return sel.line_c, sel.pos_c, sel.line_a, sel.pos_a
end

local function clear_history_selection(chat)
	local sel = chat._ct_history
	if not sel then
		return
	end
	for _, line in ipairs(sel.marked or {}) do
		if alive(line) then
			line:set_selection(0, 0)
		end
	end
	chat._ct_history = nil
end

local function render_history_selection(chat)
	local sel = chat._ct_history
	for _, line in ipairs(sel.marked or {}) do
		if alive(line) then
			line:set_selection(0, 0)
		end
	end
	sel.marked = {}

	local l1, p1, l2, p2 = ordered(sel)
	for i = l1, l2 do
		local entry = chat._lines[i]
		local line = entry and entry[1]
		if alive(line) then
			local s = i == l1 and p1 or 0
			local e = i == l2 and p2 or utf8.len(line:text())
			line:set_selection(s, e)
			line:set_selection_color(CT.HISTORY_SELECTION_COLOR)
			table.insert(sel.marked, line)
		end
	end
end

-- Called from the editor on Ctrl+C when the input box has no selection.
function CT.copy_history(chat)
	local sel = chat._ct_history
	if not sel or not chat._lines then
		return
	end
	local l1, p1, l2, p2 = ordered(sel)
	local parts = {}
	for i = l1, l2 do
		local entry = chat._lines[i]
		local line = entry and entry[1]
		if alive(line) then
			local s = i == l1 and p1 or 0
			local e = i == l2 and p2 or utf8.len(line:text())
			if e > s then
				table.insert(parts, utf8.sub(line:text(), s + 1, e))
			end
		end
	end
	if #parts > 0 then
		Application:set_clipboard(table.concat(parts, "\n"))
	end
end

local orig_mouse_pressed = ChatGui.mouse_pressed
function ChatGui:mouse_pressed(button, x, y)
	if self._enabled and button == IDS_LMB and not (self._is_crimenet_chat and not self._crimenet_chat_state) then
		if self._input_panel:inside(x, y) then
			clear_history_selection(self)
			self:_on_focus()
			CT.mouse_input_press(self, x, y)
			return true
		end
		local i, pos = history_hit(self, x, y)
		if i then
			clear_history_selection(self)
			self._ct_history = { line_a = i, pos_a = pos, line_c = i, pos_c = pos, dragging = true, marked = {} }
			self:_on_focus()
			return true
		end
	end
	if button == IDS_LMB then
		clear_history_selection(self)
	end
	return orig_mouse_pressed(self, button, x, y)
end

local orig_mouse_moved = ChatGui.mouse_moved
function ChatGui:mouse_moved(x, y)
	if CT.mouse_input_move(self, x, y) then
		return true, "arrow"
	end
	local sel = self._ct_history
	if sel and sel.dragging then
		local i, pos = history_hit(self, x, y)
		if i then
			sel.line_c, sel.pos_c = i, pos
			render_history_selection(self)
		end
		return true, "arrow"
	end
	return orig_mouse_moved(self, x, y)
end

local orig_mouse_released = ChatGui.mouse_released
function ChatGui:mouse_released(o, button, x, y)
	CT.mouse_input_release(self)
	local sel = self._ct_history
	if sel and sel.dragging then
		sel.dragging = false
		if sel.line_a == sel.line_c and sel.pos_a == sel.pos_c then
			clear_history_selection(self) -- plain click, nothing selected
		end
	end
	return orig_mouse_released(self, o, button, x, y)
end

local orig_loose_focus = ChatGui._loose_focus
function ChatGui:_loose_focus(...)
	clear_history_selection(self)
	return orig_loose_focus(self, ...)
end
