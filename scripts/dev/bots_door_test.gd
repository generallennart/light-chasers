extends Node
## A raider whose straight way to an Outpost leads through dust near it goes
## round and arrives at speed. On map 6 the raiders lost their cruise 8 km off
## and crawled the rest at 4 to 13 m/s, so they came one by one and died
## (28 Dec). In a galaxy match between bots:
##   godot --headless --fixed-fps 20 --path . -- --offline --galaxy --spectate --bots=1 --pirates=0 --seed=3 --bots-door-test

const LIMIT := 60.0   # s for 13 km, cruise charge included
const APART := 30.0    # s between the first and the last at most
const DESIGNS := ["Dart", "Ranger", "Watchtower"]

var arena: Node


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().create_timer(2.0).timeout
	var econ: Node = arena.economy
	var rules: Node = arena.match_rules
	econ.team_bots_on = false
	econ.prints.clear()
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not econ.is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var home: Node = rules.home_base(0)
	var sid: int = arena.galaxy.ship_system(home)
	var sys: Dictionary = arena.galaxy.system(sid)
	var at: Vector3 = home.global_position - sys.offset
	var on: Vector3 = (at * Vector3(1, 0, 1)).normalized()   # outward: no star between
	# Where the map has dust of its own, a start in open space (in dust nobody cruises).
	for k in 12:
		var way := on.rotated(Vector3.UP, (k + 1) / 2 * 0.25 * (1 if k % 2 else -1))
		if not DustWay.on_line(sys, at + way * 11000.0, at + way * 16000.0, 0.0):
			on = way
			break
	var cloud := {"kind": "dust", "radius": 2500.0, "pos": at + on * 7000.0}
	sys.features.append(cloud)
	arena.galaxy._way_free.clear()
	if "--door-debug" in OS.get_cmdline_user_args():
		var a: Vector3 = at + on * 11000.0
		print("  system %s (%s) R %.0f m, base %.0f m out; dust on the line %s, corners %s" % [sys.name, sys.type, GalaxyGen.radius_of(sys), at.length(),
			DustWay.on_line(sys, a, at, 0.0), DustWay.corners(sys, a, at, 0.0)])
		var u0 := Time.get_ticks_usec()
		for i in 20:
			DustWay.corners(sys, a, at, 0.0)
		print("  one search %.1f ms" % ((Time.get_ticks_usec() - u0) / 20000.0))
	var runs := []
	for k in DESIGNS.size():
		var name: String = DESIGNS[k]
		var id: int = arena.spawn_ship_at(1, name, DesignLib.get_design(name), home.global_position + on * 14000.0 + on.cross(Vector3.UP) * 300.0 * (k - 1), 0.0, sid)
		rules._bot_state[id] = {"goal": "raid", "base": home.ship_id, "dest": home.global_position, "sys": sid, "at": 1e9}
		runs.append({"id": id, "name": name, "done": -1.0, "next": 0.0})
	await _fly(runs, home)
	var bad := 0
	for r in runs:
		print("bots door: %s %s" % [r.name, "at the Outpost after %.0f s" % r.done if r.done >= 0.0 else "FAIL not there after %.0f s" % LIMIT])
		bad += 0 if r.done >= 0.0 else 1
	var times: Array = runs.map(func(r): return r.done)
	if bad == 0 and times.max() - times.min() > APART:
		print("bots door: FAIL they come %.0f s apart" % (times.max() - times.min()))
		bad += 1
	for r in runs:
		var s = arena.ships.get(r.id)
		arena.ships.erase(r.id)
		if s:
			s.queue_free()
	# A ship that brings something home comes the same way, and a hauler, which
	# has a helm of its own (FarmBot.steer), points at the same corner.
	var back: int = arena.spawn_ship_at(0, "Wayfarer", DesignLib.get_design("Wayfarer"), home.global_position + on * 14000.0 + Vector3(0, 400, 0), 0.0, sid)
	rules._bot_state[back] = {"goal": "carry", "dest": home.global_position, "sys": sid, "at": 1e9}
	var late := [{"id": back, "name": "Wayfarer (home)", "done": -1.0, "next": 0.0}]
	var w: Node = arena.ships[back]
	var first: Vector3 = arena.galaxy.way_round(w, home.global_position)
	var turn: Vector3 = FarmBot.steer(w, arena, home.global_position, 20.0).turn
	var want: Vector3 = w.global_basis.inverse() * (first - w.global_position).normalized()
	if first == home.global_position or absf(turn.y - clampf(-want.x * 3.0, -1, 1)) > 0.05 and want.z < 0.0:
		print("bots door: FAIL a hauler does not take the way round (%s, %s)" % [turn, want])
		get_tree().quit(1)
		return
	await _fly(late, home)
	print("bots door: the ship on its way home %s" % ("is there after %.0f s" % late[0].done if late[0].done >= 0.0 else "FAIL is not there"))
	bad += 0 if late[0].done >= 0.0 else 1
	print("BOTS DOOR TEST ", "PASSED" if bad == 0 else "FAILED")
	get_tree().quit(bad)


func _fly(runs: Array, home: Node) -> void:
	var t0: float = arena._time
	while arena._time - t0 < LIMIT and runs.any(func(r): return r.done < 0.0):
		await get_tree().physics_frame
		for r in runs:
			var s = arena.ships.get(r.id)
			if s == null or not s.alive or r.done >= 0.0:
				continue
			var off: float = s.global_position.distance_to(home.global_position)
			var t: float = arena._time - t0
			if off < 1600.0:
				r.done = t
			if "--door-debug" in OS.get_cmdline_user_args() and t > r.next:
				r.next = t + 10.0
				var g: Node = arena.galaxy
				var open: Vector3 = g.way_round(s, home.global_position)
				print("  %3.0f s %s %.0f m, v %.0f, cruise %d, held %s, in dust %s, next corner %.0f m, after the detour %.0f m, %s" % [t, r.name, off, s.velocity.length(), s.cruise_state, s.inputs.get("helm", {}).get("cruise"),
					Phenomena.grit_at(g.system(s.system), s.global_position - g.system(s.system).offset, 0.0), open.distance_to(s.global_position), g.safe_detour(s.global_position, open, 400.0, s.system).distance_to(s.global_position), s.jump_note])
