extends Node
## Guard: an orange dwarf's ore clusters (GalaxyGen._make_trio, vision 28 Dec):
## in one a ship shows only within 1.5 km at any speed, a shot or a mining laser
## shows it to all for 5 s with a mark on the map, the pilot's line says which,
## and all the rich ore lies in the three.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --systems=3 --seed=1 --system-types=common,rich,common --ore-guard

var rules: Node
var _bad := 0


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var list: Array = g.data.systems.filter(func(s): return s.features.any(func(f): return f.has("trio")))
	if list.is_empty():
		print("ORE GUARD FAIL: no ore clusters on this map")
		get_tree().quit(1)
		return
	var s: Dictionary = list[0]
	var f: Dictionary = s.features.filter(func(x): return x.has("trio"))[0]
	var each := [0, 0, 0]
	for p in s.pockets:
		var k := BeltField.trio_in(f, p.pos)
		if p.rich and k >= 0:
			each[k] += 1
	_check(each.min() > 0, "every cluster has rich fields: %s" % [each])
	var at: Vector3 = BeltField.trio_spots(f)[0]
	var a: Node = _ship(s, at + Vector3(0, 0, 3000), 0, "Dart")
	var b: Node = _ship(s, at, 1, "Dart")
	var id: int = b.ship_id
	await _hold([a, b], 1.5)
	_check(not id in g.contacts[0], "3 km off in the cluster it is unseen (sensors %d m)" % roundi(g.sensor_range(a)))
	_check(VoidSight.line(g, rules, b) == "", "its line claims nothing: '%s'" % VoidSight.line(g, rules, b))
	g.place(a, s.id, s.offset + at + Vector3(0, 0, 1300))
	await _hold([a, b], 1.5)
	_check(id in g.contacts[0], "1.3 km off it is seen")
	_check(VoidSight.line(g, rules, b).begins_with("SEEN by BLUE "), "and its pilot reads who has it: '%s'" % VoidSight.line(g, rules, b))
	for way: Array in [["last_fire", "SEEN BY ALL · you fired, "], ["last_mine", "SEEN BY ALL · your mining laser, "]]:
		g.place(a, s.id, s.offset + at + Vector3(0, 0, 3000))
		await _hold([a, b], 7.0)
		_check(not id in g.contacts[0] and not g.void_marks.has(id), "3 km off and silent: unseen, no mark")
		b.set_meta(way[0], Defs.game_time())
		await _hold([a, b], 1.2)
		_check(id in g.contacts[0], "%s shows it 3 km off" % way[0])
		_check(g.void_marks.has(id), "and leaves a mark for all")
		_check(VoidSight.line(g, rules, b).begins_with(way[1]), "told: '%s'" % VoidSight.line(g, rules, b))
		await _hold([a, b], 5.0)
		_check(not id in g.contacts[0], "5 s later it is unseen again")
	# Outside the rock nothing hides it.
	var out: Vector3 = at * (1.0 + (float(f.trio.r) + 3000.0) / at.length())
	g.place(b, s.id, s.offset + out)
	g.place(a, s.id, s.offset + out + Vector3(0, 0, 2000))
	await _hold([a, b], 1.5)
	_check(id in g.contacts[0] or g.phenomena.sight_limit(b.global_position, int(s.id)) < 2000.0, "outside the cluster it is seen 2 km off")
	# On arrival its name comes first, until a danger is the nearer thing on the course.
	var ore := PhenomenaArt.ORE_LINE
	var gas := "GAS GIANT · crushing deep inside"
	var on := Vector3.FORWARD
	_check(Galaxy.first_danger([[gas, Vector3(20000, 0, 0)], [ore, on * 80000.0]], Vector3.ZERO, Vector3.ZERO) == ore, "standing still the cluster has the name")
	_check(Galaxy.first_danger([[gas, on * 20000.0], [ore, on * 80000.0]], Vector3.ZERO, on * 500.0) == gas, "a nearer danger on the course takes it")
	_check(Galaxy.first_danger([[gas, on * 40000.0], [ore, on * 20000.0]], Vector3.ZERO, on * 500.0) == ore, "a danger behind the cluster does not")
	_check(Galaxy.first_danger([[gas, Vector3(20000, 0, 0)]], Vector3.ZERO, Vector3.ZERO) == gas, "without clusters all is as before")
	print("ORE GUARD %s" % ("PASS" if _bad == 0 else "FAIL (%d)" % _bad))
	get_tree().quit(int(_bad > 0))


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_bad += int(not ok)


func _hold(ships: Array, secs: float) -> void:
	for i in int(secs * 60.0):
		for s in ships:
			s.velocity = Vector3.ZERO
		await get_tree().physics_frame


func _ship(s: Dictionary, local: Vector3, team: int, design: String) -> Node:
	var id: int = rules.arena.spawn_ship_at(team, design, {}, s.offset + local, 0.0, int(s.id))
	var me: Node = rules.arena.ships[id]
	rules.galaxy.place(me, s.id, s.offset + local)
	return me
