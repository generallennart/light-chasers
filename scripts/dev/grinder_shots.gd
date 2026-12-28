extends Node
## Dev: stills of the grinder (Grinder, GrinderArt) from both seats.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      --my-ship=Ranger "--enemy-ship=Ranger@laser>grinder@laser>hook" --grinder-shots=DIR
## The enemy has it: we hang on its line and cut it with the real key. With the
## grinder on our own ship: somebody of the enemy hangs on ours.
## The wreck cards of the THRESHER sheet (tools/guides/thresher_shots.sh):
##   -- --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading
##      --grinder-meal --grinder-shots=DIR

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
	if "--grinder-meal" in OS.get_cmdline_user_args():
		await _meal(me)
		get_tree().quit()
		return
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
		# Once more from outside: somebody 14 m from the mouth, on the line.
		arena.crew[MAN] = {"team": foe.team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "eva": true, "carry": 0, "item": {}}
		arena.evas[MAN] = {"pos": s.global_transform * Grinder.mouth(s, part) + ahead * 17.0, "vel": Vector3.ZERO, "want": Vector3.ZERO, "air": 90.0, "team": foe.team, "sys": -1, "from": 0}
		s.hook_on = ""
		Grinder.latch(s, "", who, arena)
		await _wait(0.6)
		Engine.time_scale = 0.01
		await _still("line_words")
		await _close(s, part, [Vector3(13, 5, -20), Vector3(-15, 4, -14), Vector3(9, 6, -24)], "line_")
		Engine.time_scale = 1.0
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


## A Thresher with its bow at a Ranger's wreck: too hot at first, then its meal.
func _meal(from: Node) -> void:
	var spot: Vector3 = from.global_position + Vector3(900, 900, 0)
	var id: int = arena.spawn_ship_at(int(from.team), "Thresher", DesignLib.get_design("Thresher"), spot, 0.0, int(from.system))
	var prey_id: int = arena.spawn_ship_at(1 - int(from.team), "Ranger", DesignLib.get_design("Ranger"), spot + Vector3(0, 0, -200), 0.0, int(from.system))
	await _wait(0.5)
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	var s: Node = arena.ships[id]
	var prey: Node = arena.ships[prey_id]
	var brain: int = range(prey.types.size()).filter(func(i): return Defs.family(prey.types[i]) in Defs.BRAINS)[0]
	for i in prey.types.size():   # as a fight leaves it: shot open at the bow
		if prey.cells[i].z < prey.cells[brain].z and absi(prey.cells[i].x) <= 2:
			prey._destroy_part.rpc(i)
	prey.damage_module(brain, 99999.0, 0.0, arena)   # the real death: a wreck that is hot
	var mouth: Vector3 = Grinder.mouth(s, Grinder.mouths(s)[0])
	s.set_meta("tutorial_safe", true)   # the wreck blows at its bow
	var turned := Basis(Vector3.UP, 0.7)
	var hot := [true]
	_hold = func() -> void:
		s.velocity = Vector3.ZERO
		s.global_basis = Basis.IDENTITY
		s.online.fill(1)
		var o = arena.ships.get(prey_id)   # by id: it will be gone
		if hot[0]:
			s.global_position = spot
			if o != null:
				o.velocity = Vector3.ZERO
				o.global_basis = turned
				o.global_position = spot + mouth + Vector3(0, 0, -o.radius - 4.0)
				if o.wreck > 0.0:
					o.wreck = 24.0
			return
		for p in arena.scraps:   # follow the nearer half: the mouth 2 m off its skin
			if p.ship == prey_id:
				var b: Array = p.world[0]
				for c in p.world:
					if c[0].z - c[1] > b[0].z - b[1]:
						b = c
				s.global_position = b[0] + Vector3(0, 0, b[1] + 2.0) - mouth
				return
	arena.controller._set_heading_from(s)
	await _wait(3.0)
	arena.galaxy._flat_ctl.visible = false   # no names of clouds and stars in the cards
	print("[grinder] hot: '%s'" % arena.controller._volley_bar.tool_now)
	await _still("meal_hot")
	hot[0] = false
	arena.ships[prey_id].wreck = 0.05
	await _wait(6.0)
	print("[grinder] meal: '%s', %d pieces" % [arena.controller._volley_bar.tool_now, arena.scraps.size()])
	await _still("meal")
	await _wait(6.0)
	print("[grinder] meal: '%s'" % arena.controller._volley_bar.tool_now)
	await _still("meal_later")
	var eats: String = arena.controller._volley_bar.tool_now
	print("[grinder] a real wreck runs into the hold: %s" % ("PASS" if eats.begins_with("GRINDING A WRECK") and eats.contains("in the hold") else "FAIL"))
	await _close(s, Grinder.mouths(s)[0], [Vector3(-16, 9, 6), Vector3(-20, 8, -6), Vector3(-10, 14, 16), Vector3(16, 10, 8)], "meal_")


## The mouth itself, without the display, from near to a fighting distance.
func _close(s: Node3D, part: int, from := [Vector3(4, 2.5, -7), Vector3(-9, 5, -14), Vector3(30, 12, -50), Vector3(60, 25, -135)], what := "") -> void:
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
	for v: Vector3 in from:
		var at: Vector3 = s.global_transform * Grinder.mouth(s, part)
		cam.look_at_from_position(at + s.global_basis * v, at, s.global_basis.y)
		await _wait(0.15)
		await _still(what + "close_%d" % k)
		k += 1
