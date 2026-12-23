class_name RingField
extends MeshInstance3D
## Protoplanetary rock ring past the real boulders (vision r2): a sphere round
## the main camera at START (where BeltBoulders' real rocks end), drawn by
## ring_field.gdshader as a deep field of separate rocks + dust. Nothing
## nearer than START is painted. Child of the belt node (ring centre).
## A standing asteroid belt uses the same field, loose and grey.

const START := 3000.0       # = BeltBoulders.REACH
const BELT_STONE := Color(0.50, 0.49, 0.47)
const BELT_FILL := Color(0.085, 0.084, 0.084)   # BeltBoulders gives the real ones the same

var ring: Dictionary = {}


static func make(f: Dictionary, seed: int) -> RingField:
	var n := RingField.new()
	n.name = "RingField"
	n.ring = f
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 24
	sm.rings = 12
	n.mesh = sm
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/ring_field.gdshader")
	m.set_shader_parameter("inner", float(f.inner))
	m.set_shader_parameter("outer", float(f.radius))
	m.set_shader_parameter("half_h", BeltField.half_h(f))
	m.set_shader_parameter("start", START)
	var cell := 300.0
	m.set_shader_parameter("cell", cell)
	# Same rocks as BeltField's real ones: sizes and (full-clump) density.
	m.set_shader_parameter("occ", clampf(BeltField.density * pow(cell / 1000.0, 3.0), 0.05, 0.95))
	m.set_shader_parameter("r_min", BeltField.R_MIN)
	m.set_shader_parameter("r_max", BeltField.R_MAX)
	m.set_shader_parameter("seed", float(seed % 997) * 0.013)
	m.set_shader_parameter("steps", 28 if Quality.low() else 48)
	m.set_shader_parameter("dust_steps", 8 if Quality.low() else 14)
	var arcs: Array = f.get("arcs", [])
	var av := PackedVector4Array()
	var shift := 0.0
	for a in arcs:
		av.append(Vector4(float(a[0]), float(a[1]), float(a[2]), 0.0))
		shift = maxf(shift, absf(float(a[2])))
	while av.size() < 8:
		av.append(Vector4.ZERO)
	m.set_shader_parameter("arc_n", mini(arcs.size(), 8))
	m.set_shader_parameter("arc_data", av)
	m.set_shader_parameter("shift_max", shift)
	if not f.get("disc_ring", false):
		# An asteroid belt: a fence with gates, not a wall with a door (vision
		# 23 Dec). Grey stone, hardly any dust, thinning out to both edges, so
		# the star and the far side show through between the rocks.
		m.set_shader_parameter("loose", 1.0)
		m.set_shader_parameter("tint", BELT_STONE)
		m.set_shader_parameter("fill", BELT_FILL)
		m.set_shader_parameter("dust_col", Color(0.25, 0.25, 0.255))
		m.set_shader_parameter("dust_k", 0.00004)
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.layers = Clarity.LAYER_FAR
	n.extra_cull_margin = 16384.0
	return n


func _process(_dt: float) -> void:
	var mv := PhenomenaArt.main_view(self)
	var cam: Camera3D = mv.get("cam", get_viewport().get_camera_3d())
	if cam == null or ring.is_empty():
		return
	var par := get_parent() as Node3D
	var lc := par.to_local(cam.global_position)
	var near := Vector2(lc.x, lc.z).length() < float(ring.radius) + 70000.0 and absf(lc.y) < BeltField.half_h(ring) + 70000.0
	visible = near
	if not near:
		return
	var m := material_override as ShaderMaterial
	m.set_shader_parameter("ring_origin", par.global_position)
	m.set_shader_parameter("steps", 18 if Quality.low() else 44)
	m.set_shader_parameter("dust_steps", 6 if Quality.low() else 12)
	m.set_shader_parameter("fine", 0 if Quality.low() else 1)
	var vh: float = float(mv.get("rect", Rect2(0, 0, 1280, 720)).size.y) if mv.has("rect") else 720.0
	m.set_shader_parameter("px_rad", 2.0 * tan(deg_to_rad(cam.fov) * 0.5) / maxf(vh, 1.0))
	global_transform = Transform3D(Basis().scaled(Vector3.ONE * START), cam.global_position)
