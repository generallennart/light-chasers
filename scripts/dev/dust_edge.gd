extends Node
## Dev: bots whose cruise dust has stopped. Rangers (9 m/s by hand) are set down
## beside dust, nose to it, in every system with dust; how long until each is at
## the Outpost or, where none stands, at the first gate?
##   --offline --galaxy --spectate --pirates=0 --bots=1 --seed=N --dust-edge [--edge-each=8] [--edge-trace]
const LIMIT := 180.0

var arena: Node


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().create_timer(3.0).timeout
	var g: Node = arena.galaxy
	arena.economy.team_bots_on = false
	arena.economy.prints.clear()
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not arena.match_rules.is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	var each := 8
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--edge-each="):
			each = int(x.get_slice("=", 1))
	var paper: bool = "--edge-paper" in OS.get_cmdline_user_args()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var runs := []
	var t: float = g.phenomena.clock()
	for sd in g.data.systems:
		if sd.has("tangle") or not DustWay.has_dust(sd):
			continue
		var R := GalaxyGen.radius_of(sd)
		var goal: Vector3 = sd.outposts.values()[0] if sd.has("outposts") and not sd.outposts.is_empty() else sd.jumps.values()[0]
		var n := 0
		# (Not in a pocket between clouds: no ship flies into one.)
		var free: PackedByteArray = GalaxyGen.fly_free(sd)
		var cell := R * 2.2 / float(GalaxyGen.ROUTE_N)
		for k in 4000:
			if n >= each:
				break
			var p := GalaxyGen._disc_point(rng, GalaxyGen.star_reach(sd) + 5000.0, R * 0.95)
			p.y = goal.y
			if p.distance_to(goal) < 6000.0 or Phenomena.grit_at(sd, p, t) or not paper and (not GalaxyGen._cell_free(free, p, cell, R * 1.1 + cell * 0.37) or GalaxyGen.clear_way(sd, p, goal, free).is_empty()):
				continue
			var ahead := Vector3.ZERO
			for j in 8:
				var d := Vector3.FORWARD.rotated(Vector3.UP, TAU * j / 8.0)
				if Phenomena.grit_at(sd, p + d * 1500.0, t):
					ahead = d
					break
			if ahead == Vector3.ZERO:
				continue
			if paper:   # where does a pilot's CLEAR WAY arrow point from here?
				while not ClearWay.build(g, sd.id, sd, t, 50.0):
					pass
				var pts: Array = ClearWay.way(g, sd.id, sd, p, goal, t)
				var first: Vector3 = (pts[1] if pts.size() > 1 else goal)
				var run := 0.0
				while run < minf(p.distance_to(first), 5000.0) and not Phenomena.grit_at(sd, p + (first - p).normalized() * run, t):
					run += 100.0
				var open := 0
				for j in 32:
					var free_far := true
					for q in range(1, 28):
						free_far = free_far and not Phenomena.grit_at(sd, p + Vector3.FORWARD.rotated(Vector3.UP, TAU * j / 32.0) * q * 100.0, t)
					open += int(free_far)
				print("EDGE paper seed %d %s: arrow %.1f km off, first dust on it after %.1f km, %d of 32 headings let a cruise start" % [int(g.data.seed), sd.type, p.distance_to(first) / 1000.0, run / 1000.0, open])
				n += 1
				continue
			var at: Vector3 = sd.offset + p
			var id: int = arena.spawn_ship_at(0, "Ranger", DesignLib.get_design("Ranger"), at, atan2(-ahead.x, -ahead.z), sd.id)
			arena.ships[id].set_meta("steer_to", sd.offset + goal)
			runs.append({"id": id, "sys": sd, "from": p, "to": sd.offset + goal, "d": p.distance_to(goal), "t": -1.0})
			n += 1
	var t0: float = arena._time
	var next := 0.0
	while arena._time - t0 < LIMIT and runs.any(func(r): return r.t < 0.0):
		await get_tree().physics_frame
		for r in runs:
			var s = arena.ships.get(r.id)
			if r.t < 0.0 and s and s.global_position.distance_to(r.to) < 3000.0:
				r.t = arena._time - t0
				s.global_position += Vector3(0, 60000, 0)
		if "--edge-trace" in OS.get_cmdline_user_args() and arena._time > next:
			next = arena._time + 15.0
			for r in runs:
				var s = arena.ships.get(r.id)
				if r.t < 0.0 and s:
					if s.cruise_state == 0 and arena._time - t0 > 20.0:
						var sd: Dictionary = r.sys
						var w: Vector3 = g.way_round(s, r.to)
						var lp: Vector3 = s.global_position - sd.offset
						var free := []
						for j in 16:
							var dd := Vector3.FORWARD.rotated(Vector3.UP, TAU * j / 16.0)
							var far := 0
							while far < 5000 and not Phenomena.grit_at(sd, lp + dd * far, g.phenomena.clock()):
								far += 250
							free.append(far / 1000.0)
					print("EDGE t %.0f #%d left %.1f km v %.0f cruise %d '%s'" % [arena._time - t0, r.id, s.global_position.distance_to(r.to) / 1000.0, s.velocity.length(), s.cruise_state, s.jump_note])
	for r in runs:
		var s = arena.ships.get(r.id)
		print("EDGE seed %d %s R %.0f from %.0f km: %s" % [int(g.data.seed), r.sys.type, GalaxyGen.radius_of(r.sys) / 1000.0, r.d / 1000.0, "%.0f s" % r.t if r.t >= 0.0 else "NOT THERE, %.0f km left, '%s'" % [s.global_position.distance_to(r.to) / 1000.0 if s else -1.0, s.jump_note if s else "lost"]])
	print("EDGE DONE seed %d: %d set down, %d not there after %.0f s" % [int(g.data.seed), runs.size(), runs.filter(func(r): return r.t < 0.0).size(), LIMIT])
	get_tree().quit()
