class_name StoneRanks
extends Node3D
## The stones of one MultiMesh, each drawn as finely as its own distance asks
## for. The renderer gives a whole MultiMesh one model, by a distance that means
## nothing to who is among the stones: either a thousand of them keep 310
## triangles each at a pixel's size, or the one beside you turns into eight. So
## here the near ones stay in the MultiMesh itself, always whole, and the others
## go to coarser ones beside it, where their shape is off by less than OFF pixels.
## Whoever fills the MultiMesh anew calls renew().

const OFF := 0.45         # pixels: at 0.7 the facets of rocks ten pixels wide went soft
const USE := [0, 1, 3, 4] # which of the coarser models (Coarser): 154, 76, 18 and 8 triangles for a rock
const STRIDE := 80.0      # m the camera moves before they are dealt out anew

static var whole := false     # dev: every stone in full (system_cost.gd)

var _of: MultiMeshInstance3D
var _others: Array = []       # [[how far off, MultiMeshInstance3D], ...]
var _all := PackedFloat32Array()
var _wide := 12               # floats for each stone
var _where := PackedVector3Array()
var _size := PackedFloat32Array()
var _at := Vector3.INF
var _step := STRIDE
var _zoom := 0.0
var _box := 0.0


## Null where the mesh has no coarser ones. box: the stones' shader lays them
## round the camera in a box this wide, over and over (BeltRocks).
static func beside(stones: MultiMeshInstance3D, box := 0.0) -> StoneRanks:
	var r := Coarser.ranks(stones.multimesh.mesh)
	if r.size() <= USE[-1]:
		return null
	var n := StoneRanks.new()
	n.name = "StoneRanks"
	n.add_to_group("stone_ranks")
	n._of = stones
	n._box = box
	keep_whole(stones)
	for k: int in USE:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = stones.multimesh.use_colors
		mm.use_custom_data = stones.multimesh.use_custom_data
		mm.mesh = r[k][1]
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = stones.material_override
		mi.cast_shadow = stones.cast_shadow
		mi.visibility_range_end = stones.visibility_range_end
		mi.custom_aabb = stones.custom_aabb
		n.add_child(mi)
		n._others.append([float(r[k][0]), mi])
	n.renew()
	stones.add_child(n)
	return n


## No coarser model for this one, however far the renderer thinks it is.
static func keep_whole(mi: GeometryInstance3D) -> void:
	mi.lod_bias = 1.0e6


func renew() -> void:
	var mm := _of.multimesh
	_all = mm.buffer
	_wide = 12 + (4 if mm.use_colors else 0) + (4 if mm.use_custom_data else 0)
	_where.clear()
	_size.clear()
	for i in mm.instance_count:
		var t := mm.get_instance_transform(i)
		_where.append(t.origin)
		_size.append(maxf(maxf(t.basis.x.length(), t.basis.y.length()), t.basis.z.length()))
	_at = Vector3.INF
	for o in _others:
		(o[1].multimesh as MultiMesh).instance_count = 0


func _process(_d: float) -> void:
	if _where.is_empty() or not is_visible_in_tree():
		return
	var cam: Camera3D = PhenomenaArt.main_view(self).get("cam")
	if cam == null:
		cam = get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := to_local(cam.global_position)
	var view := cam.get_viewport()
	# pixels for a metre at one metre
	var zoom := view.get_visible_rect().size.y * view.scaling_3d_scale / (2.0 * tan(deg_to_rad(cam.fov) * 0.5))
	if at.distance_to(_at) < _step and absf(zoom - _zoom) < _zoom * 0.05:
		return
	_at = at
	_zoom = zoom
	deal()


func deal() -> void:
	var parts: Array[PackedFloat32Array] = [PackedFloat32Array()]
	var from := PackedFloat32Array()   # from this many times its size away
	for o in _others:
		parts.append(PackedFloat32Array())
		from.append(float(o[0]) * _zoom / OFF)
	var nearest := INF
	var half := Vector3.ONE * _box * 0.5
	for i in _where.size():
		var far := _at.distance_to(_where[i]) if _box == 0.0 else ((_where[i] - _at + half).posmod(_box) - half).length()
		nearest = minf(nearest, far)
		far = (far - maxf(STRIDE, far * 0.1)) / _size[i]
		var k := 0
		if not whole:
			while k < from.size() and far > from[k]:
				k += 1
		parts[k].append_array(_all.slice(i * _wide, (i + 1) * _wide))
	_step = maxf(STRIDE, nearest * 0.1) if _box == 0.0 else STRIDE   # a field far away changes slowly
	_put(_of.multimesh, parts[0])
	for k in _others.size():
		_put(_others[k][1].multimesh, parts[k + 1])


func _put(mm: MultiMesh, floats: PackedFloat32Array) -> void:
	mm.instance_count = floats.size() / _wide
	if not floats.is_empty():
		mm.buffer = floats
