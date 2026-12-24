class_name ShipList
extends Control
## Which ship: every design on one page, yours first, then ours by kind,
## each with its class. Opens on the whole press and release of the button,
## beside the cursor and never under it, so one click can't also pick a
## ship; a click outside only closes it (hand play 2026-12-23).

signal picked(design: String)

const KINDS := ["Frame", "Farming", "Allrounder", "Offensive", "Defensive", "Scouting", "Boarding"]
const COL_W := 196.0   # six columns still fit 1280
const OWN_ROWS := 14   # more of your own than this run on in a second column

var rows := {}   # design -> Button
var _box: PanelContainer
var _cols: HBoxContainer
var _title: Label
const ShipyardPanel := preload("res://scripts/economy/shipyard_panel.gd")
const CARD_H := 134.0
const FACT_W := 250.0
const FACT_ROWS := 5   # what the card holds under the name
var card: Control        # the ship under the mouse, as the shipyard tells it
var showing := ""        # its name
var _now := ""           # the ship that is open: shown until you point at one
var _said := {}          # what the card draws, worked out once per ship


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.055, 0.09, 0.99)
	sb.border_color = Color(0.34, 0.71, 0.91, 0.8)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	_box.add_theme_stylebox_override("panel", sb)
	add_child(_box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_box.add_child(v)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 15)
	_title.add_theme_color_override("font_color", Color("f0e442"))
	v.add_child(_title)
	_cols = HBoxContainer.new()
	_cols.add_theme_constant_override("separation", 12)
	v.add_child(_cols)
	card = Control.new()
	card.custom_minimum_size.y = CARD_H
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.draw.connect(_draw_card)
	v.add_child(card)


## Opens above the button `by`; `now` is marked.
func open(title: String, by: Control, now: String) -> void:
	_title.text = title
	_now = now if DesignLib.names().has(now) else ""
	_show(_now)
	for c in _cols.get_children():
		_cols.remove_child(c)
		c.queue_free()
	rows.clear()
	var own: Array = []
	var kinds := {}
	for n in DesignLib.names():
		var kind := "" if not DesignLib.is_preset(n) else str(Designs.ALL[n].get("category", ""))
		if kind == "":
			own.append(n)
		else:
			kinds.get_or_add(kind, []).append(n)
	if own.is_empty():
		_group(_column(), "YOUR SHIPS", [], now)
	for i in range(0, own.size(), OWN_ROWS):
		_group(_column(), "YOUR SHIPS" if i == 0 else "", own.slice(i, i + OWN_ROWS), now)
	var order: Array = KINDS.filter(func(k): return kinds.has(k))
	order.append_array(kinds.keys().filter(func(k): return not k in KINDS))
	# Each group goes into the first column with room for all of it: the page
	# stays inside 1280 pixels also once every ship shows.
	var cols := []   # [column, rows used]
	for k in order:
		var need: int = kinds[k].size() + 2
		var into: Array = cols.filter(func(c): return c[1] + need <= OWN_ROWS + 1)
		if into.is_empty():
			into = [[_column(), 0]]
			cols.append(into[0])
		_group(into[0][0], str(k).to_upper(), kinds[k], now)
		into[0][1] += need
	move_to_front()
	visible = true
	_box.reset_size()
	var full := get_parent_control().size if get_parent_control() else get_viewport_rect().size
	var r := by.get_global_rect()
	var at := Vector2(clampf(r.position.x, 8.0, maxf(8.0, full.x - _box.size.x - 8.0)), r.position.y - _box.size.y - 8.0)
	_box.position = Vector2(at.x, maxf(8.0, at.y))


func _column() -> VBoxContainer:
	var c := VBoxContainer.new()
	c.custom_minimum_size.x = COL_W
	c.add_theme_constant_override("separation", 1)
	_cols.add_child(c)
	return c


func _group(col: VBoxContainer, head: String, names: Array, now: String) -> void:
	var l := Label.new()
	l.text = head
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color("8ccbff"))
	col.add_child(l)
	if names.is_empty():
		var e := Label.new()
		e.text = "None saved yet."
		e.add_theme_font_size_override("font_size", 13)
		e.add_theme_color_override("font_color", Color(0.65, 0.72, 0.82))
		col.add_child(e)
	for n in names:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(COL_W, 25)
		if n == now:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.12, 0.28, 0.42)
			sb.border_color = Color(0.55, 0.8, 1.0)
			sb.set_border_width_all(1)
			sb.set_corner_radius_all(4)
			sb.content_margin_left = 6.0
			b.add_theme_stylebox_override("normal", sb)
		var k := Label.new()
		k.text = row_word(n)
		k.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		var kw := ThemeDB.fallback_font.get_string_size(k.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		k.offset_left = -kw - 8.0
		k.offset_right = -6.0
		k.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		k.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		k.add_theme_font_size_override("font_size", 11)
		k.add_theme_color_override("font_color", Color(0.62, 0.7, 0.82))
		k.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(k)
		var name_l := Label.new()   # ends in dots before it runs into the class
		name_l.text = n
		name_l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		name_l.offset_left = 6.0
		name_l.offset_right = -kw - 10.0
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_l.add_theme_font_size_override("font_size", 14)
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(name_l)
		b.pressed.connect(func():
			visible = false
			picked.emit(n))
		b.mouse_entered.connect(_show.bind(n))
		col.add_child(b)
		rows[n] = b


func _show(n: String) -> void:
	showing = n
	_said = {}
	if n != "":
		var d := DesignLib.get_design(n)
		var fl := DesignLib.flying(d)
		var st := DesignLib.stats(fl)
		var gun := GunSum.of(fl.cells)
		_said = {"d": d, "head": st["class"] + ("" if st.crew.n == 0 else " · " + CrewNeed.head(st.crew)),
			"facts": ["Value %s" % Items.num(st.value), "Speed %d m/s, turn %d deg/s" % [roundi(st.top_speed), roundi(st.turn_deg)],
				"Shields %s HP, hull %s HP" % [Items.num(roundi(st.shield)), Items.num(roundi(st.hp))], "Guns " + GunSum.head(gun) + (", plus " + ", ".join(PackedStringArray(gun.plus)) if not gun.plus.is_empty() else "")]}
		_said.facts = lines(_said.facts)
	card.queue_redraw()


## "Corvette · crew 2": the class and how many people the ship asks for.
static func row_word(n: String) -> String:
	var cells: Array = DesignLib.get_design(n).cells
	var need: int = CrewNeed.of(cells).n
	return DesignLib.class_of(cells).capitalize() + ("" if need == 0 else " · crew %d" % need)


## The facts as rows of the card, broken between words, never cut.
static func lines(facts: Array) -> Array:
	var font := ThemeDB.fallback_font
	var out := []
	for f: String in facts:
		var row := ""
		for w in f.split(" "):
			var more := w if row == "" else row + " " + w
			if row != "" and font.get_string_size(more, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > FACT_W:
				out.append(row)
				more = w
			row = more
		out.append(row)
	return out


## A name too long for its place ends in dots.
static func dots(s: String, w: float, size_px: int) -> String:
	var font := ThemeDB.fallback_font
	if font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x <= w:
		return s
	while s != "" and font.get_string_size(s + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > w:
		s = s.left(-1)
	return s + "…"


## Drawing from above, then the numbers, then what it is for and what it lacks.
func _draw_card() -> void:
	var font := ThemeDB.fallback_font
	var w := card.size.x
	card.draw_line(Vector2.ZERO, Vector2(w, 0), Color(0.34, 0.71, 0.91, 0.5), 1.0)
	if _said.is_empty():
		card.draw_string(font, Vector2(0, 26), "Point at a ship to read about it.", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.65, 0.72, 0.82))
		return
	ShipyardPanel.silhouette(card, Rect2(0, 8, 130, CARD_H - 14), _said.d)
	card.draw_string(font, Vector2(146, 26), dots(showing, 250.0, 18), HORIZONTAL_ALIGNMENT_LEFT, 250, 18, Color.WHITE)
	card.draw_string(font, Vector2(146, 43), _said.head, HORIZONTAL_ALIGNMENT_LEFT, 250, 12, Color("8ccbff"))
	for i in _said.facts.size():
		card.draw_string(font, Vector2(146, 60 + i * 16), _said.facts[i], HORIZONTAL_ALIGNMENT_LEFT, 250, 12, Color(0.75, 0.8, 0.88))
	var x := 410.0
	var note: String = str(_said.d.get("note", "")).strip_edges()
	var say := note_shown(note, w - x)
	card.draw_multiline_string(font, Vector2(x, 26), say, HORIZONTAL_ALIGNMENT_LEFT, w - x, 12, -1, Color(0.9, 0.93, 0.97))


## As much of a ship's description as the card holds, in the shipyard's words;
## its job and its weakness each start a line, so the eye finds them.
static func note_shown(note: String, width: float) -> String:
	var font := ThemeDB.fallback_font
	var room := CARD_H
	var say := ""
	while note != "" and room > 0.0:
		say = ShipyardPanel.brief(note, font, width - 4.0, room).replace(". Job:", ".\nJob:").replace(". Weakness:", ".\nWeakness:")
		if font.get_multiline_string_size(say, HORIZONTAL_ALIGNMENT_LEFT, width, 12).y <= CARD_H - 14.0:
			return say
		room -= 16.0
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		accept_event()
		if event.pressed:
			visible = false


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	if event.pressed and event.keycode == KEY_ESCAPE:
		visible = false
