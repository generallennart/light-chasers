extends Node
## Hazard bench for the galaxy's system types and phenomena (thread "Fill
## the galaxy with varied systems"). Puts bot-less ships (team 1, nobody
## aboard) into each hazard of the galaxy's middle system and checks that it
## does what the system notes say. Game time: run with --fixed-fps 20.
##
##   godot --headless --fixed-fps 20 --path . -- --offline --spectate \
##     --no-bot-teams --pirates=0 --seed=5 --system-types=,blue_giant, --variety-bench
##
## Prints one "VARIETY BENCH <check>: ... PASS|FAIL" line per check and
## "VARIETY BENCH DONE n/m" at the end; exit code 1 if any check failed.
## --variety-bench=heat,crash runs only those checks.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")

var arena: Node
var only := ""
var galaxy: Node
var ph: Node
var passed := 0
var total := 0
var _hold: Dictionary = {}     # ship id -> true: keep parked
var _strange_done := false
var _crewed: Dictionary = {}   # ship id -> true: counts as crewed (systems online)
var _bare: Dictionary = {}     # ship id -> true: shields held at zero every frame


func _ready() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	# Watchdog: a script error mid-run must not hang CI.
	get_tree().create_timer(600.0).timeout.connect(func(): print("VARIETY BENCH TIMEOUT"); get_tree().quit(2))
	_run()


func _face_star(s, sy: Dictionary, arc: int) -> void:
	# Turn the ship so the given shield arc faces the star.
	var want: Vector3 = (sy.offset - s.global_position).normalized()
	var have: Vector3 = (s.global_transform.basis * s.arc_dir(arc)).normalized()
	var axis := have.cross(want)
	if axis.length() > 0.001:
		s.global_transform.basis = Basis(axis.normalized(), have.angle_to(want)) * s.global_transform.basis


func _physics_process(_d: float) -> void:
	for id in _hold:
		var s = arena.ships.get(id)
		if _ok(s):
			s.velocity = _hold[id]
	for id in _crewed:
		var s = arena.ships.get(id)
		if _ok(s):
			s.helm_manned = true
			s.crew_aboard = maxi(s.crew_aboard, 4)
			s.helm_empty_for = 0.0   # the arena may clear helm_manned first: hold systems on
	for id in _bare:
		var s = arena.ships.get(id)
		if _ok(s):
			for a in s.shield_arc_hp.size():
				s.shield_arc_hp[a] = 0.0
				s._arc_delay[a] = 5.0   # no regeneration either


var _bench_sys := -1   # the system under test (space-local: spawns name it)


func _ok(s) -> bool:
	return s != null and is_instance_valid(s) and s.alive


func _want(name: String) -> bool:
	return only == "" or name in only.split(",")


## CPU time this process has used, ms (Linux /proc; 0 elsewhere). Godot's own
## clocks are wall time, which counts what the host steals.
func _cpu_ms() -> float:
	var fa := FileAccess.open("/proc/self/stat", FileAccess.READ)   # size 0 file: read a line, not by length
	var st := fa.get_line() if fa else ""
	if st == "":
		return 0.0
	var f := st.substr(st.rfind(")") + 2).split(" ")
	return (float(f[11]) + float(f[12])) * 10.0   # clock ticks of 10 ms (CLK_TCK 100)

func _check(name: String, ok: bool, detail: String) -> void:
	total += 1
	if ok:
		passed += 1
	print("VARIETY BENCH %s: %s %s" % [name, detail, "PASS" if ok else "FAIL"])


func _wait(secs: float) -> void:
	var t0: float = arena.match_rules.clock
	while arena.match_rules.clock - t0 < secs:
		await get_tree().physics_frame


func _spawn(design: String, pos: Vector3, park := true, sys := -1) -> Node:
	var id: int = arena.spawn_ship_at(1, design, DesignLib.get_design(design), pos, 0.0, sys if sys >= 0 else _bench_sys)
	for k in 40:
		await get_tree().physics_frame
		if arena.ships.has(id):
			break
	var s = arena.ships.get(id)
	if s and park:
		_hold[id] = Vector3.ZERO
	return s


## Ships arrive with their shields up (a fresh spawn boots them from 0).
func _shields_up(s) -> void:
	if not _ok(s):
		return
	_crewed[s.ship_id] = true
	s.helm_manned = true
	s.crew_aboard = maxi(s.crew_aboard, 4)
	s.assign_control()
	for a in s.shield_arc_hp.size():
		s.shield_arc_hp[a] = s.arc_max(a)


## The shield arc that faces most forward (-Z), or -1.
func _front_arc(s) -> int:
	if not _ok(s):
		return -1
	var best := -1
	var bd := -2.0
	for a in s.shield_mods.size():
		var d: float = (s.arc_dir(a) as Vector3).dot(Vector3.FORWARD)
		if d > bd:
			bd = d
			best = a
	return best


## A design with both a shield and a cargo hold.
func _shield_hauler() -> String:
	for n in DesignLib.names():
		var d: Dictionary = DesignLib.get_design(n)
		var sh := false
		var cg := false
		for e in d.get("cells", []):
			sh = sh or Defs.family(e[0]) == "shield"
			cg = cg or Defs.family(e[0]) == "cargo"
		if sh and cg and not d.get("base", false) and DesignLib.is_preset(n) and not n.begins_with("Frame"):
			return n
	return "Lancer"


func _cargo_rot(s) -> Array:
	var out: Array = []
	if _ok(s):
		for i in s.get_meta("strange", []):
			if Defs.family(s.types[i]) == "cargo":
				out.append(i)
	return out


func _gone(s) -> void:
	if s != null and is_instance_valid(s):
		_hold.erase(s.ship_id)
		_bare.erase(s.ship_id)
		if s.alive:
			s.alive = false
			s.destroyed.emit(s)


func _parts(s) -> int:
	var n := 0
	if s == null or not is_instance_valid(s) or not s.alive:
		return 0
	for v in s.hp:
		if v > 0.0:
			n += 1
	return n


func _hp(s) -> int:
	if s == null or not is_instance_valid(s) or not s.alive:
		return 0
	return int(s.health_fraction() * 100.0)


func _run() -> void:
	await get_tree().create_timer(1.0).timeout
	galaxy = arena.galaxy
	ph = galaxy.phenomena
	# --bench-shots: keep my own ship (rides are filmed from aboard it).
	var keep_mine := -1
	for a2 in OS.get_cmdline_user_args():
		if a2.begins_with("--bench-shots="):
			keep_mine = int(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", -1))
	for id in arena.ships.keys():
		var s = arena.ships[id]
		if s.alive and not arena.match_rules.is_base(s) and id != keep_mine:
			s.alive = false
			s.destroyed.emit(s)
	await get_tree().create_timer(2.5).timeout
	var sys := -1
	for s in galaxy.data.systems:
		if s.homes.is_empty():
			sys = s.id
			break
	var sy: Dictionary = galaxy.system(sys)
	_bench_sys = sys
	print("VARIETY BENCH system %s: %s (%s) planets %s features %s" % [sy.name, sy.type, ST.T[sy.type].name,
		sy.planets.map(func(p): return p[3]), sy.features.map(func(f): return f.kind)])
	var st := Gen.star_of(sy)
	# Open space away from everything, for pulse and as a reference.
	var open_local := Vector3.ZERO
	for k in 200:
		var p := Vector3(cos(k * 0.7), 0, sin(k * 0.7)) * Gen.radius_of(sy) * (0.45 + (k % 7) * 0.05)
		var clear := true
		for f in sy.get("features", []):
			if CloudShape.is_cloud(f) and p.distance_to(f.pos) < float(f.radius) + 9000.0:
				clear = false   # the cruise must not run into a cloud
		if clear and not ph.mass_shadow(sy.offset + p) and not ph.mass_shadow(sy.offset + p * 0.75) and Gen.is_free(sy, p, 1200.0):
			open_local = p
			break
	if open_local == Vector3.ZERO:
		# Fall back: farthest point from the star that is outside the mass shadow.
		for k in 200:
			var p := Vector3(cos(k * 0.7), 0, sin(k * 0.7)) * Gen.radius_of(sy) * (0.8 + (k % 3) * 0.05)
			if not ph.mass_shadow(sy.offset + p):
				open_local = p
				break
	print("VARIETY BENCH open space at %d m" % int(open_local.length()))

	if _want("corona") and st.kind == "star" and st.kill > 0.0:
		var s := await _spawn("Lancer", sy.offset + Vector3(0, 0, st.kill * 0.95 if st.binary == 0.0 else 0.0) + (ph.stars(sy)[0][0] - sy.offset))
		await _wait(2.0)
		var dead: bool = s == null or not is_instance_valid(s) or not s.alive
		_check("corona", dead, "Lancer parked inside %d m kill radius: %s" % [int(st.kill), "destroyed" if dead else "ALIVE"])
		_gone(s)

	if _want("heat") and st.kind in ["star", "hole"] and st.heat > st.kill and st.binary == 0.0:
		ph.bench_no_wind = true   # the strangelet wind would confound "outside the band"
		var mid: float = st.kill + (st.heat - st.kill) * 0.5
		var y := 0.0
		var a := await _spawn("Dart", sy.offset + Vector3(mid, y, 0))
		var b := await _spawn("Lancer", sy.offset + Vector3(-mid, y, 0))
		var swing: float = 1.0 + (ph.PULSE_SWING if "pulsating" in ST.T[sy.type].effects else 0.0)
		# Holes: "outside" means above the disc (the outer disc warms too).
		var far := await _spawn("Dart", sy.offset + Vector3(0, y + (600.0 if st.kind == "hole" else 0.0), -(st.heat * swing + 400.0)))
		await _wait(30.0)
		var ha := _hp(a)
		var hb := _hp(b)
		var hf := _hp(far)
		_check("heat", ha < 90 and (hf >= 99 or "strangelets" in ST.T[sy.type].effects and hf > ha + 20), "30 s mid heat band (%d m): Dart %d%%, Lancer %d%%, Dart outside band %d%%" % [int(mid), ha, hb, hf])
		_gone(a)
		_gone(b)
		_gone(far)

	if _want("harvest") and not st.harvest.is_empty() and st.kind in ["star", "gas"] and st.binary == 0.0 and arena.economy:
		var stp: Dictionary = ph.stars(sy)[0][1] if not ph.stars(sy).is_empty() else st
		# Cepheids breathe: aim for the band at its widest, from the outside.
		var kmax: float = float(st.kill) * (1.0 + (ph.PULSE_SWING if "pulsating" in ST.T[sy.type].effects else 0.0))
		var spot: float = maxf(stp.kill, kmax) + (st.heat - maxf(stp.kill, kmax)) * 0.7 if st.kind == "star" else st.r * 0.99
		var g := await _spawn("Prospector", sy.offset + Vector3(0, 0, spot))
		_shields_up(g)   # crewed: collectors need their systems online
		var before: float = arena.economy.used(g.ship_id) if g else 0.0
		await _wait(20.0)
		if _ok(g):
			var col := 0
			for i in g.types.size():
				if g.types[i] == "collector":
					col += 1
			print("  harvest debug: collectors %d online %s power %s drift items %d" % [col, str(Array(range(g.types.size())).filter(func(i): return g.types[i] == "collector").map(func(i): return g.is_online(i))), str(g.has_power()), arena.economy.drift.items.size()])
		var after: float = arena.economy.used(g.ship_id) if g and is_instance_valid(g) and g.alive else -1.0
		_check("harvest", after > before + 1.0, "Prospector 20 s at %d m: cargo %.0f -> %.0f, hull %d%%" % [int(spot), before, after, _hp(g)])
		_gone(g)

	var solid := -1
	var gas := -1
	for i in sy.planets.size():
		if ST.PLANETS[sy.planets[i][3]].solid and solid < 0 and sy.planets[i][3] != "moon":
			solid = i
		if sy.planets[i][3] == "gas" and gas < 0:
			gas = i
	if _want("crash") and solid >= 0:
		var p: Array = sy.planets[solid]
		var c: Vector3 = sy.offset + p[0]
		var dir: Vector3 = (Vector3(p[0]).normalized() + Vector3(0, 0.0, 0)).normalized()
		var fast := await _spawn("Lancer", c + dir * (float(p[1]) + 120.0), false)
		var slow := await _spawn("Lancer", c - dir * (float(p[1]) + 80.0), false)
		var side_dir: Vector3 = dir.cross(Vector3.UP).normalized()
		var mid := await _spawn("Lancer", c + side_dir * (float(p[1]) + 80.0), false)
		for x in [fast, slow, mid]:
			x.set_meta("coast", true)   # no helm: a held cruise key would steer round the world
		var n2 := _parts(mid)
		_hold[mid.ship_id] = -side_dir * 12.0
		var n0 := _parts(fast)
		var n1 := _parts(slow)
		var fid: int = fast.ship_id
		var mid_id: int = mid.ship_id
		_hold[fid] = -dir * 35.0
		_hold[slow.ship_id] = dir * 2.0
		# One crash, then let go (the ship bounces off as it would in play).
		for k in 160:
			await get_tree().physics_frame
			if OS.has_environment("BENCH_DEBUG") and k % 20 == 0 and _ok(fast):
				print("  crash debug: alt %.0f v %s bodies %d" % [fast.global_position.distance_to(c) - float(p[1]), fast.velocity, ph.bodies_near(fast.global_position).size()])
			if _parts(fast) < n0:
				_hold.erase(fid)
				if is_instance_valid(fast):
					fast.remove_meta("coast")
				break
		for k in 120:
			await get_tree().physics_frame
			if _parts(mid) < n2:
				_hold.erase(mid_id)
				if is_instance_valid(mid):
					mid.remove_meta("coast")
				break
		await _wait(3.0)
		_check("crash", _parts(fast) < n0 * 0.5 and _parts(mid) < n2 and (_parts(slow) == n1 or ST.PLANETS[p[3]].get("strange", false)), "Lancer into a %s at 35 m/s: parts %d -> %d; at 12 m/s: %d -> %d; at 2 m/s: %d -> %d" % [p[3], n0, _parts(fast), n2, _parts(mid), n1, _parts(slow)])
		_gone(mid)
		_gone(fast)
		_gone(slow)

	var gas_c := Vector3.INF
	var gas_r := 0.0
	if gas >= 0:
		gas_c = sy.offset + sy.planets[gas][0]
		gas_r = sy.planets[gas][1]
	elif st.kind == "gas":
		gas_c = sy.offset
		gas_r = st.r
	if _want("gas") and gas_r > 0.0:
		var out: Vector3 = (gas_c - sy.offset).normalized() if gas_c != sy.offset else Vector3.RIGHT
		var shallow := await _spawn("Lancer", gas_c + out * gas_r * 0.93)
		var deep := await _spawn("Lancer", gas_c + out.rotated(Vector3.UP, 0.4) * gas_r * 0.74)
		await _wait(20.0)
		_check("gas", _hp(shallow) < 100 and _hp(shallow) > 0 and _hp(deep) == 0, "gas giant r %d m, 20 s: 30%% deep %d%%, past full depth %d%%" % [int(gas_r), _hp(shallow), _hp(deep)])
		_gone(shallow)
		_gone(deep)

	# Space-big (vision): crossings take tens of seconds. A Lancer flown like a
	# bot (cruise on long legs, hazard detours) from the arrival point to the
	# nearest place, from there to the next place, and gate to gate.
	if _want("crossings") and sy.links.size() >= 1 and not sy.has("tangle"):
		var to0: int = sy.links[0]
		var gate0: Vector3 = galaxy.jump_point(sy.id, to0)
		var inward: Vector3 = (sy.offset - gate0).normalized()
		var arrive: Vector3 = gate0 + inward * Galaxy.JUMP_ARRIVE_IN
		var places: Array = []
		for pl in sy.planets:
			var pp: Vector3 = sy.offset + GalaxyGen.planet_pos(pl, ph.clock())
			places.append([pp + (arrive - pp).normalized() * (float(pl[1]) * 1.6 + 400.0), "world"])
		for pk in sy.pockets:
			places.append([sy.offset + (pk.pos as Vector3), "field"])
		if sy.has("station"):
			places.append([sy.offset + (sy.station as Vector3), "exchange"])
		places.sort_custom(func(a, b): return arrive.distance_to(a[0]) < arrive.distance_to(b[0]))
		var legs: Array = []
		if not places.is_empty():
			legs.append(["arrival -> nearest %s" % places[0][1], arrive, places[0][0]])
			if places.size() > 1:
				# Start beside a field, not inside its rocks (a bench artefact, not a route).
				var st0: Vector3 = places[0][0]
				if places[0][1] == "field":
					st0 += (places[1][0] - st0).normalized() * 2500.0
				legs.append(["%s -> next %s" % [places[0][1], places[1][1]], st0, places[1][0]])
		if sy.links.size() >= 2:
			var g1: Vector3 = galaxy.jump_point(sy.id, sy.links[1])
			legs.append(["gate -> gate", arrive, g1 + (sy.offset - g1).normalized() * 300.0])
		var out := []
		var worst := 0.0
		var best := INF
		for lg in legs:
			var s := await _spawn("Lancer", lg[1], false)
			_shields_up(s)
			_hold.erase(s.ship_id)
			s.set_meta("steer_to", lg[2])
			var t0: float = arena.match_rules.clock
			var dist: float = (lg[1] as Vector3).distance_to(lg[2])
			var nt := 0.0
			while _ok(s) and s.global_position.distance_to(lg[2]) > 1500.0 and arena.match_rules.clock - t0 < 300.0:
				await get_tree().physics_frame
				if OS.has_environment("CROSS_DEBUG") and arena.match_rules.clock - t0 > nt:
					nt += 5.0
					print("  cross %s t %.0f d %.1f km v %.0f mult %.0f cruise %s shadow '%s' note '%s'" % [lg[0], arena.match_rules.clock - t0, s.global_position.distance_to(lg[2]) / 1000.0, s.velocity.length(), galaxy.cruise_mult(s), str(s.cruise), ph.shadow_why(s.global_position, sy.id), s.jump_note])
			var took: float = arena.match_rules.clock - t0
			out.append("%s %.0f km in %.0f s%s" % [lg[0], dist / 1000.0, took, "" if _ok(s) else " (DIED)"])
			worst = maxf(worst, took if _ok(s) else 999.0)
			best = minf(best, took)
			_gone(s)
		_check("crossings", not legs.is_empty() and worst < 100.0, "%s (radius %.0f km): %s" % [sy.type, Gen.radius_of(sy) / 1000.0, "; ".join(out)])

	if _want("pulse") and open_local != Vector3.ZERO:
		ph.bench_no_wind = true
		var s := await _spawn("Lancer", sy.offset + open_local, false)
		_hold.erase(s.ship_id)
		s.cruise = true
		var top := 0.0
		var mult := 1.0
		for k in 200:
			s.cruise = true
			mult = galaxy.cruise_mult(s)
			await get_tree().physics_frame
			top = maxf(top, s.velocity.length())
		if mult <= 30.0 and _ok(s):
			print("  pulse debug: shadow %s, local %s, last_hit %.1f now %.1f" % [ph.mass_shadow(s.global_position), s.global_position - sy.offset, s.last_hit, Time.get_ticks_msec() / 1000.0])
		_check("pulse", mult > 30.0, "Lancer cruising in open space 10 s: multiplier %.1f (8 = cruise, 40 = full pulse), speed %.0f m/s" % [mult, top])
		_gone(s)

	# System edge (vision, provisional): no outward cruise past EDGE_STOP radii.
	if _want("edge") and not sy.has("tangle"):
		var R: float = Gen.radius_of(sy)
		var dir := Vector3(0.6, 0, -0.8).normalized()
		var e := await _spawn("Lancer", sy.offset + dir * R * 1.2, false)
		_shields_up(e)
		_hold.erase(e.ship_id)
		e.set_meta("steer_to", sy.offset + dir * R * 4.0)
		var worst := 0.0
		var noted := false
		var t0e: float = arena.match_rules.clock
		while _ok(e) and arena.match_rules.clock - t0e < 60.0:
			await get_tree().physics_frame
			var k: float = (e.global_position - sy.offset).length() / R
			worst = maxf(worst, k)
			noted = noted or str(e.jump_note).begins_with("LEAVING")
		_check("edge", worst < Galaxy.EDGE_STOP + 0.15 and noted, "cruising outward from 1.2 system radii for 60 s: farthest %.2f radii (stop %.1f), told 'LEAVING': %s" % [worst, Galaxy.EDGE_STOP, str(noted)])
		_gone(e)

	if _want("belt") and galaxy.belts and galaxy.belts.has_belt(sy.id):
		await _belt_checks(sy)

	var t: Dictionary = ST.T[sy.type]
	# Gravity: an unpowered ship above a solid world falls toward it.
	if _want("gravity"):
		for p in sy.planets:
			if not ST.PLANETS[p[3]].get("solid", true) or p.size() >= 5:
				continue
			var c: Vector3 = sy.offset + p[0]
			var s := await _spawn("Lancer", c + Vector3(0, float(p[1]) + 700.0, 0), false)
			_hold.erase(s.ship_id)
			s.set_meta("coast", true)
			var d0: float = s.global_position.distance_to(c) - float(p[1])
			if OS.has_environment("BENCH_DEBUG"):
				print("  gravity debug: sys %d, ship in %d, offset %s, planet local %s, R %d, anchored %s" % [sys, galaxy.ship_system(s), sy.offset, p[0], int(Gen.radius_of(sy)), ph._anchored(s)])
			await _wait(10.0)
			var d1: float = s.global_position.distance_to(c) - float(p[1]) if _ok(s) else 0.0
			_check("gravity", d1 < d0 - 1.0, "unpowered Lancer 10 s above a %s (r %d m): altitude %d -> %d m" % [p[3], int(p[1]), d0, d1])
			_gone(s)
			break
	# Black holes eat: doomed companions spiral in, doomed worlds decay, then are torn apart.
	if _want("consume"):
		for f in sy.features:
			if f.kind == "companion" and f.get("doomed", false):
				var r0: float = Gen.feature_pos(f, 0.0).length()
				var r1: float = Gen.feature_pos(f, float(f.t_end) * 0.9).length()
				var n0: int = arena.economy.drift.items.size() if arena.economy else 0
				ph._step_consumption(sy, float(f.t_end) + 1.0)
				var n1: int = arena.economy.drift.items.size() if arena.economy else 0
				_check("consume", r1 < r0 * 0.6 and n1 > n0, "companion star orbit %d m -> %d m at 90%% of its %d s; eaten: %d pickups scattered" % [r0, r1, int(f.t_end), n1 - n0])
		for p in sy.planets:
			if p.size() >= 5:
				var r0: float = Gen.planet_pos(p, 0.0).length()
				var r1: float = Gen.planet_pos(p, float(p[4].t_end) * 0.9).length()
				_check("consume_world", r1 < r0 and Gen.planet_consumed(p, float(p[4].t_end) + 1.0), "%s orbit %d m -> %d m, consumed at %d s" % [p[3], r0, r1, int(p[4].t_end)])
				break
	# Microquasar jets kill what they sweep across.
	var jet_d: float = float(Gen.star_of(sy).kill) + 2300.0
	if _want("jets") and "jets" in t.effects:
		var s := await _spawn("Lancer", sy.offset + ph.jet_dirs(sy, jet_d / Gen.radius_of(sy))[0] * jet_d)
		for k in 60:
			if not _ok(s):
				break
			s.global_position = sy.offset + ph.jet_dirs(sy, jet_d / Gen.radius_of(sy))[0] * jet_d
			await get_tree().physics_frame
		_check("jets", not _ok(s), "Lancer held in a jet %d m out for 3 s: %s" % [jet_d, "destroyed" if not _ok(s) else "alive %d%%" % _hp(s)])
		_gone(s)
	if _want("pulsating") and "pulsating" in t.effects:
		var k0: float = ph.pulse_scale(sy)
		await _wait(20.0)
		_check("pulsating", absf(ph.pulse_scale(sy) - k0) > 0.01, "Cepheid scale %.3f -> %.3f over 20 s" % [k0, ph.pulse_scale(sy)])
	if _want("flare") and "flares" in t.effects:
		await _event_check(sy, "flare", "flare")
	if _want("quake") and "quakes" in t.effects:
		await _event_check(sy, "quake", "quake")
	if _want("erupt") and "ejecta" in t.effects:
		await _event_check(sy, "erupt", "erupt")
	if _want("nova") and "novae" in t.effects:
		await _event_check(sy, "nova", "nova")
	if _want("lbv") and "lbv" in t.effects:
		await _event_check(sy, "lbv", "lbv")
	if _want("strange") and "strangelets" in t.effects:
		# System wind: a shield turned to the star keeps it off; a bare Dart converts.
		var wl: Vector3 = Vector3(0, 0, Gen.star_reach(sy) + 2500.0)
		ph.bench_no_wind = true
		var a := await _spawn("Vanguard", sy.offset + wl)   # (the Lancer has no shield any more)
		var d := await _spawn("Dart", sy.offset + wl + Vector3(400, 0, 0))
		_shields_up(a)
		var arc_a := _front_arc(a)
		if _ok(a) and arc_a >= 0:
			_face_star(a, sy, arc_a)
		ph.bench_no_wind = false
		var rd := 0
		if _ok(d):
			_bare[d.ship_id] = true
		for k in 20:
			if _ok(a) and arc_a >= 0:
				_face_star(a, sy, arc_a)
			if _ok(d):
				rd = int(d.get_meta("strange_hits", 0))
			await _wait(1.0)
		var ra: int = a.get_meta("strange_hits", 0) if _ok(a) else 99
		_check("strange_wind", ra == 0 and rd > 0, "20 s in the strangelet wind: Vanguard shield to the star %d parts touched; unshielded Dart %d" % [ra, rd])
		_bare.erase(d.ship_id if _ok(d) else -1)
		_gone(a)
		_gone(d)
	if _want("strange") and "strange_bursts" in t.effects:
		await _event_check(sy, "sburst", "strange_burst")
	if _want("dilation") and "dilation" in t.effects:
		var dz: float = float(Gen.star_of(sy).kill) + 1800.0
		var s := await _spawn("Lancer", sy.offset + Vector3(0, 0, dz))
		var ts: float = ph.time_scale(s)
		var far := await _spawn("Lancer", sy.offset + open_local)
		_check("dilation", ts < 0.8 and ph.time_scale(far) == 1.0, "time scale at %d m (1.8 km above the horizon) %.2f, far %.2f" % [dz, ts, ph.time_scale(far)])
		_gone(s)
		_gone(far)
	# Boson star: no surface; the pull grows toward its edge and fades inside.
	if _want("boson") and "boson" in t.effects:
		var s := await _spawn("Lancer", sy.offset + Vector3(0, 0, 6000.0), false)
		var c := await _spawn("Lancer", sy.offset + Vector3(0, 0, 300.0), false)
		_hold.erase(s.ship_id)
		_hold.erase(c.ship_id)
		var d0: float = (s.global_position - sy.offset).length()
		await _wait(10.0)
		var d1: float = (s.global_position - sy.offset).length() if _ok(s) else -1.0
		_check("boson", _ok(s) and _ok(c) and d1 < d0 - 10.0 and c.velocity.length() < s.velocity.length(), "unpowered Lancer 10 s: %d -> %d m from the boson star (%.1f m/s); Lancer inside it alive %s (%.1f m/s)" % [d0, d1, s.velocity.length() if _ok(s) else 0.0, _ok(c), c.velocity.length() if _ok(c) else 0.0])
		_gone(s)
		_gone(c)
	# Lone black hole: the pull reaches far out.
	if _want("deep") and "deep_pull" in t.effects:
		var s := await _spawn("Lancer", sy.offset + Vector3(0, 0, Gen.radius_of(sy) * 0.8), false)
		_hold.erase(s.ship_id)
		var d0: float = (s.global_position - sy.offset).length()
		await _wait(10.0)
		var d1: float = (s.global_position - sy.offset).length() if _ok(s) else -1.0
		_check("deep_pull", d1 < d0 - 15.0, "unpowered Lancer at the rim (%d m) of a lone black hole, 10 s: %d -> %d m" % [int(d0), int(d0), int(d1)])
		_gone(s)
	# Devourer: it ends as a lone black hole when its last meal is gone.
	if _want("devour") and sy.type == "devourer":
		var ends: Array = [0.0]
		for f in sy.features:
			if f.kind == "companion":
				ends.append(float(f.t_end))
		for p in sy.planets:
			ends.append(float(p[4].t_end))
		var fake := sy.duplicate()
		fake.devour_at = -1.0
		_check("devour", sy.has("devour_at") and is_equal_approx(float(sy.devour_at), ends.max()) and not ph.devoured(sy) and ph.devoured(fake) and "deep_pull" in ph.effects(fake) and galaxy.type_name(sys, -1).find("Feeding") < 0,
			"devoured at %d s (last meal %d s); now devoured %s; afterwards deep pull %s" % [int(sy.get("devour_at", -1)), int(ends.max()), ph.devoured(sy), "deep_pull" in ph.effects(fake)])
	if _want("jet_sheath") and "jets" in t.effects:
		var fr: float = jet_d / Gen.radius_of(sy)
		var place := func() -> Vector3:
			var jd: Vector3 = ph.jet_dirs(sy, fr)[0]
			return sy.offset + jd * jet_d + jd.cross(Vector3.UP).normalized() * ph.JET_RADIUS * 2.2
		var s := await _spawn("Lancer", place.call(), false)
		_hold.erase(s.ship_id)
		_shields_up(s)
		await get_tree().physics_frame
		_shields_up(s)
		await get_tree().physics_frame
		var sh0: float = s.shield_hp
		s.velocity = Vector3.ZERO
		for k in 40:   # 2 s, held in the cocoon while the jet precesses
			if not _ok(s):
				break
			s.global_position = place.call()
			await get_tree().physics_frame
		var push: float = s.velocity.dot(ph.jet_dirs(sy, fr)[0]) if _ok(s) else 0.0
		_check("jet_sheath", _ok(s) and s.shield_hp < sh0 and push > 5.0, "Lancer held in a jet's cocoon (2.2x the beam radius) 2 s: shields %d -> %d, shoved to %.0f m/s along the jet" % [int(sh0), int(s.shield_hp) if _ok(s) else -1, push])
		_gone(s)
	# Relativity near holes (G 13:15): bending like light, prograde vs
	# retrograde, capture, a hit around the rim, the fall inside, white holes.
	var hl: Array = ph.holes(sy)
	if _want("lens") and not hl.is_empty():
		var h: Dictionary = hl[0]
		var ax: Vector3 = h.axis
		var side: Vector3 = ax.cross(Vector3.RIGHT if absf(ax.x) < 0.9 else Vector3.FORWARD).normalized()
		var fwd: Vector3 = side.cross(ax).normalized()
		# Big holes fill much of their system now (space scale): measure the
		# optics in units of M, wherever the line runs (advance_shot in_sys).
		var reach: float = float(h.M) * 30.0
		var shoot := func(b: float) -> Array:
			var p: Vector3 = h.pos - fwd * reach + side * b
			var v: Vector3 = fwd * 900.0 * maxf(1.0, float(h.M) / 500.0)   # path shape does not depend on speed
			for k in 4000:
				var adv: Array = ph.advance_shot(p, v, 0.02, sys)
				p = adv[0]
				v = adv[1]
				if adv[2]:
					return [true, 0.0]
				if p.distance_to(h.pos) > reach * 1.34:
					break
			return [false, rad_to_deg(v.normalized().angle_to(fwd))]
		var m: float = h.M
		var b_far: float = m * 12.0
		var far: Array = shoot.call(b_far)
		# Positive b passes with angular momentum against the spin (retrograde).
		var pro: Array = shoot.call(-m * 6.5)
		var ret: Array = shoot.call(m * 6.5)
		var eaten: Array = shoot.call(m * 1.0)
		var ok: bool = (eaten[0] != (bool(h.white) or bool(h.get("solid", false)))) and not far[0] and float(far[1]) > 1.0 and (ret[0] or float(ret[1]) > float(pro[1]))
		_check("lens", ok, "M %d m, spin %.2f: shot at b=%.1fM bends %.1f deg; at 6.5M prograde %s deg vs retrograde %s; b=1M swallowed %s (white holes throw it back, neutron stars are hit as bodies)" % [int(m), h.chi, b_far / m, far[1],
			"eaten" if pro[0] else "%.1f" % pro[1], "eaten" if ret[0] else "%.1f" % ret[1], eaten[0]])
		# Around the rim: a shot that leaves the hole's far side heading back
		# toward the shooter's line (a strongly bent rim shot) exists.
		var best := 0.0
		var bb := 0.0
		for k in 80:
			var b: float = m * (3.0 + k * 0.08)
			var r2: Array = shoot.call(b)
			if not r2[0] and float(r2[1]) > best:
				best = r2[1]
				bb = b / m
		_check("rim_shot", best > 90.0, "strongest rim bend %.0f deg at b=%.2fM (>90 deg: you can hit what hides behind the hole)" % [best, bb])
	var hole0: Dictionary = {}
	for hx in hl:
		if not hx.get("solid", false):
			hole0 = hx
			break
	if _want("infall") and not hole0.is_empty() and not hole0.white:
		var h: Dictionary = hole0
		var times: Array = []
		for burn in [0.0, 1.0]:
			var s := await _spawn("Dart", h.pos + Vector3(0, 0, float(h.horizon) * 0.95), false)
			_hold.erase(s.ship_id)
			var t0: float = arena.match_rules.clock
			var inside := false
			if burn == 0.0:
				s.set_meta("coast", true)
			if burn > 0.0:
				_shields_up(s)
				s.set_meta("steer_to", h.pos + Vector3(0, 0, 50000.0))   # burn for the way out
			while _ok(s) and arena.match_rules.clock - t0 < 60.0:
				inside = inside or s.has_meta("infall")
				await get_tree().physics_frame
			if OS.has_environment("BENCH_DEBUG"):
				print("  infall debug burn %s: %s" % [burn, str(s.get_meta("last_harm", "?")) if is_instance_valid(s) else "freed"])
			times.append([inside, arena.match_rules.clock - t0, _ok(s)])
			_gone(s)
		_check("infall", times[0][0] and not times[0][2] and float(times[1][1]) < float(times[0][1]) * 0.6, "past the horizon, free fall lasted %.1f s; burning at full thrust %.1f s (inside %s/%s)" % [times[0][1], times[1][1], times[0][0], times[1][0]])
	if _want("dead_fall") and not hole0.is_empty() and not hole0.white:
		# Engines dead at ~1.3 horizons: no arcade drag, frame dragging only
		# carries it round, so it spirals in; tides turn its nose outward.
		var h: Dictionary = hole0
		var hr: float = float(h.horizon)
		var s := await _spawn("Lancer", h.pos + Vector3(hr * 1.28, 0, 0), false)
		_hold.erase(s.ship_id)
		s.set_meta("coast", true)
		var t0: float = arena.match_rules.clock
		var top_in := 0.0
		var top_t := 0.0
		var nose := 0.0
		while _ok(s) and not s.has_meta("infall") and arena.match_rules.clock - t0 < 60.0:
			var rv: Vector3 = s.global_position - h.pos
			top_in = maxf(top_in, -s.velocity.dot(rv.normalized()))
			var tt: Vector3 = (h.axis as Vector3).cross(rv.normalized())
			top_t = maxf(top_t, absf(s.velocity.dot(tt.normalized())) if tt.length() > 0.01 else 0.0)
			nose = rad_to_deg((-s.global_basis.z).angle_to(rv.normalized()))
			await get_tree().physics_frame
		var took: float = arena.match_rules.clock - t0
		var fell: bool = _ok(s) and s.has_meta("infall")
		_check("dead_fall", fell and took < 35.0, "dead Lancer at 1.28 horizons: %s after %.1f s, inward up to %d m/s, round up to %d m/s, nose %d deg off radially-out" % ["fell in" if fell else "DID NOT fall in", took, int(top_in), int(top_t), int(nose)])
		_gone(s)
	if _want("climb_out") and not hole0.is_empty() and not hole0.white:
		# Outside the horizon a strong enough burn still gets you out.
		var h: Dictionary = hole0
		var hr: float = float(h.horizon)
		var lines := []
		for ds in ["Dart", "Ranger", "Lancer"]:
			for k in [1.15, 1.3, 1.5]:
				var s := await _spawn(ds, h.pos + Vector3(hr * k, 0, 0), false)
				_hold.erase(s.ship_id)
				_shields_up(s)
				s.set_meta("steer_to", h.pos + Vector3(hr * 20.0, 0, 0))
				var t0: float = arena.match_rules.clock
				while _ok(s) and not s.has_meta("infall") and arena.match_rules.clock - t0 < 20.0:
					await get_tree().physics_frame
				var r1: float = (s.global_position - h.pos).length() / hr if _ok(s) else 0.0
				lines.append("%s@%.2f->%s" % [ds, k, "IN" if (not _ok(s) or s.has_meta("infall")) else "%.2f" % r1])
				_gone(s)
		print("VARIETY BENCH climb_out: " + ", ".join(lines))
	if _want("inside_shot") and not hole0.is_empty() and not hole0.white:
		# Fired outward from inside the horizon: flies on, bends inward, never
		# leaves, ends at the singularity.
		var h: Dictionary = hole0
		var hr: float = float(h.horizon)
		var p: Vector3 = h.pos + Vector3(0, 0, hr * 0.8)
		var v := Vector3(0, 0, 900.0)
		var max_r := 0.0
		var ended := false
		var flew := 0.0
		for k in 2000:
			var adv: Array = ph.advance_shot(p, v, 0.02)
			flew += p.distance_to(adv[0])
			p = adv[0]
			v = adv[1]
			max_r = maxf(max_r, p.distance_to(h.pos))
			if adv[2]:
				ended = true
				break
		_check("inside_shot", ended and max_r < hr and flew > hr * 0.2, "shot fired straight out from 0.8 horizon: flew %d m, furthest %.2f horizon, ended at the centre %s" % [int(flew), max_r / hr, ended])
	if _want("white_horizon") and not hl.is_empty() and hl[0].white:
		var h: Dictionary = hl[0]
		var s := await _spawn("Lancer", h.pos + Vector3(0, 0, float(h.horizon) * 0.9), false)
		_hold.erase(s.ship_id)
		await _wait(2.0)
		var out: float = (s.global_position - h.pos).length() if _ok(s) else 0.0
		_check("white_horizon", _ok(s) and out > float(h.horizon), "Lancer at the white hole's horizon: thrown back to %d m (horizon %d), hull %d%%" % [int(out), int(h.horizon), _hp(s)])
		_gone(s)

	# Devourer (G 19:03): the hole grows with its meals, then eats the jump points.
	if _want("devour_growth") and sy.has("devour_at"):
		var keep: float = sy.devour_at
		var now: float = ph.clock()
		var g0: float = ph.hole_growth(sy)
		sy.devour_at = now - ph.DEVOUR_SWALLOW * 0.5
		var g_mid: float = ph.hole_growth(sy)
		var mid_eaten: bool = ph.jumps_eaten(sy)
		sy.devour_at = now - ph.DEVOUR_SWALLOW - 1.0
		var g_end: float = ph.hole_growth(sy)
		var eaten: bool = ph.jumps_eaten(sy)
		var s := await _spawn("Lancer", galaxy.jump_point(galaxy.system(sy.links[0]).id, sys) if not sy.links.is_empty() else sy.offset, false)
		var why: String = galaxy.jump_allowed(s) if _ok(s) else "dead"
		sy.devour_at = keep
		_gone(s)
		_check("devour_growth", g0 >= 1.0 and g_mid > 2.0 and not mid_eaten and eaten and why.find("swallowed") >= 0,
			"%d planets; horizon x%.2f now, x%.2f halfway after the last meal (jumps open %s), x%.2f at the end: jump points eaten %s; next door: '%s'" % [sy.planets.size(), g0, g_mid, not mid_eaten, g_end, eaten, why])

	# Prominences (G 15:17): touching a drawn loop burns; open space beside it does not.
	if _want("prominence") and Gen.star_of(sy).kind == "star":
		var pst0: Dictionary = ph.stars(sy)[0][1]
		var c: Vector3 = ph.stars(sy)[0][0]
		var now: float = ph.clock()
		var pick: Dictionary = {}
		for lp in Phenomena.prominences(sy, now):
			var ps: Dictionary = Phenomena.prominence_state(lp)
			var top0: float = Phenomena.prominence_point(lp, ps, 0.5, now).length() * float(pst0.r)
			if float(ps.life) > 0.9 and float(lp.p) + 6.0 / float(lp.dur) < 0.8 and int(lp.fate) == 0 and top0 > float(pst0.kill) + 60.0:
				pick = lp
				break
		if pick.is_empty():
			print("VARIETY BENCH prominence: no steady loop above the corona right now (skipped)")
		else:
			var s := await _spawn("Lancer", c + Vector3(0, 0, float(pst0.heat) * 3.0))
			var s2 := await _spawn("Lancer", c + Vector3(0, 0, -float(pst0.heat) * 3.0))
			for x in [s, s2]:
				_shields_up(x)
			var tot := func(x) -> float:
				if not is_instance_valid(x) or not _ok(x):
					return 0.0
				var t0: float = x.shield_hp
				for v in x.hp:
					t0 += v
				return t0
			var a0: float = tot.call(s)
			var b0: float = tot.call(s2)
			for k in 60:
				var pnow: float = ph.clock()
				var cur: Dictionary = {}
				for lp in Phenomena.prominences(sy, pnow):
					if lp.seed == pick.seed:
						cur = lp
				if cur.is_empty():
					break
				var pst: Dictionary = Phenomena.prominence_state(cur)
				var top: Vector3 = Phenomena.prominence_point(cur, pst, 0.5, pnow)
				var mid: Vector3 = ((cur.a as Vector3) + (cur.b as Vector3)).normalized()
				if _ok(s):
					_hold[s.ship_id] = Vector3.ZERO
					s.global_position = c + top * float(pst0.r)
				if _ok(s2):
					_hold[s2.ship_id] = Vector3.ZERO
					# Same height above the surface, on the far side of the star.
					s2.global_position = c - mid * top.length() * float(pst0.r)
				await get_tree().physics_frame
			var lost: float = a0 - tot.call(s)
			var lost2: float = b0 - tot.call(s2)
			_check("prominence", lost > lost2 + 100.0, "Lancer held at a loop's top 3 s lost %d HP (shields + parts); one at the same height on the far side lost %d" % [int(lost), int(lost2)])
			_gone(s)
			_gone(s2)

	# v0.15 guard (G: clouds "too perfectly spherical"): every cloud is lobed
	# (points inside its bounding sphere fall outside it), and what it does
	# follows the drawn lobes: a ship in a lobe is affected, one in a gap of
	# the same sphere is not.
	if _want("cloud_shape"):
		var n_cloud := 0
		var bad: Array = []
		for f in sy.features:
			if not CloudShape.is_cloud(f):
				continue
			n_cloud += 1
			var lobes: Array = CloudShape.lobes(f)
			var gaps := 0
			var rng := RandomNumberGenerator.new()
			rng.seed = 11
			for k in 400:
				var p := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * float(f.radius) * 0.7
				if p.length() < float(f.radius) * 0.7 and not CloudShape.inside(f, p):
					gaps += 1
			if lobes.size() < 5 or gaps < 40:
				bad.append("%s lobes %d gaps %d/400" % [f.kind, lobes.size(), gaps])
		if n_cloud > 0:
			_check("cloud_shape", bad.is_empty(), "%d clouds, all lobed with gaps inside their bounding sphere%s" % [n_cloud, "" if bad.is_empty() else ": " + ", ".join(bad)])
		# Effect follows the shape: nebulae hide by lobe, not by sphere.
		for f in sy.features:
			if not str(f.kind).begins_with("nebula_"):
				continue
			var fp: Vector3 = Gen.feature_pos(f, ph.clock())
			var lb: Dictionary = CloudShape.lobes(f)[0]
			var in_p: Vector3 = sy.offset + fp + (lb.c as Vector3)
			var gap_p := Vector3.INF
			var rng2 := RandomNumberGenerator.new()
			rng2.seed = 5
			for k in 400:
				var p := Vector3(rng2.randf_range(-1, 1), rng2.randf_range(-1, 1), rng2.randf_range(-1, 1)) * float(f.radius) * 0.8
				if p.length() < float(f.radius) * 0.8 and not CloudShape.inside(f, p):
					gap_p = sy.offset + fp + p
					break
			if gap_p == Vector3.INF:
				continue
			_check("cloud_effect", ph.nebula_at(in_p, sy.id) == f.kind and ph.nebula_at(gap_p, sy.id) != f.kind, "%s: inside a lobe -> '%s', in a gap of the same sphere -> '%s'" % [f.kind, ph.nebula_at(in_p, sy.id), ph.nebula_at(gap_p, sy.id)])
			break

	# v0.15 (G: wormholes need "some animation of you moving through"): a
	# ship flying into a mouth is drawn in, rides the throat for
	# Galaxy.WORM_TRANSIT s, and comes out of the far mouth moving on.
	# Run with --wormholes=1 --wormhole-kind=permanent.
	if _want("wormhole") and not galaxy.data.get("wormholes", []).is_empty():
		var w: Dictionary = galaxy.data.wormholes[0]
		var mouth: Vector3 = galaxy.to_world(w.a, w.pos_a)
		var far: Vector3 = galaxy.to_world(w.b, w.pos_b)
		# Under xvfb without --spectate: ride in my own ship and save frames
		# of the transit (--bench-shots=PREFIX).
		var shot_pre := ""
		for a2 in OS.get_cmdline_user_args():
			if a2.begins_with("--bench-shots="):
				shot_pre = a2.trim_prefix("--bench-shots=")
		var mine = arena.ships.get(int(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", -1)))
		var x
		var watch: bool = "--worm-watch" in OS.get_cmdline_user_args()
		if shot_pre != "" and mine != null and not watch:
			x = mine   # ride in my own ship: the rider's own camera
			x.global_position = mouth + Vector3(0, 0, 400.0)
			x.look_at(mouth, Vector3.UP)
		else:
			x = await _spawn("Lancer", mouth + Vector3(0, 0, 400.0), false)
			_hold.erase(x.ship_id)
			if watch and mine != null:
				# --worm-watch: my ship parked beside the mouth, looking at it
				# (what other players see when a ship goes in).
				mine.global_position = mouth + Vector3(600.0, 120.0, 500.0)
				mine.look_at(mouth + Vector3(0, 0, 200.0), Vector3.UP)
				_hold[mine.ship_id] = Vector3.ZERO

		x.set_meta("coast", true)
		x.velocity = Vector3(0, 0, -120.0)
		var t_in := -1.0
		var mid_ok := false
		var t0: float = ph.clock()
		for k in 200:
			await get_tree().physics_frame
			if not _ok(x):
				break
			if t_in < 0.0 and x.has_meta("worm"):
				t_in = ph.clock()
			if t_in > 0.0 and ph.clock() - t_in > Galaxy.WORM_TRANSIT * 0.3 and ph.clock() - t_in < Galaxy.WORM_TRANSIT * 0.45:
				mid_ok = x.global_position.distance_to(mouth) < 260.0   # still in the mouth, being drawn in
			if shot_pre != "" and t_in > 0.0 and k % 3 == 0:
				get_viewport().get_texture().get_image().save_png("%s_worm_%03d.png" % [shot_pre, k])
			if t_in > 0.0 and ph.clock() - t_in > Galaxy.WORM_TRANSIT * (1.05 if shot_pre != "" else 0.6):
				break
		await _wait(0.5)
		var out_d: float = x.global_position.distance_to(far) if _ok(x) else -1.0
		var sp: float = x.velocity.length() if _ok(x) else 0.0
		_check("wormhole", t_in > 0.0 and mid_ok and out_d > 0.0 and out_d < 1200.0 and sp > 10.0,
			"Lancer at 120 m/s into the mouth: transit started %s, held in the mouth mid-way %s, then %d m from the far mouth moving %.0f m/s" % [t_in > 0.0, mid_ok, int(out_d), sp])
		_gone(x)


	# v0.15 guard (G: "flew through a sun's branch as a Mosquito and did not
	# explode"): a fast pass through ANY drawn strand, at its farthest point
	# from the star (the flung ones included), harms; a Mosquito dies.
	if _want("prominence_pass") and Gen.star_of(sy).kind == "star":
		var pst0: Dictionary = ph.stars(sy)[0][1]
		var c: Vector3 = ph.stars(sy)[0][0]
		var rr: float = float(pst0.r)
		var tubes: Array = ph.prominence_tubes(sy, 0, ph.clock())
		var harmed := 0
		var dead := 0
		var tried := 0
		var far_r := 0.0
		for ti in tubes.size():
			var cur_t: Array = ph.prominence_tubes(sy, 0, ph.clock())
			if ti >= cur_t.size():
				break
			var tb: Dictionary = cur_t[ti]
			var pts: Array = tb.pts
			var kf := 1
			for k in range(1, pts.size() - 1):
				if (pts[k] as Vector3).length() > (pts[kf] as Vector3).length():
					kf = k
			var q: Vector3 = pts[kf]
			if q.length() * rr < float(pst0.kill) + 200.0:
				continue   # inside the corona anyway
			far_r = maxf(far_r, q.length())
			var tan: Vector3 = ((pts[kf + 1] as Vector3) - (pts[kf - 1] as Vector3)).normalized()
			var n: Vector3 = tan.cross(q.normalized()).normalized()
			var off: float = float(tb.ws[kf]) * rr + 400.0
			var x := await _spawn("Mosquito", c + q * rr - n * off)
			if x == null:
				continue
			_shields_up(x)
			tried += 1
			var h0 := 0.0
			for v in x.hp:
				h0 += v
			h0 += x.shield_hp
			await _wait(0.6)   # two ticks on this side
			if _ok(x):
				x.global_position = c + q * rr + n * off   # one tick later it is past the strand
			await _wait(1.5)
			var h1 := 0.0
			if _ok(x):
				for v in x.hp:
					h1 += v
				h1 += x.shield_hp
			else:
				dead += 1
			if h1 < h0 - 1.0:
				harmed += 1
			_gone(x)
		_check("prominence_pass", tried > 0 and harmed == tried and dead * 4 >= tried * 3, "Mosquito flung through %d drawn strands at their farthest point (up to %.1f star radii out): %d harmed, %d destroyed" % [tried, far_r, harmed, dead])

	# Rise time (vision 2026-12-16): no loop reaches 90% of its tallest
	# point in under PROM_MIN_RISE s of match time, and none lives shorter
	# than Phenomena.PROM_MIN_LIFE. Pure maths over every loop of three cycles.
	if _want("prominence_rise") and Gen.star_of(sy).kind == "star":
		const PROM_MIN_RISE := 10.0
		var quickest := INF
		var shortest := INF
		var looked := 0
		var t_now: float = ph.clock()
		var first: Array = Phenomena.prominences(sy, t_now, 0)
		for k in first.size():
			for cyc in 3:
				var lp0: Dictionary = Phenomena.prominences(sy, t_now + float(first[k].dur) * cyc, 0)[k]
				var t0: float = lp0.t0
				var dur: float = lp0.dur
				shortest = minf(shortest, dur)
				var heights: Array = []
				var tt := 0.0
				while tt <= dur:
					var lp: Dictionary = Phenomena.prominences(sy, t0 + tt + 0.001, 0)[k]
					var ps: Dictionary = Phenomena.prominence_state(lp)
					var top := 0.0
					for j in 9:
						top = maxf(top, Phenomena.prominence_point(lp, ps, j / 8.0, t0 + tt).length() - 1.0)
					heights.append(top)
					tt += 0.25
				var peak: float = heights.max()
				for i in heights.size():
					if heights[i] >= peak * 0.9:
						quickest = minf(quickest, i * 0.25)
						break
				looked += 1
		_check("prominence_rise", looked > 0 and quickest >= PROM_MIN_RISE and shortest >= Phenomena.PROM_MIN_LIFE, "%d loops over 3 cycles: quickest rise to 90%% of peak %.1f s (min %.0f), shortest life %.1f s (min %.0f)" % [looked, quickest, PROM_MIN_RISE, shortest, Phenomena.PROM_MIN_LIFE])
		# Eruptions (vision/art 2026-12-16: loops whipped across the view in
		# ~0.3 s): an erupting loop's fastest point moves at most
		# PROM_MAX_TIP star radii per second, and it reaches no farther than
		# PROM_MAX_REACH star radii above the surface (inside the heat band
		# and its warning). Same maths as the drawn tube and the harm.
		const PROM_MAX_TIP := 0.12   # the rise bench allows ~0.05 for a calm loop; an eruption may move ~2x that, never a whip
		var fastest := 0.0
		var farthest := 0.0
		var erupts := 0
		for k in first.size():
			for cyc in 4:
				var lp0: Dictionary = Phenomena.prominences(sy, t_now + float(first[k].dur) * cyc, 0)[k]
				if int(lp0.fate) == 0:
					continue
				erupts += 1
				var t0: float = lp0.t0
				var dur: float = lp0.dur
				var prev: Array = []
				var tt := 0.0
				while tt <= dur:
					var lp: Dictionary = Phenomena.prominences(sy, t0 + tt + 0.001, 0)[k]
					var ps: Dictionary = Phenomena.prominence_state(lp)
					var cur: Array = []
					for j in 17:
						cur.append(Phenomena.prominence_point(lp, ps, j / 16.0, t0 + tt))
					if float(ps.life) > 0.05:
						for j in 17:
							farthest = maxf(farthest, (cur[j] as Vector3).length() - 1.0)
							if not prev.is_empty():
								var spd: float = (cur[j] as Vector3).distance_to(prev[j]) / 0.1
								fastest = maxf(fastest, spd)
					prev = cur
					tt += 0.1
		var reach_max: float = Phenomena.PROM_MAX_REACH
		_check("prominence_erupt", erupts > 0 and fastest <= PROM_MAX_TIP and farthest <= reach_max, "%d eruptions: fastest point %.3f star radii/s (max %.2f), farthest %.2f star radii above the surface (max %.2f)" % [erupts, fastest, PROM_MAX_TIP, farthest, reach_max])

	# Hazard query for cruise (QA r8): a leg straight through the middle is
	# flagged, and the detour waypoints walk around it.
	if _want("hazard_query") and not galaxy.hazard_volumes(sys).is_empty():
		var hz: Array = galaxy.hazard_volumes(sys)[0]
		var c: Vector3 = hz[0]
		var a2: Vector3 = c + Vector3(1, 0, 0.2).normalized() * (float(hz[1]) + 3000.0)
		var b2: Vector3 = c - Vector3(1, 0, 0.2).normalized() * (float(hz[1]) + 3000.0)
		var flagged: bool = not galaxy.segment_hazard(a2, b2, 300.0, sys).is_empty()
		var at := a2
		var legs := 0
		var clean := true
		while legs < 8 and at.distance_to(b2) > 1.0:
			var w: Vector3 = galaxy.safe_detour(at, b2, 400.0, sys)
			if w.distance_to(c) < float(hz[1]):
				clean = false
			at = w
			legs += 1
		_check("hazard_query", flagged and clean and at.distance_to(b2) <= 1.0, "leg through %s (r %d m): flagged %s, detour reaches the far side in %d legs outside it: %s" % [hz[2], int(hz[1]), flagged, legs, clean])

	# Tangled space: hollows wrap, throats lead where they always lead, and
	# a bot that follows the lit throats reaches the far jump gate.
	if sy.has("tangle"):
		var tg: Dictionary = sy.tangle
		var hs: Array = tg.hollows
		var hub := -1
		for i in hs.size():
			if int(hs[i].gate) < 0:
				hub = i
				break
		if _want("tangle_wrap"):
			var h: Dictionary = hs[hub]
			var out := Vector3(0.3, 0.1, 1).normalized()
			var s := await _spawn("Dart", sy.offset + h.pos + out * (float(h.r) - 120.0))
			_hold[s.ship_id] = out * 40.0
			var before: Vector3 = s.global_position - sy.offset
			await _wait(6.0)
			var after: Vector3 = s.global_position - sy.offset if _ok(s) else before
			var hh: int = galaxy.hollow_at(sys, after)
			_check("tangle_wrap", hh == hub and (after - h.pos).dot(out) < 0.0, "Dart flew out of hollow %d's edge: now in hollow %d, on the %s side" % [hub, hh, "far" if (after - h.pos).dot(out) < 0.0 else "SAME"])
			_gone(s)
		if _want("tangle_throat"):
			var ok := true
			var lines := []
			for ti in tg.throats.size():
				var th: Dictionary = tg.throats[ti]
				if th.get("seed", false) == false and ti > 3:
					continue
				var h: Dictionary = hs[int(th.h)]
				var into: Vector3 = (th.pos - h.pos).normalized()
				var s := await _spawn("Dart", sy.offset + th.pos - into * (float(th.r) + 80.0))
				_hold[s.ship_id] = into * 40.0
				await _wait(4.0)
				var hh: int = galaxy.hollow_at(sys, s.global_position - sy.offset) if _ok(s) else -9
				var want_h: int = tg.throats[int(th.to)].h
				lines.append("%d->%d%s" % [int(th.h), hh, " (seed)" if th.get("seed", false) else ""])
				if hh != want_h:
					ok = false
				_gone(s)
			_check("tangle_throat", ok, "throats lead to their partner's hollow: %s" % ", ".join(lines))
			# A suit outside the hull comes along through a throat (QA r7).
			var hs0: Dictionary = hs[int(tg.throats[0].h)]
			var th0: Dictionary = tg.throats[0]
			var into0: Vector3 = (th0.pos - hs0.pos).normalized()
			var sc := await _spawn("Dart", sy.offset + th0.pos - into0 * (float(th0.r) + 80.0))
			var saved = arena.evas
			var suit_rel := Vector3(0, 25, 30)
			arena.evas = {999: {"pos": sc.global_transform * suit_rel, "vel": Vector3.ZERO, "team": sc.team, "from": sc.ship_id}}
			var old_xf: Transform3D = sc.global_transform
			sc.global_position += Vector3(0, 5000, 0)
			galaxy._carry_along(sc, old_xf)
			var moved: Vector3 = arena.evas[999].pos
			arena.evas = saved
			_check("tangle_suit", (sc.global_transform.affine_inverse() * moved).distance_to(suit_rel) < 0.5, "a crewman on EVA 40 m off the hull moves with the ship (offset kept)")
			_gone(sc)
		if _want("tangle_route"):
			var gates: Array = sy.links
			var a: int = gates[0]
			var b: int = gates[1] if gates.size() > 1 else gates[0]
			var start: Vector3 = galaxy.jump_point(sys, a)
			var inward: Vector3 = (sy.offset - start).normalized()
			var s := await _spawn("Lancer", start + inward * 350.0, false)
			_hold.erase(s.ship_id)
			_shields_up(s)
			var goal: Vector3 = galaxy.jump_point(sys, b)
			s.set_meta("steer_to", goal)
			var hp0 := _hp(s)
			var t0: float = arena.match_rules.clock
			var hops := 0
			var last_h: int = galaxy.hollow_at(sys, s.global_position - sy.offset)
			var seen: Array = [last_h]
			while _ok(s) and arena.match_rules.clock - t0 < 300.0 and s.global_position.distance_to(goal) > 500.0:
				await get_tree().physics_frame
				var hh: int = galaxy.hollow_at(sys, s.global_position - sy.offset)
				if hh >= 0 and hh != last_h:
					hops += 1
					last_h = hh
					seen.append(hh)
				if OS.has_environment("BENCH_DEBUG") and Engine.get_physics_frames() % 100 == 0:
					var nv: Vector3 = galaxy.nav_local(s.global_position, goal)
					print("  t %d h %d pos %s nav %s d %d v %d" % [int(arena.match_rules.clock - t0), hh, str((s.global_position - sy.offset).round()), str((nv - sy.offset).round()), int(s.global_position.distance_to(nv)), int(s.velocity.length())])
			var took: float = arena.match_rules.clock - t0
			var arrived: bool = _ok(s) and s.global_position.distance_to(goal) <= 500.0
			_check("tangle_route", arrived, "bot Lancer from gate %s to gate %s by the lit throats: %s in %d s, hollows %s, hull %d -> %d" % [galaxy.system(a).name, galaxy.system(b).name, "arrived" if arrived else "LOST", int(took), str(seen), hp0, _hp(s)])
			_gone(s)
		if _want("tangle_funky"):
			# Funnels: sibling mouths, each down its own tunnel into the same
			# hollow at a different spot. Exit-only mouths: the endless stairs.
			var ths2: Array = tg.throats
			var lines2 := []
			var ok2 := true
			var exits := {}
			for ti in ths2.size():
				var th: Dictionary = ths2[ti]
				if not (th.get("funnel", false) or th.get("exit_only", false)):
					continue
				var h: Dictionary = hs[int(th.h)]
				var into: Vector3 = (th.pos - h.pos).normalized()
				var s := await _spawn("Dart", sy.offset + th.pos - into * (float(th.r) + 80.0))
				_hold[s.ship_id] = into * 40.0
				await _wait(4.0)
				var at: Vector3 = s.global_position - sy.offset if _ok(s) else Vector3.INF
				var hh: int = galaxy.hollow_at(sys, at) if _ok(s) else -9
				var ex: Dictionary = ths2[int(th.to)]
				var near_exit: bool = at.distance_to(ex.pos) < 400.0
				if th.get("exit_only", false):
					lines2.append("stairs %d: back in %d next to the same mouth %s" % [ti, hh, near_exit])
					ok2 = ok2 and hh == int(th.h) and near_exit
				else:
					lines2.append("funnel %d: %d->%d at exit %d %s" % [ti, int(th.h), hh, int(th.to), near_exit])
					ok2 = ok2 and hh == int(ex.h) and near_exit
					exits[int(th.to)] = true
				_gone(s)
			_check("tangle_funky", ok2 and not lines2.is_empty(), "; ".join(lines2) if not lines2.is_empty() else "no funnel in this tangle")
			# Curved rooms: the same push covers less ground near a hyperbolic
			# rim, more near a spherical one.
			var curves := []
			var ok3 := true
			for want in ["hyperbolic", "spherical"]:
				for hi in hs.size():
					if str(hs[hi].get("curve", "flat")) != want:
						continue
					var h: Dictionary = hs[hi]
					var p0: Vector3 = sy.offset + h.pos + Vector3(1, 0, 0) * float(h.r) * 0.7
					var s := await _spawn("Dart", p0)
					_hold[s.ship_id] = Vector3(0, 0, 30.0)
					var a0: Vector3 = s.global_position
					await _wait(3.0)
					var ratio: float = (s.global_position - a0).length() / 90.0 if _ok(s) else 0.0
					curves.append("%s x%.2f" % [want, ratio])
					ok3 = ok3 and (ratio < 0.85 if want == "hyperbolic" else ratio > 1.15)
					_gone(s)
					break
			_check("tangle_curve", ok3 and not curves.is_empty(), "30 m/s for 3 s at 70%% of the radius: %s" % ", ".join(curves))
			# Radar echoes: a ship shows its hollow's echo count of times.
			var echo_lines := []
			var ok4 := true
			var probe := await _spawn("Dart", sy.offset + hs[hub].pos)
			for hi in hs.size():
				probe.global_position = sy.offset + hs[hi].pos + Vector3(0, 0, 50)
				var e = galaxy.contact_echoes(sy.offset + hs[hub].pos, probe)
				var n: int = -1 if e == null else (e as Array).size()
				echo_lines.append("%d:%d" % [hi, n])
				ok4 = ok4 and n == int(hs[hi].echo)
			_check("tangle_echo", ok4, "copies on radar per hollow %s" % ", ".join(echo_lines))
			_gone(probe)
		if _want("tangle_vine"):
			var h: Dictionary = hs[hub]
			var vn: Array = h.vines[0] if not h.vines.is_empty() else []
			if vn.is_empty():
				_check("tangle_vine", false, "hub hollow has no vines")
			else:
				var mid: Vector3 = sy.offset + h.pos + (vn[0] as Vector3).lerp(vn[1], 0.5)
				var side: Vector3 = ((vn[1] as Vector3) - (vn[0] as Vector3)).cross(Vector3.UP).normalized()
				var s := await _spawn("Dart", mid + side * (float(vn[2]) + 150.0))
				s.global_position = mid + side * (float(vn[2]) + s.radius + 30.0)
				_hold.erase(s.ship_id)
				s.velocity = -side * 25.0
				var hp0 := _hp(s)
				await _wait(5.0)
				var blocked: bool = not _ok(s) or (s.global_position - mid).dot(side) > 0.0
				_check("tangle_vine", blocked and _hp(s) < hp0, "Dart driven into a thorn vine at 25 m/s: %s, hull %d -> %d" % ["stopped" if blocked else "PASSED THROUGH", hp0, _hp(s)])
				_gone(s)
	# Lone hole (G): caught for good, and no jump opens inside.
	if _want("lone") and galaxy.is_lone_hole(sys):
		var s := await _spawn("Lancer", sy.offset + Vector3(0, 0, Gen.radius_of(sy) * 0.8), false)
		_hold.erase(s.ship_id)
		var why: String = galaxy.jump_allowed(s) if _ok(s) else "dead"
		var d0: float = (s.global_position - sy.offset).length()
		await _wait(5.0)
		var d1: float = (s.global_position - sy.offset).length() if _ok(s) else 0.0
		_check("lone_hole", why.find("lets nothing out") >= 0 and d0 - d1 > 150.0, "Lancer at the rim: jump says '%s'; pulled %d m in 5 s" % [why, int(d0 - d1)])
		_gone(s)
	# Thrown rock: who sits still is hit and swept out, who flies outward only
	# rides, a gap and the lee of a world are safe, the hull always lives.
	if _want("thrown") and RockRing.here(sy):
		ph._events["%d:erupt" % sy.id] = {"next": 1.0e9, "warned": false}   # only the ones thrown here
		var now: float = ph.clock()
		var R := Gen.radius_of(sy)
		ph._throw.rpc(int(sy.id), now)
		var gap: float = RockRing.gaps(sy, now)[0]
		var bear := func(a: float) -> Vector3: return Vector3(cos(a), 0, sin(a))
		var at := gap + RockRing.GAP + 0.3
		while RockRing.misses(sy, now, bear.call(at) * R * 0.3, now) or RockRing.misses(sy, now, bear.call(at + 0.12) * R * 0.3, now):
			at += 0.1
		var sits := await _spawn("Dart", sy.offset + bear.call(at) * R * 0.3, false)
		var rides := await _spawn("Dart", sy.offset + bear.call(at + 0.12) * R * 0.3)
		var safe := await _spawn("Dart", sy.offset + bear.call(gap) * R * 0.3)
		_hold[rides.ship_id] = bear.call(at + 0.12) * RockRing.speed(sy) * 0.15
		var h0 := _hp(sits)
		var line := RockRing.line(galaxy, sits)
		await _wait(RockRing.CROSS * 0.3 + 2.5)
		var held := RockRing.line(galaxy, sits)
		await _wait(RockRing.CROSS * 0.6)
		var out := func(s) -> float: return (s.global_position - sy.offset).length() / R if _ok(s) else 0.0
		_check("thrown", _hp(sits) < h0 and _hp(sits) > 0 and out.call(sits) > 0.8 and _hp(rides) == h0 and out.call(rides) > 0.8 and _hp(safe) == h0 and out.call(safe) < 0.35,
			"hull %d%%: sitting %d%% swept to %.2f R, riding %d%% to %.2f R, in the gap %d%% at %.2f R" % [h0, _hp(sits), out.call(sits), _hp(rides), out.call(rides), _hp(safe), out.call(safe)])
		_check("thrown_line", line.begins_with("THROWN ROCK IN") and RockRing.soon(line) and held.ends_with("outward"), "'%s', then '%s'" % [line, held])
		var worst := 1.0
		for name in ["Dart", "Lancer", "Vanguard"]:   # flying in against it, as fast as it hits
			var v := await _spawn(name, sy.offset + bear.call(at) * R * 0.5)
			_hold[v.ship_id] = -bear.call(at) * RockRing.speed(sy) * 3.0
			ph._throw.rpc(int(sy.id), ph.clock() - RockRing.CROSS * 0.48)
			await _wait(2.0)
			worst = minf(worst, _hp(v) / 100.0)
			_gone(v)
		_check("thrown_against", worst > 0.0 and worst < 1.0, "flying in against it, the worst hull left is %d%%" % int(worst * 100.0))
		for s in [sits, rides, safe]:
			_gone(s)
	# A lump of the halo fills a resting ship; a collapse empties it for a minute.
	if _want("halo") and "boson" in t.effects:
		var lump: Dictionary = sy.features.filter(func(f): return str(f.kind) == "boson_cloud")[0]
		var s := await _spawn("Vanguard", sy.offset + (lump.pos as Vector3))
		_shields_up(s)
		s.shield_arc_hp[0] = 20.0
		s._arc_delay[0] = 99.0
		await _wait(5.0)
		var filled: float = s.shield_arc_hp[0]
		ph._empty_halo.rpc(int(sy.id), ph.clock())
		await _wait(5.0)
		var gone: bool = not CloudShape.inside(lump, Vector3.ZERO)
		await _wait(ph.HALO_GONE)
		_check("halo", filled > 40.0 and gone and CloudShape.inside(lump, Vector3.ZERO), "an arc at 20 HP, 5 s later %d; after the collapse the lump is %s, a minute later it is back" % [filled, "gone" if gone else "STILL THERE"])
		_gone(s)
	# The merger tears the gas ring, the devourer's stream swells and runs dry.
	if _want("gas") and WindArm.of(sy).get("arm", {}).has("gas") and sy.type in ["merging_bh", "devourer"]:
		var a: Dictionary = WindArm.of(sy).arm
		var share := func(tm: float) -> float:
			var n := 0
			for k in 720:
				for m in 20:
					n += int(WindArm.at(a, Vector3(cos(TAU * k / 720.0), 0, sin(TAU * k / 720.0)) * Gen.radius_of(sy) * (0.05 + 0.04 * m), tm) > 0.5)
			return n / 14400.0
		if a.has("burst_at"):
			var before: float = share.call(float(a.burst_at) - 1.0)
			var after: float = share.call(float(a.burst_at) + 20.0)
			_check("gas_torn", after < before * 0.75 and after > before * 0.25, "gas over %d%% of the plane, %d%% after the merger" % [int(before * 100), int(after * 100)])
		else:
			var early: float = share.call(0.0)
			var fed: float = share.call(float(a.dry_at) - 1.0)
			var dry: float = share.call(float(a.dry_at) + ph.DEVOUR_SWALLOW)
			_check("gas_feeds", fed > early * 1.15 and dry == 0.0, "gas over %.1f%% of the plane, %.1f%% once it has eaten all, then %.1f%%" % [early * 100, fed * 100, dry * 100])
	# Boson star: power inside; the bosenova hurts what is inside.
	if _want("boson") and "boson" in t.effects:
		var s := await _spawn("Lancer", sy.offset + Vector3(0, 0, 800.0))
		_shields_up(s)
		if _ok(s):
			s.damage_shield(150.0, 0)
		var a0: float = s.shield_arc_hp[0] if _ok(s) else 0.0
		await _wait(4.0)
		var a1: float = s.shield_arc_hp[0] if _ok(s) else 0.0
		_check("boson_power", a1 > a0 + 30.0, "Lancer inside with its shield up, 4 s: arc %d -> %d HP" % [a0, a1])
		var far := await _spawn("Lancer", sy.offset + Vector3(0, 0, 6000.0))
		var h0 := _hp(s)
		var hf := _hp(far)
		ph._events["%d:bosenova" % sy.id] = {"next": arena.match_rules.clock + 1.0, "warned": true}
		await _wait(3.0)
		_check("bosenova", _hp(s) < h0 and _hp(far) == hf, "bosenova: ship inside %d%% -> %d%%, ship 6 km out %d%% -> %d%%" % [h0, _hp(s), hf, _hp(far)])
		_gone(s)
		_gone(far)
	# Merging holes: they close in, merge (GW burst), and the new hole drifts.
	if _want("merge") and sy.has("merge_at"):
		var tc: float = float(sy.merge_at)
		var sep0: float = (Gen.binary_pos(sy, 0.0)[0] - Gen.binary_pos(sy, 0.0)[1]).length()
		var sep9: float = (Gen.binary_pos(sy, tc * 0.95)[0] - Gen.binary_pos(sy, tc * 0.95)[1]).length()
		var near := await _spawn("Lancer", sy.offset + Vector3(0, 0, 5000.0))
		var far := await _spawn("Lancer", sy.offset + Vector3(0, 0, Gen.radius_of(sy) * 0.9))
		_shields_up(near)
		var hn := _hp(near)
		var hf := _hp(far)
		sy.merge_at = arena.match_rules.clock + 1.0
		await _wait(3.0)
		var one: bool = ph.stars(sy).size() == 1
		var p1: Vector3 = Gen.binary_pos(sy, arena.match_rules.clock + 60.0)[0]
		_check("merger", sep9 < sep0 * 0.6 and one and _hp(near) < hn and _hp(near) <= _hp(far) and p1.length() > 100.0,
			"separation %d -> %d m at 95%%; merged: one hole %s; near ship %d%% -> %d%%, far %d%% -> %d%%; hole 60 s later %d m from centre" % [sep0, sep9, one, hn, _hp(near), hf, _hp(far), int(p1.length())])
		_gone(near)
		_gone(far)
	# One part is eaten and nothing more comes in (shield up, or out of the wind):
	# how many ships live, and how long the others have.
	# A home that has turned, full wind: how long a crewed ship lives with its first
	# shield to the star, and with it turned away.
	# The field that turns with its star: how long do all six pieces take, and does the miner live?
	if only == "strange_mine":
		StrangeField.FLAG = true
		ph.seed_system(sy.id, 1)
		ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * 0.97
		await _wait(1.0)
		var f: Dictionary = ph.strange_field
		for n in ["Gleaner", "Prospector", "Reclaimer"]:
			for i in f.rocks:   # whole again for each
				arena.rock_info[i].amount = float(f.rocks[i])
				arena.economy.asteroids.renew(i)
			var first: Vector3 = arena.rocks[f.rocks.keys()[0]][0]
			var m := await _spawn(n, first + Vector3(0, 0, 200), false)
			_shields_up(m)
			var t0: float = ph.clock()
			var way := 0.0
			var at: Vector3 = first
			var done := []
			for i in f.rocks:
				var c: Vector3 = arena.rocks[i][0]
				way += at.distance_to(c) / maxf(float(m.own_top), 5.0)
				at = c
				var t1: float = ph.clock()
				while _ok(m) and ph.clock() - t1 < 90.0 and Storage.current.count(m, "strange_matter") < done.size() + 1:
					ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * 0.97
					m.global_position = c + Vector3(0, 0, float(arena.rocks[i][1]) + m.radius + 25.0)
					m.global_basis = Basis.IDENTITY
					m.velocity = Vector3.ZERO
					await get_tree().physics_frame
				done.append(roundi(ph.clock() - t1))
			print("STRANGE MINE %s: %s, seconds a piece %s, %d aboard, all %d s and some %d s of way between the rocks; bitten %s; %d mining lasers" % [n, "whole" if _ok(m) else "LOST", done, Storage.current.count(m, "strange_matter") if _ok(m) else -1, ph.clock() - t0, way, ph.eaten.has(m.ship_id), m.types.count("mining")])
			if is_instance_valid(m):
				_gone(m)
	if only == "wind_jump":   # no shield left in the wind: SPACE held so many seconds after the count began
		ph.seed_system(int(sy.id), -1)
		ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * 0.97
		var fly: Array = []
		for design: String in DesignLib.names():
			if fly.size() >= 15:
				break
			for press: float in [1.0, 3.0, 4.5]:
				var s := await _spawn(design, sy.offset + Vector3(Gen.radius_of(sy) * 0.8, 900.0 + fly.size() * 600.0, 0))
				if ShipSystems.can_jump_size(s) != "" or s.shield_mods.is_empty():
					_gone(s)
					break
				arena.economy.jumps_left[s.ship_id] = 2
				s.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": -s.global_basis.z, "move": Vector3(0, 0, -1), "volley": 0, "ejump": 0})
				fly.append({"s": s, "n": design, "press": press, "began": -1.0, "out": -1.0, "bit": -1.0, "hold": s.global_position, "note": ""})
		while fly.any(func(p): return p.out < 0.0 and p.bit < 0.0):
			ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * 0.97
			await get_tree().physics_frame
			for p in fly:
				if p.out >= 0.0 or p.bit >= 0.0:
					continue
				var s: Node = p.s
				if not _ok(s) or ph.eaten.has(s.ship_id):
					p.bit = ph.clock() - p.began
					continue
				if arena.galaxy.ship_system(s) != int(sy.id):
					p.out = ph.clock() - p.began
					continue
				for i in s.shield_arc_hp.size():
					s.shield_arc_hp[i] = 0.0
					s._arc_delay[i] = 8.0   # shot down
				if p.began < 0.0 and ph.bite_in(s.ship_id) >= 0.0:
					p.began = ph.clock()
				if p.began >= 0.0 and ph.clock() - p.began >= p.press:
					s.get_meta("dev_helm").ejump = 1
				p.note = s.jump_note if s.jump_note != "" else p.note
		for p in fly:
			print("WIND JUMP %s, SPACE at %.1f s: %s %s" % [p.n, p.press, "OUT after %.1f s" % p.out if p.out >= 0.0 else "BITTEN after %.1f s" % p.bit, p.note])
		_check("wind_jump", not fly.is_empty() and fly.all(func(p): return p.out >= 0.0), "%d of %d out of the wind before the bite" % [fly.filter(func(p): return p.out >= 0.0).size(), fly.size()])
	if only == "wind_reboot":
		# A shield shot down in the wind with a full battery comes back, whenever it fell
		# (QA, 29 Dec: 2 of 5 fell again at once, for good).
		ph.seed_system(int(sy.id), -1)
		var hit: Array = []
		for k in 12:
			var s := await _spawn(["Shell", "Vanguard"][k % 2], sy.offset + Vector3(Gen.radius_of(sy) * 0.8, 900.0, k * 900.0))
			s.set_meta("lab_crew", "hostile")
			_face_star(s, sy, 0)
			_shields_up(s)
			hit.append({"s": s, "at": s.global_transform, "back": -1.0, "falls": 0, "up": false, "left": 8.0 + k * 0.05})
		for p in hit:
			for a in p.s.shield_arc_hp.size():
				p.s.shield_arc_hp[a] = 0.0
				p.s._arc_delay[a] = p.left
		var t0: float = ph.clock()
		while ph.clock() - t0 < 40.0:
			ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * 0.97
			await get_tree().physics_frame
			for p in hit:
				if not _ok(p.s):
					continue
				p.s.global_transform = p.at
				var best: float = Array(p.s.shield_arc_hp).max()
				if p.up and best <= 0.0:
					p.falls += 1
				p.up = best > 0.0
				if p.back < 0.0 and best > 50.0:
					p.back = ph.clock() - t0
		_check("wind_reboot", hit.all(func(p): return _ok(p.s) and p.back >= 0.0 and p.back < 12.0 and p.falls == 0), "shot down in the wind, battery full, 12 moments: over 50 HP again after %s s, fell again %s times" % [hit.map(func(p): return snappedf(p.back, 0.1)), hit.map(func(p): return p.falls)])
		for p in hit:
			_gone(p.s)
		ph.seeds.erase(sy.id)
	if only == "wind_shield":
		ph.seed_system(int(sy.id), -1)
		ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * 0.97   # (no burst yet)
		var all: Array = []
		for design: String in ["Shell", "Vanguard", "Reclaimer", "Watchtower", "Citadel"]:
			for away: bool in [false, true]:
				var s := await _spawn(design, sy.offset + Vector3(Gen.radius_of(sy) * 0.8, 900.0, all.size() * 900.0))
				s.set_meta("lab_crew", "hostile")   # a whole crew of its own, at the helm nobody turns it
				_face_star(s, sy, 0)
				if away:
					s.global_transform.basis = Basis(Vector3.UP, PI) * s.global_transform.basis
				_shields_up(s)
				all.append({"s": s, "at": s.global_transform, "n": "%s, %s" % [design, "turned away" if away else "to the star"], "bit": -1, "low": 1.0e9, "end": -1, "pool": []})
		var from: float = ph.clock()
		while ph.clock() - from < 180.0:
			ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * 0.97
			await get_tree().physics_frame
			for p in all:
				var secs := roundi(ph.clock() - from)
				if not _ok(p.s):
					p.end = secs if p.end < 0 else p.end
					continue
				p.s.global_transform = p.at
				p.low = minf(p.low, Array(p.s.shield_arc_hp).max())
				if secs % 30 == 0 and p.pool.size() <= secs / 30:
					p.pool.append(Array(p.s.shield_arc_hp).map(func(v): return roundi(v)))
				if p.bit < 0 and int(p.s.get_meta("strange_hits", 0)) > 0:
					p.bit = secs
		_check("wind_shield", all.all(func(p): return _ok(p.s) and p.bit < 0), "five kinds of ship, to the star and turned away, full crew: %d of %d whole after 180 s of full wind" % [all.filter(func(p): return _ok(p.s) and p.bit < 0).size(), all.size()])
		# Its shield shot down, and one nobody brings a battery to: both are bitten.
		var down := await _spawn("Shell", sy.offset + Vector3(Gen.radius_of(sy) * 0.8, 3000.0, 0))
		var dry := await _spawn("Shell", sy.offset + Vector3(Gen.radius_of(sy) * 0.8, 3000.0, 900))
		_shields_up(down)
		_shields_up(dry)
		_bare[down.ship_id] = true
		var ends := [-1, -1]
		from = ph.clock()
		while ph.clock() - from < 120.0 and ends.min() < 0:
			ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * 0.97
			await get_tree().physics_frame
			for k in 2:
				var s: Node = [down, dry][k]
				if ends[k] < 0 and (not _ok(s) or int(s.get_meta("strange_hits", 0)) > 0):
					ends[k] = roundi(ph.clock() - from)
				if k == 1 and _ok(s):
					s.store[s.shield_mods[0]] = 0.0
		_check("wind_bare", ends[0] >= 0 and ends[1] >= 30, "shield down: bitten after %d s; no battery: after %d s" % ends)
		_gone(down)
		_gone(dry)
		# What it costs: battery segments spent in 60 s, whoever refills them.
		for n in ["Ranger", "Vanguard"]:
			var c := await _spawn(n, sy.offset + Vector3(Gen.radius_of(sy) * 0.8, 3000.0, 1800))
			_shields_up(c)
			var spent := 0.0
			var was := {}
			from = ph.clock()
			while ph.clock() - from < 60.0 and _ok(c):
				ph.seeds[sy.id].at = ph.clock() - float(ph.seeds[sy.id].dur) * 0.97
				await get_tree().physics_frame
				for i in c.shield_mods:
					spent += maxf(0.0, float(was.get(i, c.store[i])) - c.store[i])
					was[i] = c.store[i]
			print("WIND COST %s: %d shields, %.1f battery segments in 60 s, holds %s" % [n, c.shield_mods.size(), spent, str(Array(c.shield_mods).map(func(i): return c.store_max[i]))])
			_gone(c)
		for p in all:
			print("WIND SHIELD %s: bitten %s, lost %s, best arc at least %d, arcs every 30 s %s" % [p.n, "never" if p.bit < 0 else "%d s" % p.bit, "never" if p.end < 0 else "%d s" % p.end, roundi(p.low), p.pool])
			_gone(p.s)
		ph.seeds.erase(sy.id)
	if only == "one_bite":
		for design: String in ["Dart", "Gleaner", "Ranger", "Shell", "Vanguard"]:
			var ships: Array = []
			for k in 8:
				ships.append(await _spawn(design, sy.offset + Vector3(Gen.radius_of(sy) * 0.8 + k * 400.0, 900.0, 0)))
			var from: float = ph.clock()
			for s in ships:
				ph._infect(s, s.global_position + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 5000.0)
			var ends: Array = []
			while ph.clock() - from < 150.0:
				await _wait(1.0)
				while ends.size() < ships.filter(func(s): return not _ok(s)).size():
					ends.append(roundi(ph.clock() - from))
			print("ONE BITE %s: %d of 8 live, hulls %s, the others lost after %s s" % [design, 8 - ends.size(), ships.filter(func(s): return _ok(s)).map(func(s): return _hp(s)), ends])
			for s in ships:
				_gone(s)
	# Strange seed: about 7 minutes; hidden until an ally sees it or the star turns.
	if _want("seed") and int(galaxy.data.teams) > 0:
		var other := -1
		for o in galaxy.data.systems:
			if o.id != sys and not galaxy.is_lone_hole(o.id):
				other = o.id
				break
		var os: Dictionary = galaxy.system(other)
		ph.seed_system(other, -1)
		await _wait(1.0)
		var dur: float = float(ph.seeds[other].dur)
		# Hidden from every team that has no ship there (teams at home see it).
		var present: Array = ph._ships_in(os).map(func(x): return x.team)
		var hidden := true
		for tm in range(int(galaxy.data.teams)):
			if not tm in present and ph.seed_seen.has("%d:%d" % [tm, other]):
				hidden = false
		ph.seeds[other].at = arena.match_rules.clock - dur * 0.65
		await _wait(1.0)
		var all_seen := true
		for tm in range(int(galaxy.data.teams)):
			all_seen = all_seen and ph.seed_seen.has("%d:%d" % [tm, other])
		_check("strange_seed", dur > 240.0 and dur < 700.0 and hidden and all_seen and "strangelets" in ph.effects(os),
			"seed in %s (%d km): %.1f min; hidden at first %s; at 65%% every team told %s, strangelet wind %s" % [os.name, int(Gen.radius_of(os) / 500.0), dur / 60.0, hidden, all_seen, "strangelets" in ph.effects(os)])
		ph.seeds.erase(other)
	if _want("binary") and st.binary > 0.0 and st.kind == "hole" and not ph.merged(sy):
		var hs: Array = ph.stars(sy)
		_check("binary_holes", hs.size() == 2 and (hs[0][0] as Vector3).distance_to(hs[1][0]) > 500.0, "%d holes, %d m apart" % [hs.size(), int((hs[0][0] as Vector3).distance_to(hs[-1][0]))])
	if _want("wide") and sy.type == "wide_binary":
		var cf: Dictionary = sy.features.filter(func(f): return f.kind == "companion")[0]
		var p0: Vector3 = Gen.feature_pos(cf, 0.0)
		var hs: Array = ph.stars(sy)
		var c2: Vector3 = hs[-1][0]
		var s := await _spawn("Dart", c2 + Vector3(0, 0, (float(cf.kill) + float(cf.heat)) * 0.5))
		await _wait(15.0)
		_check("second_sun", hs.size() == 2 and p0.distance_to(Gen.feature_pos(cf, 1200.0)) < 1.0 and p0.length() > Gen.radius_of(sy) * 0.45 and (not _ok(s) or _hp(s) < 95),
			"second sun %d m out, still after 20 min: %s; Dart 15 s in its heat band: %s" % [int(p0.length()), p0.distance_to(Gen.feature_pos(cf, 1200.0)) < 1.0, "%d%%" % _hp(s) if _ok(s) else "destroyed"])
		_gone(s)
	if _want("wind") and ("wind" in t.effects or "push" in t.effects or "pull" in t.effects):
		# Away from any companion star (its own pull would confound this).
		var away := Vector3(0, 0, 1)
		for f in sy.features:
			if f.kind == "companion":
				away = -Gen.feature_pos(f, arena.match_rules.clock).normalized()
		var s := await _spawn("Lancer", sy.offset + away * (maxf(st.heat, 2000.0) + 2500.0), false)
		s.set_meta("coast", true)
		var d0: float = (s.global_position - sy.offset).length()
		await _wait(10.0)
		var d1: float = (s.global_position - sy.offset).length() if _ok(s) else -1.0
		var want_out: bool = "pull" not in t.effects
		_check("drift", (d1 > d0 + 3.0) if want_out else (d1 < d0 - 3.0 or d1 < 0.0), "unpowered Lancer 10 s: %d m -> %d m from the centre (%s)" % [int(d0), int(d1), "outward" if want_out else "inward"])
		_gone(s)

	for fi in sy.features.size():
		var f: Dictionary = sy.features[fi]
		var fp: Vector3 = sy.offset + Gen.feature_pos(f, arena.match_rules.clock)
		match f.kind:
			"ion_storm":
				if not _want("storm"):
					continue
				var s := await _spawn("Lancer", fp)
				var ions := 0
				for k in 30:
					if not _ok(s):
						break
					_hold[s.ship_id] = Vector3.ZERO
					s.global_position = sy.offset + Gen.feature_pos(f, arena.match_rules.clock)
					await _wait(1.0)
					for v in s.ion_t:
						if v > 0.0:
							ions += 1
							break
				_check("storm", ions >= 5, "Lancer 30 s in an ion storm: %d of 30 s with a part switched off, hull %d%%" % [ions, _hp(s)])
				_gone(s)
			"strangelet":
				if not _want("strange") or _strange_done:
					continue
				_strange_done = true
				# Shielded and flying into the flux with a shield ahead: no contact.
				ph.bench_no_wind = true
				var s := await _spawn("Vanguard", fp)
				_shields_up(s)
				var arc := _front_arc(s)
				var sh0: float = s.shield_hp if _ok(s) else 0.0
				var drained := 0.0
				for k in 10:
					if not _ok(s) or arc < 0:
						break
					var fwd: Vector3 = (s.global_transform.basis * s.arc_dir(arc)).normalized()
					_hold[s.ship_id] = fwd * 30.0
					s.global_position = sy.offset + Gen.feature_pos(f, arena.match_rules.clock)
					var before: float = s.shield_arc_hp[arc]
					await _wait(1.0)
					drained += maxf(before - s.shield_arc_hp[arc], 0.0)
				var rot: Array = range(int(s.get_meta("strange_hits", 0))) if _ok(s) else ["dead"]
				_check("strange_shield", arc >= 0 and rot.is_empty() and drained > 50.0, "Vanguard 10 s in strangelets behind a shield: %d parts rotting, shield took %d HP (shield %d at start)" % [rot.size(), drained, sh0])
				_gone(s)
				# Same cloud, shields knocked out: parts convert.
				s = await _spawn("Lancer", fp)
				_bare[s.ship_id] = true
				for k in 20:
					if not _ok(s):
						break
					s.global_position = sy.offset + Gen.feature_pos(f, arena.match_rules.clock)
					await _wait(1.0)
				rot = range(int(s.get_meta("strange_hits", 0))) if _ok(s) else ["dead"]
				_bare.erase(s.ship_id)
				_check("strange_bare", rot.size() > 0, "Lancer 20 s in strangelets, shields down: %d parts touched, hull %d%%" % [rot.size(), _hp(s)])
				_gone(s)
				ph.bench_no_wind = false
				# Carried strange matter: contained while a shield is up, eats the hold when none is.
				var hauler := _shield_hauler()
				ph.bench_no_wind = true
				s = await _spawn(hauler, sy.offset + Vector3(0, 0, Gen.radius_of(sy) * 0.7))
				_shields_up(s)
				var put := 0.0
				if _ok(s) and Storage.current != null:
					# Not an economy item yet (economy thread): write the hold directly.
					Storage.current.store(s.ship_id)["strange_matter"] = 40.0
					put = Storage.current.count(s, "strange_matter")
				var sh_a: float = Array(s.shield_arc_hp).reduce(func(x, y): return x + y, 0.0) if _ok(s) else 0.0
				await _wait(10.0)
				var held: bool = _ok(s) and float(s.get_meta("contain_paid", 0.0)) > 0.0
				var rot_up: Array = range(int(s.get_meta("contain_hits", 0))) if _ok(s) else ["dead"]
				if _ok(s):
					_bare[s.ship_id] = true
				await _wait(30.0)
				if _ok(s):
					_bare.erase(s.ship_id)
				var rot_dn: Array = range(int(s.get_meta("contain_hits", 0))) if _ok(s) else ["doomed"]
				_check("strange_hold", put > 0.0 and rot_up.is_empty() and rot_dn.size() > 0, "%s holding %d strange matter: shield paid upkeep %s, %d cargo parts rotting with shields, %d after 30 s without" % [hauler, put, held, rot_up.size(), rot_dn.size()])
				_gone(s)
			"antimatter":
				if not _want("antimatter"):
					continue
				var s := await _spawn("Lancer", fp + Vector3(250, 0, 0))
				var h0 := _hp(s)
				var body: Array = []
				for b in ph.bodies_near(fp):
					if b[3] == "antimatter":
						body = b
				ph.body_shot(body, fp)
				await _wait(1.0)
				_check("antimatter", _hp(s) < h0 - 10, "Lancer 250 m from a shot antimatter knot: %d%% -> %d%%" % [h0, _hp(s)])
				_gone(s)
			"cosmic_string":
				if not _want("string"):
					continue
				var mid: Vector3 = sy.offset + f.pos
				var across: Vector3 = (f.b - f.a).normalized().cross(Vector3.UP)
				var s := await _spawn("Lancer", mid + across * 60.0, false)
				var n0 := _parts(s)
				_hold[s.ship_id] = -across * 25.0
				await _wait(6.0)
				_check("string", _parts(s) < n0, "Lancer crossing a cosmic string: parts %d -> %d" % [n0, _parts(s)])
				_gone(s)
			"radiation", "radiation_belt":
				pass
	print("VARIETY BENCH DONE %d/%d" % [passed, total])
	get_tree().quit(0 if passed == total else 1)


## Forces a timed event soon and compares a ship in the open with one in a
## planet's shadow (flares) or just counts what happened.
func _event_check(sy: Dictionary, kind: String, name: String) -> void:
	ph.bench_no_wind = kind == "sburst"
	var open_s := await _spawn("Lancer", sy.offset + Vector3(0, 0, Gen.star_reach(sy) + 3000.0))
	_shields_up(open_s)
	var shade: Node = null
	if kind in ["flare", "nova", "lbv", "sburst"] and not sy.planets.is_empty():
		var p: Array = sy.planets[0]
		var behind: Vector3 = Vector3(p[0]) + Vector3(p[0]).normalized() * (float(p[1]) + 150.0)
		shade = await _spawn("Lancer", sy.offset + behind)
		_shields_up(shade)
	await _wait(1.0)
	var key := "%d:%s" % [sy.id, kind]
	ph._events[key] = {"next": arena.match_rules.clock + 2.0, "warned": true}
	var h_open := _hp(open_s)
	var h_shade := _hp(shade)
	var sh_open: float = open_s.shield_hp if _ok(open_s) else 0.0
	await _wait(4.0)
	var ions := 0
	var shields := 0.0
	if _ok(open_s):
		shields = open_s.shield_hp
		for v in open_s.ion_t:
			if v > 0.0:
				ions += 1
	if kind == "erupt" and RockRing.here(sy):
		await _wait(RockRing.CROSS * 0.3)   # it leaves its heaps as it goes
	match kind:
		"flare", "nova", "lbv":
			var shade_ok: bool = shade == null or _hp(shade) >= h_shade
			_check(name, (ions > 0 or _hp(open_s) < h_open) and shields <= 0.0 and shade_ok, "flare: open ship %d%% -> %d%%, %d parts off, shields %d; shaded ship %d%% -> %d%%" % [h_open, _hp(open_s), ions, int(shields), h_shade, _hp(shade)])
		"sburst":
			var rot: Array = open_s.get_meta("strange", []) if _ok(open_s) else []
			var srot: Array = shade.get_meta("strange", []) if _ok(shade) else []
			_check(name, (sh_open - shields > 100.0 or rot.size() > 0) and srot.is_empty(), "strangelet burst: open ship shield %d -> %d, %d parts converting; shaded ship %d converting" % [sh_open, shields, rot.size(), srot.size()])
		"quake":
			_check(name, ions >= 3, "quake: %d parts switched off" % ions)
		"erupt":
			var econ = arena.economy
			var n: int = econ.drift.items.size() if econ else 0
			_check(name, n > 0, "eruption: %d free pickups scattered" % n)
	_gone(open_s)
	_gone(shade)
	ph.bench_no_wind = false



## Solid belts (vision 2026-12-17): boulders exist, never on a kept place,
## crash and stop shots like asteroids; cruise crosses safely; a hand-flown
## straight line meets a boulder rarely enough to dodge, not by luck.
func _belt_checks(sy: Dictionary) -> void:
	var bf: BeltField = galaxy.belts
	var f: Dictionary = sy.features.filter(func(x): return x.kind == "belt")[0]
	var w: float = float(f.radius) - float(f.inner)
	var mid: float = float(f.mid)
	# 1. Count + keep-outs.
	var n := 0
	var vol := 0.0
	for k in 24:
		var a := TAU * k / 24.0
		n += bf.near(sy.id, Vector3(cos(a), 0, sin(a)) * mid, 1500.0).size()
		vol += 4.0 / 3.0 * PI * 1.5 * 1.5 * 1.5
	var bad := 0
	for kp in BeltField._keepouts(sy):
		for b in bf.near(sy.id, kp[0], float(kp[1])):
			if (b[0] as Vector3).distance_to(kp[0]) < float(kp[1]) + float(b[1]) - 1.0:
				bad += 1
	_check("belt_field", n > 0 and bad == 0, "%d boulders in 24 spheres of 1.5 km on the band's middle (%.1f per km^3, knob %.0f in a full clump); %d on a kept place (clusters, exchange, Outposts, arrivals, gates, worlds)" % [n, n / vol, BeltField.density, bad])
	# A big boulder near the middle of the band, clear of kept places.
	var target: Array = []
	for k in 72:
		var a := TAU * k / 72.0
		for b in bf.near(sy.id, Vector3(cos(a), 0, sin(a)) * mid, 1200.0):
			if float(b[1]) >= 18.0 and bf.near(sy.id, b[0], 400.0).size() == 1:
				target = b
				break
		if not target.is_empty():
			break
	if target.is_empty():
		_check("belt_crash", false, "no lone boulder >= 18 m found")
		return
	var bp: Vector3 = sy.offset + target[0]
	var br: float = target[1]
	# 2. Hand flight pays: 35 m/s straight into it.
	var dir := Vector3(1, 0, 0.3).normalized()
	var s := await _spawn("Lancer", bp - dir * (br + 160.0), false)
	s.set_meta("coast", true)
	var n0 := _parts(s)
	_hold[s.ship_id] = dir * 35.0
	var hurt := false
	for k in 200:
		await get_tree().physics_frame
		if _parts(s) < n0 or not _ok(s):
			hurt = true
			break
	_check("belt_crash", hurt, "Lancer flown by hand at 35 m/s into a %.0f m boulder: parts %d -> %d" % [br, n0, _parts(s)])
	_gone(s)
	# 3. Shots stop on it.
	var h0: int = arena.sim_rock_hits
	var from := bp + Vector3(0, 0, br + 250.0)
	arena.fire_hazard("meteor", from, (bp - from).normalized() * Clarity.speed(Defs.WEAPONS["meteor"]), 0, sy.id)
	var t0: float = arena.match_rules.clock
	while arena.sim_rock_hits == h0 and arena.match_rules.clock - t0 < 6.0:
		await get_tree().physics_frame
	_check("belt_shot", arena.sim_rock_hits > h0, "a shot fired at the boulder from 250 m %s" % ("stopped on it" if arena.sim_rock_hits > h0 else "flew through"))
	# 4. Hand-flown straight lines (geometry): how often is a boulder in the way?
	var hits := 0
	var lines := 200
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var ship_r := 30.0
	for k in lines:
		var a := rng.randf_range(0, TAU)
		var y := rng.randf_range(-1.0, 1.0) * w * BeltField.THICK_IN
		var radial := Vector3(cos(a), 0, sin(a))
		var p0 := radial * float(f.inner) + Vector3(0, y, 0)
		var p1 := radial * float(f.radius) + Vector3(0, y, 0)
		var steps := int(w / 500.0) + 1
		var seen := {}
		for st in steps + 1:
			var q := p0.lerp(p1, float(st) / steps)
			for b in bf.near(sy.id, q, 500.0 + ship_r):
				if seen.has(b[3]):
					continue
				var c := Geometry3D.get_closest_point_to_segment(b[0], p0, p1)
				if c.distance_to(b[0]) < float(b[1]) + ship_r:
					seen[b[3]] = true
		hits += seen.size()
	var per := float(hits) / lines
	var speed := 60.0
	var gap_s: float = (w / maxf(per, 0.001)) / speed
	_check("belt_hand", gap_s >= 15.0, "straight radial crossings of the %.1f km band: %.2f boulders in the way each (ship 30 m); at %.0f m/s one every %.0f s (>= 15 s to dodge)" % [w / 1000.0, per, speed, gap_s])
	# 5. Cruise across the band: avoidance steers, the pulse stays at cruise.
	var tp: Vector3 = target[0]
	var a5 := atan2(tp.z, tp.x) + 0.4
	var r5 := Vector3(cos(a5), 0, sin(a5))
	var start: Vector3 = sy.offset + r5 * (float(f.inner) - 4000.0)
	var goal: Vector3 = sy.offset + r5 * (float(f.radius) + 4000.0)
	var c := await _spawn("Lancer", start, false)
	_shields_up(c)
	_hold.erase(c.ship_id)
	c.set_meta("steer_to", goal)
	var p0n := _parts(c)
	var top := 0.0
	var top_in := 0.0
	var t1: float = arena.match_rules.clock
	while _ok(c) and c.global_position.distance_to(goal) > 1500.0 and arena.match_rules.clock - t1 < 400.0:
		await get_tree().physics_frame
		var v: float = c.velocity.length()
		top = maxf(top, v)
		if bf.in_band(sy.id, c.global_position - sy.offset):
			top_in = maxf(top_in, v)
	var ok5: bool = _ok(c) and _parts(c) == p0n and c.global_position.distance_to(goal) <= 1500.0
	_check("belt_cruise", ok5, "cruise across the band (%.1f km): %s in %.0f s, parts %d -> %d, top speed %.0f m/s (in the band %.0f)" % [(float(f.radius) - float(f.inner) + 8000.0) / 1000.0, "arrived" if ok5 else "FAILED", arena.match_rules.clock - t1, p0n, _parts(c), top, top_in])
	_gone(c)
	# 6. Cost: 8 ships moving in the band + shots through it, with and without boulders.
	var ms := []
	var d_on := BeltField.density
	var own_ms: Array = []
	var cpu: Array = []
	var order := [d_on, 0.0, 0.0, d_on, 0.0, d_on, d_on, 0.0]   # ABBA BAAB: cancels drift; 4 runs a side (one ABBA swung +-4 ms on noise alone)
	for dens in order:
		var keep_d := BeltField.density
		BeltField.density = dens
		bf._cells.clear(); bf._n_cells = 0; bf._memo.clear()
		var fleet: Array = []
		var rng6 := RandomNumberGenerator.new()
		rng6.seed = 9
		for k in 8:
			var a := atan2(tp.z, tp.x) + 0.05 * k
			var q: Vector3 = sy.offset + Vector3(cos(a), 0, sin(a)) * mid + Vector3(0, rng6.randf_range(-300, 300), 0)
			var sh := await _spawn("Lancer", q, false)
			sh.set_meta("coast", true)
			# A lane clear of boulders for the whole run (held ships grinding
			# into a rock every tick would measure crash damage, not lookups).
			var dv6 := Vector3.FORWARD
			for tries in 40:
				dv6 = Vector3(rng6.randf_range(-1, 1), rng6.randf_range(-0.2, 0.2), rng6.randf_range(-1, 1)).normalized()
				var clear6 := true
				var save_d := BeltField.density
				BeltField.density = d_on
				for b in bf.near(sy.id, q - sy.offset + dv6 * 400.0, 500.0):
					if Geometry3D.get_closest_point_to_segment(b[0], q - sy.offset, q - sy.offset + dv6 * 800.0).distance_to(b[0]) < float(b[1]) + 60.0:
						clear6 = false
						break
				BeltField.density = save_d
				bf._cells.clear(); bf._n_cells = 0; bf._memo.clear()
				if clear6:
					break
			_hold[sh.ship_id] = dv6 * 60.0
			fleet.append(sh)
		await _wait(1.0)
		BeltField.prof_n = 0; BeltField.prof_us = 0; BeltField.prof_cells = 0
		var frames_ms: Array = []
		var cnt := 0
		var cpu0 := _cpu_ms()
		var t6: float = arena.match_rules.clock
		while arena.match_rules.clock - t6 < 10.0:
			if cnt % 4 == 0:
				for sh in fleet:
					if _ok(sh):
						var dv := Vector3(rng6.randf_range(-1, 1), 0, rng6.randf_range(-1, 1)).normalized()
						arena.fire_hazard("meteor", sh.global_position + Vector3(0, 40, 0), dv * Clarity.speed(Defs.WEAPONS["meteor"]), 0, sy.id)
			var w0 := Time.get_ticks_usec()
			await get_tree().physics_frame
			frames_ms.append((Time.get_ticks_usec() - w0) / 1000.0)
			cnt += 1
		frames_ms.sort()
		ms.append(frames_ms[frames_ms.size() / 2])   # median wall time of a tick (spikes from the cloud host left out)
		cpu.append((_cpu_ms() - cpu0) / maxf(cnt, 1))   # CPU this process used per tick: blind to time the host took away
		own_ms.append(BeltField.prof_us / 1000.0 / maxf(cnt, 1))
		print("  belt cost run density %.0f: near() %d calls %.1f ms total, %d cells made, rock hits %d, frames %d" % [dens, BeltField.prof_n, BeltField.prof_us / 1000.0, BeltField.prof_cells, arena.sim_rock_hits, cnt])
		BeltField.prof_n = 0; BeltField.prof_us = 0; BeltField.prof_cells = 0
		for sh in fleet:
			_gone(sh)
		arena._projectiles.clear()   # the next run starts with no shots in flight
		BeltField.density = keep_d
		bf._cells.clear(); bf._n_cells = 0; bf._memo.clear()
		await _wait(0.5)
	# Lookup cost alone: 8 ships + 120 shots asking every tick.
	var pts: Array = []
	var rng7 := RandomNumberGenerator.new()
	rng7.seed = 3
	for k in 128:
		var a := atan2(tp.z, tp.x) + rng7.randf_range(-0.03, 0.03)
		pts.append(sy.offset + Vector3(cos(a), 0, sin(a)) * (mid + rng7.randf_range(-0.3, 0.3) * w) + Vector3(0, rng7.randf_range(-400, 400), 0))
	# Same askers with and without boulders, ABBA x3; the fastest of each side
	# (time the host steals only ever adds). This is everything boulders add
	# to the lookups that bounce, shots, pods and steering make.
	var look := {}
	var base_pts := pts.duplicate()
	for dens in [d_on, 0.0, 0.0, d_on, d_on, 0.0, 0.0, d_on, d_on, 0.0, 0.0, d_on]:
		BeltField.density = dens
		bf._cells.clear(); bf._n_cells = 0; bf._memo.clear()
		pts = base_pts.duplicate()
		var us0 := Time.get_ticks_usec()
		for fr in 100:
			for k in pts.size():
				pts[k] += Vector3(1, 0, 0.5) * (60.0 if k < 8 else 600.0) / 20.0
				arena.rocks_near(pts[k], sy.id)
		var lm := (Time.get_ticks_usec() - us0) / 1000.0 / 100.0
		look[dens > 0.0] = minf(float(look.get(dens > 0.0, 1e9)), lm)
	BeltField.density = d_on
	bf._cells.clear(); bf._n_cells = 0; bf._memo.clear()
	var look_extra: float = float(look[true]) - float(look[false])
	print("  belt lookups, 128 askers (8 ships + 120 shots): %.2f ms per tick with boulders, %.2f without (extra %.2f)" % [look[true], look[false], look_extra])
	var on_l: Array = []
	var off_l: Array = []
	var on_w := 0.0
	var off_w := 0.0
	var own := 0.0
	for k in order.size():
		if float(order[k]) > 0.0:
			on_l.append(cpu[k])
			on_w += float(ms[k]) / 4.0
			own += float(own_ms[k]) / 4.0
		else:
			off_l.append(cpu[k])
			off_w += float(ms[k]) / 4.0
	var on_ms: float = on_l.reduce(func(a, b): return a + b, 0.0) / on_l.size()
	var off_ms: float = off_l.reduce(func(a, b): return a + b, 0.0) / off_l.size()
	var noise := maxf(on_l.max() - on_l.min(), off_l.max() - off_l.min())
	# Gate on CPU time per tick (/proc/self/stat): wall-clock ticks on the
	# cloud box swing up to 22 ms between runs of the same setting (10x10 runs, 2026-12-17).
	# Whole-tick A/B is a sanity bound only: the rest of the match (economy,
	# NPCs, shots) swings 8-30 ms per tick between runs of the SAME setting
	# (23 runs, 2026-12-17), in wall and CPU time alike. The gate is the
	# direct measure: boulder work in the game's own lookups.
	var tick_ok: bool = on_ms - off_ms < maxf(2.0, noise)
	_check("belt_cost", own < 1.0 and look_extra < 1.0 and tick_ok, "boulder work per tick: %.2f ms inside the belt for 8 ships at 60 m/s + shots, %.2f ms extra in rocks_near for 128 askers (gate both < 1.0). Whole tick, 8 runs on/off %s, CPU: %.2f ms without, %.2f with (extra %.2f; runs of one setting differ by up to %.2f, so it must stay under max(2.0, that)) [wall %.1f / %.1f]" % [own, look_extra, str(order.map(func(x): return 1 if float(x) > 0.0 else 0)), off_ms, on_ms, on_ms - off_ms, noise, off_w, on_w])

