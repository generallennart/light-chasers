extends Node3D
## Fly-through showcase of one system type (art thread, G 2026-12-10: "show
## you flying into stuff too so i can get a grasp of size ... look around
## too ... show planets"). A ship flies a path from far out, past a world,
## looks round the sky, then dives close to the centre; the camera chases it.
##   xvfb-run ... godot --rendering-driver opengl3 --path . --resolution 1280x720 \
##     --write-movie /tmp/tour.avi --fixed-fps 30 res://assets/scenes/space_tour.tscn -- --type=blackhole --secs=40
## Optional: --seed=3 --close=1.4 (closest approach, in centre kill radii)

const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")

var type := "blackhole"
var secs := 40.0
var seed_v := 3
var close := 1.5
var t := 0.0
var cam: Camera3D
var ship: Node3D
var s: Dictionary
var pulse_every := 0.0       # --pulse=4: a star pulse (flare shell) every 4 s, from t = 1
var _next_pulse := 1.0
var cn: Node3D
var pulsar: Node3D
var comps: Array = []   # [node, feature]
var path: Array = []    # ship positions (Catmull-Rom)
var looks: Array = []   # [t0, t1, target or null (look round)]
var planet_at := Vector3.ZERO
var min_r := 0.0
var skim := false          # stars: last leg is an arc low over the surface, camera along the limb
var plunge := false        # --plunge: fall straight into the hole (InfallView inside)
var infall: InfallView = null
var hero := 0              # --hero=1|2: a slow showcase shot of a big ship in front of the hole
var design := "Ranger"     # --design=Vanguard
var still_at := -1.0       # --still=0.5 --out=/tmp/x.png: save one frame at that time fraction, quit
var still_out := ""
var hero_d := 0.0
var hero_axis := Vector3.BACK  # camera side of the hole (horizontal)
var hero_yaw := 0.0       # --hero-yaw=0.6: turn the ship for a three-quarter view


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--type="):
			type = a.substr(7)
		elif a.begins_with("--secs="):
			secs = float(a.substr(7))
		elif a.begins_with("--seed="):
			seed_v = int(a.substr(7))
		elif a.begins_with("--close="):
			close = float(a.substr(8))
		elif a == "--plunge":
			plunge = true
		elif a.begins_with("--pulse="):
			pulse_every = float(a.trim_prefix("--pulse="))
		elif a.begins_with("--hero="):
			hero = int(a.substr(7))
		elif a.begins_with("--design="):
			design = a.substr(9)
		elif a.begins_with("--still="):
			still_at = float(a.substr(8))
		elif a.begins_with("--out="):
			still_out = a.substr(6)
	ArtFx.quality = 2
	s = _system(type)
	var t0: Dictionary = ST.T[type]
	WorldArt.set_mood(self, str(t0.get("mood", type)), seed_v * 31 + int(s.id), Vector3.ZERO, type)
	cn = PhenomenaArt.centre(s)
	add_child(cn)
	# Sound thread: the phenomena's sound (SpaceSound) on the tour's clock.
	var ss := s.duplicate()
	ss.offset = Vector3.ZERO
	load("res://assets/scripts/dev/sound_stage.gd").attach(self, ss, func(): return 30.0 + t)
	for l in cn.find_children("*", "Label3D", true, false):
		l.visible = false
	var R := Gen.radius_of(s)
	if type == "pulsar":
		pulsar = PhenomenaArt.pulsar_beams(R, TAU * 5.0 / 40.0)
		add_child(pulsar)
	for p in s.planets:
		var to_star: Vector3 = -(p[0] as Vector3).normalized() if (p[0] as Vector3).length() > 1.0 else Vector3.UP
		var pl := WorldArt.planet(p[1], p[2], to_star, ST.PLANETS[p[3]].art)
		pl.position = p[0]
		add_child(pl)
	for f in s.features:
		if f.kind in ["rings", "gas_flash"]:
			continue
		var fn := PhenomenaArt.feature(f, s.id)
		add_child(fn)
		if f.kind == "companion":
			comps.append([fn, f])
	for l in find_children("*", "Label3D", true, false):
		l.visible = false
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.near = 0.5
	cam.far = 400000.0
	add_child(cam)
	cam.make_current()
	ship = _ship(design)
	_plan()


func _system(ty: String) -> Dictionary:
	var g := Gen.generate(seed_v, {"teams": 2, "systems": 5, "system_types": [ty, ty, ty, ty, ty]}, 6)
	for x in g.systems:
		if x.type == ty and x.homes.is_empty():
			return x
	return g.systems[0]


func _ship(design: String) -> Node3D:
	var sh := CombatShip.new()
	sh.setup({"id": 1, "team": 0, "design": design, "pos": Vector3.ZERO})
	add_child(sh)
	sh.set_view_team(0)
	var tag = sh.get("_tag")
	if tag:
		tag.visible = false
	var bubble = sh.get("_shield_mesh")
	if bubble:
		bubble.visible = false
	sh.set_process(false)
	sh.set_physics_process(false)
	return sh


## The route: far out -> past the nearest big world -> round -> close in.
func _plan() -> void:
	var st := Gen.star_of(s)
	var reach := maxf(Gen.star_reach(s), 800.0)
	var holeish: bool = st.kind in ["hole", "white_hole"]
	# Stars: skim low over the surface (G 19:03: suns must read massive next
	# to a ship, not as balls you bounce off), --close in star radii.
	var near_r: float = float(st.kill) * close if holeish else float(st.r) * (close if close < 1.45 or close > 1.55 else 1.3)
	skim = not holeish
	var start := Vector3(0.7, 0.25, 0.65).normalized() * reach * 4.0
	min_r = near_r * 0.92
	# The world to pass: the biggest one not too far out.
	var best: Array = []
	for p in s.planets:
		if best.is_empty() or float(p[1]) > float(best[1]):
			best = p
	var mid: Vector3
	if not best.is_empty():
		planet_at = best[0]
		var side := (planet_at - start).cross(Vector3.UP).normalized()
		mid = planet_at + side * float(best[1]) * 2.6 + Vector3.UP * float(best[1]) * 0.6
	else:
		# No worlds: pass the companion star or the first big feature.
		planet_at = Vector3.ZERO
		for f in s.features:
			if f.kind == "companion":
				planet_at = Gen.feature_pos(f, 1200.0 + secs * 0.3)
				break
		if planet_at == Vector3.ZERO:
			for f in s.features:
				if (f.pos as Vector3).length() > 100.0:
					planet_at = f.pos
					break
		if planet_at != Vector3.ZERO:
			var side2 := (planet_at - start).cross(Vector3.UP).normalized()
			mid = planet_at * 1.15 + side2 * reach * 0.6 + Vector3.UP * reach * 0.25
		else:
			mid = start.rotated(Vector3.UP, 0.8) * 0.6
	var swing := (mid * 0.5).rotated(Vector3.UP, -0.6) + Vector3.UP * reach * 0.3
	var dive := Vector3(0.5, 0.18, 0.85).normalized().rotated(Vector3.UP, 0.4) * near_r
	var end := dive.rotated(Vector3.UP, 0.7)
	path = [start * 1.05, start, mid, swing, dive, end, end.rotated(Vector3.UP, 0.2)]
	if skim:
		# A smooth arc at one height (dense points: no chord dips, so the
		# ship never seems to bounce off the star).
		var lead := dive * 2.2
		path = [start * 1.05, start, mid, swing, lead]
		for k in 7:
			path.append(dive.rotated(Vector3.UP, 0.16 * k))
	# What the camera looks at, by time fraction (null = look round the sky).
	looks = [[0.0, 0.22, Vector3.ZERO], [0.22, 0.42, planet_at], [0.42, 0.52, null], [0.52, 1.01, Vector3.ZERO]]
	if skim:
		looks = [[0.0, 0.2, Vector3.ZERO], [0.2, 0.36, planet_at], [0.36, 0.44, null], [0.44, 0.62, Vector3.ZERO], [0.62, 1.01, "limb"]]
	print("[tour] %s start %.0f planet %s near %.0f" % [type, start.length(), str(planet_at), near_r])


func _route(u: float) -> Vector3:
	# Catmull-Rom through the path; the segment times ease so the dive slows.
	var n := path.size() - 3
	var f := clampf(u, 0.0, 0.9999) * n
	var i := int(f)
	var k := f - i
	var p0: Vector3 = path[i]
	var p1: Vector3 = path[i + 1]
	var p2: Vector3 = path[i + 2]
	var p3: Vector3 = path[i + 3]
	var q: Vector3 = 0.5 * ((2.0 * p1) + (-p0 + p2) * k + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * k * k + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * k * k * k)
	# Never fly through the star itself.
	if q.length() < min_r:
		q = q.normalized() * min_r
	return q


func _look_dir(u: float, pos: Vector3, fwd: Vector3) -> Vector3:
	var dirs := []
	for l in looks:
		var d: Vector3
		if l[2] is String:
			# Along the way, tipped toward the star: its surface is a curved
			# horizon under the ship, filling half the picture.
			d = (fwd * 0.9 - pos.normalized() * 0.32).normalized()
		elif l[2] == null:
			# Look round: sweep from the travel direction once round the sky.
			var a: float = (u - float(l[0])) / (float(l[1]) - float(l[0])) * TAU
			d = fwd.rotated(Vector3.UP, a).normalized()
			d = (d + Vector3.UP * 0.45 * sin(a * 0.5)).normalized()
		else:
			d = ((l[2] as Vector3) - pos).normalized()
		dirs.append(d)
	# Blend softly between neighbouring looks.
	for i in looks.size():
		var l: Array = looks[i]
		if u < l[1]:
			var into := clampf((u - float(l[0])) / 0.04, 0.0, 1.0)
			if i > 0 and into < 1.0:
				return (dirs[i - 1] as Vector3).slerp(dirs[i], smoothstep(0.0, 1.0, into)).normalized()
			return dirs[i]
	return dirs[-1]


## --plunge: from 5 horizons out, fall in (speeding up), cross the horizon at
## 45% of the time, then the inside view until the singularity.
func _plunge(u: float) -> void:
	var kill := float(Gen.star_of(s).kill)
	var d0 := Vector3(0.62, 0.16, 0.77).normalized()
	var r: float
	if u < 0.45:
		r = lerpf(kill * 5.0, kill, pow(u / 0.45, 1.6))
	else:
		r = kill * (1.0 - (u - 0.45) / 0.55)
	# Dragged round by the spin as it falls.
	var d := d0.rotated(Vector3.UP, u * 1.2)
	var pos := d * maxf(r, 1.0)
	ship.position = pos
	ship.look_at(Vector3.ZERO if pos.length() > 1.0 else pos + Vector3.FORWARD, Vector3.UP)
	var span := 34.0
	var look := (-d).normalized()
	# Inside: turn the camera from the fall toward the side and back, so the
	# shrinking sky patch behind and the waist band come into view.
	if u > 0.25:
		var turn := smoothstep(0.25, 0.5, u) * 1.1 + smoothstep(0.55, 0.75, u) * 0.9 - smoothstep(0.85, 0.97, u) * 0.9
		look = look.rotated(Vector3.UP.cross(look).normalized(), 0.0).rotated(Vector3.UP, turn * 0.9).normalized()
	cam.position = pos - look * span * 2.2 + Vector3.UP * span * 0.55
	cam.look_at(pos + look * span * 6.0, Vector3.UP)
	if u >= 0.45:
		if infall == null:
			infall = InfallView.start(self, ship, Vector3.ZERO, kill, secs * 0.55, float(Phenomena.HOLE_SPIN.get(type, 0.6)), Vector3.UP)
			var sys := s
			infall.outside = func() -> Dictionary: return PhenomenaArt.outside_of(sys, 30.0 + t, Vector3.ZERO)
		infall.fixed_u = (u - 0.45) / 0.55


## --hero: the camera sits a little above the disc plane, well out, so the
## whole lensed ring fills the frame; a big ship glides across close to the
## camera toward the hole. 1 = wide side pass, 2 = from behind, over the disc.
func _hero(u: float) -> void:
	var st := Gen.star_of(s)
	var D := float(st.heat) * 2.2 * hero_d
	var e := u
	var size := 60.0
	if ship.has_method("radius"):
		size = ship.radius()
	elif "radius" in ship:
		size = float(ship.radius)
	var pos: Vector3
	var cp: Vector3
	var look_at := Vector3.ZERO
	if hero == 1:
		var view := (hero_axis * cos(deg_to_rad(11.0)) + Vector3.UP * sin(deg_to_rad(11.0))).normalized()
		var cam_f := -view
		var right := cam_f.cross(Vector3.UP).normalized()
		cp = view * D + right * D * 0.03 * (e - 0.5)
		var up := right.cross(cam_f).normalized()
		# Starts close at the lower right, three-quarter view, and glides
		# off toward the hole, shrinking against the ring.
		var fwd := (cam_f + right * -0.28 + up * 0.04).normalized()
		pos = cp + cam_f * size * 2.7 + right * size * 1.0 - up * size * 0.5 + fwd * size * e * 3.2
		ship.position = pos
		ship.look_at(pos + fwd, Vector3.UP)
		ship.rotate_y(hero_yaw)
		look_at = cp + cam_f * D
	else:
		var a := 0.9 - e * 0.25
		var h := deg_to_rad(6.0)
		var dir := Vector3(sin(a), sin(h), cos(a)).normalized()
		pos = dir * D * (1.0 - e * 0.25)
		var fwd2 := (-dir + Vector3(cos(a), 0.0, -sin(a)) * 0.15).normalized()
		ship.position = pos
		ship.look_at(pos + fwd2, Vector3.UP)
		cp = pos - fwd2 * size * 5.0 + Vector3.UP * size * 1.4
		look_at = Vector3.ZERO.lerp(pos, 0.15)
	cam.position = cp
	cam.look_at(look_at, Vector3.UP)


func _process(delta: float) -> void:
	t += delta
	var u := clampf(t / secs, 0.0, 1.0)
	if pulse_every > 0.0 and t >= _next_pulse:
		_next_pulse += pulse_every
		var sr := float(Gen.star_of(s).get("r", 200.0))
		PhenomenaArt.star_pulse(self, cn.global_position, sr, sr * 7.0, Color(1.0, 0.72, 0.5), 3.0, 2, 1.0)
	if hero > 0:
		if hero_d == 0.0:
			hero_d = 1.0
			# The disc lights the hull: warm key from the hole, cool sky fill.
			var key := DirectionalLight3D.new()
			key.light_color = Color(1.0, 0.82, 0.6)
			key.light_energy = 1.3
			add_child(key)
			key.look_at_from_position(Vector3.ZERO, Vector3(0.3, 0.6, 1.0), Vector3.UP)
			var fill := DirectionalLight3D.new()
			fill.light_color = Color(0.55, 0.65, 1.0)
			fill.light_energy = 0.45
			add_child(fill)
			fill.look_at_from_position(Vector3.ZERO, Vector3(-0.6, -0.2, -0.5), Vector3.UP)
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--hero-d="):
					hero_d = float(a.substr(9))
				elif a.begins_with("--hero-yaw="):
					hero_yaw = float(a.substr(11))
			# Look along the sky's galaxy band, so the bright band and its dust
			# lanes run behind the hole for the lens to bend.
			for env in find_children("*", "WorldEnvironment", true, false):
				var sm := (env as WorldEnvironment).environment.sky.sky_material as ShaderMaterial
				if sm:
					var bd: Vector3 = sm.get_shader_parameter("band_dir")
					var f := bd.normalized().cross(Vector3.UP)
					if f.length() > 0.05:
						hero_axis = f.normalized()
		if still_at >= 0.0:
			u = still_at
		_hero(u)
		for c in comps:
			var fp := Gen.feature_pos(c[1], 1200.0 + t)
			c[0].position = fp
			PhenomenaArt.update_companion(c[0], c[1], fp, 1200.0 + t, float(Gen.star_of(s).heat), cn)
		if still_at >= 0.0 and t > 2.5:
			get_viewport().get_texture().get_image().save_png(still_out)
			get_tree().quit()
		if t >= secs:
			get_tree().quit()
		return
	if plunge:
		_plunge(u)
		if cn.get_node_or_null("Jet0"):
			PhenomenaArt.set_jets(cn, s, 30.0 + t, Gen.radius_of(s))
		if t >= secs:
			get_tree().quit()
		return
	# Slow down for the close pass (time eased toward the end).
	if still_at >= 0.0:
		u = still_at
	var e := u
	var pos := _route(e)
	var ahead := _route(minf(e + 0.004, 1.0))
	var fwd := (ahead - pos).normalized() if ahead.distance_to(pos) > 0.01 else Vector3.FORWARD
	ship.position = pos
	ship.look_at(pos + fwd, Vector3.UP)
	var look := _look_dir(u, pos, fwd)
	# Chase camera: behind the ship along the look, a little above.
	var span := 34.0
	# Low over a star, "up" turns to point away from it: the surface becomes
	# the ground under the ship.
	var up := Vector3.UP
	if skim:
		up = Vector3.UP.slerp(pos.normalized(), smoothstep(0.58, 0.68, u)).normalized()
	cam.position = pos - look * span * 2.2 + up * span * 0.55
	cam.look_at(pos + look * span * 6.0, up)
	if skim:
		ship.look_at(pos + fwd, up)
	var clock := 30.0 + t
	if cn.get_node_or_null("Jet0"):
		PhenomenaArt.set_jets(cn, s, clock, Gen.radius_of(s))
	if pulsar:
		pulsar.rotation.y = -TAU * fmod(clock / 40.0, 1.0)
	for c in comps:
		var fp := Gen.feature_pos(c[1], 1200.0 + t)
		c[0].position = fp
		PhenomenaArt.update_companion(c[0], c[1], fp, 1200.0 + t, float(Gen.star_of(s).heat), cn)
	if still_at >= 0.0 and t > 2.5:
		get_viewport().get_texture().get_image().save_png(still_out)
		get_tree().quit()
	if t >= secs:
		get_tree().quit()
