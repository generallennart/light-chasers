class_name WorldArt
## The look of space: sky (stars, galaxy band, nebula, the system's star,
## planets), light mood and asteroids. One mood per system type (design bible,
## "How the world looks"), so players know where they are at a glance.
##
## Readability first: the sky stays dark and low in saturation (no strong red
## or blue: ships own the team colours), rocks are matte, glows are dim.
##
##   WorldArt.build(parent, {"mood": "common", "seed": 7})  -> Dictionary of nodes
##   WorldArt.rock(radius, seed)                            -> Node3D asteroid

const SKY_SHADER := preload("res://assets/shaders/space_sky.gdshader")
const ROCK_DIR := "res://assets/models/rocks/"
const ROCK_VARIANTS := 8
## Lumen crystal colour (clarity-checked resource palette).
const LUMEN := Color("b8d4e0")

## System moods. sun: colour, angular size, glow; neb: wisp colours and
## strength; rock: albedo tint; light: sun light colour and energy; ambient.
const MOODS := {
	"common": {"sun": Color(1.0, 0.94, 0.84), "sun_size": 0.014, "band": Color(0.26, 0.29, 0.36), "band_k": 0.32,
		"neb_a": Color(0.36, 0.27, 0.15), "neb_b": Color(0.16, 0.16, 0.18), "neb_k": 0.35,
		"rock": Color("6f6860"), "light": Color(1.0, 0.95, 0.88), "energy": 1.25, "ambient": Color("2d3342"),
		"planets": 2, "crystals": 0.15},
	"rich": {"sun": Color(1.0, 0.88, 0.6), "sun_size": 0.018, "band": Color(0.28, 0.27, 0.25), "band_k": 0.3,
		"neb_a": Color(0.32, 0.28, 0.18), "neb_b": Color(0.15, 0.15, 0.15), "neb_k": 0.3,
		"rock": Color("6b6359"), "light": Color(1.0, 0.9, 0.7), "energy": 1.35, "ambient": Color("302f33"),
		"planets": 2, "crystals": 0.7},
	"verdant": {"sun": Color(0.95, 0.96, 0.88), "sun_size": 0.012, "band": Color(0.27, 0.28, 0.24), "band_k": 0.25,
		"neb_a": Color(0.3, 0.3, 0.2), "neb_b": Color(0.2, 0.2, 0.17), "neb_k": 0.55,
		"rock": Color("6a6858"), "light": Color(0.95, 0.95, 0.85), "energy": 1.1, "ambient": Color("34352e"),
		"planets": 3, "crystals": 0.1},
	"nebula": {"sun": Color(0.0, 0.0, 0.0), "sun_size": 0.0, "band": Color(0.3, 0.24, 0.15), "band_k": 0.2,
		"neb_a": Color(0.45, 0.32, 0.15), "neb_b": Color(0.25, 0.2, 0.13), "neb_k": 1.3,
		"rock": Color("5e554a"), "light": Color(1.0, 0.8, 0.55), "energy": 0.6, "ambient": Color("3a3024"),
		"planets": 0, "crystals": 0.1, "fog": Color(0.22, 0.16, 0.09), "fog_density": 0.0022},
	"white_dwarf": {"sun": Color(0.9, 0.95, 1.0), "sun_size": 0.004, "band": Color(0.2, 0.21, 0.24), "band_k": 0.2,
		"neb_a": Color(0.16, 0.16, 0.18), "neb_b": Color(0.1, 0.1, 0.12), "neb_k": 0.15,
		"rock": Color("5c5f66"), "light": Color(0.92, 0.96, 1.0), "energy": 0.9, "ambient": Color("161a22"),
		"planets": 1, "crystals": 0.9},
	"shattered": {"sun": Color(1.0, 0.7, 0.4), "sun_size": 0.05, "band": Color(0.28, 0.25, 0.22), "band_k": 0.3,
		"neb_a": Color(0.36, 0.25, 0.14), "neb_b": Color(0.16, 0.14, 0.12), "neb_k": 0.4,
		"rock": Color("74685a"), "light": Color(1.0, 0.78, 0.55), "energy": 1.3, "ambient": Color("332b26"),
		"planets": 1, "crystals": 0.2},
	"pulsar": {"sun": Color(0.95, 0.97, 1.0), "sun_size": 0.006, "band": Color(0.24, 0.25, 0.28), "band_k": 0.3,
		"neb_a": Color(0.25, 0.25, 0.27), "neb_b": Color(0.12, 0.12, 0.14), "neb_k": 0.3,
		"rock": Color("63646a"), "light": Color(0.95, 0.97, 1.0), "energy": 1.0, "ambient": Color("20232c"),
		"planets": 1, "crystals": 0.6},
	"black_hole": {"sun": Color(1.0, 0.85, 0.6), "sun_size": 0.05, "band": Color(0.25, 0.23, 0.2), "band_k": 0.45,
		"neb_a": Color(0.3, 0.24, 0.16), "neb_b": Color(0.12, 0.11, 0.1), "neb_k": 0.3,
		"rock": Color("5d5852"), "light": Color(1.0, 0.85, 0.65), "energy": 0.8, "ambient": Color("221f1c"),
		"planets": 0, "crystals": 0.2, "accretion": 1.0},
	"derelict": {"sun": Color(0.75, 0.45, 0.3), "sun_size": 0.03, "band": Color(0.2, 0.18, 0.18), "band_k": 0.25,
		"neb_a": Color(0.25, 0.2, 0.2), "neb_b": Color(0.12, 0.1, 0.12), "neb_k": 0.35,
		"rock": Color("5a524d"), "light": Color(0.95, 0.7, 0.55), "energy": 0.75, "ambient": Color("221d1d"),
		"planets": 1, "crystals": 0.1},
}

const PLANET_COLS := [Color(0.55, 0.48, 0.38), Color(0.42, 0.44, 0.46), Color(0.5, 0.47, 0.36),
	Color(0.38, 0.36, 0.34), Color(0.58, 0.55, 0.5), Color(0.46, 0.4, 0.34)]

static var _rock_meshes: Array = []      # [[body, crystal or null], ...]
static var _rock_mats: Dictionary = {}
static var _crystal_mat: StandardMaterial3D


## Sky, star light, ambient, glow and fog for one system. Returns
## {"environment": WorldEnvironment, "sun": DirectionalLight3D, "mood": Dictionary}.
static func build(parent: Node, opts := {}) -> Dictionary:
	var mood_name: String = opts.get("mood", "common")
	var mood: Dictionary = MOODS.get(mood_name, MOODS.common)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(opts.get("seed", 7))
	var sun_dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.15, 0.55), rng.randf_range(-1, -0.2)).normalized()
	if opts.has("sun_dir"):
		sun_dir = opts.sun_dir.normalized()

	var mat := ShaderMaterial.new()
	mat.shader = SKY_SHADER
	mat.set_shader_parameter("sun_dir", sun_dir)
	mat.set_shader_parameter("sun_color", mood.sun)
	mat.set_shader_parameter("sun_size", mood.sun_size)
	mat.set_shader_parameter("sun_glow", 1.0 if mood.sun_size > 0.0 else 0.0)
	mat.set_shader_parameter("band_dir", Vector3(rng.randf_range(-0.5, 0.5), 1.0, rng.randf_range(-0.5, 0.5)).normalized())
	mat.set_shader_parameter("band_color", mood.band)
	mat.set_shader_parameter("band_strength", mood.band_k)
	mat.set_shader_parameter("neb_color_a", mood.neb_a)
	mat.set_shader_parameter("neb_color_b", mood.neb_b)
	mat.set_shader_parameter("neb_strength", mood.neb_k)
	mat.set_shader_parameter("seed", float(rng.randi() % 1000))
	mat.set_shader_parameter("accretion", mood.get("accretion", 0.0))
	var n_planets: int = mood.planets
	for i in 3:
		var pl := Vector4.ZERO
		if i < n_planets:
			var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.45, 0.25), rng.randf_range(-1, 1)).normalized()
			if d.dot(sun_dir) > 0.8:
				d = (d - sun_dir).normalized()
			var size := rng.randf_range(0.05, 0.16) if i == 0 else rng.randf_range(0.015, 0.05)
			pl = Vector4(d.x, d.y, d.z, size)
			mat.set_shader_parameter("planet%d_col" % i, PLANET_COLS[rng.randi() % PLANET_COLS.size()])
		mat.set_shader_parameter("planet%d" % i, pl)
	mat.set_shader_parameter("planet_ring", 0.0)  # rings: TODO, the analytic ring needs work

	var sky := Sky.new()
	sky.sky_material = mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = mood.ambient
	e.ambient_light_energy = 1.2
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	e.glow_intensity = 0.6
	e.glow_bloom = 0.05
	e.glow_hdr_threshold = 1.0
	if mood.has("fog"):
		e.fog_enabled = true
		e.fog_light_color = mood.fog
		e.fog_density = mood.fog_density
		e.fog_sky_affect = 0.3
	var env := WorldEnvironment.new()
	env.name = "SpaceEnvironment"
	env.environment = e
	parent.add_child(env)

	var sun := DirectionalLight3D.new()
	sun.name = "StarLight"
	sun.light_color = mood.light
	sun.light_energy = mood.energy
	sun.shadow_enabled = false
	parent.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -sun_dir, Vector3.UP if absf(sun_dir.y) < 0.99 else Vector3.BACK)
	# Soft rim light from the far side so the dark side of hulls keeps its shape.
	var rim := DirectionalLight3D.new()
	rim.name = "RimLight"
	rim.light_color = Color(0.55, 0.6, 0.7)
	rim.light_energy = 0.5   # shadow sides keep their panels at range (art review 2026-12-09)
	parent.add_child(rim)
	rim.look_at_from_position(Vector3.ZERO, sun_dir + Vector3(0, 0.3, 0), Vector3.UP)
	# Two weak side fills across the star light: a ship's faces that look
	# away from both star and rim are lit too, so from any view the hull
	# reads as one shape instead of lit tops floating over black gaps.
	var side := sun_dir.cross(Vector3.UP)
	if side.length() < 0.1:
		side = Vector3.RIGHT
	side = side.normalized()
	for sgn in [1.0, -1.0]:
		var fill := DirectionalLight3D.new()
		fill.name = "FillLight"
		fill.light_color = Color(0.62, 0.64, 0.7)
		fill.light_energy = 1.1
		fill.light_specular = 0.0
		parent.add_child(fill)
		fill.look_at_from_position(Vector3.ZERO, -side * sgn + Vector3(0, -0.25, 0), Vector3.UP)
	return {"environment": env, "sun": sun, "mood": mood, "mood_name": mood_name}


static func _load_rocks() -> void:
	if not _rock_meshes.is_empty():
		return
	for i in ROCK_VARIANTS:
		var pair := [null, null]
		var path := ROCK_DIR + "rock_%d.glb" % i
		if ResourceLoader.exists(path):
			var root: Node = (load(path) as PackedScene).instantiate()
			var b := root.find_child("body", true, false)
			var c := root.find_child("crystal", true, false)
			pair[0] = b.mesh if b is MeshInstance3D else null
			pair[1] = c.mesh if c is MeshInstance3D else null
			root.free()
		if pair[0] == null:
			var sm := SphereMesh.new()
			sm.radial_segments = 10
			sm.rings = 6
			pair[0] = sm
		_rock_meshes.append(pair)


static func rock_material(tint := Color("6f6860")) -> StandardMaterial3D:
	var key := tint.to_html()
	if not _rock_mats.has(key):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.albedo_color = tint
		m.roughness = 1.0
		_rock_mats[key] = m
	return _rock_mats[key]


static func crystal_material() -> StandardMaterial3D:
	if _crystal_mat == null:
		# Muted Lumen: glow at most half a ship's (bible rule), no pulse.
		_crystal_mat = StandardMaterial3D.new()
		_crystal_mat.vertex_color_use_as_albedo = true
		_crystal_mat.albedo_color = LUMEN
		_crystal_mat.emission_enabled = true
		_crystal_mat.emission = LUMEN
		_crystal_mat.emission_energy_multiplier = 0.6
		_crystal_mat.roughness = 0.2
	return _crystal_mat


## An asteroid of the given radius (its collision sphere). Same seed, same
## rock on every machine. crystals: show Lumen veins if the variant has them.
static func rock(radius: float, seed: int, tint := Color("6f6860"), crystals := true) -> Node3D:
	_load_rocks()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7919 + 13
	var v: int = posmod(seed, ROCK_VARIANTS)
	if not crystals and v >= 4:
		v -= 4
	var pair: Array = _rock_meshes[v]
	var node := Node3D.new()
	node.name = "Rock"
	var b := MeshInstance3D.new()
	b.mesh = pair[0]
	b.material_override = rock_material(tint.darkened(rng.randf_range(-0.1, 0.15)))
	node.add_child(b)
	if crystals and pair[1]:
		var c := MeshInstance3D.new()
		c.mesh = pair[1]
		c.material_override = crystal_material()
		node.add_child(c)
	node.scale = Vector3.ONE * radius
	node.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
	return node


## Replaces placeholder rock meshes: call with the arena's rock list
## ([position, radius] pairs) under a parent. Returns the rock nodes.
static func populate_rocks(parent: Node, rocks: Array, mood_name := "common", seed := 7) -> Array:
	var mood: Dictionary = MOODS.get(mood_name, MOODS.common)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out := []
	for i in rocks.size():
		var with_crystals := rng.randf() < float(mood.crystals)
		var r := rock(rocks[i][1], seed * 131 + i, mood.rock, with_crystals)
		r.position = rocks[i][0]
		parent.add_child(r)
		out.append(r)
	return out
