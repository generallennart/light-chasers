class_name GameMenu
extends CanvasLayer
## Esc in a match: a small menu with Resume, Settings and Leave match.
## The arena adds it as its FIRST child, so it sees Esc last: any open panel
## (shipyard, trade, tutorial cards) closes on Esc first and keeps the key.
## The match keeps running behind it (it is a LAN game: nothing pauses).

var _panel: PanelContainer
var _settings: SettingsPanel


func _ready() -> void:
	layer = 90
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 0.95)
	sb.border_color = Color("8ccbff")
	sb.set_border_width_all(2)
	sb.set_content_margin_all(18)
	_panel.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_panel.add_child(box)
	var t := Label.new()
	t.text = "MENU (the match keeps running)"
	box.add_child(t)
	for b in [["Resume", close], ["Settings", open_settings], ["Leave match", _leave]]:
		var btn := Button.new()
		btn.name = b[0].replace(" ", "")
		btn.text = b[0]
		btn.custom_minimum_size = Vector2(260, 40)
		btn.pressed.connect(b[1])
		box.add_child(btn)
	_panel.visible = false
	add_child(_panel)


func is_open() -> bool:
	return _panel.visible or (_settings != null and is_instance_valid(_settings))


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if not k.pressed or k.echo or k.keycode != KEY_ESCAPE:
		return
	get_viewport().set_input_as_handled()
	if _settings != null and is_instance_valid(_settings):
		_settings.close()
	elif _panel.visible:
		close()
	else:
		open()


func open() -> void:
	_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame
	_panel.position = (_panel.get_viewport_rect().size - _panel.size) * 0.5


func close() -> void:
	_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func open_settings() -> void:
	_panel.visible = false
	_settings = SettingsPanel.new()
	add_child(_settings)
	_settings.closed.connect(func():
		_settings = null
		_panel.visible = true)


func _leave() -> void:
	get_tree().root.get_node("Net").leave()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
