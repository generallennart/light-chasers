extends Control
## Flight School HUD: one instruction card at the top centre, key caps inline,
## a ring when a step takes time, a marker on the thing in the world (or an
## arrow at the screen edge), "why" cards, the chapter-done panel and the
## tutorial menu (F10). Colours from the clarity palette (deutan/protan safe):
## sky blue = you/done, pale = the thing to look at, white text.

const EconHud := preload("res://scripts/economy/econ_hud.gd")
const C_PANEL := Color(0.05, 0.07, 0.12, 0.88)
const C_EDGE := Color("8ccbff")
const C_DONE := Color("8ccbff")
const C_LOOK := Clarity.ACT
const C_DIM := Color(1, 1, 1, 0.62)
const CARD_W := 680.0

var tut: Node
var _card: PanelContainer
var _card_box: VBoxContainer
var _header: Label
var _count: Label
var _line: HFlowContainer
var _hint: Label
var _ring: Control
var _bar: Control
var _why: PanelContainer
var _why_title: Label
var _why_text: Label
var _why_btn: Button
var _menu: PanelContainer
var _done_panel: PanelContainer
var _done_title: Label
var _done_text: Label
var _done_next: Button
var _done_builder: Button
var _done_again: Button
var _done_drill: Button
var _done_at := 0
## The end panel comes up while you still fire and hold SPACE: no button of it
## listens before this many seconds.
const DONE_REST := 0.8
var _marker: Control
var _toast: Label

var _progress := -1.0
var _where: Variant = null
var _label_now := Callable()
var _label := ""
var _ring_marker := true
var _done_flash := 0.0
var _steps := 1
var _index := 0
var _time := 0.0
var _hint_text := ""


func _ready() -> void:
	process_priority = 50   # after the player controller lays out its HUD
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker = Control.new()
	_marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker.draw.connect(_draw_marker)
	add_child(_marker)
	_build_card()
	_build_why()
	_build_menu()
	_build_done()


func _panel_style(edge: Color, top := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_PANEL
	sb.border_color = edge
	sb.set_border_width_all(2)
	sb.border_width_top = top if top > 0 else 2
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 8
	return sb


func _build_card() -> void:
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", _panel_style(C_EDGE, 4))
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_card.add_child(row)
	_ring = Control.new()
	_ring.custom_minimum_size = Vector2(46, 46)
	_ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ring.draw.connect(_draw_ring)
	row.add_child(_ring)
	_card_box = VBoxContainer.new()
	_card_box.add_theme_constant_override("separation", 6)
	_card_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_card_box)
	var head := HBoxContainer.new()
	_card_box.add_child(head)
	_header = Label.new()
	_header.add_theme_font_size_override("font_size", 15)
	_header.add_theme_color_override("font_color", C_EDGE)
	_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_header)
	_count = Label.new()
	_count.add_theme_font_size_override("font_size", 15)
	_count.add_theme_color_override("font_color", C_DIM)
	head.add_child(_count)
	_bar = Control.new()
	_bar.custom_minimum_size = Vector2(0, 4)
	_bar.draw.connect(_draw_bar)
	_card_box.add_child(_bar)
	_line = HFlowContainer.new()
	_line.add_theme_constant_override("h_separation", 7)
	_line.add_theme_constant_override("v_separation", 6)
	_card_box.add_child(_line)
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	_hint.add_theme_font_size_override("font_size", 18)
	_hint.add_theme_color_override("font_color", C_LOOK.lerp(Color.WHITE, 0.35))
	_hint.visible = false
	_card_box.add_child(_hint)
	_toast = Label.new()
	_toast.add_theme_font_size_override("font_size", 13)
	_toast.add_theme_color_override("font_color", Color(1, 1, 1, 0.4))
	_toast.text = "F10  menu: skip a step, restart, leave"
	_card_box.add_child(_toast)


func _build_why() -> void:
	_why = PanelContainer.new()
	_why.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_why.add_theme_stylebox_override("panel", _panel_style(C_LOOK, 5))
	_why.visible = false
	add_child(_why)
	_why.add_to_group("mouse_page")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	_why.add_child(v)
	_why_title = Label.new()
	_why_title.add_theme_font_size_override("font_size", 30)
	_why_title.add_theme_color_override("font_color", C_LOOK)
	v.add_child(_why_title)
	_why_text = Label.new()
	_why_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_why_text.custom_minimum_size = Vector2(620, 0)
	_why_text.add_theme_font_size_override("font_size", 21)
	v.add_child(_why_text)
	_why_btn = Button.new()
	_why_btn.text = "Continue   [Enter]"
	_why_btn.custom_minimum_size = Vector2(0, 48)
	_why_btn.add_theme_font_size_override("font_size", 20)
	_why_btn.pressed.connect(func(): tut.card_continue())
	v.add_child(_why_btn)


func _menu_button(box: Container, text: String, f: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 44)
	b.add_theme_font_size_override("font_size", 19)
	b.pressed.connect(f)
	box.add_child(b)
	return b


func _build_menu() -> void:
	_menu = PanelContainer.new()
	_menu.add_theme_stylebox_override("panel", _panel_style(C_EDGE, 5))
	_menu.visible = false
	add_child(_menu)
	_menu.add_to_group("mouse_page")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_menu.add_child(v)
	var t := Label.new()
	t.text = "FLIGHT SCHOOL"
	t.add_theme_font_size_override("font_size", 26)
	v.add_child(t)
	_menu_button(v, "Resume", func(): toggle_menu())
	_menu_button(v, "Skip this step", func(): toggle_menu(); tut.skip_step())
	_menu_button(v, "Restart Flight School", func(): tut.restart_chapter())
	_menu_button(v, "Main menu", func(): tut.to_menu())


func _build_done() -> void:
	_done_panel = PanelContainer.new()
	_done_panel.add_theme_stylebox_override("panel", _panel_style(C_DONE, 6))
	_done_panel.visible = false
	add_child(_done_panel)
	_done_panel.add_to_group("mouse_page")
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_done_panel.add_child(v)
	_done_title = Label.new()
	_done_title.add_theme_font_size_override("font_size", 34)
	_done_title.add_theme_color_override("font_color", C_DONE)
	_done_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_done_title)
	_done_text = Label.new()
	_done_text.autowrap_mode = TextServer.AUTOWRAP_WORD
	_done_text.custom_minimum_size = Vector2(560, 0)
	_done_text.add_theme_font_size_override("font_size", 20)
	_done_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_done_text)
	var rested := func(f: Callable) -> Callable:
		return func():
			if Time.get_ticks_msec() - _done_at >= int(DONE_REST * 1000.0):
				f.call()
	_done_drill = _menu_button(v, "Next drill", rested.call(func(): tut.next_drill()))
	_done_drill.visible = false
	_done_next = _menu_button(v, "Keep playing", rested.call(func(): tut.keep_playing()))
	_done_builder = _menu_button(v, "Build your own ship", rested.call(func(): tut.to_builder()))
	_done_again = _menu_button(v, "Play this drill again", rested.call(func(): tut.restart_chapter()))
	_done_again.visible = false
	_menu_button(v, "Back to the menu", rested.call(func(): tut.to_menu()))


# --- Called by the director -------------------------------------------------------------

func set_chapter(i: int, title: String, steps: int) -> void:
	_header.text = ("TRAINING  ·  %s" if not tut.course.is_empty() else "FLIGHT SCHOOL  ·  %s") % title
	_steps = maxi(1, steps)


## [the count at the card's head, its words] for step `i`. Where goals are
## numbered ("#n" in their words), head and words both count goals; the start
## and the end are none (vision, 29 Dec: "8" in the words, "9 / 10" at the head).
static func with_count(steps: Array, i: int, total: int) -> Array:
	var words := str(steps[i].get("text", "")) if i < steps.size() else ""
	var goals := range(steps.size()).filter(func(k): return "#n" in str(steps[k].get("text", "")))
	if goals.is_empty():
		return ["%d / %d" % [i + 1, total], words]
	var n := goals.find(i) + 1
	return ["%d / %d" % [n, goals.size()] if n > 0 else "", words.replace("#n", str(n))]


func show_step(i: int, st: Dictionary) -> void:
	_index = i
	_progress = -1.0
	_done_flash = 0.0
	# A label may be a function: the light can lead you by stages.
	_spot = 0
	_label_now = st.label if st.get("label") is Callable else Callable()
	_label = str(_label_now.call()) if _label_now.is_valid() else str(st.get("label", ""))
	_ring_marker = str(st.get("marker_style", "ring")) == "ring"
	_hint_text = _plain(str(st.get("hint", "")))
	_hint.visible = false
	_hint.text = _hint_text
	var said := with_count(tut.steps if tut else [], i, _steps)
	_count.text = said[0]
	var is_card: bool = st.get("card", false)
	_why.visible = is_card
	_card.visible = not is_card
	if is_card:
		_why_title.text = str(st.get("title", ""))
		_why_text.text = _plain(str(st.text))
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_why_btn.grab_focus.call_deferred()
	else:
		_fill_line(said[1])
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not _menu.visible:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_ring.visible = st.has("progress")
	_bar.queue_redraw()
	(_card.get_theme_stylebox("panel") as StyleBoxFlat).border_color = C_EDGE


func update_step(progress: float, where: Variant, stuck: bool) -> void:
	_progress = progress
	_where = where
	if _label_now.is_valid():
		_label = str(_label_now.call())
	if stuck and _hint_text != "" and not _hint.visible:
		_hint.visible = true
		Clarity.sound("ui_click")


func step_done() -> void:
	_done_flash = 1.0
	_progress = 1.0 if _ring.visible else _progress
	_where = null
	_why.visible = false
	_card.visible = true
	(_card.get_theme_stylebox("panel") as StyleBoxFlat).border_color = C_DONE
	_hint.visible = false
	_bar.queue_redraw()


func show_free_play() -> void:
	_card.visible = false
	_why.visible = false
	_where = null
	_done_panel.visible = true
	_done_at = Time.get_ticks_msec()
	_done_title.text = "You're ready"
	_done_text.text = "This is a real match now: your team's Outpost, the Exchange, rocks to mine and pirates out there. The other team starts on the far side of the galaxy. To reach other systems, fly to a jump gate and press %s: the line under your ship always says what %s does right now. Keep playing, build your own ship (a 3-minute guided build), or leave." % [Keybinds.label("jump"), Keybinds.label("jump")]
	_done_next.grab_focus.call_deferred()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## A training drill is done: say what you can do now, then replay, keep
## flying or back to the menu.
func show_drill_done(c: Dictionary) -> void:
	_card.visible = false
	_why.visible = false
	_where = null
	_done_panel.visible = true
	_done_title.text = "Drill done: %s" % str(c.get("title", ""))
	_done_text.text = _plain(GlanceSheet.done_words(c))
	_done_builder.visible = false
	_done_again.visible = true
	# FIRST MATCH ends with the match: nothing is left to play on in.
	var over: bool = tut.arena.match_rules != null and tut.arena.match_rules.winner != -2
	_done_next.visible = not over
	_done_at = Time.get_ticks_msec()
	var next := GlanceSheet.next_of(c)
	_done_drill.visible = not next.is_empty()
	_done_drill.text = "Next drill: %s" % str(next.get("title", ""))
	(_done_drill if _done_drill.visible else _done_again if over else _done_next).grab_focus.call_deferred()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Test flights: the press of a person on "Next drill".
func press_next() -> void:
	if _done_panel.visible and _done_drill.visible:
		_done_drill.pressed.emit()


func hide_all() -> void:
	_done_panel.visible = false
	_card.visible = false
	_why.visible = false
	_where = null


func toggle_menu() -> void:
	_menu.visible = not _menu.visible
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _menu.visible else Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F10:
			toggle_menu()
			get_viewport().set_input_as_handled()
		elif _why.visible and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			tut.card_continue()
			get_viewport().set_input_as_handled()


# --- Text with key caps -----------------------------------------------------------------

const CAPS := {"CLICK": "CLICK", "RIGHT CLICK": "RIGHT CLICK", "MIDDLE CLICK": "MIDDLE CLICK", "MOUSE": "MOUSE",
	"WHEEL": "WHEEL", "SPACE": "SPACE", "SHIFT": "SHIFT", "TAB": "TAB", "ESC": "ESC", "ENTER": "ENTER"}


## Letter keys are bound by position (physical keys): show the letter printed
## on THIS keyboard at that position (German Y/Z, French A/Q...).
static func cap_text(k: String) -> String:
	if CAPS.has(k):
		return CAPS[k]
	if k == "SLIDE":   # two keys by their place on the keyboard
		return "%s %s" % [Keybinds.key_name(KEY_Z), Keybinds.key_name(KEY_X)]
	# The game's job keys, wherever they are bound (G: rebindable).
	var job: String = {"UP": "ladder_up", "DOWN": "ladder_down", "PEEK": "peek_deck"}.get(k, k.to_lower())
	if Keybinds.ACTIONS.any(func(a): return a[0] == job):
		return Keybinds.label(job).to_upper()   # as the game's own rows of keys write them
	if k.length() == 1:
		var phys := OS.find_keycode_from_string(k)
		if phys != KEY_NONE and DisplayServer.get_name() != "headless":
			var lab := DisplayServer.keyboard_get_label_from_physical(phys)
			if lab != KEY_NONE:
				return OS.get_keycode_string(lab)
	return k


func _plain(t: String) -> String:
	var out := GlanceSheet.keep_units(GlanceSheet.when_built(t)).replace("**", "")
	for k in CAPS:
		out = out.replace("{%s}" % k, CAPS[k])
	var re := RegEx.create_from_string("\\{([^}]+)\\}")
	for m in re.search_all(out):
		out = out.replace(m.get_string(), cap_text(m.get_string(1)))
	return out


func _fill_line(t: String) -> void:
	t = GlanceSheet.bare_keys(GlanceSheet.keep_units(GlanceSheet.when_built(t)))
	for c in _line.get_children():
		c.queue_free()
	var re := RegEx.create_from_string("\\{[^}]+\\}|\\*\\*[^*]+\\*\\*|[^ \\t\\n{*]+")
	for m in re.search_all(t):
		var tok: String = m.get_string()
		var last: Node = _line.get_child(_line.get_child_count() - 1) if _line.get_child_count() > 0 else null
		if tok in [".", ",", ":", "!", "?", ";"] and last is Label:
			(last as Label).text += tok   # punctuation sticks to the word before
			continue
		if tok.left(1) in [".", ",", ":", "!", "?", ";", ")"] and last is PanelContainer:
			var pair := HBoxContainer.new()   # and to the key before
			pair.add_theme_constant_override("separation", 2)
			_line.remove_child(last)
			pair.add_child(last)
			pair.add_child(_word(tok, Color.WHITE))
			_line.add_child(pair)
			continue
		if tok.begins_with("{"):
			_line.add_child(_cap(tok.substr(1, tok.length() - 2)))
		elif tok.begins_with("**"):
			for w in tok.substr(2, tok.length() - 4).split(" "):
				_line.add_child(_word(w, C_LOOK))
		else:
			_line.add_child(_word(tok, Color.WHITE))


func _word(w: String, col: Color) -> Label:
	var l := Label.new()
	l.text = w
	l.add_theme_font_size_override("font_size", 25)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	return l


func _cap(k: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE   # never eats a click meant for the game
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("e8eef8")
	sb.border_color = Color("8a96ab")
	sb.border_width_bottom = 4
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 1
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = cap_text(k)
	l.add_theme_font_size_override("font_size", 21)
	l.add_theme_color_override("font_color", Color("111722"))
	l.draw.connect(func():
		for bar: Rect2 in Clarity.key_serifs(l.get_theme_font("font"), l.text, 21):
			l.draw_rect(Rect2(Vector2(0, l.get_theme_font("font").get_ascent(21)) + bar.position, bar.size), Color("111722")))
	p.add_child(l)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p


# --- Layout and drawing -------------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	# On foot in a lesson, the OUTSIDE window is clutter (and would cover
	# the marker); a step that needs it says "outside": true.
	var ctl = tut.arena.controller if tut and tut.arena else null
	if ctl and ctl.get("_window") and is_instance_valid(ctl._window):
		var hide: bool = not tut.free_play and not tut.step().get("outside", false)
		ctl._window.modulate.a = 0.0 if hide and not PodSight.on else 1.0
	_done_flash = maxf(0.0, _done_flash - delta * 1.2)
	if _why.visible:
		Clarity.add_block(_why.get_global_rect())   # names in the world keep off the start card
	var vp := get_viewport_rect().size
	# The card sits in the free band at the top: right of the sensor globe,
	# left of the target window (when one is open top right).
	var left := 330.0
	var right := vp.x - 12.0
	var under := SIDE_TOP   # the side column begins under every window there
	if ctl and ctl._split_on():
		right = minf(right, ctl._split.half_rect(0).end.x - 12.0)
		var r1: Rect2 = ctl._split.half_rect(1)
		if r1.size.x > 0.0 and r1.position.y < 220.0 and r1.position.x > left:
			right = minf(right, r1.position.x - 12.0)
			under = maxf(under, r1.end.y + 10.0)
	# The gun seat's target window (top right) stays readable too (QA r11:
	# the Gunnery card covered its title).
	var tp = ctl.get("_target_view") if ctl else null
	if tp and is_instance_valid(tp) and (tp as Control).is_visible_in_tree() and (tp as Control).modulate.a > 0.05:
		var tr: Rect2 = (tp as Control).get_global_rect()
		if tr.position.y < 220.0 and tr.position.x > left:
			right = minf(right, tr.position.x - 12.0)
			under = maxf(under, tr.end.y + 10.0)
	# The pod's sight on foot: a lesson speaks of the very words on it.
	var pw = ctl.get("_window") if ctl else null
	if pw and is_instance_valid(pw) and (pw as Control).is_visible_in_tree():
		var pr: Rect2 = (pw as Control).get_global_rect()
		if pr.position.y < 260.0 and pr.position.x > left:
			right = minf(right, pr.position.x - 12.0)
			under = maxf(under, pr.end.y + 10.0)
	# The galaxy status column (top right while walking) stays readable.
	if Clarity.under_globe_x > vp.x * 0.5 and Clarity.under_globe < 300.0:
		right = minf(right, Clarity.under_globe_x - 16.0)
		under = maxf(under, Clarity.under_globe + 10.0)
	# The SUPPLY panel beside the globe stays readable: the card starts right of it.
	if ctl and ctl.get("supply_bars") and ctl.supply_bars.visible and ctl.supply_bars.position.y < 220.0:
		left = maxf(left, ctl.supply_bars.position.x + ctl.supply_bars.size.x + 12.0)
	# A step that opens a big panel (trade) gives its rect: the card sits beside it.
	if tut and tut.step().has("dodge"):
		var d = (tut.step().dodge as Callable).call()
		if d is Rect2 and (d as Rect2).size.x > 0.0:
			left = maxf(left, (d as Rect2).end.x + 12.0)
			right = vp.x - 12.0
	var w := clampf(right - left, 360.0, CARD_W)
	_card.size = Vector2(w, 0)
	_card.position = Vector2(clampf((left + right - w) * 0.5, 8.0, vp.x - w - 8.0), 14)
	if right - left < 360.0 and ctl:
		# The top band is too narrow (target window open on a small screen):
		# the card drops under the globe and the SUPPLY strip, left side.
		var y := 14.0
		for n in [ctl.get("_globe"), ctl.get("supply_bars")]:
			if n and (n as Control).visible:
				y = maxf(y, (n as Control).get_global_rect().end.y + 10.0)
		# ...and stays left of the crosshair (screen centre), never over it.
		w = clampf(minf(right - 24.0, vp.x * 0.5 - 70.0), 360.0, CARD_W)
		_card.size = Vector2(w, 0)
		_card.position = Vector2(12.0, y)
		# ...and above the ship panel (and any other HUD block below it): if
		# the band is too short, the card shrinks to fit.
		var floor_y := vp.y - 12.0
		for b in _hud_rects():
			if b.position.y > y and b.position.x < 12.0 + w and b.end.x > 12.0:
				floor_y = minf(floor_y, b.position.y - 8.0)
		var hgt := _card.get_combined_minimum_size().y
		var k := clampf((floor_y - y) / maxf(hgt, 1.0), 0.72, 1.0)
		_card.scale = Vector2(k, k)
	else:
		_card.scale = Vector2.ONE
	if _on_page():
		return
	_to_side(vp, under)
	var hs := 13 if _side else 15   # the lesson's name and the count keep to the narrow column
	var hint := roundi(_side_hint / _side_k) if _side or _flat else HINT_FS
	if _hint.get_theme_font_size("font_size") != hint:
		_hint.add_theme_font_size_override("font_size", hint)
	if _header.get_theme_font_size("font_size") != hs:
		_header.add_theme_font_size_override("font_size", hs)
		_count.add_theme_font_size_override("font_size", hs)
	# Clarity keeps its own HUD clear of the card.
	if _card.visible:
		Clarity.top_card = _card.get_global_rect()
		Clarity.top_card_frame = Engine.get_process_frames()
	# The game's own notices (pings, scouting, lock lost) go under the card.
	if ctl and ctl.get("_notice") and _card.visible and not _side:
		ctl._notice.offset_top = maxf(ctl._notice.offset_top, _card.position.y + _card.size.y + 10.0)
	_why.reset_size()
	_why.position = (vp - _why.size) * 0.5 - Vector2(0, 60)
	_menu.reset_size()
	_menu.position = (vp - _menu.size) * 0.5
	if _done_panel.visible or _menu.visible or _why.visible:
		Clarity.dialog_up()   # key rows and prompts step aside (every centre card with Continue)
	_done_panel.reset_size()
	_done_panel.position = (vp - _done_panel.size) * 0.5
	_ring.queue_redraw()
	_marker.queue_redraw()
	if _done_flash > 0.0:
		_bar.queue_redraw()


var _under := 0   # my own layer while the card lies on a page

## A step at a page that fills the screen (the yard) names an empty place on it:
## the card lies there, over the page.
func _on_page() -> bool:
	var layer := get_parent() as CanvasLayer
	var r: Rect2 = (tut.step().over as Callable).call() if tut and layer != null and tut.step().has("over") else Rect2()
	if not r.has_area():
		if _under != 0:
			layer.layer = _under
			_under = 0
		return false
	if _under == 0:
		_under = layer.layer
		layer.layer = PAGES + 1
	var k := clampf(sqrt(r.size.y / maxf(_card.get_combined_minimum_size().y, 1.0)), 0.72, 1.0)
	_card.scale = Vector2(k, k)
	_card.size = Vector2(r.size.x / k, 0)
	_card.position = r.position
	return true


const PAGES := 60   # the layer of the yard, the Exchange and a post's page (econ_hud.gd)


const SIDE_TOP := 160.0   # under the band where the game's own notices stand
const SIDE_W := 388.0
var _side := false        # the card stands in the right column
var _side_y := 0.0
var _side_k := 1.0
var _side_over := 0
const HINT_FS := 18
const HINT_MIN := 14
var _side_hint := HINT_FS   # the hint's letters on the screen, whatever the card's scale
var _side_step := ""

## What a card never covers (vision, 29 Dec): the INCOMING line, the place kept
## for it in a fight, and the ring where you aim.
static func never_covered() -> Array[Rect2]:
	var out: Array[Rect2] = [Clarity.incoming_now, Clarity.incoming_keep]
	if Engine.get_process_frames() - Clarity.stick_ring_frame <= 2:
		out.append(Clarity.stick_ring)
	return out.filter(func(b: Rect2) -> bool: return b.has_area())


static func covers(card: Rect2, keep: Array[Rect2]) -> bool:
	return keep.any(func(b: Rect2) -> bool: return b.intersects(card))


## The right column's rect for a card `h` high at scale `k`, right of all `keep`.
## Empty when the column is too short or narrow for any card.
static func side_rect(vp: Vector2, y: float, h: float, k: float, keep: Array[Rect2]) -> Rect2:
	var x := vp.x - 12.0 - SIDE_W
	for b in keep:
		if b.end.x < vp.x * 0.75:
			x = maxf(x, b.end.x + 8.0)
	var w := vp.x - 12.0 - x
	return Rect2() if w < 320.0 or vp.y - SIDE_FLOOR - y < 150.0 else Rect2(x, y, w, h * k)


const SIDE_FLOOR := 84.0   # the row of keys at the bottom

## At the top a tall card reaches down over INCOMING and the aim ring. Then it
## goes to the right column, under the target window, and stays there as long as
## the step or the fight lasts, so it does not hop.
func _to_side(vp: Vector2, under: float) -> void:
	var keep := never_covered()
	var step := "%s/%s/%d" % [_header.text, _count.text, _index]
	if step != _side_step:
		_side_step = step
		_side_k = 1.0
		_side_hint = HINT_FS
		_side = _side and Clarity.incoming_keep.has_area()
		_flat = _flat and Clarity.incoming_keep.has_area()
	if not _side and not _flat:
		_side_y = 0.0
		_side_k = 1.0
		if not _card.visible or not covers(_card.get_global_rect(), keep):
			_toast.visible = true
			return
		_side = true
	_side_y = maxf(_side_y, under)   # a lock that comes and goes does not move it
	var hgt := _card.get_combined_minimum_size().y
	var room := vp.y - SIDE_FLOOR - _side_y
	var r := side_rect(vp, _side_y, hgt, _side_k, keep)
	if not r.has_area():
		# A gunner's window fills the right half: the card stays at the top, flat
		# enough to end above them.
		_side = false
		_flat = true
		var x := _card.position.x   # as wide as there is room beside the globe
		var globe = tut.arena.controller.get("_globe") if tut and tut.arena and tut.arena.controller else null
		if globe and (globe as Control).is_visible_in_tree():
			x = minf(x, (globe as Control).get_global_rect().end.x + 10.0)
		r = Rect2(x, _card.position.y, _card.position.x + _card.size.x - x, 0)
		room = flat_room(r, keep)
	else:
		_flat = false
	_toast.visible = not _flat
	# Smaller letters also need fewer lines, hence the root. The new height is
	# known only some pictures later, and a hint that comes up is at first counted
	# far too tall: only a height that lasts counts.
	_side_over = _side_over + 1 if hgt * _side_k > room else 0
	if _side_over > 4:
		_side_over = 0
		if _hint.visible and _side_hint > HINT_MIN:   # the hint first, the card's main words last (vision, 29 Dec)
			_side_hint = HINT_MIN
		else:
			_side_k = clampf(_side_k * sqrt(room / (hgt * _side_k)) - 0.01, 0.72, 1.0)
	_card.scale = Vector2(_side_k, _side_k)
	_card.size = Vector2(r.size.x / _side_k, 0)
	_card.position = r.position


var _flat := false   # at the top, but no lower than INCOMING

## How high a card at `at` may be before it meets one of `keep`.
static func flat_room(at: Rect2, keep: Array[Rect2]) -> float:
	var end := 1000.0
	for b in keep:
		if b.position.x < at.end.x and b.end.x > at.position.x:
			end = minf(end, b.position.y - 6.0)
	return maxf(end - at.position.y, 40.0)


func _draw_ring() -> void:
	var c := _ring.size * 0.5
	var r := 19.0
	if _done_flash > 0.0 or (_progress >= 1.0 and _ring.visible):
		_ring.draw_circle(c, r, C_DONE)
		_ring.draw_polyline(PackedVector2Array([c + Vector2(-9, 0), c + Vector2(-3, 7), c + Vector2(10, -7)]), Color("0b1320"), 4.0, true)
		return
	_ring.draw_arc(c, r, 0, TAU, 48, Color(1, 1, 1, 0.18), 5.0, true)
	if _progress > 0.0:
		_ring.draw_arc(c, r, -PI / 2.0, -PI / 2.0 + TAU * _progress, 48, C_LOOK, 5.0, true)
	else:
		# Waiting for you: a slow sweep so the card never looks frozen.
		var a := _time * 2.2
		_ring.draw_arc(c, r, a, a + 0.9, 16, Color(1, 1, 1, 0.45), 5.0, true)


func _draw_bar() -> void:
	var w := _bar.size.x
	_bar.draw_rect(Rect2(0, 0, w, 4), Color(1, 1, 1, 0.12))
	var done := float(_index + (1 if _done_flash > 0.0 else 0)) / float(_steps)
	_bar.draw_rect(Rect2(0, 0, w * done, 4), C_EDGE)


## A pale ring + label on the thing to look at; off screen or behind you,
## an arrow at the edge pointing the way.
## The camera and screen rectangle of the main view (the split view's own-ship
## half while seated, the plain camera on foot).
func _main_view() -> Array:
	var ctl = tut.arena.controller if tut and tut.arena else null
	var vp := get_viewport_rect().size
	var on_foot: bool = ctl != null and int(ctl._my().get("walk", 0)) != 0 and str(ctl._my().get("seat", "")) == ""
	if ctl and on_foot:
		return [ctl._camera, Rect2(Vector2.ZERO, vp), Vector2.ONE]
	if ctl and ctl._split_on() and ctl._split.half_rect(0).size.x > 0.0:
		var r: Rect2 = ctl._split.half_rect(0)
		var sub: SubViewport = ctl._split._subs[0]
		return [ctl._split._cams[0], r, r.size / sub.get_visible_rect().size]
	return [get_viewport().get_camera_3d(), Rect2(Vector2.ZERO, vp), Vector2.ONE]


func _draw_marker() -> void:
	if _where == null or not (_where is Vector3):
		return
	var view := _main_view()
	var cam: Camera3D = view[0]
	if cam == null:
		return
	var rect: Rect2 = view[1]
	var p: Vector3 = _where
	var pulse := 0.5 + 0.5 * sin(_time * 5.0)
	var behind := cam.is_position_behind(p)
	var s: Vector2 = rect.position + cam.unproject_position(p) * (view[2] as Vector2)
	var margin := 60.0
	var inner := rect.grow(-margin)
	if _card.visible and not _side:
		# Never hide the marker under the instruction card.
		var top := _card.position.y + _card.size.y + 70.0
		inner = Rect2(inner.position.x, maxf(inner.position.y, top), inner.size.x, inner.end.y - maxf(inner.position.y, top))
	# One arrow per thing (clarity): when a HUD arrow (crew's FIRE/BREACH,
	# the suit's YOUR HATCH, their edge arrows) already points at it, draw no
	# triangle or arrow; only the step word, beside that arrow, clear of it.
	var held := Clarity.pointer_at(p)
	if held.size != Vector2.ZERO:
		_word_by(held)
		return
	# The HUD's own goal mark stands on it, with ring, name and distance: only
	# the triangle joins it, and no block pushes its words away. That sign is
	# never under the card, so close under the card counts as in view too.
	var goal_here := not behind and Engine.get_process_frames() - Clarity.goal_rect_frame <= 2 and goal_at(Clarity.goal_rect, s)
	var on_screen := goal_here or not behind and inner.size.y > 0.0 and inner.has_point(s)
	# A thing hidden behind a HUD window (the target window, top right) gets
	# its ring just outside that window, with a pointer towards it.
	var hidden_at := Vector2.INF
	if on_screen and not goal_here:
		for w in _hud_windows() + ([_card.get_global_rect()] if _side else []):
			var wr := (w as Rect2).grow(8.0)
			if wr.has_point(s):
				hidden_at = s
				var left := Vector2(wr.position.x - 44.0, s.y)
				var below := Vector2(s.x, wr.end.y + 44.0)
				s = left if s.x - wr.position.x < wr.end.y - s.y else below
				s = Vector2(clampf(s.x, inner.position.x, inner.end.x), clampf(s.y, inner.position.y, inner.end.y))
				break
	if on_screen:
		var r := 26.0 + 6.0 * pulse
		if hidden_at != Vector2.INF:
			var dv := (hidden_at - s).normalized()
			var b := s + dv * (r + 6.0)
			_marker.draw_colored_polygon(PackedVector2Array([b + dv * 16.0, b + dv.orthogonal() * 9.0, b - dv.orthogonal() * 9.0]), C_LOOK)
		if goal_here:
			r = 16.0
		elif _ring_marker:
			_marker.draw_arc(s, r + 2.0, 0, TAU, 40, Color(0, 0, 0, 0.6), 6.0, true)
			_marker.draw_arc(s, r, 0, TAU, 40, C_LOOK, 3.5, true)
		else:
			r = 0.0
		var tip := s + Vector2(0, -r - 8.0 - 6.0 * pulse)
		# Ship labels from the HUD keep clear of the ring and its words.
		var own := Rect2(s - Vector2(maxf(r, 70.0), r + 34.0), Vector2(maxf(r, 70.0) * 2.0, r * 2.0 + 90.0))
		if goal_here:
			own = Rect2(s - Vector2(70, r + 34.0), Vector2(140, 34))
		Clarity.add_block(own)
		var skip := own
		# Triangle and word step clear of key rows and HUD blocks (clarity):
		# each rises in 8 px steps while its rect (grown 3 px) hits a block,
		# still pointing at the thing (a thin leader joins a lifted triangle).
		var over := Rect2(tip - Vector2(12, 17), Vector2(24, 18))
		# A name plate in its way: the triangle points up from below instead,
		# its leader would cross the letters.
		var plate_over := _plates_now().any(func(n: Array) -> bool: return (n[1] as Rect2).intersects(over))
		# The news too, over the triangle's whole swing, or it would hop up and down.
		var hands: Node = tut.arena.controller if tut and tut.arena else null
		var news: Control = hands._notice if hands else null
		if news and news.is_visible_in_tree() and news.get_global_rect().grow(3.0).intersects(Rect2(s + Vector2(-12, -r - 31.0), Vector2(24, 24))):
			plate_over = true
		var tri_lift := 0.0 if plate_over else _free_lift(over, skip)
		if tri_lift > 0.0:
			_marker.draw_line(tip, tip - Vector2(0, tri_lift), Color(0, 0, 0, 0.6), 4.0, true)
			_marker.draw_line(tip, tip - Vector2(0, tri_lift), C_LOOK, 2.0, true)
			tip.y -= tri_lift
		_mark_at(Rect2(tip - Vector2(12, 17), Vector2(24, 18)), skip)
		# The marked thing is also the locked target: its TARGET line already
		# names it with the distance, so say it once (vision, QA r11), and the
		# triangle never sits on that line's letters: it points up from below.
		var tl_on := Clarity.target_label_on()
		var on_target := tl_on and Clarity.target_at.distance_to(s) < r + 40.0
		var tri_box := Rect2(tip - Vector2(12, 17), Vector2(24, 18))
		var under := 0.0
		if plate_over or (tl_on and Clarity.target_label_rect.intersects(tri_box)):
			tip = s + Vector2(0, r + 8.0 + 6.0 * pulse)
			_marker.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-11, 16), tip + Vector2(11, 16)]), C_LOOK)
			under = 22.0
		else:
			_marker.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-11, -16), tip + Vector2(11, -16)]), C_LOOK)
		r += under
		# A step word ("KEEP THE NOSE ON IT") stays; the thing's own name does not.
		var same_name := on_target and _label != "" and Clarity.target_text.to_lower().contains(_label.to_lower())
		var named := _named_there(s)
		# Same number as TARGET and HOLDING: from your ship, not the camera.
		var dist := Clarity.range_to(p, cam)
		var lines: Array = []
		if _label != "" and not same_name and not named:
			lines.append([_label, 18, C_LOOK])
		if dist > 60.0 and not on_target and not named:
			lines.append([Clarity.metres(dist), 15, Color(1, 1, 1, 0.8)])
		if not lines.is_empty():
			_words(lines, s, r, tip, skip, _star_boxes(cam))
		return
	# Edge arrow.
	var local := cam.global_basis.inverse() * (p - cam.global_position)
	var dir := Vector2(local.x, -local.y)
	if dir.length() < 0.001:
		dir = Vector2(0, 1)
	dir = dir.normalized()
	# Edge arrows live in the free part of the view (never under the card).
	var free := rect.grow(-70.0)
	if _card.visible and not _side:
		var top2 := _card.position.y + _card.size.y + 40.0
		if top2 > free.position.y:
			free = Rect2(free.position.x, top2, free.size.x, maxf(40.0, free.end.y - top2))
	var center := free.get_center()
	var half := free.size * 0.5
	var k := minf(half.x / maxf(absf(dir.x), 0.001), half.y / maxf(absf(dir.y), 0.001))
	var at := center + dir * k
	# The arrow steps back towards the middle (still pointing the same way)
	# while it sits on a key row or HUD block (clarity, crew breach step).
	# If that would put it on your own ship (a way out behind you), it moves
	# sideways first.
	at = _edge_spot(at, dir)
	_mark_at(Rect2(at - Vector2(22, 22), Vector2(44, 44)), Rect2())
	var n := dir.orthogonal()
	var a := at + dir * (14.0 + 6.0 * pulse)
	var poly := PackedVector2Array([a, at - dir * 16.0 + n * 16.0, at - dir * 16.0 - n * 16.0])
	_marker.draw_colored_polygon(poly, Color(0, 0, 0, 0.6))
	var poly2 := PackedVector2Array([a - dir * 3.0, at - dir * 13.0 + n * 12.0, at - dir * 13.0 - n * 12.0])
	_marker.draw_colored_polygon(poly2, C_LOOK)
	if _label != "" and not _named_there(at):
		var f := get_theme_default_font()
		var tw := f.get_string_size(_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		var size := Vector2(tw + 8, 24)
		var arrow := Rect2(at - Vector2(18, 18), Vector2(36, 36))
		var box := edge_words(at, dir, size)
		# Keep the words off HUD panels (ship map, supply strip...) and off the
		# arrow itself: behind it, else above, below or beside it.
		var placed := false
		for strict: bool in [true, false]:
			for off: Vector2 in [Vector2.ZERO, Vector2(0, -34), Vector2(0, 34), Vector2(size.x * 0.5 + 34.0, 0), Vector2(-size.x * 0.5 - 34.0, 0),
					Vector2(size.x * 0.5 + 72.0, 0), Vector2(-size.x * 0.5 - 72.0, 0)]:
				var tr := Rect2(box.position + off, size)
				if not placed and not _blocked(tr, Rect2()) and rect.encloses(tr) and not tr.intersects(arrow) and not (strict and _on_aim(tr)):
					box = tr
					placed = true
		words_at = box
		words_off = arrow
		_words_frame = Engine.get_process_frames()
		_say(box, _label, 17, C_LOOK)


## Where an edge arrow's words stand: behind it on its own line, far enough back
## that even a long name keeps off it ("YOUR OUTPOST" had the arrow on its S).
static func edge_words(at: Vector2, dir: Vector2, size: Vector2) -> Rect2:
	var back := INF   # until the box is clear of the arrow, along either axis
	if absf(dir.x) > 0.01:
		back = (size.x * 0.5 + 24.0) / absf(dir.x)
	if absf(dir.y) > 0.01:
		back = minf(back, (size.y * 0.5 + 24.0) / absf(dir.y))
	return Rect2(at - dir * back - size * 0.5, size)


## Guard: where the marker's words were last drawn, and what they keep off.
var words_at := Rect2()
var words_off := Rect2()
var _words_frame := -10

func words_fault() -> String:
	if Engine.get_process_frames() - _words_frame > 2 or not words_at.intersects(words_off):
		return ""
	return "%s on %s" % [words_at, words_off]


var _spot := 0

## The marker's name and distance as one block: under the ring, else over the
## triangle, else beside it; never on your own ship, a star's glare or a panel.
func _words(lines: Array, s: Vector2, r: float, tip: Vector2, skip: Rect2, stars: Array) -> void:
	var f := get_theme_default_font()
	var w := 0.0
	for l: Array in lines:
		w = maxf(w, f.get_string_size(l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, l[1]).x)
	var size := Vector2(w + 8, 22.0 * lines.size() + 2.0)
	var mid := s.x - size.x * 0.5
	var spots := [Vector2(mid, s.y + r + 8.0), Vector2(mid, minf(tip.y - 22.0, s.y - r) - size.y),
		Vector2(s.x - r - 16.0 - size.x, s.y - size.y * 0.5), Vector2(s.x + r + 16.0, s.y - size.y * 0.5)]
	var free := func(k: int, strict: bool) -> bool:
		var b := Rect2(spots[k], size)
		return get_viewport_rect().encloses(b) and not _blocked(b, skip) and not Clarity.own_ship_rect.intersects(b) \
			and not (strict and (_on_aim(b) or stars.any(func(d: Rect2) -> bool: return Galaxy.disc_hits(d, b))))
	var k := -1
	for strict: bool in [true, false]:   # it stays where it is as long as it can, so it does not hop
		for n: int in [_spot, 0, 1, 2, 3]:
			if k < 0 and free.call(n, strict):
				k = n
	if k < 0:   # no free place (just out of a jump): the ring alone, never words on your ship
		return
	_spot = k
	var box := Rect2(spots[_spot], size)
	words_at = box
	words_off = Clarity.own_ship_rect
	_words_frame = Engine.get_process_frames()
	Clarity.add_block(box)
	for i in lines.size():
		var lw := f.get_string_size(lines[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, lines[i][1]).x + 8.0
		_say(Rect2(box.position + Vector2((size.x - lw) * 0.5, 22.0 * i), Vector2(lw, 24)), lines[i][0], lines[i][1], lines[i][2])


## On your own ship, or on the ring where you aim.
func _on_aim(r: Rect2) -> bool:
	return Clarity.own_ship_rect.intersects(r) or Engine.get_process_frames() - Clarity.stick_ring_frame <= 2 and Clarity.stick_ring.intersects(r)


func _say(box: Rect2, words: String, fs: int, col: Color) -> void:
	var f := get_theme_default_font()
	var at := box.position + Vector2(4, 18)
	_marker.draw_string_outline(f, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.85))
	_marker.draw_string(f, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## The stars on screen with the glare round them.
func _star_boxes(cam: Camera3D) -> Array:
	var g = tut.arena.get("galaxy")
	var ctl = tut.arena.controller
	if g == null:
		return []
	return g._star_discs(cam, ctl._split if ctl._split_on() else null).map(func(d: Rect2) -> Rect2: return d.grow(d.size.x * 0.2))


## The free place for the edge arrow nearest its own line.
func _edge_spot(at: Vector2, dir: Vector2) -> Vector2:
	var side := dir.orthogonal()
	var view := get_viewport_rect()
	for off in [0.0, 48.0, -48.0, 96.0, -96.0, 160.0, -160.0, 240.0, -240.0, 320.0, -320.0]:
		for k in 40:
			var c: Vector2 = at + side * float(off) - dir * LIFT_STEP * k
			var r := Rect2(c - Vector2(22, 22), Vector2(44, 44))
			if r.intersects(Clarity.own_ship_rect):
				break   # never past the ship: the arrow would seem to start from it
			if view.encloses(r) and not _blocked(r, Rect2()):
				return c
	return at


const LIFT_STEP := 8.0
const LIFT_MAX := 96.0

## The step word next to another HUD arrow's rect `at`. A bare name (one
## word: BREACH, HATCH) is that arrow's own thing: say nothing then.
func _word_by(at: Rect2) -> void:
	_mark_at(Rect2(), Rect2(), false)
	if _label == "" or not _label.strip_edges().contains(" "):
		return
	var f := get_theme_default_font()
	var tw := f.get_string_size(_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	var c := at.get_center()
	var tries := [Vector2(c.x - tw * 0.5, at.end.y + 22.0), Vector2(c.x - tw * 0.5, at.position.y - 8.0),
		Vector2(at.end.x + 10.0, c.y + 6.0), Vector2(at.position.x - tw - 10.0, c.y + 6.0)]
	var lp: Vector2 = tries[0]
	var found := false
	for t in tries:
		var wr := Rect2((t as Vector2) - Vector2(4, 18), Vector2(tw + 8, 24))
		if not wr.grow(3.0).intersects(at) and not _blocked(wr, Rect2()) and get_viewport_rect().encloses(wr):
			lp = t
			found = true
			break
	if not found:
		var base := Vector2(c.x - tw * 0.5, at.position.y - 8.0)
		lp = base - Vector2(0, _free_lift(Rect2(base - Vector2(4, 18), Vector2(tw + 8, 24)), Rect2()))
	var box := Rect2(lp - Vector2(4, 18), Vector2(tw + 8, 24))
	Clarity.add_block(box)
	_mark_at(box, box, false)
	_marker.draw_string_outline(f, lp, _label, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 6, Color(0, 0, 0, 0.85))
	_marker.draw_string(f, lp, _label, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, C_LOOK)


## Guard (autoplay): where the marker's triangle/arrow was last drawn.
var _mark_rect := Rect2()
var _mark_skip := Rect2()
var _mark_frame := -10
var _mark_arrow := false
func _mark_at(r: Rect2, skip: Rect2, arrow := true) -> void:
	_mark_arrow = arrow
	_mark_rect = r
	_mark_skip = skip
	_mark_frame = Engine.get_process_frames()

## True when the marker drew its own arrow although a HUD arrow already
## points at the same thing (two arrows for one thing).
func marker_doubled() -> bool:
	return Engine.get_process_frames() - _mark_frame <= 2 and _where is Vector3 \
		and (on_locked_ship(_where) or _mark_arrow and Clarity.pointer_at(_where).size != Vector2.ZERO)


## The ship I fly by lock already wears the TARGET bracket: a lesson's pointer
## on the same ship would lie on it (vision 28 Dec).
func on_locked_ship(where: Variant) -> bool:
	if not where is Vector3 or not tut.arena.controller.pilot_locked():
		return false
	var me: Node = tut.arena.ships.get(tut.arena.controller._my().get("ship", 0))
	var foe: Node = tut.arena.ships.get(me.target_id) if me else null
	return foe != null and foe.global_position.distance_to(where) < 5.0


## True when the marker drawn this frame sits on a key row / HUD block.
func marker_on_hud() -> bool:
	return Engine.get_process_frames() - _mark_frame <= 2 and _mark_rect.size != Vector2.ZERO and _blocked(_mark_rect, _mark_skip)

func _blocked(r: Rect2, skip: Rect2) -> bool:
	var g := r.grow(3.0)
	if _card.visible and _card.get_global_rect().intersects(g):
		return true
	if _under_hud(g) or _plates_now().any(func(n: Array) -> bool: return (n[1] as Rect2).intersects(g)):
		return true
	# Clarity's per-frame blocks, minus the marker's own (this frame's and the
	# last one's: it moves a little with the camera, so match by size + near).
	var f := Engine.get_process_frames()
	var lists := []
	if f - Clarity._extra_frame <= 1:
		lists.append(Clarity._extra)
	if f - Clarity._extra_prev_frame <= 2:
		lists.append(Clarity._extra_prev)
	for l in lists:
		for b in l:
			var br := b as Rect2
			if _is_own(br, skip) or _is_own(br, words_at):
				continue
			if br.intersects(g):
				return true
	return false

## A ship's own name plate beside the marked spot already says the step's word
## ("Practice hull 190 m" and HULL lay on each other, QA r84).
func _named_there(s: Vector2) -> bool:
	# The rock before a miner's nose stands named with its distance (econ_hud).
	# Or the one just before or behind it: two rocks on one spot of the screen
	# would stand there as one rock with two distances.
	var cam := get_viewport().get_camera_3d()
	if cam and Engine.get_process_frames() - int(EconHud.rock_where[1]) <= 2 and _where is Vector3 and one_spot(EconHud.rock_where[0], _where, cam.global_position):
		return true
	if _where is Vector3 and Clarity.is_named(_label, _where):
		return true
	return _label != "" and _plates_now().any(func(n: Array) -> bool:
		return (n[1] as Rect2).grow(90.0).has_point(s) and str(n[0]).to_lower().contains(_label.to_lower()))


## The HUD's goal mark is its 32 px sign merged with its words: is that sign at `s`?
static func goal_at(mark: Rect2, s: Vector2) -> bool:
	return mark.grow(1.0).encloses(Rect2(s - Vector2(14, 14), Vector2(28, 28)))


static func one_spot(a: Vector3, b: Vector3, eye: Vector3) -> bool:
	return a.distance_to(b) < 5.0 or (a - eye).angle_to(b - eye) < deg_to_rad(4.0)


func _plates_now() -> Array:
	var c = tut.arena.controller if tut and tut.arena else null
	var split = c.get("_split") if c else null
	if split == null:
		return []
	var f := Engine.get_process_frames()
	return split.names_said.values().filter(func(n: Array) -> bool: return f - int(n[2]) <= 1)


func _is_own(b: Rect2, own: Rect2) -> bool:
	return own.size != Vector2.ZERO and b.size.distance_to(own.size) < 16.0 and b.position.distance_to(own.position) < 40.0

## How far up (8 px steps) a rect must rise to clear the HUD; 0 if clear now,
## 0 too if nothing up to LIFT_MAX is clear (it stays where it points best).
func _free_lift(r: Rect2, skip: Rect2) -> float:
	var l := 0.0
	while l <= LIFT_MAX:
		if not _blocked(Rect2(r.position - Vector2(0, l), r.size), skip):
			return l
		l += LIFT_STEP
	return 0.0


## Clarity's on-screen windows (target window etc.), when that build has them
## (Clarity.card_windows, hud-qa6). Read by name so older builds still run.
var _clarity_script: Script = null
func _hud_windows() -> Array:
	if _clarity_script == null:
		_clarity_script = load("res://scripts/clarity/clarity.gd")
	var w = _clarity_script.get("card_windows") if _clarity_script else null
	return w if w is Array else []


## Clarity's HUD panel rects this frame, without our own card.
func _hud_rects() -> Array:
	var out := []
	var mine := _card.get_global_rect() if _card else Rect2()
	for b in Clarity.hud_blocks:
		# (Its own block may still have last frame's height, a line taller.)
		if not _is_own(b, mine) and not mine.encloses(b as Rect2):
			out.append(b)
	return out


## Where the instruction card lies wrong on this screen: past its edge, over
## the crosshair while seated, or on another HUD block. Empty: all is well.
func card_fault() -> String:
	if not _card.visible:
		return ""
	var r := Rect2(_card.global_position, _card.size * _card.scale)
	var vp := get_viewport_rect()
	if not vp.grow(1.0).encloses(r):
		return "past the screen's edge %s" % r
	if r.grow(12.0).has_point(vp.get_center()):
		return "over the crosshair %s" % r
	if covers(r, never_covered()):
		return "over INCOMING or the aim ring %s: %s" % [r, never_covered()]
	for b in _hud_rects():
		var over: Rect2 = (b as Rect2).intersection(r)
		if over.size.x > 6.0 and over.size.y > 6.0:
			return "on a HUD block %s: %s" % [b, r]
	return ""


func _under_hud(r: Rect2) -> bool:
	for b in _hud_rects():
		if (b as Rect2).intersects(r):
			return true
	return false
