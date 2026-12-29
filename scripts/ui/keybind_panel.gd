class_name KeybindPanel
extends PanelContainer
## Settings: the whole keyboard, by where you are. A key on a button can be
## changed: press the button, then the new key. Esc cancels. A key already used by
## another action in the same place (on foot, at the helm) swaps with it. The grey
## ones are the game's own (Keybinds.FIXED): refused with the reason.
## Saved at once (user://keybinds.cfg).

## [heading, place, column]. "" = the actions and keys that work everywhere.
const BLOCKS := [["AT THE HELM", "helm", 0], ["ANYWHERE", "", 1], ["ON FOOT", "foot", 1],
	["AT A GUN OR IN THE CONTROL ROOM", "seat", 0], ["WHILE YOU ARE DEAD", "dead", 0]]
const COL_W := 590.0
const CAP_W := 128.0
const ROW_H := 20.0
const GREY := Color("aab4c2")

var _buttons := {}
var _fixed: Array[Label] = []   # the grey caps, for the guard
var _waiting := ""
var _said: Label


func _ready() -> void:
	theme = Art.ui_theme()
	top_level = true   # over the Settings page it is opened from
	z_index = 101
	mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 1.0)
	sb.border_color = Color("8ccbff")
	sb.set_border_width_all(2)
	sb.set_content_margin_all(12)
	add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	add_child(box)
	var title := Label.new()
	title.text = "KEYS"
	title.add_theme_font_size_override("font_size", 20)
	box.add_child(title)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 28)
	box.add_child(cols)
	var col: Array[VBoxContainer] = []
	for i in 2:
		var c := VBoxContainer.new()
		c.custom_minimum_size.x = COL_W
		c.add_theme_constant_override("separation", 1)   # the helm's column fills a 720-line screen
		cols.add_child(c)
		col.append(c)
	for b in BLOCKS:
		_block(col[b[2]], b[0], b[1])
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 10)
	_said = Label.new()   # always there, so the page keeps its height
	_said.name = "Said"
	_said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_said)
	var reset := Button.new()
	reset.text = "Defaults"
	reset.pressed.connect(func(): Keybinds.reset(); _waiting = ""; _refresh())
	bottom.add_child(reset)
	var close := Button.new()
	close.text = "Done"
	close.pressed.connect(func(): queue_free())
	bottom.add_child(close)
	box.add_child(bottom)
	_say("")
	_refresh()
	await get_tree().process_frame
	if is_inside_tree():
		size = get_combined_minimum_size()
		position = ((get_viewport_rect().size - size) / 2.0).round()


func _block(col: VBoxContainer, heading: String, place: String) -> void:
	var h := Label.new()
	h.text = heading
	h.add_theme_font_size_override("font_size", 14)
	h.add_theme_color_override("font_color", Color("8ccbff"))
	col.add_child(h)
	for a in Keybinds.ACTIONS:
		if Keybinds.shown(a[0]) and Keybinds.PLACES.get(a[0], [""])[0] == place:
			_buttons[a[0]] = _button(a[0])
			_row(col, Keybinds.title(a[0]), Color.WHITE, _buttons[a[0]])
	for f in Keybinds.FIXED:
		if f[0] == place and Keybinds.fixed_shown(f):
			var l := Label.new()
			l.text = Keybinds.fixed_label(f)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.add_theme_font_size_override("font_size", 14)
			l.add_theme_color_override("font_color", GREY)
			_fixed.append(l)
			_row(col, Keybinds.fixed_words(f), GREY, l)


func _button(action: String) -> Button:
	var b := Button.new()
	b.add_theme_font_size_override("font_size", 14)
	for st in ["normal", "hover", "pressed", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color("2b3a52") if st == "normal" else Color("3f5880")
		box.border_color = Color("dfe8f5")
		box.set_border_width_all(1)
		box.set_corner_radius_all(3)
		box.content_margin_top = 0.0   # as high as a grey row
		box.content_margin_bottom = 0.0
		b.add_theme_stylebox_override(st, box)
	b.pressed.connect(func(): _wait_for(action))
	return b


func _row(col: VBoxContainer, words: String, colour: Color, cap: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	cap.custom_minimum_size = Vector2(CAP_W, ROW_H)
	row.add_child(cap)
	var l := Label.new()
	l.text = words
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", colour)
	row.add_child(l)
	col.add_child(row)


func _say(words: String) -> void:
	_said.text = words if words != "" else "Click a key with a frame, then press the new one. Grey keys stay."


func _wait_for(action: String) -> void:
	_waiting = action
	_say("Press the new key for \"%s\". ESC: keep the old one." % Keybinds.title(action))
	_refresh()


func _refresh() -> void:
	for a in _buttons:
		(_buttons[a] as Button).text = "press a key" if a == _waiting else Keybinds.label(a).to_upper()


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var ek := event as InputEventKey
	if _waiting == "":
		if ek.keycode == KEY_ESCAPE:   # this page only, not the Settings behind it
			get_viewport().set_input_as_handled()
			queue_free()
		return
	var why := ""
	if ek.keycode != KEY_ESCAPE:
		var k := ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode
		why = Keybinds.rebind(_waiting, k)
	_waiting = ""
	_say(why)
	_refresh()
	get_viewport().set_input_as_handled()
