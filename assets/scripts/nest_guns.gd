class_name NestGuns
## The heavy guns of a pirate nest: two long tubes of light bare steel each, well
## past its bow, so that a pilot sees from 900 m, in grey too, which end to stay
## away from (vision, 28 Dec 2026). The nest alone has them; it is a look, the
## guns shoot like every heavy laser M. In cell units, looking along -Z.

const TIP := -3.1        # where a tube ends: 1.6 cells past the hull
const ROOT := -0.35
const SIDE := 0.24       # from the middle to each tube
const THICK := 0.13
const COLLAR := 0.2      # the muzzle's

static var _steel: StandardMaterial3D = null


static func wants(design: Dictionary, type: String) -> bool:
	return design.get("pirate", false) and design.get("base", false) and type == "laser_m"


static func tubes() -> Node3D:
	var out := Node3D.new()
	out.name = "LongBarrels"
	for side in [-1.0, 1.0]:
		_tube(out, side * SIDE, ROOT, TIP, THICK)
		_tube(out, side * SIDE, TIP + 0.45, TIP - 0.05, COLLAR)
	return out


static func _tube(out: Node3D, x: float, from: float, to: float, r: float) -> void:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = from - to
	m.radial_segments = 10
	m.rings = 0
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = _paint()
	n.rotation.x = PI * 0.5
	n.position = Vector3(x, 0.2, (from + to) * 0.5)
	out.add_child(n)


static func _paint() -> StandardMaterial3D:
	if _steel == null:
		_steel = StandardMaterial3D.new()
		_steel.albedo_color = Color(0.93, 0.94, 0.95)
		_steel.metallic = 0.2
		_steel.roughness = 0.45
		_steel.emission_enabled = true   # readable on its dark side as well
		_steel.emission = Color(0.34, 0.35, 0.36)
	return _steel
