extends Node3D
## Short scripted clips for G's preview pack (looks only, no gameplay):
##   xvfb-run ... godot --rendering-driver opengl3 --path . --resolution 1280x720 \
##     --write-movie /tmp/reel.avi --fixed-fps 30 res://assets/scenes/preview_reel.tscn -- --clip=duel
## Clips: duel (lasers, missiles, cannon, a part blows, ship dies), blast (close
## explosions and lingering smoke for the killcam), bolts (volleys past the lens).

const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")

var clip := "duel"
var t := 0.0
var length := 20.0
var cam: Camera3D
var blue: Node3D
var red: Node3D
var fx: Node3D
var events: Array = []     # [time, Callable], sorted
var shots: Array = []      # {node, from, to, t0, dur, hit: Callable}
var cam_path: Callable
var fall_proc: Callable
var fallers: Array = []   # bhfight: {node, spin, lag, ...} falling into the hole


var still_t := -1.0       # --still=T --out=x.png: save the frame at time T and quit
var still_out := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--clip="):
			clip = a.substr(7)
		elif a.begins_with("--still="):
			still_t = float(a.substr(8))
		elif a.begins_with("--out="):
			still_out = a.substr(6)
	cam = Camera3D.new()
	cam.fov = 50
	cam.far = 20000
	add_child(cam)
	fx = Node3D.new()
	fx.name = "Fx"
	add_child(fx)
	ArtFx.quality = 2
	call("_clip_" + clip)
	events.sort_custom(func(a, b): return a[0] < b[0])


func _ship(design: String, team: int, pos: Vector3, yaw: float) -> Node3D:
	var s := CombatShip.new()
	s.setup({"id": team + 1, "team": team, "design": design, "pos": pos})
	add_child(s)
	s.set_view_team(0)
	s.position = pos
	s.rotation.y = deg_to_rad(yaw)
	var tag = s.get("_tag")
	if tag:
		tag.visible = false
	var bubble = s.get("_shield_mesh")   # placeholder bubble: shield looks are not done
	if bubble:
		bubble.visible = false
	s.set_process(false)   # a prop: no HUD tag, no game logic
	return s


func _mid(s: Node3D) -> Vector3:
	var m := Vector3.ZERO
	for i in s.cells.size():
		m += s.cell_pos(i) / s.cells.size()
	return s.global_transform * m


func _part_pos(s: Node3D, i: int) -> Vector3:
	return s.global_transform * s.cell_pos(clampi(i, 0, s.cells.size() - 1))


func _parts_of(s: Node3D, fam: String) -> Array:
	var out := []
	for i in s.types.size():
		if Defs.family(s.types[i]) == fam:
			out.append(i)
	return out


## Soot on whichever ship the hit landed on (as the game's _impact does).
func _mark(p: Vector3, radius: float, heavy := false) -> void:
	var best: Node3D = null
	var bd := 1e9
	for sh in [blue, red]:
		if sh and is_instance_valid(sh) and sh.visible:
			var d: float = _mid(sh).distance_to(p)
			if d < bd:
				bd = d
				best = sh
	if best:
		HullDamage.of(best).add_hit(p, radius)
		_wear(best, p, 2 if heavy else 1)
	if heavy:
		ArtFx.chunks(fx, p, 6, 9.0, 0.35, 2.5, ArtFx._shards())


## Same two stages as the game: hits wear the part they land on; worn
## through, it is destroyed, flies off burning and leaves a hole (G pack-3:
## "some of the tiles hit should have broken off").
var _wear_n: Dictionary = {}
var _fx_root: Node3D:   # ships throw their shards here (CombatShip._shed_shard)
	get:
		return fx


func _wear(sh: Node3D, p: Vector3, amount: int) -> void:
	var local: Vector3 = sh.global_transform.affine_inverse() * p
	var best := -1
	var bd: float = sh.CELL * 1.6
	for i in sh.cells.size():
		if sh.ghost[i] or Defs.family(sh.types[i]) in ["helm", "bridge", "command", "reactor"]:
			continue
		var d: float = sh.cell_pos(i).distance_to(local)
		if d < bd:
			bd = d
			best = i
	if best < 0:
		return
	var key := Vector2i(sh.get_instance_id(), best)
	_wear_n[key] = int(_wear_n.get(key, 0)) + amount
	if _wear_n[key] >= 4:
		sh.arena_node = self
		sh._destroy_part(best)


func at(time: float, f: Callable) -> void:
	events.append([time, f])


## A projectile flying from a to b over dur seconds; on arrival hit.call(b).
func fire(time: float, weapon: String, col: Color, a: Vector3, b: Vector3, speed: float, hit: Callable, big := 1.0) -> void:
	at(time, func():
		var n := ShotLook.make(weapon, col, big)
		fx.add_child(n)
		n.global_position = a
		var dir := (b - a).normalized()
		# Projectile space: +Y points backwards (nose at -Y).
		var y := -dir
		var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
		n.global_basis = Basis(x, y, x.cross(y))
		if Defs.WEAPONS.get(weapon, {}).get("look", "") == "missile" or weapon.begins_with("rocket"):
			ArtFx.rocket_exhaust(n, big)
		ArtFx.weapon_fired(fx, null, weapon, a, dir, big)
		Sfx.weapon(weapon, a, 2.0 if col == Color("fffbe8") else 0.0)
		# Same rule as the game (arena.visual_stop): the shot ends on the
		# hull face it reaches first, never inside the part it was aimed at,
		# and the mesh trails behind its nose.
		var stop := b
		var best := INF
		for sh in [blue, red]:
			if sh == null or not is_instance_valid(sh) or not sh.has_method("hull_entry"):
				continue
			var e = sh.hull_entry(a, b + dir * sh.CELL * 3.0)
			if e != null and a.distance_to(e) < best:
				best = a.distance_to(e)
				stop = e
		var tip: float = n.get_aabb().size.y * 0.5
		shots.append({"node": n, "a": a, "b": stop, "t0": t, "dur": a.distance_to(stop) / speed, "hit": hit,
			"tip": tip, "tip0": tip, "dir": dir, "speed": speed}))


func _process(delta: float) -> void:
	t += delta
	while not events.is_empty() and events[0][0] <= t:
		var e = events.pop_front()
		(e[1] as Callable).call()
	var keep := []
	for s in shots:
		var k: float = (t - s.t0) / s.dur
		if k >= 1.0 and not s.has("landed"):
			s["landed"] = true
			(s.hit as Callable).call(s.b)
		if s.has("landed"):
			# Nose stays on the hull; the tail runs in and is gone.
			s.tip = maxf(0.0, s.tip - maxf(s.speed, 60.0) * delta)
			if s.tip <= 0.05:
				s.node.queue_free()
				continue
		var nose: Vector3 = (s.a as Vector3).lerp(s.b, minf(k, 1.0))
		s.node.global_position = nose - s.dir * s.tip
		if s.tip0 > 0.01:
			s.node.scale = Vector3(1.0, maxf(0.02, s.tip / s.tip0), 1.0)
		keep.append(s)
	shots = keep
	if cam_path.is_valid():
		cam_path.call(t)
		cam.global_position += ArtFx.shake_offset(cam.global_position, delta)
	if fall_proc.is_valid():
		fall_proc.call(t, delta)
	if still_t >= 0.0 and t >= still_t:
		get_viewport().get_texture().get_image().save_png(still_out)
		get_tree().quit()
	if t >= length:
		get_tree().quit()


# --- clips -----------------------------------------------------------------------

func _clip_duel() -> void:
	length = 19.0
	WorldArt.build(self, {"mood": "common", "seed": 5, "sun_dir": Vector3(0.6, 0.5, 0.4)})
	blue = _ship("Vanguard", 0, Vector3(0, 0, 0), 20.0)
	red = _ship("Ranger", 1, Vector3(-14, 4, -62), 160.0)
	var bm := _mid(blue)
	var rm := _mid(red)
	var mine := Color("fffbe8")
	var theirs := Clarity.hull(1)
	cam_path = func(tt: float):
		# Slow drift past the blue ship's flank, looking toward the enemy.
		var k := clampf(tt / 19.0, 0.0, 1.0)
		var side := Vector3(28.0 - 20.0 * k, 9.0 - 3.0 * k, 22.0 - 14.0 * k)
		cam.global_position = bm + side
		cam.look_at(bm.lerp(rm, 0.35 + 0.35 * smoothstep(0.55, 0.85, k)) + Vector3(0, 2, 0))
	var guns := _parts_of(blue, "laser") + _parts_of(blue, "cannon")
	if guns.is_empty():
		guns = [0]
	var targets := _parts_of(red, "laser") + _parts_of(red, "thruster") + _parts_of(red, "reactor")
	if targets.is_empty():
		targets = [0]
	var hit_small := func(p: Vector3):
		ArtFx.hull_sparks(fx, p, (bm - p).normalized(), false)
		ArtFx.shot_pop(fx, p, 0.7)
		_mark(p, 2.0)
		Sfx.hit(p, 0.12)
	var hit_big := func(p: Vector3):
		ArtFx.explosion(fx, p, 3.0)
		_mark(p, 3.2, true)
		Sfx.hit(p, 0.5)
		Sfx.boom(p, 3.0)
		if p.distance_to(bm) < 30.0:
			Sfx.ui("alarm_hit_on_you", -2.0)   # their missiles land on YOUR ship
	# 1. Your laser volleys.
	for v in 3:
		for g in guns.size():
			var a := _part_pos(blue, guns[g]) + Vector3(0, 1.2, 0)
			var b := _part_pos(red, targets[(v + g) % targets.size()]) + Vector3(randf_range(-1, 1), 0.8, randf_range(-1, 1))
			fire(1.0 + v * 1.4 + g * 0.09, "laser_m", mine, a, b, 260.0, hit_small)
	# 2. Their missiles come in; one gets through.
	var red_guns := _parts_of(red, "rocket") + _parts_of(red, "laser") + _parts_of(red, "cannon")
	if red_guns.is_empty():
		red_guns = [0]
	var blue_hits := _parts_of(blue, "armor") + _parts_of(blue, "hull")
	for k in 3:
		var a := _part_pos(red, red_guns[k % red_guns.size()]) + Vector3(0, 1.0, 0)
		var b := _part_pos(blue, blue_hits[(k * 7) % blue_hits.size()]) + Vector3(0, 1.0, 0)
		fire(5.2 + k * 0.45, "rocket_m", theirs, a, b, 70.0, hit_big)
	# 3. Your cannon answers.
	for k in 4:
		var a := _part_pos(blue, guns[k % guns.size()]) + Vector3(0, 1.2, 0)
		var b := _part_pos(red, targets[(k * 3) % targets.size()]) + Vector3(0, 0.8, 0)
		fire(9.0 + k * 0.7, "cannon_m", mine, a, b, 180.0, hit_big)
	# 4. A part blows, then the ship goes.
	at(12.5, func():
		ArtFx.explosion(fx, _part_pos(red, targets[0]) + Vector3(0, 1, 0), 6.0)
		Sfx.part_break(red.types[targets[0]], _part_pos(red, targets[0])))
	for v in 2:
		for g in guns.size():
			var a := _part_pos(blue, guns[g]) + Vector3(0, 1.2, 0)
			var b := rm + Vector3(randf_range(-4, 4), 1.0, randf_range(-4, 4))
			fire(13.4 + v * 0.8 + g * 0.08, "laser_m", mine, a, b, 260.0, hit_small)
	at(15.2, func():
		ArtFx.ship_death(fx, red)   # plays its own sound (Sfx.ship_death)
		red.visible = false)


func _clip_blast() -> void:
	# Killcam distance: explosions 10-25 m from the lens, smoke lingering.
	length = 12.0
	WorldArt.build(self, {"mood": "common", "seed": 5, "sun_dir": Vector3(0.4, 0.7, 0.5)})
	red = _ship("Ranger", 1, Vector3(0, 0, 0), 90.0)
	var rm := _mid(red)
	cam_path = func(tt: float):
		var a := deg_to_rad(40.0 + tt * 6.0)
		cam.global_position = rm + Vector3(sin(a) * 26.0, 8.0, cos(a) * 26.0)
		cam.look_at(rm)
	var ids := range(red.cells.size())
	ids.shuffle()
	for k in 6:
		var i: int = ids[k * 3 % ids.size()]
		at(0.6 + k * 0.9, func():
			ArtFx.explosion(fx, _part_pos(red, i) + Vector3(0, 1.0, 0), 2.0 + (k % 3) * 1.5)
			Sfx.part_break(red.types[i], _part_pos(red, i)))
	at(7.0, func():
		ArtFx.ship_death(fx, red)   # plays its own sound (Sfx.ship_death)
		red.visible = false)


func _clip_bolts() -> void:
	# Volleys streaking past the lens from behind your own guns.
	length = 9.0
	WorldArt.build(self, {"mood": "nebula", "seed": 3, "sun_dir": Vector3(0.3, 0.6, -0.7)})
	blue = _ship("Vanguard", 0, Vector3(0, 0, 0), 0.0)
	red = _ship("Ranger", 1, Vector3(8, 4, -55), 200.0)
	var bm := _mid(blue)
	var rm := _mid(red)
	var g0 := _parts_of(blue, "laser")
	var over: Vector3 = _part_pos(blue, g0[0]) if not g0.is_empty() else bm
	cam_path = func(tt: float):
		# Low over your own guns, looking down the line of fire.
		cam.global_position = over + Vector3(-6.0 + tt * 0.5, 6.5, 14.0 - tt * 0.6)
		cam.look_at(rm + Vector3(0, 1, 0))
	var guns := _parts_of(blue, "laser") + _parts_of(blue, "cannon")
	if guns.is_empty():
		guns = [0]
	var hit := func(p: Vector3):
		ArtFx.hull_sparks(fx, p, Vector3.BACK, true)
		ArtFx.shot_pop(fx, p, 1.0)
		_mark(p, 2.4, true)
		Sfx.hit(p, 0.3)
	for v in 6:
		for g in guns.size():
			var a := _part_pos(blue, guns[g]) + Vector3(0, 1.2, 0)
			var b := _part_pos(red, randi() % red.cells.size()) + Vector3(0, 1.0, 0)
			var w: String = ["laser_m", "laser_l", "cannon_m"][v % 3]
			fire(0.4 + v * 1.35 + g * 0.07, w, Color("fffbe8"), a, b, 160.0 if w == "cannon_m" else 220.0, hit)


func _clip_damage() -> void:
	# Escalating part damage: a third of the parts cracked, a sixth glowing,
	# seen close, at fight distance and far (G: read who is winning).
	length = 9.0
	WorldArt.build(self, {"mood": "common", "seed": 5, "sun_dir": Vector3(0.4, 0.7, 0.5)})
	red = _ship("Ranger", 1, Vector3(0, 0, 0), 90.0)
	var rm := _mid(red)
	for i in red.types.size():
		var r := float(i * 7 % 6)
		var f := 1.0
		if r < 2.0:
			f = 0.5
		elif r < 3.0:
			f = 0.18
		elif r > 4.5:
			f = 0.0   # broken (FTL), at a few steps toward breaking off
		red.hp[i] = red.max_hp[i] * f
		if f <= 0.0 and "ruin_shown" in red:
			if red.ruin_shown.size() != red.types.size():
				red.ruin_shown.resize(red.types.size())
			red.ruin_shown[i] = i % 4
		red._paint(i)
	cam_path = func(tt: float):
		var dist: float = 18.0 if tt < 3.0 else (60.0 if tt < 6.0 else 160.0)
		var a := deg_to_rad(30.0 + tt * 8.0)
		cam.global_position = rm + Vector3(sin(a) * dist, dist * 0.35, cos(a) * dist)
		cam.look_at(rm)


func _clip_deaths() -> void:
	# Sound review (G pack 2): three ship deaths, small -> big, each with
	# its FTL-style sound beats on ArtFx.ship_death's clock.
	length = 22.0
	WorldArt.build(self, {"mood": "common", "seed": 7, "sun_dir": Vector3(0.4, 0.7, 0.5)})
	var small := _ship("Mosquito", 1, Vector3(-40, 0, 10), 60.0)
	var mid := _ship("Ranger", 1, Vector3(0, 0, 10), 90.0)
	var huge := _ship("Beacon", 1, Vector3(50, 0, -30), 120.0)
	var c := (_mid(small) + _mid(mid) + _mid(huge)) / 3.0
	cam_path = func(tt: float):
		cam.global_position = c + Vector3(-10.0 + tt * 0.6, 55.0, 95.0)
		cam.look_at(c)
	for e in [[1.0, small], [5.0, mid], [11.0, huge]]:
		var s: Node3D = e[1]
		at(e[0], func():
			print("REEL death %s parts=%d at %.2f" % [s.design_name if s.get("design_name") else s.name, s.types.size(), t])
			ArtFx.ship_death(fx, s)
			print("REEL bam at %.2f" % (t + ArtFx.last_chain_time))
			s.visible = false)
func _clip_soot() -> void:
	# Hits darken the plates around them (soot, ember while fresh); heavy
	# ones knock chips off. Shots land on every side while the camera orbits.
	length = 9.0
	WorldArt.build(self, {"mood": "common", "seed": 5, "sun_dir": Vector3(0.4, 0.7, 0.5)})
	red = _ship("Ranger", 1, Vector3(0, 0, 0), 90.0)
	var rm := _mid(red)
	cam_path = func(tt: float):
		var a := deg_to_rad(20.0 + tt * 22.0)
		cam.global_position = rm + Vector3(sin(a) * 30.0, 9.0, cos(a) * 30.0)
		cam.look_at(rm)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for k in 26:
		var i: int = rng.randi() % red.cells.size()
		var c := _part_pos(red, i)
		var out := (c - rm)
		out.y *= 0.3
		var p := c + out.normalized() * 1.0
		var heavy := k % 4 == 0
		at(0.3 + k * 0.28, func():
			ArtFx.hull_sparks(fx, p, out.normalized(), heavy)
			ArtFx.shot_pop(fx, p, 1.0 if heavy else 0.6)
			_mark(p, 3.0 if heavy else 1.8, heavy)
			Sfx.hit(p, 0.5 if heavy else 0.15))


func _clip_bhfight() -> void:
	# G 16:48: ships fighting near a black hole; yours breaks apart (no
	# explosion) and falls in. Wide disc, the hole's own sky, no sound.
	length = 20.0
	var g: Dictionary = Gen.generate(3, {"teams": 2, "systems": 5, "system_types": ["blackhole", "blackhole", "blackhole", "blackhole", "blackhole"]}, 6)
	var sy: Dictionary = g.systems[0]
	for x in g.systems:
		if x.type == "blackhole":
			sy = x
			break
	var st: Dictionary = Gen.star_of(sy)
	var K := float(st.kill)
	WorldArt.set_mood(self, "black_hole", 93 + int(sy.id), Vector3.ZERO, "blackhole")
	var bh := PhenomenaArt.black_hole(float(st.r), K, float(st.heat), int(sy.id), false, "devourer")
	add_child(bh)
	print("[bhfight] kill %.0f heat %.0f" % [K, float(st.heat)])
	# The disc lights the hulls: warm key from the hole, cool fill.
	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.8, 0.58)
	key.light_energy = 1.35
	add_child(key)
	key.look_at_from_position(Vector3.ZERO, Vector3(0.2, 0.5, 1.0), Vector3.UP)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.55, 0.65, 1.0)
	fill.light_energy = 0.45
	add_child(fill)
	fill.look_at_from_position(Vector3.ZERO, Vector3(-0.6, -0.2, -0.5), Vector3.UP)
	# Camera side: along the sky's galaxy band, so the lens bends it.
	var f := Vector3.BACK
	for env in find_children("*", "WorldEnvironment", true, false):
		var sm := (env as WorldEnvironment).environment.sky.sky_material as ShaderMaterial
		if sm:
			var bd: Vector3 = sm.get_shader_parameter("band_dir")
			if bd.normalized().cross(Vector3.UP).length() > 0.05:
				f = bd.normalized().cross(Vector3.UP).normalized()
	var right := (-f).cross(Vector3.UP).normalized()
	var D := K * 22.0
	var bpos := f * D + Vector3.UP * D * 0.17
	blue = _ship("Vanguard", 0, bpos, 0.0)
	# The enemies sit between you and the hole: the fight plays out against it.
	red = _ship("Ravager", 1, bpos - f * 115.0 + right * 38.0 + Vector3.UP * 12.0, 0.0)
	var red2 := _ship("Ranger", 1, bpos - f * 95.0 - right * 50.0 - Vector3.UP * 5.0, 0.0)
	blue.look_at(red.global_position, Vector3.UP)
	red.look_at(blue.global_position, Vector3.UP)
	red2.look_at(blue.global_position, Vector3.UP)
	blue.arena_node = self
	var bm := _mid(blue)
	var rm := _mid(red)
	var r2m := _mid(red2)
	var mine := Color("fffbe8")
	var theirs := Clarity.hull(1)
	# --- the fight (0-9.5 s) ---
	var my_guns := _parts_of(blue, "laser") + _parts_of(blue, "cannon")
	if my_guns.is_empty():
		my_guns = [0]
	var hit_them := func(p: Vector3):
		ArtFx.hull_sparks(fx, p, (bm - p).normalized(), false)
		ArtFx.shot_pop(fx, p, 0.8)
		Sfx.hit(p, 0.12)
	var hit_me := func(p: Vector3):
		ArtFx.hull_sparks(fx, p, (rm - p).normalized(), true)
		ArtFx.shot_pop(fx, p, 1.1)
		HullDamage.of(blue).add_hit(p, 3.0)
		_wear(blue, p, 2)
		ArtFx.chunks(fx, p, 5, 8.0, 0.3, 2.0, ArtFx._shards())
	var hit_me_big := func(p: Vector3):
		ArtFx.explosion(fx, p, 2.6)
		HullDamage.of(blue).add_hit(p, 4.0)
		_wear(blue, p, 4)
		ArtFx.chunks(fx, p, 7, 10.0, 0.35, 2.5, ArtFx._shards())
	for v in 4:
		for gi in my_guns.size():
			var a := _part_pos(blue, my_guns[gi]) + Vector3(0, 1.2, 0)
			var tgt := rm if (v + gi) % 2 == 0 else r2m
			var b := tgt + Vector3(randf_range(-5, 5), randf_range(0, 2), randf_range(-5, 5))
			fire(0.6 + v * 1.6 + gi * 0.08, "laser_m" if v % 2 == 0 else "cannon_m", mine, a, b, 240.0, hit_them)
	var their_guns := _parts_of(red, "laser") + _parts_of(red, "cannon") + _parts_of(red, "rocket")
	if their_guns.is_empty():
		their_guns = [0]
	var targets: Array = []
	for i in blue.types.size():
		if not Defs.family(blue.types[i]) in ["helm", "bridge", "command", "reactor"]:
			targets.append(i)
	targets.shuffle()
	var ti := 0
	for v in 6:
		for k in 3:
			var src: Node3D = red if k < 2 else red2
			var a := (_part_pos(red, their_guns[(v + k) % their_guns.size()]) if src == red else r2m) + Vector3(0, 1.0, 0)
			var b := _part_pos(blue, targets[ti % targets.size()]) + Vector3(0, 0.8, 0)
			ti += 1
			var w: String = ["laser_m", "cannon_m", "rocket_m"][(v + k) % 3]
			var sp: float = 70.0 if w == "rocket_m" else (170.0 if w == "cannon_m" else 230.0)
			fire(1.2 + v * 1.25 + k * 0.17, w, theirs, a, b, sp, hit_me_big if w != "laser_m" else hit_me)
	# --- she breaks up (no explosion): sections tear away (8.5-10 s) ---
	var cut := func(sel: Callable, push: Vector3):
		var grp := PackedInt32Array()
		for i in blue.types.size():
			if not blue.ghost[i] and not Defs.family(blue.types[i]) in ["helm", "bridge", "command"] and sel.call(blue.cell_pos(i)):
				grp.append(i)
		if grp.size() < 2:
			return
		var before := fx.get_child_count()
		blue._break_away(grp, -1, push, Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * 0.35)
		for c in fx.get_children().slice(before):
			if c is WreckChunk:
				c.set_process(false)
				fallers.append({"node": c, "spin": Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(0.15, 0.4), "lag": randf_range(0.2, 1.0)})
	var zs: Array = []
	var xs: Array = []
	for i in blue.types.size():
		zs.append(blue.cell_pos(i).z)
		xs.append(blue.cell_pos(i).x)
	zs.sort()
	xs.sort()
	var z_lo: float = zs[int(zs.size() * 0.28)]
	var z_hi: float = zs[int(zs.size() * 0.75)]
	var x_hi: float = xs[int(xs.size() * 0.7)]
	at(8.4, func(): cut.call(func(c: Vector3): return c.z < z_lo, -right * 2.0))
	at(9.1, func(): cut.call(func(c: Vector3): return c.z > z_hi, right * 1.5 + Vector3.UP))
	at(9.7, func(): cut.call(func(c: Vector3): return c.x > x_hi, Vector3.UP * 2.0))
	# --- the fall (10-20 s): everything spirals in with the spin, stretched
	# by the tides, and seems to freeze at the horizon, red-shifted ---
	at(9.9, func():
		fallers.append({"node": blue, "spin": Vector3(0.05, 0.12, 0.2), "lag": 0.0}))
	var red_mat := StandardMaterial3D.new()
	red_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	red_mat.albedo_color = Color(0.85, 0.25, 0.12, 0.0)
	red_mat.disable_fog = true
	fall_proc = func(tt: float, dt: float):
		for fa in fallers:
			var n: Node3D = fa.node
			if not is_instance_valid(n):
				continue
			if not fa.has("p0"):
				fa["p0"] = n.global_position
				fa["t0"] = tt
				fa["b0"] = n.global_basis
			var u := maxf(tt - float(fa.t0) - float(fa.lag), 0.0)
			var p0: Vector3 = fa.p0
			var r0 := p0.length()
			var rf := K * 1.04
			# Slow start, speeding up, then hanging just outside the horizon.
			var k := 1.0 - exp(-pow(u / 6.5, 2.2))
			var r := lerpf(r0, rf, k)
			var ang := 0.9 * k * k   # dragged round with the spin (+ about the disc normal)
			var dir := p0.normalized().rotated(Vector3.UP, ang)
			dir = (dir - Vector3.UP * dir.y * k * 0.85).normalized()
			n.global_position = dir * r
			var spin: Vector3 = fa.spin
			var rot := Basis.from_euler(spin * u)
			# Tides: stretched along the fall, squeezed across it.
			var s := 1.0 + 2.2 * pow(K / maxf(r, K), 3.0) * k
			var radial := Basis(Quaternion(Vector3.RIGHT, -dir))
			var stretch := radial * Basis.from_scale(Vector3(s, 1.0 / sqrt(s), 1.0 / sqrt(s))) * radial.inverse()
			n.global_basis = stretch * rot * (fa.b0 as Basis)
			# Redshift as it nears the horizon: hull goes dull red, then dims.
			var red_k := smoothstep(0.55, 0.97, k)
			if red_k > 0.0 and not fa.has("red"):
				fa["red"] = true
				var mat := red_mat.duplicate() as StandardMaterial3D
				fa["mat"] = mat
				for gi in n.find_children("*", "GeometryInstance3D", true, false):
					(gi as GeometryInstance3D).material_overlay = mat
			if fa.has("mat"):
				var m: StandardMaterial3D = fa.mat
				m.albedo_color = Color(0.7 - 0.4 * red_k, 0.12, 0.05, red_k * 0.92)
	# --- camera: over your ship's shoulder, then chasing the hulk down ---
	cam.fov = 55.0
	cam.far = 200000.0
	var c0 := bpos + f * 58.0 + right * 22.0 + Vector3.UP * 13.0
	var look0 := bm.lerp(rm.lerp(r2m, 0.5), 0.55) - Vector3.UP * 25.0
	cam_path = func(tt: float):
		var hulk: Vector3 = blue.global_position
		var k := smoothstep(9.5, 12.5, tt)
		# Chase: stay behind the hulk on its way in, dropping back, but never
		# closer to the hole than 2.4 horizons.
		var hr := hulk.length()
		var back := 70.0 + 480.0 * smoothstep(11.0, 19.0, tt)
		var cr := maxf(hr + back, K * 1.9)
		var chase := hulk.normalized() * cr + Vector3.UP * (25.0 + back * 0.12) + right * 22.0 * (1.0 - k)
		cam.global_position = c0.lerp(chase, k)
		cam.look_at(look0.lerp(_mid(blue).lerp(Vector3.ZERO, 0.015), k), Vector3.UP)
