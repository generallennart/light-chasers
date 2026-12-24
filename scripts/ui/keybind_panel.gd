class_name KeybindPanel
extends PanelContainer
## Settings: rebind the crew keys (G answer 25). One row per Keybinds action:
## press the button, then the new key. Esc cancels. A key already used by
## another action in the same place (on foot, at the helm) swaps with it; a key the
## game keeps for itself is refused with the reason. Saved at once (user://keybinds.cfg).

var _buttons := {}
var _waiting := ""
var _said: Label


func _ready() -> void:
	top_level = true   # over the Settings page it is opened from
	z_index = 101
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(620, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 1.0)
	sb.border_color = Color("8ccbff")
	sb.set_border_width_all(2)
	sb.set_content_margin_all(18)
	add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)   # 16 rows must fit 720 px
	add_child(box)
	var title := Label.new()
	title.text = "CONTROLS: crew keys (click a key, then press the new one)"
	title.add_theme_font_size_override("font_size", 20)
	box.add_child(title)
	for a in Keybinds.ACTIONS:
		if not Keybinds.shown(a[0]):
			continue
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = Keybinds.title(a[0])
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var b := Button.new()
		b.custom_minimum_size = Vector2(120, 29)
		var act: String = a[0]
		b.pressed.connect(func(): _wait_for(act))
		row.add_child(b)
		_buttons[act] = b
		box.add_child(row)
	var fixed := Label.new()
	fixed.text = "Left click: combat (fire, pistol)    W A S D: walk    Mouse: look"
	fixed.modulate = Color(1, 1, 1, 0.7)
	box.add_child(fixed)
	_said = Label.new()   # always there, so the panel keeps its height
	_said.name = "Said"
	box.add_child(_said)
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_END
	var reset := Button.new()
	reset.text = "Defaults"
	reset.pressed.connect(func(): Keybinds.reset(); _waiting = ""; _refresh())
	bottom.add_child(reset)
	var close := Button.new()
	close.text = "Done"
	close.pressed.connect(func(): queue_free())
	bottom.add_child(close)
	box.add_child(bottom)
	_refresh()
	await get_tree().process_frame
	if is_inside_tree():
		size = get_combined_minimum_size()
		position = ((get_viewport_rect().size - size) / 2.0).round()


func _wait_for(action: String) -> void:
	_waiting = action
	_said.text = ""
	_refresh()


func _refresh() -> void:
	for a in _buttons:
		(_buttons[a] as Button).text = "press a key..." if a == _waiting else Keybinds.label(a)


func _input(event: InputEvent) -> void:
	if _waiting == "" or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var ek := event as InputEventKey
	if ek.keycode != KEY_ESCAPE:
		var k := ek.physical_keycode if ek.physical_keycode != KEY_NONE else ek.keycode
		_said.text = Keybinds.rebind(_waiting, k)
	_waiting = ""
	_refresh()
	get_viewport().set_input_as_handled()
