extends Node
## --flare-shelter (vision 23 Dec): can a ship on its normal way through a
## flare system reach shade within the warning, and does shade save it?
## Ships of one design start at cruise at points along the gate -> Exchange
## routes and inside the rock ring, then a flare is announced. They turn
## for the nearest shade after a human's REACT seconds (--shelter-fly: they
## fly on). Prints one SHELTER line per ship.
## Run: --offline --galaxy --spectate --pirates=0 --no-bot-teams --seed=N
##      --system-types=T,T,T --fixed-fps 30 --flare-shelter
##      [--shelter-design=Dart] [--shelter-fly|--shelter-face] [--shelter-warn=S] [--shelter-points=N]
## --shelter-face: nose to the star, shields up; G's rule: the shield takes it.
## Exit 1 when any ship died, a shielded one was hurt, or a ship in the shade was hurt (shade out of
## reach within the warning costs hull, vision 23 Dec: never the ship).

const REACT := 3.0
const AFTER := 40.0   # s watched after the flare (fires, coasting into rock)
const POINTS := 4     # per route

var arena: Node
var rules: Node


func run() -> void:
	await get_tree().create_timer(6.0).timeout
	var design := "Dart"
	var warn := -1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shelter-design="):
			design = a.trim_prefix("--shelter-design=")
		if a.begins_with("--shelter-warn="):
			warn = float(a.trim_prefix("--shelter-warn="))
	var face := "--shelter-face" in OS.get_cmdline_user_args()   # nobody hides, nose to the star
	var fly := face or "--shelter-fly" in OS.get_cmdline_user_args()   # nobody hides
	var g = rules.galaxy
	var ph = g.phenomena
	var sy: Dictionary = {}
	var kind := "flare"   # or the star's bigger outburst: "nova", "lbv"
	for x in g.data.systems:
		if x.homes.is_empty():
			for e in [["flares", "flare"], ["novae", "nova"], ["lbv", "lbv"]]:
				if sy.is_empty() and e[0] in Phenomena.ST.T[x.type].effects:
					sy = x
					kind = e[1]
	if sy.is_empty():
		print("SHELTER no flare system")
		get_tree().quit(1)
		return
	if warn < 0.0:
		warn = {"flare": Phenomena.FLARE_WARN, "nova": Phenomena.NOVA_WARN, "lbv": Phenomena.LBV_WARN}[kind]
	var key := "%d:%s" % [sy.id, kind]
	ph._events[key] = {"next": INF, "warned": false}
	# Start points: [local pos, heading, in the ring?].
	var goal: Vector3 = sy.get("station", Vector3.ZERO)
	var starts: Array = []
	for to in sy.links:
		var path: Array = []
		if not sy.has("station"):   # no exchange: gate to gate
			goal = sy.jumps[sy.links[(sy.links.find(to) + 1) % sy.links.size()]]
		GalaxyGen.route_len(sy, sy.jumps[to], goal, true, -1.0, 1500.0, path)
		for k in POINTS:
			var i := int((k + 0.5) / POINTS * (path.size() - 2))
			if path.size() > 2:
				starts.append([path[i], ((path[i + 1] as Vector3) - path[i]).normalized(), "route"])
	for f in sy.features:
		if f.get("disc_ring", false) and f.kind == "belt":
			for arc in f.arcs:
				var an: float = float(arc[0]) + float(arc[1]) * 0.5
				for k in [0.15, 0.5, 0.85]:
					var u := Vector3(cos(an), 0, sin(an))
					starts.append([u * lerpf(float(f.inner), float(f.radius), k), -u, "ring"])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shelter-points="):   # fewer ships: quicker for big designs
			var n := int(a.trim_prefix("--shelter-points="))
			starts = range(mini(n, starts.size())).map(func(k): return starts[k * starts.size() / mini(n, starts.size())])
	var runs: Array = []
	for st in starts:
		for hide in ([false] if fly else [true]):
			var at := _clear(sy, st[0], 150.0)
			var id: int = arena.spawn_ship_at(0, design, {}, sy.offset + at, 0.0, int(sy.id))
			runs.append({"id": id, "at": at, "dir": st[1], "where": st[2], "hide": hide, "t_shade": -1.0, "goal": Vector3.INF, "kind": "-", "far": 0.0, "shaded": false})
	await get_tree().physics_frame
	await get_tree().physics_frame
	for r in runs:
		var s = arena.ships[r.id]
		g.place(s, sy.id, sy.offset + r.at)
		s.look_at(s.global_position + r.dir, Vector3.UP)
		r["hp0"] = _hp(s)
	# Get up to speed the normal way before the warning.
	var t0: float = rules.clock
	while rules.clock - t0 < 6.0:
		for r in runs:
			_fly(arena.ships.get(r.id), r.dir, 1.0, true)
		await get_tree().physics_frame
	var hit_at: float = rules.clock + warn
	ph._events[key] = {"next": hit_at, "warned": true}
	print("SHELTER %s %s seed %d: %s, warning %.0f s, %d points" % [sy.name, sy.type, int(g.data.seed), design, warn, starts.size()])
	while rules.clock < hit_at + AFTER:
		if rules.clock > hit_at + 0.5:
			ph._events[key] = {"next": INF, "warned": false}
		for r in runs:
			var s = arena.ships.get(r.id)
			if s == null or not is_instance_valid(s) or not s.alive:
				if not r.has("died"):
					r["died"] = rules.clock - hit_at
				continue
			var left: float = hit_at - rules.clock
			if face and left < warn - REACT:
				_fly(s, (sy.offset - s.global_position).normalized(), 0.0, false)
				if left > 0.0:
					r["arc"] = s.shield_hp
				continue
			if not r.hide or left > warn - REACT:
				_fly(s, r.dir, 1.0, true)
				continue
			r["harm"] = str(s.get_meta("last_harm", "?"))
			var loc: Vector3 = s.global_position - sy.offset
			r["rho"] = loc.length()
			if r.goal == Vector3.INF:
				var sh: Array = ph.shelter_for(sy, s)
				if not sh.is_empty():
					r.goal = sh[0]
					r.far = sh[1]
					r.kind = sh[2]
					r["c"] = sh[3]
					r["cr"] = sh[4]
			if left > 0.0 and (Engine.get_physics_frames() % 6 == 0 or left < 0.5):
				var now_in: bool = ph.in_shadow(sy, s)
				if now_in and r.t_shade < 0.0:
					r.t_shade = warn - left
				r.shaded = now_in
			if r.goal == Vector3.INF:
				_fly(s, r.dir, 1.0, true)
				continue
			var to: Vector3 = r.goal - loc
			var keep: float = float(r.cr) * 1.15 + s.radius + 40.0
			var cp := Geometry3D.get_closest_point_to_segment(r.c, loc, r.goal)
			if to.length() > 60.0 and cp.distance_to(r.c) < keep * 0.9:
				# The body itself is in the way: round its side.
				var out: Vector3 = cp - (r.c as Vector3)
				if out.length() < 1.0:
					out = to.cross(Vector3.UP)
				to = (r.c as Vector3) + out.normalized() * keep * 1.25 - loc
			# Top speed that still stops at the mark (thrust both ways).
			var v_ok := sqrt(2.0 * maxf(s.fwd_accel, 5.0) * 0.6 * to.length())
			var v: float = s.velocity.length()
			if to.length() < 25.0:
				_fly(s, Vector3.ZERO, 0.0, false)
			else:
				_fly(s, to.normalized(), 0.0 if v > v_ok else 1.0, to.length() > maxf(1500.0, v * 3.0))
		await get_tree().physics_frame
	var fails := 0
	for r in runs:
		var s = arena.ships.get(r.id)
		var alive: bool = s != null and is_instance_valid(s) and s.alive
		var hull := 100.0 * _hp(s) / float(r.hp0) if alive else 0.0
		var early: bool = float(r.get("died", 1.0)) < 0.0   # flew into something before the flare: not its doing
		var bad: bool = (not alive and not early) or (r.hide and r.shaded and hull < 85.0) or (face and float(r.get("arc", 0.0)) > 100.0 and hull < 95.0)
		fails += int(bad)
		print("SHELTER %s %-5s %-6s shade %s %5.0f m, in shade after %s, %s, hull %3.0f%%%s" % ["BAD " if bad else "ok  ", r.where, "hides" if r.hide else "flies", r.kind, r.far, ("%4.1f s" % r.t_shade) if r.t_shade >= 0.0 else "never", "alive" if alive else "DEAD %.0f s after" % float(r.get("died", 0.0)), hull, "" if alive else " (%s, %.0f km from the star, its reach %.0f km)" % [r.get("harm", "?"), float(r.get("rho", 0.0)) / 1000.0, GalaxyGen.star_reach(sy) / 1000.0]])
	if face:
		print("SHELTER shield HP before the blast: %s" % ", ".join(runs.map(func(r): return "%.0f" % float(r.get("arc", 0.0)))))
	var ts: Array = runs.map(func(r): return r.t_shade if r.t_shade >= 0.0 else INF)
	ts.sort()
	if not fly:
		print("SHELTER seconds to shade, best to worst: %s" % ", ".join(ts.map(func(x): return "%.0f" % x)))
	print("SHELTER DONE %s: %d of %d ships failed (%d reached shade)" % [design, fails, starts.size(), runs.filter(func(r): return r.shaded).size()])
	get_tree().quit(1 if fails else 0)


## A start clear of rocks, moved sideways when needed.
func _clear(sy: Dictionary, at: Vector3, side: float) -> Vector3:
	for k in 60:
		var q := at + Vector3(side, 0, 0).rotated(Vector3.UP, k * 0.7) * (1.0 + k * 0.15)
		var ok := true
		for rk in arena.rocks_near(sy.offset + q, int(sy.id)):
			if (rk[0] as Vector3).distance_to(sy.offset + q) < float(rk[1]) + 120.0:
				ok = false
				break
		if ok:
			return q
	return at


func _hp(s: Node) -> float:
	var t := 0.0
	for h in s.hp:
		t += maxf(h, 0.0)
	return maxf(t, 0.001)


func _fly(s, dir: Vector3, thrust: float, cruise: bool) -> void:
	if s == null or not is_instance_valid(s) or not s.alive:
		return
	var inp := {"pilot": 1, "lock": false, "move": Vector3(0, 0, -thrust), "volley": 0, "cruise": cruise}
	if dir != Vector3.ZERO:
		inp["heading"] = dir
	s.set_meta("dev_helm", inp)
