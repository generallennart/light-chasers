extends Node
## Dev: stills of the cloak (Cloak, CloakArt, CloakWords) from both seats.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      "--my-ship=Vanguard" "--enemy-ship=Ranger@control>cloak" --cloak-shots=DIR
## With the cloak on our own ship instead: the pilot's seat, with the real key.
## --cloak-bright puts a pale world behind the hunted ship.
## Also the guard that nothing of a cloaked ship shows (--cloak-guard): two
## pictures of the same moment, with the cloaked ship and without it, compared
## point by point; fails when more than a handful of points differ.

const Interior := preload("res://scripts/interior/interior.gd")
const FAR := 600.0

var arena: Node
var _dir := ""
var _hold: Callable


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cloak-shots="):
			_dir = a.trim_prefix("--cloak-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	process_physics_priority = 1000
	_go.call_deferred()


func _physics_process(_delta: float) -> void:
	if _hold.is_valid():
		_hold.call()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _picture() -> Image:
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _still(n: String) -> void:
	(await _picture()).save_png("%s/%s.png" % [_dir, n])
	print("[cloak] %s: last seen %s" % [n, CloakWords.drawn])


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
	if "cloak" in me.types:
		await _own(me, foe)
	else:
		await _theirs(me, foe)
	get_tree().quit()


func _tap() -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = Keybinds.key("cloak")
		e.physical_keycode = Keybinds.key("cloak")
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame


func _own(me: Node, foe: Node) -> void:
	var at: Vector3 = me.global_position
	var gap := [FAR]
	_hold = func() -> void:
		me.velocity = Vector3.ZERO
		foe.velocity = Vector3.ZERO
		foe.inputs = {}
		foe.online.fill(1)
		me.online.fill(1)
		foe.global_position = at + Vector3(0, 0, -gap[0] - me.radius)
	await _still("own_ready")
	await _tap()
	await _wait(1.5)
	await _still("own_fading")
	await _wait(3.0)
	print("[cloak] own key: state %d" % me.cloak)
	await _still("own_cloaked")
	gap[0] = 180.0
	await _wait(0.4)
	await _still("own_seen")
	await _tap()
	await _wait(0.5)
	await _still("own_back")
	await _wait(2.5)
	await _still("own_resting")


## Seen by the hunted: the fade at 200 and 500 m, the empty window with LAST
## SEEN in and out of view, the shimmer at 240 m, and its end.
func _theirs(me: Node, foe: Node) -> void:
	var at: Vector3 = me.global_position
	var gap := [500.0]
	var turn := [0.6]
	var drift := [0.0]
	_hold = func() -> void:
		me.velocity = Vector3.ZERO
		foe.velocity = foe.global_basis.z * -6.0
		foe.inputs = {}
		foe.online.fill(1)
		me.online.fill(1)
		foe.global_position = at - me.global_basis.z * (gap[0] + foe.radius) + me.global_basis.x * drift[0]
		foe.global_basis = me.global_basis * Basis(Vector3.UP, turn[0] * PI)
	arena.controller._call("lock_target", [me.ship_id, foe.ship_id])
	if "--cloak-bright" in OS.get_cmdline_user_args():   # the worst ground for the shimmer: a bright world behind
		var ball := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1700.0
		sm.height = 3400.0
		var mt := StandardMaterial3D.new()
		mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mt.albedo_color = Color(0.93, 0.9, 0.8)
		sm.material = mt
		ball.mesh = sm
		arena.add_child(ball)
		ball.global_position = at - me.global_basis.z * 2600.0
	await _wait(2.0)
	if "--cloak-guard" in OS.get_cmdline_user_args():
		await _guard(me, foe, gap)
		return
	for d in [200.0, 500.0]:
		gap[0] = d
		foe.cloak = Cloak.OFF
		foe.inputs = {}
		await _wait(1.5)
		await _still("fade_%d_before" % d)
		Cloak.start(foe, arena)
		await _wait(1.0)
		await _still("fade_%d_1s" % d)
		await _wait(1.0)
		await _still("fade_%d_2s" % d)
		if d < 300.0:
			await _wait(1.6)
			await _still("shimmer_%d" % d)
			gap[0] = 240.0
			await _wait(0.3)
			await _still("shimmer_240")
			Cloak.end(foe, arena, "still")
			await _wait(0.45)
			await _still("comes_back")
			await _wait(1.0)
	await _wait(1.3)
	drift[0] = 160.0   # it goes on, the ring stays
	await _wait(1.0)
	await _still("gone_in_view")
	# Turned away: the mark at the edge.
	var away: Basis = me.global_basis * Basis(Vector3.UP, 1.9)
	_hold = func() -> void:
		me.velocity = Vector3.ZERO
		me.ang_velocity = Vector3.ZERO
		me.global_basis = away
	arena.controller._set_heading_from(me)
	await _wait(1.6)
	await _still("gone_out_of_view")


func _guard(me: Node, foe: Node, gap: Array) -> void:
	gap[0] = FAR
	# Everything that can be drawn on a hull: fire, soot, holes, parts off.
	var broken := 0
	for k in foe.types.size():
		if foe.types[k] in ["hull", "armor", "laser", "extinguisher"]:
			if broken < 3:
				foe._hurt(k, 99999.0, arena)
				broken += 1
			else:
				foe.hp[k] = foe.max_hp[k] * 0.2
	foe.breaches = {Interior.nearest_walkable(foe, foe.cells[foe.types.find("reactor")]): 0.0}
	foe.ion_t.resize(foe.types.size())
	foe.ion_t[2] = 30.0
	await _wait(1.0)
	var shown: Image = await _picture()
	Cloak.start(foe, arena)
	while foe.cloak == Cloak.FADING:
		await get_tree().physics_frame
	await _wait(1.2)
	foe.velocity = Vector3.ZERO
	get_tree().paused = true
	CloakWords.mute = true
	me.visible = false   # the light of its own engines flickers on
	for k in 3:
		await get_tree().process_frame
	var a: Image = await _picture()
	foe.process_mode = Node.PROCESS_MODE_DISABLED
	var was: Vector3 = foe.position
	foe.position += Vector3(0, 90000, 0)
	for k in 3:
		await get_tree().process_frame
	var b: Image = await _picture()
	foe.position = was
	a.save_png(_dir + "/guard_with.png")
	b.save_png(_dir + "/guard_without.png")
	shown.save_png(_dir + "/guard_shown.png")
	var off := _differs(a, b)
	print("CLOAK GUARD %s: %d points differ with and without the ship (state %d, hidden %s)" % ["PASS" if off <= 12 and Cloak.hides(foe, me.team) else "FAIL", off, foe.cloak, Cloak.hides(foe, me.team)])


static func _differs(a: Image, b: Image) -> int:
	var n := 0
	for y in a.get_height():
		for x in a.get_width():
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			if absf(p.r - q.r) + absf(p.g - q.g) + absf(p.b - q.b) > 0.08:
				n += 1
	return n
