class_name OffLines
extends MultiMeshInstance3D
## Parts switched off from outside (ion, EMP): a thin cold line round each one
## that runs down with the time left. One draw call per ship; the node exists
## only from the first switch-off on. A hack is the same dark with the line in
## crawling dashes. The dark part itself is Art.set_off.

const PROUD := 0.02        # cells the line stands off the plating

static var _box: ArrayMesh
static var _mat: ShaderMaterial

var ship: Node
var _full := {}            # part -> seconds it had left when the line was whole


static func of(s: Node) -> OffLines:
	if s.has_meta("off_lines"):
		return s.get_meta("off_lines")
	var o := OffLines.new()
	o.name = "OffLines"
	o.ship = s
	o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _faces()
	mm.instance_count = s.types.size()
	for i in mm.instance_count:
		mm.set_instance_transform(i, _box_of(s, i))
		mm.set_instance_custom_data(i, Color(0, 0, 0, 0))
	o.multimesh = mm
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = preload("res://assets/shaders/off_line.gdshader")
	o.material_override = _mat
	s.set_meta("off_lines", o)
	s.add_child(o)
	return o


## How much of part i's line is left, 0 .. 1.
func left(i: int) -> float:
	return clampf(_secs(i) / _full[i], 0.0, 1.0) if _full.has(i) else 0.0


## Seconds until part i works again, whatever switched it off.
func _secs(i: int) -> float:
	var secs: float = ship.ion_t[i]
	for k in ship.hacks:
		if i in ship.hacks[k][5]:
			secs = maxf(secs, ship.hacks[k][6])
	return secs


## Part i was painted as switched off: start its line, or make it whole again
## when a second hit added time.
func mark(i: int) -> void:
	var secs := _secs(i)
	if secs > 0.0 and (not _full.has(i) or secs > float(_full[i]) or secs > left(i) * _full[i] + 0.3):
		_full[i] = secs
	set_process(true)


func _process(_dt: float) -> void:
	for i: int in _full.keys():
		if _secs(i) <= 0.0 or ship.hp[i] <= 0.0:
			_full.erase(i)
			multimesh.set_instance_custom_data(i, Color(0, 0, 0, 0))
		else:
			multimesh.set_instance_custom_data(i, Color(left(i), 1.0 if ship.ion_t[i] <= 0.0 else 0.0, 0, 0))
	visible = not _full.is_empty()
	# Seen from inside (cutaway) the lines belong to the OUTSIDE window only.
	layers = Clarity.LAYER_OUTSIDE if ship.get("_cutaway") != null and ship._cutaway != -999 else 1
	if _full.is_empty():
		set_process(false)


## Part i's outline in ship space: its cells, up to the top of its plating.
static func _box_of(s: Node, i: int) -> Transform3D:
	var part: Dictionary = s._parts[i]
	var half := Vector3(Art.native(s.types[i])) * 0.5
	var ab: AABB = part.body.mesh.get_aabb()
	var lo := ab.position.max(-half)
	var hi := ab.end.min(half)
	for a in [0, 2]:
		lo[a] = -half[a]
		hi[a] = half[a]
	lo -= Vector3.ONE * PROUD
	hi += Vector3.ONE * PROUD
	return s._meshes[i].transform.orthonormalized() * part.root.transform * part.holder.transform * Transform3D(Basis.from_scale(hi - lo), (lo + hi) * 0.5)


## A unit box whose six faces each run 0..1 in UV2.
static func _faces() -> ArrayMesh:
	if _box == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for f: Array in [[Vector3.UP, Vector3.RIGHT], [Vector3.DOWN, Vector3.LEFT], [Vector3.RIGHT, Vector3.UP],
				[Vector3.LEFT, Vector3.UP], [Vector3.BACK, Vector3.UP], [Vector3.FORWARD, Vector3.UP]]:
			var n: Vector3 = f[0]
			var u: Vector3 = f[1]
			var v := n.cross(u)
			for c: Vector2 in [Vector2(0, 0), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), Vector2(0, 1), Vector2(1, 1)]:
				st.set_normal(n)
				st.set_uv2(c)
				st.add_vertex(n * 0.5 + u * (c.x - 0.5) + v * (c.y - 0.5))
		_box = st.commit()
	return _box
