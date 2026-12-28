extends Node
## Dev: does the ground help a base? (vision 24 Dec, specs/base-sites-plan.md)
## Runs differ a lot from one to the next (rockets, scatter): judge over several.
## One field post, raided by bots, on top of a world or in open space.
##   --offline --galaxy --spectate --economy --pirates=0 --seed=S \
## --post-mark: the pilot calls the reactor from the first shot on, as people do;
## bots by themselves take the guns first and need half as long again.
## A person instead of bots (no --spectate): --post-person seats you in the
## raider at its helm, 600 m out, and leaves the rest to you. --post-apart: once the post
## is silent the raiders shoot on, counted until it breaks up.
##   --post-raid=Lancer:2 [--post-ground] [--post-adds=guns,shield] [--post-from=side|above|below|left|right|front|back|over|under]
## Raiders start 600 m out. Counted is the time until the post is silent (its
## reactor dead): a base does not die of that, and bots leave the shell alone.

const SECS := 600.0

var rules: Node


func _ready() -> void:
	var person := "--post-person" in OS.get_cmdline_user_args()
	if not person:
		Engine.physics_ticks_per_second = 20   # like the vault bench: run with --fixed-fps 20
		Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(3.0).timeout
	print("POST ready at %d s" % (Time.get_ticks_msec() / 1000))
	var spec := "Lancer:2"
	var adds := PackedStringArray(["guns", "shield"])
	var ground := false
	var side := Vector3(1, 0.1, 0)
	var kind := ""   # --post-kind=moon
	var leave := -1.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--post-leave="):
			leave = float(a.trim_prefix("--post-leave="))
		if a.begins_with("--post-kind="):
			kind = a.trim_prefix("--post-kind=")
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
		if s.alive and not rules.is_base(s) and not ((shot != "" or person) and id == mine):
			s.alive = false
			s.destroyed.emit(s)
	# A solid world of a system without a home.
	var sy: Dictionary = {}
	var body: Array = []
	for x in g.data.systems:
		if not x.homes.is_empty() or x.has("tangle"):
			continue
		for p in x.planets:
			if GalaxyGen.ST.PLANETS[p[3]].solid and (kind == "" or p[3] == kind) and (body.is_empty() or absf(float(p[1]) - size) < absf(float(body[1]) - size)):
				body = p
				sy = x
	var up := Vector3.UP
	if "--post-site" in OS.get_cmdline_user_args():   # on my home's landing site
		sy = g.system(g.home_system(0))
		var si: Dictionary = sy.sites.filter(func(q): return q.team == 0)[0]
		body = sy.planets[si.world]
		if "--post-site-out" in OS.get_cmdline_user_args():   # the biggest world with a site instead
			for x in g.data.systems:
				for q in x.sites:
					if x.planets[q.world][3] == kind or (kind == "" and float(x.planets[q.world][1]) > float(body[1])):   # --post-kind=dwarf: such a world
						sy = x
						si = q
						body = x.planets[q.world]
		up = si.up
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--post-giant="):   # on level place 0 or 1 of the giant asteroid (with --giant-asteroid)
			var have: Array = g.data.systems.filter(func(x): return not GiantAsteroid.of(x).is_empty())
			have.sort_custom(func(x, y): return int(x.type in ["common", "binary", "red_dwarf"]) > int(y.type in ["common", "binary", "red_dwarf"]))   # seen best under a plain star
			sy = have[0]
			var flat: Dictionary = GiantAsteroid.flats(GiantAsteroid.of(sy))[int(a.get_slice("=", 1))]
			up = flat.up
			body = [flat.pos - up * PostGround.FLAT_R, PostGround.FLAT_R, 0, "giant_asteroid"]
	if "--post-find" in OS.get_cmdline_user_args():   # which world is it, then stop
		print("POST WORLD %s %s %s" % [sy.get("type", "-"), body[3] if body.size() > 3 else "-", body[1] if body.size() > 1 else 0])
		get_tree().quit()
		return
	if body.is_empty():
		print("POST RAID FAILED: no solid world outside the homes")
		get_tree().quit(1)
		return
	var at: Vector3 = body[0] + up * (float(body[1]) + PostGround.HALF + PostGround.PAD_H)
	if not ground:
		at = body[0] + up * (float(body[1]) * 2.0 + 6000.0)
	var posts = arena.economy.posts
	var site := {"pos": sy.offset + body[0] + up * float(body[1]), "up": up} if ground else {}
	var p: Node = posts.raise(0 if (shot == "" and not person) or "--post-cam" in OS.get_cmdline_user_args() else 1, sy.offset + at, 0.0, int(sy.id), site)
	p.global_basis = PostGround.stand(Vector3.ZERO, up).basis   # its dock (-Z) to the sky, in both places
	posts.finish(p)
	for what in adds:
		if posts.buy(p, what):
			posts.finish(p)
	await get_tree().create_timer(5.0 if shot == "" else 0.5).timeout
	var place: Vector3 = p.global_position
	for a in OS.get_cmdline_user_args():   # by the post's own sides: its reactor sits on the right
		if a.begins_with("--post-from=") and a.get_slice("=", 1) in ["left", "right", "front", "back", "over", "under"]:
			side = p.global_basis * {"left": Vector3.LEFT, "right": Vector3.RIGHT, "front": Vector3.FORWARD, "back": Vector3.BACK, "over": Vector3.UP, "under": Vector3.DOWN}[a.get_slice("=", 1)] + p.global_basis.y * 0.1
	print("POST on %s %.0f m" % [body[3], float(body[1])])
	print("POST stands at %d s" % (Time.get_ticks_msec() / 1000))
	PostGround.step(arena)
	if "--post-land" in OS.get_cmdline_user_args():
		await _land(p, sy, place, up)
		return
	if "--post-works-test" in OS.get_cmdline_user_args():
		await _works(p, posts, place, up)
		return
	if shot != "":
		await _still(arena.ships[mine], g, sy, place, up, shot, body[3])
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
		var r: Node = arena.ships[id]
		Storage.current.stock_default(r)
		# A person at every seat and one who carries, as in the vault bench: with
		# nobody to carry the guns ran dry after a minute (weapons, 28 Dec).
		r.set_meta("crew_rule", true)
		r.set_meta("crew_start", 0)
		r.set_meta("dev_people", ["helm"] + CrewDrones.guns(r))
		r.set_meta("haul_time", rules.LOAD_SECS * r.seats().size())
		rules._bot_state[id] = {"goal": "raid", "dest": place, "base": p.ship_id, "sys": int(sy.id), "at": 1e9}
	print("POST RAID %s, %s, on %s (%s, radius %.0f m), adds %s" % [spec, "GROUND" if ground else "SPACE", sy.name, body[3], float(body[1]), ",".join(adds)])
	print("POST dock looks %s, foot %.0f m under its middle, %.0f m over the ground" % [str(-p.global_basis.z.round()), PostGround.HALF, p.global_position.distance_to(sy.offset + body[0]) - float(body[1]) - PostGround.HALF])
	var t0: float = rules.clock
	var first := -1.0
	var crashed := 0
	var log_at := 0.0
	var low := INF
	var hurt := {}   # raider -> when its hull was first hit
	while rules.clock - t0 < SECS:
		await get_tree().physics_frame
		var t: float = rules.clock - t0
		if leave >= 0.0 and _leave(ids, hurt, leave, t, p):
			get_tree().quit()
			return
		var alive: Array = ids.filter(func(i): return arena.ships.has(i) and arena.ships[i].alive)
		for i in ids:
			if not i in alive and arena.ships.has(i) and not arena.ships[i].has_meta("told_end"):
				var e: Node = arena.ships[i]
				e.set_meta("told_end", true)
				print("POST RAIDER LOST at %.0f s: brains %d, reactors %d, whole %.0f%%, hit last by %s" % [t, e.count_brains(), e.count_alive("reactor"), 100.0 * e.rest_fraction(), e.get_meta("last_harm", "-")])
		for i in alive:   # the one who carries
			Supply._bot_haul(arena.ships[i], 1.0 / Engine.physics_ticks_per_second)
			if "--post-mark" in OS.get_cmdline_user_args() and is_instance_valid(p) and p.hp[p.types.find("reactor")] > 0.0 and arena.ships[i].target_id == p.ship_id:
				arena.ships[i].target_module = p.types.find("reactor")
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
		if gone or silent or away or alive.is_empty() and leave < 0.0:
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


## --post-leave=SECS: every raider breaks off that long after its hull was first
## hit, the way a person does: nose away, full thrust, boost, no emergency jump.
## True once nobody is left inside the reach of the post's guns.
func _leave(ids: Array, hurt: Dictionary, secs: float, t: float, p: Node) -> bool:
	var open := false
	for i in ids:
		var s = rules.arena.ships.get(i)
		var d: float = s.global_position.distance_to(p.global_position) if s != null else 0.0
		if not hurt.has(i) and s != null and s.health_fraction() < 0.999:
			hurt[i] = t
		if hurt.has(i) and t - hurt[i] >= secs and s.alive and not s.has_meta("bench_left"):
			s.set_meta("bench_left", [t, d, s.health_fraction(), s.count_alive("thruster")])
		if s.has_meta("bench_left") and not s.has_meta("bench_done"):
			var way: Vector3 = (s.global_position - p.global_position).normalized()
			s.set_meta("test_helm", {"pilot": 1, "heading": way, "move": Vector3(0, 0, -1), "boost": true})
			if Engine.get_physics_frames() % 200 == 0 and s.alive:
				print("LV %.0f d %.0f v %.1f %.0f%% thr %d" % [t, d, s.velocity.length(), 100.0 * s.health_fraction(), s.count_alive("thruster")])
			if d > 700.0 or not s.alive:
				var l: Array = s.get_meta("bench_left")
				s.set_meta("bench_done", true)
				print("POST LEFT %s: %s, broke off at %.0f s (%.0f m, %.0f%%, %d thrusters), %.0f s later %.0f m, %.0f%%, %d thrusters" % ["%.0f s" % secs, "AWAY" if s.alive else "DEAD", l[0], l[1], 100.0 * l[2], l[3], t - l[0], d, 100.0 * s.health_fraction(), s.count_alive("thruster")])
		elif not s.alive and not s.has_meta("bench_done"):
			s.set_meta("bench_done", true)
			print("POST LEFT %.0f s: DEAD before it broke off, %.0f s" % [secs, t])
		open = open or not s.has_meta("bench_done")
	return not open


## Bots leave a silent post alone: here they go on, pilot and gunners, as they
## do with a person who shoots at it.
func _apart(p: Node, ids: Array) -> void:
	var arena: Node = rules.arena
	var t0: float = rules.clock
	var tell := 0.0
	while rules.clock - t0 < 180.0 and not FieldPost.shot_apart(p):
		await get_tree().physics_frame
		if rules.clock - t0 >= tell:
			print("POST APART %3.0f s  %.0f damage in %d hits  %s" % [tell, float(p.get_meta("apart_dmg", 0.0)), int(p.get_meta("apart_hits", 0)), str(ids.map(func(i): var s = arena.ships.get(i); return "-" if s == null or not s.alive else "%.0f m, ammo %s, aim %s, guns %s" % [s.global_position.distance_to(p.global_position), Storage.current.store(i), p.types[FieldPost.thickest(p)], range(s.types.size()).filter(func(g): return Defs.MODULES[s.types[g]].has("weapon")).map(func(g): return "%s %s %s" % [s.types[g], s.seat_of[g], "LOST" if s.hp[g] <= 0.0 else "%s cd%.1f mag%.0f %s" % [s.inputs.get(s.seat_of[g], {}).get("volley", "-"), s.cooldown[g], s.store[g], Gunnery.can_bear(s, g, Gunnery.fire_dir(s, g, (p.global_transform * p.cell_pos(FieldPost.thickest(p)) - s.global_position).normalized()))]])]))])
			tell += 15.0
		for id in ids:
			var s = arena.ships.get(id)
			if s != null and s.alive:
				s.target_id = p.ship_id
				s.set_meta("apart_t", Defs.game_time())
				s.set_meta("bench_apart", true)
				# A raid flies on to the post's middle: hold off like a person does.
				rules._bot_state[id].dest = p.global_position + (s.global_position - p.global_position).normalized() * 180.0
	print("POST APART after %.0f s, %.0f damage" % [rules.clock - t0, float(p.get_meta("apart_dmg", 0.0))])


## From the raider's seat: my ship on the sunny side of the post, a little
## above it, at three distances.
func _still(s: Node, g: Node, sy: Dictionary, place: Vector3, up: Vector3, file: String, body_kind: String) -> void:
	var sun: Vector3 = (sy.offset - place).slide(up).normalized().rotated(up, 0.5)
	var post: Node3D = rules.arena.ships.values().filter(func(q): return FieldPost.is_post(q))[0]
	var k := 0
	var ways: Array = [[700.0, 0.35], [300.0, 0.15], [150.0, 0.2]]
	if "--post-cam" in OS.get_cmdline_user_args():
		ways = []
	var rock := body_kind == "giant_asteroid"   # its up is any way: the pilot's own stays level
	if rock:
		ways = [[450.0, 0.45], [170.0, 0.3]]
	if "--post-cam" in OS.get_cmdline_user_args():
		ways = []
	if "--post-bare" in OS.get_cmdline_user_args():   # the ground alone: does a pilot find the level place by eye?
		ways = [[170.0, 0.3], [170.0, 1.2], [350.0, 1.2], [900.0, 0.6]]   # beside it, then looking down on it
		post.alive = false
		PostGround.step(rules.arena)
		for w in rules.arena.ground_works.duplicate():
			PostGround._drop(rules.arena, w)
		rules.arena.ships.erase(post.ship_id)
		post.queue_free()
	if rock and "--post-marks" in OS.get_cmdline_user_args():
		for n in 2:
			var marks := GiantAsteroid.site_marks(n)
			var f := GiantAsteroid.of(sy)
			rules.arena.add_child(marks)
			marks.global_transform = Transform3D(Basis.IDENTITY, sy.offset) * GiantAsteroid.at(f)
	for d in ways:
		var way: Vector3 = sun + up * float(d[1])
		if rock and d[1] < 1.0:
			way = way.slide(Vector3.UP)   # from its own height, as a pilot comes in
		var from: Vector3 = place + way.normalized() * float(d[0])
		for n in 40:
			g.place(s, int(sy.id), from)
			s.velocity = Vector3.ZERO
			s.look_at(place, up if not rock else Vector3.UP)
			s.rotate(up if not rock else s.global_basis.y, -0.2)   # the post beside my own ship, not behind it
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%s%d.jpg" % [file, k], 0.92)
		k += 1
	if rock and ways.size() > 0 and not "--post-bare" in OS.get_cmdline_user_args():   # out of the seat, the ship standing beside the slab
		var side := sun.slide(up).normalized()
		var beside: Vector3 = side * (PostGround.PAD + s.radius + 18.0) - up * (PostGround.HALF - s.radius * 0.7 - 12.0)
		s.look_at(s.global_position - side, up)   # its nose to the post
		rules.arena.request_stand()
		for n in 50:
			g.place(s, int(sy.id), place + beside)
			s.velocity = Vector3.ZERO
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%sfoot.jpg" % file, 0.92)
	if ways.size() > 0:
		print("POST SHOT DONE")
		get_tree().quit()
		return
	# The same place from a camera of its own, without the display.
	var ctl: Node = rules.arena.controller
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	ctl._split.set_process(false)
	ctl.set_process(false)
	get_viewport().disable_3d = false
	var cam := Camera3D.new()
	cam.far = 200000.0
	rules.arena.add_child(cam)
	cam.make_current()
	g.place(s, int(sy.id), place + sun.rotated(up, 1.6) * 260.0 + up * 120.0)   # near, or the post is not drawn
	PostGround.show_all = true
	PostGround.step(rules.arena)
	k = 0
	for d in [[900.0, 0.55, 0.0], [260.0, 0.12, 0.0], [110.0, 0.25, 0.5], [150.0, 0.1, PI], [110.0, 0.25, 0.5]]:   # the fourth from the night side, the last one of the ruin
		if k == 4:
			post.alive = false
			PostGround.step(rules.arena)
		var from: Vector3 = place + (sun.rotated(up, d[2]) + up * float(d[1])).normalized() * float(d[0])
		cam.look_at_from_position(from, place - up * 8.0, up)
		for n in 4:
			await get_tree().process_frame
			post.visible = k < 4   # whoever sees it or not
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_jpg("%scam%d.jpg" % [file, k], 0.92)
		k += 1
	print("POST SHOT DONE")
	get_tree().quit()


## Guard of the ground works (--post-raid=x --post-ground --post-works-test):
## the guns see out, rock stops shots, nothing moves the post, a ruin stays.
func _works(p: Node, posts, place: Vector3, up: Vector3) -> void:
	var arena: Node = rules.arena
	var bad := []
	var check := func(ok: bool, what: String) -> void:
		print("WORKS %s %s" % ["ok  " if ok else "FAIL", what])
		if not ok:
			bad.append(what)
	for what in ["guns", "guns", "heavy"]:
		posts.buy(p, what)
	posts.finish(p)
	PostGround.step(arena)
	check.call(arena.ground_works.size() == 1, "one ground works stands under the post")
	if arena.ground_works.is_empty():
		get_tree().quit(1)
		return
	var g: Dictionary = arena.ground_works[0]
	# How much of the open sky (level and up) does each gun lose to the works?
	for i in p.types.size():
		if p.ghost[i] or not Defs.WEAPONS.has(str(p.types[i])):
			continue
		var free := 0
		var lost := 0
		for k in 600:   # evenly round a ball
			var y := 1.0 - 2.0 * (k + 0.5) / 600.0
			var a := k * 2.39996
			var dir := Vector3(cos(a) * sqrt(1.0 - y * y), y, sin(a) * sqrt(1.0 - y * y))
			if dir.dot(up) < 0.0 or Gunnery.can_bear(p, i, dir) != "":
				continue
			arena.ground_works = []
			var before: bool = Gunnery.predict_hit(p, i, dir).get("rock", false)
			arena.ground_works = [g]
			if not before:
				free += 1
				if Gunnery.predict_hit(p, i, dir).get("rock", false):
					lost += 1
		var high: float = (p.to_global(p.cell_pos(i)) - g.at).dot(up)
		print("WORKS gun %d %s at %.0f m: %d ways out, %d closed by the works" % [i, p.types[i], high, free, lost])
		if free > 40:   # the kit's tail gun points into the ground on any world
			check.call(lost <= free * 0.15, "gun %d keeps at least 85 %% of its sky" % i)
	check.call(p.global_position.distance_to(place) < 0.1, "the post has not moved")
	# A ship pushed into a leg is stopped by it.
	var me: Node = arena.ships.values().filter(func(s): return s != p and s.alive)[0]
	var leg: Array = g.solids[8]
	me.system = p.system
	me.global_position = leg[0] + (leg[0] - g.at).slide(up).normalized() * (float(leg[1]) + me.radius * 0.3)
	me.velocity = Vector3.ZERO
	arena._collide_rocks(me)
	check.call(me.global_position.distance_to(leg[0]) >= float(leg[1]) + me.radius * 0.69, "a hull does not go through a leg")
	arena._collide_rocks(p)
	check.call(p.global_position.distance_to(place) < 0.1, "the works do not push the post")
	# It falls: the ruin stays, and goes when a post stands there again.
	p.alive = false
	PostGround.step(arena)
	check.call(arena.ground_works.size() == 1 and g.post == 0 and PostGround.ruins(arena).size() == 1, "a ruin stays when the post falls")
	check.call(PostGround.near(arena, g.at, int(p.system)).size() > 40, "the ruin is solid")
	var again: Node = posts.raise(1, place, 0.0, int(p.system))
	PostGround.step(arena)
	check.call(arena.ground_works.size() == 1 and arena.ground_works[0].post == again.ship_id, "a new post takes the ruin's place")
	print("WORKS GUARD %s" % ("PASS" if bad.is_empty() else "FAIL: " + ", ".join(bad)))
	get_tree().quit(0 if bad.is_empty() else 1)


## The way down with the pilot's own controls (--post-raid=x --post-ground
## --post-land): from 1500 m to the dock on top, off again, then down beside
## the slab. Counts what the ship loses and what it bumps into.
func _land(p: Node, sy: Dictionary, place: Vector3, up: Vector3) -> void:
	var arena: Node = rules.arena
	var g: Node = rules.galaxy
	var id: int = arena.spawn_ship_at(p.team, "Vanguard", {}, place + up * 1500.0, 0.0, int(sy.id))
	for k in 3:
		await get_tree().physics_frame
	var s: Node = arena.ships[id]
	var side := up.cross(Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT).normalized()
	g.place(s, int(sy.id), place + up * 1500.0 + side * 300.0)
	print("POST LAND %s, half length %.0f m, post top %.0f m over the ground" % [s.design.name, s.radius, PostGround.HALF + 9.5 * Unit.CELL + PostGround.PAD_H])
	var bad := []
	for leg in [["to the dock", up * (9.5 * Unit.CELL + s.radius + 12.0), 150.0], ["off again", up * 300.0 + side * 200.0, 120.0], ["beside the slab", side * (PostGround.PAD + s.radius + 25.0) - up * (PostGround.HALF - s.radius * 0.7 - 12.0), 120.0]]:
		var goal: Vector3 = place + leg[1]
		var hull: float = s.health_fraction()
		var held := 0.0
		var t := 0.0
		s.set_meta("last_harm", "-")
		while t < float(leg[2]) and held < 6.0:
			var gap: Vector3 = goal - s.global_position
			# SHIFT held while far, let go in time; far off the nose points where it goes, near the spot it is level.
			var fast: bool = gap.length() > maxf(200.0, s.velocity.length() * 9.0) and (-s.global_basis.z).dot(gap.normalized()) > 0.9
			var nose: Vector3 = gap.normalized() if gap.length() > 60.0 else side.cross(up)
			var push: Vector3 = s.global_basis.inverse() * (gap.normalized() * minf(6.0, gap.length() / 5.0) - s.velocity).limit_length(1.0)
			s.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": nose, "move": push if not fast else Vector3(0, 0, -1), "volley": 0, "cruise": fast})
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			if fmod(t, 10.0) < 0.017:
				print("POST LAND   %3.0f s  %5.0f m off  %4.1f m/s  accel %.1f  %s" % [t, gap.length(), s.velocity.length(), s.fwd_accel, s.jump_note])
			held = held + get_physics_process_delta_time() if gap.length() < 12.0 and s.velocity.length() < 4.0 else 0.0
		var docked: bool = arena.economy.docked_base(s) == p
		print("POST LAND %s: %.0f s, ends %.0f m from the spot at %.1f m/s, docked %s, hull %.0f%% -> %.0f%%, hit by %s, %s" % [leg[0], t, goal.distance_to(s.global_position), s.velocity.length(), docked, hull * 100.0, s.health_fraction() * 100.0, s.get_meta("last_harm", "-"), "held" if held >= 6.0 else "NOT HELD"])
		if held < 6.0 or s.health_fraction() < hull - 0.001:
			bad.append(leg[0])
		if leg[0] == "to the dock" and not docked:
			bad.append("docking")
	print("POST LAND %s" % ("PASS" if bad.is_empty() else "FAIL: " + ", ".join(bad)))
	get_tree().quit(0 if bad.is_empty() else 1)
