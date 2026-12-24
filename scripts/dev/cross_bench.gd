extends Node
## Dev: what does a system type do to a trip? (plan specs/systems-matter-plan.md
## section 1) A ship flies gate to gate through the first neutral system of a
## type, straight at the far gate, then the same trip by the clear way pilots
## are shown; both on one run. Prints one CROSS line each: time, against the
## same distance in empty space, hull lost, seconds in cloud, rock and shadow.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --systems=3 --system-types=common,TYPE,common \
##   --cross-bench=TYPE [--cross-ship=Dart]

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
	var g: Node = rules.galaxy
	var list: Array = g.data.systems.filter(func(s): return s.type == type and s.homes.is_empty() and s.jumps.size() >= 2)
	if list.is_empty():
		print("CROSS FAILED no neutral %s with two gates" % type)
		get_tree().quit(1)
		return
	var s: Dictionary = list[0]
	var a: Vector3 = s.jumps.values()[0]
	var b: Vector3 = s.jumps.values()[1]
	var runs := [_start(s, a, b, ship, 0.0), _start(s, a, b, ship, 130.0)]
	runs[1].way = true
	var t := 0.0
	while t < MOST and runs.any(func(r): return not r.done):
		for r in runs:
			_steer(s, b, r)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		for r in runs:
			_count(s, b, r, t)
	for r in runs:
		print("CROSS %s seed %d %s %s: %s in %.0f s, %.0f km apart, flew %.0f km, top %.0f m/s, slow %.0f s, hull lost %.0f%%, in %s" % [type, int(g.data.seed), ship, "clear way" if r.way else "straight",
			"DIED" if r.died else ("there" if r.done else "NOT THERE"), r.t, a.distance_to(b) / 1000.0, r.path / 1000.0, r.top, r.slow, 100.0 * (1.0 - r.hp_now / r.hp), r.zone])
	get_tree().quit()


func _start(s: Dictionary, a: Vector3, b: Vector3, ship: String, up: float) -> Dictionary:
	var at: Vector3 = s.offset + a * 0.99 + Vector3.UP * up
	var id: int = rules.arena.spawn_ship_at(0, ship, {}, at, 0.0, int(s.id))
	var me: Node = rules.arena.ships[id]
	rules.galaxy.place(me, s.id, at)
	me.look_at(s.offset + b, Vector3.UP)
	var hp: float = rules._hp_sum(me)
	return {"me": me, "way": false, "done": false, "died": false, "t": 0.0, "path": 0.0, "top": 0.0, "slow": 0.0, "hp": hp, "hp_now": hp, "zone": {}}


func _steer(s: Dictionary, b: Vector3, r: Dictionary) -> void:
	if r.done or not is_instance_valid(r.me) or not r.me.alive:
		return
	var goal: Vector3 = s.offset + b
	var to: Vector3 = (rules.galaxy.way_round(r.me, goal) if r.way else goal) - r.me.global_position
	r.me.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": to.normalized(), "move": Vector3(0, 0, -1), "volley": 0,
		"cruise": (-r.me.global_basis.z).dot(to.normalized()) > 0.6})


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
	r.hp_now = rules._hp_sum(r.me)
	r.path += v * dt
	r.top = maxf(r.top, v)
	r.slow += dt if v < 300.0 else 0.0
	var loc: Vector3 = r.me.global_position - s.offset
	if Engine.get_physics_frames() % 30 == 0:
		var w := ""
		if g.phenomena and g.phenomena.shadow_why(r.me.global_position, int(s.id)) != "":
			w = "shadow"
		elif g._in_cloud_region(r.me):
			w = "cloud"
		elif g.belts and g.belts.in_band(int(s.id), loc, 0.0):
			w = "rock"
		if w != "":
			r.zone[w] = float(r.zone.get(w, 0.0)) + 0.5
	r.done = loc.distance_to(b) < 3000.0
	if r.done or fmod(t, 30.0) < dt:   # a flight that hangs shows where
		printerr("CROSS at %.0f s: %s %s, %.0f km to go, %.0f m/s" % [t, "clear way" if r.way else "straight", "there" if r.done else "under way", loc.distance_to(b) / 1000.0, v])
		if not r.done and v < 300.0:
			print("CROSS   slow at %s (%.0f km out): cruise %s, charged %.2f, shadow '%s', cloud %s, rock band %s, dust %s" % [loc.round(), loc.length() / 1000.0, r.me.cruise_state, Supply.charged(r.me), g.phenomena.shadow_why(r.me.global_position, int(s.id)), g._cloud_at(s, loc), g.belts.in_band(int(s.id), loc, 0.0) if g.belts else false, Phenomena.grit_at(s, loc, g.phenomena.clock())])
			var gone: Array = range(r.me.types.size()).filter(func(i): return r.me.hp[i] <= 0.0 or not r.me.is_online(i)).map(func(i): return "%s %.0f%s" % [r.me.types[i], r.me.hp[i], "" if r.me.is_online(i) else " off"])
			print("CROSS   parts down: %s of %d; nose off the way %.0f deg; %s" % [gone, r.me.types.size(), rad_to_deg((-r.me.global_basis.z).angle_to(s.offset + b - r.me.global_position)), [r.me.jump_note, r.me.normal_top, ShipSystems.dust_ahead(g, r.me, g.phenomena.clock())]])
