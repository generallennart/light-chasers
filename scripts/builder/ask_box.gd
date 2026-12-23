class_name AskBox
extends Control
## A question in the builder's own look: the builder dimmed behind, the box
## in the middle, the safe answer first and marked. Enter always takes the
## marked answer and Esc the one named as way out, never one that loses
## work (vision 2026-12-23).

signal answered(id: String)

var text := ""
var safe := ""     # Enter
var out := ""      # Esc
var buttons := {}  # id -> Button
var _title: Label
var _body: Label
var _row: HBoxContainer
var _box: PanelContainer


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.01, 0.03, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var mid := CenterContainer.new()
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mid)
	_box = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.055, 0.09, 0.99)
	sb.border_color = Color(0.34, 0.71, 0.91, 0.8)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(18)
	_box.add_theme_stylebox_override("panel", sb)
	mid.add_child(_box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	_box.add_child(v)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 20)
	_title.add_theme_color_override("font_color", Color("f0e442"))
	v.add_child(_title)
	_body = Label.new()
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(440, 0)
	_body.add_theme_font_size_override("font_size", 15)
	v.add_child(_body)
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 8)
	v.add_child(_row)


## answers: [[id, words on the button], ...], the safe one first.
func ask(title: String, body: String, answers: Array, way_out: String) -> void:
	_title.text = title
	text = body
	_body.text = body
	safe = answers[0][0]
	out = way_out
	for c in _row.get_children():
		_row.remove_child(c)
		c.queue_free()
	buttons.clear()
	for a in answers:
		var b := Button.new()
		b.text = a[1]
		# No keyboard focus: Tab or the arrows can never put Enter on an
		# answer that loses work.
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(110, 34)
		if a[0] == safe:
			b.text += "  (Enter)"
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.12, 0.28, 0.42)
			sb.border_color = Color(0.55, 0.8, 1.0)
			sb.set_border_width_all(2)
			sb.set_corner_radius_all(4)
			sb.set_content_margin_all(6)
			b.add_theme_stylebox_override("normal", sb)
			var sh := sb.duplicate()
			sh.bg_color = Color(0.17, 0.38, 0.56)
			b.add_theme_stylebox_override("hover", sh)
		elif a[0] == out:
			b.text += "  (Esc)"
		b.pressed.connect(answer.bind(str(a[0])))
		_row.add_child(b)
		buttons[a[0]] = b
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f:
		f.release_focus()
	move_to_front()
	visible = true


func answer(id: String) -> void:
	if not visible:
		return
	visible = false
	answered.emit(id)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		accept_event()


## The box takes every key while it is open.
func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	if event.pressed and not event.echo:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
			answer(safe)
		elif event.keycode == KEY_ESCAPE:
			answer(out)
