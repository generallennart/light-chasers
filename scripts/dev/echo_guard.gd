extends Node
## Guard: the cepheid's ring of light (LightEcho, vision 24 Dec). A ship in the
## soot far from everybody is unseen; its plate counts down to the light; when
## the ring passes every team sees it for LIT s, then it is hidden again. A ship
## in clear space gets no line.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --systems=3 --seed=1 --system-types=common,cepheid,common --echo-guard

var rules: Node
var _bad := 0


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var list: Array = g.data.systems.filter(func(s): return LightEcho.here(s))
	if list.is_empty():
		print("ECHO GUARD FAIL: no cepheid on this map")
		get_tree().quit(1)
		return
	var s: Dictionary = list[0]
	var R := GalaxyGen.radius_of(s)
	var shells: Array = s.features.filter(func(f): return f.get("echo", false))
	_check(shells.size() >= 6 and shells.all(func(f): return f.kind == "soot"), "%d banks of soot round the star" % shells.size())
	for to in s.jumps:
		_check(not Phenomena.soot_in(s, s.jumps[to], 0.0), "a gate stands in the clear")
	# Two places: one well inside the soot, one in clear space 4 km and more from it.
	var hid := Vector3.INF
	for f in shells:
		var q: Vector3 = f.pos
		if hid == Vector3.INF and [Vector3.ZERO, Vector3(900, 0, 0), Vector3(0, 0, 900)].all(func(o): return Phenomena.soot_in(s, q + o, 0.0)) \
				and not g.phenomena.shadow_why(s.offset + q, s.id) in ["star", "world"]:
			hid = q
	var open := hid
	for k in 400:
		open = Vector3.RIGHT.rotated(Vector3.UP, k * 0.7) * R * (0.45 + 0.0005 * k)
		if not Phenomena.soot_in(s, open, 0.0) and open.distance_to(hid) > 4000.0 and open.distance_to(hid) < 30000.0:
			break
	var prey: Node = _ship(s, hid, 1)
	var eye: Node = _ship(s, open, 0)
	var both := {prey: hid, eye: open}
	rules.arena._time = _moment(s, hid) - 14.0
	await _hold(g, s, both, 1.0)
	var line: String = LightEcho.line(g, rules, prey)
	_check(line.get_slice(" ", 2).to_int() in [13, 14] and line.begins_with("LIGHT IN ") and LightEcho.soon(line), "14 s before, in the soot: '%s'" % line)
	_check(LightEcho.line(g, rules, eye) == "", "in clear space no line")
	_check(not prey.ship_id in g.contacts.get(0, []), "the other team does not see it")
	rules.arena._time = _moment(s, hid) + 0.5
	await _hold(g, s, both, 1.0)
	line = LightEcho.line(g, rules, prey)
	_check(line.begins_with("SEEN BY ALL"), "the ring passes: '%s'" % line)
	_check(prey.ship_id in g.contacts.get(0, []), "the other team sees it, %.0f km off" % (open.distance_to(hid) / 1000.0))
	rules.arena._time = _moment(s, hid) + LightEcho.LIT + 0.5
	await _hold(g, s, both, 1.0)
	_check(not prey.ship_id in g.contacts.get(0, []), "%d s later it is hidden again" % LightEcho.LIT)
	line = LightEcho.line(g, rules, prey)
	_check(line.begins_with("LIGHT IN 18") and not LightEcho.soon(line), "and the count starts anew: '%s'" % line)
	print("ECHO GUARD %s" % ("PASS" if _bad == 0 else "FAIL (%d)" % _bad))
	get_tree().quit(int(_bad > 0))


## The clock when the ring reaches this place, in the next beat but one.
func _moment(s: Dictionary, local: Vector3) -> float:
	return Phenomena.PULSE_PERIOD * 2.25 + local.length() / GalaxyGen.radius_of(s) * LightEcho.CROSS


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_bad += int(not ok)


func _hold(g: Node, s: Dictionary, ships: Dictionary, secs: float) -> void:
	for i in int(secs * 60.0):
		for x in ships.keys():
			x.velocity = Vector3.ZERO
			x.global_position = s.offset + ships[x]
		await get_tree().physics_frame


func _ship(s: Dictionary, local: Vector3, team: int) -> Node:
	var id: int = rules.arena.spawn_ship_at(team, "Dart", {}, s.offset + local, 0.0, int(s.id))
	var me: Node = rules.arena.ships[id]
	rules.galaxy.place(me, s.id, s.offset + local)
	return me
