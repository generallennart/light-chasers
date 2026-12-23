extends Node
## --travel-bench (QA R18 item 4, vision 20 Dec): every preset in the picker
## flies from team 0's home Outpost to its home gate, all at once, side by
## side. Two drivers:
##   hand  (default)  a player: nose at the gate, Shift held (cruise), W held.
##   --travel-bot     the galaxy bot driver (match_rules._steer via steer_to).
## Prints one TRAVEL line per preset: time to the gate, cruise top speed,
## seconds spent crawling (under a third of its own cruise top while not
## cruising) and why the cruise was off (turning, charge, dust, fight, shadow).
## Rule (vision, provisional): every preset <= TRAVEL_MAX_RATIO x the Dart's
## time; exit 1 when one is over (or never arrives).
## Run: --offline --galaxy --spectate --pirates=0 --seed=N --fixed-fps 60 --travel-bench
##      [--travel-only=A,B] [--travel-secs=S] [--travel-ratio=1.5]

const ARRIVE := 3000.0   # m from the gate counts as there (like --dust-guard)
const REF := "Dart"

var arena: Node
var rules: Node


func run() -> void:
	await get_tree().create_timer(6.0).timeout
	var args := Array(OS.get_cmdline_user_args())
	var bot_drive := "--travel-bot" in args
	var secs := 1500.0
	var ratio := 1.5
	var only: Array = []
	for a in args:
		if a.begins_with("--travel-secs="):
			secs = float(a.trim_prefix("--travel-secs="))
		if a.begins_with("--travel-ratio="):
			ratio = float(a.trim_prefix("--travel-ratio="))
		if a.begins_with("--travel-only="):
			only = a.trim_prefix("--travel-only=").split(",")
	var g = rules.galaxy
	# Park everything that already flies (starters, NPC haulers) out of the way.
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if o.alive and not rules.is_base(o):
			o.set_meta("test_helm", {})
	# The home leg: team 0's Outpost to each gate of its home system; the
	# longest one is the trip that matters (QA's 180 km route).
	var sy: Dictionary = {}
	var op := Vector3.ZERO
	for s0 in g.data.systems:
		if s0.get("outposts", {}).has(0):
			sy = s0
			op = s0.outposts[0]
	var gp := Vector3.ZERO
	var gate_to = null
	for to in sy.get("links", []):
		if sy.jumps.has(to) and (gate_to == null or (sy.jumps[to] - op).length() > (gp - op).length()):
			gp = sy.jumps[to]
			gate_to = to
	var hs: int = int(sy.id)
	var dir: Vector3 = (gp - op)
	dir.y = 0.0
	dir = dir.normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var picks: Array = []
	for n in DesignLib.names():
		if not DesignLib.is_preset(n) or (not only.is_empty() and not n in only):
			continue
		var d: Dictionary = DesignLib.get_design(n)
		var thr := false
		for c in d.cells:
			thr = thr or float(Defs.MODULES.get(c[0], {}).get("thrust", 0.0)) > 0.0
		if thr:
			picks.append(n)
	if not REF in picks:
		picks.push_front(REF)
	print("TRAVEL seed %d system %s (%s) leg %.0f km Outpost->gate %s, %d presets, driver %s" % [int(g.data.seed), sy.name, sy.type, op.distance_to(gp) / 1000.0, str(gate_to), picks.size(), "bot" if bot_drive else "hand"])
	var runs: Array = []
	for i in picks.size():
		var off := (float(i) - picks.size() * 0.5) * 350.0
		var start: Vector3 = op + dir * 700.0 + side * off
		# Undock spot clear of rocks (a ship placed inside a rock is the tool's fault).
		for k in 40:
			var hit := false
			for r in arena.rocks_near(sy.offset + start, hs):
				if (r[0] as Vector3).distance_to(sy.offset + start) < float(r[1]) + 120.0:
					hit = true
					break
			if not hit:
				break
			start += dir * 150.0
		var d2: Dictionary = rules.with_jump_drive(DesignLib.get_design(picks[i]))
		var id: int = arena.spawn_ship_at(0, picks[i], d2, sy.offset + start, atan2(-dir.x, -dir.z), hs)
		runs.append({"id": id, "name": picks[i], "start": start, "t": -1.0, "top": 0.0, "crawl": 0.0, "why": {}, "normal": 0.0, "lost": false, "zone": {}})
	await get_tree().physics_frame
	await get_tree().physics_frame
	for r in runs:
		var s = arena.ships.get(r.id)
		if s == null:
			continue
		s.helm_manned = true
		if bot_drive:
			s.remove_meta("test_helm")
			s.set_meta("steer_to", sy.offset + gp)
	var t0: float = rules.clock
	var left := runs.size()
	while left > 0 and rules.clock - t0 < secs:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		left = 0
		for r in runs:
			if r.t >= 0.0 or r.lost:
				continue
			var s = arena.ships.get(r.id)
			if s == null or not is_instance_valid(s) or not s.alive:
				r.lost = true
				r.why["death " + str(s.get_meta("last_harm", "?")) if s and is_instance_valid(s) else "death"] = 1.0
				continue
			left += 1
			var loc: Vector3 = s.global_position - sy.offset
			var to_g: Vector3 = gp - loc
			if to_g.length() < ARRIVE:
				r.t = rules.clock - t0
				continue
			if not bot_drive:
				s.set_meta("test_helm", {"pilot": 1, "lock": false, "heading": to_g.normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": true})
			var v: float = s.velocity.length()
			r.top = maxf(r.top, v)
			r.normal = s.normal_top
			# Crawl: out of cruise and down near its own normal top (the QA "7 m/s"),
			# past the first 20 s.
			if rules.clock - t0 > 20.0 and s.cruise_state != 2 and v < maxf(s.normal_top * 3.0, r.top / 3.0):
				r.crawl += dt
				var why := ""
				if s.cruise_state == 1:
					why = "charge"
				elif s.cruise_state == 3:
					why = "cooling"
				elif s.has_meta("dust_brake"):
					why = "dust"
				elif ShipSystems.shift_fight(s, arena):
					why = "fight"
				elif s.cruise_state == 0:
					var fwd: Vector3 = -s.global_basis.z
					why = "turning" if fwd.dot(to_g.normalized()) < 0.9 else "cruise off"
				else:
					var sh: String = g.phenomena.shadow_why(s.global_position, hs) if g.phenomena else ""
					if sh != "":
						why = "shadow " + sh
					elif g._in_cloud_region(s):
						why = "cloud region"
					elif g.belts and g.belts.in_band(hs, loc, 1500.0):
						why = "belt"
					else:
						why = "slow cruise"
				r.why[why] = float(r.why.get(why, 0.0)) + dt
		# Regions/shadow share of the whole trip (galaxy-variety asked), crawl or not.
		if Engine.get_physics_frames() % 30 == 0:
			for r in runs:
				var s = arena.ships.get(r.id)
				if r.t >= 0.0 or r.lost or s == null or not is_instance_valid(s):
					continue
				var w := "open"
				if g.phenomena and g.phenomena.shadow_why(s.global_position, hs) != "":
					w = "in shadow"
				elif g._in_cloud_region(s):
					w = "in cloud"
				elif g.belts and g.belts.in_band(hs, s.global_position - sy.offset, 1500.0):
					w = "in belt"
				if s.has_meta("dust_brake"):
					w = "dust stop"
				r.zone[w] = float(r.zone.get(w, 0.0)) + dt * 30.0
		if Engine.get_physics_frames() % 3600 == 0:
			print("TRAVEL t %.0f s, %d flying" % [rules.clock - t0, left])
	var ref_t := -1.0
	for r in runs:
		if r.name == REF:
			ref_t = r.t
	var fails := 0
	runs.sort_custom(func(a, b): return (a.t if a.t >= 0.0 else 1e9) < (b.t if b.t >= 0.0 else 1e9))
	for r in runs:
		var s = arena.ships.get(r.id)
		var cells: int = s.total_cells if s and is_instance_valid(s) else 0
		var whys: Array = []
		for k in r.why:
			whys.append("%s %.0fs" % [k, r.why[k]])
		for k in r.zone:
			whys.append("%s %.0fs" % [k, r.zone[k]])
		var rr: float = r.t / ref_t if r.t >= 0.0 and ref_t > 0.0 else -1.0
		var ok: bool = r.t >= 0.0 and (ref_t <= 0.0 or rr <= ratio)
		fails += 0 if ok else 1
		print("TRAVEL %-14s %3d cells  %s  x%.2f Dart  top %4.0f m/s (normal %4.1f)  crawl %3.0f s  %s%s" % [r.name, cells, ("%5.0f s" % r.t) if r.t >= 0.0 else ("LOST " if r.lost else "NOT THERE"), rr, r.top, r.normal, r.crawl, ", ".join(whys), "" if ok else "  FAIL"])
	print("TRAVEL DONE seed %d driver %s: Dart %.0f s, %d of %d over %.1fx" % [int(g.data.seed), "bot" if bot_drive else "hand", ref_t, fails, runs.size(), ratio])
	get_tree().quit(1 if fails > 0 else 0)
