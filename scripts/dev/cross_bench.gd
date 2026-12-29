extends Node
## Dev: what does a system type do to a trip? (plan specs/systems-matter-plan.md
## section 1) A ship flies gate to gate through the first neutral system of a
## type, straight at the far gate, then the same trip by the clear way pilots
## are shown; both on one run. Prints one CROSS line each: time, against the
## same distance in empty space, hull lost, seconds in cloud, rock and shadow.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --systems=3 --system-types=common,TYPE,common \
##   --cross-bench=TYPE [--cross-ship=Dart]
## --cross-bench=all flies every system between the homes at once and fails when
## a straight way costs over MOST_WAYS clear ways (tools/cross_guard.sh).

const MOST_WAYS := 3.3   # straight never costs more clear ways than this, on any map (vision 24 Dec)
const FLARED := "was caught in a stellar flare"   # Phenomena._flare, always warned 60 s ahead
## A strange star's wind rots every ship without shields in seconds: there a
## shielded ship flies the straight way (team 8: pirates have a crew, and nobody
## aboard means no shields). The clear way goes round the wind, for anybody.
const SHIP_FOR := {"strange": "Citadel"}
const MOST := 330.0   # s a trip may take (a straight line that meets a world never gets there)

var rules: Node


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var type := ""
	var ship := "Dart"
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--cross-bench="):
			type = x.trim_prefix("--cross-bench=")
		if x.begins_with("--cross-ship="):
			ship = x.trim_prefix("--cross-ship=")
	var gates := PackedInt32Array([0, 1])   # --cross-gates=0,2 flies between two others
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--cross-gates="):
			gates = PackedInt32Array(Array(x.trim_prefix("--cross-gates=").split(",")).map(func(n): return int(n)))
	var g: Node = rules.galaxy
	var list: Array = g.data.systems.filter(func(s): return (type == "all" or s.type == type) and s.homes.is_empty() and s.jumps.size() > maxi(gates[0], gates[1]))
	if OS.has_environment("CROSS_ONLY"):
		list = list.filter(func(s): return s.type == OS.get_environment("CROSS_ONLY"))
	if list.is_empty():
		print("CROSS FAILED no neutral %s with two gates" % type)
		get_tree().quit(1)
		return
	if type != "all":
		list = list.slice(0, 1)
	for x in OS.get_cmdline_user_args():   # --cross-at=3600: the same trip that many seconds into a match
		if x.begins_with("--cross-drop="):
			drop = int(x.trim_prefix("--cross-drop="))
		if x.begins_with("--cross-at="):
			rules.arena._time += float(x.trim_prefix("--cross-at="))
			await get_tree().create_timer(1.0).timeout
	var runs: Array = []
	for s: Dictionary in list:
		if OS.has_environment("CHAIN_ONLY"):
			continue
		var a: Vector3 = s.jumps.values()[gates[0]]
		var b: Vector3 = s.jumps.values()[gates[1]]
		for way in [false, true]:
			var who: String = SHIP_FOR.get(s.type, ship) if type == "all" and not way else ship
			var r := _start(s, a, b, who, 130.0 if way else 0.0)
			r.merge({"who": who, "way": way, "s": s, "b": b, "far": a.distance_to(b)}, true)
			runs.append(r)
	# A red dwarf's chain of worlds is flown from tail to tail as well.
	var slung: Array = []
	for s: Dictionary in list:
		if s.has("chain"):
			var ends: Array = s.chain.map(func(i): return s.planets[i][0])
			var a: Vector3 = s.jumps.values()[0]
			var b: Vector3 = s.jumps.values()[1]
			for to: Vector3 in s.jumps.values():   # the two gates the chain joins
				if to.distance_to(ends[0]) < a.distance_to(ends[0]):
					a = to
			for to: Vector3 in s.jumps.values():
				if to != a and (b == a or to.distance_to(ends[-1]) < b.distance_to(ends[-1])):
					b = to
			for back in ([false, true] if hand else [false]):
				for chain in ([true, false] if hand else [true]):
					var r := _start(s, b if back else a, a if back else b, ship, 60.0 if chain else 0.0)
					r.merge({"who": ship, "way": false, "s": s, "b": a if back else b, "far": a.distance_to(b), "back": back}, true)
					if chain:
						r["chain"] = 0
					slung.append(r)
		var ore: Array = s.features.filter(func(f): return f.has("trio"))
		if hand and not ore.is_empty():
			for k in ([int(OS.get_environment("ORE_ONE"))] if OS.has_environment("ORE_ONE") else [0, 1, 2]):   # each cluster from each gate, on to the other one
				var best: Array = s.pockets.filter(func(p): return p.rich and BeltField.trio_in(ore[0], p.pos) == k)
				if best.is_empty():
					continue
				best.sort_custom(func(x, y): return (x.pos as Vector3).distance_to(BeltField.trio_spots(ore[0])[k]) < (y.pos as Vector3).distance_to(BeltField.trio_spots(ore[0])[k]))
				for back in [false, true]:
					var a: Vector3 = s.jumps.values()[gates[int(back)]]
					var b: Vector3 = s.jumps.values()[gates[1 - int(back)]]
					var r := _start(s, a, best[0].pos, ship, 40.0 * k)
					r.merge({"who": ship, "way": false, "s": s, "b": b, "far": a.distance_to(b), "back": back, "ore": best[0].pos, "from": a, "k": k, "phase": 0, "in": 0.0, "wait": 0.0}, true)
					slung.append(r)
	if hand:
		runs.clear()   # both flights by the same hand, no others
	runs.append_array(slung)
	var t := 0.0
	while t < MOST and runs.any(func(r): return not r.done):
		for r in runs:
			_steer(r.s, r.b, r)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		for r in runs:
			_count(r.s, r.b, r, t)
	for r in slung:
		runs.erase(r)
		if r.has("ore"):
			print("CROSS ORE %s seed %d %s%s cluster %d: %.0f km to its ore in %.0f s, on to the other gate %.0f s, hull lost %.0f%%%s" % ["ok  " if r.done and not r.died and r.hp_now > r.hp * 0.9 else "OVER", int(g.data.seed), r.who, " back" if r.back else "", r.k,
				(r.from as Vector3).distance_to(r.ore) / 1000.0, r.in, r.t - r.in - 10.0, 100.0 * (1.0 - r.hp_now / r.hp), "; " + str(r.harm) if r.has("harm") else ""])
			continue
		if not r.has("chain"):
			continue
		if hand:
			var x: Dictionary = slung[slung.find(r) + 1]
			print("CROSS HAND %s seed %d %s%s: chain %.0f s, straight %.0f s, x%.2f, %d tails%s" % ["ok  " if r.done and not r.died and r.t <= HAND_MOST * x.t else "OVER", int(g.data.seed), r.who, " back" if r.back else "", r.t, x.t, r.t / x.t, r.get("best", 0), "; straight met %d tails too, the last after %s" % [x.best, x.first] if x.has("first") else ""])
		print("CROSS CHAIN seed %d %s: %s in %.0f s, %.0f km apart, flew %.0f km, top %.0f m/s, slung %d times, hull lost %.0f%%" % [int(g.data.seed), r.who, "DIED" if r.died else ("there" if r.done else "NOT THERE"),
			r.t, r.far / 1000.0, r.path / 1000.0, r.top, r.get("best", 0), 100.0 * (1.0 - r.hp_now / r.hp)])
	var bad := 0
	for r in runs:
		print("CROSS %s seed %d %s %s: %s in %.0f s, %.0f km apart, flew %.0f km, top %.0f m/s, slow %.0f s, hull lost %.0f%%, in %s" % [r.s.type, int(g.data.seed), r.who, "clear way" if r.way else "straight",
			"DIED" if r.died else ("there" if r.done else "NOT THERE"), r.t, r.far / 1000.0, r.path / 1000.0, r.top, r.slow, 100.0 * (1.0 - r.hp_now / r.hp), r.zone] + ("; first hurt: " + r.harm if r.has("harm") else "") + ("; %.0f s of the wind's clock" % r.bare if r.get("bare", 0.0) > 0.0 else ""))
	for k in range(0, runs.size(), 2):
		var x: Dictionary = runs[k]
		var y: Dictionary = runs[k + 1]
		var why := []
		for r in [x, y]:
			if r.died or not r.done:
				why.append("%s %s" % ["the clear way" if r.way else "straight", "died" if r.died else "never got there"])
		if x.t > MOST_WAYS * y.t:
			why.append("straight costs more than %.1f clear ways" % MOST_WAYS)
		if x.s.type == "lbv" and str(x.get("harm", FLARED)) != FLARED:
			why.append("lost hull before any eruption was announced (%s)" % x.harm)   # vision 24 Dec
		if y.hp_now < y.hp * 0.9:
			why.append("the clear way lost hull")
		if type == "all" or not why.is_empty():
			print("CROSS WAYS %s %s seed %d: straight %.0f s, clear way %.0f s, x%.2f%s" % ["ok  " if why.is_empty() else "OVER", x.s.type, int(g.data.seed), x.t, y.t, x.t / y.t, "" if why.is_empty() else "; " + ", ".join(why)])
		bad += int(not why.is_empty())
	for s: Dictionary in list:
		if s.type == "strange" and type == "all":
			bad += int(not _bots_keep_out(s))
	get_tree().quit(int(bad > 0))


## No bot without shields goes into strange matter; one with shields may.
func _bots_keep_out(s: Dictionary) -> bool:
	var g: Node = rules.galaxy
	var home: Node = rules.home_base(0)
	var ok := true
	g.known[0].erase(int(s.id))
	for who in ["Dart", "Citadel"]:
		var id: int = rules.arena.spawn_ship_at(0, who, {}, home.global_position + Vector3(0, 0, 900), 0.0, g.ship_system(home))
		var me: Node = rules.arena.ships[id]
		if who == "Citadel":
			me.shield_arc_hp[0] = 100.0   # nobody aboard to raise it
		var to: int = int(rules._scout_dest(me).get("sys", -1))
		var right: bool = (to != int(s.id) and g.rots(me, int(s.id))) if who == "Dart" else (to == int(s.id) and not g.rots(me, int(s.id)))
		print("CROSS BOTS %s %s, scouting: system %d, strange star: %d" % ["ok  " if right else "OVER", who, to, int(s.id)])
		ok = ok and right
	return ok


func _start(s: Dictionary, a: Vector3, b: Vector3, ship: String, up: float) -> Dictionary:
	var at: Vector3 = s.offset + a * 0.99 + Vector3.UP * up
	var id: int = rules.arena.spawn_ship_at(8 if SHIP_FOR.has(s.type) else 0, ship, {}, at, 0.0, int(s.id))
	var me: Node = rules.arena.ships[id]
	rules.galaxy.place(me, s.id, at)
	me.look_at(s.offset + b, Vector3.UP)
	var hp: float = rules._hp_sum(me)
	return {"me": me, "way": false, "done": false, "died": false, "t": 0.0, "path": 0.0, "top": 0.0, "slow": 0.0, "hp": hp, "hp_now": hp, "zone": {}}


func _steer(s: Dictionary, b: Vector3, r: Dictionary) -> void:
	if r.done or not is_instance_valid(r.me) or not r.me.alive:
		return
	r["bare"] = maxf(float(r.get("bare", 0.0)), rules.galaxy.phenomena.bare_secs(r.me.ship_id))   # the strange wind's clock
	if r.has("ore"):
		_mine_trip(s, b, r)
		return
	if drop > 0 and r.has("chain") and (r.has("drop") or rules.galaxy.phenomena.chain_run(r.me) >= drop):
		_let_go(s, r)
		return
	var goal: Vector3 = s.offset + b
	if r.has("chain"):
		var tails: Array = s.features.filter(func(f): return f.kind == "world_tail")
		if r.get("back", false):
			tails.reverse()
		var now: float = rules.galaxy.phenomena.clock()
		var n: int = rules.galaxy.phenomena.chain_run(r.me)
		r["best"] = maxi(int(r.get("best", 0)), n)
		while r.chain < tails.size():
			var f: Dictionary = tails[r.chain]
			var fp := GalaxyGen.feature_pos(f, now)
			# Where the tail lies nearest to the way to the one after it.
			var back: Vector3 = GalaxyGen.comet_back(f, fp) * float(f.tail)
			var next := b
			if r.chain + 1 < tails.size():
				var np := GalaxyGen.feature_pos(tails[r.chain + 1], now)
				next = np + GalaxyGen.comet_back(tails[r.chain + 1], np) * float(f.tail) * 0.4
			var on: Vector3 = Geometry3D.get_closest_points_between_segments(fp + back * 0.2, fp + back * 0.7, r.me.global_position - s.offset, next)[0]
			var been: Array = (r.me.get_meta("chain_run", {}) as Dictionary).get("been", [])
			if hand:   # where the name points, not the best line through
				on = fp + back * 0.4
				next = on + (r.me.velocity if r.me.velocity.length() > 5000.0 else on - (r.me.global_position - s.offset))   # one that lies behind is missed: on to the one after it
			if int(f.link) in been or (on - (r.me.global_position - s.offset)).dot(next - on) < 0.0:
				if OS.has_environment("CROSS_TRACE"):
					print("CHAIN %d %s at %.1f s v %.0f" % [r.chain, "slung" if int(f.link) in been else "MISSED by %.1f km" % (on.distance_to(r.me.global_position - s.offset) / 1000.0), r.t, r.me.velocity.length()])
				r.chain += 1
				continue
			goal = s.offset + on
			break
	elif s.has("chain"):
		var k: int = rules.galaxy.phenomena.chain_run(r.me)
		if k > int(r.get("best", 0)):
			r["best"] = k
			r["first"] = "%.0f s, %.0f km from the start" % [r.t, r.path / 1000.0]
	var to: Vector3 = (rules.galaxy.way_round(r.me, goal) if r.way else goal) - r.me.global_position
	if hand:
		to = _by_hand(r, to.normalized())
	r.me.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": to.normalized(), "move": Vector3(0, 0, -1) if not only_shift or r.me.cruise_state in [1, 2] else Vector3.ZERO, "volley": 0,
		"cruise": (-r.me.global_basis.z).dot(to.normalized()) > (0.2 if s.features.any(func(f): return f.has("split") or f.has("trio")) or r.has("chain") else 0.6)})   # (into a gorge, along a chain and through an ore belt's opening a pilot holds SHIFT through the turns)


## Into an ore cluster by hand: the nose at a rich field deep in it, SHIFT held
## until close, W to it, 10 s there, then SHIFT with the nose at the other gate.
func _mine_trip(s: Dictionary, b: Vector3, r: Dictionary) -> void:
	var goal: Vector3 = s.offset + (r.ore if r.phase < 2 else b)
	if r.phase != 1 and OS.has_environment("ORE_WAY"):   # the clear way in and out instead of straight
		goal = rules.galaxy.way_round(r.me, goal)
	var way: Vector3 = goal - r.me.global_position
	var v: float = r.me.velocity.length()
	if OS.has_environment("CROSS_TRACE") and Engine.get_physics_frames() % 600 == 0:
		print("MINE %d%s %.0f s phase %d: %.1f km off, v %.0f, nose off %.0f, cruise %d, hull %.0f%%" % [r.k, " back" if r.back else "", r.t, r.phase, way.length() / 1000.0, v, rad_to_deg((-r.me.global_basis.z).angle_to(way)), r.me.cruise_state, 100.0 * rules._hp_sum(r.me) / r.hp])
	var go := Vector3(0, 0, -1)
	var shift := true
	if r.phase == 0:
		shift = way.length() > v * 2.5 + 900.0
		go = go if way.length() > 900.0 or v < 60.0 else Vector3.ZERO
		if way.length() < 1200.0:
			r.phase = 1
			r.in = r.t
	if r.phase == 1:
		shift = false
		go = Vector3.ZERO
		if r.t - r.in > 10.0:
			r.phase = 2
	var to: Vector3 = _by_hand(r, way.normalized())
	r.me.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": to, "move": go, "volley": 0, "cruise": shift and (-r.me.global_basis.z).dot(to) > 0.2})


## --cross-drop=N: after the Nth sling the hand lets SHIFT go, W held and the
## mouse still, for 40 s (vision 29 Dec: that costs time, never the ship).
var drop := 0
func _let_go(s: Dictionary, r: Dictionary) -> void:
	var t := float(Engine.get_physics_frames()) * get_physics_process_delta_time()
	if not r.has("drop"):
		r.merge({"drop": t, "still": -r.me.global_basis.z, "near": INF, "v0": r.me.velocity.length()})
	var now: float = rules.galaxy.phenomena.clock()
	for p in s.planets:
		r.near = minf(r.near, (r.me.global_position - s.offset).distance_to(GalaxyGen.planet_pos(p, now)) - float(p[1]))
	r.me.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": r.still, "move": Vector3(0, 0, -1), "volley": 0, "cruise": false})
	if t - float(r.drop) > 40.0:
		r.done = true
		print("CROSS DROP %s seed %d %s%s: let go after sling %d at %.0f m/s; 40 s later %.0f m/s, never nearer to a world than %.1f km, hull %.0f%%" % ["ok  " if rules._hp_sum(r.me) >= r.hp * 0.99 else "OVER", int(rules.galaxy.data.seed), r.who, " back" if r.back else "", drop, r.v0, r.me.velocity.length(), r.near / 1000.0, 100.0 * rules._hp_sum(r.me) / r.hp])


## What a person does with it (--cross-hand): sees where to go HAND_LATE s late,
## moves the mouse there no faster than HAND_TURN, a few degrees off, and looks
## again twice a second.
var HAND_LATE := float(OS.get_environment("HAND_LATE")) if OS.has_environment("HAND_LATE") else 0.3   # (1.0: somebody new to it)
var HAND_TURN := float(OS.get_environment("HAND_TURN")) if OS.has_environment("HAND_TURN") else 1.6    # rad/s
const HAND_OFF := 2.0       # degrees
const HAND_MOST := 0.75     # of the straight way (vision, 28 Dec)
var only_shift := "--cross-shift" in OS.get_cmdline_user_args()   # SHIFT held and nothing else, as the controller flies it
var hand := "--cross-hand" in OS.get_cmdline_user_args()
var _dice := RandomNumberGenerator.new()
func _by_hand(r: Dictionary, want: Vector3) -> Vector3:
	var now := float(Engine.get_physics_frames()) * get_physics_process_delta_time()
	if not r.has("seen"):
		r.merge({"seen": [], "aim": -r.me.global_basis.z, "goal": want, "look": 0.0})
	(r.seen as Array).append([now, want])
	while r.seen.size() > 1 and float(r.seen[1][0]) <= now - HAND_LATE:
		r.seen.pop_front()
	if now >= float(r.look):
		r.look = now + 0.5
		var side: Vector3 = want.cross(Vector3.UP).normalized().rotated(want, _dice.randf() * TAU)
		r.goal = (r.seen[0][1] as Vector3).rotated(side, deg_to_rad(_dice.randfn(0.0, HAND_OFF)))
	var aim: Vector3 = r.aim
	r.aim = aim.slerp(r.goal, minf(1.0, HAND_TURN * get_physics_process_delta_time() / maxf(aim.angle_to(r.goal), 0.001))).normalized()
	return r.aim


func _count(s: Dictionary, b: Vector3, r: Dictionary, t: float) -> void:
	if r.done:
		return
	r.t = t
	if not is_instance_valid(r.me) or not r.me.alive:
		r.done = true
		r.died = true
		r.hp_now = 0.0
		return
	var dt := get_physics_process_delta_time()
	var g: Node = rules.galaxy
	var v: float = r.me.velocity.length()
	if OS.has_environment("CROSS_TRACE") and not r.way and t > float(OS.get_environment("CROSS_TRACE")) and t < float(OS.get_environment("CROSS_TRACE")) + 40.0 and Engine.get_physics_frames() % 6 == 0:
		print("TRACE %.1f st %d v %.0f %s note '%s' boost %s fight '%s' hp %.0f shadow %s" % [t, r.me.cruise_state, v, (r.me.global_position - s.offset).round(), r.me.jump_note, r.me.shift_boost, ShipSystems._fight_why(r.me, rules.arena), rules._hp_sum(r.me), g.phenomena.shadow_why(r.me.global_position, int(s.id))])
	if OS.has_environment("CHAIN_TRACE") and int(r.get("best", 0)) >= 6 and r.has("chain") and Engine.get_physics_frames() % 15 == 0:
		var h: Vector3 = (s.offset + b - r.me.global_position).normalized()
		print("END%s %.1f s: %.1f km to the gate, v %.0f, nose off %.0f, drift off %.0f, cruise %d" % [" back" if r.get("back", false) else "", t, r.me.global_position.distance_to(s.offset + b) / 1000.0, v, rad_to_deg((-r.me.global_basis.z).angle_to(h)), rad_to_deg(r.me.velocity.angle_to(h)), r.me.cruise_state])
	r.hp_now = rules._hp_sum(r.me)
	if r.hp_now < r.hp * 0.98 and not r.has("harm"):
		r["harm"] = str(r.me.get_meta("last_harm", "unknown"))   # what took the first of its hull
	r.path += v * dt
	r.top = maxf(r.top, v)
	r.slow += dt if v < 300.0 else 0.0
	var loc: Vector3 = r.me.global_position - s.offset
	if OS.has_environment("WAY_TRACE") and r.way and Engine.get_physics_frames() % 60 == 0:
		var h: Vector3 = (g.way_round(r.me, s.offset + b) - r.me.global_position).normalized()
		print("WAY sys %d t %.0f v %.0f at %s cruise %d nose off %.0f drift off %.0f pulse %.1f shadow '%s'" % [int(s.id), t, v, (loc / 1000.0).round(), r.me.cruise_state, rad_to_deg((-r.me.global_basis.z).angle_to(h)), rad_to_deg(r.me.velocity.angle_to(h)), float(r.me.get_meta("pulse_t", 0.0)), g.phenomena.shadow_why(r.me.global_position, int(s.id))])
	if Engine.get_physics_frames() % 30 == 0:
		var w := ""
		if g.phenomena and g.phenomena.shadow_why(r.me.global_position, int(s.id)) != "":
			w = "shadow"
		elif g._in_cloud_region(r.me):
			w = "cloud"
		elif g.belts and g.belts.in_band(int(s.id), loc, 0.0):
			w = "rock"
		if w != "":
			if r.way and OS.has_environment("CROSS_TRACE"):
				print("CROSS WAY in %s at %.1f s %s v %.0f" % [w, t, (loc / 1000.0).snapped(Vector3.ONE * 0.1), v])
			r.zone[w] = float(r.zone.get(w, 0.0)) + 0.5
	# (Out of a gorge past the gate close by counts: a pilot lets go of SHIFT in
	# time to stop. Only there: every other type's price was set and judged with
	# the turn back to the gate in its clear way.)
	var left := loc.distance_to(b)
	r.done = left < 3000.0 or (s.features.any(func(f): return f.has("split")) and left < 8000.0 and left > float(r.get("left", INF)))
	r["left"] = left
	if r.done or fmod(t, 30.0) < dt:   # a flight that hangs shows where
		printerr("CROSS at %.0f s: %s %s %s, %.0f km to go, %.0f m/s" % [t, s.type, "clear way" if r.way else "straight", "there" if r.done else "under way", loc.distance_to(b) / 1000.0, v])
		if not r.done and v < 300.0:
			print("CROSS   slow at %s (%.0f km out): cruise %s, charged %.2f, shadow '%s', cloud %s, rock band %s, dust %s" % [loc.round(), loc.length() / 1000.0, r.me.cruise_state, Supply.charged(r.me), g.phenomena.shadow_why(r.me.global_position, int(s.id)), g._cloud_at(s, loc), g.belts.in_band(int(s.id), loc, 0.0) if g.belts else false, Phenomena.grit_at(s, loc, g.phenomena.clock())])
			var gone: Array = range(r.me.types.size()).filter(func(i): return r.me.hp[i] <= 0.0 or not r.me.is_online(i)).map(func(i): return "%s %.0f%s" % [r.me.types[i], r.me.hp[i], "" if r.me.is_online(i) else " off"])
			print("CROSS   parts down: %s of %d; nose off the way %.0f deg; %s" % [gone, r.me.types.size(), rad_to_deg((-r.me.global_basis.z).angle_to(s.offset + b - r.me.global_position)), [r.me.jump_note, r.me.normal_top, ShipSystems.dust_ahead(g, r.me, g.phenomena.clock())]])
