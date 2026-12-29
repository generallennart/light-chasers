class_name PhenomenaArt

## One name per region kind: world label, where-you-are plate and map word
## all read it (vision: one name for one thing; docs/hud-voice.md table).
const TWIN_WORD := "GAS DISC"
const TWIN_LINE := TWIN_WORD + " · slows you, nobody sees past 600 m"
const REGION_NAME := {"nebula_emission": "GLOWING NEBULA", "nebula_dark": "DARK NEBULA", "nebula_ion": "ION NEBULA", "dust": "DUST CLOUD", "soot": "SOOT", "jet_lobe": "JET LOBE", "boson_cloud": "BOSON CLOUD", "ion_storm": "ION STORM"}


## The region's name in this system ("" if the kind has none here): a
## carbon star's dust is soot, a Wolf-Rayet's dust shell is its wind.
const JET_LOBE_LINE := "JET LOBE · drains shields, slows you"
const ECHO_LINE := "SOOT · slow, hides you until the star's light comes by"
const SOOT_LINE := "SOOT · slow, nobody sees past 450 m"   # Phenomena.SOOT_SIGHT
const RING_LINE := "DUST RING · cruise crawls, grit hurts, use the openings"
const BOSON_CLOUD_LINE := "BOSON CLOUD · cruise crawls, fills shields and batteries"
const CHARGED_LINE := "CHARGED BELT · fills batteries, drains shields"
const ARM_LINE := "DUST ARM · cruise crawls, grit wears you down, the lanes are clear"
const WIND_LINE := "STELLAR WIND · pushes you outward, slows you"
## A blue giant's radiation zone (Phenomena.giant_rad_at): world label on its
## edge, the plate inside and the map word share this one name.
const ORE_NAME := "ORE CLUSTER"
const ORE_LINE := "ORE CLUSTER · others see you only within 1.5 km, a shot or a mining laser shows you"   # VoidSight.ORE_SIGHT
const RAD_BELT_LINE := "RADIATION BELT · drains shields, then hurts crew"
const HOLE_LABEL := "WANDERING BLACK HOLE · cruise past it close: it slings you, inside the pale ring it kills"
const PLATE_LABEL := "DYSON PLATE · still works, fills the batteries of ships close to it"
const ROGUE_LABEL := "ROGUE PLANET · hides ships close to it and carries them across"
const STRING_LABEL := "COSMIC STRING · cruise along it, never touch it"
const STRING_HOLD := 1500.0   # Phenomena.STRING_REACH: where it takes hold
const RAD_ZONE_LINE := "RADIATION · drains shields, then hurts crew"
const RAD_ZONE_NAME := "RADIATION"
const STRANGE_WIND_NAME := "STRANGELET WIND"
const STRANGE_WIND_LINE := "STRANGELET WIND · rots ships without shields"
## A belt's one name and its world line (label, map word; vision: one name
## for one thing). A disc's outer ring (variety disc pattern) is whole rock,
## opened only at its marked gaps; a broken belt (arcs, shards) is shattered.
static func belt_line(f: Dictionary) -> String:
	if f.get("burn", false):
		return "BURNING DISC · burns you, cruise crawls, streams are clear"
	if f.get("disc_ring", false):
		return "ROCK RING · boulders, cruise crawls, openings are faster"
	if f.get("torn", false):
		return "TORN PLANET · Ferrite, cruise crawls, the open side is faster"
	if f.has("split"):
		return "BROKEN PLANET · Ferrite, cruise crawls, between its halves is faster"
	if f.get("field", false):
		return "ROCK FIELD · mining, crowded flying"   # small and thin: fly over it
	if f.get("thrown", false):
		return "THROWN ROCK · a broken shell, cruise crawls, openings are faster"
	if f.get("stand", false) and not f.has("shards"):
		return "ASTEROID BELT · cruise crawls, openings are faster"
	if f.has("arcs") or f.has("shards"):
		# "dense ferrite": the most pockets of any type (30-40) and ferrite
		# 8 of its 9 material shares (system_types "shattered").
		return "SHATTERED BELT · dense Ferrite, tight lanes"
	return "ASTEROID BELT · mining fields, crowded flying"


static func belt_name(f: Dictionary) -> String:
	return belt_line(f).get_slice(" · ", 0)
static func region_name(kind: String, sys_type: String, shell := false) -> String:
	if kind == "dust" and sys_type == "carbon_star":
		return "SOOT"   # (a drawn galaxy still says dust until it is made)
	if kind == "dust" and sys_type == "colliding_wind":
		return "DUST ARM"
	if kind == "dust" and sys_type == "binary":
		return "DUST RING"
	if kind == "dust" and shell and sys_type == "wolf_rayet":
		return "STELLAR WIND"   # the dust shell's wind pushes you out (Phenomena.SHELL_WIND)
	return str(REGION_NAME.get(kind, ""))
## Looks for the galaxy's stars, worlds and phenomena (thread "Fill the
## galaxy with varied systems"). First pass, built to read clearly; the art
## thread owns polishing them. Clarity rules: shape, brightness and pattern
## tell things apart, never colour alone (G is colourblind); every hazard
## carries a name label; scenery stays dimmer than combat.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const ST := preload("res://scripts/galaxy/system_types.gd")
const CLOUD := preload("res://assets/shaders/phenomenon_cloud.gdshader")
const CLOUD_VOLUME := preload("res://assets/shaders/cloud_volume.gdshader")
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


static var _fs: SphereMesh


## A smooth sphere for big bodies seen up close (no facets on the limb).
static func _fine_sphere() -> SphereMesh:
	if _fs == null:
		_fs = SphereMesh.new()
		_fs.radius = 1.0
		_fs.height = 2.0
		_fs.radial_segments = 128
		_fs.rings = 64
	return _fs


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
					var one := _star_body(GalaxyGen.pair_star(s, k), _pair_colour(s, col, k), s.type, disc_seed(s) * 7 + k, s, k)
					one.name = "Star%d" % k
					root.add_child(one)
			else:
				root.add_child(_star_body(st, col, s.type, disc_seed(s) * 7, s, 0))
		"gas":
			var pl := WorldArt.planet(st.r, disc_seed(s) * 977 + 13, Vector3.UP, 0)
			root.add_child(pl)
			root.add_child(volume(st.r * 1.08, Color(0.6, 0.35, 0.2), 0.25, {"edge": 3.0, "seed": 3.0}))
		"hole":
			if st.binary > 0.0:
				for k in 2:
					var one := black_hole(float(st.r), float(st.kill), float(st.heat), disc_seed(s) * 2 + k, false, s.type, float(st.binary) * PAIR_DISC)
					one.name = "Star%d" % k
					if s.has("merge_at"):
						(one.get_node("HoleWatch") as HoleWatch).sys = s   # the merged one is drawn as big as it kills
					root.add_child(one)
			else:
				var orbit := 0.0
				for f in s.features:
					if f.kind == "companion":
						orbit = float(f.orbit) * 0.85
				var bh := black_hole(float(st.r), float(st.kill), float(st.heat), disc_seed(s), false, s.type, orbit)
				(bh.get_node("HoleWatch") as HoleWatch).sys = s   # devourers grow (HoleWatch.growth_fn)
				root.add_child(bh)
			if WindArm.of(s).get("arm", {}).has("gas"):
				# It bends the sky without the gas, so it is drawn before the gas
				# (WindPair): after it, it cut a dark hole into the bank behind it.
				for hm in root.find_children("*", "MeshInstance3D", true, false):
					hm.sorting_offset = -3.0e7
			# Sits on the rim of the point of no return and only shows when
			# you are near enough for it to matter (galaxy QA: it floated
			# over the hole from everywhere).
			var pnr := label("POINT OF NO RETURN", Vector3(0, float(st.kill) * 1.08, 0), Color(0.95, 0.95, 1.0))
			pnr.visibility_range_end = float(st.kill) * 9.0
			pnr.visibility_range_end_margin = float(st.kill) * 2.0
			pnr.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if st.binary <= 0.0:   # a pair: the middle between them is not the rim
				root.add_child(pnr)
			else:
				pnr.free()
			if "jets" in t.effects:
				# Relativistic jets out of the disc's poles (set_jets aims them
				# and the disc every frame from the precession).
				for k in 2:
					for sh in [false, true]:
						var jet := MeshInstance3D.new()
						jet.name = "Jet%d%s" % [k, "s" if sh else ""]
						jet.mesh = _jet_mesh()
						# The mesh's own box ends at 60 km: further out the jet was not
						# drawn at all, though it kills to the system's edge.
						var jr := Gen.radius_of(s) * 1.05
						jet.custom_aabb = AABB(-Vector3.ONE * jr, Vector3.ONE * jr * 2.0)
						var jm := ShaderMaterial.new()
						jm.shader = JET
						jm.set_shader_parameter("sgn", 1.0 if k == 0 else -1.0)
						jm.set_shader_parameter("sheath", sh)
						jm.set_shader_parameter("deadly", 1.0)   # kills at once: the most visible thing here (QA r19)
						jm.set_shader_parameter("radius", Phenomena.JET_RADIUS)
						jm.set_shader_parameter("seed", float(k * 7 + disc_seed(s) % 11))
						jm.set_shader_parameter("hole_rs", 2.0 * float(st.kill) / (1.0 + sqrt(1.0 - pow(float(Phenomena.HOLE_SPIN.get(s.type, 0.6)), 2.0))))
						jm.render_priority = 1   # after the hole, so its shadow shows through
						if not sh:
							# Sound: a thud as each bullet leaves (jet.gdshader bullets).
							var js := float(k * 7 + disc_seed(s) % 11)
							var bl := []
							for bi in 5:
								bl.append([0.045, bi * 0.2 + js * 0.07])
							jet.add_child(CueClock.make("sp_jet_knot", Phenomena.JET_RADIUS * Phenomena.JET_SHEATH * 1.8, bl, -4.0))
						jet.material_override = jm
						jet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
						root.add_child(jet)
				# Where each jet rams the gas: a terminal hotspot and a lumpy
				# lobe swept back along it (W50-like "ears"), placed by set_jets
				# on Phenomena's lobe (JET_LOBE_R at 0.92 of the jet).
				for k in 2:
					var lq := QuadMesh.new()
					lq.size = Vector2(2, 2)
					var lobe := MeshInstance3D.new()
					lobe.name = "Lobe%d" % k
					lobe.mesh = lq
					var lm := ShaderMaterial.new()
					lm.shader = JET_LOBE
					lm.set_shader_parameter("seed", float(k * 13 + disc_seed(s) % 17))
					lobe.material_override = lm
					lobe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					lobe.scale = Vector3.ONE * Phenomena.JET_LOBE_R * 2.2
					lobe.extra_cull_margin = Phenomena.JET_LOBE_R * 3.0
					root.add_child(lobe)
				set_jets(root, s, 0.0, Gen.radius_of(s))
		"white_hole":
			root.add_child(black_hole(float(st.r), float(st.kill), float(st.heat), disc_seed(s), true, s.type))
			# A soft blue-white bloom; the outflow itself is in the shader
			# (no straight streamers: G 13:15 "so euclidean and organized").
			var wg := glow(float(st.r) * 0.3, float(st.kill) * 2.6, Color(0.8, 0.88, 1.0), 0.3)
			(wg.material_override as ShaderMaterial).set_shader_parameter("rays", 0.0)
			root.add_child(wg)
			# Drawn before the dust its eruptions throw (RockRingArt): that came and
			# went from one frame to the next as the order of the two flipped.
			for hm in root.find_children("*", "MeshInstance3D", true, false):
				hm.sorting_offset = -3.0e7
	if s.type == "boson":
		var bs := MeshInstance3D.new()
		bs.name = "BosonStar"
		bs.mesh = _sphere_mesh()
		var bm := ShaderMaterial.new()
		bm.shader = BOSON
		bm.set_shader_parameter("seed", float(disc_seed(s) % 17))
		bs.material_override = bm
		bs.scale = Vector3.ONE * Phenomena.BOSON_R
		bs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(bs)
	if s.has("twin"):
		root.add_child(WindPair.make(s))
		var tw: Dictionary = WindArm.of(s).arm
		root.add_child(_of_region(ring_label(TWIN_LINE, float(tw.disc[1]) * 0.75, float(tw.disc[1]) * 0.5, Color(0.98, 0.8, 0.62)), WindArm.of(s)))
	if s.type in ["black_widow", "devourer"] and not WindArm.of(s).is_empty():
		root.add_child(WindPair.make(s))
		var ta: Dictionary = WindArm.of(s).arm
		root.add_child(_of_region(ring_label(REGION_NAME["nebula_emission"] + " · nobody sees past %d m" % roundi(Phenomena.EMISSION_SIGHT), float(ta.r1) * 0.7, float(ta.w1) * 1.4, Color(0.95, 0.75, 0.72)), WindArm.of(s)))
	if s.type in ["colliding_wind", "binary"] or (s.type == "merging_bh" and not WindArm.of(s).is_empty()):
		root.add_child(WindPair.make(s))
		if s.type == "merging_bh":
			var gas := WindArm.rim(WindArm.of(s).arm)
			root.add_child(_of_region(ring_label(REGION_NAME["nebula_emission"] + " · nobody sees past %d m" % roundi(Phenomena.EMISSION_SIGHT), gas[0], gas[1] * 2.0, Color(0.95, 0.75, 0.72)), WindArm.of(s)))
		if s.type == "binary" and not WindArm.of(s).is_empty():
			var ra: Dictionary = WindArm.of(s).arm
			root.add_child(_of_region(ring_label(RING_LINE, float(ra.ring), float(ra.w0) * 2.0, Color(0.8, 0.72, 0.6)), WindArm.of(s)))
	var gz := GalaxyGen.giant_zone(s)
	if gz > 0.0 and st.kind == "star":
		# Giants (vision 20 Dec): the zone edge in the world, graded like the
		# damage (heat: mild at the edge, deadly at the surface).
		var rad := GalaxyGen.GIANT_RAD.has(str(s.type))
		root.add_child(ZoneEdge.make(gz, float(st.kill), float(st.r), 1 if rad else 0, disc_seed(s)))
	if GalaxyGen.strange_wind(s) > 0.0:
		root.add_child(ZoneEdge.make(GalaxyGen.strange_wind(s), float(st.kill), float(st.r), 2, disc_seed(s)))
	if st.kind == "star":
		# Under the star (the heat band's label sits above): what it does.
		var stl := label("STAR · burns close, kills on touch", Vector3(0, maxf(float(st.r), float(st.kill)) * 1.05, 0), Color(1.0, 0.85, 0.6))
		stl.set_meta("no_leader", true)   # sits on the disc it names
		stl.set_meta("star_reach", float(st.kill))
		stl.set_meta("label_first", true)   # the thing that kills always keeps its label
		root.add_child(stl)
	elif st.kind == "gas":
		# The one thing to see here had no name (label sweep, 23 Dec).
		var gl := label("BROWN DWARF · crushing deep inside", Vector3(0, float(st.r) * 1.05, 0), Color(0.95, 0.85, 0.7))
		gl.set_meta("no_leader", true)
		root.add_child(gl)
	elif st.kind in ["hole", "white_hole"]:
		# Vision 23 Dec: a first-timer read the hole as the gas giant beside it.
		var words := "WHITE HOLE · pushes you outward" if st.kind == "white_hole" else ("TWO BLACK HOLES · pull you in, no way back" if float(st.binary) > 0.0 else "BLACK HOLE · pulls you in, no way back")
		var hl := label(words, Vector3(0, float(st.kill) * 1.7, 0), Color(0.88, 0.9, 1.0))
		hl.set_meta("no_leader", true)
		hl.set_meta("label_first", true)
		hl.name = "HoleLabel"
		root.add_child(hl)
	if st.kind in ["star", "white_hole"] and st.heat > st.kill:
		var hbl := label("HEAT BAND · burns you, can be harvested", Vector3(0, maxf(float(st.heat), maxf(float(st.r), float(st.kill)) * (2.8 if st.kind == "white_hole" else 1.5)), 0), Color(1.0, 0.75, 0.45))
		hbl.set_meta("no_leader", true)   # at the band's outer edge, where the burn starts
		root.add_child(hbl)
	return root


const BOSON := preload("res://assets/shaders/boson_star.gdshader")
const BLACK_HOLE := preload("res://assets/shaders/black_hole.gdshader")


## A black hole with a lensed, swirling accretion disc (black_hole.gdshader).
## Matches the gameplay model (Phenomena.holes): the horizon is `kill`, the
## mass M = kill / (1 + sqrt(1 - chi^2)), the spin chi by system type. The
## disc's inner edge sits at the ISCO, its size depends on how well fed the
## hole is (G 13:15: "differently sized as is realistic"). Local XZ is the
## disc plane = the spin axis is local +Y (set_jets tilts a microquasar's).
## Disc outer edge by type, in units of the gameplay heat band: a well-fed
## devourer has a big bright disc, a starved lone hole only a faint hot
## ring. Never past ~0.6 of a companion's orbit (its Roche lobe would cut it).
# G 16:48: "the discs feel small": wide, Interstellar-style discs.
const DISC_HEAT := {"blackhole": 6.0, "devourer": 7.0, "microquasar": 4.5, "lone_bh": 0.0, "binary_bh": 2.6}
const PAIR_DISC := 0.8   # a pair's discs end where the partner's pull cuts them (share of half the separation)
const DISC_GLOW := {"lone_bh": 0.55, "binary_bh": 0.85}


static func isco(chi: float) -> float:
	var z1 := 1.0 + pow(1.0 - chi * chi, 1.0 / 3.0) * (pow(1.0 + chi, 1.0 / 3.0) + pow(maxf(1.0 - chi, 0.0), 1.0 / 3.0))
	var z2 := sqrt(3.0 * chi * chi + z1 * z1)
	return 3.0 + z2 - sqrt(maxf((3.0 - z1) * (3.0 + z1 + 2.0 * z2), 0.0))


## Outer edge of a hole's drawn disc in metres (galaxy-variety: the disc's
## gameplay zone uses the same number, so what you see is what heats you).
static func disc_radius(heat: float, seed: int, type: String, max_r := 0.0) -> float:
	var d_out: float = heat * float(DISC_HEAT.get(type, 2.6)) * float(disc_feed(seed, type)[0])
	if max_r > 0.0:
		d_out = minf(d_out, max_r)
	return d_out


## How well fed this hole is (G 19:03: discs "all too small and too samey;
## some should have basically no disc"): [size factor, brightness factor].
## Starved holes keep only a faint hot ring at the ISCO; gluttons spread
## their gas far out. Each type leans its own way, the seed picks.
const FEED := {
	# weights for starved / slim / fed / glutton
	"blackhole": [0.18, 0.27, 0.35, 0.20],
	"devourer": [0.0, 0.1, 0.4, 0.5],
	"microquasar": [0.05, 0.45, 0.4, 0.1],
	"binary_bh": [0.0, 0.55, 0.45, 0.0],   # both holes of a pair show a disc (vision: you must see two)
	"lone_bh": [1.0, 0.0, 0.0, 0.0],
}
static func disc_feed(seed: int, type: String) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 31 + 7
	var w: Array = FEED.get(type, [0.2, 0.3, 0.35, 0.15])
	var x := rng.randf()
	var k := 0
	while k < 3 and x > float(w[k]):
		x -= float(w[k])
		k += 1
	match k:
		0: return [rng.randf_range(0.0, 0.06), rng.randf_range(0.35, 0.55)]
		1: return [rng.randf_range(0.3, 0.6), rng.randf_range(0.7, 0.9)]
		2: return [rng.randf_range(0.85, 1.5), 1.0]
		_: return [rng.randf_range(1.9, 3.2), rng.randf_range(1.05, 1.25)]


## Same, for a system (k = which hole of a binary).
## Look seed of a system's disc (GalaxyGen sets disc_seed; old data: the id).
static func disc_seed(s: Dictionary) -> int:
	return int(s.get("disc_seed", s.id))


static func disc_radius_of(s: Dictionary, st: Dictionary, k := 0) -> float:
	if float(st.binary) > 0.0:
		return disc_radius(float(st.heat), disc_seed(s) * 2 + k, s.type, float(st.binary) * PAIR_DISC)
	var orbit := 0.0
	for f in s.features:
		if f.kind == "companion":
			orbit = float(f.orbit) * 0.85
	return disc_radius(float(st.heat), disc_seed(s), s.type, orbit)


## A small hole in a system with gas or dust: see black_hole.gdshader, tight.
static func lens_among_gas(n: Node) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).material_override as ShaderMaterial
		if m and m.shader == BLACK_HOLE:
			m.set_shader_parameter("tight", 1.0)


static func black_hole(r: float, kill: float, heat: float, seed := 0, white := false, type := "", max_r := 0.0) -> Node3D:
	var n := Node3D.new()
	n.name = "BlackHole"
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	var mi := MeshInstance3D.new()
	mi.mesh = q
	var chi: float = 0.5 if white else float(Phenomena.HOLE_SPIN.get(type, 0.6))
	var root1 := sqrt(1.0 - chi * chi)
	var mass := kill / (1.0 + root1)
	var pro := 2.0 * (1.0 + cos(2.0 / 3.0 * acos(-chi)))
	var retro := 2.0 * (1.0 + cos(2.0 / 3.0 * acos(chi)))
	var d_out: float = maxf(disc_radius(heat, seed, type, max_r) / mass, isco(chi) * 1.7)
	if white:
		d_out = heat * 1.6 / mass   # how far the outflow carries before it fades
	var reach := maxf(d_out * 1.35, 30.0)   # wide enough for the lens to fade out gently
	var m := ShaderMaterial.new()
	m.shader = BLACK_HOLE
	m.set_shader_parameter("rs", mass)
	m.set_shader_parameter("chi", chi)
	m.set_shader_parameter("horizon", 1.0 + root1)
	m.set_shader_parameter("ph_pro", pro)
	m.set_shader_parameter("ph_retro", retro)
	m.set_shader_parameter("disc_in", (1.0 + root1) * 1.3 if white else isco(chi))
	m.set_shader_parameter("lens_reach", Phenomena.LENS_REACH)
	m.set_shader_parameter("disc_out", d_out)
	m.set_shader_parameter("reach", reach)
	m.set_shader_parameter("seed", float(seed % 97))
	m.set_shader_parameter("brightness", 2.2 * float(DISC_GLOW.get(type, 1.0)) * (1.0 if white else float(disc_feed(seed, type)[1])))
	if white:
		# White hole: matter streams OUT, blue-white, spinning the other way.
		m.set_shader_parameter("white", true)
		m.set_shader_parameter("hot", Vector3(0.9, 0.95, 1.0))
		m.set_shader_parameter("warm", Vector3(0.45, 0.6, 1.0))
		m.set_shader_parameter("spin", -0.35)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3.ONE * reach * mass
	mi.extra_cull_margin = reach * mass
	n.add_child(mi)
	if not white:
		# Rubble falling in (one MultiMesh, orbits in its shader): child of
		# the quad so it shares the disc's spin axis and size.
		mi.add_child(hole_debris(isco(chi) / reach, d_out / reach, reach * mass, seed))
	if not white:
		var hw := HoleWatch.make(kill, chi)
		hw.look = mi
		hw.mass0 = mass
		hw.reach = reach
		n.add_child(hw)
	if white:
		# Sound cues in step with the shader's two burst clocks (black_hole.gdshader outflow()).
		var sd := float(seed % 97)
		n.add_child(CueClock.make("sp_white_burst", kill * 3.0, [[1.0 / 7.0, sd * 0.13], [1.0 / 11.0, sd * 0.13 + 0.5]]))
	return n


const LIGHT_BEAM := preload("res://assets/shaders/light_beam.gdshader")
const JET := preload("res://assets/shaders/jet.gdshader")
const JET_LOBE := preload("res://assets/shaders/jet_lobe.gdshader")
const TIDAL := preload("res://assets/shaders/tidal_stream.gdshader")


## A companion star feeding (or being eaten by) the centre: aim its gas
## stream round into the partner's disc and, for a doomed one, stretch the
## star toward the hole as the tides take it apart. fp = its position from
## the centre; disc_r = the partner's disc edge.
static func update_companion(n: Node3D, f: Dictionary, fp: Vector3, now: float, disc_r: float, centre: Node3D = null) -> void:
	if fp.length() < 1.0:
		return
	var e1 := fp.normalized()   # hole -> star
	# Round 3 (G 13:15: what the hole drains must "allign with the disc"):
	# the stream winds in the disc's own sense and settles into its plane at
	# its outer rim, so read the live disc (a microquasar's precesses).
	var dn := Vector3.UP
	var bh := centre.get_node_or_null("BlackHole") if centre else null
	if bh and bh.get_child_count() > 0:
		var q := bh.get_child(0) as MeshInstance3D
		dn = q.basis.y.normalized()
		var mat := q.material_override as ShaderMaterial
		disc_r = float(mat.get_shader_parameter("disc_out")) * float(mat.get_shader_parameter("rs"))
	var e2 := dn.cross(e1)
	if e2.length() < 0.05:
		e2 = Vector3(-e1.z, 0.0, e1.x)
	e2 = e2.normalized()
	var stream := n.get_node_or_null("Stream") as MeshInstance3D
	if stream and stream.visible:
		var m := stream.material_override as ShaderMaterial
		m.set_shader_parameter("hole", -fp)
		m.set_shader_parameter("e2", e2)
		m.set_shader_parameter("disc_n", dn)
		# Doomed stars swing far round; a feeding one lands on the outer rim
		# (the hot spot where the stream hits the disc) and winds in.
		var doomed: bool = f.get("doomed", false)
		m.set_shader_parameter("r_end", maxf(disc_r * (0.75 if doomed else 0.92), float(f.radius)))
		m.set_shader_parameter("sweep", 3.6 if doomed else 1.9)
	if f.get("doomed", false) and n.get_child_count() > 0:
		# Tidal stretch: the star pulls into an egg pointing at the hole.
		var doom := clampf(now / maxf(float(f.get("t_end", 1.0)), 1.0), 0.0, 1.0)
		var k := 0.1 + 0.3 * doom
		var body := n.get_child(0) as Node3D
		var rot := Basis(Quaternion(Vector3.RIGHT, -e1))
		body.basis = rot * Basis.from_scale(Vector3(1.0 + k, 1.0 - k * 0.3, 1.0 - k * 0.3)) * rot.inverse()
## How far (radians) the far end of a microquasar jet lags behind its
## source: the jet is a corkscrew on the precession cone, as SS 433 is.
const JET_LAG := 0.9
static var _jm: ArrayMesh


static func _jet_mesh() -> ArrayMesh:
	if _jm == null:
		_jm = StarActivity.tube_mesh().duplicate()
		_jm.custom_aabb = AABB(Vector3(-60000, -60000, -60000), Vector3(120000, 120000, 120000))
	return _jm


## The precession frame of a microquasar (same as Phenomena.jet_dirs).
## The jets turn round the line between two gates (GalaxyGen._jet_lobes sets it).
static func _jet_frame(s: Dictionary) -> Array:
	var axis: Vector3 = s.get("jet_axis", Vector3(1, 0.2, 0).normalized())
	var side := axis.cross(Vector3.UP).normalized()
	var up := side.cross(axis).normalized()
	return [axis, side, up]


## Where jet k (0/1) points at distance x from the hole (x/R in 0..1 lags):
## the deadly core follows this corkscrew, not a straight line.
static func jet_dir_at(s: Dictionary, clock: float, frac: float, k := 0) -> Vector3:
	var f := _jet_frame(s)
	var a := TAU * clock / Phenomena.JET_PERIOD + float(s.id) - JET_LAG * frac
	var d: Vector3 = (f[0] * cos(Phenomena.JET_CONE) + (f[1] * cos(a) + f[2] * sin(a)) * sin(Phenomena.JET_CONE)).normalized()
	return d if k == 0 else -d


## Aim a microquasar's jets and tilt its disc square to them (call each frame).
static func set_jets(cn: Node3D, s: Dictionary, clock: float, R: float) -> void:
	var f := _jet_frame(s)
	var ph := TAU * clock / Phenomena.JET_PERIOD + float(s.id)
	for k in 2:
		for suf in ["", "s"]:
			var jet := cn.get_node_or_null("Jet%d%s" % [k, suf]) as MeshInstance3D
			if jet == null:
				continue
			var m := jet.material_override as ShaderMaterial
			m.set_shader_parameter("axis", f[0])
			m.set_shader_parameter("side", f[1])
			m.set_shader_parameter("upv", f[2])
			m.set_shader_parameter("cone", Phenomena.JET_CONE)
			m.set_shader_parameter("phase", ph)
			m.set_shader_parameter("lag", JET_LAG)
			m.set_shader_parameter("len", R)
	# Lobes ride the jets' far ends (same spot as Phenomena's lobe hazard);
	# the hotspot sits a lobe-radius further out, at the shock.
	for k in 2:
		var lobe := cn.get_node_or_null("Lobe%d" % k) as MeshInstance3D
		if lobe:
			var dk := jet_dir_at(s, clock, 0.92, k)
			lobe.position = dk * R * 0.92 + dk * Phenomena.JET_LOBE_R * 0.1
			(lobe.material_override as ShaderMaterial).set_shader_parameter("jet_dir", dk)
	# The inner disc sits square to the jets and wobbles with them.
	var bh := cn.get_node_or_null("BlackHole")
	if bh and bh.get_child_count() > 0:
		var q := bh.get_child(0) as MeshInstance3D
		var d := jet_dir_at(s, clock, 0.0)
		var sc := q.basis.get_scale().x
		q.basis = Basis(Quaternion(Vector3.UP, d)).scaled(Vector3.ONE * sc)


## A white hole's spray: thin streamers of matter shot straight out in
## every direction, pulses racing along them (nothing ever falls in).
static func ejecta(kill: float, heat: float, seed := 0) -> Node3D:
	var root := Node3D.new()
	root.name = "Ejecta"
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 31 + 5
	for i in 22:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var side := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
		var mi := MeshInstance3D.new()
		mi.mesh = _jet_mesh()
		var m := ShaderMaterial.new()
		m.shader = JET
		m.set_shader_parameter("axis", d)
		m.set_shader_parameter("side", side)
		m.set_shader_parameter("upv", d.cross(side))
		m.set_shader_parameter("cone", 0.0)
		m.set_shader_parameter("lag", 0.0)
		m.set_shader_parameter("len", rng.randf_range(0.8, 2.2) * heat)
		m.set_shader_parameter("radius", rng.randf_range(10.0, 26.0))
		m.set_shader_parameter("strength", rng.randf_range(0.5, 1.1))
		var c := Color(0.75, 0.8, 1.0).lerp(Color(0.8, 0.6, 1.0), rng.randf())
		m.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
		m.set_shader_parameter("seed", rng.randf() * 50.0)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	return root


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


## The pulsar's two sweeping beams along +X and -X (the galaxy spins the node): the
## fan it strips (Phenomena.pulsar_half, matching the rule) and a
## faint leading sheet warn_angle ahead.
static func pulsar_beams(length: float, warn_angle: float) -> Node3D:
	var root := Node3D.new()
	# The deadly strip: bright core = the hit strip, plus a faint halo.
	for pole in 2:
		var arm := Node3D.new()
		arm.rotation.y = PI * pole
		root.add_child(arm)
		for k in [[1.0, 0.0, 0.85], [1.9, 0.0, 0.1]]:
			arm.add_child(_pulsar_tube(length, k[0], k[1], k[2], Color("e8f0ff")))
		# The faint leading glow that warns before the beam arrives.
		var warn := Node3D.new()
		warn.rotation.y = -warn_angle
		warn.add_child(_pulsar_tube(length, 1.0, 0.0, 0.07, Color("cfe0ff")))
		arm.add_child(warn)
	return root


const PULSAR_BEAM := preload("res://assets/shaders/pulsar_beam.gdshader")


static func _pulsar_tube(length: float, grow: float, spread: float, strength: float, col: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _jet_mesh()
	var m := ShaderMaterial.new()
	m.shader = PULSAR_BEAM
	m.set_shader_parameter("len", length)
	m.set_shader_parameter("w", Phenomena.PULSAR_LEAST.x)
	m.set_shader_parameter("h", Phenomena.PULSAR_LEAST.y)
	m.set_shader_parameter("top", Phenomena.PULSAR_TOP)
	m.set_shader_parameter("share", Vector2(Phenomena.PULSAR_WIDE, Phenomena.PULSAR_HIGH))
	m.set_shader_parameter("grow", grow)
	m.set_shader_parameter("spread", spread)
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
	m.set_shader_parameter("seed", randf() * 30.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


const STAR_SURFACE := preload("res://assets/shaders/star_surface.gdshader")
const STAR_GLOW := preload("res://assets/shaders/star_glow.gdshader")
static var _glow_quad: QuadMesh


## A blazing star (art): boiling surface, soft glow with streamers (no rim),
## and a faint shimmering heat band whose edge can still be judged.
## Giants: a few huge boiling convection cells and big slow loops.
const GIANTS := ["red_giant", "carbon_star", "lbv", "cepheid", "blue_giant", "wolf_rayet"]


## The two stars of a pair are never quite the same colour; the smaller one of
## two colliding winds is clearly the bluer (it tells you which end you are at).
static func _pair_colour(s: Dictionary, col: Color, k: int) -> Color:
	if s.type == "colliding_wind":
		return Color(0.62, 0.74, 1.0) if k == WindPair.SMALL else Color(0.9, 0.86, 1.0)
	return col.lerp(Color.WHITE, 0.15 * k)


static func _star_body(st: Dictionary, col: Color, ty := "", seed := 0, sys := {}, star_index := 0) -> Node3D:
	var n := Node3D.new()
	var r := float(st.r)
	var body := MeshInstance3D.new()
	body.mesh = _fine_sphere()
	if ty == "strange":
		return _strange_star(n, body, st, col, seed, sys, star_index)
	var m := ShaderMaterial.new()
	m.shader = STAR_SURFACE
	m.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
	# Cooler (redder) stars are spottier; hot ones burn brighter.
	var warmth := clampf(col.r - col.b, 0.0, 1.0)
	m.set_shader_parameter("spots", 0.25 + 0.6 * warmth)
	# Lower than before (space-scale: a white wall of star washed ships and
	# markers out); the lanes carry the contrast.
	m.set_shader_parameter("brightness", 1.0 + 0.2 * (1.0 - warmth))
	m.set_shader_parameter("seed", fmod(r * 0.013, 17.0))
	var giant := ty in GIANTS
	var cool := warmth > 0.45
	if giant:
		m.set_shader_parameter("cell_scale", 11.0 if cool else 22.0)
		m.set_shader_parameter("churn", 1.6)
		m.set_shader_parameter("boil", 1.6 if cool else 1.2)
		if cool:
			# Keep a cool giant's deep colour: less HDR, less wash to white.
			m.set_shader_parameter("brightness", 1.0)
			m.set_shader_parameter("tint", Vector3(col.r, col.g * 0.78, col.b * 0.6))
	m.set_shader_parameter("flares", 0.7 if cool else 0.45)
	var wolf := ty in ["colliding_wind", "wolf_rayet"]   # both kinds show Wolf-Rayet stars
	if wolf:
		# The hottest stars in the game: on the ordinary ramp they burnt out to
		# white with orange lanes, like flaking paint. Cold ramp under white,
		# with a burning rim and a glaring middle (vision: never a matt ball).
		m.set_shader_parameter("hot", 1.0)
		m.set_shader_parameter("blaze", 1.0)
		m.set_shader_parameter("brightness", 0.85)
		m.set_shader_parameter("cell_scale", 24.0)
		m.set_shader_parameter("churn", 1.6)
		m.set_shader_parameter("boil", 0.9)
	if ty == "blue_giant":
		# Vision: a blue giant is blue-white at every distance (up close too),
		# never the red giant's orange fire with a violet halo.
		m.set_shader_parameter("hot", 1.0)
		# Not a white wall: held under the red giant's disc lightness so the
		# blue reads and team hulls with dark edges hold on it.
		m.set_shader_parameter("brightness", 0.82)
	body.material_override = m
	body.scale = Vector3.ONE * r
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(body)
	n.set_meta("star_r", r)   # a strange seed closes crystal over it (StarTurn)
	n.set_meta("star_body", body)
	# Space bends a little round a star (stars behind it slide off its limb).
	n.add_child(lens_warp(r, r * 3.2, r * 0.4))   # slight: shots there fly straight (vision rule)
	# Weather: prominence loops that hang, drain and erupt (deep red plasma,
	# hotter stars a paler orange).
	# Hot stars stay salmon-red, never white: a loop is a hazard and must read
	# apart from the pale disc behind it (v0.15 look pass).
	var plasma := Color(1.0, 0.3, 0.1).lerp(col, 0.25) if cool else Color(1.0, 0.4, 0.24).lerp(col, 0.2)
	# The loops are gameplay (Phenomena.prominences burns ships in them), so
	# only stars of a system get them, drawn from exactly that list.
	if not sys.is_empty():
		var act := StarActivity.make_for(sys, star_index, plasma)
		act.scale = Vector3.ONE * r
		n.add_child(act)
	# Glow: reaches past the corona (the kill zone reads as blinding light).
	var halo := glow(r, maxf(float(st.kill), r) * (3.2 if wolf else 2.6), Color(0.72, 0.85, 1.0) if wolf else col, 1.0 if wolf else 0.7)
	# Up at the heat band the halo would lay a flat white veil over the
	# whole surface (vision): it fades as you close in, the surface stays.
	(halo.material_override as ShaderMaterial).set_shader_parameter("near_fade", r * 2.4)
	(halo.material_override as ShaderMaterial).set_shader_parameter("solid", true)
	n.add_child(halo)
	# Clouds between you and a far star dim its disc but not its halo, which
	# left a dull ball in a bright ring: the star shines through them.
	var shine := glow(r, r * 1.3, Color(0.8, 0.91, 1.0) if wolf else col, 1.0)
	shine.name = "Face"
	(shine.material_override as ShaderMaterial).set_shader_parameter("face", 0.6)
	shine.material_override.render_priority = 1   # after the clouds, or they swallow it
	shine.add_to_group("star_faces")
	n.add_child(shine)
	# Scale cues (vision rule 1): drifting rubble round the star, from
	# ship-sized to hill-sized. Seen against the disc they slide past with
	# parallax as you move, so the star reads as huge and far, not a
	# lamp next to the ship.
	if r > 4000.0 and not sys.is_empty():   # system stars only, not small companions
		n.add_child(scale_specks(r, seed_of(r)))
		n.add_child(star_traffic(r, seed_of(r)))
	if float(st.heat) > float(st.kill):
		# The heat band: a faint camera-facing warmth out to its edge. Never a
		# sphere mesh: seen from outside its silhouette reads as a big flat
		# disc (QA r6).
		var hb := glow(r, float(st.heat) * 1.15, col if ty == "blue_giant" or wolf else col.lerp(Color(1.0, 0.6, 0.3), 0.5), 0.16)
		hb.name = "HeatHaze"
		(hb.material_override as ShaderMaterial).set_shader_parameter("rays", 0.3)
		(hb.material_override as ShaderMaterial).set_shader_parameter("solid", true)
		n.add_child(hb)
	return n


## Glittering grains of strange matter filling radius r: they wink as they
## tumble, drift and swirl slowly round the swarm's centre.
static func strangelet_swarm(r: float, seed := 0) -> Node3D:
	var p := CPUParticles3D.new()
	p.name = "Strangelets"
	p.amount = 650
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.randomness = 1.0
	p.local_coords = true
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = r * 0.85
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = r * 0.004
	p.initial_velocity_max = r * 0.012
	p.tangential_accel_min = r * 0.002
	p.tangential_accel_max = r * 0.006
	p.scale_amount_min = r * 0.01
	p.scale_amount_max = r * 0.03
	p.seed = seed
	p.use_fixed_seed = true
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.disable_fog = true
	m.no_depth_test = false
	m.albedo_texture = _spark_tex()
	p.material_override = m
	# Wink: dark -> sharp flash -> dark, a few times in a life.
	var gr := Gradient.new()
	gr.offsets = PackedFloat32Array([0.0, 0.2, 0.26, 0.32, 0.6, 0.66, 0.72, 1.0])
	gr.colors = PackedColorArray([Color(0, 0, 0), Color(0.25, 0.2, 0.35), Color(1.0, 0.92, 1.0), Color(0.2, 0.16, 0.3),
		Color(0.25, 0.2, 0.35), Color(0.85, 0.95, 1.0), Color(0.2, 0.18, 0.3), Color(0, 0, 0)])
	p.color_ramp = gr
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3.ONE * -r * 1.2, Vector3.ONE * r * 2.4)
	return p


static var _spark: ImageTexture
## A four-point glint (a hard core with thin spikes), white on black.
static func _spark_tex() -> ImageTexture:
	if _spark:
		return _spark
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (x + 0.5) / n * 2.0 - 1.0
			var v := (y + 0.5) / n * 2.0 - 1.0
			var d := sqrt(u * u + v * v)
			var core := exp(-d * d / 0.012)
			var spikes := exp(-absf(u) * 40.0) * exp(-absf(v) * 3.0) + exp(-absf(v) * 40.0) * exp(-absf(u) * 3.0)
			var a := clampf(core + spikes * 0.6, 0.0, 1.0) * clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(a, a, a, a))
	_spark = ImageTexture.create_from_image(img)
	return _spark


const STRANGE_SURFACE := preload("res://assets/shaders/strange_surface.gdshader")


## A strange quark star: a blazing crystal, not a ball of gas (no corona
## rays, no boiling, a hard limb); a tight cold-white glow; the space round
## it bends like round any star.
static func _strange_star(n: Node3D, body: MeshInstance3D, st: Dictionary, col: Color, seed: int, sys: Dictionary, star_index: int) -> Node3D:
	var r := float(st.r)
	var m := ShaderMaterial.new()
	m.shader = STRANGE_SURFACE
	m.set_shader_parameter("tint", Vector3(0.92, 0.88, 1.0))
	m.set_shader_parameter("seed", float(seed % 37))
	body.material_override = m
	body.scale = Vector3.ONE * r
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(body)
	n.add_child(lens_warp(r, r * 3.2, r * 0.4))
	if not sys.is_empty():
		var act := StarActivity.make_for(sys, star_index, Color(0.85, 0.75, 1.0))
		act.scale = Vector3.ONE * r
		n.add_child(act)
	var g := glow(r, maxf(float(st.kill), r) * 1.4, Color(0.9, 0.88, 1.0), 0.22)
	(g.material_override as ShaderMaterial).set_shader_parameter("rays", 0.0)
	n.add_child(g)
	if float(st.heat) > float(st.kill):
		var hb := glow(r, float(st.heat) * 1.15, Color(0.8, 0.75, 1.0), 0.12)
		hb.name = "HeatHaze"
		(hb.material_override as ShaderMaterial).set_shader_parameter("rays", 0.0)
		n.add_child(hb)
	return n


const LENS := preload("res://assets/shaders/lens_warp.gdshader")
static var _speck_mesh: Mesh
static var _speck_mat: ShaderMaterial
static var _hauler_mesh: ArrayMesh
const SPACE_LUMP := preload("res://assets/shaders/space_lump.gdshader")


const HOLE_DEBRIS := preload("res://assets/shaders/hole_debris.gdshader")


## Lumps 10-90 m spiralling from the disc edge (r_out) to its inner edge
## (r_in), in the hole quad's local units (unit = `metres` m).
static func hole_debris(r_in: float, r_out: float, metres: float, seed := 0) -> MultiMeshInstance3D:
	_lump_mesh()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed + 77
	var count := 70 if Quality.low() else 170
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _speck_mesh
	mm.instance_count = count
	for i in count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)   # the shader places it
		var size := lerpf(10.0, 90.0, pow(rng.randf(), 2.5)) / metres
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randfn() * 0.025, size))
	mm.custom_aabb = AABB(Vector3.ONE * -r_out * 1.1, Vector3.ONE * r_out * 2.2)
	var m := ShaderMaterial.new()
	m.shader = HOLE_DEBRIS
	m.set_shader_parameter("r_in", r_in)
	m.set_shader_parameter("r_out", r_out)
	m.set_shader_parameter("spin_k", 1.1)
	m.set_shader_parameter("rate", 1.0 / 240.0)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Debris"
	mmi.multimesh = mm
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


static func seed_of(r: float) -> int:
	return int(fmod(r * 7.31, 100000.0))


## Rubble drifting round a body of radius r (scale cue): dark lumps 6-70 m
## in a shell from just off the surface to 2.6 r, densest near the heat band.
## One MultiMesh, one draw call; unshaded so they read as silhouettes on the
## disc and vanish into black space.
static func _lump_mesh() -> void:
	if _speck_mesh == null:
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 1.6
		sm.radial_segments = 7
		sm.rings = 4
		_speck_mesh = sm
		_speck_mat = ShaderMaterial.new()
		_speck_mat.shader = SPACE_LUMP


## A few haulers on slow orbits round a star, 80-160 m long: recognisable
## ship silhouettes against the disc, so its size reads (vision v2).
## Visual only, between 1.25 and 2.2 r, engines glowing at the back.
static func star_traffic(r: float, seed := 0) -> MultiMeshInstance3D:
	_lump_mesh()
	if _hauler_mesh == null:
		_hauler_mesh = _make_hauler()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed + 5
	var count := 7
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.use_colors = false
	mm.mesh = _hauler_mesh
	mm.instance_count = count
	for i in count:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		var rr := r * rng.randf_range(1.25, 2.2)
		mm.set_instance_custom_data(i, Color(rr, rng.randf(), rng.randfn() * r * 0.15, rng.randf_range(80.0, 160.0)))
	mm.custom_aabb = AABB(Vector3.ONE * -r * 2.5, Vector3.ONE * r * 5.0)
	var m := ShaderMaterial.new()
	m.shader = SPACE_LUMP
	m.set_shader_parameter("mode", 1)
	m.set_shader_parameter("orbit_w", 220.0 / (r * 1.6))   # ~220 m/s along the path
	var mi := MultiMeshInstance3D.new()
	mi.name = "StarTraffic"
	mi.multimesh = mm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Hauler silhouette, 1 unit long (nose -Z): spine, cargo pods, bridge,
## engine block; vertex colour alpha 1 = engine glow.
static func _make_hauler() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hull := Color(0.06, 0.055, 0.05, 0.0)
	var boxes := [
		[Vector3(0, 0, 0), Vector3(0.07, 0.06, 0.9), hull],          # spine
		[Vector3(0, 0.02, -0.46), Vector3(0.12, 0.1, 0.1), hull],    # bridge
		[Vector3(0, 0, 0.44), Vector3(0.16, 0.12, 0.12), hull],      # engine block
		[Vector3(0, 0, 0.505), Vector3(0.12, 0.08, 0.01), Color(1, 1, 1, 1.0)],   # engine glow
	]
	for k in 5:
		var z := -0.3 + k * 0.15
		boxes.append([Vector3(0.09, 0, z), Vector3(0.1, 0.1, 0.12), hull])
		boxes.append([Vector3(-0.09, 0, z), Vector3(0.1, 0.1, 0.12), hull])
	for b in boxes:
		var bm := BoxMesh.new()
		bm.size = b[1]
		var arr := bm.get_mesh_arrays()
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		for i in ix:
			st.set_color(b[2])
			st.set_normal(ns[i])
			st.add_vertex(vs[i] + b[0])
	return st.commit()


static func scale_specks(r: float, seed := 0) -> MultiMeshInstance3D:
	_lump_mesh()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var count := 110 if Quality.low() else 240
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _speck_mesh
	mm.instance_count = count
	for i in count:
		# Tumble: axis + speed (rad/s), so a near rock visibly turns.
		mm.set_instance_custom_data(i, Color(rng.randfn(), rng.randfn(), rng.randfn(), rng.randf_range(0.05, 0.4)))
		var dir := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var dist := r * (1.08 + 1.5 * pow(rng.randf(), 1.8))
		var size := lerpf(14.0, 110.0, pow(rng.randf(), 2.2))
		var b := Basis(Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized(), rng.randf() * TAU)
		b = b.scaled(Vector3(size * rng.randf_range(0.6, 1.4), size * rng.randf_range(0.5, 1.0), size))
		mm.set_instance_transform(i, Transform3D(b, dir * dist))
	var mi := MultiMeshInstance3D.new()
	mi.name = "ScaleSpecks"
	mi.multimesh = mm
	mi.material_override = _speck_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Space bending round a massive body of radius r: background stars and
## anything behind slide outward near its edge (weak lensing, art).
static func lens_warp(r: float, reach: float, einstein: float) -> MeshInstance3D:
	if _glow_quad == null:
		_glow_quad = QuadMesh.new()
		_glow_quad.size = Vector2(2, 2)
	var mi := MeshInstance3D.new()
	mi.name = "LensWarp"
	mi.mesh = _glow_quad
	var m := ShaderMaterial.new()
	m.shader = LENS
	m.set_shader_parameter("einstein", einstein / reach)
	m.set_shader_parameter("body", r / reach)
	m.render_priority = -1   # under the glows, which draw on top unbent
	mi.material_override = m
	mi.scale = Vector3.ONE * reach
	mi.extra_cull_margin = reach
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = not Quality.low()   # perf: a screen copy every frame; Low skips the bend
	return mi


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


const DYSON := preload("res://assets/shaders/dyson_panel.gdshader")
static var _beam_mat: StandardMaterial3D


## One plate of a dead Dyson swarm: a huge collector sheet facing the star
## (its normal is local +X, the galaxy yaws it so +X points outward) on a
## lattice of truss beams behind, torn and scorched.
static func dyson_plate(size: float, seed: int, live := false) -> Node3D:
	var root := Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var w := size
	var h := size * 0.8
	# Slightly bowed toward the star: three panels at small angles.
	for k in 3:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(w / 3.0 * 1.02, h)
		mi.mesh = q
		var m := ShaderMaterial.new()
		m.shader = DYSON
		m.set_shader_parameter("seed", float(seed % 97) + k * 13.0)
		m.set_shader_parameter("cells", 9.0)
		m.set_shader_parameter("tear", 0.12 if live else (0.5 if k != 1 else 0.25))
		if live:
			m.set_shader_parameter("live", 1.0)
			m.set_shader_parameter("cells", 16.0)
		mi.material_override = m
		var a := (k - 1) * 0.18
		mi.rotation = Vector3(0, PI * 0.5 + a, 0)   # quad faces +Z; turn to face +X
		mi.position = Vector3(absf(k - 1) * w * 0.03, 0, (k - 1) * w / 3.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	# Truss behind the sheet: ribs and spars, some snapped off short.
	if _beam_mat == null:
		_beam_mat = StandardMaterial3D.new()
		_beam_mat.albedo_color = Color(0.3, 0.29, 0.27)
		_beam_mat.metallic = 0.8
		_beam_mat.roughness = 0.6
	var depth := size * 0.12
	var beams: Array[Transform3D] = []
	for k in 7:
		var z := lerpf(-w * 0.45, w * 0.45, k / 6.0)
		var len := h * rng.randf_range(0.55, 1.0)
		beams.append(Transform3D(Basis.from_scale(Vector3(size * 0.018, len, size * 0.018)), Vector3(depth, rng.randf_range(-0.1, 0.1) * h, z)))
	for k in 4:
		var y := lerpf(-h * 0.4, h * 0.4, k / 3.0)
		beams.append(Transform3D(Basis.from_scale(Vector3(size * 0.015, size * 0.015, w * rng.randf_range(0.6, 0.95))), Vector3(depth * 0.6, y, rng.randf_range(-0.1, 0.1) * w)))
	# Struts tying the lattice to the sheet.
	for k in 6:
		beams.append(Transform3D(Basis.from_scale(Vector3(depth * 1.1, size * 0.01, size * 0.01)), Vector3(depth * 0.5, rng.randf_range(-0.35, 0.35) * h, rng.randf_range(-0.4, 0.4) * w)))
	var truss := MultiMesh.new()   # one piece: 17 a plate, and a swarm has 17 plates
	truss.transform_format = MultiMesh.TRANSFORM_3D
	truss.mesh = BoxMesh.new()
	truss.instance_count = beams.size()
	for k in beams.size():
		truss.set_instance_transform(k, beams[k])
	var tn := MultiMeshInstance3D.new()
	tn.multimesh = truss
	tn.material_override = _beam_mat
	root.add_child(tn)
	return root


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
	for mesh in buckets.keys():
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


## A cloud drawn as CloudShape's lobes (the same ones the game tests), so it
## is ragged and lobed, never a perfect ball (G v0.15). Wisps are thinner.
static var _cloud_noise: ImageTexture3D
## The shared tiling noise volume for cloud_volume (32^3, 4 random channels).
static func cloud_noise() -> ImageTexture3D:
	if _cloud_noise == null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7741
		var imgs: Array[Image] = []
		for z in 32:
			var b := PackedByteArray()
			b.resize(32 * 32 * 4)
			for i in b.size():
				b[i] = rng.randi() & 255
			imgs.append(Image.create_from_data(32, 32, false, Image.FORMAT_RGBA8, b))
		_cloud_noise = ImageTexture3D.new()
		_cloud_noise.create(Image.FORMAT_RGBA8, 32, 32, 32, false, imgs)
	return _cloud_noise


static var force_shells := false   # dev bench: the old shell clouds
static var _rim_mat: ShaderMaterial
## Dev aid (vision: is the edge honest?): the effect boundary of a cloud, each
## lobe at CloudShape.SOFT, drawn as bright rims over everything.
static func debug_effect_rims(f: Dictionary) -> Node3D:
	if _rim_mat == null:
		var sh := Shader.new()
		sh.code = "shader_type spatial;\nrender_mode unshaded, depth_test_disabled, depth_draw_never, cull_back, blend_mix, fog_disabled;\nvoid fragment() { float e = 1.0 - abs(dot(NORMAL, VIEW)); ALBEDO = vec3(1.0, 0.15, 1.0); ALPHA = smoothstep(0.9, 0.985, e); }\n"
		_rim_mat = ShaderMaterial.new()
		_rim_mat.shader = sh
		_rim_mat.render_priority = 100
	var n := Node3D.new()
	n.name = "EffectRims"
	for l in CloudShape.lobes(f):
		var mi := MeshInstance3D.new()
		mi.mesh = _sphere_mesh()
		mi.material_override = _rim_mat
		mi.transform = Transform3D((l.b as Basis) * CloudShape.SOFT, l.c)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(mi)
	return n


static func cloud(f: Dictionary, tint: Color, density: float, opts := {}) -> Node3D:
	var root := Node3D.new()
	root.name = "Cloud"
	var k := 0
	var lobes: Array = CloudShape.lobes(f)
	if Quality.low() and (force_shells or opts.has("cells") or opts.has("rings")):
		# Graphics Low: main body + the two largest lobes (fill cost inside
		# a cloud); the game still tests every lobe (art 2026-12-16).
		var side := lobes.slice(1).filter(func(l): return not l.wisp)
		side.sort_custom(func(x, y): return absf((x.b as Basis).determinant()) > absf((y.b as Basis).determinant()))
		lobes = [lobes[0]] + side.slice(0, 2)
	if force_shells or opts.has("cells") or opts.has("rings"):
		# Strange matter / radiation keep their shell looks (cells, rings).
		for l in lobes:
			var o := opts.duplicate()
			o["seed"] = float(opts.get("seed", 0.0)) + k * 3.7
			o["fill"] = 1.0
			var vi := volume(1.0, tint, density * (0.55 if l.wisp else 1.0), o)
			vi.transform = Transform3D(l.b, l.c)
			root.add_child(vi)
			k += 1
		return root
	# One form per cloud (vision r2: each cloud its own overall form). ONE
	# march per cloud through its bounding sphere, all lobes tested inside
	# the shader (vision r3: cost).
	var r: float = maxf(float(f.radius), 1.0)
	var size := r * 1.03   # the sphere it is drawn in; the billows lie in it where the game counts them
	var form := float(absi(CloudShape._seed(f)) % 4)
	var lcs := PackedVector3Array()
	var ixs := PackedVector3Array()
	var iys := PackedVector3Array()
	var izs := PackedVector3Array()
	var lws := PackedFloat32Array()
	for l in lobes.slice(0, 12):
		var inv: Basis = l.inv
		lcs.append((l.c as Vector3) / size)
		ixs.append(inv.x * size)
		iys.append(inv.y * size)
		izs.append(inv.z * size)
		lws.append(1.0 if l.wisp else 0.0)
	while lcs.size() < 12:
		lcs.append(Vector3.ZERO)
		ixs.append(Vector3.ZERO)
		iys.append(Vector3.ZERO)
		izs.append(Vector3.ZERO)
		lws.append(0.0)
	var mi := MeshInstance3D.new()
	mi.name = "CloudVolume"
	mi.mesh = _sphere_mesh()
	var m := ShaderMaterial.new()
	m.shader = CLOUD_VOLUME
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("density", density * 1.8)
	m.set_shader_parameter("seed", float(opts.get("seed", 0.0)))
	m.set_shader_parameter("speed", float(opts.get("speed", 0.004)) * 0.3)
	m.set_shader_parameter("flicker", float(opts.get("flicker", 0.0)))
	m.set_shader_parameter("lit", float(opts.get("lit", 0.0)))
	m.set_shader_parameter("dull", float(opts.get("dull", 0.0)))
	m.set_shader_parameter("rim_lit", float(opts.get("rim", 0.0)))
	m.set_shader_parameter("shell", 1.0 if f.get("shell", false) and str(f.kind) == "nebula_emission" else 0.0)
	m.set_shader_parameter("wind", float(opts.get("wind", 0.0)))
	m.set_shader_parameter("shed", float(opts.get("shed", 0.0)))
	# The star sits at the system root: in cloud space (sphere of radius r*1.03).
	m.set_shader_parameter("star_obj", -(f.pos as Vector3) / (float(f.radius) * 1.03))
	m.set_shader_parameter("form", float(opts.get("form", form)))
	m.set_shader_parameter("crisp", float(opts.get("crisp", 0.0)))
	m.set_shader_parameter("noise_tex", cloud_noise())
	m.set_shader_parameter("steps", Quality.cloud_steps())
	m.set_shader_parameter("max_steps", Quality.cloud_max_steps())
	m.set_shader_parameter("lobe_n", mini(lobes.size(), 12))
	if opts.get("lean", false):   # its lumps fill the view: on Low they are drawn more simply (every billow, though: each is outline)
		var lean := func():
			m.set_shader_parameter("lean", int(Quality.low()))
		lean.call()
		mi.set_meta("grade", lean)
	m.set_shader_parameter("lc", lcs)
	m.set_shader_parameter("ix", ixs)
	m.set_shader_parameter("iy", iys)
	m.set_shader_parameter("iz", izs)
	m.set_shader_parameter("lw", lws)
	mi.material_override = m
	mi.scale = Vector3.ONE * size
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group("cloud_volumes")
	CloudHalf.watch(Engine.get_main_loop() as SceneTree)
	# Main view only: target cards and other small views skip the march (cost).
	mi.layers = Clarity.LAYER_FAR
	root.add_child(mi)
	return root


## A feature's look (nebulae, storms, comets...). Moving ones are moved by
## the galaxy from the clock (meta "feature").
static func feature(f: Dictionary, sys_id: int) -> Node3D:
	var n := Node3D.new()
	n.position = f.pos
	if f.has("arm"):
		return n   # drawn with its stars (build_star)
	var seed := float(hash([sys_id, int(f.pos.x), int(f.pos.z)]) % 1000) * 0.1
	match f.kind:
		"nebula_emission":
			# Lit from within, rose-salmon (hydrogen glow): brighter than any dust and
			# its own hue; for deutan/protan eyes it reads light warm, apart from
			# dust's dark dull brown and ion blue by lightness too (vision r5).
			n.add_child(cloud(f, Color(0.78, 0.42, 0.4), 0.32, {"seed": seed, "noise_scale": 2.5, "crisp": 1.0, "lit": 1.0}))
			var nf := NebulaFog.make(f, 600.0, Color(0.5, 0.28, 0.27))
			if f.get("shell", false):
				nf.tint2 = Color(0.2, 0.3, 0.29, 1.0)   # planetary nebula shell: teal toward the core
			n.add_child(nf)
			n.add_child(label(REGION_NAME["nebula_emission"] + " · nobody sees past %d m" % roundi(Phenomena.EMISSION_SIGHT), Vector3(0, f.radius * 0.3, 0), Color(0.95, 0.75, 0.72)))
		"nebula_dark":
			n.add_child(cloud(f, Color(0.03, 0.03, 0.04), 0.7, {"seed": seed, "noise_scale": 2.0, "rim": 1.0}))
			n.add_child(NebulaFog.make(f, 300.0, Color(0.015, 0.015, 0.02)))
			n.add_child(label(REGION_NAME["nebula_dark"] + " · nobody sees past %d m" % roundi(Phenomena.DARK_SIGHT), Vector3(0, f.radius * 0.3, 0), Color(0.7, 0.7, 0.75)))
		"nebula_ion":
			var ion := cloud(f, Color(0.35, 0.45, 0.7), 0.3, {"seed": seed, "noise_scale": 3.0, "flicker": 0.4, "crisp": 1.0})
			n.add_child(ion)
			# Inside an ion region the gas steps back (bright from outside, restrained
			# inside): shots, hits and target marks stay clearest (vision, regions).
			_inside_look(ion, 0.26, 0.55)
			n.add_child(NebulaFog.make_cap(f, Color(0.2, 0.3, 0.6), 0.62))
			n.add_child(label(REGION_NAME["nebula_ion"] + " · shields recharge slower", Vector3(0, f.radius * 0.3, 0), Color(0.75, 0.85, 1.0)))
		"dust" when f.get("shell", false) and not f.get("shed", false):
			# Wolf-Rayet wind shell (only WR systems have dust shells): hot amber
			# gas lit by the star's glare, combed into streaks blown outward and
			# drifting out. Lighter than any dust (reads in grey), not rose (the
			# nursery), not teal (planetary shell), never brown (dust).
			var wc := cloud(f, Color(0.86, 0.6, 0.34), 0.34, {"seed": seed, "noise_scale": 5.0, "speed": 0.01, "lit": 0.55, "crisp": 0.6, "wind": 1.0})
			n.add_child(wc)
			_inside_look(wc, 0.3, 0.6)
			# Thick wind gas: a sight wall like the glowing nebula (Phenomena.WIND_SIGHT,
			# vision: also what keeps it cheap: clouds behind the wall are skipped).
			var wf := NebulaFog.make(f, Phenomena.WIND_SIGHT, Color(0.42, 0.3, 0.17))
			wf.murk = 0.27
			wf.wind = true
			n.add_child(wf)
			n.add_child(label(WIND_LINE, Vector3(0, f.radius * 0.3, 0), Color(0.95, 0.8, 0.6)))
		"jet_lobe":
			# What a microquasar's jets have blown up: hot violet gas in torn
			# streaks, the jets' own colour.
			var jl := cloud(f, Color(0.52, 0.4, 0.95), 0.3, {"seed": seed, "noise_scale": 3.2, "crisp": 1.0, "lit": 0.4, "flicker": 0.2})
			n.add_child(jl)
			_inside_look(jl, 0.28, 0.55)
			n.add_child(NebulaFog.make_cap(f, Color(0.27, 0.2, 0.52), 0.62))
			n.add_child(label(JET_LOBE_LINE, Vector3(0, f.radius * 0.3, 0), Color(0.82, 0.78, 1.0)))
		"boson_cloud":
			# A lump of the boson star's field: hardly matter at all, a pale green
			# shimmer with nothing sharp in it.
			var bc := cloud(f, Color(0.42, 0.78, 0.66), 0.2, {"seed": seed, "noise_scale": 2.2, "speed": 0.02, "lit": 0.3, "flicker": 0.15, "lean": true})
			n.add_child(bc)
			_inside_look(bc, 0.25, 0.45)
			n.add_child(label(BOSON_CLOUD_LINE, Vector3(0, f.radius * 0.3, 0), Color(0.75, 0.98, 0.88)))
			n.add_child(HaloFade.make(f, bc))
		"soot" when f.get("shed", false):
			# A red giant's shed shell outside the homes: soot by its rule, rust
			# red by its look (the giant lights it from inside).
			n.add_child(cloud(f, Color(0.42, 0.17, 0.11), 0.42, {"seed": seed, "noise_scale": 4.0, "speed": 0.006, "dull": 1.0, "shed": 1.0}))
			n.add_child(NebulaFog.make(f, Phenomena.SOOT_SIGHT, Color(0.22, 0.09, 0.065)))
			n.add_child(label(SOOT_LINE, Vector3(0, f.radius * 0.3, 0), Color(0.95, 0.7, 0.62)))
		"dust" when f.get("shed", false):
			# Red giant shed shell (vision 20 Dec): the giant's cast-off outer
			# layers. Sooty rust (not Wolf-Rayet amber, not plain brown dust),
			# nested thin layers round the star, lit warm on the star side.
			# Same physics as dust (grit), same label.
			n.add_child(cloud(f, Color(0.5, 0.25, 0.17), 0.32, {"seed": seed, "noise_scale": 4.0, "speed": 0.006, "dull": 1.0, "shed": 1.0}))
			n.add_child(NebulaFog.make_cap(f, Color(0.36, 0.2, 0.15), 0.62))
			n.add_child(label(REGION_NAME["dust"] + " · slows you, grit hurts", Vector3(0, f.radius * 0.3, 0), Color(0.8, 0.72, 0.6)))
		"dust":
			# Dull matter: dark brown, unlit (never confused with a glowing nebula).
			n.add_child(cloud(f, Color(0.38, 0.32, 0.26), 0.3, {"seed": seed, "noise_scale": 6.0, "speed": 0.01, "dull": 1.0}))
			# Inside: a tan cast + darker grit sheets (regions are felt, vision r2).
			n.add_child(NebulaFog.make_cap(f, Color(0.36, 0.28, 0.19), 0.62))
			n.add_child(label(REGION_NAME["dust"] + " · slows you, grit hurts", Vector3(0, f.radius * 0.3, 0), Color(0.8, 0.72, 0.6)))
		"soot" when f.get("echo", false):
			# A cepheid's old shells: grey-brown soot; the ring of light runs
			# out through them (LightEcho.shade).
			n.add_child(cloud(f, Color(0.2, 0.15, 0.12), 0.62, {"seed": seed, "noise_scale": 3.0, "speed": 0.004, "lit": 0.2, "shed": 0.7}))
			n.set_meta("echo_cloud", float(f.radius))
			n.add_child(NebulaFog.make(f, Phenomena.SOOT_SIGHT, Color(0.12, 0.085, 0.065)))
			n.add_child(label(ECHO_LINE, Vector3(0, f.radius * 0.3, 0), Color(0.95, 0.8, 0.68)))
		"soot":
			# A carbon star's soot (vision 24 Dec: never drawn as dust): big soft
			# rolls of near-black smoke, lit a deep ember red on the star side.
			n.add_child(cloud(f, Color(0.13, 0.05, 0.04), 0.7, {"seed": seed, "noise_scale": 2.6, "speed": 0.004, "lit": 0.25}))
			var sf := NebulaFog.make(f, Phenomena.SOOT_SIGHT, Color(0.1, 0.04, 0.035))
			n.add_child(sf)
			n.add_child(label(SOOT_LINE, Vector3(0, f.radius * 0.3, 0), Color(0.95, 0.7, 0.62)))
		"ion_storm":
			n.add_child(cloud(f, Color(0.2, 0.22, 0.3), 0.55, {"seed": seed, "noise_scale": 3.5, "flicker": 1.0, "speed": 0.06}))
			n.add_child(label(REGION_NAME["ion_storm"] + " · switches parts off", Vector3(0, f.radius * 0.45, 0), Color(0.75, 0.85, 1.0)))
		"comet":
			var nucleus := WorldArt.rock(f.radius, int(seed * 10.0), Color(0.85, 0.9, 0.95), false)
			n.add_child(nucleus)
			n.add_child(volume(f.radius * 3.0, Color(0.8, 0.9, 1.0), 0.45, {"edge": 1.5}))
			# Far read (vision, space-big): one bright head and one long
			# tail away from the star (CometTail turns it as the comet moves).
			n.add_child(CometTail.make(f))
			var head := MeshInstance3D.new()
			var hq := QuadMesh.new()
			hq.size = Vector2.ONE
			head.mesh = hq
			var hm := ShaderMaterial.new()
			hm.shader = preload("res://assets/shaders/comet_head.gdshader")
			hm.set_shader_parameter("near_from", f.radius * 15.0)
			hm.set_shader_parameter("near_to", f.radius * 50.0)
			head.material_override = hm
			head.extra_cull_margin = 100.0
			head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.add_child(head)
			n.add_child(label("COMET · the head kills on touch, the tail hides you", Vector3(0, f.radius + 120.0, 0), Color(0.85, 0.92, 1.0)))
		"world_tail":
			# The world itself is drawn with the worlds; this is its air, blown off.
			var tail := CometTail.make(f)
			tail.material_override.set_shader_parameter("width_m", float(f.tail_w))
			tail.material_override.set_shader_parameter("root", float(f.radius) * GalaxyGen.CHAIN_TAIL_ROOT / float(f.tail_w))
			tail.material_override.set_shader_parameter("energy", 0.55)
			n.add_child(tail)
			n.add_child(TailInside.make(f))
			# Its name stands over the part one steers for, and its leader leads there,
			# not to the world beside it (QA, 28 Dec).
			var aim := GalaxyGen.comet_back(f, GalaxyGen.feature_pos(f, 0.0)) * float(f.tail) * GalaxyGen.CHAIN_MARK
			var word := label("WORLD'S TAIL · cruise through it: it slings you on", aim + Vector3.UP * float(f.tail_w) * 0.5, Color(0.8, 0.92, 1.0))
			word.set_meta("body_local", aim)
			n.add_child(word)
		"antimatter":
			var ball := MeshInstance3D.new()
			ball.mesh = _sphere_mesh()
			var am := ShaderMaterial.new()
			am.shader = preload("res://assets/shaders/antimatter.gdshader")
			ball.material_override = am
			ball.scale = Vector3.ONE * f.radius
			ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			n.add_child(ball)
			for k in 3:   # the old magnets round it: what is left when it is empty
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = f.radius * 1.12
				tm.outer_radius = f.radius * 1.2
				ring.mesh = tm
				ring.rotation = [Vector3.ZERO, Vector3(PI * 0.5, 0, 0), Vector3(0, 0, PI * 0.5)][k]
				var rm := StandardMaterial3D.new()
				rm.albedo_color = Color(0.5, 0.5, 0.52)
				rm.metallic = 0.7
				rm.roughness = 0.45
				ring.material_override = rm
				ring.set_meta("frame", true)
				n.add_child(ring)
			n.add_child(label(Traps.TRAP_LABEL, Vector3(0, f.radius * 1.2, 0), Color(1.0, 0.85, 1.0)))
		"dark_knot":
			# Nothing to see but what it does to the light behind it: the sky
			# bent into a ring, and a faint violet halo that finds it from afar.
			# A glass, never a black hole: its middle magnifies what lies behind.
			var bend := lens_warp(Phenomena.LENS_SPOT * 0.2, float(f.radius) * 2.2, float(f.radius) * 0.95)
			(bend.material_override as ShaderMaterial).set_shader_parameter("core", 0.95 * 0.8 / 2.2)
			bend.visible = true
			n.add_child(bend)
			n.add_child(volume(float(f.radius), Color(0.45, 0.42, 0.75), 0.1, {"edge": 1.2, "rings": 3.0, "speed": 0.03}))
			var dl := label("DARK MATTER LENS · see right across the system from here", Vector3(0, float(f.radius) * 0.5, 0), Color(0.85, 0.85, 1.0))
			dl.set_meta("namesake", true)
			n.add_child(dl)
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
			# A road across the system (vision 23 Dec): a bright thread in a faint
			# sheath, so it is seen from far off and its direction from close by.
			var run: Vector3 = f.b - f.a
			for tube in [[5.0, Color(1.0, 0.97, 0.88, 1.0)], [45.0, Color(1.0, 0.85, 0.55, 0.10)], [STRING_HOLD, Color(1.0, 0.85, 0.55, 0.012)]]:
				var cy := CylinderMesh.new()
				cy.top_radius = tube[0]
				cy.bottom_radius = tube[0]
				cy.height = run.length()
				cy.radial_segments = 12
				cy.rings = 0
				cy.cap_top = false
				cy.cap_bottom = false
				var tm := StandardMaterial3D.new()
				tm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				tm.albedo_color = tube[1]
				if tube[1].a < 1.0:
					tm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					tm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
					tm.cull_mode = BaseMaterial3D.CULL_DISABLED
				var tn := MeshInstance3D.new()
				tn.mesh = cy
				tn.material_override = tm
				tn.basis = Basis(Quaternion(Vector3.UP, run.normalized()))
				n.add_child(tn)
			# Its name at both ends and in the middle: it is over 100 km long.
			for at in [Vector3.ZERO, f.a - f.pos, f.b - f.pos]:
				n.add_child(label(STRING_LABEL, at + Vector3(0, 150, 0), Color(1.0, 0.95, 0.85)))
		"derelict":
			var rng := RandomNumberGenerator.new()
			rng.seed = int(seed * 100.0)
			for k in int(f.wrecks):
				var size := Vector3(rng.randf_range(20, 60), rng.randf_range(8, 20), rng.randf_range(40, 140))
				var hulk := derelict_hulk(size, rng.randi())
				hulk.position = Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)) * f.radius * 0.8
				hulk.rotation = Vector3(rng.randf_range(-0.6, 0.6), rng.randf() * TAU, rng.randf_range(-0.6, 0.6))
				n.add_child(hulk)
			n.add_child(label("DERELICTS · salvage" + (", may be guarded" if f.get("drones", false) else ""), Vector3(0, f.radius * 0.6 + 60.0, 0), Color(0.8, 0.78, 0.72)))
		"strangelet":
			# Not a gas cloud (G: "way too normal"): a swarm of glittering
			# grains of strange matter, winking as they turn, over a thin haze.
			n.add_child(cloud(f, Color(0.75, 0.6, 0.85), 0.14, {"cells": 9.0, "speed": 0.05, "seed": seed}))
			n.add_child(strangelet_swarm(float(f.radius), int(seed * 100.0)))
			n.add_child(label("STRANGELET CLOUD · drains shields fast, rots what they do not cover", Vector3(0, f.radius * 0.5, 0), Color(1.0, 0.8, 0.95)))
		"dyson_plates":
			# Wreckage of a star-harvesting swarm: torn armour plates.
			for pl in f.plates:
				var live: bool = pl.get("live", false)
				var plate := dyson_plate(float(pl.size), int(pl.size * 13.0) + int(pl.yaw * 100.0), live)
				if live:
					n.add_child(label(PLATE_LABEL, pl.pos - f.pos + Vector3(0, float(pl.size) * 0.5 + 200.0, 0), Color(1.0, 0.85, 0.55)))
				plate.position = pl.pos - f.pos
				plate.rotation.y = -float(pl.yaw)
				n.add_child(plate)
		"lagrange":
			n.add_child(label("LAGRANGE POCKET · rich, calm field", Vector3(0, 200, 0), Color(0.8, 0.85, 0.9)))
		"companion":
			# A star losing gas to its compact partner: the gas stream points
			# at the centre (the galaxy turns it each frame).
			var wide: bool = f.get("wide", false)
			var col := Color("ffe0a0") if wide else Color("ffb070")
			n.add_child(_star_body({"r": f.radius, "kill": f.kill, "heat": f.heat}, col))
			# Gas torn off its near side, swinging round into the partner's
			# disc (update_companion aims it each frame).
			var stream := MeshInstance3D.new()
			stream.name = "Stream"
			stream.mesh = _jet_mesh()
			var sm := ShaderMaterial.new()
			sm.shader = TIDAL
			sm.set_shader_parameter("r_star", float(f.radius))
			var wc := col.lerp(Color(1.0, 0.45, 0.2), 0.5)
			sm.set_shader_parameter("warm", Vector3(wc.r, wc.g, wc.b))
			sm.set_shader_parameter("seed", fmod(seed, 37.0))
			stream.material_override = sm
			stream.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			stream.visible = not wide
			n.add_child(stream)
			var txt := "COMPANION STAR · being eaten" if f.get("doomed", false) else "COMPANION STAR · feeding its partner"
			if wide:
				txt = "SECOND SUN · burns close, kills on touch"
			var cl := label(txt, Vector3(0, float(f.radius) * 1.05 if wide else f.heat + 120.0, 0), Color(1.0, 0.85, 0.65))
			if wide:   # kills like the first sun, so it keeps its name like it (label sweep, 23 Dec)
				cl.set_meta("no_leader", true)
				cl.set_meta("label_first", true)
			n.add_child(cl)
		GiantAsteroid.KIND:
			var ga := GiantAsteroid.make(Basis.from_euler(f.turn).inverse() * -(f.pos as Vector3), int(f.get("seed", 1)))
			ga.rotation = f.turn
			n.add_child(ga)
			var gl := label("GIANT ASTEROID", Vector3(0, 560.0, 0), Color(0.85, 0.80, 0.72))
			gl.set_meta("own_hulls", true)
			gl.set_meta("steps_aside", true)
			n.add_child(gl)
		"rogue_planet":
			# A dark world with no sun of its own: lit only faintly.
			n.add_child(WorldArt.planet(float(f.radius), int(f.get("seed", 7)), Vector3(0.3, 0.4, 1.0).normalized(), 5))
			n.add_child(label(ROGUE_LABEL, Vector3(0, float(f.radius) + 220.0, 0), Color(0.8, 0.85, 0.95)))
		"wandering_bh":
			# The big holes' own look with a thin disc; its dark edge is the
			# horizon the game kills at. Two faint rings mark the sling band.
			n.add_child(black_hole(float(f.kill) * 1.2, float(f.kill), float(f.kill) * 1.6, int(seed * 100.0)))
			for ring in [[1.0, Color(0.92, 0.95, 1.0, 0.9), 0.012], [Phenomena.SLING_IN, Color(1.0, 0.8, 0.5, 0.5), 0.02], [Phenomena.SLING_OUT, Color(1.0, 0.8, 0.5, 0.35), 0.02]]:
				var rm := TorusMesh.new()
				rm.inner_radius = float(f.kill) * (float(ring[0]) - float(ring[2]) * 0.5)
				rm.outer_radius = float(f.kill) * (float(ring[0]) + float(ring[2]) * 0.5)
				rm.rings = 96
				rm.ring_segments = 6
				var rmat := StandardMaterial3D.new()
				rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				rmat.albedo_color = ring[1]
				var rn := MeshInstance3D.new()
				rn.mesh = rm
				rn.material_override = rmat
				n.add_child(rn)
			n.add_child(label(HOLE_LABEL, Vector3(0, float(f.kill) * 1.6, 0), Color(0.85, 0.88, 1.0)))
		"primordial_bh":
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
			n.add_child(label("PRIMORDIAL BLACK HOLE · pulls you in", Vector3(0, float(f.kill) + 220.0, 0), Color(0.85, 0.88, 1.0)))
		"radiation":
			n.add_child(cloud(f, Color(0.75, 0.95, 0.55), 0.22, {"cells": 4.0, "flicker": 0.6, "speed": 0.15, "seed": seed}))
			n.add_child(label("RADIATION · drains shields, then hurts crew", Vector3(0, f.radius * 0.6, 0), Color(0.85, 1.0, 0.7)))
		"mag_field":
			n.add_child(MagField.node(f))
			n.add_child(ring_label(MagField.LINE, float(f.radius) * 0.95, float(f.radius) * 0.3, MagField.COL.lerp(Color.WHITE, 0.4)))
		"charged_belt":
			n.add_child(aurora_belt(f, seed))
			n.add_child(ring_label(CHARGED_LINE, (float(f.inner) + float(f.radius)) * 0.5, float(f.radius) - float(f.inner), Color(0.75, 0.93, 1.0)))
		"radiation_belt":
			var belt := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = float(f.inner)
			tm.outer_radius = float(f.radius)
			tm.rings = 64
			tm.ring_segments = 12
			belt.mesh = tm
			belt.scale = Vector3(1, CloudShape.BELT_FLAT, 1)   # the game tests this torus (CloudShape.belt_inside)
			var bmat := ShaderMaterial.new()
			bmat.shader = CLOUD
			bmat.set_shader_parameter("tint", Color(0.7, 0.9, 0.6))
			bmat.set_shader_parameter("density", 0.18)
			bmat.set_shader_parameter("flicker", 0.5)
			belt.material_override = bmat
			n.add_child(belt)
			# Under the belt, off the planet from any side (v0.15 review: the label
			# sat across the world it circles).
			n.add_child(label(RAD_BELT_LINE, Vector3(0, -float(f.radius) * 0.6, 0), Color(0.85, 1.0, 0.7)))
	n.set_meta("feature", true)
	return n


## The name belongs to this region: in a fight it waits till you are near (galaxy.gd _region_soon).
static func _of_region(l: Label3D, f: Dictionary) -> Label3D:
	l.set_meta("region_f", f)
	return l


## The name of a ring round the star: the declutter moves it to the band where
## you look (galaxy.gd _place_ring_label).
static func ring_label(text: String, mid: float, width: float, col: Color) -> Label3D:
	var l := label(text, Vector3(mid, width * 0.15, 0), col)
	l.set_meta("ring_f", {"mid": mid, "width": width})
	l.set_meta("namesake", true)   # what the system is about: never crowded out
	return l


const CHARGED_BELT := preload("res://assets/shaders/charged_belt.gdshader")
## A brown dwarf's charged belt: rings of aurora curtains, as high at each
## place as the torus the game tests (CloudShape.belt_inside).
static func aurora_belt(f: Dictionary, seed: int) -> Node3D:
	var root := Node3D.new()
	root.name = "ChargedBelt"
	var mid := (float(f.inner) + float(f.radius)) * 0.5
	var half := (float(f.radius) - float(f.inner)) * 0.5 * CloudShape.SOFT
	var rows := 5 if Quality.low() else 7
	for k in rows:
		var u := lerpf(-0.92, 0.92, k / float(rows - 1))
		var cyl := CylinderMesh.new()
		cyl.top_radius = mid + half * u
		cyl.bottom_radius = cyl.top_radius
		cyl.height = half * CloudShape.BELT_FLAT * sqrt(1.0 - u * u) * 2.0
		cyl.cap_top = false
		cyl.cap_bottom = false
		cyl.radial_segments = 128
		cyl.rings = 0
		var m := ShaderMaterial.new()
		m.shader = CHARGED_BELT
		m.set_shader_parameter("seed", float((seed + k * 37) % 101))
		var mi := MeshInstance3D.new()
		mi.mesh = cyl
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = Clarity.LAYER_FAR
		root.add_child(mi)
	return root


const TORN_SHADER := preload("res://assets/shaders/torn_core.gdshader")
## The biggest piece of a torn planet: half a world, broken along flat faces,
## its inside still glowing. Fits inside a sphere of radius 1.
static func torn_core(seed: int) -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 1.3
	var cuts: Array = []
	for k in 5:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.7, 0.7), rng.randf_range(-1, 1)).normalized()
		cuts.append([d, rng.randf_range(0.28, 0.5) if k < 2 else rng.randf_range(0.6, 0.85)])
	const A := 48
	const B := 96
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in A + 1:
		for j in B + 1:
			var th := PI * i / A
			var ph := TAU * (j % B) / B
			var d := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
			var r := 0.98 + 0.02 * noise.get_noise_3dv(d * 3.0)
			for c in cuts:
				var along: float = d.dot(c[0])
				if along > 0.05:
					r = minf(r, (float(c[1]) + 0.09 * noise.get_noise_3dv(d * 2.2)) / along)
			st.set_uv2(Vector2(1.0 - r, 0.0))
			st.add_vertex(d * r)
	for i in A:
		for j in B:
			var a := i * (B + 1) + j
			for q in [a, a + B + 1, a + 1, a + 1, a + B + 1, a + B + 2]:   # (wound the other way it showed its far side from within)
				st.add_index(q)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "TornCore"
	mi.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = TORN_SHADER
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## One half of a planet broken in two (GalaxyGen._half_world): a skin round
## exactly the balls it is made of, so what looks solid is solid. Old crust
## outside, the inside of the world still glowing where it broke.
static func half_world(f: Dictionary, half: int) -> MeshInstance3D:
	var n: int = f.halves.size() / 2
	var balls: Array = f.halves.slice(half * n, (half + 1) * n)
	var c: Dictionary = f.split
	var e := -1.0 if half == 0 else 1.0
	var r := float(c.body)
	var face: Vector3 = (c.at as Vector3) + c.side * e * float(c.open)   # the old planet's middle
	var heart: Vector3 = face + c.side * e * r * 0.36
	var rel := PackedVector3Array()
	var sq := PackedFloat32Array()
	for b in balls:
		rel.append((b[0] as Vector3) - heart)
		sq.append(rel[-1].length_squared() - float(b[1]) * float(b[1]))
	var rows := 40 if Quality.low() else 60
	var cols := rows * 2
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in rows + 1:
		for j in cols + 1:
			var th := PI * i / rows
			var ph := TAU * (j % cols) / cols
			var d := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
			var far := 0.0
			for k in rel.size():
				var on := rel[k].dot(d)
				var h := on * on - sq[k]
				if h > 0.0 and on + sqrt(h) > far:
					far = on + sqrt(h)
			var p := heart + d * far
			# It glows where it broke, hottest in the middle; the old crust is dark
			# (a dent between two of its balls is no wound).
			var inside := (p - face).dot(c.side) * e / r
			st.set_uv2(Vector2((1.0 - smoothstep(0.07, 0.2, inside)) * clampf(1.0 - 0.8 * p.distance_to(face) / r, 0.16, 1.0), 0.0))
			st.add_vertex((p - face) / r)
	for i in rows:
		for j in cols:
			var a := i * (cols + 1) + j
			for q in [a, a + cols + 1, a + 1, a + 1, a + cols + 1, a + cols + 2]:
				st.add_index(q)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "HalfWorld%d" % half
	mi.mesh = st.commit()
	mi.position = face
	mi.scale = Vector3.ONE * r
	var m := ShaderMaterial.new()
	m.shader = TORN_SHADER
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Hot crumbs between the halves of a broken planet and off their rims.
static func _split_embers(f: Dictionary, seed: int) -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed + 5
	var c: Dictionary = f.split
	var pts: Array = []
	for k in 360:
		var a := rng.randf() * TAU
		var d := float(c.body) * absf(rng.randfn(0.0, 0.75))
		pts.append((c.at as Vector3) + c.side * float(c.open) * rng.randf_range(-1.0, 1.0) + (c.dir as Vector3) * cos(a) * d + Vector3.UP * sin(a) * d)
	return _far_points("SplitEmbers", pts, Color(1.0, 0.5, 0.2), 3.2)


## Hot crumbs along a torn planet's debris, thick at the head.
static func _torn_embers(f: Dictionary, seed: int) -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed + 5
	var pts: Array = []
	var arc: Array = f.arcs[0]
	for k in 420:
		var u := pow(rng.randf(), 1.8)
		var d := Vector3.RIGHT.rotated(Vector3.UP, -(float(arc[0]) + float(arc[1]) * u))
		var wide := float(f.width) * BeltField.arc_wide(f, d) * 0.5
		pts.append(d * (float(f.mid) + wide * clampf(rng.randfn(0.0, 0.42), -0.95, 0.95)) + Vector3.UP * rng.randfn(0.0, 0.14) * wide)
	return _far_points("TornEmbers", pts, Color(1.0, 0.5, 0.2), 3.2)


const RING_BAND := preload("res://assets/shaders/planet_ring_band.gdshader")


## A gas giant's ring band in the planet's XZ plane, where the galaxy puts
## the ring's ice rocks (feature "rings", radius = outer edge). Shadowed by
## the planet on the side away from the star. Add at the planet's centre.
static func planet_rings(f: Dictionary, planet_r: float, to_star: Vector3, seed := 0) -> MeshInstance3D:
	var outer := float(f.radius) / planet_r
	var mi := MeshInstance3D.new()
	mi.name = "Rings"
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE * outer * 2.0
	mi.mesh = pm
	mi.scale = Vector3.ONE * planet_r
	var m := ShaderMaterial.new()
	m.shader = RING_BAND
	m.set_shader_parameter("inner", 1.35)
	m.set_shader_parameter("outer", outer)
	m.set_shader_parameter("to_star", to_star.normalized())
	m.set_shader_parameter("seed", float(seed % 1000) * 0.01)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	m.set_shader_parameter("tint", [Vector3(0.82, 0.78, 0.7), Vector3(0.78, 0.8, 0.84), Vector3(0.84, 0.74, 0.62)][rng.randi() % 3])
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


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
	n.set_meta("mouth", [m, dark, r * 0.45])
	return n


## How far a mouth stands open, 0..1: its dark throat shrinks to nothing
## while the bright rim thins out, so no frame jumps (it can fill half the
## view when you fly in; at most 3 % of the view may jump in a frame).
static func wormhole_open(mouth: Node3D, k: float) -> void:
	if not mouth.has_meta("mouth"):
		return
	var parts: Array = mouth.get_meta("mouth")
	(parts[0] as ShaderMaterial).set_shader_parameter("density", 0.85 * k)
	# By area, not by width: the same bit of the view changes every frame.
	(parts[1] as Node3D).scale = Vector3.ONE * maxf(float(parts[2]) * sqrt(k), 0.01)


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
		4:  # flare (b.z 1 = strangelet burst): the star blazes, and the pulse leaves it
			var sr := _star_r(ph, int(b.x))
			if b.z > 0.5:
				arena._flash(a, Color(0.95, 0.6, 0.9, 0.55), 4000.0 * b.y, 2.5)
				star_pulse(arena, a, sr, maxf(4000.0 * b.y, sr * 6.0), Color(0.95, 0.6, 0.95), 3.2, 2, 1.2)
			else:
				arena._flash(a, Color(1.0, 0.7, 0.5, 0.5), 3000.0 * maxf(b.y, 1.0), 2.0)
				star_pulse(arena, a, sr, maxf(3000.0 * maxf(b.y, 1.0), sr * 6.0), Color(1.0, 0.72, 0.5), 3.0, 2, 1.0)
		5:  # quake: the crust cracks and a ringing shell goes out (magnetar starquake)
			var sr := _star_r(ph, int(b.x))
			arena._flash(a, Color(0.85, 0.8, 1.0, 0.4), 1500.0, 1.0)
			star_pulse(arena, a, sr, maxf(1500.0, sr * 8.0), Color(0.8, 0.82, 1.0), 2.4, 3, 0.9)
			MagField.ring(arena, a)
			# One thump if you are in the quake's reach (systems drop out:
			# the shake says it happened to you).
			var qcam: Camera3D = arena.get_viewport().get_camera_3d()
			if qcam and qcam.global_position.distance_to(a) < maxf(1500.0, sr * 8.0):
				CameraShake.request(a, 0.45, sr * 8.0, "quake")
		6:  # eruption
			var sr := _star_r(ph, int(b.x))
			arena._flash(a, Color(0.95, 0.97, 1.0, 0.7), 1200.0, 1.5)
			star_pulse(arena, a, sr, maxf(1200.0 * 2.0, sr * 6.0), Color(0.95, 0.97, 1.0), 2.6, 1, 1.1)
		7:  # gas flash
			arena._flash(a, Color(1.0, 0.75, 0.4, 0.6), b.x, 1.0)
		8:  # a ship crossing a horizon (b.x = ship id, b.y = hole radius)
			frozen_infaller(arena, int(b.x), a)
		9:  # a ship past the horizon (a = hole, b = ship id, seconds, horizon):
			# its own crew sees the fall from inside (InfallView).
			var me: Dictionary = arena.crew.get(arena.multiplayer.get_unique_id(), {})
			var mine: int = me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0)
			var sh = arena.ships.get(int(b.x))
			if mine == int(b.x) and sh != null and is_instance_valid(sh):
				var chi := 0.7
				var axis := Vector3.UP
				for h in ph.holes_cached(ph.galaxy.ship_system(sh)) if ph.has_method("holes_cached") else []:
					if (h.pos as Vector3).distance_to(a) < 1.0:
						chi = float(h.chi)
						axis = h.axis
				var view := InfallView.start(arena, sh, a, b.z, b.y, chi, axis)
				var sys: Dictionary = ph.galaxy.system(ph.galaxy.ship_system(sh))   # space-local: the ship's id, not its position
				view.outside = func() -> Dictionary: return outside_of(sys, ph.clock(), a)


static func _star_r(ph: Node, sys_id: int) -> float:
	if ph == null or ph.get("galaxy") == null:
		return 200.0
	var st: Dictionary = Gen.star_of(ph.galaxy.system(sys_id))
	return maxf(float(st.get("r", 200.0)), 30.0)


## For the inside-the-hole view: where the bright outside things are (jets
## of a microquasar, its lobes, a companion star), from the hole at `at`.
static func outside_of(s: Dictionary, clock: float, at: Vector3) -> Dictionary:
	var out := {"jet": Vector3.ZERO, "points": []}
	if "jets" in ST.T[s.type].effects:
		out.jet = jet_dir_at(s, clock, 0.0, 0)
		var R := Gen.radius_of(s)
		for k in 2:
			out.points.append([at + jet_dir_at(s, clock, 0.92, k) * R * 0.92, Color(0.55, 0.5, 1.0) * 0.6, 0.06])
	for f in s.features:
		if f.kind == "companion" and out.points.size() < 4:
			out.points.append([at + Gen.feature_pos(f, clock), Color(1.0, 0.8, 0.55), 0.05])
	return out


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
static func anomaly_portal(radius: float, seed := 0, beacon := false, kind := "") -> Node3D:
	var root := Node3D.new()
	root.name = "AnomalyPortal"
	# Behind the mouth (local -Z, into the wall) a twisting tunnel shows it
	# leads somewhere. kind "stairs" (exit_only: you come straight back out,
	# G's endless stairs): the mouth repeats, smaller and turned, down a
	# tunnel that never ends. kind "funnel": one of a pair of sibling mouths.
	var tunnel_len := radius * (14.0 if kind == "stairs" else 6.0)
	var tm := CylinderMesh.new()
	tm.top_radius = radius * 0.95
	tm.bottom_radius = radius * (0.08 if kind == "stairs" else 0.45)
	tm.height = tunnel_len
	tm.cap_top = false
	tm.cap_bottom = false
	tm.radial_segments = 32
	tm.rings = 12
	var tube := MeshInstance3D.new()
	tube.mesh = tm
	tube.rotation.x = -PI / 2.0   # cylinder axis Y -> local -Z
	tube.position = Vector3(0, 0, -tunnel_len * 0.5)
	var tmat := ShaderMaterial.new()
	tmat.shader = TUNNEL
	tmat.set_shader_parameter("seed", float(seed % 37))
	tmat.set_shader_parameter("twist", 3.5 if kind == "stairs" else (1.2 if kind == "funnel" else 2.0))
	tmat.set_shader_parameter("strength", 0.55)
	tube.material_override = tmat
	tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(tube)
	if kind == "stairs":
		for k in range(1, 6):
			var f := pow(0.62, k)
			var echo := MeshInstance3D.new()
			var eq := QuadMesh.new()
			eq.size = Vector2(2, 2)
			echo.mesh = eq
			var em := ShaderMaterial.new()
			em.shader = VORTEX
			em.set_shader_parameter("col_a", Vector3(0.75, 0.85, 1.0) * 0.7)
			em.set_shader_parameter("col_b", Vector3(1.0, 1.0, 1.0))
			em.set_shader_parameter("intensity", 0.55 * (1.0 - 0.13 * k))
			echo.material_override = em
			echo.scale = Vector3.ONE * radius * f
			echo.position = Vector3(0, 0, -tunnel_len * (1.0 - f) * 0.9)
			echo.rotation.z = 0.5 * k
			echo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(echo)
	# Beacon throats (shortest way to a jump gate) burn warm gold.
	var lc := Color(1.0, 0.85, 0.55) if beacon else Color(0.92, 0.96, 1.0)
	# Both lights fade as you close in, so the mouth and its tunnel show
	# instead of a white-out (the halo is for steering from far away).
	var core := glow(radius * 0.4, radius * 2.2, lc, 1.1 if beacon else 0.9)
	(core.material_override as ShaderMaterial).set_shader_parameter("near_fade", radius * 3.5)
	root.add_child(core)
	# A wide soft halo that carries through kilometres of fog: the throats
	# are the lights you steer by.
	var halo := glow(radius * 0.2, radius * (9.0 if beacon else 6.0), lc, 0.5 if beacon else 0.3)
	(halo.material_override as ShaderMaterial).set_shader_parameter("rays", 1.6)
	(halo.material_override as ShaderMaterial).set_shader_parameter("near_fade", radius * 8.0)
	root.add_child(halo)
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
	root.add_child(glow(10.0, 1600.0, Color(1.0, 0.8, 0.45), 0.35))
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
static func anomaly_fog(parent: Node, tint: Color, density := 0.0007) -> void:
	for n in parent.get_children():
		if n is WorldEnvironment:
			var e: Environment = n.environment
			e.fog_enabled = density > 0.0
			e.fog_light_color = tint.darkened(0.55)
			e.fog_light_energy = 0.8
			e.fog_density = density
			e.fog_sky_affect = 0.75   # the strange sky still shows through: never one flat fill
			# The fog takes the murky sky's colours with depth, so it is never
			# one flat fill.
			e.fog_aerial_perspective = 0.0
			return


## The game's own picture: in a match the world is drawn by the clarity
## split view's view 0 (a SubViewport), not by the root viewport, so a
## full-screen remap (inside a hole, Tangled space) must sit right on top of
## that view and use its camera. Returns {"parent": Control, "cam": Camera3D,
## "rect": Rect2}, or {} where the root viewport draws the world (tools).
static var _split_ref: WeakRef = null
static var _split_retry := 0
## Wormhole transit around the game's camera (galaxy times it): add the
## returned node, call set_progress(0..1) each frame; it frees itself at 1.
static func wormhole_tunnel(host: Node) -> WormholeTunnel:
	var w := WormholeTunnel.new()
	w.name = "WormholeTunnel"
	host.add_child(w)
	return w


static func main_view(node: Node) -> Dictionary:
	var sv: Node = _split_ref.get_ref() if _split_ref else null
	if sv == null or not is_instance_valid(sv) or not sv.is_inside_tree():
		sv = null
		if Engine.get_process_frames() < _split_retry:
			return {}
		_split_retry = Engine.get_process_frames() + 30   # tools without a split view: look again later
		var sc := load("res://scripts/clarity/split_view.gd")
		for n in node.get_tree().root.find_children("*", "Control", true, false):
			if n.get_script() == sc:
				sv = n
				break
		_split_ref = weakref(sv) if sv else null
	if sv == null or not sv.is_visible_in_tree():
		return {}
	var holders: Array = sv.get("_holders")
	if holders.is_empty() or not (holders[0] as Control).visible:
		return {}
	return {"parent": sv, "cam": (sv.get("_cams") as Array)[0], "rect": (sv.get("_rects") as Array)[0]}


## Put a full-screen effect rect over the game's picture (see main_view):
## drawn after the views, before the split view's own markers. Call every
## frame; returns the camera that makes the picture.
static func place_over_view(rect: Control, home: Node) -> Camera3D:
	var mv := main_view(home)
	if mv.is_empty():
		if rect.get_parent() != home:
			rect.reparent(home, false)
			rect.set_anchors_preset(Control.PRESET_FULL_RECT)
			rect.position = Vector2.ZERO
		return home.get_viewport().get_camera_3d()
	var p: Control = mv.parent
	if rect.get_parent() != p:
		rect.reparent(p, false)
		rect.show_behind_parent = true
		rect.set_anchors_preset(Control.PRESET_TOP_LEFT)
	p.move_child(rect, p.get_child_count() - 1)
	var r: Rect2 = mv.rect
	rect.position = r.position
	rect.size = r.size
	return mv.cam


const STAR_PULSE := preload("res://assets/shaders/star_pulse.gdshader")


## A pulse leaving a star: `waves` ragged shells of its light racing out
## from radius r to `reach` (flares, quakes, eruptions, magnetar outbursts),
## and the star's own flash. Cosmetic, any peer.
static func star_pulse(host: Node, at: Vector3, r: float, reach: float, tint: Color, life := 3.0, waves := 1, strength := 1.0) -> void:
	if host == null or not host.is_inside_tree() or DisplayServer.get_name() == "headless":
		return
	if _glow_quad == null:
		_glow_quad = QuadMesh.new()
		_glow_quad.size = Vector2(2, 2)
	for k in waves:
		var mi := MeshInstance3D.new()
		mi.mesh = _glow_quad
		var m := ShaderMaterial.new()
		m.shader = STAR_PULSE
		m.set_shader_parameter("body", r / reach)
		m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		m.set_shader_parameter("strength", strength * (1.0 - 0.25 * k))
		m.set_shader_parameter("seed", randf() * 50.0)
		m.set_shader_parameter("phase", 0.0)
		mi.material_override = m
		mi.scale = Vector3.ONE * reach
		mi.extra_cull_margin = reach
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = at
		host.add_child(mi)
		var tw := mi.create_tween()
		if k > 0:
			mi.visible = false
			tw.tween_interval(life * 0.22 * k)
			tw.tween_callback(func(): mi.visible = true)
		tw.tween_method(func(v: float): m.set_shader_parameter("phase", v), 0.0, 1.0, life)
		tw.tween_callback(mi.queue_free)


const WRAP_FLASH := preload("res://assets/shaders/wrap_flash.gdshader")
const TANGLE_WARP := preload("res://assets/shaders/tangle_warp.gdshader")
const TUNNEL := preload("res://assets/shaders/tunnel.gdshader")


## Tangled space: the curved-hollow look for the camera's hollow (call each
## frame; curve "flat" | "hyperbolic" | "spherical", rho = distance from the
## hollow centre / its radius). Eases in and out; frees itself when flat.
static func tangle_lens(host: Node, curve: String, rho: float, tint := Color(0.6, 0.8, 0.7)) -> void:
	var layer := host.get_node_or_null("TangleLens") as CanvasLayer
	var want := {"hyperbolic": 1, "spherical": 2}.get(curve, 0) as int
	if layer == null:
		if want == 0:
			return
		layer = CanvasLayer.new()
		layer.name = "TangleLens"
		layer.layer = 0
		var rect := ColorRect.new()
		rect.name = "R"
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := ShaderMaterial.new()
		m.shader = TANGLE_WARP
		rect.material = m
		layer.add_child(rect)
		layer.set_meta("amount", 0.0)
		layer.set_meta("rect", rect)
		layer.tree_exiting.connect(func(): if is_instance_valid(rect): rect.queue_free())
		host.add_child(layer)
	var lrect: ColorRect = layer.get_meta("rect")
	place_over_view(lrect, layer)
	var m := lrect.material as ShaderMaterial
	var amt: float = layer.get_meta("amount", 0.0)
	var dt := host.get_process_delta_time()
	if want == 0:
		amt = maxf(amt - dt / 1.2, 0.0)
	else:
		amt = minf(amt + dt / 1.2, 1.0)
		m.set_shader_parameter("curve", want)
	layer.set_meta("amount", amt)
	if want == 0 and amt <= 0.0:
		layer.queue_free()
		return
	var vp := lrect.size
	m.set_shader_parameter("rho", clampf(rho, 0.0, 1.0))
	m.set_shader_parameter("amount", amt)
	m.set_shader_parameter("aspect", vp.x / maxf(vp.y, 1.0))
	m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))


## Passing through a throat (or a fold): space snaps. If the camera is at
## either end, the screen whites out in a burst of streaks for a moment;
## anyone else sees a flare at both mouths. Cosmetic, called on all peers.
static func anomaly_wrap_flash(host: Node, from_world: Vector3, to_world: Vector3, through_throat := true) -> void:
	if host == null or not host.is_inside_tree():
		return
	var mv := main_view(host)
	var cam: Camera3D = mv.cam if not mv.is_empty() else host.get_viewport().get_camera_3d()
	var col := Color(1.0, 0.9, 0.65) if through_throat else Color(0.8, 0.9, 1.0)
	var near := cam != null and (cam.global_position.distance_to(from_world) < 700.0 or cam.global_position.distance_to(to_world) < 700.0)
	if near:
		var layer := CanvasLayer.new()
		layer.layer = 60
		var rect := ColorRect.new()
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := ShaderMaterial.new()
		m.shader = WRAP_FLASH
		m.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
		rect.material = m
		layer.add_child(rect)
		host.add_child(layer)
		# Over the game's picture only (the HUD stays readable on top).
		place_over_view(rect, layer)
		var step := func(v: float) -> void:
			if is_instance_valid(rect):
				place_over_view(rect, layer)
			m.set_shader_parameter("t", v)
		var done := func() -> void:
			if is_instance_valid(rect):
				rect.queue_free()
			layer.queue_free()
		var tw := layer.create_tween()
		tw.tween_method(step, 0.0, 1.0, 0.8)
		tw.tween_callback(done)
	for p in [from_world, to_world]:
		var g := glow(30.0, 600.0, col, 1.4)
		# Seen from far away; the screen flash covers the ship's own end.
		(g.material_override as ShaderMaterial).set_shader_parameter("near_fade", 900.0)
		host.add_child(g)
		g.global_position = p
		var tw2 := g.create_tween()
		tw2.tween_property(g, "scale", Vector3.ONE * 1400.0, 1.2).set_ease(Tween.EASE_OUT)
		tw2.parallel().tween_method(func(v: float): (g.material_override as ShaderMaterial).set_shader_parameter("strength", v), 1.4, 0.0, 1.2)
		tw2.tween_callback(g.queue_free)


const BELT_BAND := preload("res://assets/shaders/belt_band.gdshader")
## A system asteroid belt (galaxy "belt": pos 0, inner, radius = outer, mid,
## width). Reads as a wide band from arrival: three thin stacked dust sheets
## (some thickness when seen low) plus far rock specks with a pixel floor,
## denser in clumps. The specks fade up close, where the real rocks are.
static func belt(f: Dictionary, seed := 0, sys := {}) -> Node3D:
	var n := Node3D.new()
	n.name = "Belt"
	var inner := float(f.inner)
	var outer := float(f.radius)
	var w := outer - inner
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# Shattered belt (QA r11): the band only on variety's arcs, each shifted.
	var arcs: Array = f.get("arcs", [])
	# Always warm grit (a grey variant read as a white band in matches; vision 1c).
	var tint: Vector3 = [Vector3(0.74, 0.64, 0.52), Vector3(0.7, 0.6, 0.5), Vector3(0.78, 0.64, 0.48)][rng.randi() % 3]
	var pm := PlaneMesh.new()
	pm.size = Vector2.ONE * outer * 2.1
	var ring: bool = BeltField.is_wall(f)
	var layers := ([] if ring else [0.0]) if Quality.low() else ([] if ring else [-1.0, 0.0, 1.0])
	for ly in layers:
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		var m := ShaderMaterial.new()
		m.shader = BELT_BAND
		m.set_shader_parameter("inner", inner + w * 0.04 * ly)
		m.set_shader_parameter("outer", outer - w * 0.05 * ly)
		m.set_shader_parameter("tint", tint * (1.0 - absf(ly) * 0.08))
		m.set_shader_parameter("opacity", 0.48 if ly == 0.0 else 0.18)
		m.set_shader_parameter("seed", float(seed % 1000) * 0.013)
		m.set_shader_parameter("layer", ly)
		if not arcs.is_empty():
			var av := PackedVector4Array()
			for a in arcs:
				av.append(Vector4(float(a[0]), float(a[1]), float(a[2]), 0.0))
			while av.size() < 4:
				av.append(Vector4.ZERO)
			m.set_shader_parameter("arc_n", mini(arcs.size(), 4))
			m.set_shader_parameter("arc_data", av)
		mi.material_override = m
		mi.position.y = ly * w * 0.035
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(mi)
	# Far rocks: specks in clumps round the ring.
	var count := 0 if ring else (700 if Quality.low() else 2200)
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = q
	mm.instance_count = count
	var pockets: Array = []
	for k in 9:
		pockets.append(rng.randf() * TAU)
	var spray: Array = []      # shattered: debris flung out of the torn ends (own layer, never dimmed far)
	var spray_sz: Array = []
	var arc_len := 0.0
	for a in arcs:
		arc_len += float(a[1])
	for i in count:
		var a := rng.randf() * TAU
		var shift := 0.0
		var r := inner + w * clampf(0.5 + rng.randfn(0.0, 0.22), 0.04, 0.96)
		var sz := rng.randf_range(15.0, 70.0)
		if not arcs.is_empty():
			# On an arc, weighted by length; a third spray out of the torn
			# ends into the gap, thinning and fanning outward: the break has a
			# direction (the pieces flew apart), not a clean cut.
			var pick := rng.randf() * arc_len
			var arc: Array = arcs[0]
			for ac in arcs:
				arc = ac
				pick -= float(ac[1])
				if pick <= 0.0:
					break
			shift = float(arc[2])
			if rng.randf() < 0.33:
				var at_end := rng.randf() < 0.5
				var out := absf(rng.randfn(0.0, 0.07)) + 0.004
				a = float(arc[0]) + (float(arc[1]) + out if at_end else -out)
				r += rng.randfn(0.0, w * 0.12) * (1.0 + out * 8.0)   # fans out with distance from the end
				spray.append(Vector3(cos(a) * (r + shift), rng.randfn(0.0, w * 0.03), sin(a) * (r + shift)))
				spray_sz.append(sz * 1.6)
				mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * 0.001), Vector3.ZERO))
				continue
			else:
				a = float(arc[0]) + rng.randf() * float(arc[1])
		elif rng.randf() < 0.55:
			a = float(pockets[rng.randi() % pockets.size()]) + rng.randfn(0.0, 0.08)
		r += shift
		var p := Vector3(cos(a) * r, rng.randfn(0.0, w * 0.025), sin(a) * r)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * sz), p))
	var gi := MultiMeshInstance3D.new()
	gi.name = "BeltSpecks"
	gi.multimesh = mm
	var gm := ShaderMaterial.new()
	gm.shader = preload("res://assets/shaders/field_glint.gdshader")
	gm.set_shader_parameter("tint", Vector3(1.0, 0.9, 0.76))
	gm.set_shader_parameter("energy", 1.0)
	gm.set_shader_parameter("min_px", 2.2)
	gm.set_shader_parameter("near_fade", 400.0)
	# Far specks shrink and dim from 2.5 band widths out: seen along the ring
	# (match gates look across it) thousands of far specks must not pile up
	# into a white smear (vision step 1c).
	gm.set_shader_parameter("field_r", w)
	gi.material_override = gm
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi.extra_cull_margin = w
	n.add_child(gi)
	if not spray.is_empty():
		# Fixed-pixel points (always >= 2-3 px from the gate, no far dimming).
		n.add_child(_far_points("BeltSpray", spray, Color(0.84, 0.74, 0.60), 4.0))
	# Up close: real lit rocks round the camera (vision r5: beside or in the
	# band you must see you are at a belt).
	n.add_child(BeltRocks.make(f, seed, n))
	# Shards (QA r11): the shattered belt's big bodies (120-450 m, variety's
	# BeltField bodies, exact position + radius) drawn at every range so they
	# read from the gate; BeltBoulders skips them up close.
	if not (f.get("shards", []) as Array).is_empty():
		n.add_child(_belt_shards(f.shards, seed, f.get("torn", false)))
	if f.get("torn", false):
		n.add_child(_torn_embers(f, seed))
	if f.has("split"):
		for h in 2:
			n.add_child(half_world(f, h))
		n.add_child(_split_embers(f, seed))
	if ring:
		# Rock ring (vision r2): separate rocks past the real ones, with dust
		# that closes the view some km in; no flat band or painted specks.
		n.add_child(RingField.make(f, seed, sys))
	return n



## The shattered belt's shards: jagged rock meshes fitted inside their bodies,
## lit stone a touch paler than the boulders, plus a small glint so a 300 m
## shard still marks from tens of km.
static func _belt_shards(shards: Array, seed: int, torn := false) -> Node3D:
	var root := Node3D.new()
	root.name = "BeltShards"
	WorldArt._load_rocks()
	var mat := WorldArt.rock_material(Color(0.5, 0.47, 0.44))
	var marks: Array = []
	for k in shards.size():
		var sh: Array = shards[k]
		if torn and k < 5:   # the great pieces of a world show its glowing inside
			var tc := torn_core(seed * 7 + k)
			tc.scale = Vector3.ONE * float(sh[1])
			tc.position = sh[0]
			root.add_child(tc)
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = seed * 131 + k
		var v := rng.randi() % WorldArt._rock_meshes.size()
		var mesh: Mesh = WorldArt._rock_meshes[v][0]
		var far := 0.0
		for s in mesh.get_surface_count():
			for p in (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				far = maxf(far, p.length())
		var kf: float = float(sh[1]) / maxf(far, 1e-3)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var axis := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		# Shards are long broken slabs: stretched along one axis, thin on another (inside the sphere).
		mi.basis = Basis(axis, rng.randf() * TAU).scaled(Vector3(kf, kf * rng.randf_range(0.35, 0.55), kf * rng.randf_range(0.55, 0.8)))
		mi.position = sh[0]
		mi.visibility_range_end = 0.0
		root.add_child(mi)
		marks.append(sh[0])
	# a bright point on each shard so a 300 m shard still marks from the gate
	root.add_child(_far_points("ShardMarks", marks, Color(0.88, 0.78, 0.64), 6.0))
	return root


## Additive fixed-size points (pixels), for far reads of small things.
static func _inside_look(node: Node, cap: float, cover: float) -> void:
	for c in [node] + node.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi and mi.material_override is ShaderMaterial and mi.is_in_group("cloud_volumes"):
			(mi.material_override as ShaderMaterial).set_shader_parameter("inside_cap", cap)
			(mi.material_override as ShaderMaterial).set_shader_parameter("inside_alpha", cover)


static func _far_points(name: String, pts: Array, col: Color, px: float) -> MeshInstance3D:
	# Far debris as rock chips (belt_chip.gdshader): fixed-pixel GL points with
	# an irregular lit outline, mixed sizes, belt colour (vision: never squares,
	# never brighter than the star rim or a HUD mark).
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array(pts)
	var cols := PackedColorArray()
	for i in pts.size():
		cols.append(Color(1, 1, 1, fposmod(float(i) * 0.6180339 + 0.137, 1.0)))
	arr[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arr)
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/belt_chip.gdshader")
	m.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
	m.set_shader_parameter("px", px)
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = am
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
