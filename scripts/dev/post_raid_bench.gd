extends Node
## Dev: does the ground help a base? (vision 24 Dec, specs/base-sites-plan.md)
## Runs differ a lot from one to the next (rockets, scatter): judge over several.
## One field post, raided by bots, on top of a world or in open space.
##   --offline --galaxy --spectate --economy --field-posts --pirates=0 --seed=S \
## A person instead of bots (no --spectate): --post-person seats you in the
## raider at its helm, 600 m out, and leaves the rest to you. --post-apart: once the post
## is silent the raiders shoot on, counted until it breaks up.
##   --post-raid=Lancer:2 [--post-ground] [--post-adds=guns,shield] [--post-from=side|above|below]
## Raiders start 600 m out. Counted is the time until the post is silent (its
## reactor dead): a base does not die of that, and bots leave the shell alone.

const SECS := 600.0

var rules: Node


func _ready() -> void:
	if not "--post-person" in OS.get_cmdline_user_args():
		Engine.physics_ticks_per_second = 20   # like the vault bench: run with --fixed-fps 20
		Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(3.0).timeout
	var spec := "Lancer:2"
	var adds := PackedStringArray(["guns", "shield"])
	var ground := false
	var side := Vector3(1, 0.1, 0)
	var size := 0.0   # --post-size=M: the world nearest to this radius, else the smallest
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--post-raid="):
			spec = a.trim_prefix("--post-raid=")
		elif a.begins_with("--post-adds="):
			adds = a.trim_prefix("--post-adds=").split(",", false)
		ground = ground or a == "--post-ground"
		if a.begins_with("--post-size="):
			size = float(a.trim_prefix("--post-size="))
		if a == "--post-from=above":
			side = Vector3(0.1, 1, 0)
		elif a == "--post-from=below":
			side = Vector3(0.1, -1, 0)
	var g: Node = rules.galaxy
	var arena: Node = rules.arena
	var mine: int = int(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var shot := ""   # --post-shot=FILE: a still from my own ship (needs a screen, no --spectate)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--post-shot="):
			shot = a.trim_prefix("--post-shot=")
	for id in arena.ships.keys():   # nobody else in this fight
		var s = arena.ships[id]
		if s.alive and not rules.is_base(s) and not ((shot != "" or "--post-person" in OS.get_cmdline_user_args()) and id == mine):
			s.alive = false
			s.destroyed.emit(s)
	# A solid world of a system without a home.
	var sy: Dictionary = {}
	var body: Array = []
	for x in g.data.systems:
		if not x.homes.is_empty() or x.has("tangle"):
			continue
		for p in x.planets:
			if GalaxyGen.ST.PLANETS[p[3]].solid and (body.is_empty() or absf(float(p[1]) - size) < absf(float(body[1]) - size)):
				body = p
				sy = x
	if body.is_empty():
		print("POST RAID FAILED: no solid world outside the homes")
		get_tree().quit(1)
		return
	var d := FieldPost.design(false)
	var deep := 0.0   # how far the post reaches behind its dock: it stands on its far end
	for c in d.cells:
		deep = maxf(deep, float(c[3] if c[3] is int else c[4]) * Unit.CELL)
	var up := Vector3.UP
	var at: Vector3 = body[0] + up * (float(body[1]) + deep + 6.0)
	if not ground:
		at = body[0] + up * (float(body[1]) * 2.0 + 6000.0)
	var posts = arena.economy.posts
	var person := "--post-person" in OS.get_cmdline_user_args()
	var site := {"pos": sy.offset + body[0] + up * float(body[1]), "up": up} if ground else {}
	var p: Node = posts.raise(0 if shot == "" and not person else 1, sy.offset + at, 0.0, int(sy.id), site)
	if not ground:
		p.global_basis = Basis(Vector3.RIGHT, PI * 0.5)   # its dock (-Z) to the sky, in both places
	posts.finish(p)
	for what in adds:
		if posts.buy(p, what):
			posts.finish(p)
	await get_tree().create_timer(5.0).timeout
	var place: Vector3 = p.global_position
	if shot != "":
		await _still(arena.ships[mine], g, sy, place, shot)
		return
	if person:
		var ship: String = spec.get_slice(":", 0)
		var me := multiplayer.get_unique_id()
		var s = arena.ships[arena.spawn_ship_at(arena.crew[me].team, ship, rules.with_jump_drive(DesignLib.get_design(ship)), place + side.normalized() * 600.0, 0.0, int(sy.id))]
		await get_tree().physics_frame
		Storage.current.stock_default(s)
		s.look_at(place, Vector3.UP if absf(side.y) < 0.9 else Vector3.RIGHT)
		arena._put_in_seat(me, s.ship_id, "helm")
		arena._sync_crew.rpc(arena.crew)
		print("POST PERSON: %s, %d m from a post with %s" % [s.display_name(), roundi(s.global_position.distance_to(place)), ",".join(adds)])
		return
	var ids := []
	for part in spec.split(","):
		var bits := part.split(":")
		for k in (int(bits[1]) if bits.size() > 1 else 1):
			var from: Vector3 = place + side.normalized() * 600.0 + Vector3(0, 0, ids.size() * 90.0)
			ids.append(arena.spawn_ship_at(1, bits[0], rules.with_jump_drive(DesignLib.get_design(bits[0])), from, PI * 0.5, int(sy.id)))
	await get_tree().physics_frame
	for id in ids:
		Storage.current.stock_default(arena.ships[id])
		rules._bot_state[id] = {"goal": "raid", "dest": place, "base": p.ship_id, "sys": int(sy.id), "at": 1e9}
	print("POST RAID %s, %s, on %s (%s, radius %.0f m), adds %s" % [spec, "GROUND" if ground else "SPACE", sy.name, body[3], float(body[1]), ",".join(adds)])
	print("POST dock looks %s, foot %.0f m under its middle, %.0f m over the ground" % [str(-p.global_basis.z.round()), deep, p.global_position.distance_to(sy.offset + body[0]) - float(body[1]) - deep])
	var t0: float = rules.clock
	var first := -1.0
	var crashed := 0
	var log_at := 0.0
	var low := INF
	while rules.clock - t0 < SECS:
		await get_tree().physics_frame
		var t: float = rules.clock - t0
		var alive: Array = ids.filter(func(i): return arena.ships.has(i) and arena.ships[i].alive)
		var gone: bool = not is_instance_valid(p) or not p.alive
		for i in alive:
			low = minf(low, arena.ships[i].global_position.distance_to(sy.offset + body[0]) - float(body[1]))
		if first < 0.0 and not gone and p.health_fraction() < 0.999:
			first = t
		if t >= log_at and not gone:
			log_at += 15.0
			var dead := {}
			for i in p.types.size():
				if not p.ghost[i] and p.hp[i] <= 0.0:
					dead[p.types[i]] = int(dead.get(p.types[i], 0)) + 1
			var aim: Array = alive.map(func(i): var r = arena.ships[i]; return "%s %s" % [r.target_id == p.ship_id, p.types[r.target_module] if r.target_id == p.ship_id and r.target_module >= 0 and r.target_module < p.types.size() else "-"])
			print("POST     broken %s   reactor %d%%   aim %s   ammo %s" % [str(dead), roundi(100.0 * p.hp[p.types.find("reactor")] / p.max_hp[p.types.find("reactor")]), str(aim), str(alive.map(func(i): return str(Storage.current.store(i))))])
			print("POST     guns %s   raider shields %s" % [str(range(p.types.size()).filter(func(i): return Defs.MODULES[p.types[i]].has("weapon") and not p.ghost[i]).map(func(i): return "%s %s %.0f cd%.1f n%d %s" % [p.types[i], p.seat_of[i], p.store[i], p.cooldown[i], p.get_meta("bot_volley_" + p.seat_of[i], 0), "-" if alive.is_empty() else Gunnery.can_bear(p, i, Gunnery.fire_dir(p, i, (arena.ships[alive[0]].global_position - p.global_position).normalized()))] if p.hp[i] > 0.0 else "LOST")), str(alive.map(func(i): return Array(arena.ships[i].shield_arc_hp).map(func(x): return roundi(x))))])
			print("POST t %3.0f  post %3.0f%% shield %s hit by %s   raiders %s" % [t, 100.0 * p.health_fraction(), str(Array(p.shield_arc_hp).map(func(x): return roundi(x))), str(p.get_meta("last_harm", "-")), ", ".join(alive.map(func(i): return "%.0f%% at %.0f m" % [100.0 * arena.ships[i].health_fraction(), arena.ships[i].global_position.distance_to(place)]))])
		var silent: bool = is_instance_valid(p) and Hulk.is_wreck(p)
		var away: bool = not alive.is_empty() and alive.all(func(i): return arena.ships[i].global_position.distance_to(place) > 3000.0)
		if gone or silent or away or alive.is_empty():
			var why := []
			for i in ids:
				if not i in alive and arena.ships.has(i):
					why.append(str(arena.ships[i].get_meta("last_harm", "shot")))
			print("POST RAID DONE %s: %s after %.0f s (first hull hit %.0f s), raiders left %d of %d %s, lowest over ground %.0f m, lost to: %s" % ["GROUND" if ground else "SPACE", "post silent" if silent else ("post fell" if gone else ("raiders gave up" if away else "post held")), t, first, alive.size(), ids.size(), alive.map(func(i): return "%.0f%%" % (100.0 * arena.ships[i].health_fraction())), low, ", ".join(why)])
			if silent and "--post-apart" in OS.get_cmdline_user_args():
				await _apart(p, ids)
			get_tree().quit()
			return
	print("POST RAID DONE %s: undecided after %.0f s, post %.0f%%" % ["GROUND" if ground else "SPACE", SECS, 100.0 * p.health_fraction()])
	get_tree().quit()


## Bots leave wrecks alone: the silent post plays a living one until it has
## taken what breaks it up.
func _apart(p: Node, ids: Array) -> void:
	var arena: Node = rules.arena
	p.set_meta("tutorial_safe", true)
	p.wreck = -1.0
	p.alive = true
	var t0: float = rules.clock
	var tell := 0.0
	while rules.clock - t0 < 180.0 and not FieldPost.shot_apart(p):
		await get_tree().physics_frame
		if rules.clock - t0 >= tell:
			print("POST APART %3.0f s  %.0f damage" % [tell, float(p.get_meta("silent_hp")) - FieldPost.hull_points(p)])
			tell += 15.0
		for id in ids:
			var s = arena.ships.get(id)
			if s != null and s.alive:
				s.target_id = p.ship_id
	print("POST APART after %.0f s, %.0f damage" % [rules.clock - t0, float(p.get_meta("silent_hp")) - FieldPost.hull_points(p)])


## From the raider's seat: my ship on the sunny side of the post, a little
## above it, at three distances.
func _still(s: Node, g: Node, sy: Dictionary, place: Vector3, file: String) -> void:
	var sun: Vector3 = sy.offset - place
	sun.y = 0.0
	sun = sun.normalized().rotated(Vector3.UP, 0.5)
	var k := 0
	for d in [[300.0, 0.15], [150.0, 0.2], [100.0, 0.12]]:
		var from: Vector3 = place + (sun + Vector3.UP * float(d[1])).normalized() * float(d[0])
		for n in 40:
			g.place(s, int(sy.id), from)
			s.velocity = Vector3.ZERO
			s.look_at(place, Vector3.UP)
			s.rotate(Vector3.UP, -0.2)   # the post beside my own ship, not behind it
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s%d.jpg" % [file, k], 0.92)
		k += 1
	print("POST SHOT DONE")
	get_tree().quit()
