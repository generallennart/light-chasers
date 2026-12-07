extends Node
## Local player: reads input for the seat you sit in, sends it to the host,
## and places the camera to suit the job (behind the ship when steering,
## behind the turret when gunning).

const MOUSE_TURN := 0.012
const STICK_DECAY := 4.0
const AIM_SENS := 0.0025

var arena: Node
var _camera: Camera3D
var _hud: Label
var _cross: Label
var _stick := Vector2.ZERO        # helm virtual stick from mouse
var _aim_yaw := 0.0                # gunner view, relative to ship
var _aim_pitch := 0.15
var _headless := DisplayServer.get_name() == "headless"


func _ready() -> void:
	if _headless:
		return
	_camera = Camera3D.new()
	_camera.far = 20000
	_camera.fov = 75
	add_child(_camera)
	_camera.make_current()
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(20, 16)
	_hud.add_theme_font_size_override("font_size", 18)
	layer.add_child(_hud)
	_cross = Label.new()
	_cross.text = "+"
	_cross.add_theme_font_size_override("font_size", 28)
	_cross.set_anchors_preset(Control.PRESET_CENTER)
	layer.add_child(_cross)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _my() -> Dictionary:
	return arena.crew.get(multiplayer.get_unique_id(), {})


func _unhandled_input(event: InputEvent) -> void:
	if _headless:
		return
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var seat: String = _my().get("seat", "")
		if seat == "helm":
			_stick += event.relative * MOUSE_TURN
			_stick = _stick.limit_length(1.0)
		else:
			_aim_yaw -= event.relative.x * AIM_SENS
			_aim_pitch = clampf(_aim_pitch - event.relative.y * AIM_SENS, -1.3, 1.3)
	elif event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_9:
		_switch_seat(event.keycode - KEY_1)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_B and multiplayer.is_server():
		arena.bots_enabled = not arena.bots_enabled


func seat_list() -> Array:
	var me := _my()
	var out := []
	if me.is_empty():
		return out
	var ids: Array = arena.ships.keys()
	ids.sort()
	for id in ids:
		var s = arena.ships[id]
		if s.team == me.team and s.alive:
			for seat in s.seats():
				out.append([id, seat])
	return out


func _switch_seat(index: int) -> void:
	var list := seat_list()
	if index < list.size():
		if multiplayer.is_server():
			arena.request_seat(list[index][0], list[index][1])
		else:
			arena.request_seat.rpc_id(1, list[index][0], list[index][1])


func _physics_process(delta: float) -> void:
	var me := _my()
	var ship = arena.ships.get(me.get("ship", 0))
	if ship == null or me.get("seat", "") == "":
		_update_dead_view(me)
		return
	var seat: String = me.seat
	var input := {}
	if _headless:
		input = {}
	elif seat == "helm":
		_stick = _stick.move_toward(Vector2.ZERO, STICK_DECAY * delta * maxf(_stick.length(), 0.05))
		var roll := 0.0
		if Input.is_physical_key_pressed(KEY_Q):
			roll += 1.0
		if Input.is_physical_key_pressed(KEY_E):
			roll -= 1.0
		input = {
			"move": Vector3(Input.get_axis("move_left", "move_right"), Input.get_axis("move_down", "move_up"), Input.get_axis("move_forward", "move_back")),
			"turn": Vector3(-_stick.y, -_stick.x, roll),
			"fire": Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT),
		}
	else:
		input = {"aim": _aim_dir(ship), "fire": Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)}
	if multiplayer.is_server():
		ship.inputs[seat] = input
	else:
		arena.submit_input.rpc_id(1, ship.ship_id, seat, input)
	_update_view(ship, seat)


func _aim_dir(ship: Node) -> Vector3:
	var local := Basis.from_euler(Vector3(_aim_pitch, _aim_yaw, 0.0)) * Vector3.FORWARD
	return (ship.global_basis * local).normalized()


func _update_view(ship: Node, seat: String) -> void:
	if _headless:
		return
	var r: float = ship.radius
	if seat == "helm":
		var target: Transform3D = ship.global_transform.translated_local(Vector3(0, r * 0.45, r * 2.2))
		_camera.global_transform = _camera.global_transform.interpolate_with(target, 0.25)
	else:
		var turret := _turret_pos(ship, seat)
		var dir := _aim_dir(ship)
		var up: Vector3 = ship.global_basis.y
		var pos := turret - dir * 6.0 + up * 1.6
		_camera.global_position = pos
		if absf(dir.dot(up)) < 0.99:
			_camera.look_at(pos + dir, up)
	_hud.text = _hud_text(ship, seat)


func _turret_pos(ship: Node, seat: String) -> Vector3:
	for i in ship.types.size():
		if ship.seat_of[i] == seat:
			return ship.global_transform * Vector3(ship.cells[i])
	return ship.global_position


func _update_dead_view(me: Dictionary) -> void:
	if _headless:
		return
	var t := Time.get_ticks_msec() / 6000.0
	_camera.global_position = Vector3(cos(t) * 260, 90, sin(t) * 260)
	_camera.look_at(Vector3.ZERO, Vector3.UP)
	var wait: float = me.get("dead", 0.0)
	_hud.text = "Your ship was destroyed. Respawning in %d s..." % ceili(wait) if wait > 0.0 else "Waiting for a free seat..."


func _hud_text(ship: Node, seat: String) -> String:
	var lines := []
	lines.append("%s   seat: %s" % [ship.display_name(), {"helm": "PILOT", "gun1": "GUNNER 1", "gun2": "GUNNER 2"}.get(seat, seat)])
	lines.append("Hull %d%%   Shield %d / %d   Thrusters %d   Power %s" % [
		roundi(ship.health_fraction() * 100), roundi(ship.shield_hp), roundi(ship.shield_max),
		ship.count_alive("thruster"), "OK" if ship.has_power() else "DOWN"])
	if seat == "helm":
		lines.append("Mouse steer  WASD move  Space/Ctrl up/down  Q/E roll  Click fire (nose guns)")
	else:
		lines.append("Mouse aim  Click fire")
	lines.append("")
	lines.append("Seats (press number):")
	var n := 1
	for entry in seat_list():
		var s = arena.ships[entry[0]]
		var who := "bot"
		for p in arena.crew:
			if arena.crew[p].ship == entry[0] and arena.crew[p].seat == entry[1]:
				who = Net.players.get(p, "player")
		lines.append("  %d  %s %s  (%s)" % [n, s.design.name, entry[1], who])
		n += 1
	if multiplayer.is_server():
		lines.append("B  bots in empty seats: %s" % ("on" if arena.bots_enabled else "off"))
	return "\n".join(lines)
