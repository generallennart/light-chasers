class_name TailInside
extends Node3D
## A world's tail from inside (QA 29 Dec: a fight in one stood before black
## sky): strands of gas all round that stream away from the world, and thin
## strokes racing past. Both follow the tail's cone (Gen.comet_tail_r), so
## they end where the tail does. Drawn only while a view is in or near it.
## Child of the world_tail's node, which sits at the world.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const STROKE := 110.0      # m, at rest
const STROKE_S := 0.03     # and this long a stretch of the way of a fast ship
const STROKE_MAX := 520.0

var feature: Dictionary
var _mats: Array = []
var _last := Vector3.INF
var _speed := Vector3.ZERO


static func make(f: Dictionary) -> TailInside:
	var t := TailInside.new()
	t.feature = f
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 24
	sm.rings = 12
	ball.mesh = sm
	t._add(ball, preload("res://assets/shaders/tail_wall.gdshader"))
	(ball.material_override as ShaderMaterial).render_priority = -20   # behind all other glow
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in [Vector3(0, -1, 0), Vector3(1, -1, 0), Vector3(1, 1, 0), Vector3(0, -1, 0), Vector3(1, 1, 0), Vector3(0, 1, 0)]:
		st.add_vertex(v)
	mm.mesh = st.commit()
	mm.instance_count = 160 if Quality.low() else 320
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in mm.instance_count:
		mm.set_instance_transform(i, Transform3D())
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	var many := MultiMeshInstance3D.new()
	many.multimesh = mm
	t._add(many, preload("res://assets/shaders/tail_streaks.gdshader"))
	t.visible = false
	return t


func _add(m: GeometryInstance3D, shader: Shader) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("len", float(feature.tail))
	mat.set_shader_parameter("w0", Gen.comet_tail_r(feature, 0.0))
	mat.set_shader_parameter("w1", Gen.comet_tail_r(feature, 1.0))
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.extra_cull_margin = float(feature.tail) * 4.0
	add_child(m)
	_mats.append(mat)


func _process(dt: float) -> void:
	var cam: Camera3D = PhenomenaArt.main_view(self).get("cam")
	if cam == null:
		cam = get_viewport().get_camera_3d()
	if cam == null or not get_parent() is Node3D:
		return
	var at: Vector3 = cam.global_position
	var head: Vector3 = get_parent().global_position
	visible = at.distance_to(head) < float(feature.tail) * 1.2
	if not visible:
		_last = Vector3.INF
		return
	var axis: Vector3 = Gen.comet_back(feature, get_parent().position)
	if _last != Vector3.INF and dt > 0.0:
		var v := (at - _last) / dt
		if v.length() < 60000.0:
			_speed = _speed.lerp(v, minf(1.0, dt * 6.0))
	_last = at
	var by: Vector3 = axis * STROKE + _speed * STROKE_S
	for m: ShaderMaterial in _mats:
		m.set_shader_parameter("head", head)
		m.set_shader_parameter("axis", axis)
	(_mats[1] as ShaderMaterial).set_shader_parameter("stroke", by.limit_length(STROKE_MAX))
