class_name FarHull
extends MultiMeshInstance3D
## A ship's plating seen from afar. On Graphics Low and Medium the trim meshes
## of every part stop drawing past Quality.detail_range(). Those meshes hold
## the side walls and the frame round each top plate, so without a stand-in a
## ship at fight range fell apart into loose tiles. This is the stand-in: one
## plain box per part, all in one draw call, in the ship's bare-metal colour.
## The ship calls mark(i) whenever part i is repainted.

const UNIT := 0.6           # the shade of HullSkin's metal plates
const ASH := Color(0.34, 0.33, 0.32)            # burnt out hull adrift: far lighter than space
const ASH_LIGHT := Color(0.10, 0.104, 0.115)   # starlight on its night side
const TOP_GAP := 0.06       # cells the box stays under the painted top plate

var ship: Node
var _boxes: Array[Transform3D] = []
var _dirty := {}

static var _box: ArrayMesh
static var _mat: StandardMaterial3D
static var _ash: StandardMaterial3D
static var _rim: ShaderMaterial
static var _rim_solid: ShaderMaterial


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
	return not Defs.MODULES.get(type, {}).has("shape") and not Defs.MODULES.get(type, {}).has("spiked")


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
	var top := _plate_top(part.body.mesh) if s.types[i] in Art.PADS else ab.end.y
	if part.get("metal"):
		ab = ab.merge(part.metal.mesh.get_aabb())
	var lo := ab.position.max(-half)
	var hi := ab.end.min(half)
	if s.types[i] in Art.OPEN:
		# An open machine on a low plate: half as high as it stands. A box as
		# low as its plate left the machine out, and space showed through there.
		top = lerpf(top, hi.y, 0.5) + TOP_GAP
	hi.y = maxf(minf(hi.y, top - TOP_GAP), lo.y + 0.1)
	# Edge to edge, so neighbours leave no line of space between them.
	for a in [0, 2]:
		lo[a] = -half[a]
		hi[a] = half[a]
	var fit := Transform3D(Basis.from_scale(hi - lo), (lo + hi) * 0.5)
	var holder: Node3D = part.holder
	return part.root.transform * holder.transform * fit


static var _tops := {}
## How high a gun's painted plate lies: where most of the upward paint is. The
## rings and housings on it stand higher, a box up to them would bury the plate.
static func _plate_top(mesh: Mesh) -> float:
	if _tops.has(mesh):
		return _tops[mesh]
	var at := {}
	var best := 0.0
	var top := mesh.get_aabb().end.y
	var found := false
	for k in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(k)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		for j in range(0, ix.size() - 2, 3):
			var up := absf((v[ix[j + 1]] - v[ix[j]]).cross(v[ix[j + 2]] - v[ix[j]]).y)
			var h: float = snappedf((v[ix[j]].y + v[ix[j + 1]].y + v[ix[j + 2]].y) / 3.0, 0.02)
			at[h] = at.get(h, 0.0) + up
			best = maxf(best, at[h])
	# A roof as large as the plate under it (the big jump drive) is the top.
	for h: float in at:
		if at[h] > best * 0.6:
			top = maxf(top, h) if found else h
			found = true
	_tops[mesh] = top
	return top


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
	if ship.ghost[i] or CloakArt.hides(ship, i):
		return Transform3D(Basis.from_scale(Vector3.ZERO), n.position)
	return n.transform * _boxes[i]


func _colour(i: int) -> Color:
	var body: MeshInstance3D = ship._parts[i].body
	if body.has_meta("hulk_was"):
		return (body.material_override as BaseMaterial3D).albedo_color
	if ship.hp[i] <= 0.0:
		return Art.wreck_material().albedo_color
	if ShipSystems.disabled(ship, i):
		return Art.off_material().albedo_color
	var c := Art.metal_material(ship._worn[i]).albedo_color
	if not ship.is_online(i):
		c = c.darkened(0.45)
	return c


## The starlight edge of a dead hull: a thin cool line round the outline of
## the given parts, a pixel or so wide at any range, so a charred wreck still
## shows against black space. `centre` is where the holder sits in ship space.
## solid = scrap adrift (a body to steer round, nothing else marks it): a
## stronger line, and from closer up.
static func edge(s: Node, parts: PackedInt32Array, centre := Vector3.ZERO, solid := false) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new()
	mi.name = "StarEdge"
	mi.multimesh = _new_boxes(parts.size())
	for k in parts.size():
		var xf: Transform3D = s._meshes[parts[k]].transform * _box_of(s, parts[k])
		# Along the ship's axes, as the shader pushes the corners out along them.
		var ab := xf * AABB(Vector3.ONE * -0.5, Vector3.ONE)
		mi.multimesh.set_instance_transform(k, Transform3D(Basis.from_scale(ab.size), ab.get_center() - centre))
		mi.multimesh.set_instance_color(k, Color.WHITE)
	if _rim == null:
		_rim = ShaderMaterial.new()
		_rim.shader = load("res://assets/shaders/hulk_edge.gdshader")
		_rim.render_priority = -2   # under the light of the openings
		_rim_solid = _rim.duplicate()
		_rim_solid.render_priority = 20   # through its own smoke: it is solid from the first moment
		_rim_solid.set_shader_parameter("tint", Color(0.50, 0.54, 0.60))
		_rim_solid.set_shader_parameter("width_px", 0.6)
		_rim_solid.set_shader_parameter("near_fade", Vector2(20.0, 45.0))
	mi.material_override = _rim_solid if solid else _rim
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## The stand-in for a piece of a dead ship (Scrap): charred, one draw call.
static func piece(s: Node, parts: PackedInt32Array, centre: Vector3, radius: float) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new()
	mi.name = "FarPiece"
	mi.multimesh = _new_boxes(parts.size())
	if _ash == null:   # soot: no glint, unlike painted steel
		_ash = _paint_mat().duplicate()
		_ash.roughness = 1.0
		_ash.metallic = 0.0
		_ash.metallic_specular = 0.05
		_ash.emission_enabled = true
		_ash.emission = ASH_LIGHT
	mi.material_override = _ash
	for k in parts.size():
		var n: Node3D = s._meshes[parts[k]]
		mi.multimesh.set_instance_transform(k, Transform3D(Basis.IDENTITY, -centre) * n.transform * _box_of(s, parts[k]))
		mi.multimesh.set_instance_color(k, ASH)
	var reach := Quality.detail_range()
	if reach > 0.0:
		mi.visibility_range_begin = maxf(1.0, reach - radius)
	else:
		mi.visible = false
	return mi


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
		# Which corner of the box a vertex is, for the edge shader.
		var uv := PackedVector2Array()
		var uv2 := PackedVector2Array()
		for v: Vector3 in a[Mesh.ARRAY_VERTEX]:
			uv.append(Vector2(v.x, v.y))
			uv2.append(Vector2(v.z, 0.0))
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_TEX_UV2] = uv2
		a[Mesh.ARRAY_TANGENT] = null
		_box = ArrayMesh.new()
		_box.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return _box
