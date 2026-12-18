class_name CometTail
extends MeshInstance3D
## Keeps a comet's tail pointing away from its star as the comet moves
## (parent = the comet node, positioned system-local with the star at 0).
## Basis x = the whole tail; comet_tail.gdshader draws the ribbon from it.

const SEGS := 24

var feature: Dictionary


static func make(f: Dictionary) -> CometTail:
	var t := CometTail.new()
	t.feature = f
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SEGS:
		var u0 := float(i) / SEGS
		var u1 := float(i + 1) / SEGS
		var a := Vector3(u0, -1, 0)
		var b := Vector3(u1, -1, 0)
		var c := Vector3(u1, 1, 0)
		var d := Vector3(u0, 1, 0)
		for v in [a, b, c, a, c, d]:
			st.add_vertex(v)
	t.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/comet_tail.gdshader")
	m.set_shader_parameter("width_m", float(f.get("tail_w", 160.0)))
	t.material_override = m
	t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	t.extra_cull_margin = float(f.tail) + 1000.0
	t._aim()
	return t


func _process(_dt: float) -> void:
	_aim()


func _aim() -> void:
	var p: Vector3 = get_parent().position if get_parent() is Node3D else feature.get("pos", Vector3.ZERO)
	var back: Vector3 = preload("res://scripts/galaxy/galaxy_gen.gd").comet_back(feature, p)
	var side := back.cross(Vector3.UP)
	if side.length() < 0.01:
		side = back.cross(Vector3.RIGHT)
	side = side.normalized()
	transform = Transform3D(Basis(back * float(feature.tail), side, back.cross(side)), Vector3.ZERO)
