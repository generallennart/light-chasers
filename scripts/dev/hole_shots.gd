extends Node
## Dev: a ship with lost parts, near and far, before and after:
##   --hole-shots=DIR --offline --bots=0 --scenario=1 --test-mode --no-loading --my-ship=Vanguard --enemy-ship=Vanguard
## whole_DIST.png is the ship as built, holes_DIST.png the same ship with
## LOSE parts shot away; fresh_60.png shows them
## still glowing, own.png your own ship with holes, from the helm.

const DISTS := [60.0, 200.0, 500.0, 1000.0]
const LOSE := 5   # parts shot away, spread over the hull

var arena: Node
var dir := ""
var me: Node
var foe: Node
var dist := 200.0


func _ready() -> void:
	await get_tree().create_timer(2.0).timeout
	DirAccess.make_dir_recursive_absolute(dir)
	me = arena.ships.get(int(arena.crew[multiplayer.get_unique_id()].ship))
	foe = arena.ships.get(arena._nearest_enemy(me.team, me.global_position))
	arena.request_seat(me.ship_id, "gun1")
	await get_tree().create_timer(0.4).timeout
	me.target_id = foe.ship_id
	if "--hole-many" in OS.get_cmdline_user_args():
		await _many()
		return
	await _row("whole")
	for i in pick(foe):
		foe._destroy_part(i)
	dist = DISTS[0]
	await get_tree().create_timer(2.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "/fresh_60.png")
	await get_tree().create_timer(14.0).timeout   # its shards and smoke are gone
	await _row("holes")
	# Your own ship from the helm: torn edges plus the pale box to rebuild.
	dist = 200.0
	arena.request_seat(me.ship_id, "helm")
	for i in pick(me):
		me._destroy_part(i)
	await get_tree().create_timer(9.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "/own.png")
	print("HOLE SHOTS DONE lost %d of %d" % [Array(foe.lost).count(1), foe.types.size()])
	get_tree().quit()


## --hole-many: every third part gone. A still of it at 60 m, and what the
## holes cost there: the frame with and without them, in turns, middle values.
func _many() -> void:
	for i in range(1, foe.types.size(), 3):
		if not Defs.family(foe.types[i]) in ["helm", "bridge", "command", "reactor", "control"]:
			foe._destroy_part(i)
	dist = 60.0
	await get_tree().create_timer(16.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir + "/many.png")
	var e: HoleEdge = foe.get_meta("hole_edge")
	var took := [[], []]
	for turn in 160:
		e.visible = turn % 2 == 0
		await get_tree().process_frame
		for f in 2:
			var t0 := Time.get_ticks_usec()
			await get_tree().process_frame
			took[turn % 2].append((Time.get_ticks_usec() - t0) / 1000.0)
	for t: Array in took:
		t.sort()
	var yes: float = took[0][took[0].size() / 2]
	var no: float = took[1][took[1].size() / 2]
	print("HOLE COST %d walls, with %.1f without %.1f ms: %.1f %%" % [e.count, yes, no, (yes / no - 1.0) * 100.0])
	get_tree().quit()


## Parts on the outside of the hull, the same ones every time.
func pick(s: Node) -> Array:
	var out: Array = []
	# The biggest gun first: its hole is as many cells wide as it was.
	var guns := range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) in ["cannon", "laser", "rocket", "missile", "heavy"])
	guns.sort_custom(func(a, b): return s.cells_of(a).size() > s.cells_of(b).size())
	out = guns.slice(0, 1)
	var order := range(s.types.size())
	order.sort_custom(func(a, b): return s.cell_pos(a).length() + (a * 7 % 5) > s.cell_pos(b).length() + (b * 7 % 5))
	for i in order:
		if Defs.family(s.types[i]) in ["helm", "bridge", "command", "reactor", "control"]:
			continue
		if out.all(func(o): return s.cell_pos(o).distance_to(s.cell_pos(i)) > 7.0):
			out.append(i)
		if out.size() >= LOSE:
			break
	return out


func _process(_d: float) -> void:
	if foe == null:
		return
	foe.global_position = me.global_position - me.global_basis.z * dist + me.global_basis.y * dist * 0.06
	foe.global_basis = me.global_basis * Basis.from_euler(Vector3(0.5, 0.7, 0.15))
	for s in [me, foe]:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.inputs = {}
		for i in s.cooldown.size():
			s.cooldown[i] = 9.0
	var to: Vector3 = (me.global_basis.inverse() * (foe.global_position - arena.controller._turret_pos(me, "gun1"))).normalized()
	arena.controller._aim_yaw = atan2(-to.x, -to.z)
	arena.controller._aim_pitch = asin(clampf(to.y, -1.0, 1.0))


func _row(what: String) -> void:
	for d: float in DISTS:
		dist = d
		await get_tree().create_timer(0.8).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_%d.png" % [dir, what, int(d)])
