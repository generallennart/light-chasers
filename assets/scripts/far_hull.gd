class_name FarHull
extends MultiMeshInstance3D
## A ship's plating seen from afar. On Graphics Low and Medium the trim meshes
## of every part stop drawing past Quality.detail_range(). Those meshes hold
## the side walls and the frame round each top plate, so without a stand-in a
## ship at fight range fell apart into loose tiles. This is the stand-in: one
## plain box per part, all in one draw call, in the ship's bare-metal colour.
## The ship calls mark(i) whenever part i is repainted.

const UNIT := 0.6           # the shade of HullSkin's metal plates
const TOP_GAP := 0.06       # cells the box stays under the painted top plate

var ship: Node
var _boxes: Array[Transform3D] = []
var _dirty := {}

static var _box: ArrayMesh
static var _mat: StandardMaterial3D


static func make(s: Node, reach: float) -> FarHull:
	var f := FarHull.new()
	f.name = "FarHull"
	f.ship = s
	f.multimesh = _new_boxes(s.types.size())
	f.material_override = _paint_mat()
	for i in s.types.size():
		f._boxes.append(_box_of(s, i))
		f._dirty[i] = true
	if reach > 0.0:
		# In a little before the first trim goes out, so there is never a gap.
		f.visibility_range_begin = maxf(1.0, reach - s.radius)
	else:
		f.visible = false
	return f


## Parts whose outline a box would get wrong keep their own meshes at any range.
static func fits(type: String) -> bool:
	return not Defs.MODULES.get(type, {}).has("shape")


static func _new_boxes(n: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _unit_box()
	mm.instance_count = n
	return mm


## Part i's box in ship space: its model's extent, held to the cells it fills.
static func _box_of(s: Node, i: int) -> Transform3D:
	var part: Dictionary = s._parts[i]
	var half := Vector3(Art.native(s.types[i])) * 0.5
	var ab: AABB = part.body.mesh.get_aabb()
	var top := ab.end.y
	if part.get("metal"):
		ab = ab.merge(part.metal.mesh.get_aabb())
	var lo := ab.position.max(-half)
	var hi := ab.end.min(half)
	hi.y = maxf(minf(hi.y, top - TOP_GAP), lo.y + 0.1)
	# Edge to edge, so neighbours leave no line of space between them.
	for a in [0, 2]:
		lo[a] = -half[a]
		hi[a] = half[a]
	var fit := Transform3D(Basis.from_scale(hi - lo), (lo + hi) * 0.5)
	var holder: Node3D = part.holder
	return part.root.transform * holder.transform * fit


func mark(i: int) -> void:
	_dirty[i] = true


func mark_all() -> void:
	for i in _boxes.size():
		_dirty[i] = true


func _process(_dt: float) -> void:
	if _dirty.is_empty():
		return
	for i: int in _dirty:
		multimesh.set_instance_transform(i, _placed(i))
		multimesh.set_instance_color(i, _colour(i))
	_dirty.clear()


func _placed(i: int) -> Transform3D:
	var n: Node3D = ship._meshes[i]
	if ship.ghost[i]:
		return Transform3D(Basis.from_scale(Vector3.ZERO), n.position)
	return n.transform * _boxes[i]


func _colour(i: int) -> Color:
	if ship.hp[i] <= 0.0:
		return Art.wreck_material().albedo_color
	if ShipSystems.disabled(ship, i):
		return Art.off_material().albedo_color
	var c := Art.metal_material(ship.team).albedo_color
	if not ship.is_online(i):
		c = c.darkened(0.45)
	return c


## A piece that leaves the ship carries no stand-in, so it keeps its own trim.
static func keep_detail(n: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).visibility_range_end = 0.0
	for c in n.get_children():
		keep_detail(c)


static func _paint_mat() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 0.55
		_mat.metallic = 0.15
	return _mat


static func _unit_box() -> ArrayMesh:
	if _box == null:
		var st := SurfaceTool.new()
		st.create_from(BoxMesh.new(), 0)
		var a := st.commit_to_arrays()
		var shade := PackedColorArray()
		for n: Vector3 in a[Mesh.ARRAY_NORMAL]:
			var k := UNIT * (0.85 if n.y < -0.5 else 0.95)
			shade.append(Color(k, k, k))
		a[Mesh.ARRAY_COLOR] = shade
		a[Mesh.ARRAY_TANGENT] = null
		_box = ArrayMesh.new()
		_box.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return _box
