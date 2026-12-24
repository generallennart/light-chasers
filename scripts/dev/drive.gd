extends Node
## Dev: play the game by hand from a shell, for cold runs (--drive=DIR).
## Write lines into DIR/cmd; when they are done DIR/shot.png is new and
## DIR/done holds how many batches ran. Lines:
##   move X Y | click X Y | right X Y | double X Y | drag X Y X2 Y2
##   wheel X Y N (up > 0) | key NAME (Ctrl+Z, Escape, T) | hold NAME SECONDS
##   down NAME | up NAME (held over several shots) | type TEXT | wait SECONDS

var dir := ""
var _n := 0
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_dt: float) -> void:
	if _busy or not FileAccess.file_exists(dir + "/cmd"):
		return
	_busy = true
	var lines := FileAccess.get_file_as_string(dir + "/cmd").split("\n", false)
	DirAccess.remove_absolute(dir + "/cmd")
	for l in lines:
		await _do(l.strip_edges())
	await _wait(0.4)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "/shot.png")
	_n += 1
	var f := FileAccess.open(dir + "/done", FileAccess.WRITE)
	f.store_string(str(_n))
	f.close()
	_busy = false


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true).timeout


func _mouse(at: Vector2, button := 0, down := false, double := false) -> void:
	var e: InputEventMouse = InputEventMouseMotion.new() if button == 0 else InputEventMouseButton.new()
	if button != 0:
		e.button_index = button
		e.pressed = down
		e.double_click = double
	e.position = at
	e.global_position = at
	if button == 0:
		Input.warp_mouse(at)   # code that asks where the mouse is (the cursor card) must see it too
	get_tree().root.push_input(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _key(name: String, down: bool) -> void:
	var e := InputEventKey.new()
	var parts := name.split("+")
	e.keycode = OS.find_keycode_from_string(parts[-1])
	e.physical_keycode = e.keycode
	e.ctrl_pressed = "Ctrl" in parts
	e.shift_pressed = "Shift" in parts
	e.pressed = down
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _do(line: String) -> void:
	var w := line.split(" ", false)
	if w.is_empty():
		return
	var n := func(k: int) -> float: return float(w[k])
	match w[0]:
		"wait": await _wait(n.call(1))
		"key":
			await _key(w[1], true)
			await _key(w[1], false)
		"hold":
			await _key(w[1], true)
			await _wait(n.call(2))
			await _key(w[1], false)
		"down": await _key(w[1], true)
		"up": await _key(w[1], false)
		"type":
			for c in line.substr(5):
				var e := InputEventKey.new()
				e.unicode = c.unicode_at(0)
				e.pressed = true
				get_tree().root.push_input(e)
				await get_tree().process_frame
		_:
			var at := Vector2(n.call(1), n.call(2))
			await _mouse(at)
			match w[0]:
				"click", "right", "double":
					var b := MOUSE_BUTTON_RIGHT if w[0] == "right" else MOUSE_BUTTON_LEFT
					await _mouse(at, b, true)
					await _mouse(at, b, false)
					if w[0] == "double":
						await _mouse(at, b, true, true)
						await _mouse(at, b, false)
				"drag":
					var to := Vector2(n.call(3), n.call(4))
					await _mouse(at, MOUSE_BUTTON_LEFT, true)
					for k in 8:
						await _mouse(at.lerp(to, (k + 1) / 8.0))
					await _mouse(to, MOUSE_BUTTON_LEFT, false)
				"wheel":
					for k in absi(int(n.call(3))):
						await _mouse(at, MOUSE_BUTTON_WHEEL_UP if n.call(3) > 0 else MOUSE_BUTTON_WHEEL_DOWN, true)
						await _mouse(at, MOUSE_BUTTON_WHEEL_UP if n.call(3) > 0 else MOUSE_BUTTON_WHEEL_DOWN, false)
