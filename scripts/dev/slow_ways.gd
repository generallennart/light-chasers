extends Node
## Dev: where does the straight way to a gate, a base or an Exchange lead through
## slow space, and does a CLEAR WAY arrow come up there? Flies every such line of
## every system type on paper (galaxy.cruise_speed_at) against the clear way.
##   --offline --galaxy --spectate --pirates=0 --slow-ways[=type,type] [--slow-seeds=3]

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const TOP := 22.0      # m/s, a Vanguard; times are to compare
const STEP := 0.25

var arena: Node
var only := ""


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().create_timer(1.0).timeout
	var g: Node = arena.galaxy
	g.set_process(false)
	g.set_physics_process(false)
	var seeds := 3
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--slow-seeds="):
			seeds = int(a.get_slice("=", 1))
	var sums := [0, 0, 0, 0]
	var slowest := 0.0
	var early := [0, 0, 0.0]   # arrows from the start of the cruise, those to a slower way, seconds saved
	for t in Gen.TYPES:
		if (only != "" and not t in only.split(",")) or t == "tangle":
			continue
		var lines := 0
		var bad := 0
		var worst := {"lost": 0.0}
		var held := {}
		var arrows := 0
		var nebulae := 0
		var wrong := 0
		var silent := 0
		var said: Array = []
		for sd in range(1, seeds + 1):
			g.phenomena._movers = []   # the rocks of the match that ran
			g.data = Gen.generate(sd, {"teams": 2, "systems": 4, "system_types": [t, t, t, t]}, 2)
			g.belts = load("res://scripts/galaxy/belt_field.gd").new(g)
			for s in g.data.systems:
				if s.type != t:
					continue
				var to := {}
				for j in s.jumps:
					to["gate %d" % j] = s.jumps[j]
				for b in s.get("outposts", {}):
					to["Outpost"] = s.outposts[b]
				if s.has("station"):
					to["Exchange"] = s.station
				var free := Gen.clear_way_free(s)
				for j in s.jumps:
					for k in to:
						var a: Vector3 = s.jumps[j]
						var b: Vector3 = to[k]
						if a.distance_to(b) < 5000.0:
							continue
						lines += 1
						var straight := fly(g, s, [a, b])
						var way := fly(g, s, [a] + Gen.clear_way(s, a, b, free) + [b])
						# The arrow from the start of the cruise (29 Dec): never to a slower way.
						while not ClearWay.build(g, int(s.id), s, g.phenomena.clock(), 1000.0):
							pass
						var ahead := ClearWay._first_held(g, int(s.id), s, a, b)
						if ahead != "":
							var way0 := ClearWay.way(g, int(s.id), s, a, b, g.phenomena.clock())
							if way0.size() > 2 and ClearWay.leads(g, int(s.id), s, way0, ahead):
								var shown := fly(g, s, way0)
								early[0] += 1
								early[2] += straight.t - shown.t
								if shown.t > straight.t + 5.0:
									early[1] += 1
									print("  EARLY WRONG %s seed %d %s gate %d to %s: straight %.0f s, arrow %.0f s, ahead %s, held %s" % [t, sd, s.name, j, k, straight.t, shown.t, ahead, shown.why])
						# Lost where no arrow comes: held there, and round is quicker.
						if straight.has("held_at"):
							# Where the arrow would come up: is what it says true?
							while not ClearWay.build(g, int(s.id), s, g.phenomena.clock(), 1000.0):
								pass
							var p: Vector3 = straight.held_at
							var pts := ClearWay.way(g, int(s.id), s, p, b, g.phenomena.clock())
							var on := fly(g, s, [p, b], 8.0)
							var round_it := fly(g, s, pts, 8.0)
							var t0 := Time.get_ticks_usec()
							var says := ClearWay.leads(g, int(s.id), s, pts)
							slowest = maxf(slowest, (Time.get_ticks_usec() - t0) / 1000.0)
							arrows += int(says)
							nebulae += 1
							if says and round_it.t > on.t:
								wrong += 1
								said.append("LED WRONG seed %d %s gate %d to %s: on %.0f s, round %.0f s, held %s" % [sd, s.name, j, k, on.t, round_it.t, round_it.why])
							elif not says and round_it.t < on.t * 0.65 - 10.0:
								silent += 1
								said.append("SAYS NO WAY seed %d %s gate %d to %s: on %.0f s, round %.0f s" % [sd, s.name, j, k, on.t, round_it.t])
						if straight.mute > 20.0 and straight.t > way.t * 1.25 + 15.0:
							bad += 1
							for w in straight.why:
								held[w] = held.get(w, 0.0) + straight.why[w]
							if straight.t - way.t > worst.lost:
								worst = {"lost": straight.t - way.t, "said": "seed %d %s gate %d to %s: straight %.0f s (%.0f held without an arrow), clear way %.0f s, by %s" % [sd, s.name, j, k, straight.t, straight.mute, way.t, straight.why]}
				await get_tree().process_frame
		sums[0] += nebulae
		sums[1] += arrows
		sums[2] += wrong
		sums[3] += silent
		for l in said.slice(0, 4):
			print("  ", l)
		print("ARROW %s: held in a nebula on %d lines, arrow on %d, leads wrong on %d, wrongly says no way on %d" % [t, nebulae, arrows, wrong, silent])
		print("SLOW %s: %d of %d lines %s%s" % [t, bad, lines, held.keys(), " | " + str(worst.said) if bad > 0 else ""])
	print("SLOW EARLY: %d arrows from the start, %d to a slower way, %.0f s saved each" % [early[0], early[1], early[2] / maxi(early[0], 1)])
	print("SLOW looking takes %.1f ms at most" % slowest)
	print("SLOW DONE: %d held, %d arrows, %d wrong, %d wrongly silent" % sums)
	get_tree().quit(0 if sums[2] == 0 and early[1] == 0 else 1)   # (never led to a slower way; silent ones are for later)


func fly(g: Node, s: Dictionary, pts: Array, v0 := 0.0) -> Dictionary:
	var out := {"t": 0.0, "mute": 0.0, "why": {}}
	var kinds := ClearWay.kinds_in(s).filter(func(k): return k != "nebula")
	var clock: float = g.phenomena.clock()
	var v := v0 * TOP
	var pulse := 0.0
	var in_cloud := 0.0
	for i in pts.size() - 1:
		if "--slow-debug" in OS.get_cmdline_user_args():
			print("    leg %d at %.0f s, pulse %.1f, %s" % [i, out.t, pulse, (pts[i] as Vector3).round()])
		var a: Vector3 = pts[i]
		var d := a.distance_to(pts[i + 1])
		var x := 0.0
		while x < d and out.t < 1500.0:
			var at: Vector3 = a.lerp(pts[i + 1], x / d)
			var m: Array = g.cruise_speed_at(int(s.id), s, at, pulse)
			pulse = m[1] + STEP
			v += (m[0] * TOP - v) * 0.09
			x += maxf(v, TOP) * STEP
			out.t += STEP
			if m[1] <= g.PULSE_SPOOL and out.t > 5.0 and pulse <= g.PULSE_SPOOL + STEP + 0.01:
				if not kinds.any(func(k): return ClearWay.blocked(g, k, s, int(s.id), at, clock)):
					var w: String = g.phenomena.shadow_why(at, int(s.id))
					if w == "" and Gen.cloud_at(s, at):
						for f in s.features:
							if CloudShape.is_cloud(f) and f.has("pos") and CloudShape.inside(f, at - (f.pos as Vector3)):
								w = "cloud " + str(f.kind)
								break
					if w == "" :
						w = "belt" if g.belts.in_band(int(s.id), at, 1500.0) else "start"
					if w.begins_with("cloud"):
						in_cloud += STEP
						if in_cloud >= ClearWay.CRAWL_DELAY and not out.has("held_at"):
							out["held_at"] = at
					if w != "start":
						out.mute += STEP
						out.why[w] = out.why.get(w, 0.0) + STEP
	return out
