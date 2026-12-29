class_name CoreArt
## The match Core where one meets it (vision, 30 Dec: one crystal everywhere, the
## same the carrier wears, CrewProps.core_pack): in its cradle, strapped down, adrift.
## None of them has a lamp of its own: nothing shines through a wall or a roof, so
## from outside a full vault looks like an empty one. Models: make_props.py.

const HALO := preload("res://assets/shaders/core_halo.gdshader")
const CRYSTAL := preload("res://assets/shaders/core_crystal.gdshader")
const TURN := 0.2   # rad/s of a loose one


## A team's own place in its vault, 0.66 m square and 1.6 m tall, back to the wall (-z).
## Not full: its claws stand open and the plate behind shows the crystal's black outline.
static func cradle(team: int, full: bool) -> Node3D:
	var n := Art.prop("core_cradle" if full else "core_cradle_empty", Clarity.hull(team))
	_sign(n, team, Transform3D(Basis(Vector3.RIGHT, -PI / 4.0), Vector3(0, 0.2, 0.32)), 0.125)
	if full:
		_stone(n, Vector3(0, 0.27, -0.02))
	return n


## A Core of `team` on a floor that is not its own: aboard a ship, or stolen, in another's
## vault. 0.66 m square.
static func strapped(team: int) -> Node3D:
	var n := Art.prop("core_straps", Clarity.hull(team))
	_sign(n, team, Transform3D(Basis(Vector3.RIGHT, -PI / 4.0), Vector3(0, 0.17, 0.36)), 0.11)
	_stone(n, Vector3(0, 0.12, 0))
	return n


## Adrift: 6 m tall round its middle, it turns slowly. Its soft light ends 5 m off and does
## not grow with the distance: found when one is there, no beacon.
static func loose(team: int) -> Node3D:
	var n := Turning.new()
	var body := Art.prop("core_loose", Clarity.hull(team))
	(body.get_node("core_loose__g") as MeshInstance3D).material_override = _crystal()
	n.add_child(body)
	for a in 3:
		var t := Basis(Vector3.UP, TAU * a / 3.0)
		_sign(n, team, Transform3D(t, t * Vector3(0, -0.484, 1.735)), 0.5)
	_halo(n, Vector3.ZERO, 11.0)
	return n


static func _stone(n: Node3D, at: Vector3) -> void:
	var s := Art.prop("core_stone")
	(s.get_node("core_stone__g") as MeshInstance3D).material_override = _crystal()
	s.position = at
	n.add_child(s)
	_halo(n, at + Vector3(0, 0.6, 0), 1.7)


static func _crystal() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = CRYSTAL
	return m


static func _halo(n: Node3D, at: Vector3, wide: float) -> void:
	var h := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE   # the shader sizes it
	h.mesh = q
	h.position = at
	var m := ShaderMaterial.new()
	m.shader = HALO
	m.set_shader_parameter("size", wide)
	m.set_shader_parameter("least", 0.0)
	h.material_override = m
	h.custom_aabb = AABB(Vector3.ONE * -wide, Vector3.ONE * 2.0 * wide)
	h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(h)


static func _sign(n: Node3D, team: int, at: Transform3D, r: float) -> void:
	var s := MeshInstance3D.new()
	s.mesh = TeamSign.mesh(team % 4, r)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = TeamSign.PALE
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	s.material_override = m
	s.transform = at
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(s)


class Turning extends Node3D:
	func _process(delta: float) -> void:
		rotate_object_local(Vector3.UP, TURN * delta)
