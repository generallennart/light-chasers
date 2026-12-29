extends "res://scripts/dev/systems_test.gd"
## What can a small crew do once a frigate's tractor holds it? (vision, 29 Dec 2026)
##   -- --offline --spectate --hold-bench=Ranger,Lancer [--hold-ways=fight,mark,run,both]
##      [--hold-n=10] [--hold-time=45] [--hold-by=Vanguard] [--hold-gap=200] [--hold-pause=0]
## The holder has just grabbed; bots sit at every seat of both ships. The held crew
## does one thing: fight = shoots as ever, mark = every gun at the tractor, run = tail
## to the holder, full thrust and boost, both = run, and the gunners at the tractor,
## back = nose and shield to the holder, S and SHIFT held, guns firing.
## HOLD = one try, HOLDS = all tries of one ship and one way.

const PLACES := {"front": Vector3(0, 0, -1), "side": Vector3(1, 0, 0), "behind": Vector3(0, 0, 1), "above": Vector3(0, 0.9, -0.44), "below": Vector3(0, -0.9, -0.44)}


static func _arg(what: String, none: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hold-%s=" % what):
			return a.get_slice("=", 1)
	return none


func _ready() -> void:
	Net.settings.bots = 1
	await _frames(3)
	if "--hold-speeds" in OS.get_cmdline_user_args():
		for n: String in ["Dart", "Mosquito", "Ranger", "Lancer", "Wasp", "Tandem", "Vanguard", "Redoubt", "Beacon", "Lighthouse", "Ravager", "Citadel"]:
			await _clear()
			var q: Node = _spawn_design(1, n, (load("res://scripts/match/match_rules.gd") as GDScript).with_jump_drive(DesignLib.get_design(n)), Vector3(0, 400, 0), 0.0)
			if q == null:
				continue
			await _frames(30)
			var row := ""
			for b in [false, true]:
				q.boosting = b
				var by_dir: Dictionary = q.thrust_by_dir()
				for d in [["ahead", Vector3i(0, 0, -1)], ["astern", Vector3i(0, 0, 1)], ["side", Vector3i(1, 0, 0)], ["up", Vector3i(0, 1, 0)]]:
					row += " %s%s %.1f" % [d[0], "+" if b else "", by_dir.get(d[1], 0.0) * 6.0 / float(q.total_cells) / Defs.DAMPING]
			q.boosting = false
			var thr := 0.0
			for e in q._thruster_list():
				thr += e[1]
			print("SPEED %-10s %-9s cells %d |%s" % [n, q.design.get("class", ""), q.total_cells, row])
		get_tree().quit(0)
		return
	if _arg("at", "") != "":
		for ship: String in _arg("bench", "Ranger").split(","):
			for at: String in _arg("at", "0.4").split(","):
				await _leavers(ship, float(at))
		print("HOLD BENCH DONE")
		get_tree().quit(0)
		return
	for ship: String in _arg("bench", "Ranger").split(","):
		for way: String in _arg("ways", "fight,mark,run,both").split(","):
			await _tries(ship, way)
	print("HOLD BENCH DONE")
	get_tree().quit(0)


func _tries(name: String, way: String) -> void:
	var n := int(_arg("n", "10"))
	var rows := []
	for k in n:
		var place: String = PLACES.keys()[k % PLACES.size()]
		var r: Dictionary = await _try(name, way, place)
		rows.append(r)
		print("HOLD %s %s %s | first free %.1f s (%s) | held %d%% of the time it lived | tractor broken %s | away %s | %s | grabs %d, pauses %s | tractor at %d%%, boosted %.0f s, farthest %d m" % [name, way, place, r.free, r.why, roundi(100.0 * r.held / maxf(r.lived, 0.1)),
			"%.0f s" % r.broke if r.broke >= 0.0 else "-", "%.0f s" % r.away if r.away >= 0.0 else "-", "lives, hull %d%%" % roundi(r.hull * 100.0) if r.alive else "dead %.0f s" % r.lived, r.grabs, r.pauses, roundi(100.0 * r.beam), r.boost, r.far])
	var got := func(key: String) -> Array: return rows.filter(func(r): return r[key] >= 0.0).map(func(r): return r[key])
	var mid := func(l: Array) -> String:
		l.sort()
		return "%.0f s" % l[l.size() / 2] if not l.is_empty() else "-"
	print("HOLDS %-9s %-5s | tractor broken %d of %d (middle %s), inside the hold %d | outran it %d (middle %s) | jumped out %d (middle %s) | alive at the end %d | lived %s | tractor left %d%% | held %d%% | farthest %d m" % [name, way,
		got.call("broke").size(), n, mid.call(got.call("broke")), got.call("broke").filter(func(t): return t <= 10.0).size(),
		got.call("away").size(), mid.call(got.call("away")), got.call("jump").size(), mid.call(got.call("jump")), rows.filter(func(r): return r.alive).size(), mid.call(rows.map(func(r): return r.lived)),
		roundi(100.0 * rows.reduce(func(x, r): return x + r.beam, 0.0) / n), roundi(100.0 * rows.reduce(func(x, r): return x + r.held, 0.0) / rows.reduce(func(x, r): return x + r.lived, 0.01)), rows.reduce(func(x, r): return x + r.far, 0.0) / n])


func _try(name: String, way: String, place: String) -> Dictionary:
	await _clear()
	arena._projectiles.clear()
	var at := Vector3(0, 400, 0)
	var by: Node = _spawn(0, _arg("by", "Vanguard"), at, 0.0)
	await _frames(1)
	var pos: Vector3 = at + by.global_basis * PLACES[place] * float(_arg("gap", "200"))
	var to := at - pos
	var s: Node = _spawn_design(1, name, arena.match_rules.with_jump_drive(DesignLib.get_design(name)) if arena.match_rules else (load("res://scripts/match/match_rules.gd") as GDScript).with_jump_drive(DesignLib.get_design(name)), pos, atan2(-to.x, -to.z))
	await _frames(2)
	var beam: int = by.types.find("tractor")
	var key := "ship:%d" % s.ship_id
	by.target_id = s.ship_id
	s.target_id = by.ship_id
	if "--hold-off" in OS.get_cmdline_user_args():   # the same fight without a beam: what does it cost by itself?
		by.set_module_hp(beam, 0.0)
	by.tractor_on = key
	by.tractor_mod = beam
	by.tractor_time = Defs.TRACTOR_CATCH
	var r := {"free": -1.0, "why": "never", "held": 0.0, "broke": -1.0, "away": -1.0, "alive": true, "hull": 1.0, "lived": 0.0, "grabs": 1, "pauses": [], "beam": 1.0, "far": 0.0, "jump": -1.0, "boost": 0.0}
	var t0: float = arena._time
	var limit := float(_arg("time", "45"))
	var last := t0
	var on := true
	var freed := 0.0
	var charge := 0.0   # an emergency jump begun the moment nothing holds it, begun anew when its drive is hit
	var drive := ShipSystems._drive_hp(s)
	while arena._time - t0 < limit:
		if way in ["mark", "both"] and beam >= 0 and by.hp[beam] > 0.0:
			s.target_id = by.ship_id
			s.target_module = beam
		if way in ["run", "both"]:
			s.set_meta("bot_flee", true)
		if way == "back":
			s.set_meta("dev_back", true)
			s.autopilot = {}   # else the arena takes a locked bot's helm from it after one step: 0.6 of the speed and no S (every row before 29 Dec, 20:00)
			# SHIFT held: also while the jump charges (today a charging jump forbids the boost), only in the hold, or never.
			s.set_meta("dev_boost", {"all": true, "hold": charge <= 0.0, "no": false}[_arg("boost", "no")])
		await _frames(1)
		if not is_instance_valid(s) or not s.alive or not is_instance_valid(by) or not by.alive:
			break
		var now: float = arena._time - t0
		r.lived = now
		r.hull = s.health_fraction()
		var held: bool = by.tractor_on == key
		if held:
			r.held += arena._time - last
		last = arena._time
		r.beam = by.hp[beam] / by.max_hp[beam]
		if s.boosting:
			r.boost += 1.0 / 60.0
		if by.hp[beam] <= 0.0 and r.broke < 0.0:
			r.broke = now
		var gap: float = s.global_position.distance_to(by.global_position)
		r.far = maxf(r.far, gap)
		var left := ShipSystems._drive_hp(s)
		charge = 0.0 if held or left <= 0.0 or left < drive - 0.01 else charge + 1.0 / 60.0
		drive = left
		if charge >= Defs.EMERGENCY_CHARGE:
			r.jump = now
			break
		if "--hold-story" in OS.get_cmdline_user_args() and int(now) != int(now - 1.0 / 60.0) and int(now) % 3 == 0:
			print("    boosting %s power %s batt %s dirs %s vel_away %.1f vel_by %.1f" % [s.boosting, s.has_power(), str(range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "thruster").map(func(i): return "%.1f/%.1f%s" % [s.store[i], s.store_max[i], "" if s.hp[i] > 0.0 else "x"])), s.thrust_by_dir(), s.velocity.dot((s.global_position - by.global_position).normalized()), by.velocity.dot((s.global_position - by.global_position).normalized())])
			print("  %2d s gap %d | runs %d m/s, nose %d deg off away, power %.1f, thrusters %d, hull %d%% | chaser %d m/s boost %s" % [now, gap, s.velocity.length(), roundi(rad_to_deg((-s.global_basis.z).angle_to(s.global_position - by.global_position))), s.reactor_store, s.count_alive("thruster"), roundi(s.health_fraction() * 100.0), by.velocity.length(), by.boosting])
		if on and not held:
			freed = now
			if r.free < 0.0:
				r.free = now
				r.why = "tractor broken" if by.hp[beam] <= 0.0 else ("too far" if gap > 370.0 else ("time" if by.tractor_time <= 0.0 else ("no power" if not by.has_power() or not by.is_online(beam) else "other")))
		elif held and not on:
			r.grabs += 1
			r.pauses.append(snappedf(now - freed, 0.1))
		on = held
		if gap > 600.0 and not held:   # twice the beam's reach: it has to be caught again
			r.away = now
			break
	r.alive = is_instance_valid(s) and s.alive
	return r


## Who leaves a fight against its equal, and when? (vision, 29 Dec: whole 3 in 5 home, under
## 40 % hull 1 in 5) --hold-at=1.0,0.7,0.4: two of the same ship fight from --hold-gap; the
## first whose hull falls to that share backs off, SHIFT held, and charges its jump.
## --hold-aim=drive: the other then points at the jump drive, as somebody who knows would.
func _leavers(name: String, at: float) -> void:
	var n := int(_arg("n", "10"))
	var home := 0
	var left_n := 0
	var tally := {"stopped by a drive hit": 0, "held": 0, "drive broken": 0}
	for k in n:
		await _clear()
		arena._projectiles.clear()
		var gap := float(_arg("gap", "290"))
		var d: Dictionary = (load("res://scripts/match/match_rules.gd") as GDScript).with_jump_drive(DesignLib.get_design(name))
		var two := [_spawn_design(k % 2, name, d, Vector3(0, 400, gap * 0.5), 0.0), _spawn_design(1 - k % 2, name, d, Vector3(0, 400, -gap * 0.5), PI)]
		await _frames(2)
		var s: Node = null
		var by: Node = null
		var t0: float = arena._time
		var t1 := INF
		var charge := 0.0
		var drive := 0.0
		var stops := {"drive": 0, "held": 0.0, "broken": false}
		var end := "still there"
		var hulls := [1.0, 1.0]
		var seen := [1.0, 1.0]
		while arena._time - (t0 if s == null else t1) < (300.0 if s == null else 90.0):
			if s == null:
				for q in 2:
					seen[q] = two[q].health_fraction()
					two[q].set_meta("bot_flee", false)
					if seen[q] <= at:
						s = two[q]
						by = two[1 - q]
						t1 = arena._time
						drive = ShipSystems._drive_hp(s)
						hulls = [s.health_fraction(), by.health_fraction()]
						left_n += 1
						break
			if s != null:
				s.target_id = by.ship_id
				s.set_meta("dev_back", true)
				s.autopilot = {}
				s.set_meta("dev_boost", true)
				if _arg("aim", "") == "drive" and charge > 1.0:   # a person needs a moment to see it
					by.target_id = s.ship_id
					by.target_module = range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "jump").front()
			await _frames(1)
			if two.any(func(q): return not is_instance_valid(q) or not q.alive):
				end = "died before anybody left, last seen at %d%% and %d%%" % [roundi(seen.min() * 100), roundi(seen.max() * 100)] if s == null else ("dead" if not is_instance_valid(s) or not s.alive else "won after all")
				break
			if s == null:
				continue
			var now := ShipSystems._drive_hp(s)
			var held: bool = ShipSystems.held_by(s, arena) != ""
			if held:
				stops.held += 1.0 / 60.0
			if now < drive - 0.01 and now > 0.0:
				stops.drive += 1
			stops.broken = now <= 0.0
			charge = 0.0 if held or now <= 0.0 or now < drive - 0.01 else charge + 1.0 / 60.0
			drive = now
			if "--hold-story" in OS.get_cmdline_user_args() and int(arena._time * 60) % 300 == 0:
				var dm: int = range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "jump").front()
				var to: Vector3 = s.global_transform * s.cell_pos(dm)
				var m: int = s.raycast_module(by.global_position, to + (to - by.global_position).normalized() * 3.0)
				print("  STORY gap %d | by aims at %s (drive %d, hp %.0f) | first in the line to the drive: %s, shield %d | shield arcs %s" % [s.global_position.distance_to(by.global_position), by.target_module, dm, s.hp[dm], s.types[m] if m >= 0 else "-", s.shield_arc_for(by.global_position), Array(s.shield_arc_hp).map(func(h): return roundi(h))])
			if charge >= Defs.EMERGENCY_CHARGE:
				end = "home"
				break
		home += int(end == "home")
		tally["stopped by a drive hit"] += int(stops.drive > 0)
		tally["held"] += int(stops.held > 0.0)
		tally["drive broken"] += int(stops.broken)
		print("LEAVE %s at %d%% #%d | %s | left after %s, own hull %d%%, the other's %d%% | then %.0f s | drive hits %d, broken %s, held %.0f s | gap %d m" % [name, roundi(at * 100), k + 1, end, "%.0f s" % (t1 - t0) if s != null else "-",
			roundi(hulls[0] * 100), roundi(hulls[1] * 100), arena._time - t1 if s != null else 0.0, stops.drive, stops.broken, stops.held, s.global_position.distance_to(by.global_position) if s != null and is_instance_valid(s) and is_instance_valid(by) else 0.0])
	print("LEAVES %s at %d%% | home %d of %d who left (%d fights) | %s" % [name, roundi(at * 100), home, left_n, n, tally])
