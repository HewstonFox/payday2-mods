-- Chat Tweaks: a browser-like text editor for the game's chat input boxes.
-- Shared by the lobby/menu chat (ChatGui) and the in-heist chat (HUDChat, including VanillaHUD Plus's version).
--
-- The game's own InputUtils already has Ctrl+arrows and Ctrl+Backspace, but its word detection stops at the
-- first non-ASCII character, so it does nothing on Cyrillic text. This editor replaces the key handling with a
-- Unicode-aware one and adds what a normal text field has.
if _G.ChatTweaks then
	return
end

ChatTweaks = {}
local CT = ChatTweaks

-- Message length limit in characters. The game sends chat as one reliable network string with no declared
-- maximum (settings/network: send_chat_message), so this is a sane cap, not an engine limit.
CT.MAX_CHARS = 500
CT.VISIBLE_LINES = 5 -- the input box grows to this many lines, then scrolls
CT.UNDO_LIMIT = 100

CT.SELECTION_COLOR = Color.white -- input selection, drawn behind the (then dark) selected text like the game does
CT.EMPTY_LINE_SELECTION_W = 6
CT.HISTORY_SELECTION_COLOR = Color(1, 0.35, 0.75, 1) -- selected text in the chat history
CT.SCROLLBAR_W = 3
CT.SCROLLBAR_TRACK_COLOR = Color.white:with_alpha(0.15)
CT.SCROLLBAR_THUMB_COLOR = Color.white:with_alpha(0.6)

---------------------------------------------------------------------------------------------------------------
-- Keys and modifiers
---------------------------------------------------------------------------------------------------------------

local KEY_NAMES = {}
for _, name in ipairs({
	"backspace", "delete", "insert", "left", "right", "up", "down", "home", "end", "page up", "page down",
	"enter", "num enter", "esc", "a", "c", "v", "x", "y", "z",
}) do
	KEY_NAMES[Idstring(name):key()] = name
end

-- Keys that auto-repeat while held.
local REPEAT = {
	backspace = true, delete = true, left = true, right = true, up = true, down = true, z = true, y = true, v = true,
}

-- Modifier keys, as delivered to the chat's own key_press/key_release callbacks.
local MODIFIER_NAMES = {}
for _, name in ipairs({ "left shift", "right shift", "left ctrl", "right ctrl", "left alt", "right alt" }) do
	MODIFIER_NAMES[Idstring(name):key()] = name
end

local function key_down(name)
	local ok, down = pcall(function()
		local kb = Input:keyboard()
		return kb and kb:down(Idstring(name))
	end)
	return ok and down == true
end

-- Held modifiers come from two sources: the keyboard state (what the game's own InputUtils uses) and the
-- modifier key events the chat panel itself receives. Either one is enough.
-- AltGr is Left Ctrl + Right Alt on Windows and types letters (ґ on some Ukrainian layouts),
-- so Ctrl only counts as Ctrl when no Alt is held.
function CT.modifiers(chat)
	local held = chat and chat._ct_held or {}
	local function down(name)
		return held[name] or key_down(name)
	end
	local alt = down("left alt") or down("right alt")
	local ctrl = (down("left ctrl") or down("right ctrl")) and not alt
	local shift = down("left shift") or down("right shift")
	return ctrl, shift
end

---------------------------------------------------------------------------------------------------------------
-- UTF-8 helpers. Positions are caret positions 0..n; the character right of position p is chars[p + 1].
---------------------------------------------------------------------------------------------------------------

local function chars(s)
	local t = {}
	for c in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		t[#t + 1] = c
	end
	return t
end

local function join(t, from_pos, to_pos)
	if to_pos <= from_pos then
		return ""
	end
	return table.concat(t, "", from_pos + 1, to_pos)
end

-- 0 = whitespace, 1 = ASCII punctuation, 2 = word (letters, digits, any non-ASCII character).
local function class_of(c)
	if c:find("^%s$") then
		return 0
	elseif #c == 1 and c:find("^%p$") and c ~= "_" then
		return 1
	end
	return 2
end

-- Ctrl+Left: skip whitespace, then the run of same-class characters.
local function word_left(t, p)
	while p > 0 and class_of(t[p]) == 0 do
		p = p - 1
	end
	if p > 0 then
		local cls = class_of(t[p])
		while p > 0 and class_of(t[p]) == cls do
			p = p - 1
		end
	end
	return p
end

-- Ctrl+Right (Windows style): skip the current run, then whitespace, landing at the start of the next word.
local function word_right(t, p)
	local n = #t
	if p < n then
		local cls = class_of(t[p + 1])
		if cls ~= 0 then
			while p < n and class_of(t[p + 1]) == cls do
				p = p + 1
			end
		end
		while p < n and class_of(t[p + 1]) == 0 do
			p = p + 1
		end
	end
	return p
end

local function clean_typed(s)
	return (s:gsub("[%z\1-\31\127]", ""))
end

local function clean_pasted(s)
	s = s:gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("\t", "    ")
	return (s:gsub("[%z\1-\9\11-\31\127]", ""))
end

---------------------------------------------------------------------------------------------------------------
-- Editor state per chat object
---------------------------------------------------------------------------------------------------------------

function CT.input_text(chat)
	return chat._input_panel and chat._input_panel:child("input_text")
end

-- anchor/caret track the selection direction, which the Text object itself does not expose reliably.
function CT.state(chat, text)
	local st = chat._ct_state
	if not st then
		st = { anchor = 0, caret = 0, undo = {}, redo = {}, last = nil }
		chat._ct_state = st
	end
	local s, e = text:selection()
	if math.min(st.anchor, st.caret) ~= s or math.max(st.anchor, st.caret) ~= e then
		st.anchor, st.caret = s, e
	end
	return st
end

local function apply_selection(st, text)
	text:set_selection(math.min(st.anchor, st.caret), math.max(st.anchor, st.caret))
end

local function snapshot(st, text)
	return { text = text:text(), anchor = st.anchor, caret = st.caret }
end

-- kind groups consecutive edits of the same kind into one undo step (typing a word, holding backspace).
local function push_undo(st, text, kind)
	if kind and kind == st.last then
		return
	end
	table.insert(st.undo, snapshot(st, text))
	if #st.undo > CT.UNDO_LIMIT then
		table.remove(st.undo, 1)
	end
	st.redo = {}
	st.last = kind
end

local function restore(st, text, snap)
	text:set_text(snap.text)
	st.anchor, st.caret = snap.anchor, snap.caret
	apply_selection(st, text)
	st.last = nil
end

---------------------------------------------------------------------------------------------------------------
-- Lines
---------------------------------------------------------------------------------------------------------------

-- Our own model of the visual lines: { {first, last}, ... } with positions 0..n, "last" excluding the "\n".
-- Hard breaks come from "\n" in the text. Word-wrap breaks come from the engine's line_breaks(), which is
-- unreliable around "\n": it lists the "\n" character itself as the start of the next line, and lists nothing
-- for trailing empty lines until some text follows them.
function CT.lines(text)
	local t = chars(text:text())
	local n = #t
	local wraps = {}
	for _, b in ipairs(text:line_breaks()) do
		if b > 0 and b < n and t[b + 1] ~= "\n" and t[b] ~= "\n" then
			wraps[b] = true
		end
	end
	local lines, start = {}, 0
	for p = 0, n do
		if wraps[p] and p > start then
			table.insert(lines, { start, p })
			start = p
		end
		if p < n and t[p + 1] == "\n" then
			table.insert(lines, { start, p })
			start = p + 1
		end
	end
	table.insert(lines, { start, n })
	return lines, t
end

function CT.line_count(text)
	return #CT.lines(text)
end

local function line_index(lines, p)
	local idx = 1
	for i, line in ipairs(lines) do
		if line[1] <= p then
			idx = i
		end
	end
	return idx
end

-- World y of the top of visual line i. Multi-line input is top-aligned (see CT.resize), one line is centred.
function CT.line_top(text, i, count)
	local line_h = text:line_height()
	if count > 1 then
		return text:world_y() + (i - 1) * line_h
	end
	return text:world_y() + math.max(0, (text:h() - line_h) / 2)
end

---------------------------------------------------------------------------------------------------------------
-- Editing helpers and input box layout
---------------------------------------------------------------------------------------------------------------

-- Over the character limit: drop the overflow just before the caret, i.e. the end of what was just typed or
-- pasted, like a browser's maxlength.
local function enforce_max_chars(chat, text)
	local n = utf8.len(text:text())
	if n > CT.MAX_CHARS then
		local _, e = text:selection()
		local from = math.max(0, e - (n - CT.MAX_CHARS))
		text:set_selection(from, e)
		text:replace_text("")
	end
end

-- The box grows to CT.VISIBLE_LINES lines; beyond that the text scrolls inside it (panels clip their children)
-- so the line with the caret stays visible.
function CT.resize(chat, text)
	local lines = CT.lines(text)
	local total = #lines
	local visible = math.min(total, CT.VISIBLE_LINES)
	local line_h = text:line_height()

	-- Top-align multi-line text so empty trailing lines (which the engine doesn't lay out yet) don't shift it.
	pcall(function()
		text:set_vertical(total > 1 and "top" or "center")
	end)

	-- Scroll so the caret's line is inside the visible window.
	local st = chat._ct_state
	local caret = st and st.caret or select(2, text:selection())
	local caret_line = line_index(lines, caret)
	local scroll = chat._ct_scroll or 0
	if caret_line - 1 < scroll then
		scroll = caret_line - 1
	elseif caret_line > scroll + visible then
		scroll = caret_line - visible
	end
	scroll = math.max(0, math.min(scroll, total - visible))
	chat._ct_scroll = scroll

	local panel = chat._input_panel
	if chat._set_input_lines then
		chat:_set_input_lines(visible) -- VanillaHUD Plus HUDChat lays the box out for the visible lines
	elseif chat._ct_lines ~= visible then
		chat._ct_lines = visible
		chat._ct_base_h = chat._ct_base_h or panel:h()
		local base_h = chat._ct_base_h
		local h = visible <= 1 and base_h or math.ceil(visible * line_h + (base_h - line_h))

		panel:set_h(h)
		panel:set_y(panel:parent():h() - h)

		local say = panel:child("say")
		if say then
			say:set_h(base_h)
			say:set_top(0)
		end
		local bg = panel:child("input_bg")
		if bg then
			bg:set_h(h)
		end
		local focus_indicator = panel:child("focus_indicator")
		if focus_indicator then
			focus_indicator:set_shape(text:x(), 0, text:w(), h)
		end
		if chat._layout_output_panel then
			chat:_layout_output_panel()
		end
	end

	-- The text object holds every line; only the window [scroll, scroll + visible) shows through the panel.
	if total > visible or scroll > 0 or chat._ct_text_scrolled then
		local pad = visible > 1 and 0 or math.max(0, panel:h() - line_h)
		text:set_h(math.max(panel:h(), total * line_h + pad))
		text:set_y(-scroll * line_h)
		chat._ct_text_scrolled = total > visible
	elseif not chat._set_input_lines then
		text:set_h(panel:h())
		text:set_y(0)
	end

	CT.update_scrollbar(chat, text, total, visible, scroll)
end

-- Thin scrollbar at the right edge of the box, shown only while the text is longer than the box.
function CT.update_scrollbar(chat, text, total, visible, scroll)
	local panel = chat._input_panel
	local track, thumb = panel:child("ct_scroll_track"), panel:child("ct_scroll_thumb")
	if total <= visible then
		if track then
			track:set_visible(false)
			thumb:set_visible(false)
		end
		return
	end
	if not track then
		local layer = text:layer() + 2
		track = panel:rect({ name = "ct_scroll_track", color = CT.SCROLLBAR_TRACK_COLOR, layer = layer })
		thumb = panel:rect({ name = "ct_scroll_thumb", color = CT.SCROLLBAR_THUMB_COLOR, layer = layer + 1 })
	end
	local h = panel:h()
	local x = panel:w() - CT.SCROLLBAR_W
	track:set_shape(x, 0, CT.SCROLLBAR_W, h)
	thumb:set_shape(x, math.floor(h * scroll / total), CT.SCROLLBAR_W, math.max(4, math.floor(h * visible / total)))
	track:set_visible(true)
	thumb:set_visible(true)
end

local function after_edit(chat, text, st)
	enforce_max_chars(chat, text)
	-- Keep the selection direction (anchor vs caret) unless the edit actually moved the selection.
	local s, e = text:selection()
	if math.min(st.anchor, st.caret) ~= s or math.max(st.anchor, st.caret) ~= e then
		st.anchor, st.caret = s, e
	end
	CT.resize(chat, text)
end

---------------------------------------------------------------------------------------------------------------
-- Line-aware navigation
---------------------------------------------------------------------------------------------------------------

local function line_bounds(text, t, p)
	local lines = CT.lines(text)
	local line = lines[line_index(lines, p)]
	local first, last = line[1], line[2]
	-- A word-wrapped line ends in the space it wrapped at; End stops before it.
	if last > first and last < #t and t[last + 1] ~= "\n" and class_of(t[last]) == 0 then
		last = last - 1
	end
	return first, last
end

-- Returns the position one visual line up/down (same column; the chat font is monospace), or nil.
local function vertical(text, t, p, dir)
	local lines = CT.lines(text)
	local i = line_index(lines, p)
	local target = lines[i + dir]
	if not target then
		return nil
	end
	local column = p - lines[i][1]
	return math.min(target[1] + column, target[2])
end

---------------------------------------------------------------------------------------------------------------
-- Key handling. Returns true (handled), false (not ours), or an action string for the chat object.
---------------------------------------------------------------------------------------------------------------

function CT.handle_key(chat, k)
	local name = k and KEY_NAMES[k:key()]
	if not name then
		return false
	end

	local text = CT.input_text(chat)
	local st = CT.state(chat, text)
	local ctrl, shift = CT.modifiers(chat)
	local t = chars(text:text())
	local n = #t
	local lo, hi = math.min(st.anchor, st.caret), math.max(st.anchor, st.caret)

	local function move(p, extend)
		if extend then
			st.caret = p
		else
			st.anchor, st.caret = p, p
		end
		st.last = nil
	end

	local function remove(from_pos, to_pos, kind)
		push_undo(st, text, kind)
		text:set_selection(from_pos, to_pos)
		text:replace_text("")
		st.anchor, st.caret = from_pos, from_pos
	end

	if name == "left" or name == "right" then
		local p
		if ctrl then
			p = name == "left" and word_left(t, st.caret) or word_right(t, st.caret)
		elseif not shift and lo ~= hi then
			p = name == "left" and lo or hi -- collapse the selection like a browser
		else
			p = math.max(0, math.min(n, st.caret + (name == "left" and -1 or 1)))
		end
		move(p, shift)
	elseif name == "home" or name == "end" then
		local p
		if ctrl then
			p = name == "home" and 0 or n
		else
			local first, last = line_bounds(text, t, st.caret)
			p = name == "home" and first or last
		end
		move(p, shift)
	elseif name == "up" or name == "down" then
		local p = vertical(text, t, st.caret, name == "up" and -1 or 1)
		if not p then
			apply_selection(st, text)
			return name == "up" and "scroll_up" or "scroll_down"
		end
		move(p, shift)
	elseif name == "page up" or name == "page down" then
		return false
	elseif name == "backspace" then
		if lo ~= hi then
			remove(lo, hi, nil)
		elseif lo > 0 then
			remove(ctrl and word_left(t, lo) or lo - 1, lo, ctrl and nil or "backspace")
		end
	elseif name == "delete" then
		if lo ~= hi then
			remove(lo, hi, nil)
		elseif hi < n then
			push_undo(st, text, ctrl and nil or "delete")
			text:set_selection(hi, ctrl and word_right(t, hi) or hi + 1)
			text:replace_text("")
			st.anchor, st.caret = hi, hi
		end
	elseif name == "a" and ctrl then
		st.anchor, st.caret = 0, n
		st.last = nil
	elseif (name == "c" and ctrl) or (name == "insert" and ctrl and not shift) then
		if lo ~= hi then
			Application:set_clipboard(join(t, lo, hi))
		elseif CT.copy_history then
			CT.copy_history(chat)
		end
	elseif name == "x" and ctrl then
		if lo ~= hi then
			Application:set_clipboard(join(t, lo, hi))
			remove(lo, hi, nil)
		end
	elseif (name == "v" and ctrl) or (name == "insert" and shift and not ctrl) then
		local clip = Application:get_clipboard()
		clip = type(clip) == "string" and clean_pasted(clip) or ""
		if clip ~= "" then
			push_undo(st, text, nil)
			apply_selection(st, text)
			text:replace_text(clip)
			st.anchor, st.caret = text:selection()
		end
	elseif (name == "z" and ctrl and not shift) then
		local snap = table.remove(st.undo)
		if snap then
			table.insert(st.redo, snapshot(st, text))
			restore(st, text, snap)
		end
	elseif (name == "y" and ctrl) or (name == "z" and ctrl and shift) then
		local snap = table.remove(st.redo)
		if snap then
			table.insert(st.undo, snapshot(st, text))
			restore(st, text, snap)
		end
	elseif name == "enter" or name == "num enter" then
		if not shift then
			return "enter"
		end
		if utf8.len(text:text()) < CT.MAX_CHARS or lo ~= hi then
			push_undo(st, text, nil)
			apply_selection(st, text)
			text:replace_text("\n")
			st.anchor, st.caret = text:selection()
		end
	elseif name == "esc" then
		return "esc"
	else
		return false
	end

	apply_selection(st, text)
	after_edit(chat, text, st)
	return true
end

-- Runs a key and performs the resulting chat action. Returns false if the key was not handled.
function CT.dispatch(chat, k)
	local result = CT.handle_key(chat, k)
	local text = CT.input_text(chat)

	if result == "enter" then
		-- Trailing blank lines/spaces would only make an empty-looking message.
		local trimmed = text:text():gsub("%s+$", "")
		if trimmed ~= text:text() then
			text:set_text(trimmed)
		end
		chat._ct_state = nil
		if chat._enter_callback and type(chat._enter_callback) ~= "number" then
			chat._enter_callback()
		end
		CT.resize(chat, text)
	elseif result == "esc" then
		text:set_text("")
		text:set_selection(0, 0)
		chat._ct_state = nil
		CT.resize(chat, text)
		if chat._esc_callback and type(chat._esc_callback) ~= "number" then
			chat._esc_callback()
		end
	elseif result == "scroll_up" or result == "scroll_down" then
		local up = result == "scroll_up"
		if chat._change_line_offset then
			chat:_change_line_offset(up and 1 or -1) -- VanillaHUD Plus
		elseif up then
			chat:scroll_up()
			chat:set_scroll_indicators()
		else
			chat:scroll_down()
			chat:set_scroll_indicators()
		end
	elseif result == false then
		return false
	end

	if alive(text) then
		chat:update_caret()
	end
	return true, result
end

---------------------------------------------------------------------------------------------------------------
-- Selection highlight. The engine's caret rect covers only one line of a selection, so multi-line selections
-- are drawn as one rect per visual line (a short bar for an empty line), behind the text.
---------------------------------------------------------------------------------------------------------------

local function selection_rects(chat)
	chat._ct_sel_rects = chat._ct_sel_rects or {}
	return chat._ct_sel_rects
end

local function hide_selection(chat)
	for _, r in ipairs(chat._ct_sel_rects or {}) do
		if alive(r) then
			r:set_visible(false)
		end
	end
end

function CT.draw_selection(chat, text, caret, s, e)
	hide_selection(chat)
	if s == e or not chat._focus then
		return
	end

	local lines, t = CT.lines(text)
	local line_h = text:line_height()
	local panel = chat._input_panel
	local rects = selection_rects(chat)
	local boxes = {}

	for i, line in ipairs(lines) do
		local first, last = line[1], line[2]
		local a, b = math.max(s, first), math.min(e, last)
		local y = CT.line_top(text, i, #lines)
		if a < b then
			text:set_selection(a, b)
			local x, _, w = text:selection_rect()
			table.insert(boxes, { x, y, w })
		elseif first == last and s <= first and e > first then
			-- An empty line whose "\n" is selected: a short bar, like a browser.
			table.insert(boxes, { text:world_x(), y, CT.EMPTY_LINE_SELECTION_W })
		end
	end
	text:set_selection(s, e)

	for i, box in ipairs(boxes) do
		local r = rects[i]
		if not alive(r) then
			r = panel:rect({ name = "ct_sel_" .. i, color = CT.SELECTION_COLOR, layer = text:layer() - 1 })
			rects[i] = r
		end
		r:set_world_shape(box[1], box[2], math.max(box[3], 2), line_h)
		r:set_visible(true)
	end
	-- The engine's own one-line highlight is the caret rect; hide it while our rects show the selection.
	if alive(caret) then
		caret:set_size(0, 0)
	end
end

---------------------------------------------------------------------------------------------------------------
-- Mouse in the input box: click places the caret, Shift+click extends, drag selects, double click selects a word.
-- x, y are world coordinates. Return true when the event was used.
---------------------------------------------------------------------------------------------------------------

-- Clamped to the visible part of the box; dragging past its top/bottom edge moves the caret there and the box
-- scrolls to follow (CT.resize).
local function index_at(chat, text, x, y)
	local panel = chat._input_panel
	local cx = math.max(text:world_x(), math.min(x, text:world_right() - 1))
	local top, bottom = math.max(text:world_y(), panel:world_y()), math.min(text:world_bottom(), panel:world_bottom())
	local line_h = text:line_height()
	if y < panel:world_y() then
		top = top - line_h
	elseif y >= panel:world_bottom() then
		bottom = bottom + line_h
	end
	local cy = math.max(math.max(text:world_y(), top), math.min(y, math.min(text:world_bottom(), bottom) - 1))
	return text:point_to_index(cx, cy)
end

function CT.mouse_input_press(chat, x, y)
	local text = CT.input_text(chat)
	if not alive(text) or not chat._input_panel:inside(x, y) then
		return false
	end
	local st = CT.state(chat, text)
	local p = index_at(chat, text, x, y)
	local _, shift = CT.modifiers(chat)
	local now = os.clock()

	if not shift and st.last_click and now - st.last_click.t < 0.35 and st.last_click.p == p then
		-- Double click: select the run of same-class characters (word, punctuation or spaces) under the cursor.
		local t = chars(text:text())
		local ref = t[p + 1] or t[p]
		if ref then
			local cls = class_of(ref)
			local s, e = p, p
			while s > 0 and class_of(t[s]) == cls do
				s = s - 1
			end
			while e < #t and class_of(t[e + 1]) == cls do
				e = e + 1
			end
			st.anchor, st.caret = s, e
		end
		st.last_click = nil
	else
		if shift then
			st.caret = p
		else
			st.anchor, st.caret = p, p
		end
		st.mouse_drag = true
		st.last_click = { t = now, p = p }
	end
	st.last = nil
	apply_selection(st, text)
	CT.resize(chat, text)
	chat:update_caret()
	return true
end

function CT.mouse_input_move(chat, x, y)
	local st = chat._ct_state
	local text = CT.input_text(chat)
	if not st or not st.mouse_drag or not alive(text) then
		return false
	end
	st.caret = index_at(chat, text, x, y)
	apply_selection(st, text)
	CT.resize(chat, text)
	chat:update_caret()
	return true
end

function CT.mouse_input_release(chat)
	local st = chat._ct_state
	if st and st.mouse_drag then
		st.mouse_drag = false
		return true
	end
	return false
end

---------------------------------------------------------------------------------------------------------------
-- Chat font: Chat Tweaks' own font (fonts/chattweaks/chat, built by scripts/build_chat_font.py) with wide Unicode
-- and one-colour emoji. It is used only for chat text, under its own asset path, so it never clashes with mods that
-- replace the game's fonts. If it can't be loaded, chat keeps the game font.
---------------------------------------------------------------------------------------------------------------

CT.FONT = "fonts/chattweaks/chat"

function CT.chat_font()
	if CT._font_ok == nil then
		local ok, err = pcall(function()
			local name = Idstring(CT.FONT)
			local ids_font, ids_texture = Idstring("font"), Idstring("texture")
			if DB and DB.has and not (DB:has(ids_font, name) and DB:has(ids_texture, name)) then
				error("font asset not registered")
			end
			local dyn = managers.dyn_resource
			local pkg = DynamicResourceManager.DYN_RESOURCES_PACKAGE
			if not dyn:is_resource_ready(ids_texture, name, pkg) then
				dyn:load(ids_texture, name, pkg, nil)
			end
			if not dyn:is_resource_ready(ids_font, name, pkg) then
				dyn:load(ids_font, name, pkg, nil)
			end
			if not (dyn:is_resource_ready(ids_texture, name, pkg) and dyn:is_resource_ready(ids_font, name, pkg)) then
				error("font not ready after load")
			end
		end)
		CT._font_ok = ok
		log("[Chat Tweaks] chat font " .. (ok and "loaded" or ("not used: " .. tostring(err))))
	end
	return CT._font_ok and CT.FONT or nil
end

-- Runs fn with tweak_data.menu.pd2_small_font pointing at the chat font, so every Text the chat code creates
-- inside it (input box, "SAY:", messages) uses the chat font and lays out with its metrics.
function CT.with_chat_font(fn, ...)
	local font = tweak_data and tweak_data.menu and CT.chat_font()
	if not font then
		return fn(...)
	end
	local menu = tweak_data.menu
	local old = menu.pd2_small_font
	menu.pd2_small_font = font
	local result = { pcall(fn, ...) }
	menu.pd2_small_font = old
	if not result[1] then
		error(result[2], 0)
	end
	return unpack(result, 2)
end

local function wrap_with_chat_font(class, method)
	local orig = class[method]
	if not orig then
		return
	end
	class[method] = function(...)
		return CT.with_chat_font(orig, ...)
	end
end

---------------------------------------------------------------------------------------------------------------
-- Patching a chat class (ChatGui or HUDChat)
---------------------------------------------------------------------------------------------------------------

function CT.patch(class)
	if not class or class._ct_patched then
		return
	end
	class._ct_patched = true

	-- Everything that creates chat Text objects (VanillaHUD Plus adds _create_output_panel).
	for _, method in ipairs({ "init", "_create_input_panel", "_create_output_panel", "receive_message" }) do
		wrap_with_chat_font(class, method)
	end

	local orig_key_press = class.key_press

	-- Errors inside engine key/text callbacks are not logged by the game; log them ourselves.
	local function guarded(name, fn)
		return function(...)
			local ok, err = pcall(fn, ...)
			if not ok then
				log("[Chat Tweaks] ERROR in " .. name .. ": " .. tostring(err))
			end
			return err
		end
	end

	local function enter_text_impl(self, o, s)
		if managers.hud and managers.hud:showing_stats_screen() then
			return
		end
		if self._skip_first then
			self._skip_first = false
			return
		end
		s = type(s) == "string" and clean_typed(s) or ""
		if s == "" then
			return
		end

		local text = CT.input_text(self)
		local st = CT.state(self, text)
		if type(self._typing_callback) ~= "number" then
			self._typing_callback()
		end
		push_undo(st, text, s:find("^%s+$") and "space" or "type")
		text:replace_text(s)
		after_edit(self, text, st)
		self:update_caret()
	end
	class.enter_text = guarded("enter_text", enter_text_impl)

	local function key_press_impl(self, o, k)
		local modifier = k and MODIFIER_NAMES[k:key()]
		if modifier then
			self._ct_held = self._ct_held or {}
			self._ct_held[modifier] = true
			return
		end

		if self._skip_first then
			return orig_key_press(self, o, k)
		end

		if not self._enter_text_set then
			self._input_panel:enter_text(callback(self, self, "enter_text"))
			self._enter_text_set = true
		end

		local text = CT.input_text(self)
		self._key_pressed = k
		text:stop()

		local handled, result = CT.dispatch(self, k)
		if not handled then
			return orig_key_press(self, o, k)
		end

		local name = KEY_NAMES[k:key()]
		if REPEAT[name] and result ~= "enter" and result ~= "esc" and alive(text) then
			text:animate(function()
				wait(0.5)
				while self._key_pressed == k and alive(text) do
					local ok, err = pcall(CT.dispatch, self, k)
					if not ok then
						log("[Chat Tweaks] ERROR in key repeat: " .. tostring(err))
						break
					end
					wait(0.035)
				end
			end)
		end
	end
	class.key_press = guarded("key_press", key_press_impl)

	-- Our key_press runs its own repeat loop; keep the original from double-handling keys.
	function class:update_key_down(o, k)
	end

	-- After the game positions the caret: draw our selection highlight and fix the caret after a "\n".
	local orig_update_caret = class.update_caret
	if orig_update_caret then
		function class:update_caret(...)
			local result = orig_update_caret(self, ...)
			local text = CT.input_text(self)
			local caret = self._input_panel and self._input_panel:child("caret")
			if alive(text) and alive(caret) and self._focus then
				local s, e = text:selection()
				local str = text:text()
				local n = utf8.len(str)
				local ok, err = pcall(CT.draw_selection, self, text, caret, s, e)
				if not ok then
					log("[Chat Tweaks] ERROR in draw_selection: " .. tostring(err))
				end
				-- Right after a "\n" the engine draws the caret on the wrong line (it treats the "\n" as the
				-- first character of the next line, and has no line at all for trailing empty lines).
				if s == e and s > 0 and n > 0 then
					local lines, t = CT.lines(text)
					if t[s] == "\n" then
						local i = line_index(lines, s)
						caret:set_world_position(text:world_x(), CT.line_top(text, i, #lines) + 2)
					end
				end
			end
			return result
		end
	end

	local orig_key_release = class.key_release
	function class:key_release(o, k, ...)
		local modifier = k and MODIFIER_NAMES[k:key()]
		if modifier and self._ct_held then
			self._ct_held[modifier] = nil
		end
		if orig_key_release then
			return orig_key_release(self, o, k, ...)
		end
	end

	-- A fresh focus starts with a clean undo history.
	if class._on_focus then
		local orig_on_focus = class._on_focus
		function class:_on_focus(...)
			if not self._focus then
				self._ct_state = nil
				self._ct_held = nil
			end
			return orig_on_focus(self, ...)
		end
	end
end
