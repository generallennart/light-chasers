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
var _notice: Label
var _markers: Control
## Mouse wheel: camera distance. Hold right mouse: close-up.
var _zoom := 1.0
var _fov := 75.0
var _stick := Vector2.ZERO        # helm virtual stick from mouse
var _aim_yaw := 0.0                # gunner view, relative to ship
var _aim_pitch := 0.15
var _headless := DisplayServer.get_name() == "headless"
# On foot (ship-local coordinates).
var _walk_pos := Vector3.ZERO
var _walk_yaw := 0.0
var _look_pitch := -0.2
var _walk_ship := 0
## Volleys: each click adds one; the host fires every charged gun of your seat.
var _volley := 0
var _autofire: Dictionary = {}     # seat -> bool (C toggles), FTL-style autofire
var _auto_wait := 0.0
var _volley_label: Label
var _report: Array = []            # [time, text] results of your own shots
var _tile_box: MeshInstance3D
var _tile_mat: StandardMaterial3D


func teleport(local: Vector3) -> void:
	_walk_pos = local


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
	_notice = Label.new()
	_notice.add_theme_font_size_override("font_size", 26)
	_notice.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_notice.position = Vector2(-300, 40)
	_notice.custom_minimum_size = Vector2(600, 0)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layer.add_child(_notice)
	Net.settings_changed.connect(_show_notice)
	_markers = preload("res://scripts/combat/markers.gd").new()
	_markers.arena = arena
	_markers.controller = self
	layer.add_child(_markers)
	layer.move_child(_markers, 0)
	var own := preload("res://scripts/combat/ship_panel.gd").new()
	own.arena = arena
	own.controller = self
	layer.add_child(own)
	own.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	own.position = Vector2(16, get_viewport().get_visible_rect().size.y - 306)
	var view := preload("res://scripts/combat/target_view.gd").new()
	view.arena = arena
	view.controller = self
	layer.add_child(view)
	var tgt := preload("res://scripts/combat/ship_panel.gd").new()
	tgt.arena = arena
	tgt.controller = self
	tgt.show_target = true
	layer.add_child(tgt)
	var place := func():
		var vs := get_viewport().get_visible_rect().size
		own.position = Vector2(16, vs.y - 306)
		view.position = Vector2(vs.x - 470, 16)
		tgt.position = Vector2(vs.x - 316, 380)
	place.call()
	get_viewport().size_changed.connect(place)
	_volley_label = Label.new()
	_volley_label.add_theme_font_size_override("font_size", 18)
	_volley_label.add_theme_constant_override("outline_size", 6)
	_volley_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_volley_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_volley_label.set_anchors_preset(Control.PRESET_CENTER)
	_volley_label.custom_minimum_size = Vector2(520, 0)
	_volley_label.position = Vector2(-260, 40)
	layer.add_child(_volley_label)
	_place_volley_label()
	get_viewport().size_changed.connect(_place_volley_label)
	# The declared target tile: a pulsing gold box seen through everything,
	# in the main view and in the target window.
	_tile_box = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 1.3
	_tile_box.mesh = bm
	_tile_mat = StandardMaterial3D.new()
	_tile_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tile_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tile_mat.no_depth_test = true
	_tile_mat.render_priority = 5
	_tile_mat.albedo_color = Color(1.0, 0.85, 0.1, 0.5)
	_tile_box.material_override = _tile_mat
	_tile_box.visible = false
	add_child(_tile_box)


func _place_volley_label() -> void:
	var vs := get_viewport().get_visible_rect().size
	_volley_label.position = Vector2(vs.x / 2.0 - 260, vs.y - 110)


## Called by the arena when one of YOUR shots lands (or misses).
func on_my_impact(_kind: int, text: String) -> void:
	if text != "":
		_report.append([Time.get_ticks_msec() / 1000.0, text])


## Anyone aboard: declare a tile on a ship (from the target panel).
func declare_tile(target_id: int, module: int) -> void:
	var me := _my()
	var on_ship: int = me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0)
	if on_ship == 0:
		return
	_call("declare_tile", [on_ship, target_id, module])


func show_hit(kind: int) -> void:
	if _markers:
		_markers.show_hit(kind)


func on_ping(who: String, label: String) -> void:
	if _notice:
		_show_notice("%s pinged: %s" % [who, label])


func send_ping(ship_id: int, local: Vector3, label: String) -> void:
	_call("ping", [ship_id, local, label])


## Ping whatever is under the crosshair: a module, an asteroid or a spot in space.
func _ping_crosshair() -> void:
	var from := _camera.global_position
	var dir := -_camera.global_basis.z
	var best_t := 400.0
	var hit_ship = null
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive:
			continue
		var t: float = _ray_sphere(from, dir, s.global_position, s.radius)
		if t > 0.0 and t < best_t:
			best_t = t
			hit_ship = s
	var hit_rock := false
	for rk in arena.rocks:
		var t: float = _ray_sphere(from, dir, rk[0], rk[1])
		if t > 0.0 and t < best_t:
			best_t = t
			hit_ship = null
			hit_rock = true
	var point := from + dir * (best_t if (hit_ship or hit_rock) else 220.0)
	if hit_ship:
		var local: Vector3 = hit_ship.global_transform.affine_inverse() * point
		var m: int = hit_ship.nearest_module(local + Vector3(0, 0.9, 0), 99.0)
		var verb := "attack" if hit_ship.team != _my().get("team", 0) else "help"
		send_ping(hit_ship.ship_id, Vector3(hit_ship.cells[m]) if m >= 0 else local, "%s %s %s" % [verb, hit_ship.design.name, hit_ship.types[m] if m >= 0 else ""])
	else:
		send_ping(0, point, "asteroid" if hit_rock else "go here")


func _ray_sphere(o: Vector3, d: Vector3, c: Vector3, r: float) -> float:
	var oc := o - c
	var b := oc.dot(d)
	var disc := b * b - (oc.length_squared() - r * r)
	if disc < 0.0:
		return -1.0
	return -b - sqrt(disc)


## Anyone aboard: lock the enemy closest to the crosshair for the whole crew.
func _lock_target() -> void:
	var me := _my()
	var on_ship: int = me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0)
	if on_ship == 0 or not arena.ships.has(on_ship) or arena.ships[on_ship].team != me.team:
		return
	var fwd := -_camera.global_basis.z
	var best := 0
	var best_dot := 0.94
	for id in arena.ships:
		var s = arena.ships[id]
		if s.team != me.team and s.alive:
			var d: float = (s.global_position - _camera.global_position).normalized().dot(fwd)
			if d > best_dot:
				best_dot = d
				best = id
	_call("lock_target", [on_ship, best])


## Every settings change is announced to every player.
func _show_notice(text: String) -> void:
	_notice.text = text
	_notice.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(4.0)
	tw.tween_property(_notice, "modulate:a", 0.0, 1.0)


func my() -> Dictionary:
	return _my()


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
		if _my().get("walk", 0) != 0:
			_walk_yaw -= event.relative.x * AIM_SENS
			_look_pitch = clampf(_look_pitch - event.relative.y * AIM_SENS, -1.2, 1.0)
		elif seat == "helm":
			_stick += event.relative * MOUSE_TURN
			_stick = _stick.limit_length(1.0)
		else:
			_aim_yaw -= event.relative.x * AIM_SENS
			_aim_pitch = clampf(_aim_pitch - event.relative.y * AIM_SENS, -1.3, 1.3)
	elif event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_9:
		_switch_seat(event.keycode - KEY_1)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_B and multiplayer.is_server():
		Net.set_setting("bots", (int(Net.settings.bots) + 1) % Net.BOT_MODES.size())
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F:
		_call("request_stand" if _my().get("seat", "") != "" else "request_sit")
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		_call("hook")
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T:
		_lock_target()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		_zoom = clampf(_zoom * 0.88, 0.35, 3.0)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_zoom = clampf(_zoom / 0.88, 0.35, 3.0)
	elif (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_V) \
			or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_MIDDLE):
		_ping_crosshair()
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _my().get("walk", 0) != 0:
		_fire_pistol()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _my().get("seat", "") != "":
		_volley += 1
	elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C and _my().get("seat", "") != "":
		var seat: String = _my().seat
		_autofire[seat] = not _autofire.get(seat, false)
		_show_notice("Autofire %s: guns fire the moment the whole volley is charged" % ("ON" if _autofire[seat] else "OFF"))


func _call(method: String, args: Array = []) -> void:
	if multiplayer.is_server():
		arena.callv(method, args)
	else:
		Callable(arena, "rpc_id").callv([1, method] + args)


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


func _process(delta: float) -> void:
	if _headless:
		return
	var team: int = _my().get("team", -1)
	if team >= 0:
		for id in arena.ships:
			arena.ships[id].set_view_team(team)
	var want := 28.0 if Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) else 75.0
	_fov = lerpf(_fov, want, clampf(delta * 10.0, 0.0, 1.0))
	_camera.fov = _fov
	_update_tile_box()
	_update_volley_label()


func _update_tile_box() -> void:
	var me := _my()
	var mine = arena.ships.get(me.get("ship", 0), arena.ships.get(me.get("walk", 0)))
	var t = arena.ships.get(mine.target_id) if mine else null
	if t == null or not t.alive or mine.target_module < 0 or mine.target_module >= t.cells.size():
		_tile_box.visible = false
		return
	var now := Time.get_ticks_msec() / 1000.0
	_tile_box.visible = true
	_tile_box.global_transform = t.global_transform.translated_local(Vector3(t.cells[mine.target_module]))
	_tile_box.scale = Vector3.ONE * (1.0 + 0.15 * sin(now * 7.0))
	_tile_mat.albedo_color.a = 0.5 + 0.3 * sin(now * 7.0)


func _update_volley_label() -> void:
	var me := _my()
	var lines := []
	var ship = arena.ships.get(me.get("ship", 0))
	var seat: String = me.get("seat", "")
	if ship and seat != "":
		var full: float = ship.seat_full_charge(seat)
		var first: float = ship.seat_charge(seat)
		var bar := ""
		for k in 10:
			bar += "|" if k < floori(full * 10.0) else "."
		if full >= 1.0:
			lines.append("VOLLEY READY  click to fire")
		elif first >= 1.0:
			lines.append("[%s] %d%%   some guns ready" % [bar, roundi(full * 100)])
		else:
			lines.append("[%s] %d%% charging" % [bar, roundi(full * 100)])
		if _autofire.get(seat, false):
			lines[0] += "   AUTOFIRE"
		# Crew-wide strip so the crew can call "fire together".
		var strip := []
		for st in ship.seats():
			var c: float = ship.seat_full_charge(st)
			strip.append("%s %s" % [{"helm": "PILOT", "gun1": "GUN 1", "gun2": "GUN 2"}.get(st, st), "READY" if c >= 1.0 else "%d%%" % roundi(c * 100)])
		lines.append("   ".join(strip))
		_cross.modulate = Color(0.4, 1.0, 0.5) if full >= 1.0 else Color(1, 1, 1, 0.7)
	var now := Time.get_ticks_msec() / 1000.0
	while not _report.is_empty() and now - _report[0][0] > 3.0:
		_report.pop_front()
	if not _report.is_empty():
		var parts := []
		for r in _report:
			parts.append(r[1])
		lines.append("YOUR SHOTS: " + ",  ".join(parts.slice(maxi(0, parts.size() - 6))))
	_volley_label.text = "\n".join(lines)
	_volley_label.modulate = Color(0.45, 1.0, 0.55) if lines and lines[0].begins_with("VOLLEY READY") else Color(1.0, 0.9, 0.5)


func _physics_process(delta: float) -> void:
	var me := _my()
	if me.get("walk", 0) != 0 and arena.ships.has(me.walk):
		_walk(arena.ships[me.walk], delta)
		return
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
		# A/D roll around the forward axis like a screw. Rotating about local
		# -Z by a positive angle rolls clockwise from the pilot's view.
		var roll := Input.get_axis("move_left", "move_right")
		var strafe := 0.0
		if Input.is_physical_key_pressed(KEY_Z):
			strafe -= 1.0
		if Input.is_physical_key_pressed(KEY_X):
			strafe += 1.0
		# Mouse points the nose (pitch and yaw). W/S thrust or brake/reverse.
		input = {
			"move": Vector3(strafe, Input.get_axis("move_down", "move_up"), Input.get_axis("move_forward", "move_back")),
			"turn": Vector3(-_stick.y, -_stick.x, roll),
			"volley": _volley,
		}
	else:
		input = {"aim": _aim_dir(ship), "volley": _volley}
	_auto_wait -= delta
	if _autofire.get(seat, false) and _auto_wait <= 0.0 and ship.seat_full_charge(seat) >= 1.0:
		_volley += 1
		_auto_wait = 0.6
	if multiplayer.is_server():
		ship.inputs[seat] = input
	else:
		arena.submit_input.rpc_id(1, ship.ship_id, seat, input)
	_update_view(ship, seat)


func _walk(ship: Node, delta: float) -> void:
	if _walk_ship != ship.ship_id:
		_walk_ship = ship.ship_id
		var known = arena.avatar_pos.get(multiplayer.get_unique_id())
		if known != null and known[0] == ship.ship_id:
			_walk_pos = known[1]
	if not _headless:
		var input := Vector2(Input.get_axis("move_left", "move_right"), Input.get_axis("move_forward", "move_back"))
		var move := Basis(Vector3.UP, _walk_yaw) * Vector3(input.x, 0, input.y)
		_walk_pos += move.limit_length(1.0) * Defs.WALK_SPEED * delta
	var b: Rect2 = ship.deck_bounds()
	_walk_pos = Vector3(clampf(_walk_pos.x, b.position.x, b.end.x), ship.deck_y() + 0.9, clampf(_walk_pos.z, b.position.y, b.end.y))
	if multiplayer.is_server():
		arena.avatar_state(ship.ship_id, _walk_pos, _walk_yaw)
	else:
		arena.avatar_state.rpc_id(1, ship.ship_id, _walk_pos, _walk_yaw)
		arena.avatar_pos[multiplayer.get_unique_id()] = [ship.ship_id, _walk_pos, _walk_yaw]
	var target: int = ship.nearest_module(_walk_pos, Defs.REACH)
	if not _headless and Input.is_physical_key_pressed(KEY_R) and target >= 0:
		if multiplayer.is_server():
			arena.work(ship.ship_id, target, delta)
		else:
			arena.work.rpc_id(1, ship.ship_id, target, delta)
	if _headless:
		return
	# Over-the-shoulder camera.
	var look := Basis.from_euler(Vector3(_look_pitch, _walk_yaw, 0))
	var head: Vector3 = ship.global_transform * (_walk_pos + Vector3(0, 0.7, 0))
	var back: Vector3 = ship.global_basis * (look * Vector3(0.7, 0.4, 3.2) * _zoom)
	_camera.global_position = head + back
	var fwd: Vector3 = ship.global_basis * (look * Vector3.FORWARD)
	if absf(fwd.dot(ship.global_basis.y)) < 0.99:
		_camera.look_at(_camera.global_position + fwd, ship.global_basis.y)
	_hud.text = _walk_hud(ship, target)


func _fire_pistol() -> void:
	var me := _my()
	var best := 0
	var best_dot := 0.97
	var fwd := -_camera.global_basis.z
	for p in arena.crew:
		var c = arena.crew[p]
		if c.team != me.team and c.walk == me.walk and arena.avatar_pos.has(p):
			var ship = arena.ships[me.walk]
			var world: Vector3 = ship.global_transform * (arena.avatar_pos[p][1] as Vector3)
			var d := (world - _camera.global_position).normalized().dot(fwd)
			if d > best_dot:
				best_dot = d
				best = p
	if best != 0:
		_call("shoot_crew", [best])


func _walk_hud(ship: Node, target: int) -> String:
	var me := _my()
	var friendly: bool = ship.team == me.team
	var lines := []
	lines.append("ON FOOT  %s %s   Your health %d" % ["aboard" if friendly else "BOARDING ENEMY", ship.display_name(), roundi(me.hp)])
	lines.append("Hull %d%%   Shield %d   Fuel %d%%   Power %s" % [roundi(ship.health_fraction() * 100), roundi(ship.shield_hp), roundi(ship.fuel), "OK" if ship.has_power() else "DOWN"])
	if target >= 0:
		var t: String = ship.types[target]
		var verb := "sabotage" if not friendly else ("refuel" if t == "reactor" and ship.fuel < 100.0 and ship.hp[target] > 0.0 else "repair")
		lines.append("Hold R: %s %s (%d / %d)" % [verb, t, roundi(ship.hp[target]), roundi(ship.max_hp[target])])
	lines.append("WASD walk  Mouse look  F take nearest seat  G grappling hook  Click pistol  T lock target  V ping  Wheel zoom")
	return "\n".join(lines)


## Strafe uses the two keys right of left Shift: Y/X on German keyboards,
## Z/X on US ones. Show whatever this keyboard has printed on them.
func _strafe_keys() -> String:
	var a := OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(KEY_Z))
	var b := OS.get_keycode_string(DisplayServer.keyboard_get_keycode_from_physical(KEY_X))
	return "%s/%s" % [a, b]


func _aim_dir(ship: Node) -> Vector3:
	var local := Basis.from_euler(Vector3(_aim_pitch, _aim_yaw, 0.0)) * Vector3.FORWARD
	return (ship.global_basis * local).normalized()


func _update_view(ship: Node, seat: String) -> void:
	if _headless:
		return
	var r: float = ship.radius
	if seat == "helm":
		var target: Transform3D = ship.global_transform.translated_local(Vector3(0, r * 0.45, r * 2.2) * _zoom)
		_camera.global_transform = _camera.global_transform.interpolate_with(target, 0.25)
	else:
		var turret := _turret_pos(ship, seat)
		var dir := _aim_dir(ship)
		var up: Vector3 = ship.global_basis.y
		var pos := turret - dir * 6.0 * _zoom + up * 1.6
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
	lines.append("Hull %d%%   Shield %d / %d   Fuel %d%%   Power %s" % [
		roundi(ship.health_fraction() * 100), roundi(ship.shield_hp), roundi(ship.shield_max),
		roundi(ship.fuel), "OK" if ship.has_power() else "DOWN"])
	lines.append("Working: " + ship.parts_summary())
	lines.append("F  leave the seat (walk, repair, refuel at the reactor, board with G)")
	if seat == "helm":
		lines.append("Mouse points the nose  W/S thrust / brake  A/D roll  %s sideways  Q/E up/down" % _strafe_keys())
	else:
		lines.append("Mouse aim")
	lines.append("Click fires a VOLLEY (every charged gun)  C autofire  T lock ship  Tab + click a tile on the target panel to declare it")
	lines.append("V or middle mouse ping  Wheel zoom  Hold right mouse close-up")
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
	lines.append("Bots: %s%s" % [Net.BOT_MODES[Net.settings.bots], "   (B to change)" if multiplayer.is_server() else ""])
	if Net.is_offline_session():
		lines.append("Offline practice")
	return "\n".join(lines)
