class_name PhenomenaArt
## Looks for the galaxy's stars, worlds and phenomena (thread "Fill the
## galaxy with varied systems"). First pass, built to read clearly; the art
## thread owns polishing them. Clarity rules: shape, brightness and pattern
## tell things apart, never colour alone (G is colourblind); every hazard
## carries a name label; scenery stays dimmer than combat.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")
const CLOUD := preload("res://assets/shaders/phenomenon_cloud.gdshader")
const VORTEX := preload("res://assets/shaders/jump_vortex.gdshader")

## Sphere mesh shared by every volume.
static var _sm: SphereMesh


static func _sphere_mesh() -> SphereMesh:
	if _sm == null:
		_sm = SphereMesh.new()
		_sm.radius = 1.0
		_sm.height = 2.0
		_sm.radial_segments = 48
		_sm.rings = 24
	return _sm


static func volume(r: float, tint: Color, density: float, opts := {}) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _sphere_mesh()
	var m := ShaderMaterial.new()
	m.shader = CLOUD
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("density", density)
	for k in opts:
		m.set_shader_parameter(k, opts[k])
	mi.material_override = m
	mi.scale = Vector3.ONE * r
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func label(text: String, pos: Vector3, col := Color("e0b080"), px := 0.0011) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.fixed_size = true
	l.pixel_size = px
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.modulate = col
	l.outline_size = 8
	l.position = pos
	return l


## The middle of a system: star, binary, gas ball, black or white hole.
## Returns the node; binary stars are children named Star0/Star1 (moved by
## the galaxy from the clock).
static func centre(s: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Centre"
	var t: Dictionary = ST.T[s.type]
	var st := Gen.star_of(s)
	var col: Color = t.star
	match st.kind:
		"star":
			if st.binary > 0.0:
				for k in 2:
					var one := _star_body(st, col.lerp(Color.WHITE, 0.15 * k))
					one.name = "Star%d" % k
					root.add_child(one)
			else:
				root.add_child(_star_body(st, col))
		"gas":
			var pl := WorldArt.planet(st.r, int(s.id) * 977 + 13, Vector3.UP, 0)
			root.add_child(pl)
			root.add_child(volume(st.r * 1.08, Color(0.6, 0.35, 0.2), 0.25, {"edge": 3.0, "seed": 3.0}))
		"hole":
			if st.binary > 0.0:
				for k in 2:
					var one := black_hole(float(st.r), float(st.kill), float(st.heat), int(s.id) * 2 + k)
					one.name = "Star%d" % k
					root.add_child(one)
			else:
				root.add_child(black_hole(float(st.r), float(st.kill), float(st.heat), int(s.id)))
			root.add_child(label("POINT OF NO RETURN", Vector3(0, st.kill * 0.3 + 120.0, 0), Color(0.95, 0.95, 1.0)))
			if "jets" in t.effects:
				for k in 2:
					# Relativistic jet: a narrow cone of light with knots racing
					# out (the galaxy aims and sizes the Jet nodes).
					var jet := Node3D.new()
					jet.name = "Jet%d" % k
					var bm := beam(1.0, 1.0, Color(0.75, 0.85, 1.0), 1.1, 1.4, 0.15)
					bm.position.y = 0.0
					jet.add_child(bm)
					root.add_child(jet)
		"white_hole":
			root.add_child(black_hole(float(st.r), float(st.kill), float(st.heat), int(s.id), true))
			root.add_child(glow(float(st.r), float(st.kill) * 2.2, Color(0.85, 0.92, 1.0), 0.8))
	if s.type == "boson":
		var bs := MeshInstance3D.new()
		bs.name = "BosonStar"
		bs.mesh = _sphere_mesh()
		var bm := ShaderMaterial.new()
		bm.shader = BOSON
		bm.set_shader_parameter("seed", float(int(s.id) % 17))
		bs.material_override = bm
		bs.scale = Vector3.ONE * Phenomena.BOSON_R
		bs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(bs)
	if s.type == "colliding_wind":
		var sp := MeshInstance3D.new()
		sp.name = "DustSpiral"
		var pq := QuadMesh.new()
		pq.size = Vector2(2, 2)
		pq.orientation = PlaneMesh.FACE_Y
		sp.mesh = pq
		var dm := ShaderMaterial.new()
		dm.shader = DUST_SPIRAL
		dm.set_shader_parameter("seed", float(int(s.id) % 23))
		sp.material_override = dm
		var big := maxf(float(st.binary), float(st.heat)) * 6.0
		sp.scale = Vector3.ONE * big
		sp.extra_cull_margin = big
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(sp)
	if st.kind in ["star", "white_hole"] and st.heat > st.kill:
		root.add_child(label("HEAT BAND · harvestable", Vector3(0, st.heat * 0.6, 0), Color(1.0, 0.75, 0.45)))
	return root


const BOSON := preload("res://assets/shaders/boson_star.gdshader")
const DUST_SPIRAL := preload("res://assets/shaders/dust_spiral.gdshader")
const BLACK_HOLE := preload("res://assets/shaders/black_hole.gdshader")


## A black hole with a lensed, swirling accretion disc (black_hole.gdshader):
## r = horizon, kill = point of no return (disc inner edge), heat = disc edge.
## Local XZ is the disc plane.
static func black_hole(r: float, kill: float, heat: float, seed := 0, white := false) -> Node3D:
	var n := Node3D.new()
	n.name = "BlackHole"
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	var reach := heat / r * 1.8
	var m := ShaderMaterial.new()
	m.shader = BLACK_HOLE
	m.set_shader_parameter("rs", r)
	m.set_shader_parameter("disc_in", kill * 0.9 / r)
	m.set_shader_parameter("disc_out", heat / r)
	m.set_shader_parameter("reach", reach)
	m.set_shader_parameter("kill_line", kill / r)
	m.set_shader_parameter("seed", float(seed % 97))
	if white:
		# White hole: matter streams OUT, blue-white, spinning the other way.
		m.set_shader_parameter("white", true)
		m.set_shader_parameter("hot", Vector3(0.9, 0.95, 1.0))
		m.set_shader_parameter("warm", Vector3(0.45, 0.6, 1.0))
		m.set_shader_parameter("spin", -0.35)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3.ONE * reach * r
	# A slight tilt so the disc never sits exactly edge-on to the plane.
	mi.rotation = Vector3(deg_to_rad(8.0 + float(seed % 7)), float(seed % 13) * 0.4, deg_to_rad(-6.0))
	mi.extra_cull_margin = reach * r
	n.add_child(mi)
	return n


const LIGHT_BEAM := preload("res://assets/shaders/light_beam.gdshader")


## A cone of light along local +Y from the origin (pulsar beams, jets).
static func beam(length: float, width: float, col: Color, strength := 1.0, flow := 0.6, taper := 0.08, sheet := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = width
	cm.bottom_radius = width * taper
	cm.height = length
	cm.radial_segments = 24
	cm.rings = 8
	cm.cap_top = false
	cm.cap_bottom = false
	mi.mesh = cm
	var m := ShaderMaterial.new()
	m.shader = LIGHT_BEAM
	m.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("flow", flow)
	m.set_shader_parameter("sheet", sheet)
	m.set_shader_parameter("seed", randf() * 50.0)
	mi.material_override = m
	mi.position = Vector3(0, length * 0.5, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = length
	return mi


## The pulsar's sweeping beam along +X (the galaxy spins the node): the
## deadly strip (80 m wide, 400 m tall, matching Galaxy's hit test) and a
## faint leading sheet warn_angle ahead.
static func pulsar_beams(length: float, warn_angle: float) -> Node3D:
	var root := Node3D.new()
	var arm := Node3D.new()
	arm.rotation.z = -PI * 0.5   # cone +Y -> +X
	arm.position.x = 100.0
	arm.scale.x = 5.0
	arm.add_child(beam(length, 40.0, Color("e8f0ff"), 0.55, 0.5, 0.6, true))
	root.add_child(arm)
	var warn := Node3D.new()
	warn.rotation = Vector3(0, -warn_angle, -PI * 0.5)
	warn.position = Vector3(100.0, 0, 0).rotated(Vector3.UP, -warn_angle)
	warn.scale.x = 5.0
	warn.add_child(beam(length, 40.0, Color("e8f0ff"), 0.12, 0.3, 0.6, true))
	root.add_child(warn)
	return root


const STAR_SURFACE := preload("res://assets/shaders/star_surface.gdshader")
const STAR_GLOW := preload("res://assets/shaders/star_glow.gdshader")
static var _glow_quad: QuadMesh


## A blazing star (art): boiling surface, soft glow with streamers (no rim),
## and a faint shimmering heat band whose edge can still be judged.
static func _star_body(st: Dictionary, col: Color) -> Node3D:
	var n := Node3D.new()
	var r := float(st.r)
	var body := MeshInstance3D.new()
	body.mesh = _sphere_mesh()
	var m := ShaderMaterial.new()
	m.shader = STAR_SURFACE
	m.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
	# Cooler (redder) stars are spottier; hot ones burn brighter.
	var warmth := clampf(col.r - col.b, 0.0, 1.0)
	m.set_shader_parameter("spots", 0.25 + 0.6 * warmth)
	m.set_shader_parameter("brightness", 1.2 + 0.3 * (1.0 - warmth))
	m.set_shader_parameter("seed", fmod(r * 0.013, 17.0))
	body.material_override = m
	body.scale = Vector3.ONE * r
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(body)
	# Glow: reaches past the corona (the kill zone reads as blinding light).
	n.add_child(glow(r, maxf(float(st.kill), r) * 2.6, col, 0.7))
	if float(st.heat) > float(st.kill):
		n.add_child(volume(float(st.heat), col.lerp(Color(1.0, 0.6, 0.3), 0.5), 0.05, {"speed": 0.03, "noise_scale": 4.0}))   # a haze that thickens inward, no rim
	return n


## Soft light round a body of radius r, reaching `reach` (camera-facing, no rim).
static func glow(r: float, reach: float, col: Color, strength := 0.7) -> MeshInstance3D:
	if _glow_quad == null:
		_glow_quad = QuadMesh.new()
		_glow_quad.size = Vector2(2, 2)
	var g := MeshInstance3D.new()
	g.name = "Glow"
	g.mesh = _glow_quad
	var gm := ShaderMaterial.new()
	gm.shader = STAR_GLOW
	gm.set_shader_parameter("tint", Vector3(col.r, col.g, col.b).lerp(Vector3.ONE, 0.2))
	gm.set_shader_parameter("body", r / reach)
	gm.set_shader_parameter("strength", strength)
	gm.set_shader_parameter("seed", fmod(r, 31.0))
	g.material_override = gm
	g.scale = Vector3.ONE * reach
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.extra_cull_margin = reach
	return g


static var _hulk_mat: StandardMaterial3D


## A dead ship (derelict fields): a long shell of real hull and armour parts
## at a big scale, torn open (missing cells), with a few machines showing
## through. size in metres. MultiMesh per part mesh: cheap.
static func derelict_hulk(size: Vector3, seed: int, plate := false) -> Node3D:
	var root := Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	if _hulk_mat == null:
		_hulk_mat = StandardMaterial3D.new()
		_hulk_mat.albedo_color = Color(0.3, 0.29, 0.28)
		_hulk_mat.metallic = 0.45
		_hulk_mat.roughness = 0.75
		Art.weather(_hulk_mat)
	var cell := maxf(6.0, maxf(size.x, size.z) / 18.0)   # never more than ~18 cells long
	var dims := Vector3i(maxi(2, int(size.x / cell)), maxi(1, int(size.y / cell)), maxi(3, int(size.z / cell)))
	var buckets := {}   # mesh -> [Transform3D]
	var machines := ["reactor", "thruster", "cannon", "laser", "shield", "storage"]
	var tear := Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.4, 0.4))   # where it broke
	for x in dims.x:
		for y in dims.y:
			for z in dims.z:
				var u := Vector3((x + 0.5) / dims.x - 0.5, (y + 0.5) / dims.y - 0.5, (z + 0.5) / dims.z - 0.5)
				# Tapered hull: narrower toward bow and stern.
				var taper := 1.0 if plate else 1.0 - 0.6 * pow(absf(u.z) * 2.0, 3.0)
				if absf(u.x) * 2.0 > taper + 0.05 or absf(u.y) * 2.0 > taper + 0.15:
					continue
				# Torn: a ragged hole round the break point, and loose gaps.
				var hole := Vector2(u.x - tear.x, u.z - tear.z).length() < 0.18 + rng.randf() * 0.12
				if hole or rng.randf() < 0.12:
					continue
				var shell := plate or x == 0 or x == dims.x - 1 or y == dims.y - 1 or rng.randf() < 0.35
				var type: String = ("armor" if rng.randf() < 0.3 else "hull") if shell else machines[rng.randi() % machines.size()]
				var ms := Art.meshes(type)
				var xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * cell), (Vector3(x, y, z) - Vector3(dims) * 0.5 + Vector3.ONE * 0.5) * cell)
				for key in ["body", "metal"]:
					var mesh: Mesh = ms.get(key)
					if mesh:
						if not buckets.has(mesh):
							buckets[mesh] = []
						buckets[mesh].append(xf)
	for mesh in buckets:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		var list: Array = buckets[mesh]
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = _hulk_mat
		root.add_child(mi)
	return root


## A feature's look (nebulae, storms, comets...). Moving ones are moved by
## the galaxy from the clock (meta "feature").
static func feature(f: Dictionary, sys_id: int) -> Node3D:
	var n := Node3D.new()
	n.position = f.pos
	var seed := float(hash([sys_id, int(f.pos.x), int(f.pos.z)]) % 1000) * 0.1
	match f.kind:
		"nebula_emission":
			n.add_child(volume(f.radius, Color(0.55, 0.42, 0.3), 0.32, {"seed": seed, "noise_scale": 2.5}))
			n.add_child(label("GLOWING NEBULA", Vector3(0, f.radius * 0.3, 0), Color(0.85, 0.75, 0.6)))
		"nebula_dark":
			n.add_child(volume(f.radius, Color(0.03, 0.03, 0.04), 0.7, {"seed": seed, "noise_scale": 2.0}))
			n.add_child(label("DARK NEBULA", Vector3(0, f.radius * 0.3, 0), Color(0.7, 0.7, 0.75)))
		"nebula_ion":
			n.add_child(volume(f.radius, Color(0.35, 0.45, 0.7), 0.3, {"seed": seed, "noise_scale": 3.0, "flicker": 0.4}))
			n.add_child(label("ION NEBULA", Vector3(0, f.radius * 0.3, 0), Color(0.75, 0.85, 1.0)))
		"dust":
			n.add_child(volume(f.radius, Color(0.42, 0.36, 0.3), 0.3, {"seed": seed, "noise_scale": 6.0, "speed": 0.01}))
			n.add_child(label("DUST CLOUD", Vector3(0, f.radius * 0.3, 0), Color(0.8, 0.72, 0.6)))
		"radiation", "radiation_belt":
			n.add_child(volume(f.radius, Color(0.75, 0.8, 0.5), 0.18, {"seed": seed, "rings": 5.0}))
			n.add_child(label("RADIATION" if f.kind == "radiation" else "RADIATION BELT", Vector3(0, f.radius * 0.35, 0), Color(0.9, 0.95, 0.6)))
		"ion_storm":
			n.add_child(volume(f.radius, Color(0.2, 0.22, 0.3), 0.55, {"seed": seed, "noise_scale": 3.5, "flicker": 1.0, "speed": 0.06}))
			n.add_child(label("ION STORM", Vector3(0, f.radius * 0.45, 0), Color(0.75, 0.85, 1.0)))
		"comet":
			var nucleus := WorldArt.rock(f.radius, int(seed * 10.0), Color(0.85, 0.9, 0.95), false)
			n.add_child(nucleus)
			n.add_child(volume(f.radius * 3.0, Color(0.8, 0.9, 1.0), 0.45, {"edge": 1.5}))
			var tail := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 10.0
			cm.bottom_radius = 160.0
			cm.height = f.tail
			tail.mesh = cm
			var tm := ShaderMaterial.new()
			tm.shader = CLOUD
			tm.set_shader_parameter("tint", Color(0.75, 0.85, 1.0))
			tm.set_shader_parameter("density", 0.4)
			tm.set_shader_parameter("noise_scale", 5.0)
			tm.set_shader_parameter("speed", 0.2)
			tail.material_override = tm
			var back: Vector3 = -(f.motion.dir as Vector3)
			tail.position = back * f.tail * 0.5
			tail.basis = Basis(Quaternion(Vector3.UP, -back))
			n.add_child(tail)
			n.add_child(label("COMET", Vector3(0, f.radius + 120.0, 0), Color(0.85, 0.92, 1.0)))
		"antimatter":
			n.add_child(volume(f.radius, Color(0.95, 0.85, 1.0), 0.8, {"cells": 6.0, "speed": 0.2}))
			n.add_child(volume(f.radius * 2.5, Color(0.8, 0.7, 1.0), 0.25, {"edge": 2.0}))
			n.add_child(label("ANTIMATTER · do not shoot", Vector3(0, f.radius + 60.0, 0), Color(1.0, 0.85, 1.0)))
		"dark_knot":
			# Invisible mass: only a faint lensing ring hints at it.
			n.add_child(volume(f.radius * 0.25, Color(0.0, 0.0, 0.0), 0.35, {"edge": 6.0}))
		"cosmic_string":
			var line := MeshInstance3D.new()
			var im := ImmediateMesh.new()
			im.surface_begin(Mesh.PRIMITIVE_LINES)
			im.surface_add_vertex(f.a - f.pos)
			im.surface_add_vertex(f.b - f.pos)
			im.surface_end()
			line.mesh = im
			var lm := StandardMaterial3D.new()
			lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			lm.albedo_color = Color(1.0, 0.98, 0.9)
			line.material_override = lm
			n.add_child(line)
			n.add_child(label("COSMIC STRING", Vector3(0, 150, 0), Color(1.0, 0.95, 0.85)))
		"derelict":
			var rng := RandomNumberGenerator.new()
			rng.seed = int(seed * 100.0)
			for k in int(f.wrecks):
				var size := Vector3(rng.randf_range(20, 60), rng.randf_range(8, 20), rng.randf_range(40, 140))
				var hulk := derelict_hulk(size, rng.randi())
				hulk.position = Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)) * f.radius * 0.8
				hulk.rotation = Vector3(rng.randf_range(-0.6, 0.6), rng.randf() * TAU, rng.randf_range(-0.6, 0.6))
				n.add_child(hulk)
			n.add_child(label("DERELICTS" + (" · drones?" if f.get("drones", false) else ""), Vector3(0, f.radius * 0.6 + 60.0, 0), Color(0.8, 0.78, 0.72)))
		"strangelet":
			n.add_child(volume(f.radius, Color(0.85, 0.55, 0.8), 0.45, {"cells": 9.0, "speed": 0.05, "seed": seed}))
			n.add_child(label("STRANGELETS", Vector3(0, f.radius * 0.5, 0), Color(1.0, 0.8, 0.95)))
		"dyson_plates":
			# Wreckage of a star-harvesting swarm: torn armour plates.
			for pl in f.plates:
				var plate := derelict_hulk(Vector3(pl.size, pl.size * 0.3, pl.size * 0.8), int(pl.size * 13.0) + int(pl.yaw * 100.0), true)
				plate.position = pl.pos - f.pos
				plate.rotation.y = -float(pl.yaw)
				n.add_child(plate)
		"lagrange":
			n.add_child(label("LAGRANGE POCKET", Vector3(0, 200, 0), Color(0.8, 0.85, 0.9)))
		"companion":
			# A star losing gas to its compact partner: the gas stream points
			# at the centre (the galaxy turns it each frame).
			var wide: bool = f.get("wide", false)
			var col := Color("ffe0a0") if wide else Color("ffb070")
			n.add_child(_star_body({"r": f.radius, "kill": f.kill, "heat": f.heat}, col))
			var stream := MeshInstance3D.new()
			stream.name = "Stream"
			var cm := CylinderMesh.new()
			cm.top_radius = 0.35
			cm.bottom_radius = 1.0
			cm.height = 1.0
			cm.radial_segments = 16
			cm.rings = 1
			stream.mesh = cm
			# Gas torn off the star, glowing as it falls toward its partner.
			var sm := ShaderMaterial.new()
			sm.shader = LIGHT_BEAM
			var sc := col.lerp(Color(1.0, 0.85, 0.7), 0.4)
			sm.set_shader_parameter("tint", Vector3(sc.r, sc.g, sc.b))
			sm.set_shader_parameter("strength", 0.7)
			sm.set_shader_parameter("flow", 0.25)
			sm.set_shader_parameter("knots", 1.4)
			stream.material_override = sm
			stream.visible = not wide
			n.add_child(stream)
			var txt := "COMPANION STAR · being eaten" if f.get("doomed", false) else "COMPANION STAR · feeding its partner"
			if wide:
				txt = "SECOND SUN"
			n.add_child(label(txt, Vector3(0, f.heat + 120.0, 0), Color(1.0, 0.85, 0.65)))
		"rogue_planet":
			# A dark world with no sun of its own: lit only faintly.
			n.add_child(WorldArt.planet(float(f.radius), int(f.get("seed", 7)), Vector3(0.3, 0.4, 1.0).normalized(), 2))
			n.add_child(label("ROGUE PLANET · crossing the system", Vector3(0, float(f.radius) + 220.0, 0), Color(0.8, 0.85, 0.95)))
		"primordial_bh", "wandering_bh":
			# A mountain's mass in an atom's width: black speck, lensing ring.
			var hole := MeshInstance3D.new()
			hole.mesh = _sphere_mesh()
			var hm := StandardMaterial3D.new()
			hm.albedo_color = Color.BLACK
			hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			hole.material_override = hm
			hole.scale = Vector3.ONE * float(f.kill) * 0.6
			n.add_child(hole)
			n.add_child(volume(float(f.kill) * 1.6, Color(0.75, 0.8, 1.0), 0.5, {"edge": 5.0, "rings": 2.0, "speed": 0.1}))
			n.add_child(volume(float(f.radius), Color(0.4, 0.45, 0.6), 0.08, {"edge": 6.0}))
			n.add_child(label(("PRIMORDIAL" if f.kind == "primordial_bh" else "WANDERING") + " BLACK HOLE · pulls you in", Vector3(0, float(f.kill) + 220.0, 0), Color(0.85, 0.88, 1.0)))
		"radiation":
			n.add_child(volume(f.radius, Color(0.75, 0.95, 0.55), 0.22, {"cells": 4.0, "flicker": 0.6, "speed": 0.15, "seed": seed}))
			n.add_child(label("RADIATION · cover your crew with shields", Vector3(0, f.radius * 0.6, 0), Color(0.85, 1.0, 0.7)))
		"radiation_belt":
			var belt := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = float(f.inner)
			tm.outer_radius = float(f.radius)
			tm.rings = 64
			tm.ring_segments = 12
			belt.mesh = tm
			belt.scale = Vector3(1, 0.35, 1)
			var bmat := ShaderMaterial.new()
			bmat.shader = CLOUD
			bmat.set_shader_parameter("tint", Color(0.7, 0.9, 0.6))
			bmat.set_shader_parameter("density", 0.18)
			bmat.set_shader_parameter("flicker", 0.5)
			belt.material_override = bmat
			n.add_child(belt)
			n.add_child(label("RADIATION BELT", Vector3(0, float(f.radius) * 0.4, 0), Color(0.85, 1.0, 0.7)))
	n.set_meta("feature", true)
	return n


## A wormhole mouth (shown while open).
static func wormhole(r := 160.0) -> Node3D:
	var n := Node3D.new()
	var disc := MeshInstance3D.new()
	disc.mesh = _sphere_mesh()
	var m := ShaderMaterial.new()
	m.shader = CLOUD
	m.set_shader_parameter("tint", Color(0.7, 0.85, 1.0))
	m.set_shader_parameter("density", 0.85)
	m.set_shader_parameter("rings", 6.0)
	m.set_shader_parameter("speed", -0.4)
	m.set_shader_parameter("noise_scale", 5.0)
	disc.material_override = m
	disc.scale = Vector3.ONE * r
	n.add_child(disc)
	var dark := MeshInstance3D.new()
	dark.mesh = _sphere_mesh()
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.albedo_color = Color(0.0, 0.0, 0.02)
	dark.material_override = dm
	dark.scale = Vector3.ONE * r * 0.45
	n.add_child(dark)
	return n


## One-shot effects sent by the host (Phenomena._fx).
static func event(ph: Node, kind: int, a: Vector3, b: Vector3) -> void:
	var arena: Node = ph.arena
	if arena == null or not arena.has_method("_flash"):
		return
	match kind:
		1:  # lightning: a bright thin bolt and a flash at the hit
			var bolt := MeshInstance3D.new()
			var im := ImmediateMesh.new()
			im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
			var steps := 8
			for k in steps + 1:
				var p := b.lerp(a, float(k) / steps)
				if k > 0 and k < steps:
					p += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 25.0
				im.surface_add_vertex(p)
			im.surface_end()
			bolt.mesh = im
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color(0.85, 0.92, 1.0)
			bolt.material_override = m
			arena.add_child(bolt)
			arena.get_tree().create_timer(0.18).timeout.connect(bolt.queue_free)
			arena._flash(a, Color(0.75, 0.85, 1.0, 0.6), 8.0, 0.25)
		2:  # world crash
			arena._flash(a, Color(1.0, 0.8, 0.55, 0.7), 40.0, 0.6)
			if ResourceLoader.exists("res://assets/scripts/art_fx.gd"):
				ArtFx.explosion(arena, a, 30.0)
		3:  # antimatter blast
			arena._flash(a, Color(1.0, 0.95, 1.0, 0.85), b.x * 0.6, 1.2)
			ArtFx.blast_wave(arena, a, b.x, 1.4)
		4:  # flare (b.z 1 = strangelet burst): the star blazes
			if b.z > 0.5:
				arena._flash(a, Color(0.95, 0.6, 0.9, 0.55), 4000.0 * b.y, 2.5)
			else:
				arena._flash(a, Color(1.0, 0.7, 0.5, 0.5), 3000.0 * maxf(b.y, 1.0), 2.0)
		5:  # quake
			arena._flash(a, Color(0.85, 0.8, 1.0, 0.4), 1500.0, 1.0)
		6:  # eruption
			arena._flash(a, Color(0.95, 0.97, 1.0, 0.7), 1200.0, 1.5)
		7:  # gas flash
			arena._flash(a, Color(1.0, 0.75, 0.4, 0.6), b.x, 1.0)
		8:  # a ship crossing a horizon (b.x = ship id, b.y = hole radius)
			frozen_infaller(arena, int(b.x), a)


## Easter egg (G): seen from outside, a ship falling into a black hole never
## quite crosses: its light is stretched redder and dimmer (gravitational
## redshift) and it seems to hang at the horizon. We leave a still,
## red-shifted copy of the hull there that fades over about ten minutes and
## then stays as a faint ghost for the rest of the match.
static func frozen_infaller(arena: Node, ship_id: int, at: Vector3) -> void:
	var ship = arena.ships.get(ship_id) if arena.get("ships") != null else null
	if ship == null or not is_instance_valid(ship):
		return
	var ghost := Node3D.new()
	ghost.name = "FrozenInfaller"
	arena.add_child(ghost)
	ghost.global_position = at
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.85, 0.25, 0.12, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(0.6, 0.12, 0.05)
	mat.fog_enabled = false
	var reach: float = float(ship.get("radius")) * 1.6 + 20.0
	var n := 0
	var stack: Array = [ship]
	while not stack.is_empty() and n < 600:
		var node: Node = stack.pop_back()
		for c in node.get_children():
			stack.append(c)
		if node is GeometryInstance3D and (node as GeometryInstance3D).is_visible_in_tree():
			var gi := node as GeometryInstance3D
			if gi.global_position.distance_to(ship.global_position) > reach:
				continue   # the interior lives far below the hull
			var copy: GeometryInstance3D = null
			if gi is MeshInstance3D and (gi as MeshInstance3D).mesh != null:
				copy = MeshInstance3D.new()
				(copy as MeshInstance3D).mesh = (gi as MeshInstance3D).mesh
			elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh != null:
				copy = MultiMeshInstance3D.new()
				(copy as MultiMeshInstance3D).multimesh = (gi as MultiMeshInstance3D).multimesh.duplicate()
			if copy == null:
				continue
			copy.material_override = mat
			copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ghost.add_child(copy)
			copy.global_transform = gi.global_transform
			n += 1
	var tw := ghost.create_tween()
	tw.tween_property(mat, "albedo_color", Color(0.45, 0.05, 0.03, 0.12), 600.0)
	tw.parallel().tween_property(mat, "emission", Color(0.12, 0.0, 0.0), 600.0)


# --- Anomalous system (G: like Outer Wilds' Dark Bramble) ---------------------

static var _vine_mat: StandardMaterial3D


## A giant thorny vine through the points (local), radius r0 at the root
## tapering to r1. A tube with thorns; dark bark that catches a little light.
static func anomaly_vine(points: PackedVector3Array, r0: float, r1: float, seed := 0) -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	if _vine_mat == null:
		_vine_mat = StandardMaterial3D.new()
		_vine_mat.albedo_color = Color(0.09, 0.085, 0.08)
		_vine_mat.roughness = 0.95
	var curve := Curve3D.new()
	for p in points:
		curve.add_point(p)
	# Smooth handles (Catmull-like).
	for i in curve.point_count:
		var prev := curve.get_point_position(maxi(i - 1, 0))
		var next := curve.get_point_position(mini(i + 1, curve.point_count - 1))
		var t := (next - prev) * 0.25
		curve.set_point_in(i, -t)
		curve.set_point_out(i, t)
	var length := curve.get_baked_length()
	var rings := clampi(int(length / maxf(r0, 1.0)), 8, 120)
	var seg := 10
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev_ring: Array = []
	var up := Vector3.UP
	for k in rings + 1:
		var f := float(k) / rings
		var c := curve.sample_baked(f * length)
		var c2 := curve.sample_baked(minf(f * length + 1.0, length))
		var dir := (c2 - c).normalized() if c2.distance_to(c) > 0.001 else Vector3.FORWARD
		if absf(dir.dot(up)) > 0.95:
			up = Vector3.RIGHT
		var side := dir.cross(up).normalized()
		var nup := side.cross(dir).normalized()
		var r := lerpf(r0, r1, f) * (1.0 + 0.12 * sin(f * 37.0 + seed))
		var ring: Array = []
		for j in seg:
			var a := TAU * j / seg
			ring.append(c + (side * cos(a) + nup * sin(a)) * r)
		if k > 0:
			for j in seg:
				var j2 := (j + 1) % seg
				st.add_vertex(prev_ring[j]); st.add_vertex(ring[j]); st.add_vertex(ring[j2])
				st.add_vertex(prev_ring[j]); st.add_vertex(ring[j2]); st.add_vertex(prev_ring[j2])
		# Thorns: long hooked cones every few rings.
		if k % 3 == 1 and k < rings - 2:
			var a2 := rng.randf() * TAU
			var out := (side * cos(a2) + nup * sin(a2))
			var base := c + out * r * 0.9
			var tip := c + out * r * (2.4 + rng.randf() * 1.6) + dir * r * 0.8
			var bx := dir * r * 0.35
			var by := out.cross(dir).normalized() * r * 0.35
			var b0 := base + bx; var b1 := base + by; var b2 := base - bx; var b3 := base - by
			for tri in [[b0, b1, tip], [b1, b2, tip], [b2, b3, tip], [b3, b0, tip]]:
				st.add_vertex(tri[0]); st.add_vertex(tri[1]); st.add_vertex(tri[2])
		prev_ring = ring
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _vine_mat
	return mi


## One pocket of the anomaly: a fog-walled space of its own tint with giant
## thorny vines curling through it. Fly inside it (radius in metres).
static func anomaly_pocket(radius: float, seed: int, tint := Color(0.35, 0.45, 0.4), vines := []) -> Node3D:
	var root := Node3D.new()
	root.name = "AnomalyPocket"
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# The fog wall: thick at the edge seen from inside, a soft glow outside.
	root.add_child(volume(radius, tint, 0.85, {"edge": 1.4, "noise_scale": 3.0, "speed": 0.01, "seed": float(seed % 50)}))
	root.add_child(volume(radius * 0.7, tint.darkened(0.3), 0.25, {"noise_scale": 2.0, "speed": 0.02, "seed": float(seed % 31)}))
	# Vines given by the galaxy ([a, b, r], local to the pocket): drawn on
	# exactly those segments (they are its crash capsules).
	if not vines.is_empty():
		for vn in vines:
			root.add_child(anomaly_vine(PackedVector3Array([vn[0], vn[1]]), float(vn[2]), float(vn[2]) * 0.8, rng.randi()))
		return root
	# Otherwise: grow from the wall, arc through the space, back into the wall.
	var n := 5 + rng.randi() % 4
	for v in n:
		var a := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized() * radius * 1.05
		var b := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized() * radius * 1.05
		var mid := (a + b) * 0.25 + Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * radius * 0.35
		var pts := PackedVector3Array([a, a.lerp(mid, 0.5) + Vector3(0, radius * 0.1, 0), mid, mid.lerp(b, 0.5) - Vector3(0, radius * 0.1, 0), b])
		var thick := radius * rng.randf_range(0.03, 0.07)
		root.add_child(anomaly_vine(pts, thick, thick * 0.35, rng.randi()))
	return root


## A passage mouth: glowing white fog you can see through the murk, with a
## slow swirl inside. Faces local +Z (and -Z): readable from both sides.
static func anomaly_portal(radius: float, seed := 0, beacon := false) -> Node3D:
	var root := Node3D.new()
	root.name = "AnomalyPortal"
	# Beacon throats (shortest way to a jump gate) burn warm gold.
	var lc := Color(1.0, 0.85, 0.55) if beacon else Color(0.92, 0.96, 1.0)
	root.add_child(glow(radius * 0.4, radius * 2.2, lc, 1.1 if beacon else 0.9))
	var disc := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	disc.mesh = q
	var m := ShaderMaterial.new()
	m.shader = VORTEX
	m.set_shader_parameter("col_a", Vector3(lc.r, lc.g, lc.b) * 0.8)
	m.set_shader_parameter("col_b", Vector3(1.0, 1.0, 1.0))
	m.set_shader_parameter("intensity", 0.7)
	disc.material_override = m
	disc.scale = Vector3.ONE * radius
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc)
	root.set_meta("beacon", beacon)
	return root


## The jump boost's beacon in the anomaly: a light that cuts through the fog
## (a pulsing glow plus a tall pillar), so players can steer by it.
static func anomaly_beacon(height := 1500.0) -> Node3D:
	var root := Node3D.new()
	root.name = "AnomalyBeacon"
	root.add_child(glow(20.0, 420.0, Color(1.0, 0.85, 0.55), 1.1))
	var up := beam(height, 60.0, Color(1.0, 0.85, 0.55), 0.5, 0.2, 0.4)
	root.add_child(up)
	var down := beam(height, 60.0, Color(1.0, 0.85, 0.55), 0.5, 0.2, 0.4)
	down.rotation.x = PI
	down.position = -down.position
	root.add_child(down)
	return root


## Thick fog for while the camera is inside an anomaly pocket (call with
## density 0 to clear). Lights (glows, portals, beacons) ignore fog, so they
## shine through the murk the way Dark Bramble's do.
static func anomaly_fog(parent: Node, tint: Color, density := 0.0005) -> void:
	for n in parent.get_children():
		if n is WorldEnvironment:
			var e: Environment = n.environment
			e.fog_enabled = density > 0.0
			e.fog_light_color = tint.darkened(0.65)
			e.fog_light_energy = 1.0
			e.fog_density = density
			e.fog_sky_affect = 1.0
			return
