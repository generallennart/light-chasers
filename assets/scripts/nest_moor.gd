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
const SITS := 1.2     # m: the middle of a dead hull over the face it lies on
const SHOWN := 1600.0   # m: farther off the rock alone says it
const POLL := 0.5

var arena: Node
var spot := Vector3.ZERO   # the nest's, in the world
var sys := -1
var _cables: MeshInstance3D
var _t := 0.0


## `at` and `rock` in the world.
## The stone's faces in its own place, turn and size: [faces, turn and size].
static func _skin_of(stone: Node3D) -> Array:
	var m := stone.find_children("*", "MeshInstance3D", true, false)
	if stone is MeshInstance3D:
		m = [stone]
	if m.is_empty():
		return []
	var tr := Transform3D()
	var q: Node = m[0]
	while q != stone:
		tr = (q as Node3D).transform * tr
		q = q.get_parent()
	return [(m[0] as MeshInstance3D).mesh.generate_triangle_mesh(), tr]


## Where the stone's face is that way from its middle, and which way it looks.
## The models are longer than wide: without this a hull hangs beside the stone.
static func _on(skin: Array, way: Vector3, r: float) -> Array:
	if not skin.is_empty():
		var back: Transform3D = skin[1].affine_inverse()
		var from := back * (way * r * 2.0)
		var hit: Dictionary = (skin[0] as TriangleMesh).intersect_ray(from, (back.basis * -way).normalized())
		if not hit.is_empty():
			var face: Vector3 = (back.basis.transposed() * (hit.normal as Vector3)).normalized()
			return [skin[1] * (hit.position as Vector3), face if face.dot(way) > 0.0 else -face]
	return [way * r * 0.85, way]


static func make(on: Node, nest_at: Vector3, rock_at: Vector3, r: float, turn: float, system: int, stone: Node3D) -> NestMoor:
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
	var skin := _skin_of(stone)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 4:
		var way: Vector3 = (side * [1.0, 1.0, -1.0, -1.0][k] + ahead * [1.0, -1.0, 1.0, -1.0][k]).normalized()
		_line(st, hub + way * 4.2 - up * 1.0, _on(skin, (way * 0.85 + up * 0.5).normalized(), r)[0] * 0.98)
	m._cables = _show(m, st)
	var dead := SurfaceTool.new()
	dead.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tied := SurfaceTool.new()
	tied.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in HULLS.size():
		var out: Vector3 = (side * (1.0 if k == 0 else -1.0) + up * (0.3 if k == 0 else -0.05) + ahead * (0.35 if k == 0 else 0.6)).normalized()
		var spot_on := _on(skin, out, r)
		out = spot_on[1]   # it lies as the stone lies there
		var along := out.cross(up).normalized().rotated(out, 0.5 - 1.3 * k)
		var lies := Transform3D(Basis(along, out, along.cross(out)).orthonormalized(), spot_on[0] + out * SITS)
		_dead_ship(dead, HULLS[k], lies, 40 + k)
		for e in [-1.0, 1.0]:
			_line(tied, lies * Vector3(e * 5.0, 1.2, 0), _on(skin, (spot_on[0] + along * e * r * 0.55).normalized(), r)[0] * 0.98)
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
