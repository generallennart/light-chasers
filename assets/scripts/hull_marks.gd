class_name HullMarks
extends MultiMeshInstance3D
## What a cutting weapon leaves on a ship's plating: the Halberd's cut, the
## beam array's burnt patch. Hot at first, black afterwards. One draw call per
## ship, the oldest mark gives way, and a mark goes with the part it is on.

const MAX := 96
const COOL := 3.0      # s from white-hot to black
const DEEP := 0.25     # m the mark reaches through the plating's surface

static var _mat: ShaderMaterial

var ship: Node
var _next := 0
var _part := PackedInt32Array()
var _base: Array[Transform3D] = []
var _heat := PackedFloat32Array()
var _round := PackedFloat32Array()
var _seed := PackedFloat32Array()
var _check := 0.0


static func of(s: Node) -> HullMarks:
	if s.has_meta("hull_marks"):
		return s.get_meta("hull_marks")
	var o := HullMarks.new()
	o.name = "HullMarks"
	o.ship = s
	o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.use_colors = true
	mm.mesh = BoxMesh.new()
	mm.instance_count = MAX
	for i in MAX:
		mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
	o.multimesh = mm
	o._part.resize(MAX)
	o._part.fill(-1)
	o._base.resize(MAX)
	o._heat.resize(MAX)
	o._round.resize(MAX)
	o._seed.resize(MAX)
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = preload("res://assets/shaders/hull_mark.gdshader")
	o.material_override = _mat
	s.set_meta("hull_marks", o)
	s.add_child(o)
	return o


## Which way the plating faces at `at` (ship space) for a beam going `dir`.
static func face(at: Vector3, dir: Vector3) -> Vector3:
	var cell := ((at + dir.normalized() * 0.05) / Unit.CELL).round() * Unit.CELL
	var off := (at - cell).abs()
	var ax := off.max_axis_index()
	var n := Vector3.ZERO
	n[ax] = signf(at[ax] - cell[ax])
	return n


## One stretch of a cut on part i from a to b (ship space), n = plating's normal.
func cut(i: int, a: Vector3, b: Vector3, n: Vector3, wide := 0.24) -> void:
	var x := b - a
	if n.cross(x).length() < 0.01:
		return
	var z := n.cross(x).normalized() * wide
	_put(i, Transform3D(Basis(x, n * DEEP, z), sunk(ship, i, (a + b) * 0.5, n)), 0.0, Color(0, 0, 1, 1))


## Low machines don't fill their cell: the mark lies on their plating, not
## where the cell ends.
static func sunk(s: Node, i: int, at: Vector3, n: Vector3) -> Vector3:
	var box := OffLines._box_of(s, i)
	var ax := n.abs().max_axis_index()
	var top: float = box.origin[ax] + n[ax] * 0.5 * (absf(box.basis.x[ax]) + absf(box.basis.y[ax]) + absf(box.basis.z[ax]))
	at[ax] = minf(at[ax], top) if n[ax] > 0.0 else maxf(at[ax], top)
	return at


## A burnt patch of radius r on part i. Returns its slot, so a beam that stays
## there can grow it.
func patch(i: int, at: Vector3, n: Vector3, r: float) -> int:
	var fit := _fit(i, at, n, r)
	return _put(i, fit[0], 1.0, fit[1])


## The beam still burns there: white-hot and wider.
func grow(k: int, i: int, at: Vector3, n: Vector3, r: float) -> bool:
	if k < 0 or _part[k] != i:
		return false
	var fit := _fit(i, at, n, r)
	_base[k] = fit[0]
	_heat[k] = 1.0
	_round[k] = 1.0
	multimesh.set_instance_color(k, fit[1])
	multimesh.set_instance_transform(k, _fitted(k))
	return true


## The square round a patch, kept inside its own part, and where the patch's
## middle then lies in it: a burn never hangs over the edge of the hull.
func _fit(i: int, at: Vector3, n: Vector3, r: float) -> Array:
	var ax := n.abs().max_axis_index()
	var u := (ax + 1) % 3
	var v := (ax + 2) % 3
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for c in ship.cells_of(i):
		lo = lo.min(Vector3(c) * Unit.CELL)
		hi = hi.max(Vector3(c) * Unit.CELL)
	lo -= Vector3.ONE * Unit.CELL * 0.5
	hi += Vector3.ONE * Unit.CELL * 0.5
	at = sunk(ship, i, at, n)
	var mid := at
	var size := Vector3.ONE * DEEP
	for k in [u, v]:
		var l := clampf(at[k] - r, lo[k], hi[k] - 0.05)
		var h := clampf(at[k] + r, l + 0.05, hi[k])
		mid[k] = (l + h) * 0.5
		size[k] = h - l
	var bx := Vector3.ZERO
	bx[u] = size[u]
	var bz := Vector3.ZERO
	bz[v] = size[v]
	var t := Transform3D(Basis(bx, n * DEEP, bz), mid)
	return [t, Color((at[u] - mid[u]) / r, (at[v] - mid[v]) / r, size[u] * 0.5 / r, size[v] * 0.5 / r)]


func _put(i: int, t: Transform3D, round_it: float, col: Color) -> int:
	var k := _next
	_next = (_next + 1) % MAX
	_part[k] = i
	_base[k] = t
	_heat[k] = 1.0
	_round[k] = round_it
	_seed[k] = randf()
	multimesh.set_instance_transform(k, _fitted(k))
	multimesh.set_instance_custom_data(k, Color(1.0, round_it, _seed[k], 0.0))
	multimesh.set_instance_color(k, col)
	return k


## A broken part shrinks a little: its marks move in with its plating.
func _fitted(k: int) -> Transform3D:
	var i := _part[k]
	var c: Vector3 = ship.cell_pos(i)
	var by: float = ship._meshes[i].scale.x
	return Transform3D(_base[k].basis * by, c + (_base[k].origin - c) * by)


func _process(dt: float) -> void:
	_check -= dt
	var look := _check <= 0.0
	if look:
		_check = 0.2
	for k in MAX:
		if _part[k] < 0:
			continue
		if _heat[k] > 0.0:
			_heat[k] = maxf(0.0, _heat[k] - dt / COOL)
			multimesh.set_instance_custom_data(k, Color(_heat[k], _round[k], _seed[k], 0.0))
		if look:
			if ship.ghost[_part[k]]:   # the part is gone, its mark with it
				_part[k] = -1
				multimesh.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
			else:
				multimesh.set_instance_transform(k, _fitted(k))
	# Seen from inside (cutaway) the marks belong to the OUTSIDE window only.
	layers = Clarity.LAYER_OUTSIDE if ship.get("_cutaway") != null and ship._cutaway != -999 else 1
