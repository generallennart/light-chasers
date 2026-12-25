extends Node
## Dev: stills of the grinder (Grinder, GrinderArt) from both seats.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      --my-ship=Ranger "--enemy-ship=Ranger@laser>grinder@laser>hook" --grinder-shots=DIR
## The enemy has it: we hang on its line and cut it with the real key. With the
## grinder on our own ship: somebody of the enemy hangs on ours.

const MAN := 77
var arena: Node
var _dir := ""
var _hold: Callable


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--grinder-shots="):
			_dir = a.trim_prefix("--grinder-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	process_physics_priority = 1000
	_go.call_deferred()


func _physics_process(_delta: float) -> void:
	if _hold.is_valid():
		_hold.call()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("[grinder] %s: %s" % [n, arena.controller.eva_hooked if arena.crew[1].get("eva", false) else []])


func _key(action: String, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = Keybinds.key(action)
	e.physical_keycode = Keybinds.key(action)
	e.pressed = down
	Input.parse_input_event(e)


func _go() -> void:
	var me: Node = null
	while me == null:
		await get_tree().process_frame
		me = arena.ships.get(arena._aboard())
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != me.team:
			foe = arena.ships[id]
	await _wait(3.0)
	var mine: bool = not Grinder.mouths(me).is_empty()
	var s: Node = me if mine else foe
	var o: Node = foe if mine else me
	var part: int = Grinder.mouths(s)[0]
	# The other ship 90 m ahead and to the side, both still.
	_hold = func() -> void:
		s.online.fill(1)
		s.velocity = Vector3.ZERO
		o.velocity = Vector3.ZERO
		o.global_basis = s.global_basis
		o.global_position = s.global_transform * Vector3(45, -6, -100)
	await _wait(0.5)
	var mouth: Vector3 = s.global_transform * Grinder.mouth(s, part)
	var ahead: Vector3 = -s.global_basis.z
	var who := MAN if mine else 1
	if mine:
		arena.crew[MAN] = {"team": foe.team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "eva": true, "carry": 0, "item": {}}
		arena.evas[MAN] = {"pos": mouth + ahead * 70.0, "vel": Vector3.ZERO, "want": Vector3.ZERO, "air": 90.0, "team": foe.team, "sys": -1, "from": 0}
	else:
		arena.eva_start(1, mouth + ahead * 9.0 + s.global_basis.x * 3.0, Vector3.ZERO, me)
		var to: Vector3 = s.global_basis.inverse() * (mouth - arena.evas[1].pos)
		arena.controller._walk_yaw = atan2(-to.x, -to.z)
		arena.controller._look_pitch = 0.0
		await _wait(0.6)
		await _still("suit_near_mouth")
		arena.evas[1].pos = mouth + ahead * 70.0
		arena.evas[1].vel = Vector3.ZERO
		arena.evas[1].erase("frame")
		arena.evas[1]["frame"] = -1
		arena.controller._walk_yaw = PI
		await _wait(0.5)
		await _still("suit_70m")
	Grinder.latch(s, "", who, arena)
	await _wait(0.4)
	await _still("own_line" if mine else "suit_hooked")
	await _wait(1.2)
	await _still("own_line_half" if mine else "suit_hooked_half")
	if mine:
		await _wait(1.6)
		await _still("own_bite")
		await _close(s, part)
	else:
		_key("fix", true)
		await _wait(0.6)
		await _still("suit_cutting")
		await _wait(0.6)
		_key("fix", false)
		await _still("suit_free")
		print("[grinder] cut by the real key: %s" % ("PASS" if s.hook_on == "" and arena.evas.has(1) else "FAIL"))
		arena.evas[1].erase("free_until")   # no rest before the second line
		arena.evas[1].pos = s.global_transform * Grinder.mouth(s, part) + ahead * 70.0
		Grinder.latch(s, "", who, arena)
		await _wait(5.0)
		await _still("suit_dead")
	get_tree().quit()


## The mouth itself, without the display, from near to a fighting distance.
func _close(s: Node3D, part: int) -> void:
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	arena.controller._split.set_process(false)
	arena.controller.set_process(false)
	get_viewport().disable_3d = false
	var cam := Camera3D.new()
	cam.far = 200000.0
	arena.add_child(cam)
	cam.make_current()
	var k := 0
	for v in [Vector3(4, 2.5, -7), Vector3(-9, 5, -14), Vector3(30, 12, -50), Vector3(60, 25, -135)]:
		var at: Vector3 = s.global_transform * Grinder.mouth(s, part)
		cam.look_at_from_position(at + s.global_basis * v, at, s.global_basis.y)
		await _wait(0.15)
		await _still("close_%d" % k)
		k += 1
