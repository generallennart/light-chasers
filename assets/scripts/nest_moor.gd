class_name NestMoor
extends Node3D
## The cables that moor a pirate nest to its rock (NestRock), and two dead ships
## lashed to the stone: burnt, holed, without lamps, names or anything to take.
## They lie so close to the rock that it stops what is shot at them, at its sides:
## never behind the nest, where a pilot comes in (weapons, 29 Dec).
## Two meshes, two draws. When the nest is gone its cables are gone too.

const HULLS := ["Dart", "Mosquito"]
const CELL := 2.0
const CABLE := 0.16     # half its thickness, m
const SHOWN := 1600.0   # m: farther off the rock alone says it
const POLL := 0.5

var arena: Node
var spot := Vector3.ZERO   # the nest's, in the world
var sys := -1
var _cables: MeshInstance3D
var _t := 0.0


## `at` and `rock` in the world.
static func make(on: Node, nest_at: Vector3, rock_at: Vector3, r: float, turn: float, system: int) -> NestMoor:
	var m := NestMoor.new()
	m.name = "NestMoor"
	m.arena = on
	m.spot = nest_at
	m.sys = system
	m.position = rock_at
	var up := (nest_at - rock_at).normalized()
	var stands := Basis(Vector3.UP, turn)   # as the nest does
	var side := stands.x
	var ahead := -stands.z
	var hub := nest_at - rock_at
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 4:
		var way: Vector3 = (side * [1.0, 1.0, -1.0, -1.0][k] + ahead * [1.0, -1.0, 1.0, -1.0][k]).normalized()
		_line(st, hub + way * 4.2 - up * 1.0, (way * 0.85 + up * 0.5).normalized() * r * 0.8)
	m._cables = _show(m, st)
	var dead := SurfaceTool.new()
	dead.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tied := SurfaceTool.new()
	tied.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in HULLS.size():
		var out: Vector3 = (side * (1.0 if k == 0 else -1.0) + up * (0.3 if k == 0 else -0.05) + ahead * (0.35 if k == 0 else 0.6)).normalized()
		var along := out.cross(up).normalized().rotated(out, 0.5 - 1.3 * k)
		var lies := Transform3D(Basis(along, out, along.cross(out)).orthonormalized(), out * r * 0.93)
		_dead_ship(dead, HULLS[k], lies, 40 + k)
		for e in [-1.0, 1.0]:
			_line(tied, lies * Vector3(e * 5.0, 1.2, 0), (out + along * e * 0.62).normalized() * r * 0.8)
	_show(m, tied)
	var wreck := MeshInstance3D.new()
	wreck.mesh = dead.commit()
	wreck.material_override = HulkLook._char_mat(1)
	wreck.visibility_range_end = SHOWN
	m.add_child(wreck)
	return m


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0 or not is_visible_in_tree():
		return
	_t = POLL
	_cables.visible = arena.ships.values().any(func(s: Node) -> bool:
		return s.alive and s.design.get("pirate", false) and s.design.get("base", false) and int(s.system) == sys and s.global_position.distance_to(spot) < 20.0)


static func _show(on: Node3D, st: SurfaceTool) -> MeshInstance3D:
	st.generate_normals()
	var n := MeshInstance3D.new()
	n.mesh = st.commit()
	n.material_override = _steel()
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.visibility_range_end = SHOWN
	on.add_child(n)
	return n


## Three sides are enough for a cable.
static func _line(st: SurfaceTool, a: Vector3, b: Vector3) -> void:
	var d := (b - a).normalized()
	var u := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := d.cross(u)
	st.set_smooth_group(0)
	for k in 3:
		var p := (u * cos(TAU * k / 3.0) + v * sin(TAU * k / 3.0)) * CABLE
		var q := (u * cos(TAU * (k + 1) / 3.0) + v * sin(TAU * (k + 1) / 3.0)) * CABLE
		for w: Vector3 in [a + p, b + p, b + q, a + p, b + q, a + q]:
			st.add_vertex(w)


static var _paint: StandardMaterial3D
static func _steel() -> StandardMaterial3D:
	if _paint == null:
		_paint = StandardMaterial3D.new()
		_paint.albedo_color = Color(0.62, 0.63, 0.64)
		_paint.roughness = 0.6
		_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _paint


## The plates of a design with a third of its cells torn out, cut open at the bow.
static func _dead_ship(st: SurfaceTool, design: String, lies: Transform3D, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var owner := {}
	for c: Array in DesignLib.get_design(design).cells:
		if rng.randf() > 0.3:
			owner[Vector3i(int(c[1]), int(c[2]), int(c[3]))] = 0
	for c: Vector3i in owner:
		for mesh: Mesh in HullSkin.meshes("hull", HullSkin.mask_at(c, owner, func(_o: int) -> String: return "hull"), 0):
			if mesh != null and mesh.get_surface_count() > 0:
				st.append_from(mesh, 0, lies * Transform3D(Basis.from_scale(Vector3.ONE * CELL), Vector3(c) * CELL))
