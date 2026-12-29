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

const STAR_GLOW := Color(1.0, 0.72, 0.45)   # through kilometres of brown dust any star is warm

var ring: Dictionary = {}

static var whole := false   # for measuring: look everywhere, also where nothing can be


## `sys` (the system) only for a belt: its star and worlds, whose light drowns
## the rocks in front of them.
static func make(f: Dictionary, seed: int, sys := {}) -> RingField:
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
		av.append(Vector4(float(a[0]), float(a[1]), float(a[2]), float(a[3]) if a.size() > 3 else 0.0))
		shift = maxf(shift, absf(float(a[2])))
	while av.size() < 8:
		av.append(Vector4.ZERO)
	m.set_shader_parameter("arc_n", mini(arcs.size(), 8))
	m.set_shader_parameter("arc_data", av)
	m.set_shader_parameter("shift_max", shift)
	if f.has("split"):
		var c: Dictionary = f.split
		m.set_shader_parameter("split", 1.0)
		m.set_shader_parameter("split_way", Vector4(c.dir.x, c.dir.z, float(c.off), float(c.bow)))
		m.set_shader_parameter("split_funnel", BeltField.SPLIT_FUNNEL)
		m.set_shader_parameter("split_gap", Vector4(float(c.along), float(c.open), float(c.body) * 0.85, (c.at as Vector3).dot(c.dir)))
		m.set_shader_parameter("shift_max", float(f.radius) * 0.6)   # rock as far as anybody may fly
	if f.has("trio"):
		var c: Dictionary = f.trio
		m.set_shader_parameter("trio", Vector4(float(c.turn), float(c.at), float(c.r), float(c.band)))
		m.set_shader_parameter("trio_dip", Vector3(c.dip[0], c.dip[1], c.dip[2]))
		m.set_shader_parameter("shift_max", maxf(0.0, float((c.dip as Array).max()) + float(c.band) - float(f.radius)))
	if f.get("disc_ring", false):
		m.set_shader_parameter("glow", STAR_GLOW)
	else:
		# An asteroid belt: a fence with gates, not a wall with a door (vision
		# 23 Dec). Grey stone, hardly any dust, thinning out to both edges, so
		# the star and the far side show through between the rocks.
		m.set_shader_parameter("loose", 1.0)
		m.set_shader_parameter("arc_soft", BeltField.ARC_SOFT)
		m.set_shader_parameter("core_h", BeltField.CORE_H)
		m.set_shader_parameter("edge_k", BeltField.EDGE_K)
		var bodies := PackedVector4Array()
		if not sys.is_empty():
			bodies.append(Vector4(0, 0, 0, float(GalaxyGen.star_of(sys).r) * 2.6))
			for p in sys.get("planets", []):
				if bodies.size() < 6 and float(p[1]) > 1500.0:
					bodies.append(Vector4(p[0].x, p[0].y, p[0].z, float(p[1]) * 2.6))
		m.set_shader_parameter("body_n", bodies.size())
		while bodies.size() < 6:
			bodies.append(Vector4.ZERO)
		m.set_shader_parameter("body", bodies)
		m.set_shader_parameter("tint", BELT_STONE)
		m.set_shader_parameter("fill", BELT_FILL)
		m.set_shader_parameter("dust_col", Color(0.44, 0.44, 0.45))
		m.set_shader_parameter("dust_k", 0.0004)
		if f.get("torn", false) or f.has("split"):   # a broken world: warmer and thicker than old rock
			m.set_shader_parameter("dust_col", Color(0.62, 0.43, 0.29))
			m.set_shader_parameter("dust_k", 0.0007)
			m.set_shader_parameter("haze_max", 0.5)
			m.set_shader_parameter("arc_soft", BeltField.ARC_SOFT * 4.0)
	n.set_meta("free", free_of(f, cell))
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
	# A rock ring is seen from as far out as a ship may go (Galaxy.EDGE_STOP).
	var reach := maxf(float(ring.radius) + 70000.0, float(ring.radius) * 3.0) if ring.get("disc_ring", false) else float(ring.radius) + 70000.0
	var near := Vector2(lc.x, lc.z).length() < reach and absf(lc.y) < BeltField.half_h(ring) + 70000.0
	visible = near
	if not near:
		return
	var m := material_override as ShaderMaterial
	m.set_shader_parameter("ring_origin", par.global_position)
	m.set_shader_parameter("free_r", 0.0 if whole else get_meta("free", 0.0))
	var disc: bool = ring.get("disc_ring", false)   # a belt's haze is thinner: fewer steps do
	m.set_shader_parameter("steps", (18 if disc else 15) if Quality.low() else 44)
	m.set_shader_parameter("dust_steps", (6 if disc else 9 if ring.has("trio") else 4) if Quality.low() else 12)   # (an orange dwarf's bands are thinner than a belt)
	m.set_shader_parameter("fine", 0 if Quality.low() else 1)
	var vh: float = float(mv.get("rect", Rect2(0, 0, 1280, 720)).size.y) if mv.has("rect") else 720.0
	m.set_shader_parameter("px_rad", 2.0 * tan(deg_to_rad(cam.fov) * 0.5) / maxf(vh, 1.0))
	global_transform = Transform3D(Basis().scaled(Vector3.ONE * START), cam.global_position)


## How far from the middle no rock and no dust can be, whatever the angle (m).
## The shader looks for nothing there. A cell's corner may stand in while its rock
## stands out, hence the margin. A bank from rim to rim has no empty middle,
## and an orange dwarf's clusters stand where they like.
static func free_of(f: Dictionary, cell: float) -> float:
	if f.has("split") or f.has("trio"):
		return 0.0
	var mid := 0.5 * (float(f.inner) + float(f.radius))
	var half := 0.5 * (float(f.radius) - float(f.inner))
	var r := float(f.inner)
	for a in f.get("arcs", []):
		r = minf(r, mid - half * maxf(1.0, float(a[3]) if a.size() > 3 else 1.0) - absf(float(a[2])))
	return maxf(r - 2.0 * cell, 0.0)
