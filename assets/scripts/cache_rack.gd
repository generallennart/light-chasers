class_name CacheRack
extends Node3D
## What a cache of goods hangs round (specs/finds-look-plan.md, passed by vision
## 29 Dec): an open cargo rack somebody left behind. It looks solid, so it is
## solid: it stands in the map's list of rocks, without ore. While goods are
## left two steady pale lamps burn on it; when the last piece is taken they go
## out, so from afar one sees whether somebody was here first. No label.

const R := 7.0          # m, the ball that ships and shots meet
const HALF := 5.5       # m, half the frame's width and depth
const TALL := 7.5       # m, half its height
const BEAM := 0.32      # m, half a beam's thickness
const POLL := 0.5       # s
const LAMP := Color(1.0, 0.965, 0.90)

var arena: Node
var spot := Vector3.ZERO     # where the cache was laid: the rack itself may be towed off
var lit := false
var _lamps: MeshInstance3D
var _t := 0.0

static var _steel: StandardMaterial3D
static var _light: StandardMaterial3D


## Once a system, before its rocks are built, on every machine alike.
static func add(s: Dictionary) -> void:
	if s.has("racks"):
		return
	s["racks"] = true
	for f: Dictionary in s.get("finds", []):
		if f.kind == "cache":
			s.rocks.append([f.pos, R, "", 0.0, "small", -1, "rack", {}])


## How the rack laid at a place hangs there: FindBody asks too.
static func turn(at: Vector3) -> Vector3:
	return Vector3(0.28, float(posmod(hash(Vector3i(at.round())), 628)) / 100.0, 0.18)


static func make(on: Node, at: Vector3) -> CacheRack:
	var c := CacheRack.new()
	c.name = "CacheRack"
	c.arena = on
	c.spot = at
	c.rotation = turn(at)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a: float in [-1.0, 1.0]:
		for b: float in [-1.0, 1.0]:
			_beam(st, Vector3(a * HALF, 0, b * HALF), Vector3(BEAM * 1.5, TALL, BEAM * 1.5))
	for y: float in [-1.0, -0.33, 0.33, 1.0]:
		for a: float in [-1.0, 1.0]:
			_beam(st, Vector3(a * HALF, y * TALL, 0), Vector3(BEAM, BEAM, HALF))
			_beam(st, Vector3(0, y * TALL, a * HALF), Vector3(HALF, BEAM, BEAM))
		# The shelf: slats, so one sees that nothing lies on it.
		for k: float in [-0.5, 0.0, 0.5]:
			_beam(st, Vector3(k * HALF, y * TALL, 0), Vector3(BEAM * 0.7, BEAM * 0.6, HALF))
	c.add_child(_part(st, _metal()))
	var lamps := SurfaceTool.new()
	lamps.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a: float in [-1.0, 1.0]:
		_beam(lamps, Vector3(a * HALF, a * (TALL + 0.7), a * HALF), Vector3(0.55, 0.45, 0.55))
	c._lamps = _part(lamps, _shine())
	c._lamps.visible = false
	c.add_child(c._lamps)
	return c


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = POLL
	var econ: Node = arena.get("economy") if is_instance_valid(arena) else null
	lit = false
	if econ != null and econ.get("view") != null:
		for f: Array in econ.view.snap.get("finds", []):
			if f[0] == "cache" and (f[1] as Vector3).distance_to(spot) < 2.0:
				lit = true
	_lamps.visible = lit


static func _beam(st: SurfaceTool, at: Vector3, half: Vector3) -> void:
	var b := BoxMesh.new()
	b.size = half * 2.0
	st.append_from(b, 0, Transform3D(Basis.IDENTITY, at))


static func _part(st: SurfaceTool, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi


static func _metal() -> StandardMaterial3D:
	if _steel == null:
		_steel = StandardMaterial3D.new()
		_steel.albedo_color = Color(0.60, 0.61, 0.62)
		_steel.roughness = 0.7
		_steel.metallic = 0.1
		_steel.emission_enabled = true
		_steel.emission = Color("d8d4c8")
		_steel.emission_energy_multiplier = 0.05
	return _steel


static func _shine() -> StandardMaterial3D:
	if _light == null:
		_light = StandardMaterial3D.new()
		_light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_light.albedo_color = LAMP
	return _light
