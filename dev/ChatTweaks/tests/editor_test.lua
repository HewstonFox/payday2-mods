-- Offline tests for mods/ChatTweaks/lua/editor.lua with fake engine objects (run via tests/run_lua_tests.py).
-- The fake Text breaks lines only at "\n" (no wrapping) and has no real layout.

local results = { pass = 0, fail = 0, msgs = {} }
local function check(name, got, want)
	if got == want then
		results.pass = results.pass + 1
	else
		results.fail = results.fail + 1
		table.insert(results.msgs, string.format("FAIL %s: got %q want %q", name, tostring(got), tostring(want)))
	end
end

-- utf8 library as the game provides it (subset)
local function chars(s)
	local t = {}
	for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do t[#t + 1] = c end
	return t
end
utf8 = {
	len = function(s) return #chars(s) end,
	sub = function(s, i, j)
		local t = chars(s)
		j = j or #t
		if j < 0 then j = #t + j + 1 end
		return table.concat(t, "", i, math.min(j, #t))
	end,
}

-- Idstring: tables comparable by key()
local ids = {}
function Idstring(name)
	if not ids[name] then
		ids[name] = { _name = name, key = function(self) return self._name end }
	end
	return ids[name]
end

-- keyboard state
local held = {}
Input = { keyboard = function() return { down = function(_, id) return held[id._name] or false end } end }
local clipboard = ""
Application = {
	set_clipboard = function(_, s) clipboard = s end,
	get_clipboard = function() return clipboard end,
}
Color = setmetatable({ white = { with_alpha = function(self, a) return { 1, 1, 1, a } end } }, { __call = function(_, ...) return { ... } end })
function alive(o) return o ~= nil end
function callback() return function() end end
function wait() end
managers = {}
log = function(s) if tostring(s):find("ERROR") then results.fail = results.fail + 1; print(s) end end

-- fake Text
local Text = {}
Text.__index = Text
function Text.new() return setmetatable({ _t = "", _s = 0, _e = 0, _h = 24 }, Text) end
function Text:text() return self._t end
function Text:set_text(s) self._t = s; local n = utf8.len(s); self._s, self._e = n, n end
function Text:selection() return self._s, self._e end
function Text:set_selection(s, e)
	local n = utf8.len(self._t)
	self._s, self._e = math.max(0, math.min(s, n)), math.max(0, math.min(e, n))
end
function Text:replace_text(s)
	local before = utf8.sub(self._t, 1, self._s)
	local after = utf8.sub(self._t, self._e + 1)
	self._t = before .. s .. after
	local p = self._s + utf8.len(s)
	self._s, self._e = p, p
end
-- Mimics the engine as seen in game logs: a "\n" is listed as the start of the next line (its own index), and a
-- trailing run of "\n" is not listed at all until some other character follows.
function Text:line_breaks()
	local lbs, t = { 0 }, chars(self._t)
	local tail = #t
	while tail > 0 and t[tail] == "\n" do tail = tail - 1 end
	for i, c in ipairs(t) do
		if c == "\n" and i <= tail then table.insert(lbs, i - 1) end
	end
	return lbs
end
function Text:line_height() return 20 end
function Text:h() return self._h end
function Text:set_h(h) self._h = h end
function Text:shape() return 0, 0, 100, self._h end
function Text:stop() end
function Text:set_y(y) self._y = y end
function Text:set_vertical(v) self._vertical = v end
function Text:animate() end
-- selection_rect / point_to_index: x = column * 10, y = line * 20
function Text:selection_rect()
	local lbs = self:line_breaks()
	local line = 1
	for i = 1, #lbs do if lbs[i] <= self._s then line = i end end
	return (self._s - lbs[line]) * 10, (line - 1) * 20, 10, 20
end
function Text:point_to_index(x, y)
	local lbs = self:line_breaks()
	local line = math.max(1, math.min(#lbs, math.floor(y / 20) + 1))
	local first = lbs[line]
	local last = (lbs[line + 1] and lbs[line + 1] - 1) or utf8.len(self._t)
	return math.min(first + math.floor(x / 10 + 0.5), last)
end

local function new_chat()
	local text = Text.new()
	local sent, escaped = {}, 0
	local panel = {
		child = function(_, name) if name == "input_text" then return text end end,
		enter_text = function() end,
		h = function() return 24 end,
		world_y = function() return 0 end,
		world_bottom = function() return 100 end,
		w = function() return 300 end,
		rect = function(self, params)
			local r = { shown = false, shape = {} }
			function r:set_shape(...) self.shape = { ... } end
			function r:set_visible(v) self.shown = v end
			self._rects = self._rects or {}
			self._rects[params.name] = r
			return r
		end,
	}
	local orig_child = panel.child
	panel.child = function(self, name) return orig_child(self, name) or (self._rects and self._rects[name]) end
	function text:layer() return 1 end
	local chat = { _input_panel = panel, _typing_callback = 0 }
	chat._enter_callback = function() table.insert(sent, text:text()); text:set_text(""); text:set_selection(0, 0) end
	chat._esc_callback = function() escaped = escaped + 1 end
	chat._set_input_lines = function() end -- skip panel layout
	chat.update_caret = function() end
	chat.scroll_up = function() chat.scrolled = (chat.scrolled or 0) + 1 end
	chat.scroll_down = function() chat.scrolled = (chat.scrolled or 0) - 1 end
	chat.set_scroll_indicators = function() end
	return chat, text, sent
end

dofile(MOD .. "lua/editor.lua")
local CT = ChatTweaks

local Class = {}
Class.key_press = function() end
CT.patch(Class)

local function press(chat, key, mods)
	held = {}
	for m in (mods or ""):gmatch("[^+]+") do
		held[m == "ctrl" and "left ctrl" or m == "shift" and "left shift" or m == "alt" and "right alt" or m] = true
	end
	Class.key_press(chat, nil, Idstring(key))
	held = {}
end
local function type_text(chat, s) Class.enter_text(chat, nil, s) end
local function sel(text) local s, e = text:selection(); return s .. "-" .. e end

-- typing + Cyrillic word navigation
local chat, text, sent = new_chat()
type_text(chat, "Привіт, як справи")
check("typed", text:text(), "Привіт, як справи")
press(chat, "left", "ctrl")
check("ctrl+left to start of last word", sel(text), "11-11")
press(chat, "left", "ctrl")
check("ctrl+left again", sel(text), "8-8")
press(chat, "left", "ctrl")
check("ctrl+left over punctuation", sel(text), "6-6")
press(chat, "left", "ctrl")
check("ctrl+left to start", sel(text), "0-0")
press(chat, "right", "ctrl")
check("ctrl+right to next word start (punct run)", sel(text), "6-6")
press(chat, "right", "ctrl+shift")
check("ctrl+shift+right extends", sel(text), "6-8")
press(chat, "left")
check("left collapses to selection start", sel(text), "6-6")

-- ctrl+backspace deletes a Cyrillic word
chat, text = new_chat()
type_text(chat, "ґанок їжак")
press(chat, "backspace", "ctrl")
check("ctrl+backspace", text:text(), "ґанок ")
press(chat, "z", "ctrl")
check("undo ctrl+backspace", text:text(), "ґанок їжак")
press(chat, "y", "ctrl")
check("redo", text:text(), "ґанок ")

-- ctrl+delete
press(chat, "home")
press(chat, "delete", "ctrl")
check("ctrl+delete from start", text:text(), "")

-- select all, copy, cut, paste
chat, text = new_chat()
type_text(chat, "abc def")
press(chat, "a", "ctrl")
check("ctrl+a", sel(text), "0-7")
press(chat, "c", "ctrl")
check("ctrl+c", clipboard, "abc def")
press(chat, "x", "ctrl")
check("ctrl+x empties", text:text(), "")
clipboard = "line1\r\nline2\tend\1"
press(chat, "v", "ctrl")
check("ctrl+v normalizes", text:text(), "line1\nline2    end")
press(chat, "z", "ctrl")
check("undo paste", text:text(), "")

-- AltGr (ctrl+right alt) is not Ctrl
chat, text = new_chat()
type_text(chat, "abc")
press(chat, "a", "ctrl+alt")
check("altgr+a is not select all", sel(text), "3-3")

-- shift+enter newline, enter sends trimmed, home/end per line, up/down
chat, text, sent = new_chat()
type_text(chat, "перший")
press(chat, "enter", "shift")
type_text(chat, "другий")
check("shift+enter multiline", text:text(), "перший\nдругий")
press(chat, "home")
check("home on line 2", sel(text), "7-7")
press(chat, "end", "shift")
check("shift+end", sel(text), "7-13")
press(chat, "home")
press(chat, "up")
check("up moves to line 1", sel(text), "0-0")
press(chat, "up")
check("up on first line scrolls history", chat.scrolled, 1)
press(chat, "end", "ctrl")
press(chat, "enter", "shift")
press(chat, "enter")
check("enter sends trimmed", sent[1], "перший\nдругий")
check("input cleared", text:text(), "")

-- modifiers known only from the chat's own key events (keyboard polling reports nothing)
chat, text, sent = new_chat()
type_text(chat, "a")
Class.key_press(chat, nil, Idstring("left shift"))
press(chat, "enter")
check("event-tracked shift+enter", text:text(), "a\n")
check("trailing newline counts as a line", CT.line_count(text), 2)
Class.key_release(chat, nil, Idstring("left shift"))
Class.key_press(chat, nil, Idstring("left ctrl"))
press(chat, "a")
check("event-tracked ctrl+a", sel(text), "0-2")
Class.key_release(chat, nil, Idstring("left ctrl"))
press(chat, "enter")
check("enter after release sends", sent[1], "a")

-- mouse: click places caret, drag selects, double click selects a word
function Text:world_x() return 0 end
function Text:world_y() return 0 end
function Text:world_right() return 1000 end
function Text:world_bottom() return 100 end
chat, text = new_chat()
chat._input_panel.inside = function() return true end
type_text(chat, "hello world")
CT.mouse_input_press(chat, 20, 5)
check("click places caret", sel(text), "2-2")
CT.mouse_input_move(chat, 80, 5)
check("drag selects", sel(text), "2-8")
CT.mouse_input_release(chat)
CT.mouse_input_move(chat, 100, 5)
check("move after release does nothing", sel(text), "2-8")
CT.mouse_input_press(chat, 70, 5)
CT.mouse_input_press(chat, 70, 5)
check("double click selects word", sel(text), "6-11")

-- engine-style line breaks: trailing newlines still count as lines
chat, text = new_chat()
type_text(chat, "asds")
press(chat, "enter", "shift")
press(chat, "enter", "shift")
press(chat, "enter", "shift")
check("three shift+enters", text:text(), "asds\n\n\n")
check("four lines counted", CT.line_count(text), 4)
type_text(chat, "x")
check("typing after empty lines", text:text(), "asds\n\n\nx")
press(chat, "up")
check("up keeps column 0 on empty line", sel(text), "6-6")
press(chat, "home")
press(chat, "up")
press(chat, "up")
press(chat, "end")
check("end of first line", sel(text), "4-4")

-- ctrl+shift+left keeps extending on repeat
chat, text = new_chat()
type_text(chat, "one two three")
press(chat, "left", "ctrl+shift")
check("ctrl+shift+left 1", sel(text), "8-13")
press(chat, "left", "ctrl+shift")
check("ctrl+shift+left 2", sel(text), "4-13")
press(chat, "left", "ctrl+shift")
check("ctrl+shift+left 3", sel(text), "0-13")

-- box scrolls after CT.VISIBLE_LINES lines, following the caret
chat, text = new_chat()
for i = 1, 11 do type_text(chat, "l" .. i); press(chat, "enter", "shift") end
type_text(chat, "last")
check("12 lines", CT.line_count(text), 12)
check("scrolled to bottom", chat._ct_scroll, 7)
check("text moved up", text._y, -7 * 20)
check("scrollbar shown", chat._input_panel:child("ct_scroll_thumb").shown, true)
press(chat, "home", "ctrl")
check("ctrl+home scrolls to top", chat._ct_scroll, 0)
check("text back at top", text._y, 0)

-- character limit: overflow from a paste is dropped, typing stops at the limit
chat, text = new_chat()
clipboard = string.rep("x", 600)
press(chat, "v", "ctrl")
check("paste capped at MAX_CHARS", utf8.len(text:text()), CT.MAX_CHARS)
type_text(chat, "y")
check("typing at limit does nothing", utf8.len(text:text()), CT.MAX_CHARS)
press(chat, "enter", "shift")
check("shift+enter at limit does nothing", text:text():find("\n"), nil)
press(chat, "home")
type_text(chat, "z")
check("typing at start at limit is dropped", text:text():sub(1, 1), "x")
-- typed control chars dropped (Ctrl+V sends 0x16)
chat, text = new_chat()
type_text(chat, "\22")
check("control char ignored", text:text(), "")

-- esc
chat, text = new_chat()
type_text(chat, "abc")
press(chat, "esc")
check("esc clears", text:text(), "")

print(string.format("%d passed, %d failed", results.pass, results.fail))
for _, m in ipairs(results.msgs) do print(m) end
return results.fail
