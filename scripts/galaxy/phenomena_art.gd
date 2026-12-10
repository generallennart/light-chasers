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
			var hole := MeshInstance3D.new()
			hole.mesh = _sphere_mesh()
			var hm := StandardMaterial3D.new()
			hm.albedo_color = Color.BLACK
			hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			hole.material_override = hm
			hole.scale = Vector3.ONE * st.r
			root.add_child(hole)
			# Accretion disc: a hot flat ring in the plane out to the heat edge.
			var disc := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = st.kill * 0.9
			tm.outer_radius = st.heat
			tm.rings = 96
			tm.ring_segments = 6
			disc.mesh = tm
			disc.scale = Vector3(1, 0.06, 1)
			var dm := ShaderMaterial.new()
			dm.shader = CLOUD
			dm.set_shader_parameter("tint", Color(1.0, 0.72, 0.4))
			dm.set_shader_parameter("density", 0.55)
			dm.set_shader_parameter("noise_scale", 8.0)
			dm.set_shader_parameter("speed", 0.15)
			disc.material_override = dm
			root.add_child(disc)
			# The point of no return: a pale ring.
			var edge := MeshInstance3D.new()
			var em := TorusMesh.new()
			em.inner_radius = st.kill - 6.0
			em.outer_radius = st.kill + 6.0
			em.rings = 96
			em.ring_segments = 6
			edge.mesh = em
			var mm := StandardMaterial3D.new()
			mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mm.albedo_color = Color(0.9, 0.9, 0.95)
			edge.material_override = mm
			root.add_child(edge)
			root.add_child(label("POINT OF NO RETURN", Vector3(0, st.kill * 0.3 + 120.0, 0), Color(0.95, 0.95, 1.0)))
			if "jets" in t.effects:
				for k in 2:
					var jet := MeshInstance3D.new()
					jet.name = "Jet%d" % k
					var jm := CylinderMesh.new()
					jm.top_radius = 1.0
					jm.bottom_radius = 0.4
					jm.height = 1.0
					jm.radial_segments = 12
					jm.rings = 1
					jet.mesh = jm
					var jmat := ShaderMaterial.new()
					jmat.shader = CLOUD
					jmat.set_shader_parameter("tint", Color(0.8, 0.88, 1.0))
					jmat.set_shader_parameter("density", 0.9)
					jmat.set_shader_parameter("noise_scale", 3.0)
					jmat.set_shader_parameter("speed", 1.2)
					jet.material_override = jmat
					root.add_child(jet)
		"white_hole":
			var core := _star_body({"r": st.r, "kill": st.kill, "heat": st.heat}, Color(0.95, 0.97, 1.0))
			root.add_child(core)
			root.add_child(volume(st.kill * 3.0, Color(0.85, 0.9, 1.0), 0.3, {"rings": 3.0, "speed": -0.08}))
	if st.kind in ["star", "white_hole"] and st.heat > st.kill:
		root.add_child(label("HEAT BAND · harvestable", Vector3(0, st.heat * 0.6, 0), Color(1.0, 0.75, 0.45)))
	return root


static func _star_body(st: Dictionary, col: Color) -> Node3D:
	var n := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = _sphere_mesh()
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded;
uniform vec3 tint;
float h(vec3 p){return fract(sin(dot(p,vec3(12.9,78.2,37.7)))*43758.5);}
float n3(vec3 p){vec3 i=floor(p);vec3 f=fract(p);f=f*f*(3.0-2.0*f);
return mix(mix(mix(h(i),h(i+vec3(1,0,0)),f.x),mix(h(i+vec3(0,1,0)),h(i+vec3(1,1,0)),f.x),f.y),mix(mix(h(i+vec3(0,0,1)),h(i+vec3(1,0,1)),f.x),mix(h(i+vec3(0,1,1)),h(i+vec3(1,1,1)),f.x),f.y),f.z);}
varying vec3 o;
void vertex(){o=VERTEX;}
void fragment() {
	float mu = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float limb = 0.35 + 0.65 * pow(mu, 0.6);
	float g = n3(o * 9.0 + TIME * 0.05) * 0.6 + n3(o * 23.0 - TIME * 0.08) * 0.4;
	ALBEDO = tint * limb * (0.72 + 0.22 * g);
}"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("tint", Vector3(col.r, col.g, col.b))
	body.material_override = m
	body.scale = Vector3.ONE * float(st.r)
	n.add_child(body)
	# Corona (kills) and heat band (burns): glowing shells, the corona bright
	# at its rim, the heat band a faint shimmer so its edge can be judged.
	if float(st.kill) > float(st.r):
		n.add_child(volume(float(st.kill), col.lerp(Color(1, 0.85, 0.6), 0.3), 0.55, {"edge": 1.2, "speed": 0.05, "noise_scale": 6.0}))
	if float(st.heat) > float(st.kill):
		n.add_child(volume(float(st.heat), col.lerp(Color(1.0, 0.6, 0.3), 0.5), 0.16, {"edge": 4.0, "speed": 0.03, "noise_scale": 4.0}))
	return n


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
				var hulk := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(rng.randf_range(20, 60), rng.randf_range(8, 20), rng.randf_range(40, 140))
				hulk.mesh = bm
				hulk.material_override = WorldArt.rock_material(Color(0.32, 0.3, 0.29))
				hulk.position = Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 0.3), rng.randf_range(-1, 1)) * f.radius * 0.8
				hulk.rotation = Vector3(rng.randf_range(-0.6, 0.6), rng.randf() * TAU, rng.randf_range(-0.6, 0.6))
				n.add_child(hulk)
			n.add_child(label("DERELICTS" + (" · drones?" if f.get("drones", false) else ""), Vector3(0, f.radius * 0.6 + 60.0, 0), Color(0.8, 0.78, 0.72)))
		"strangelet":
			n.add_child(volume(f.radius, Color(0.85, 0.55, 0.8), 0.45, {"cells": 9.0, "speed": 0.05, "seed": seed}))
			n.add_child(label("STRANGELETS", Vector3(0, f.radius * 0.5, 0), Color(1.0, 0.8, 0.95)))
		"dyson_plates":
			var mat := WorldArt.rock_material(Color(0.42, 0.4, 0.37))
			for pl in f.plates:
				var plate := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(pl.size, pl.size * 0.3, pl.size * 0.8)
				plate.mesh = bm
				plate.material_override = mat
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
			var sm := ShaderMaterial.new()
			sm.shader = CLOUD
			sm.set_shader_parameter("tint", col.lerp(Color(1.0, 0.85, 0.7), 0.4))
			sm.set_shader_parameter("density", 0.4)
			sm.set_shader_parameter("noise_scale", 5.0)
			sm.set_shader_parameter("speed", 0.4)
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
