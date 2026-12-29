extends Node
## A bot warship that has lost most of its engines goes home to its dock before
## the next raid; nobody counts on it or waits for it until it is mended there
## (vision 29 Dec). One that is at the enemy's Outpost fights on.
##   godot --headless --fixed-fps 20 --path . -- --offline --galaxy --spectate --bots=1 --pirates=0 --seed=3 --bots-cripple-test

const HOME_BY := 900.0   # s for the way home from the enemy's system
const MEND_BY := 400.0   # s at the dock

var arena: Node
var bad := []


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("bots cripple: ", "ok   " if ok else "FAIL ", what)
	if not ok:
		bad.append(what)


## One engine is left, as on map 9.
static func lame(s: Node) -> void:
	var fwd: Array = s._thruster_list().filter(func(e): return float(e[2].z) < 0.0).map(func(e): return e[0])
	for i in s.types.size():
		if Defs.family(s.types[i]) == "thruster" and i != fwd[0]:
			s.hp[i] = 0.0
	s.remove_meta("crippled_at")


func _run() -> void:
	await get_tree().create_timer(2.0).timeout
	var econ: Node = arena.economy
	var rules: Node = arena.match_rules
	Net.settings["bot_raid_minute"] = 0.0
	econ.team_bots_on = false
	econ.prints.clear()
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not econ.is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var mine: Node = rules.home_base(0)
	var foe: Node = rules.home_base(1)
	var there: int = arena.galaxy.ship_system(foe)
	econ.set_materials(mine, {"ferrite": 400.0, "volatiles": 150.0})
	var place: Vector3 = rules._gather_place(0, foe)
	var fleet := []
	for k in 3:
		fleet.append(arena.ships[arena.spawn_ship_at(0, "Watchtower" if k == 1 else "Ranger", rules.with_jump_drive(DesignLib.get_design("Watchtower" if k == 1 else "Ranger")), place + Vector3(200.0 * k, 0, 0), 0.0, there)])
	arena.spawn_ship_at(1, "Dart", DesignLib.get_design("Dart"), foe.global_position + Vector3(0, 0, 400), 0.0, there)   # so that it is not beaten
	var s: Node = fleet[0]
	var whole: float = rules._armed_value(0)
	lame(s)
	print("bots cripple: %d %% of its push left, the fleet's worth %d, then %d" % [roundi(rules.engines_left(s) * 100.0), int(whole), int(rules._armed_value(0))])
	_check(rules.crippled(s) and rules._armed_value(0) < whole, "a raid does not count it")
	_check(rules._bot_decide(s).goal == "mend", "it goes home to mend")
	_check(rules._bot_decide(fleet[1]).goal in ["raid", "gather"], "the others raid")
	# At the Outpost it stays and counts.
	var at: Vector3 = s.global_position
	s.global_position = foe.global_position + Vector3(0, 0, 900)
	rules._bot_state[s.ship_id] = {"goal": "raid", "base": foe.ship_id, "dest": foe.global_position, "sys": there, "at": rules.clock}
	_check(is_equal_approx(rules._armed_value(0), whole) and rules._bot_decide(s).goal != "mend", "under the enemy's guns it fights on")
	s.global_position = at
	rules._bot_state.erase(s.ship_id)
	for o in fleet:
		if o != s or not "--from-far" in OS.get_cmdline_user_args():
			arena.ships.erase(o.ship_id)
			o.queue_free()
	# The way home (--from-far: from the enemy's system, 8 minutes) and the
	# dock's own work.
	if not "--from-far" in OS.get_cmdline_user_args():
		var hs: int = arena.galaxy.ship_system(mine)
		s = arena.ships[arena.spawn_ship_at(0, "Ranger", rules.with_jump_drive(DesignLib.get_design("Ranger")), arena.galaxy.inside(hs, mine.global_position + Vector3(0, 0, 12000)), 0.0, hs)]
		lame(s)
	var t0: float = arena._time
	var home := -1.0
	var well := -1.0
	var next := 0.0
	while well < 0.0 and arena._time - t0 < HOME_BY + MEND_BY:
		await get_tree().physics_frame
		if not is_instance_valid(s) or not s.alive:
			break
		var near: bool = arena.same_system(s, mine) and s.global_position.distance_to(mine.global_position) < mine.radius + EconDefs.DOCK_RANGE
		var t: float = arena._time - t0
		if home < 0.0 and near:
			home = t
		if near and not rules.crippled(s):
			well = t
		if t > next and "--cripple-debug" in OS.get_cmdline_user_args():
			next = t + 30.0
			print("  %3.0f s, %s, system %d, %.0f m from home, v %.0f, engines %d %%, %s" % [t, rules.st_prev(s), s.system, s.global_position.distance_to(mine.global_position), s.velocity.length(), roundi(rules.engines_left(s) * 100.0), s.jump_note])
	_check(home >= 0.0 and home < HOME_BY, "home after %.0f s" % home)
	_check(well >= 0.0, "mended after %.0f s more" % (well - home))
	print("BOTS CRIPPLE TEST ", "PASSED" if bad.is_empty() else "FAILED: %s" % [bad])
	get_tree().quit(bad.size())
