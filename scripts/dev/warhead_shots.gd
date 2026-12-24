extends Node
## Dev: stills of the antimatter warhead (Warhead, WarheadArt).
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading --all-parts
##      --my-ship=Vanguard --enemy-ship=Watchtower --warhead-shots=DIR:PART
## PART: violet  its light, its blast, a raised shield and a cloak in one view
##       seat60, seat200, seat600  the target's own seat at that distance, from
##            the open doors to the blast (--shielded = our shield takes it)
##       blast60, blast200, blast600  only the blast, from that far (free camera),
##            ownblast  from the target's own seat
##       dud    shot down half way, by point defence or a gun, or too close
##       by, near, gunner  the line seen by a third ship 260 m aside, by one that
##            stands in its reach, and by the crew that fires it
##       cost   ms a frame without a blast, with the charge's and with the warhead's
##       doors  the launcher from outside, step by step
##       side   the line, flight and blast seen by a third ship from the side
## --flash = no stills, for a film: only the blast of that seat.

var arena: Node
var _dir := ""
var _part := "violet"
var _hold: Callable
var _cam: Camera3D


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--warhead-shots="):
			var q := a.trim_prefix("--warhead-shots=").split(":")
			_dir = q[0]
			_part = q[1]
	DirAccess.make_dir_recursive_absolute(_dir)
	process_physics_priority = 1000
	_go.call_deferred()


func _physics_process(_delta: float) -> void:
	if _hold.is_valid():
		_hold.call()


func _process(_delta: float) -> void:
	if _cam:
		_cam.make_current()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	if not "--flash" in OS.get_cmdline_user_args():
		get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [_dir, _part, n])
	print("[warhead] %s %s" % [_part, n])


## A camera of our own, without any plates.
func _free(at: Vector3, to: Vector3, fov := 50.0) -> void:
	if _cam == null:
		_cam = Camera3D.new()
		_cam.far = 20000.0
		get_tree().root.disable_3d = false   # the split view draws into its own windows
		arena.add_child(_cam)
		arena.controller.process_mode = Node.PROCESS_MODE_DISABLED
		for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
			c.visible = false
	_cam.fov = fov
	_cam.global_position = at
	_cam.look_at(to)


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
	if _part == "violet":
		await _violet(me, foe)
	elif _part == "jump":
		await _jump(me, foe)
	elif _part == "doors":
		await _open(me, foe)
	elif _part == "dud":
		await _dud(me, foe)
	elif _part in ["by", "gunner", "near"]:
		await _others(me, foe)
	elif _part == "cost":
		await _cost(me, foe)
	elif "blast" in _part:
		await _blast(me, foe)
	else:
		await _flight(me, foe, 200.0 if _part == "side" else float(_part.trim_prefix("seat")))
	get_tree().quit()


func _strong(s: Node, shield: bool) -> void:
	s.online.fill(1)
	s.velocity = Vector3.ZERO
	s.ang_velocity = Vector3.ZERO
	s.cooldown.fill(9.0)
	for k in s.shield_arc_hp.size():
		s.shield_arc_hp[k] = s.arc_max(k) if shield else 0.0


func _violet(me: Node, foe: Node) -> void:
	var o: Vector3 = me.global_position + Vector3(0, 400, 0)
	var veil: Node = arena.ships[arena.spawn_ship_at(foe.team, "Ranger@control>cloak", DesignLib.get_design("Ranger@control>cloak"), o + Vector3(75, 0, -30), 0.0)]
	var put := func(s: Node, at: Vector3, yaw: float) -> void:
		s.global_position = o + at
		s.global_basis = Basis(Vector3.UP, yaw)
	_hold = func() -> void:
		_strong(me, true)
		_strong(foe, false)
		_strong(veil, false)
		put.call(foe, Vector3(-52, -4, 16), 0.5)
		put.call(me, Vector3(12, -14, 32), -0.7)
		put.call(veil, Vector3(62, 4, 8), 0.9)
		foe.target_id = me.ship_id
		if foe.doors_part >= 0:
			foe.doors_t = 3.0
	_free(o + Vector3(0, 46, 92), o + Vector3(0, 2, 0), 64.0)
	var i: int = foe.types.find("rocket_l")
	print("[warhead] launcher %d, loaded %s, cloak %s" % [i, Warhead.load_one(foe, i), "cloak" in veil.types])
	await _wait(0.3)
	foe.seat_of[i] = "none"   # its bot would shut it again: the target is too near
	foe.doors_t = 3.0
	foe.doors_part = i
	foe.doors_bow = Vector3.UP
	await _wait(2.2)
	var at: Vector3 = o + Vector3(4, 12, -60)
	Cloak.start(veil, arena)
	await _wait(0.75)
	arena._impact.rpc(me.global_position + Vector3(0, 8, 22), arena.IMPACT_SHIELD, foe.ship_id, foe.team, "", me.ship_id, 0, 5.0, false, "laser")
	WarheadArt.blast(arena, at, Warhead.REACH, -1, [])
	await _wait(0.25)
	await _still("1_all")
	await _wait(0.45)
	await _still("2_all")
	await _wait(0.7)
	await _still("3_all")


## The same ship twice at 600 m: its warhead doors open on the left, its jump
## drive charging on the right. Can one be taken for the other?
func _jump(me: Node, foe: Node) -> void:
	var o: Vector3 = me.global_position + Vector3(0, 400, 0)
	const D := "Watchtower@scanner>jump"
	var two: Array = []
	for k in 2:
		two.append(arena.ships[arena.spawn_ship_at(foe.team, D, DesignLib.get_design(D), o + Vector3(-45 + 90 * k, 0, 0), 0.0)])
	print("[warhead] drives ", two[1].types.count("jump"))
	var i: int = two[0].types.find("rocket_l")
	var load := {"charge": 0.0}
	_hold = func() -> void:
		_strong(me, true)
		me.global_position = o + Vector3(0, -900, 0)
		foe.global_position = o + Vector3(0, -900, 300)
		for k in 2:
			_strong(two[k], false)
			two[k].global_position = o + Vector3(-45 + 90 * k, 0, 0)
			two[k].global_basis = Basis(Vector3.UP, PI + 0.35)
		two[1].jump_charge = load.charge
		if two[0].doors_part >= 0:
			two[0].doors_t = 3.0
	_free(o + Vector3(0, 130, 585), o, 75.0)
	Warhead.load_one(two[0], i)
	await _wait(0.4)
	two[0].seat_of[i] = "none"
	two[0].doors_t = 3.0
	two[0].doors_part = i
	two[0].doors_bow = Vector3.UP
	await _wait(2.2)
	for c in [0.3, 0.7, 0.97]:
		load.charge = c
		await _wait(0.9)
		_free(o + Vector3(0, 130, 585), o, 75.0)
		await _wait(0.1)
		await _still("600m_%d" % int(c * 100))
		_free(o + Vector3(0, 130, 585), o, 15.0)
		await _wait(0.1)
		await _still("zoom_%d" % int(c * 100))


func _open(me: Node, foe: Node) -> void:
	var i: int = foe.types.find("rocket_l")
	Warhead.load_one(foe, i)
	_hold = func() -> void:
		_strong(me, false)
		_strong(foe, false)
		foe.target_id = me.ship_id
	var at: Vector3 = foe.global_transform * foe.cell_pos(i)
	_free(at + foe.global_basis * Vector3(9, 8, 13), at + Vector3.UP * 1.5)
	await _wait(0.3)
	await _still("0_shut")
	Warhead.open(foe, i, "helm", arena)
	for k in 4:
		await _wait(0.5)
		await _still("%d_opens" % (k + 1))
	_free(at + foe.global_basis * Vector3(45, 25, 60), at)
	await _wait(0.1)
	await _still("5_from_75m")
	await _wait(3.1)
	await _still("6_away")


func _flight(me: Node, foe: Node, gap: float) -> void:
	var home: Vector3 = me.global_position
	var basis: Basis = me.global_basis
	var i: int = foe.types.find("rocket_l")
	var shield := "--shielded" in OS.get_cmdline_user_args()
	for s in [me, foe]:
		for k in s.types.size():
			s.max_hp[k] *= 50.0
			s.hp[k] = s.max_hp[k]
	_hold = func() -> void:
		_strong(me, shield)
		_strong(foe, false)
		me.global_position = home
		me.global_basis = basis
		foe.global_position = home - basis.z * gap + basis.x * gap * 0.12
		foe.global_basis = Basis.looking_at(home - foe.global_position, Vector3.UP)
		foe.target_id = me.ship_id
		if arena.crew.has(1):
			arena.crew[1].hp = Defs.CREW_HP * 50.0
	arena.controller._call("lock_target", [me.ship_id, foe.ship_id])
	if _part == "side":
		var mid := home - basis.z * gap * 0.5
		_free(mid + basis.x * 210.0 + Vector3(0, 60, 0), mid + Vector3(0, 20, 0), 60.0)
	await _wait(1.5)
	Warhead.load_one(foe, i)
	Warhead.open(foe, i, "helm", arena)
	await _wait(3.0)
	var t0 := Time.get_ticks_usec()
	for k in 20:
		Warhead.doors_way(arena, foe)
	print("[warhead] one look at the way: %.2f ms" % ((Time.get_ticks_usec() - t0) / 20000.0))
	await _still("1_doors")
	while not arena._proj_nodes.values().any(func(m): return m.get_meta("weapon", "") == Warhead.WEAPON):
		await _wait(0.05)
	await _wait(1.6)
	await _still("2_away")
	var last := INF
	while last > gap * 0.45:
		await _wait(0.05)
		for m in arena._proj_nodes.values():
			if m.get_meta("weapon", "") == Warhead.WEAPON:
				last = m.position.distance_to(home)
	await _still("3_half")


## The blast on our own hull, or on our raised shield (--shielded).
func _blast(me: Node, foe: Node) -> void:
	var shield := "--shielded" in OS.get_cmdline_user_args()
	var home: Vector3 = me.global_position
	var basis: Basis = me.global_basis
	for k in me.types.size():
		me.max_hp[k] *= 50.0
		me.hp[k] = me.max_hp[k]
	_hold = func() -> void:
		_strong(me, shield)
		me.global_position = home
		me.global_basis = basis
		foe.global_position = home + Vector3(0, 3000, 0)
	var way := (basis * Vector3(0.2, 0.75, -0.65)).normalized()
	if shield and not me.shield_mods.is_empty():
		way = (basis * me.arc_dir(0) + Vector3(0, 0.15, 0)).normalized()
	if _part != "ownblast":
		var far := float(_part.trim_prefix("blast"))
		_free(home + (basis * Vector3(0.75, 0.3, 0.6)).normalized() * far, home, 60.0)
	await _wait(1.2)
	var hit = arena.visual_stop(foe.ship_id, foe.team, home + way * 90.0, home, Defs.WEAPONS[Warhead.WEAPON])
	if hit != null:
		hit += way * 0.6   # as Warhead.arrive: still outside the shield
	print("[warhead] struck at %s, shield %s" % [hit, me.shield_arc_for(home + way * 90.0)])
	_hold = func() -> void:
		if arena.crew.has(1):
			arena.crew[1].hp = Defs.CREW_HP * 50.0
	Warhead.blast(arena, hit if hit != null else home, -1, Warhead.REACH, {"struck": 0 if shield else me.ship_id, "team": foe.team, "owner": foe.ship_id, "seat": ""})
	var t := 0.0
	for q in [[0.1, "1_point"], [0.32, "2_ball"], [0.6, "3_thins"], [1.4, "4_threads"]]:
		await _wait(q[0] - t)
		t = q[0]
		await _still(q[1])
	await _wait(2.0)


func _dud(me: Node, foe: Node) -> void:
	_hold = func() -> void:
		foe.global_position = me.global_position + Vector3(0, 3000, 0)
	var at: Vector3 = me.global_position + me.global_basis * Vector3(0, 25, -60)
	_free(at + me.global_basis * Vector3(14, 6, 30), at)
	await _wait(1.0)
	arena._impact.rpc(at, arena.IMPACT_SHOT, foe.ship_id, foe.team, "", 0, -1, 0.0, false, Warhead.WEAPON)
	var t := 0.0
	for q in [[0.06, "1_breaks"], [0.3, "2_dark"], [1.2, "3_drifts"]]:
		await _wait(q[0] - t)
		t = q[0]
		await _still(q[1])


## The same shot at a third ship, from the seats it does not fly at.
func _others(me: Node, foe: Node) -> void:
	var o: Vector3 = me.global_position
	var basis: Basis = me.global_basis
	var gunner := _part == "gunner"
	var by: Node = me if gunner else foe
	var goal: Node = foe
	if not gunner:
		goal = arena.ships[arena.spawn_ship_at(me.team, "Vanguard", DesignLib.get_design("Vanguard"), o + basis * Vector3(-90, 0, -260), 0.0)]
	var aside := 45.0 if _part == "near" else 260.0
	_hold = func() -> void:
		for s in [me, foe, goal]:
			_strong(s, false)
		me.global_position = o
		me.global_basis = basis
		if gunner:
			foe.global_position = o + basis * Vector3(30, 0, -320)
		else:
			goal.global_position = o + basis * Vector3(-aside * 0.35, 0, -aside * 0.95)
			foe.global_position = goal.global_position + basis * Vector3(240, 0, -90)
			foe.global_basis = Basis.looking_at(goal.global_position - foe.global_position, Vector3.UP)
		by.target_id = goal.ship_id
	await _wait(1.5)
	var i: int = by.types.find("rocket_l")
	Warhead.load_one(by, i)
	Warhead.open(by, i, "helm", arena)
	await _wait(3.0)
	await _still("1_doors")


func _cost(me: Node, foe: Node) -> void:
	var o: Vector3 = me.global_position
	_hold = func() -> void:
		_strong(me, false)
		_strong(foe, false)
		me.global_position = o
		foe.global_position = o + me.global_basis * Vector3(20, 0, -200)
		foe.target_id = me.ship_id
		if foe.doors_part >= 0:
			foe.doors_t = 4.0
	await _wait(1.5)
	var ms := func() -> float:
		var all := []
		for k in 9:
			var t := Time.get_ticks_usec()
			await get_tree().process_frame
			all.append((Time.get_ticks_usec() - t) / 1000.0)
		all.sort()
		return all[all.size() / 2]
	# Our blast against the charge's it borrowed before, both held still at their
	# fullest over the struck ship, turn by turn so that the machine's own load
	# hits them alike.
	var ball := MeshInstance3D.new()
	ball.mesh = WarheadArt._ball()
	ball.scale = Vector3.ONE * Warhead.REACH
	arena._fx_root.add_child(ball)
	ball.global_position = o + Vector3(0, 6, 0)
	var old := ShaderMaterial.new()
	old.shader = preload("res://assets/shaders/charge_ball.gdshader")
	old.set_shader_parameter("size", Warhead.REACH)
	old.set_shader_parameter("age", 0.3)
	var got := {"none": [], "charge": [], "warhead": []}
	for turn in 8:
		for kind: String in got:
			ball.visible = kind != "none"
			ball.material_override = old if kind == "charge" else WarheadArt._mat("ball")
			await _wait(0.2)
			got[kind].append(await ms.call())
	for kind: String in got:
		var all: Array = got[kind]
		var a := all.slice(0, 4)
		var b := all.slice(4)
		a.sort()
		b.sort()
		print("[warhead] cost, quality %d, %s: %.1f and %.1f ms" % [Quality.level, kind, (a[1] + a[2]) * 0.5, (b[1] + b[2]) * 0.5])
