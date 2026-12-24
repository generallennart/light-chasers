extends Node
## Shoots the four pictures of the HACKER sheet from the real game: the line
## that names what the probe goes for, a probe on a hull, one a shield throws
## off, and one on your own ship. tools/guides/hacker_shots.sh runs it.

const Interior := preload("res://scripts/interior/interior.gd")

var arena: Node
var dir := ""
var ctl: Node
var me: Node
var foe: Node


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().create_timer(4.0).timeout
	ctl = arena.controller
	me = arena.ships[int(arena.crew[multiplayer.get_unique_id()].ship)]
	foe = arena.ships[arena._nearest_enemy(me.team, me.global_position)]
	for s in [me, foe]:
		s.set_meta("tutorial_safe", true)
	# In reach, flank on, engines off: the picture is about the probe.
	foe.global_position = me.global_position - me.global_basis.z * 150.0
	_hold()
	await _wait(6.0)   # what it fired before is gone
	for i in me.types.size():
		me.hp[i] = me.max_hp[i]
	me.fires = {}
	me.breaches = {}
	me.target_id = foe.ship_id
	# 1: the key at the launcher's seat, until it names the reactor.
	for k in 6:
		ctl._probe_step()
		await _wait(0.3)
		if me.target_module >= 0 and foe.types[me.target_module] == "reactor":
			break
	await _wait(1.0)
	await _snap("choose")
	# 2 and 3: a real launch each time. The hull's from the looks tool.
	await _shield()
	# 4: one on your own reactor, you beside it.
	Clarity.sheet_no_marks = true
	arena.request_stand()
	await _wait(1.0)
	var m: int = me.types.find("reactor")
	var t: Vector3i = Interior.nearest_walkable(me, me.cells[m])
	var at: Vector3 = Interior.open_spot(me, t, Interior.tile_center(t))
	arena._put_on_foot(multiplayer.get_unique_id(), me.ship_id, at)
	ctl.teleport(at)
	arena._sync_crew.rpc(arena.crew)
	ShipSystems.hack(arena, me, m, {"weapon": "probe", "owner": foe.ship_id, "team": foe.team, "seat": "helm"})
	await _wait(3.0)
	await _snap("yours")
	print("HACKER SHOTS DONE")
	get_tree().quit(0)


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _hold() -> void:
	for s in [me, foe]:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO


func _process(_delta: float) -> void:
	if me != null and foe != null:
		_hold()
		foe.cooldown.fill(99.0)   # it only stands there
		foe.tractor_on = ""
		foe.target_id = 0


func _snap(what: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, what])


## A probe at the enemy's front shield, seen close, without the HUD.
func _shield() -> void:
	for i in foe.types.size():
		if Defs.family(foe.types[i]) == "pd":   # it would shoot the probe down
			foe.hp[i] = 0.0
	for a in foe.shield_arc_hp.size():
		foe.shield_arc_hp[a] = foe.arc_max(a)
	var layers := get_tree().root.find_children("*", "CanvasLayer", true, false).filter(func(n): return n.visible)
	for n in layers:
		n.visible = false
	ctl._split.set_process(false)
	ctl.set_process(false)
	get_viewport().disable_3d = false
	var fwd: Vector3 = -foe.global_basis.z
	var to: Vector3 = foe.global_position
	var from: Vector3 = to + (fwd + Vector3.UP * 0.12).normalized() * (foe.radius + 45.0)
	var cam := Camera3D.new()
	cam.far = 20000.0
	arena.add_child(cam)
	cam.make_current()
	cam.global_position = to + fwd * (foe.radius + 14.0) + foe.global_basis.x * 26.0 + Vector3.UP * 12.0
	cam.look_at(to + fwd * (foe.radius + 1.0))
	arena.fire(me, "probe", from, (to - from).normalized() * float(Defs.WEAPONS.probe.speed), "helm")
	while not arena._projectiles.is_empty() and arena._projectiles.values()[0].pos.distance_to(to) > foe.radius + 3.5:
		await get_tree().process_frame
	Engine.time_scale = 0.1
	await _snap("shield_comes")
	while not arena._projectiles.is_empty():
		await get_tree().process_frame
	for f in 6:
		await get_tree().process_frame
	await _snap("shield_stops")
	Engine.time_scale = 1.0
	get_viewport().disable_3d = true
	for n in layers:
		n.visible = true
	ctl._split.set_process(true)
	ctl.set_process(true)
	cam.queue_free()
	await _wait(0.5)
