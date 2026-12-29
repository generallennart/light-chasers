class_name CoreArt
## The match Core where one meets it (vision, 30 Dec: one crystal everywhere, the
## same the carrier wears, CrewProps.core_pack): in its cradle, strapped down, adrift.
## None of them has a lamp of its own: nothing shines through a wall or a roof, so
## from outside a full vault looks like an empty one. Models: make_props.py.

const HALO := preload("res://assets/shaders/core_halo.gdshader")
const CRYSTAL := preload("res://assets/shaders/core_crystal.gdshader")
const TURN := 0.2   # rad/s of a loose one
const FAR_LEFT := 0.35   # of a loose one's light from 700 m on: a pale point among others, no lamp


## A team's own place in its vault, 0.66 m square and 1.6 m tall, back to the wall (-z).
## Not full: its claws stand open and the plate behind shows the crystal's black outline.
static func cradle(team: int, full: bool) -> Node3D:
	var n := Art.prop("core_cradle" if full else "core_cradle_empty", Clarity.hull(team))
	sign_on(n, team, Transform3D(Basis(Vector3.RIGHT, -PI / 4.0), Vector3(0, 0.187, 0.307)), 0.178)
	if full:
		_stone(n, Vector3(0, 0.27, -0.02))
	else:
		_hollow(n)
	return n


## The missing crystal's outline on the back plate, black whatever lamp shines on it.
static func _hollow(n: Node3D) -> void:
	var v := PackedVector3Array()
	for p: Vector2 in [Vector2(0, 0.24), Vector2(-0.3, 0.66), Vector2(-0.3, 0.86), Vector2(0, 1.48), Vector2(0.3, 0.86), Vector2(0.3, 0.66)]:
		v.append(Vector3(p.x, p.y, -0.262))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 5, 1, 2, 5, 2, 4, 5, 2, 3, 4])
	var h := MeshInstance3D.new()
	h.mesh = ArrayMesh.new()
	(h.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.01, 0.01, 0.015)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	h.material_override = m
	h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(h)


## A Core of `team` on a floor that is not its own: aboard a ship, or stolen, in another's
## vault. 0.66 m square.
static func strapped(team: int) -> Node3D:
	var n := Art.prop("core_straps", Clarity.hull(team))
	sign_on(n, team, Transform3D(Basis(Vector3.RIGHT, -PI / 4.0), Vector3(0, 0.157, 0.347)), 0.153)
	_stone(n, Vector3(0, 0.12, 0))
	return n


## Adrift: 6 m tall round its middle, it turns slowly. Its soft light ends 5 m off and does
## not grow with the distance: found when one is there, no beacon.
static func loose(team: int) -> Node3D:
	var n := Turning.new()
	var body := Art.prop("core_loose", Clarity.hull(team))
	(body.get_node("core_loose__g") as MeshInstance3D).material_override = _crystal(FAR_LEFT)
	n.add_child(body)
	for a in 3:
		var t := Basis(Vector3.UP, TAU * a / 3.0)
		sign_on(n, team, Transform3D(t, t * Vector3(0, -0.484, 1.69)), 0.72)
	_halo(n, Vector3.ZERO, 11.0, FAR_LEFT)
	return n


static func _stone(n: Node3D, at: Vector3) -> void:
	var s := Art.prop("core_stone")
	(s.get_node("core_stone__g") as MeshInstance3D).material_override = _crystal()
	s.position = at
	n.add_child(s)
	_halo(n, at + Vector3(0, 0.6, 0), 1.7)


static func _crystal(far_left := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = CRYSTAL
	m.set_shader_parameter("far_left", far_left)
	return m


static func _halo(n: Node3D, at: Vector3, wide: float, far_left := 1.0) -> void:
	var h := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE   # the shader sizes it
	h.mesh = q
	h.position = at
	var m := ShaderMaterial.new()
	m.shader = HALO
	m.set_shader_parameter("size", wide)
	m.set_shader_parameter("least", 0.0)
	m.set_shader_parameter("far_left", far_left)
	h.material_override = m
	h.custom_aabb = AABB(Vector3.ONE * -wide, Vector3.ONE * 2.0 * wide)
	h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(h)


## The team's sign on a dark round of radius `r`, facing +z of `at`: round = whose,
## square = which room (vision, 29 Dec).
static func sign_on(n: Node3D, team: int, at: Transform3D, r: float) -> void:
	var fit := TeamSign.fit(team % 4)
	var disc := CylinderMesh.new()
	disc.top_radius = r
	disc.bottom_radius = r
	disc.height = r * 0.02
	disc.radial_segments = 24
	disc.rings = 1
	for k in 2:
		var s := MeshInstance3D.new()
		s.mesh = disc if k == 0 else TeamSign.mesh(team % 4, r * fit[1])
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = TeamSign.DARK if k == 0 else TeamSign.PALE
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		s.material_override = m
		s.transform = at * (Transform3D(Basis(Vector3.RIGHT, PI / 2.0), Vector3.ZERO) if k == 0 else Transform3D(Basis.IDENTITY, Vector3(-fit[0].x * fit[1], fit[0].y * fit[1], 0.04) * r))
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(s)


class Turning extends Node3D:
	func _process(delta: float) -> void:
		rotate_object_local(Vector3.UP, TURN * delta)
