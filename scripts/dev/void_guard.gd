extends Node
## Guard: the starless void's rule (VoidSight, vision 24 Dec). Two parked ships
## and a clock: slow ships show only within 300 m, a cruising ship leaves a mark
## for all right across the system, renewed every 5 s, a shot shows you for 5 s,
## the pilot's line says which, a carried Core is said, bots go dark and hunt.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --systems=3 --seed=1 --system-types=common,rogue,common --void-guard

var rules: Node
var _bad := 0


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var g: Node = rules.galaxy
	var arena: Node = rules.arena
	var list: Array = g.data.systems.filter(func(s): return VoidSight.here(s))
	if list.is_empty():
		print("VOID GUARD FAIL: no starless void on this map")
		get_tree().quit(1)
		return
	var s: Dictionary = list[0]
	var at: Vector3 = _clear(g, s)
	var a: Node = _ship(s, at, 0, "Dart")
	var b: Node = _ship(s, at + Vector3(1000, 0, 0), 1, "Dart")
	var id: int = b.ship_id
	await _hold([a, b], 1.5)
	_check(not id in g.contacts[0], "a slow ship 1 km off is unseen")
	_check(VoidSight.line(g, rules, b) == "SLOW AND DARK · seen only within 300 m", "and its pilot is told: '%s'" % VoidSight.line(g, rules, b))
	g.place(b, s.id, s.offset + at + Vector3(250, 0, 0))
	await _hold([a, b], 1.5)
	_check(id in g.contacts[0], "250 m off it is seen")
	_check(VoidSight.line(g, rules, b) == "SEEN by BLUE %s, 250 m" % a.mark_name(), "and its pilot reads who has it: '%s'" % VoidSight.line(g, rules, b))
	_check(not SeenWords.stands(VoidSight.line(g, rules, b), true) and SeenWords.stands("SEEN BY ALL · you fired, 4 s", true), "in a fight only what brings others stands")
	a.cloak = Cloak.HIDDEN
	a.cloak_seen = 0
	_check(VoidSight.line(g, rules, b) == "SLOW AND DARK · seen only within 300 m", "a hidden ship beside it is not given away: '%s'" % VoidSight.line(g, rules, b))
	b.cloak = Cloak.HIDDEN
	b.cloak_seen = 1
	b.cloak_by = a.ship_id
	_check(CloakWords.seen_by(b, arena) == "", "nor by the cloak's line: '%s'" % CloakWords.seen_by(b, arena))
	a.cloak = Cloak.OFF
	_check(CloakWords.seen_by(b, arena) == "SEEN by BLUE %s, 250 m" % a.mark_name(), "the cloak says it in the same words: '%s'" % CloakWords.seen_by(b, arena))
	b.cloak = Cloak.OFF
	b.cloak_seen = 0
	g.place(b, s.id, s.offset + at + Vector3(1000, 0, 0))
	await _hold([a, b], 1.5)
	b.set_meta("last_fire", Defs.game_time())
	await _hold([a, b], 1.2)
	_check(id in g.contacts[0], "a shot shows it at 1 km (sensors %d m, clouds %s m)" % [roundi(g.sensor_range(a)), g.phenomena.sight_limit(b.global_position, int(s.id))])
	_check(g.void_marks.has(id), "and leaves a mark for all")
	_check(VoidSight.line(g, rules, b).begins_with("SEEN BY ALL · you fired, "), "told: '%s'" % VoidSight.line(g, rules, b))
	await _hold([a, b], 5.0)
	_check(not id in g.contacts[0], "5 s later it is unseen again")
	await _hold([a, b], 7.0)
	_check(not g.void_marks.has(id), "and its mark is gone")
	# Fast, right across the system.
	var far: Vector3 = -at.normalized() * at.length()
	g.place(b, s.id, s.offset + far)
	var fly := Vector3(0, 0, 900)
	var seen: Array = []
	for i in 720:
		a.velocity = Vector3.ZERO
		b.velocity = fly
		b.cruise_state = 2
		await get_tree().physics_frame
		if g.void_marks.has(id) and not g.void_marks[id][2] in seen:
			seen.append(g.void_marks[id][2])
	_check(seen.size() in [2, 3], "cruising %d km off it leaves a mark every 5 s (%d in 12 s)" % [roundi(a.global_position.distance_to(b.global_position) / 1000.0), seen.size()])
	_check(not id in g.contacts[0], "a mark is no contact: nothing to lock at that range")
	b.velocity = fly
	b.cruise_state = 2
	_check(VoidSight.line(g, rules, b) == "SEEN BY ALL · cruising", "told: '%s'" % VoidSight.line(g, rules, b))
	# Bots.
	var c: Node = _ship(s, far + Vector3(3000, 0, 0), 0, "Prospector")
	await get_tree().physics_frame
	_check(rules._goes_dark(c) or rules._armed(c) and not rules._outmatched(c, b), "an unarmed ship near the streak goes dark")
	g.place(a, s.id, b.global_position + Vector3(9000, 0, 0))
	await _hold([a], 0.2)
	var goal: Dictionary = rules._bot_decide(a)
	_check(rules._outmatched(a, b) or goal.goal == "hunt", "an armed ship 9 km off hunts the streak (%s)" % goal.goal)
	# The plate with the pilot's line keeps clear of INCOMING at 1280 (HUD).
	var inc: Rect2 = load("res://scripts/combat/player_controller.gd").incoming_keep(true, Rect2(), Rect2(), 1280.0)
	for n in [1, 2, 3, 4]:
		var box: Rect2 = load("res://scripts/clarity/body_warn.gd").fog_spot(Vector2(420, 23.0 * n + 6.0), Vector2(1280, 720), [], Rect2(), func(r): return inc.intersects(r))
		_check(not box.intersects(inc), "the plate with %d lines (%d to %d px) is clear of INCOMING (%d to %d px)" % [n, box.position.y, box.end.y, inc.position.y, inc.end.y])
	print("VOID GUARD %s" % ("PASS" if _bad == 0 else "FAIL (%d)" % _bad))
	get_tree().quit(int(_bad > 0))


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", what])
	_bad += int(not ok)


func _hold(ships: Array, secs: float) -> void:
	for i in int(secs * 60.0):
		for s in ships:
			s.velocity = Vector3.ZERO
		await get_tree().physics_frame


## A place well inside with no cloud or world near.
func _clear(g: Node, s: Dictionary) -> Vector3:
	var R: float = GalaxyGen.radius_of(s)
	for ring in [0.6, 0.5, 0.7, 0.8, 0.4, 0.3]:
		for k in 96:
			var p := Vector3(cos(TAU * k / 96.0), 0, sin(TAU * k / 96.0)) * R * float(ring)
			if [p, p + Vector3(1000, 0, 0)].all(func(q): return g.phenomena.sight_limit(s.offset + q, int(s.id)) == INF and g.phenomena.shadow_why(s.offset + q, int(s.id)) == ""):
				return p
	print("  (no clear place found)")
	return Vector3(R * 0.6, 0, 0)


func _ship(s: Dictionary, local: Vector3, team: int, design: String) -> Node:
	var id: int = rules.arena.spawn_ship_at(team, design, {}, s.offset + local, 0.0, int(s.id))
	var me: Node = rules.arena.ships[id]
	rules.galaxy.place(me, s.id, s.offset + local)
	return me
