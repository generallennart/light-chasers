extends Node
## Bench: is a field post worth its 960? Prospectors work for some minutes and
## what reaches a base is counted, in value (specs/what-is-worth-buying-plan.md).
##   home  they never leave the home system
##   away  the best field one gate away, unloaded at home
##   post  the same field, unloaded at a field post beside it (it opens 60 s after the first ship is there)
##   homepost  the best field of the home system far from the Outpost, with a post
##   godot --headless --fixed-fps 20 --path . -- --offline --galaxy --economy --spectate --bots=1 --no-bot-teams --pirates=0 --seed=3 --post-trip=away --trip-ships=2 --trip-mins=20

const KEEP := 200.0   # Volatiles left at home for the jump tanks

var rules: Node
var arena: Node
var econ: Node
var g: Node
var how := "home"
var many := 1
var mins := 20.0
var t := 0.0
var earned := 0.0
var home_sys := 0
var field_sys := 0
var field := Vector3.INF
var crew: Array = []
var pressed := {}
var post_at := -1.0
var post: Node = null
var next := 0.0
var spent := {"way": 0.0, "cut": 0.0, "dock": 0.0}
var trips := 0
var jumps := 0


func _ready() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--post-trip="):
			how = a.get_slice("=", 1)
		elif a.begins_with("--trip-ships="):
			many = int(a.get_slice("=", 1))
		elif a.begins_with("--vein="):   # trial: 1 = the ore of a huge rock lies in its core, 0.15 = all over
			Net.settings["vein_depth"] = float(a.get_slice("=", 1))
		elif a.begins_with("--trip-mins="):
			mins = float(a.get_slice("=", 1))


## The richest spots of a system, best first: [worth, place].
func _spots(sys: int) -> Array:
	var worth := {}
	for k in econ.rock_info.size():
		var info: Dictionary = econ.rock_info[k]
		if int(info.get("system", -1)) == sys and EconDefs.MATERIALS.has(info.material) and econ.asteroids.minable(k) and not Items.is_rare(info.material):
			var at: Vector3 = ((arena.rocks[k][0] - g.system(sys).offset) / 1500.0).round() * 1500.0 + g.system(sys).offset
			worth[at] = worth.get(at, 0.0) + info.amount * EconDefs.MATERIALS[info.material].value
	var out := worth.keys().map(func(at): return [worth[at], at])
	out.sort_custom(func(a, b): return a[0] > b[0])
	return out


func _start() -> void:
	arena = rules.arena
	econ = arena.economy
	g = rules.galaxy
	econ.team_bots_on = false
	econ.bank_owed.erase(0)
	var b: Node = econ.team_bases(0)[0]
	home_sys = econ.sys_of(b)
	field_sys = home_sys
	var homes := range(8).filter(func(k): return k < econ.stats.size()).map(func(k): return g.home_system(k))
	if how in ["away", "post"]:
		var best := 0.0
		for sys in g.data.systems:
			var id := int(sys.id)
			if id in homes or g.route(home_sys, id).size() != 1:
				continue
			for sp in _spots(id):
				if sp[0] > best and econ.posts.refusal(0, sp[1] + Vector3(0, 250, 0), id) == "":
					best = sp[0]
					field = sp[1]
					field_sys = id
	elif how == "homepost":
		for sp in _spots(home_sys):
			if econ.posts.refusal(0, sp[1] + Vector3(0, 250, 0), home_sys) == "":
				field = sp[1]
				break
	if how != "home" and not field.is_finite():
		_end("no field that may hold a post")
		return
	for sp in _spots(field_sys):
		if sp[1] == field:
			for sys in g.data.systems:
				print("PTSYS %d %s %s homes %s links %s" % [int(sys.id), sys.name, sys.get("type", "?"), sys.homes, sys.links])
			print("PTRIP field worth %d in system %d, %d m from the gate home" % [int(sp[0]), field_sys, 0 if field_sys == home_sys else int(field.distance_to(g.jump_point(field_sys, home_sys)))])
	for sys in g.data.systems:   # how long the ore lasts
		var near := 0.0
		var all := 0.0
		for sp in _spots(int(sys.id)):
			all += sp[0]
			if int(sys.id) == home_sys and sp[1].distance_to(b.global_position) < 30000.0:
				near += sp[0]
		print("PTORE %s homes %s: %d value a laser can cut, %d of it within 30 km of the own Outpost" % [sys.get("type", "?"), sys.homes, int(all), int(near)])
	econ.clear_materials(b)
	econ.set_materials(b, {"volatiles": KEEP, "ferrite": KEEP})
	if "--pure" in OS.get_cmdline_user_args():   # trial: what lies outside the homes is metal, not ore
		for info in econ.rock_info:
			if not int(info.get("system", -1)) in homes and EconDefs.MATERIALS.has(info.material):
				info["pure"] = true
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--home-ore="):   # trial: the share of today's ore a home holds
			for info in econ.rock_info:
				if int(info.get("system", -1)) == home_sys and EconDefs.MATERIALS.has(info.material):
					info.amount *= float(a.get_slice("=", 1))
					info["start"] = info.amount
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mined="):   # ... and what a match has taken by now, the nearest rocks first
			var gone := float(a.get_slice("=", 1))
			var near := range(econ.rock_info.size()).filter(func(k): return int(econ.rock_info[k].get("system", -1)) == home_sys and econ.asteroids.minable(k) and EconDefs.MATERIALS.has(econ.rock_info[k].material))
			near.sort_custom(func(x, y): return arena.rocks[x][0].distance_to(b.global_position) < arena.rocks[y][0].distance_to(b.global_position))
			for k in near:
				if gone <= 0.0:
					break
				gone -= econ.rock_info[k].amount * float(EconDefs.MATERIALS[econ.rock_info[k].material].value)
				econ.rock_info[k].amount = 0.0
			print("PTORE taken, %d left to take" % int(maxf(0.0, gone)))
	var at_field: bool = "--trip-there" in OS.get_cmdline_user_args() and field.is_finite()   # the post stands and the ships are there: only the work counts
	if at_field:
		post_at = 0.0
		post = econ.posts.raise(0, field + Vector3(0, 250, 0), 0.0, field_sys)
		econ.posts.finish(post)
	for k in many:
		var s: Node = arena.ships[arena.spawn_design(0, "Prospector", (field + Vector3(500.0 * k, 600.0, 0)) if at_field else (b.global_position + Vector3(500.0 * k, b.radius + 60.0, 0)), 0.0, 0, DesignLib.get_design("Prospector"), field_sys if at_field else home_sys)]
		arena.crew[900 + k] = {"team": 0, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
		econ.jumps_left[s.ship_id] = EconDefs.START_JUMPS
		if field.is_finite():
			s.set_meta("farm_at", field)
		crew.append(s)


func _end(why: String) -> void:
	var aboard := 0.0   # what lies in the holds counts too
	for s in crew:
		for k in arena.economy.store().store(s.ship_id) if is_instance_valid(s) else {}:
			if EconDefs.MATERIALS.has(Items.material(k)):
				aboard += float(arena.economy.store().store(s.ship_id)[k]) * float(EconDefs.MATERIALS[Items.material(k)].value)
	print("PTRIP HOLD %d value aboard, with it %.0f a minute" % [aboard, (earned + aboard) / maxf(t / 60.0, 0.1)])
	print("PTRIP END %s ships %d: %d value in %.1f min = %.0f a minute, %d loads, %d jumps, one ship's time: way %d %%, cutting %d %%, dock %d %%; post opened at %.1f (%s)" % [how, many, int(earned), t / 60.0, earned / maxf(t / 60.0, 0.1), trips, jumps,
		int(100.0 * spent.way / maxf(t * many, 1.0)), int(100.0 * spent.cut / maxf(t * many, 1.0)), int(100.0 * spent.dock / maxf(t * many, 1.0)), post_at / 60.0, why])
	set_physics_process(false)
	get_tree().quit()


func _physics_process(delta: float) -> void:
	if rules == null or rules.galaxy == null or rules.arena.economy == null:
		return
	if crew.is_empty():
		if not rules.arena.economy.team_bases(0).is_empty() and not rules.arena.economy.rock_info.is_empty():
			_start()
		return
	t += delta
	for s in crew:
		if not is_instance_valid(s) or not s.alive:
			_end("a ship is lost")
			return
		# One after the other: side by side they rammed each other on the way.
		s.set_meta("test_helm", _helm(s, delta) if t > 40.0 * crew.find(s) else {"move": Vector3.ZERO, "turn": Vector3.ZERO})
	if how in ["post", "homepost"] and post == null:
		if post_at < 0.0 and crew.any(func(s): return g.ship_system(s) == field_sys and s.global_position.distance_to(field) < 1500.0):
			post_at = t + FieldPost.UNFOLD_TIME
			print("PTRIP %.1f min: first ship at the field, the post unfolds" % (t / 60.0))
		if post_at > 0.0 and t >= post_at:
			post = econ.posts.raise(0, field + Vector3(0, 250, 0), 0.0, field_sys)
			econ.posts.finish(post)
	if fmod(t, 20.0) < delta:   # somebody aboard mends one broken part in 20 s
		for s in crew:
			for i in s.types.size():
				if s.hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * 0.5 and not s.ghost[i]:
					print("PTMEND %.1f min #%d %s" % [t / 60.0, s.ship_id, s.types[i]])
					s.set_module_hp.rpc(i, s.max_hp[i])
					break
	if t >= next:
		next = t + 60.0
		_count()
		print("PTRIP min %d earned %d | %s" % [int(t / 60.0), int(earned), "; ".join(crew.map(func(s): return "sys %d %s hold %d of %d, %d m/s" % [g.ship_system(s), s.get_meta("farm_state", "mine"), int(econ.used(s.ship_id)), int(econ.capacity(s)), int(s.velocity.length())]))])
		for s in crew:   # why one stands still
			if s.velocity.length() < 20.0:
				var k: int = s.get_meta("farm_rock", -1)
				var to: int = home_sys if s.get_meta("farm_state", "mine") == "home" and post == null else field_sys
				var here: int = g.ship_system(s)
				var why := ""
				if here != to:
					why = "gate %d m, jump '%s' charge %.1f tank %d" % [int(s.global_position.distance_to(g.jump_point(here, g.route(here, to)[0]))), g.jump_allowed(s), s.jump_charge, int(econ.jumps_left.get(s.ship_id, 0))]
				elif k >= 0:
					why = "rock %d of %s %d, %d m, lasers %s" % [k, econ.rock_info[k].material, int(econ.rock_info[k].amount), int(s.global_position.distance_to(arena.rocks[k][0]) - arena.rocks[k][1]), range(s.types.size()).filter(func(i): return s.types[i] == "mining").map(func(i): return s.is_online(i) and ControlLinks.mining_manned(s, i, arena))]
				print("PTSTILL #%d hull %.2f %s | broken %s" % [s.ship_id, s.health_fraction(), why, range(s.types.size()).filter(func(i): return s.hp[i] <= 0.0).map(func(i): return s.types[i])])
	if t >= mins * 60.0:
		_count()
		_end("time")


## What lies at the bases is the team's; it is spent at once, a full store lets nobody unload.
func _count() -> void:
	for b in econ.team_bases(0):
		var st: Dictionary = econ.store().store(b.ship_id)
		for k in st:
			var m := Items.material(k)
			if m != "" and EconDefs.MATERIALS.has(m):
				earned += float(st[k]) * float(EconDefs.MATERIALS[m].value)
		econ.clear_materials(b)
		if econ.sys_of(b) == home_sys and b != post:
			econ.set_materials(b, {"volatiles": KEEP, "ferrite": KEEP})
			earned -= KEEP + KEEP * float(EconDefs.MATERIALS.volatiles.value)


func _helm(s: Node, delta: float) -> Dictionary:
	var here: int = g.ship_system(s)
	var state: String = s.get_meta("farm_state", "mine")
	if econ.used(s.ship_id) >= econ.capacity(s) * FarmBot.FULL or s.has_meta("hold_full"):
		state = "home"
	elif state == "home" and econ.used(s.ship_id) < 1.0:
		state = "mine"
		trips += 1
	s.set_meta("farm_state", state)
	var to := field_sys
	if state == "home" and post == null:
		to = home_sys
	var k: int = s.get_meta("farm_rock", -1)
	if state == "home" and econ.docked_base(s) != null:
		spent.dock += delta
	elif state == "mine" and here == to and k >= 0 and s.global_position.distance_to(arena.rocks[k][0]) < arena.rocks[k][1] + FarmBot.HOVER + 40.0:
		spent.cut += delta
	else:
		spent.way += delta
	if here == to:
		if s.get_meta("was_sys", here) != here:
			jumps += 1
		s.set_meta("was_sys", here)
		return FarmBot.think(s, "helm", arena, econ)
	var nxt: int = g.route(here, to)[0]
	var gate: Vector3 = g.jump_point(here, nxt)
	if s.global_position.distance_to(gate) < g.JUMP_RANGE * 0.8:
		var dep: Array = g.depart_helm(s, nxt)
		if dep[1] and s.jump_charge <= 0.0 and t - pressed.get(s, -99.0) > 3.0:
			s.jump_target = nxt
			dep[0]["jump"] = s._jump_seen + 1
			pressed[s] = t
		return dep[0]
	return FarmBot.steer(s, arena, gate, 200.0)
