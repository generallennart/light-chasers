class_name LineGhost
## The outline of an outside machine, for somebody who walks inside the opened
## ship: the saw's disc or the grinder's hood, built to be seen from 200 m,
## would fill the view from 5 m. Lines only, so the room behind stays readable;
## they stand where the thing stands and turn while it turns (vision 24 Dec).

const STEEL := Color(0.62, 0.7, 0.8, 0.5)
const RED := Color(1.0, 0.36, 0.28, 0.6)


## Straight lines as thin bars in one mesh: [[from, to], ...], thick in metres.
static func mesh(lines: Array, thick: float) -> ArrayMesh:
	var bar := BoxMesh.new()
	bar.size = Vector3(1, 1, 1)
	var st := SurfaceTool.new()
	for l: Array in lines:
		var way: Vector3 = l[1] - l[0]
		if way.length() < 0.001:
			continue
		var z := way.normalized()
		var x := z.cross(Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT).normalized()
		st.append_from(bar, 0, Transform3D(Basis(x * thick, z.cross(x) * thick, z * (way.length() + thick)), (Vector3(l[0]) + l[1]) * 0.5))
	return st.commit()


static func closed(points: Array) -> Array:
	var out := []
	for k in points.size():
		out.append([points[k], points[(k + 1) % points.size()]])
	return out


static func node(on: Node3D, m: Mesh, col: Color) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = m
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.visible = false
	n.set_meta("ghost", true)
	on.add_child(n)
	return n


## The ship was opened or closed: the machine itself goes to the layer only the
## OUTSIDE window sees, its outline takes its place.
static func swap(on: Node, inside: bool) -> void:
	for c in on.get_children():
		if c.has_meta("ghost"):
			(c as Node3D).visible = inside
			continue
		if c is VisualInstance3D:
			(c as VisualInstance3D).layers = Clarity.LAYER_OUTSIDE if inside else 1
		swap(c, inside)
