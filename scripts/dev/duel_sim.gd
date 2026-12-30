extends "res://scripts/dev/systems_test.gd"
## Class-vs-class balance harness (weapons thread). Bot crews fly and fight;
## each matchup runs N times from mirrored starts.
##   -- --offline --spectate --duel-sim="Sparrow:Sparrow;Ranger+Ranger:Vanguard"
##      [--duel-n=4] [--duel-time=240] [--duel-gap=450] [--duel-human]
##      [--duel-station=4] [--duel-b-first: side B comes first in the arena's list]
## Fabricator gear: "Vanguard*dense12*plate4:Vanguard" = 12 dense shells for
## its cannons (loaded as magazines empty) and 4 plates on its front armour.
## --duel-off[=helm|gun|shield]: how long side B's stations stood idle because a hit
## switched them off or stunned who sits there. With a word, side A's ion and
## EMP guns go for that kind of part only, as a person would who has found out.
## --duel-human: side B turns its strongest shield to a Halberd about to fire.
## Prints one DUEL line per fight and a SUMMARY per matchup: wins each side,
## median time to the first kill, hull left on the winner.

var _matchups: Array = []
var _n := 4
var _limit := 240.0
var _gap := 450.0
var _station := 0   # --duel-station=4: side A mans its stations at this level


func _ready() -> void:
	Net.settings.bots = 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--duel-sim="):
			for m in a.trim_prefix("--duel-sim=").split(";", false):
				var sides := m.split(":")
				_matchups.append([Array(sides[0].split("+")), Array(sides[1].split("+"))])
		elif a.begins_with("--duel-n="):
			_n = int(a.trim_prefix("--duel-n="))
		elif a.begins_with("--duel-time="):
			_limit = float(a.trim_prefix("--duel-time="))
		elif a.begins_with("--store-mult="):   # 1 = batteries and magazines as before
			Supply.store_mult = float(a.trim_prefix("--store-mult="))
		elif a.begins_with("--duel-station="):
			_station = int(a.trim_prefix("--duel-station="))
		elif a.begins_with("--duel-crew="):   # aim error, patience of crew drones
			CrewDrones.AIM_ERROR = float(a.trim_prefix("--duel-crew=").split(",")[0])
			CrewDrones.PATIENCE = float(a.trim_prefix("--duel-crew=").split(",")[1])
		elif a.begins_with("--scatter="):
			var k := a.get_slice("=", 1).split(":")
			Defs.FREE = float(k[0])
			Defs.PILOT = float(k[1])
			Defs.OWN = float(k[2])
		elif a.begins_with("--duel-gap="):
			_gap = float(a.trim_prefix("--duel-gap="))
	await _frames(3)
	for m in _matchups:
		await _matchup(m[0], m[1])
	print("DUEL SIM DONE")
	get_tree().quit(0)


func _matchup(a: Array, b: Array) -> void:
	var wins := [0, 0, 0]
	var times := []
	var hull := []
	var ahead := [0, 0]   # wins, or 5 points more hull at the end
	for x: String in a + b:   # a drawing that lies about itself measures nothing (30 Dec: guns inside the cockpit)
		var bad: Array = DesignLib.check(DesignLib.get_design(x.get_slice("*", 0).get_slice("@", 0))).issues.filter(func(q): return q.sev == DesignLib.STOP)
		if not bad.is_empty():
			print("DUEL SIM: %s is no ship: %s" % [x, bad.map(func(q): return q.text)])
			get_tree().quit(1)
			return
	for k in _n:
		await _clear()
		arena._projectiles.clear()
		var flip := k % 2 == 1
		var sides := [[], []]
		var base := Vector3(0, 400, 0)
		for t: int in ([1, 0] if "--duel-b-first" in OS.get_cmdline_user_args() else [0, 1]):   # who is stepped first
			var names: Array = a if t == 0 else b
			for j in names.size():
				var z := (_gap * 0.5) * (1.0 if (t == 0) != flip else -1.0)
				var pos := base + Vector3((j - (names.size() - 1) * 0.5) * 70.0, 0, z)
				var yaw := 0.0 if z > 0.0 else PI
				var gear: PackedStringArray = names[j].split("*")
				if NestBench.GUNS.has(gear[0]):
					yaw += PI * float("turn180" in gear) + PI * 0.5 * float("turn90" in gear)
				var s: Node
				if NestBench.GUNS.has(gear[0]):
					var nid: int = arena._next_ship_id
					arena._next_ship_id += 1
					arena._spawner.spawn({"id": nid, "team": t, "design": gear[0], "design_data": NestBench.design(gear[0]), "slot": 0, "pos": pos, "yaw": yaw})
					s = arena.ships[nid]
				else:
					s = _spawn(t, gear[0], pos, yaw)
				sides[t].append(s)
				_gear(s, gear)
				for arg: String in OS.get_cmdline_user_args():
					if arg.begins_with("--npc-guide="):
						NpcHands.GUIDE = float(arg.get_slice("=", 1))
				if t == 1 and "--npc-hands" in OS.get_cmdline_user_args():
					s.set_meta("npc_hands", true)
				if t == 1:
					_point(s)
				if t == 1 and "--duel-human" in OS.get_cmdline_user_args():
					sides[t][-1].set_meta("dev_shield_turn", true)
				if t == 0 and _station > 0:
					sides[t][-1].set_meta("dev_station", _station)
		await _frames(2)
		_hurt = {"t": {}, "hull": []}
		for s in sides[1]:
			if k == 0 and NestBench.GUNS.has(s.design.name):
				print(NestBench.arcs(s))
		var t0: float = arena._time
		var shots0: int = arena._next_proj_id
		var hits0: int = arena._smoke_hits
		var sh0: int = arena.sim_shield_hits
		var rk0: int = arena.sim_rock_hits
		arena.sim_fired.clear()
		arena.sim_landed.clear()
		var winner := 2
		var off_way := _off_way()
		if off_way != "no":
			_idle = {}
			for s in sides[0]:
				s.set_meta("dev_aim", off_way)
		var struck := [INF, INF]   # s of the first hit on the hull of each side
		var lost := [[], []]       # what broke, in order
		_bare = {"a": INF, "b": INF, "home": INF, "mute": 0.0}
		_flow = [[0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0]]
		while arena._time - t0 < _limit:
			if off_way == "no":
				await _frames(30)
			else:
				for f in 5:
					await _frames(6)
					_count_idle(sides[1][0])
			_load_dense(sides[0] + sides[1])
			if "--duel-supply" in OS.get_cmdline_user_args():
				_supply(sides[0][0], sides[1][0], arena._time - t0)
			if "--duel-mute" in OS.get_cmdline_user_args():
				for s in sides[0]:
					for i in (s.types.size() if is_instance_valid(s) else 0):
						if Defs.MODULES[s.types[i]].has("weapon"):
							s.cooldown[i] = 99.0
			for t in 2:
				_watch(sides[t], t, arena._time - t0, struck, lost)
			_guns(sides, arena._time - t0, struck)
			_note_hurt(sides[0], arena._time - t0)
			var alive := [0, 0]
			for t in 2:
				for s in sides[t]:
					if is_instance_valid(s) and s.alive:
						alive[t] += 1
			if alive[0] == 0 or alive[1] == 0:
				winner = 0 if alive[0] > 0 else (1 if alive[1] > 0 else 2)
				break
		var secs: float = arena._time - t0
		var left := 0.0
		if winner < 2:
			var tot := 0.0
			var mx := 0.0
			for s in sides[winner]:
				if is_instance_valid(s):
					for i in s.hp.size():
						tot += s.hp[i]
						mx += s.max_hp[i]
			left = tot / maxf(1.0, mx)
			times.append(secs)
			hull.append(left)
		if "--duel-supply" in OS.get_cmdline_user_args():
			_supply_line("+".join(a), sides[1][0])
		wins[winner] += 1
		if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--duel-nose=")):
			var fell: Array = _hurt.t.keys().filter(func(x): return Defs.family(x.get_slice(":", 1)) in BotAim.HELM).map(func(x): return _hurt.t[x])
			print("COCKPIT %s by %s: %s, first hit on its hull %.0f s, fight over %.0f s, winner %s" % ["+".join(a), "+".join(b), "fell at %.1f s" % fell.min() if not fell.is_empty() else "stood", struck[0], secs, ["A", "B", "none"][winner]])
		if "--duel-hurt" in OS.get_cmdline_user_args():
			print("HURT %s vs %s: %s | hull every 15 s %s" % ["+".join(a), "+".join(b), ", ".join(_hurt.t.keys().map(func(x): return "%s %d s" % [x, _hurt.t[x]])), _hurt.hull])
		if "--duel-guns" in OS.get_cmdline_user_args():
			var end := minf(secs if winner < 2 else INF, _bare.home)
			print("GUNS %s: first hit %.0f s, no gun left A %.0f B %.0f s, decided %.0f s after the first hit (%s), both without a gun for %.0f s" % ["+".join(b), minf(struck[0], struck[1]), _bare.a, _bare.b, end - minf(struck[0], struck[1]), "home" if _bare.home < secs else ("death" if winner < 2 else "not at all"), _bare.mute])
		var hp_left := []
		for t in 2:
			var tot2 := 0.0
			var mx2 := 0.0
			for s in sides[t]:
				if is_instance_valid(s):
					for i in s.hp.size():
						tot2 += s.hp[i]
						mx2 += s.max_hp[i]
			hp_left.append(roundi(100.0 * tot2 / maxf(1.0, mx2)))
		if winner < 2 or absi(hp_left[0] - hp_left[1]) > 5:
			ahead[winner if winner < 2 else (0 if hp_left[0] > hp_left[1] else 1)] += 1
		var why := []
		for t in 2:
			for s in sides[t]:
				if is_instance_valid(s) and not s.alive:
					why.append("%s:%s" % ["AB"[t], "hull" if s.rest_fraction() < 0.35 else ("brain" if s.count_brains() == 0 else "reactor")])
		var gap := -1.0
		if is_instance_valid(sides[0][0]) and is_instance_valid(sides[1][0]):
			gap = sides[0][0].global_position.distance_to(sides[1][0].global_position)
		print("DUEL %s vs %s  #%d  winner %s  %.0f s  winner hull %d%%  shots %d hull hits %d shield %d rock %d  hull A %d%% B %d%%  gap %d m" % ["+".join(a), "+".join(b), k + 1,
			["A", "B", "none"][winner], secs, roundi(left * 100.0), arena._next_proj_id - shots0, arena._smoke_hits - hits0,
			arena.sim_shield_hits - sh0, arena.sim_rock_hits - rk0, hp_left[0], hp_left[1], roundi(gap)], "  died ", ",".join(why))
		for t in 2:
			print("FLOW %s  hull lost %d, mended %d; shield lost %d, back %d" % ["+".join([a, b][t]), _flow[t][0], _flow[t][1], _flow[t][2], _flow[t][3]])
		if winner < 2:   # vision 24 Dec: a corvette lives 40 to 60 s from the first hit
			print("LIFE %s  %.0f s from the first hit on it, broke before it went: %s" % ["+".join(b if winner == 0 else a), secs - minf(secs, struck[1 - winner]), " ".join(lost[1 - winner])])
		for seat in _idle:
			var w: Dictionary = _idle[seat]
			print("  OFF %s vs %s  %s idle %d%% of the fight, longest %.1f s, %d times" % ["+".join(a), "+".join(b), seat, roundi(100.0 * w.off / maxf(0.1, w.all)), w.most, w.n])
		if OS.get_cmdline_user_args().has("--duel-verbose"):
			print("  fired ", arena.sim_fired, "  landed ", arena.sim_landed)
			for t in 2:
				for s in sides[t]:
					if is_instance_valid(s):
						print("  side %d %s shield arcs %s reactor_store %.1f" % [t, s.display_name(), str(s.shield_arc_hp), s.reactor_store])
						for i in s.types.size():
							if s.store_max[i] > 0.0:
								var en = sides[1 - t][0]
								var bear := ""
								if Defs.MODULES[s.types[i]].has("weapon") and is_instance_valid(en):
									var aim: Vector3 = (en.global_position - s.global_transform * s.cell_pos(i)).normalized()
									bear = Gunnery.can_bear(s, i, Gunnery.fire_dir(s, i, aim))
									bear += " ff=" + str(Gunnery.predict_hit(s, i, Gunnery.fire_dir(s, i, aim)).get("ally", false)) + " facing " + str(s.facing_of[i])
								print("    %s seat %s online %s store %.1f/%.1f hp %.0f %s" % [s.types[i], s.seat_of[i], s.is_online(i), s.store[i], s.store_max[i], s.hp[i], bear])
	times.sort()
	hull.sort()
	print("SUMMARY %-22s vs %-22s  A %d  B %d  draw %d  ahead %d:%d  median kill %s s  winner hull %s%%" % ["+".join(a), "+".join(b),
		wins[0], wins[1], wins[2], ahead[0], ahead[1], str(roundi(times[times.size() / 2])) if times else "-",
		str(roundi(hull[hull.size() / 2] * 100.0)) if hull else "-"])


var _flow := [[0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0]]   # each side: hull lost, hull mended, shield lost, shield back

## --duel-hurt: when side A lost each working part, and its hull every 15 s.
var _hurt := {}

func _note_hurt(side: Array, now: float) -> void:
	var tot := 0.0
	var mx := 0.0
	for j in side.size():
		var s = side[j]
		if not is_instance_valid(s):
			continue
		for i in s.hp.size():
			tot += maxf(0.0, s.hp[i])
			mx += s.max_hp[i]
			var key := "%d:%s" % [j, s.types[i]]
			if s.hp[i] <= 0.0 and not Defs.family(s.types[i]) in ["hull", "armor", "hatch"] and not _hurt.t.has(key):
				_hurt.t[key] = now
	if now >= 15.0 * (_hurt.hull.size() + 1):
		_hurt.hull.append(roundi(100.0 * tot / maxf(1.0, mx)))


## --duel-guns: when a side has no gun left, when that ends the fight (1000 m away
## from the other, or dead), how long nobody can shoot.
var _bare := {}

func _guns(sides: Array, now: float, _struck: Array) -> void:
	var a: Node = sides[0][0]
	var b: Node = sides[1][0]
	if not (is_instance_valid(a) and is_instance_valid(b) and a.alive and b.alive) or _bare.home < INF:
		return
	var dry := [BotBrain.firepower(a) <= 0.0, BotBrain.firepower(b) <= 0.0]
	if dry[0]:
		_bare.a = minf(_bare.a, now)
	if dry[1]:
		_bare.b = minf(_bare.b, now)
	if dry[0] and dry[1]:
		_bare.mute += 0.5
	if (dry[0] or dry[1]) and a.global_position.distance_to(b.global_position) > 1000.0:
		_bare.home = now


func _watch(side: Array, t: int, now: float, struck: Array, lost: Array) -> void:
	var gone := []
	for s in side:
		if not is_instance_valid(s):
			continue
		var was: Array = s.get_meta("dev_was", [])
		for i in s.hp.size():
			if was.size() == 2 and i < was[0].size():
				_flow[t][0 if s.hp[i] < was[0][i] else 1] += absf(s.hp[i] - was[0][i])
		for i in s.shield_arc_hp.size():
			var before: float = was[1][i] if was.size() == 2 and i < was[1].size() else s.shield_arc_hp[i]
			_flow[t][2 if s.shield_arc_hp[i] < before else 3] += absf(s.shield_arc_hp[i] - before)
		s.set_meta("dev_was", [s.hp.duplicate(), s.shield_arc_hp.duplicate()])
		for i in s.hp.size():
			if s.hp[i] < s.max_hp[i] - 0.5:
				struck[t] = minf(struck[t], now)
			if s.hp[i] <= 0.0:
				gone.append("%s#%d" % [Defs.family(s.types[i]), i])
	for g in gone:
		if not g in lost[t]:
			lost[t].append(g)


## --duel-supply: what carrying a fight asks of the people aboard (G: no
## automation). Both ships stay whole. Side A's crew never leaves its seats: when
## does each kind of part run dry. Side B carries as bots do: how many loads a minute.
var _dry := {}   # kind of part -> s, side A
var _loads := 0.0
const LOAD_S := 6.0   # s a person needs for one load, there and back

var _seen: PackedFloat32Array = []

func _supply(a: Node, b: Node, t: float) -> void:
	for s in [a, b]:
		if not is_instance_valid(s) or not s.alive:
			return
		if not s.has_meta("dev_tough"):   # whole to the end
			s.set_meta("dev_tough", true)
			for i in s.hp.size():
				s.max_hp[i] *= 200.0
				s.hp[i] = s.max_hp[i]
	if not a.has_meta("dev_no_haul"):
		a.set_meta("dev_no_haul", true)
		_dry = {}
		_loads = 0.0
		_seen = b.store.duplicate()
	for i in a.types.size():
		if a.store_max[i] <= 0.0 or a.hp[i] <= 0.0:
			continue
		var k: String = Defs.family(a.types[i])
		if a.store[i] < minf(1.0, a.store_max[i] * 0.5) and not _dry.has(k):
			_dry[k] = roundi(t)
	# What is spent, in whole batteries and hands full of rounds.
	for i in b.types.size():
		if b.store_max[i] > 0.0 and b.store[i] < _seen[i]:
			_loads += (_seen[i] - b.store[i]) / (b.store_max[i] if Supply.kind(b.types[i]) == "energy" else float(Supply.HAND_ROUNDS.get(Supply.ammo_kind(b.types[i]), 1)))
	# How fast each part uses it up while it has any.
	if _spent.size() != b.store.size():
		_spent.resize(b.store.size())
		_had.resize(b.store.size())
		_spent.fill(0.0)
		_had.fill(0.0)
	for i in b.store.size():
		_spent[i] += maxf(0.0, _seen[i] - b.store[i])
		if b.store[i] > 0.0 and b.store_max[i] > 0.0:
			_had[i] += t - _secs
	_seen = b.store.duplicate()
	_secs = t


var _secs := 0.0
var _spent: PackedFloat32Array = []
var _had: PackedFloat32Array = []

func _supply_line(what: String, s: Node) -> void:
	if not is_instance_valid(s):
		return
	var rates := PackedFloat32Array()
	for i in _spent.size():
		rates.append(_spent[i] / maxf(1.0, _had[i]))
	print("SUPPLY %-14s crew %d  dry without carrying, s: %s  loads a minute %.1f" % [what, s.seats().size(), _dry, _loads / maxf(1.0, _secs) * 60.0])
	# --carry=arms:4,take:1.0;arms:4,take:0.5 : ways to set the knobs, side by side.
	var sets := [""]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--carry="):
			sets.append_array(a.trim_prefix("--carry=").split(";"))
	var was: Dictionary = CarryWalk.knobs.duplicate()
	for one: String in sets:
		CarryWalk.knobs = was.duplicate()
		for kv in one.split(",", false):
			CarryWalk.knobs[kv.get_slice(":", 0)] = float(kv.get_slice(":", 1))
		var r := CarryWalk.run(s, rates)
		if r.has("why"):
			print("CARRY %-14s [%s] %s" % [what, one, r.why])
		else:
			print("CARRY %-14s [%s] each of the crew away %d%%, %.1f trips a minute of %.1f s, something empty %d%% of the time" % [what, one if one else "today", roundi(r.each * 100.0), r.trips, r.trip, roundi(r.empty * 100.0)])
	CarryWalk.knobs = was



var _idle := {}   # seat -> {off, all, now, most, n} in seconds


## --duel-point=WAY: how side B's people aim at the cockpit. old = all point at
## it, no mark, the pull of v0.21 (the ship's middle); all = all point, no mark;
## one = only the first gun does, the rest at the ship; mark = the cockpit is marked.
## --duel-nose=old|new: side B's pilot is a person who keeps the nose on the cockpit.
## --duel-keep=340 or 100:behind: where side B stays.
## With --duel-mute side A flies and shields itself, but does not shoot.
static func _point(s: Node) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--duel-nose="):
			Gunnery.NOSE = a.get_slice("=", 1) != "old"
			s.set_meta("dev_nose", a.get_slice("=", 1) != "mid")   # mid = on the ship's middle, as a newcomer
			s.set_meta("dev_point", ["helm"])
		if a.begins_with("--duel-keep="):   # METRES[:above|below|behind|front|side] of the enemy, held by side B
			var k := a.get_slice("=", 1).split(":")
			s.set_meta("dev_keep", [float(k[0]), {"above": Vector3.UP, "below": Vector3.DOWN, "behind": Vector3.BACK, "front": Vector3.FORWARD, "side": Vector3.RIGHT}.get(k[1] if k.size() > 1 else "", Vector3.ZERO)])
		if a.begins_with("--duel-point="):
			var way := a.get_slice("=", 1)
			var guns := Array(s.seats()).filter(func(q): return q != "helm")
			s.set_meta("dev_point_at", guns.slice(0, 1) if way == "one" else guns)
			if way == "mark":
				s.set_meta("dev_point_mark", true)
			if way in ["all", "one"]:
				s.set_meta("dev_point", guns)


static func _off_way() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--duel-off"):
			return a.trim_prefix("--duel-off").trim_prefix("=")
	return "no"


## Every 0.1 s: a station is idle while all of its parts that still stand are
## switched off by a hit, or while who sits there is stunned.
func _count_idle(s: Node) -> void:
	if not is_instance_valid(s) or not s.alive:
		return
	for seat in s.seats():
		if not (seat == "helm" or seat.begins_with("gun")):
			continue
		var mine := range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and (Defs.family(s.types[i]) == "helm" if seat == "helm" else (s.seat_of[i] == seat and Defs.MODULES[s.types[i]].has("weapon"))))
		if mine.is_empty():
			continue
		var w: Dictionary = _idle.get_or_add(seat, {"off": 0.0, "all": 0.0, "now": 0.0, "most": 0.0, "n": 0})
		w.all += 0.1
		if ShipSystems.stunned(s, seat) or mine.all(func(i): return ShipSystems.off_secs(s, i) > 0):
			w.n += int(w.now == 0.0)
			w.off += 0.1
			w.now += 0.1
			w.most = maxf(w.most, w.now)
		else:
			w.now = 0.0


func _gear(s: Node, gear: PackedStringArray) -> void:
	for g in gear.slice(1):
		if g == "still":   # a target, no more: how long can it stand there?
			s.set_meta("bots_gone", true)
			s.set_meta("coast", true)
		elif g.begins_with("crew"):
			# "Ranger*crew1" = a pilot and one crew drone; "*crew0*gunners1" = a
			# pilot, one more person at the first gun, the other guns empty.
			s.set_meta("crew_rule", true)
			s.set_meta("crew_start", int(g.trim_prefix("crew")))
			if not s.has_meta("dev_people"):
				s.set_meta("dev_people", ["helm"])
		elif g.begins_with("gunners"):
			s.set_meta("dev_people", ["helm"] + CrewDrones.guns(s).slice(0, int(g.trim_prefix("gunners"))))
		elif g.begins_with("dense"):
			s.set_meta("bench_dense", int(g.trim_prefix("dense")))
		elif g.begins_with("plate"):
			# Front (-z) first: where a ship that faces its enemy is hit.
			var a: Array = range(s.types.size()).filter(func(i): return FabGear.takes(s, i, "plate"))
			a.sort_custom(func(x, y): return s.cells[x].z < s.cells[y].z)
			for i in a.slice(0, int(g.trim_prefix("plate"))):
				FabGear.fit(s, i)
	_load_dense([s])


## A loader brings the next dense shells whenever a cannon has room.
func _load_dense(ships: Array) -> void:
	for s in ships:
		if not is_instance_valid(s) or not s.alive or int(s.get_meta("bench_dense", 0)) <= 0:
			continue
		for i in s.types.size():
			var left := int(s.get_meta("bench_dense"))
			if left > 0 and FabGear.takes(s, i, "dense_shell"):
				s.set_meta("bench_dense", left - FabGear.load_dense(s, i, left))
