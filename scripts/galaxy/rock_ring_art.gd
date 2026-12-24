class_name RockRingArt
extends Node3D
## The picture of a white hole's thrown rock (RockRing): a wall of tumbling
## boulders in a glowing sheet of dust, running outward. Boulders and dust lie
## exactly where the rule takes hold; the gaps are empty in both.

const DUST := preload("res://assets/shaders/rock_ring_dust.gdshader")
const ROCK := preload("res://assets/shaders/rock_ring_rock.gdshader")
const ROCKS := 2600
const ROCKS_LOW := 1100

var t0 := 0.0
var _mats: Array = []


## Every ring of this system that is on its way (called each frame).
static func show_in(root: Node3D, s: Dictionary, t: float) -> void:
	var now := {}
	for f in RockRing.fronts(s, t):
		now[roundi(float(f[0]) * 10.0)] = f
	for c in root.get_children():
		if c is RockRingArt:
			var key := roundi(c.t0 * 10.0)
			if now.has(key):
				c._place(s, float(now[key][1]), t)
				now.erase(key)
			else:
				c.queue_free()
	for key in now:
		var n := make(s, float(now[key][0]))
		root.add_child(n)
		n._place(s, float(now[key][1]), t)


static func make(s: Dictionary, at: float) -> RockRingArt:
	var n := RockRingArt.new()
	n.name = "RockRing"
	n.t0 = at
	var gaps := RockRing.gaps(s, at)
	var R := GalaxyGen.radius_of(s)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(s.id), roundi(at * 10.0)])
	var mesh := SphereMesh.new()
	mesh.radial_segments = 7
	mesh.rings = 3
	mesh.radius = 1.0
	mesh.height = 2.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = ROCKS_LOW if Quality.low() else ROCKS
	for k in mm.instance_count:
		var a := rng.randf() * TAU
		while gaps.any(func(g): return absf(angle_difference(a, g)) < RockRing.GAP):
			a = rng.randf() * TAU
		var size := 22.0 + 170.0 * pow(rng.randf(), 3.0)
		mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3(size, size * rng.randf_range(0.55, 0.9), size * rng.randf_range(0.6, 1.0))), Vector3.ZERO))
		# angle, how deep in the ring, how high, its own tumble
		var y := rng.randfn(0.0, 0.33)
		mm.set_instance_custom_data(k, Color(a / TAU, clampf(rng.randfn(0.5, 0.2), 0.0, 1.0), clampf(y * 0.5 + 0.5, 0.0, 1.0), rng.randf()))
	mm.custom_aabb = AABB(-Vector3.ONE * R, Vector3.ONE * R * 2.0)
	var rocks := MultiMeshInstance3D.new()
	rocks.multimesh = mm
	rocks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n._add(rocks, ROCK, gaps)
	var tube := CylinderMesh.new()
	tube.top_radius = 1.0
	tube.bottom_radius = 1.0
	tube.height = 2.0
	tube.cap_top = false
	tube.cap_bottom = false
	tube.radial_segments = 96
	tube.rings = 8
	tube.custom_aabb = AABB(-Vector3.ONE * R, Vector3.ONE * R * 2.0)
	var dust := MeshInstance3D.new()
	dust.mesh = tube
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dust.sorting_offset = 2.0e7   # over the hole and everything the hole bends, always
	n._add(dust, DUST, gaps)
	return n


func _add(mi: GeometryInstance3D, shader: Shader, gaps: Array) -> void:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("gaps", Vector3(gaps[0], gaps[1], gaps[2]))
	m.set_shader_parameter("gap", RockRing.GAP)
	m.set_shader_parameter("deep", RockRing.THICK)
	mi.material_override = m
	_mats.append(m)
	add_child(mi)


func _place(s: Dictionary, r: float, t: float) -> void:
	var R := GalaxyGen.radius_of(s)
	# Low at the hole, as high as the rule out where ships are; it falls apart
	# at the end.
	var high := minf(r * 0.5, R * RockRing.HALF_H)
	for m: ShaderMaterial in _mats:
		m.set_shader_parameter("radius", r)
		m.set_shader_parameter("high", high)
		m.set_shader_parameter("t", t - t0)
		m.set_shader_parameter("life", 1.0 - smoothstep(RockRing.END - 0.05, RockRing.END, r / R))
