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
const VORTEX := preload("res://assets/shaders/jump_vortex.gdshader")
const PLANET := preload("res://assets/shaders/planet.gdshader")
const PLANET_ATMO := preload("res://assets/shaders/planet_atmo.gdshader")
const PLANET_RING := preload("res://assets/shaders/planet_ring.gdshader")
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
		"planets": 0, "crystals": 0.1, "fog": Color(0.22, 0.16, 0.09), "fog_density": 0.0003},
	# Two colliding winds: a dark, cool sky, so the glowing dust is the only warm thing.
	"wind_pair": {"sun": Color(0.0, 0.0, 0.0), "sun_size": 0.0, "band": Color(0.17, 0.2, 0.28), "band_k": 0.22,
		"neb_a": Color(0.12, 0.15, 0.24), "neb_b": Color(0.08, 0.09, 0.15), "neb_k": 0.3,
		"rock": Color("5c5f66"), "light": Color(0.9, 0.94, 1.0), "energy": 0.95, "ambient": Color("1c212c"),
		"planets": 0, "crystals": 0.1},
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
	"black_hole": {"sun": Color(1.0, 0.85, 0.6), "sun_size": 0.05, "band": Color(0.3, 0.28, 0.27), "band_k": 0.7,
		"neb_a": Color(0.3, 0.24, 0.16), "neb_b": Color(0.12, 0.11, 0.1), "neb_k": 0.3,
		"rock": Color("5d5852"), "light": Color(1.0, 0.85, 0.65), "energy": 0.8, "ambient": Color("221f1c"),
		"planets": 0, "crystals": 0.2, "accretion": 1.0},
	"derelict": {"sun": Color(0.75, 0.45, 0.3), "sun_size": 0.03, "band": Color(0.2, 0.18, 0.18), "band_k": 0.25,
		"neb_a": Color(0.25, 0.2, 0.2), "neb_b": Color(0.12, 0.1, 0.12), "neb_k": 0.35,
		"rock": Color("5a524d"), "light": Color(0.95, 0.7, 0.55), "energy": 0.75, "ambient": Color("221d1d"),
		"planets": 1, "crystals": 0.1},
}

## Painted backdrop per system type (galaxy): big warped nebula clouds in
## the type's own colours, kept dark (sky L* < 25). a/b = cloud colours,
## c = lit filaments, k = strength, spread > 0 gathers it round one spot.
const TYPE_SKY := {
	"nebula": [Color(0.55, 0.18, 0.3), Color(0.1, 0.2, 0.3), Color(0.9, 0.6, 0.5), 1.2, 0.0],
	"planetary_nebula": [Color(0.15, 0.45, 0.45), Color(0.35, 0.12, 0.1), Color(0.95, 0.5, 0.35), 1.0, 2.0],
	"wolf_rayet": [Color(0.35, 0.2, 0.55), Color(0.1, 0.15, 0.35), Color(0.7, 0.8, 1.0), 1.0, 0.0],
	"colliding_wind": [Color(0.1, 0.14, 0.24), Color(0.05, 0.06, 0.13), Color(0.32, 0.42, 0.62), 0.45, 1.5],
	"tangle": [Color(0.12, 0.17, 0.15), Color(0.09, 0.07, 0.05), Color(0.4, 0.34, 0.22), 0.7, 0.0],
	"quiet_nebula": [Color(0.2, 0.3, 0.35), Color(0.12, 0.1, 0.18), Color(0.5, 0.6, 0.7), 0.9, 0.0],
	"pulsar": [Color(0.2, 0.35, 0.6), Color(0.1, 0.1, 0.25), Color(0.6, 0.8, 1.0), 0.7, 3.0],
	"magnetar": [Color(0.3, 0.25, 0.6), Color(0.08, 0.08, 0.2), Color(0.75, 0.7, 1.0), 0.7, 3.0],
	"black_widow": [Color(0.4, 0.2, 0.45), Color(0.1, 0.08, 0.18), Color(0.9, 0.6, 0.9), 0.7, 3.0],
	"blackhole": [Color(0.14, 0.2, 0.42), Color(0.32, 0.13, 0.06), Color(0.75, 0.8, 1.0), 1.0, 0.0],
	"microquasar": [Color(0.3, 0.2, 0.35), Color(0.05, 0.04, 0.08), Color(0.7, 0.6, 1.0), 0.6, 2.0],
	"devourer": [Color(0.45, 0.15, 0.08), Color(0.06, 0.03, 0.04), Color(0.95, 0.5, 0.25), 0.6, 2.0],
	"binary_bh": [Color(0.3, 0.2, 0.12), Color(0.04, 0.04, 0.07), Color(0.8, 0.6, 0.4), 0.5, 2.0],
	"merging_bh": [Color(0.25, 0.22, 0.4), Color(0.04, 0.04, 0.08), Color(0.8, 0.75, 1.0), 0.6, 2.0],
	"lone_bh": [Color(0.12, 0.1, 0.1), Color(0.02, 0.02, 0.03), Color(0.4, 0.3, 0.25), 0.3, 3.0],
	"blue_giant": [Color(0.15, 0.25, 0.5), Color(0.08, 0.1, 0.2), Color(0.6, 0.75, 1.0), 0.6, 0.0],
	"red_giant": [Color(0.45, 0.12, 0.08), Color(0.12, 0.05, 0.05), Color(0.9, 0.4, 0.2), 0.6, 0.0],
	"carbon_star": [Color(0.5, 0.1, 0.06), Color(0.1, 0.04, 0.03), Color(0.95, 0.35, 0.15), 0.7, 1.5],
	"tzo": [Color(0.5, 0.2, 0.08), Color(0.1, 0.06, 0.1), Color(0.9, 0.5, 0.3), 0.6, 0.0],
	"strange": [Color(0.16, 0.17, 0.2), Color(0.06, 0.05, 0.08), Color(0.85, 0.82, 0.95), 0.45, 3.0],   # drained, near-colourless: nothing ordinary left
	"boson": [Color(0.1, 0.3, 0.25), Color(0.05, 0.08, 0.12), Color(0.4, 0.9, 0.7), 0.5, 0.0],
	"lbv": [Color(0.4, 0.3, 0.55), Color(0.1, 0.12, 0.25), Color(0.9, 0.85, 1.0), 1.0, 2.5],
	"cataclysmic": [Color(0.3, 0.2, 0.4), Color(0.1, 0.1, 0.15), Color(0.8, 0.7, 1.0), 0.6, 0.0],
	"protoplanetary": [Color(0.4, 0.3, 0.18), Color(0.12, 0.12, 0.15), Color(0.9, 0.75, 0.5), 0.7, 0.0],
	"white_hole": [Color(0.25, 0.3, 0.45), Color(0.08, 0.1, 0.14), Color(0.9, 0.95, 1.0), 0.6, 2.0],
	"flare": [Color(0.4, 0.15, 0.1), Color(0.08, 0.06, 0.08), Color(0.9, 0.45, 0.3), 0.28, 0.0],
	"cepheid": [Color(0.4, 0.33, 0.15), Color(0.1, 0.1, 0.14), Color(0.9, 0.8, 0.5), 0.45, 0.0],
	"dwarf": [Color(0.15, 0.22, 0.3), Color(0.06, 0.07, 0.1), Color(0.7, 0.8, 0.95), 0.28, 0.0],
	"rogue": [Color(0.08, 0.08, 0.12), Color(0.02, 0.02, 0.03), Color(0.3, 0.3, 0.4), 0.25, 0.0],
}
## Gentle systems: a faint backdrop in one of a few palettes (by seed).
const CALM_SKY := [
	[Color(0.12, 0.25, 0.3), Color(0.06, 0.06, 0.12), Color(0.45, 0.65, 0.7), 0.28, 0.0],
	[Color(0.3, 0.15, 0.3), Color(0.06, 0.06, 0.12), Color(0.7, 0.5, 0.7), 0.28, 0.0],
	[Color(0.35, 0.2, 0.1), Color(0.06, 0.06, 0.1), Color(0.8, 0.55, 0.35), 0.28, 0.0],
	[Color(0.12, 0.18, 0.38), Color(0.05, 0.05, 0.1), Color(0.5, 0.6, 0.9), 0.28, 0.0],
]

const PLANET_COLS := [Color(0.55, 0.48, 0.38), Color(0.42, 0.44, 0.46), Color(0.5, 0.47, 0.36),
	Color(0.38, 0.36, 0.34), Color(0.58, 0.55, 0.5), Color(0.46, 0.4, 0.34)]

static var _globe: Mesh = null       # one smooth ball for every world
static var _rock_meshes: Array = []      # [[body, crystal or null], ...]
const ROCK_SHADER := preload("res://assets/shaders/rock.gdshader")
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
	# Galaxy systems have a real star body in the world: no painted sun.
	var sky_sun: bool = opts.get("sky_sun", true)
	mat.set_shader_parameter("sun_size", mood.sun_size if sky_sun else 0.0)
	mat.set_shader_parameter("sun_glow", 1.0 if mood.sun_size > 0.0 and sky_sun else 0.0)
	mat.set_shader_parameter("band_dir", Vector3(rng.randf_range(-0.5, 0.5), 1.0, rng.randf_range(-0.5, 0.5)).normalized())
	mat.set_shader_parameter("band_color", mood.band)
	mat.set_shader_parameter("band_strength", mood.band_k)
	mat.set_shader_parameter("neb_color_a", mood.neb_a)
	mat.set_shader_parameter("neb_color_b", mood.neb_b)
	mat.set_shader_parameter("neb_strength", mood.neb_k)
	mat.set_shader_parameter("seed", float(rng.randi() % 1000))
	mat.set_shader_parameter("accretion", mood.get("accretion", 0.0))
	var n_planets: int = opts.get("planets", mood.planets)   # galaxy: real planet bodies instead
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
	# Distant galaxies: 1-3 per sky, spirals and ellipticals, kept faint.
	var n_gal := 1 + rng.randi() % 3
	for i in 3:
		var gv := Vector4.ZERO
		if i < n_gal:
			var gd := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.7), rng.randf_range(-1, 1)).normalized()
			if gd.dot(sun_dir) > 0.7:
				gd = (gd - sun_dir).normalized()
			gv = Vector4(gd.x, gd.y, gd.z, rng.randf_range(0.09, 0.16) if i == 0 else rng.randf_range(0.035, 0.07))
			mat.set_shader_parameter("gal%d_shape" % i, Vector4(rng.randf_range(0.0, 0.85), rng.randf() * TAU, [0.0, 2.0, 2.0, 3.0][rng.randi() % 4], rng.randf_range(0.7, 1.3)))
		mat.set_shader_parameter("gal%d" % i, gv)
	mat.set_shader_parameter("planet_ring", 0.0)  # rings: TODO, the analytic ring needs work

	var sky := Sky.new()
	sky.sky_material = mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = mood.ambient
	e.ambient_light_energy = 0.6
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

	var sun: DirectionalLight3D = null
	if not opts.get("star_light", true):
		_fills(parent, sun_dir)
		return {"environment": env, "sun": null, "mood": mood, "mood_name": mood_name}
	sun = DirectionalLight3D.new()
	sun.name = "StarLight"
	paint_light(sun, mood.light, mood.energy)
	sun.shadow_enabled = false
	parent.add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -sun_dir, Vector3.UP if absf(sun_dir.y) < 0.99 else Vector3.BACK)
	_fills(parent, sun_dir)
	return {"environment": env, "sun": sun, "mood": mood, "mood_name": mood_name}


## How much of a star's colour falls on ships and stations. An orange star at
## full colour turned bare metal mustard, too near the yellow team, and a blue
## one would lean it to the blue team. The sky, the star, planets, clouds and
## rocks keep the full colour (vision 25 Dec: it is what makes systems differ).
const STAR_TINT := 0.25
const PLAIN_STAR := Color("fffaf0")   # a touch warm, against the cool rim and fills: grey metal stays grey

static func paint_light(light: DirectionalLight3D, star: Color, energy: float) -> void:
	light.light_color = star
	light.light_energy = energy
	var full := Vector3.ONE
	if HullSkin.sloped:
		var pale := PLAIN_STAR.lerp(star, STAR_TINT)
		var a := star.srgb_to_linear()
		var b := pale.srgb_to_linear()
		var k := a.get_luminance() / b.get_luminance()   # as bright as before
		light.light_color = pale
		light.light_energy = energy * k
		full = Vector3(a.r / b.r, a.g / b.g, a.b / b.b) / k
	RenderingServer.global_shader_parameter_set("lc_star", full)


## The daylight on worlds, their air and their rings, which are lit by hand: all of
## it from a burning star, a dim violet from one shut in crystal (turned 0..1).
static func paint_day(turned: float) -> void:
	var c := Vector3.ONE.lerp(Vector3(0.44, 0.33, 0.52), clampf(turned, 0.0, 1.0))
	RenderingServer.global_shader_parameter_set("lc_day", c)


## Rim + two side fills (lighting that keeps hulls readable from any side).
static func _fills(parent: Node, sun_dir: Vector3) -> void:
	# Soft rim light from the far side so the dark side of hulls keeps its shape.
	var rim := DirectionalLight3D.new()
	rim.name = "RimLight"
	rim.light_color = Color(0.55, 0.6, 0.7)
	rim.light_specular = 0.95   # below the star's: starlight.gdshaderinc knows the star by it
	rim.light_energy = 0.8   # shadow sides keep their panels at range (art review 2026-12-09)
	parent.add_child(rim)
	# Two weak side fills across the star light: a ship's faces that look
	# away from both star and rim are lit too, so from any view the hull
	# reads as one shape instead of lit tops floating over black gaps.
	for k in 2:
		var fill := DirectionalLight3D.new()
		fill.name = "FillLight%d" % k   # (two of one name: the second is renamed, set_mood missed it and it stayed for good)
		fill.light_color = Color(0.62, 0.64, 0.7)
		fill.light_energy = 0.42
		fill.light_specular = 0.0
		parent.add_child(fill)
	turn_fills(parent, sun_dir)


## They stand against the star, wherever it is seen from (sun_dir: towards it). In a
## system the star stays and you move: left where they were, the side away from the
## star was plain black in most places.
static func turn_fills(parent: Node, sun_dir: Vector3) -> void:
	var rim := parent.get_node_or_null("RimLight") as DirectionalLight3D
	if rim == null:
		return
	rim.look_at_from_position(Vector3.ZERO, sun_dir + Vector3(0, 0.3, 0), Vector3.UP)
	var side := sun_dir.cross(Vector3.UP)
	side = Vector3.RIGHT if side.length() < 0.1 else side.normalized()
	for k in 2:
		(parent.get_node("FillLight%d" % k) as DirectionalLight3D).look_at_from_position(Vector3.ZERO, side * (-1.0 if k == 0 else 1.0) + Vector3(0, -0.25, 0), Vector3.UP)


## Galaxy: swap the sky and fills for another system type (the old ones are
## freed). Names are galaxy types; a few map onto the art moods.
static func set_mood(parent: Node, galaxy_type: String, seed: int, light_dir := Vector3.ZERO, system_type := "") -> void:
	for n in parent.get_children():
		if n.name == "SpaceEnvironment" or n.name.begins_with("StarLight") or n.name.begins_with("RimLight") or n.name.begins_with("FillLight"):
			parent.remove_child(n)
			n.queue_free()
	var mood: String = {"dwarf": "white_dwarf", "blackhole": "black_hole"}.get(galaxy_type, galaxy_type)
	var opts := {"mood": mood, "seed": seed, "sky_sun": false, "star_light": false, "planets": 0}
	if light_dir != Vector3.ZERO:
		opts["sun_dir"] = light_dir
	var built := build(parent, opts)
	# Painted nebula backdrop for the system type.
	var key := system_type if system_type != "" else galaxy_type
	var pal: Array = TYPE_SKY.get(key, CALM_SKY[absi(seed) % CALM_SKY.size()])
	var env: WorldEnvironment = built.environment
	var mat := env.environment.sky.sky_material as ShaderMaterial
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7 + 3
	mat.set_shader_parameter("neb_color_a", pal[0])
	mat.set_shader_parameter("neb_color_b", pal[1])
	mat.set_shader_parameter("neb_color_c", pal[2])
	mat.set_shader_parameter("neb_strength", pal[3])
	mat.set_shader_parameter("neb_spread", pal[4])
	mat.set_shader_parameter("neb_warp", 1.0)
	mat.set_shader_parameter("neb_dir", Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 0.5), rng.randf_range(-1, 1)).normalized())


## A jump point (galaxy): a heavy segmented ring of weathered metal on eight
## beacon pylons, cool running lights, and a slow swirling lane inside it.
## Local Y is the gate's axis (the disc lies in XZ), radius in metres.
static func jump_gate(radius := 70.0) -> Node3D:
	var root := Node3D.new()
	root.name = "JumpGate"
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.32, 0.33, 0.35)
	metal.metallic = 0.55
	metal.roughness = 0.55
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.albedo_color = Color("9fd8ff")
	lit.emission_enabled = true
	lit.emission = Color("9fd8ff")
	lit.emission_energy_multiplier = 2.2
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 3.6
	tm.outer_radius = radius + 3.6
	tm.rings = 96
	tm.ring_segments = 10
	ring.mesh = tm
	ring.material_override = metal
	root.add_child(ring)
	# Inner light band: a thin glowing torus on the inner face.
	var band := MeshInstance3D.new()
	var bm := TorusMesh.new()
	bm.inner_radius = radius - 4.1
	bm.outer_radius = radius - 3.2
	bm.rings = 96
	bm.ring_segments = 6
	band.mesh = bm
	band.material_override = lit
	root.add_child(band)
	# Pylons with running lights.
	var pyl := BoxMesh.new()
	pyl.size = Vector3(14.0, 18.0, 10.0)
	var strip := BoxMesh.new()
	strip.size = Vector3(1.6, 18.4, 10.4)
	for k in 8:
		var a := TAU * k / 8.0
		var holder := Node3D.new()
		holder.position = Vector3(cos(a), 0, sin(a)) * radius
		holder.rotation.y = -a
		var b := MeshInstance3D.new()
		b.mesh = pyl
		b.material_override = metal
		holder.add_child(b)
		var st := MeshInstance3D.new()
		st.mesh = strip
		st.material_override = lit
		st.position.x = 5.5
		holder.add_child(st)
		root.add_child(holder)
	var disc := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE * (radius - 2.0) * 2.0
	q.orientation = PlaneMesh.FACE_Y
	disc.mesh = q
	var vm := ShaderMaterial.new()
	vm.shader = VORTEX
	disc.material_override = vm
	disc.name = "Lane"
	root.add_child(disc)
	return root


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
			pair[0] = Coarser.of(b.mesh) if b is MeshInstance3D else null
			pair[1] = c.mesh if c is MeshInstance3D else null
			root.free()
		if pair[0] == null:
			var sm := SphereMesh.new()
			sm.radial_segments = 10
			sm.rings = 6
			pair[0] = sm
		_rock_meshes.append(pair)


## Rock, lit in its star's full colour. glow = a little light of its own;
## shaded = the mesh carries its own shading.
static func rock_material(tint := Color("6f6860"), glow := Color.BLACK, shaded := true) -> Material:
	var key := [tint, glow, shaded]
	if not _rock_mats.has(key) and HullSkin.sloped:
		var s := ShaderMaterial.new()
		s.shader = ROCK_SHADER
		s.set_shader_parameter("tint", tint)
		s.set_shader_parameter("glow", glow)
		s.set_shader_parameter("shades", 1.0 if shaded else 0.0)
		_rock_mats[key] = s
	if not _rock_mats.has(key):
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = shaded
		m.albedo_color = tint
		m.roughness = 1.0
		m.emission_enabled = glow != Color.BLACK
		m.emission = glow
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



## A planet you can fly past (galaxy): procedural surface by kind (gas
## giant, rocky, ice, lava), an atmosphere limb, and rings on some gas
## giants. radius in metres; light_dir = towards the star (world).
static func planet(radius: float, seed: int, light_dir := Vector3.UP, force_kind := -1) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var root := Node3D.new()
	root.name = "Planet"
	root.add_to_group("worlds")   # NebulaFog: its sheets thin out before one
	root.set_meta("radius", radius)
	var kinds := [0, 0, 1, 1, 2, 3]
	var kind: int = kinds[rng.randi() % kinds.size()]
	# The galaxy decides what a world is (gas giants are flown into, solid
	# ones crashed into), so it can force the look: 0 gas, 1 rocky, 2 ice, 3 lava,
	# 4 strange matter (dark crystal, crawling seams, no air), 5 a rogue planet
	# (frozen, no sun: starlight, frost and its own last heat), 6 a bare moon
	# (grey rock, ice or sulphur by its seed, no air).
	if force_kind >= 0:
		kind = force_kind
	var palettes := {
		0: [[Color("c9a77a"), Color("7a5a3c"), Color("b0623a")], [Color("b8c4cc"), Color("6c7f8f"), Color("3f5a78")], [Color("d8c9a0"), Color("9a8152"), Color("6e4a2e")]],
		1: [[Color("8a7a5c"), Color("5c5444"), Color("2a4a66")], [Color("7a6650"), Color("4f4438"), Color("3a5a4a")], [Color("9a6a48"), Color("5a3e2c"), Color("2e3e52")]],
		2: [[Color("d8e2ea"), Color("9fb2c2"), Color("5a7a98")]],
		3: [[Color("5a4a40"), Color("2a201c"), Color("ff6a20")]],
		4: [[Color("8f8aa8"), Color("2c2838"), Color("e8d6ff")], [Color("9aa8b0"), Color("283038"), Color("d8f0ff")]],
		5: [[Color("aebccb"), Color("3a3f49"), Color("ff9a5a")]],
		6: [[Color("9a9791"), Color("66655f"), Color("c9c6be")], [Color("b9c6cf"), Color("8ea2b0"), Color("4d5c6b")], [Color("b3a491"), Color("8c7468"), Color("7a3f2c")]],
	}
	var pick: int = rng.randi() % palettes[kind].size()
	var pal: Array = palettes[kind][pick]
	if _globe == null:
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 96
		sm.rings = 48
		_globe = Coarser.of(sm)
	var body := MeshInstance3D.new()
	body.mesh = _globe
	var mat := ShaderMaterial.new()
	mat.shader = PLANET
	mat.set_shader_parameter("kind", kind)
	# Medium is what we advise when the game stutters: its worlds may not
	# cost more than they did, so they take the simple land as well.
	mat.set_shader_parameter("plain_relief", Quality.low() or (kind in [1, 6] and Quality.get_level() == Quality.MEDIUM))
	mat.set_shader_parameter("sort", pick)   # moons: rock, ice, sulphur
	if kind == 6 and pick == 1:
		var own := RandomNumberGenerator.new()
		own.seed = seed + 11
		var cracks: Array[Vector4] = []
		for i in 11:
			var d := Vector3(own.randfn(), own.randfn(), own.randfn()).normalized()
			cracks.append(Vector4(d.x, d.y, d.z, 0.5 * own.randf()))
		mat.set_shader_parameter("crack_at", cracks)
	mat.set_shader_parameter("col_a", pal[0])
	mat.set_shader_parameter("col_b", pal[1])
	mat.set_shader_parameter("col_c", pal[2])
	mat.set_shader_parameter("seed", rng.randf() * 50.0)
	mat.set_shader_parameter("spin", 0.0 if kind == 6 else rng.randf_range(0.002, 0.01))   # moons keep one face to their world
	mat.set_shader_parameter("light_dir", light_dir.normalized())
	body.material_override = mat
	body.scale = Vector3.ONE * radius
	root.add_child(body)
	if kind < 4 and (kind != 3 or rng.randf() < 0.5):
		var atmo := MeshInstance3D.new()
		atmo.mesh = _globe
		var am := ShaderMaterial.new()
		am.shader = PLANET_ATMO
		var tint: Color = {0: Color(0.9, 0.75, 0.55), 1: Color(0.45, 0.65, 1.0), 2: Color(0.6, 0.8, 1.0), 3: Color(1.0, 0.45, 0.2)}[kind]
		am.set_shader_parameter("tint", tint)
		am.set_shader_parameter("light_dir", light_dir.normalized())
		atmo.material_override = am
		atmo.scale = Vector3.ONE * radius * 1.035
		root.add_child(atmo)
	if kind == 0 and rng.randf() < 0.55:
		var ring := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(2.0, 2.0)
		q.orientation = PlaneMesh.FACE_Y
		ring.mesh = q
		var rm := ShaderMaterial.new()
		rm.shader = PLANET_RING
		rm.set_shader_parameter("col", (pal[0] as Color).lerp(Color(0.8, 0.78, 0.72), 0.4))
		rm.set_shader_parameter("seed", rng.randf() * 40.0)
		ring.material_override = rm
		ring.scale = Vector3.ONE * radius * rng.randf_range(2.0, 2.6)
		ring.rotation = Vector3(rng.randf_range(-0.45, 0.45), 0, rng.randf_range(-0.45, 0.45))
		root.add_child(ring)
	root.rotation.z = rng.randf_range(-0.35, 0.35)
	return root


## A meteor field (galaxy, FTL-style bombardment zone): a flattened swarm of
## sculpted rocks of every size (MultiMesh per rock model, cheap), a brown
## dust haze so the zone reads from afar, and tumbling motion for the caller
## to spin (rotate the returned node slowly). radius in metres.
## lobes (CloudShape.lobes, optional): rocks and dust fill those lobes
## instead of one flattened disc, so the field is as ragged as its harm.
static func meteor_field(radius: float, seed: int, count := 320, lobes: Array = []) -> Node3D:
	_load_rocks()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var root := Node3D.new()
	root.name = "MeteorField"
	if Quality.low():
		count = count / 2   # Graphics: Low (fewer, same spread)
	var per := {}
	for v in 4:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _rock_meshes[v][0]
		per[v] = [mm, [], []]
	# Lobes weighted by volume (wisps get a thin share of stones).
	var weights: Array = []
	var total := 0.0
	for l in lobes:
		var bb: Basis = l.b
		var v: float = bb.x.length() * bb.y.length() * bb.z.length() * (0.3 if l.wisp else 1.0)
		total += v
		weights.append(total)
	for k in count:
		var p := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.28, 0.28), rng.randf_range(-1, 1))
		if p.length() > 1.0:
			p = p.normalized() * sqrt(rng.randf())
		if not lobes.is_empty():
			p = _in_lobe(lobes[_pick_lobe(rng, weights, total)], rng, 0.9) / radius
		# Mostly small stones, a few big ones; flat, round and long ones
		# (vision pass 2: "big and small, flat and round").
		var sc := lerpf(1.0, 16.0, pow(rng.randf(), 3.2))
		var form := rng.randf()
		var axes := Vector3(1.0, rng.randf_range(0.75, 1.0), rng.randf_range(0.8, 1.1))
		if form < 0.25:
			axes = Vector3(rng.randf_range(1.0, 1.25), rng.randf_range(0.62, 0.78), rng.randf_range(0.85, 1.1))   # blocky (vision: no pancakes)
		elif form < 0.45:
			axes = Vector3(rng.randf_range(1.4, 1.75), rng.randf_range(0.78, 0.95), rng.randf_range(0.8, 1.0))   # long chunk (vision: no saucers)
		var b := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)).scaled(axes * sc)
		var vi := rng.randi() % 4
		per[vi][1].append(Transform3D(b, p * radius))
		per[vi][2].append(_field_stone(rng))
	# Lighter stone than loose rocks: a field must read lit from afar (galaxy:
	# "faint and dark"). The colour is per stone (instance colour).
	var mat := rock_material(Color(1, 1, 1))
	for v in per:
		var mm: MultiMesh = per[v][0]
		var xs: Array = per[v][1]
		mm.instance_count = xs.size()
		for i in xs.size():
			mm.set_instance_transform(i, xs[i])
			mm.set_instance_color(i, per[v][2][i])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = mat
		root.add_child(mi)
		StoneRanks.beside(mi)
	# A few big slow boulders that catch the light: the field has landmarks
	# from afar. Inside the lobe bodies, well clear of the edges.
	var bodies: Array = []
	for l in lobes:
		if not l.wisp:
			bodies.append(l)
	for k in (2 if Quality.low() else rng.randi_range(3, 5)):
		var at := Vector3.ZERO
		if not bodies.is_empty():
			at = _in_lobe(bodies[k % bodies.size()], rng, 0.55)
		var bo := rock(rng.randf_range(30.0, 70.0), rng.randi() % 4, _field_stone(rng).lightened(0.05), false)
		bo.name = "Boulder"
		bo.position = at
		var sp := SlowSpin.new()
		sp.axis = Vector3(rng.randf_range(-1, 1), 1.0, rng.randf_range(-1, 1)).normalized()
		sp.speed = rng.randf_range(0.02, 0.06) * (1.0 if rng.randf() < 0.5 else -1.0)
		bo.add_child(sp)
		root.add_child(bo)
	_field_dust(root, radius, rng, lobes)
	root.add_child(_field_streaks(radius, rng, lobes, 32 if Quality.low() else 90))
	root.add_child(_field_glints(radius, rng, lobes, 500 if Quality.low() else 1600))
	return root


## Stone colours in a field: grey-brown mostly, some rust, dark basalt and
## pale chalk (brightness spread, not hue, does most of the work).
static func _field_stone(rng: RandomNumberGenerator) -> Color:
	var r := rng.randf()
	var c := Color("8c8072")
	if r < 0.18:
		c = Color("9a6f55")   # rust
	elif r < 0.32:
		c = Color("5d5853")   # basalt
	elif r < 0.42:
		c = Color("b2aa9c")   # chalk
	return c.lightened(rng.randf_range(-0.08, 0.1))


static func _pick_lobe(rng: RandomNumberGenerator, weights: Array, total: float) -> int:
	var pick := rng.randf() * total
	var li := 0
	while li < weights.size() - 1 and weights[li] < pick:
		li += 1
	return li


## A random point inside a lobe (fill 0..1 of its body).
static func _in_lobe(l: Dictionary, rng: RandomNumberGenerator, fill: float) -> Vector3:
	var u := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
	while u.length() > 1.0:
		u = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
	return (l.c as Vector3) + (l.b as Basis) * (u * fill)


static var _streak_mat: ShaderMaterial
## The bombardment, drawn (vision: "constant bombardment" must read as moving
## danger from far, not a calm cloud): meteors fly chords through the lobe
## bodies, mostly one way (the field's long streak lobe, else its main body's
## long axis), looping on the shader clock. Chords stay inside their lobe
## (ellipsoids are convex), so drawn = harmful.
static func _field_streaks(radius: float, rng: RandomNumberGenerator, lobes: Array, count: int) -> MultiMeshInstance3D:
	if _streak_mat == null:
		_streak_mat = ShaderMaterial.new()
		_streak_mat.shader = load("res://assets/shaders/field_streak.gdshader")
	var bodies: Array = []
	var flow := Vector3(1, 0, 0)
	var best := 0.0
	for l in lobes:
		if l.wisp:
			continue
		bodies.append(l)
		var bb: Basis = l.b
		var ratio := bb.x.length() / maxf(minf(bb.y.length(), bb.z.length()), 1.0)
		if ratio > best:
			best = ratio
			flow = bb.x.normalized()
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = count
	for i in count:
		var a := Vector3.ZERO
		var b := Vector3.ZERO
		# Every 12th: a long bright one, a cue that reads from far.
		var hero := i % 12 == 0
		if bodies.is_empty():
			a = Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5)) * radius
			b = a + flow * radius * 0.6
		else:
			var l: Dictionary = bodies[0 if hero else rng.randi() % bodies.size()]
			var inv: Basis = l.inv
			# A chord of the unit sphere in the lobe's frame, near the flow.
			var d := (inv * (flow + Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(-0.15, 0.15), rng.randf_range(-0.35, 0.35)))).normalized()
			if rng.randf() < 0.15:
				d = -d   # a few against the stream
			var off := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			off = (off - d * off.dot(d)).limit_length(0.7) * rng.randf()
			var half := sqrt(maxf(1.0 - off.length_squared(), 0.0)) * 0.82   # ends stay inside CloudShape.SOFT (0.92)
			var bb: Basis = l.b
			a = (l.c as Vector3) + bb * (off - d * half)
			b = (l.c as Vector3) + bb * (off + d * half)
		var chord := b - a
		var clen := chord.length()
		var x := Transform3D(Basis(chord, Vector3.UP, chord.cross(Vector3.UP).normalized() if absf(chord.normalized().y) < 0.99 else Vector3.RIGHT), a)
		mm.set_instance_transform(i, x)
		var speed := rng.randf_range(90.0, 220.0)   # m/s, like the real meteors
		mm.set_instance_custom_data(i, Color(rng.randf(), maxf(clen / speed, 1.5) + rng.randf_range(0.0, 2.5), clampf(120.0 / maxf(clen, 1.0), 0.08, 0.4) * (1.8 if hero else 1.0), 1.5 if hero else rng.randf_range(0.6, 1.0)))
	var mi := MultiMeshInstance3D.new()
	mi.name = "FieldStreaks"
	mi.multimesh = mm
	var sm := _streak_mat.duplicate() as ShaderMaterial
	sm.set_shader_parameter("field_r", radius)
	mi.material_override = sm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = radius
	return mi


static var _dust_shader: Shader
## Field dust as a volume (vision pass 2): several overlapping clump cards
## inside each lobe body (densest where they overlap), a few faint long wisps
## at the edges and along the streamers. No card shows a rim.
static func _field_dust(root: Node3D, radius: float, rng: RandomNumberGenerator, lobes: Array) -> void:
	if _dust_shader == null:
		_dust_shader = load("res://assets/shaders/field_dust.gdshader")
	var q := QuadMesh.new()
	q.size = Vector2(2.0, 2.0)
	var cards: Array = []   # [pos, scale, opacity, stretch]
	if lobes.is_empty():
		for k in 10:
			cards.append([Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.12, 0.12), rng.randf_range(-0.6, 0.6)) * radius, radius * rng.randf_range(0.3, 0.5), 0.22, Vector2.ONE])
	for l in lobes:
		var bb: Basis = l.b
		var big := maxf(bb.x.length(), bb.z.length())
		if l.wisp:
			# Streamer: a row of small faint puffs along its long axis.
			var thick := maxf(bb.y.length(), bb.z.length())
			for t in [-0.7, -0.25, 0.2, 0.65]:
				cards.append([(l.c as Vector3) + bb.x * t, thick * rng.randf_range(2.2, 3.2), 0.12, Vector2.ONE])
			continue
		# Clumps: 2-4 per lobe, off centre, so the density is uneven.
		var n := 2 + int(big / radius * 4.0)
		if Quality.low():
			n = maxi(1, n / 2)
		for k in mini(n, 4):
			cards.append([_in_lobe(l, rng, 0.45), big * rng.randf_range(0.5, 0.8), rng.randf_range(0.2, 0.3), Vector2(1.0, rng.randf_range(0.7, 1.0))])
		# Edge wisp: big, faint, thinning out past the body.
		if not Quality.low():
			cards.append([l.c, big * 1.25, 0.08, Vector2(1.0, rng.randf_range(0.45, 0.7))])
	for cd in cards:
		var d := MeshInstance3D.new()
		d.name = "Dust"
		d.mesh = q
		var m := ShaderMaterial.new()
		m.shader = _dust_shader
		m.set_shader_parameter("seed", rng.randf() * 100.0)
		m.set_shader_parameter("opacity", cd[2])
		m.set_shader_parameter("field_r", radius)
		m.set_shader_parameter("stretch", cd[3])
		m.set_shader_parameter("spin", rng.randf() * TAU)
		m.set_shader_parameter("tint", Vector3(0.95, 0.76, 0.56) * rng.randf_range(0.9, 1.05))
		d.material_override = m
		d.position = cd[0]
		d.scale = Vector3.ONE * float(cd[1])
		d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(d)


static var _glint_mat: ShaderMaterial
## Sunlit grit through the field's lobes (steady specks with a pixel floor):
## from afar the ragged lobes show as glittering places, not empty sky.
static func _field_glints(radius: float, rng: RandomNumberGenerator, lobes: Array, count: int) -> MultiMeshInstance3D:
	if _glint_mat == null:
		_glint_mat = ShaderMaterial.new()
		_glint_mat.shader = load("res://assets/shaders/field_glint.gdshader")
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = q
	mm.instance_count = count
	for i in count:
		var p: Vector3
		if lobes.is_empty():
			p = Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.28, 0.28), rng.randf_range(-1, 1)) * radius * 0.95
		else:
			var l: Dictionary = lobes[rng.randi() % lobes.size()]
			var u := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			while u.length() > 1.0:
				u = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
			# Denser toward each lobe's edge band: the ragged outline shows.
			u = u.normalized() * pow(u.length(), 0.6)
			p = (l.c as Vector3) + (l.b as Basis) * (u * 0.9)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.6, 2.4)), p))
	var mi := MultiMeshInstance3D.new()
	mi.name = "FieldGlints"
	mi.multimesh = mm
	var gm := _glint_mat.duplicate() as ShaderMaterial
	gm.set_shader_parameter("field_r", radius)
	mi.material_override = gm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = radius
	return mi


## One flying meteor (field bombardment): a sculpted rock, glowing hot on its
## leading face. Local -Y = direction of flight (ShotLook projectile space).
static func meteor_rock(radius: float, seed: int) -> Node3D:
	var n := rock(radius, seed, Color("5e564e"), false)
	return n
