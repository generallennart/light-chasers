class_name SettingsPanel
extends PanelContainer
## The one Settings page (G 2026-12-16): graphics, camera shake, sound and
## keys. Opened from the main menu (SETTINGS) and in a match from Esc.
## Every change applies and saves at once; Done closes the page.

signal closed
signal lab   # the start menu's: open the TEST LAB

const ACCENT := Color("8ccbff")

var _box: VBoxContainer
var _dim: ColorRect   # darkens whatever is behind the page


func _ready() -> void:
	GameSettings.load_settings()
	Quality.load_settings()
	theme = MenuLook.theme()
	set_anchors_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(640, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	top_level = true   # drawn over every menu panel, wherever it is added
	z_index = 100
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.72)
	_dim.top_level = true
	_dim.z_index = 99
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.position = Vector2.ZERO
	_dim.size = get_viewport_rect().size
	_put_dim.call_deferred()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 1.0)
	sb.border_color = ACCENT
	sb.set_border_width_all(2)
	sb.set_content_margin_all(20)
	add_theme_stylebox_override("panel", sb)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	add_child(page)
	var title := Label.new()
	title.text = "SETTINGS"
	title.add_theme_font_size_override("font_size", 26)
	page.add_child(title)
	# What does not fit a small window scrolls; the title and Done stay.
	var roll := ScrollContainer.new()
	roll.name = "Roll"
	roll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(roll)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 8)
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roll.add_child(_box)
	_graphics()
	_camera()
	_sound()
	_controls()
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_END
	var done := Button.new()
	done.name = "Done"
	done.text = "Done"
	done.custom_minimum_size = Vector2(120, 36)
	done.pressed.connect(close)
	bottom.add_child(done)
	page.add_child(bottom)
	# Fit and centre on screen once the size is known.
	await get_tree().process_frame
	if is_inside_tree():
		var rest := title.size.y + bottom.get_combined_minimum_size().y + 16.0 + 40.0 + 24.0
		var room := get_viewport_rect().size.y - rest
		var all := _box.get_combined_minimum_size()
		roll.custom_minimum_size = Vector2(all.x + (16.0 if all.y > room else 0.0), minf(all.y, room))
		await get_tree().process_frame
	if is_inside_tree():
		size = get_combined_minimum_size()
		position = (get_viewport_rect().size - size) * 0.5


## Behind this page in the tree too: the mouse goes by the order of the tree and
## not by z_index, so a cover added after the page took every click meant for it.
func _put_dim() -> void:
	if is_inside_tree() and is_instance_valid(_dim):
		get_parent().add_child(_dim)
		get_parent().move_child(_dim, get_index())


func close() -> void:
	if is_instance_valid(_dim):
		_dim.queue_free()
	closed.emit()
	queue_free()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()


func _section(text: String) -> void:
	var sep := HSeparator.new()
	_box.add_child(sep)
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", ACCENT)
	l.add_theme_font_size_override("font_size", 18)
	_box.add_child(l)


func _note(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(600, 0)
	l.modulate = Color(1, 1, 1, 0.7)
	_box.add_child(l)


func _graphics() -> void:
	_section("GRAPHICS")
	var whole := CheckBox.new()
	whole.name = "FullScreen"
	whole.text = "Full screen  (F11 or Alt+Enter changes it anywhere)"
	whole.set_pressed_no_signal(WindowMode.full())
	whole.toggled.connect(func(on): WindowMode.choose(on))
	if WindowMode.one:
		WindowMode.one.changed.connect(func(): whole.set_pressed_no_signal(WindowMode.full()))
	_box.add_child(whole)
	var row := HBoxContainer.new()
	var gfx := OptionButton.new()
	gfx.name = "Graphics"
	for n in Quality.NAMES:
		gfx.add_item("Graphics: " + n)
	gfx.selected = Quality.get_level()
	gfx.item_selected.connect(func(i): Quality.set_level(i))
	row.add_child(gfx)
	var fps := CheckBox.new()
	fps.text = "Show FPS"
	fps.button_pressed = Quality.show_fps
	fps.toggled.connect(func(on):
		Quality.show_fps = on
		Quality.save_settings())
	row.add_child(fps)
	var sharp := CheckBox.new()
	sharp.name = "SharpSpace"
	sharp.text = "Sharper space view"
	sharp.button_pressed = Quality.sharp_space
	sharp.toggled.connect(func(on):
		Quality.sharp_space = on
		Quality.save_settings())
	row.add_child(sharp)
	_box.add_child(row)
	_note("If the game stutters, take Medium (rougher edges) or Low (a coarser picture and simpler space effects). Sharper space view draws ships and stars as sharp as the text; it needs a strong graphics card.")


func _camera() -> void:
	_section("CAMERA")
	var cb := CheckBox.new()
	cb.name = "CameraShake"
	cb.text = "Camera shake on big events"
	cb.button_pressed = GameSettings.shake_on()
	cb.toggled.connect(func(on): GameSettings.set_camera_shake(on))
	_box.add_child(cb)
	_note("A short, light shake marks big moments, such as a heavy hit on your ship or a nearby explosion, so you feel where it came from. Turn it off if camera movement makes you feel unwell; the same events still show on screen and in sound.")


func _sound() -> void:
	_section("SOUND")
	_slider("Master volume", "master")
	for c in Sfx.CATEGORIES:
		_slider(str(c[1]), str(c[0]))
	_note("Test plays a typical sound of that kind. The bottom of a slider mutes it.")


func _slider(label: String, id: String) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.name = "Vol_" + id
	s.scrollable = false   # the wheel moves the page: a slider under the mouse changed on the way (QA, 24 Dec)
	s.min_value = -40.0
	s.max_value = 6.0
	s.step = 1.0
	s.value = Sfx.get_volume(id)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.scrollable = false   # the wheel moves the page, never a volume
	s.custom_minimum_size = Vector2(260, 0)
	var pct := Label.new()
	pct.custom_minimum_size = Vector2(60, 0)
	var show := func(v: float):
		pct.text = "off" if v <= -39.99 else "%d %%" % int(round(db_to_linear(v) * 100.0))
	show.call(s.value)
	s.value_changed.connect(func(v):
		Sfx.set_volume(id, v)
		show.call(v))
	row.add_child(s)
	row.add_child(pct)
	var t := Button.new()
	t.text = "Test"
	t.pressed.connect(func(): Sfx.test_sound(id))
	row.add_child(t)
	_box.add_child(row)


func _controls() -> void:
	_section("CONTROLS")
	var b := Button.new()
	b.name = "Keys"
	b.text = "Change keys..."
	b.pressed.connect(func():
		get_parent().add_child(KeybindPanel.new()))
	_box.add_child(b)
	if not lab.get_connections().is_empty():   # from the start menu, not in a match
		var t := Button.new()
		t.name = "Lab"
		t.text = "TEST LAB..."
		t.tooltip_text = "Set up any fight or place yourself, alone and offline."
		t.pressed.connect(func():
			lab.emit()
			close())
		_box.add_child(t)
