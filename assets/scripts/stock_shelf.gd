class_name StockShelf
extends Node3D
## What a storage really holds, on open shelves: one tray for each of the
## part's squares (Storage.squares), filled piece by piece with the same things
## the crew carry. Shells and rockets stand there one by one, so what you count
## is what the ship has; goods by the armful. A tray with nothing in it is a
## dark well with a pale rim. The big storage has a table of eight in its middle,
## the one-cell one a tray in each of its four corners. All stand high: whichever
## way you look, you see into them over the near wall (QA round 51).
##
## Lives in RoomArt's squeezed room and undoes the squeeze: true metres here.

const RACK := Vector2(0.325, 0.60)     # m, one of the rack's trays: 4 wide, 2 deep
const RACK_Y := 0.86
const BIN := Vector2(0.62, 0.62)
const BIN_Y := 0.70                     # the crate's floor; its rim is at 1.02
const BIG := 1.45                      # a small thing may stand this much bigger than in the hands

static var _baked := {}   # kind -> [mesh, AABB]

const SHADE := Color(0.85, 0.85, 0.85)

var _trays: Array = []    # [[floor middle, size], ...]
var _slots: Array = []    # last content: [kind, pieces] for each tray
var _shown := {}          # kind -> MultiMeshInstance3D
var frame: Array[Node3D] = []
var _taken := []          # trays that are away: the match Core stands in their place


## The bins within `near` of `at` (from this shelf's middle, both in the metres of its machine node) make room for
## a Core that is strapped down there; near = 0: all are back. What they held moves up; if every
## bin is full, the last one's goods are not shown, they are only counted.
func make_room(at: Vector3, near: float) -> void:
	var away := range(_trays.size() if frame.size() == _trays.size() else 0).filter(func(k: int) -> bool:
		return Vector2(frame[k].position.x * scale.x - at.x, frame[k].position.z * scale.z - at.z).length() < near)
	if away == _taken:
		return
	_taken = away
	for k in frame.size():
		frame[k].visible = not k in away
	_slots = [0]   # shown anew


## squeeze: RoomArt metres to one of ours.
static func rack(at: Vector3, paint: Color, glow: Color, squeeze: float) -> StockShelf:
	var r := _new(at, squeeze)
	var m := RoomModels.make("stock_rack", paint, glow)
	r.add_child(m)
	r.frame.append(m)
	for row in 2:
		for k in 4:
			r._trays.append([Vector3((k - 1.5) * RACK.x, RACK_Y, (0.5 - row) * (RACK.y + 0.04)), RACK - Vector2(0.03, 0.06)])
	return r


static func bins(spots: Array, paint: Color, glow: Color, squeeze: float) -> StockShelf:
	var r := _new(Vector3.ZERO, squeeze)
	for p: Vector3 in spots:
		var at := Vector3(p.x / squeeze, 0, p.z / squeeze)
		var m := RoomModels.make("stock_bin", paint, glow)
		m.position = at
		r.add_child(m)
		r.frame.append(m)
		r._trays.append([at + Vector3.UP * BIN_Y, BIN - Vector2(0.10, 0.10)])
	return r


static func _new(at: Vector3, squeeze: float) -> StockShelf:
	var r := StockShelf.new()
	r.name = "StockShelf"
	r.position = at
	r.scale = Vector3(squeeze, 1.0, squeeze)
	return r


## How many pieces a full square shows, and the pieces for n of cap.
static func pieces(kind: String, n: float) -> int:
	var cap := Items.per_square(kind)
	var full := cap if cap <= 6.0 and kind != "dense_shell" else (1.0 if kind == "dense_shell" else 2.0)
	return clampi(ceili(n / cap * full - 0.001), 0, int(full)) if n > 0.0001 else 0


## squares: this part's entries of Storage.squares().
func follow(squares: Array) -> void:
	var now := []
	var next := 0
	for k in _trays.size():
		var sq: Dictionary = squares[next] if next < squares.size() and not k in _taken else {}
		next += int(not k in _taken)
		var kind := str(sq.get("kind", ""))
		now.append([kind, pieces(kind, float(sq.get("n", 0.0))) if kind != "" else 0])
	if now == _slots:
		return
	_slots = now
	var at := {}
	for k in _trays.size():
		if int(now[k][1]) > 0:
			var kind: String = now[k][0]
			if not at.has(kind):
				at[kind] = []
			at[kind].append_array(_lay(kind, now[k][1], _trays[k][0], _trays[k][1]))
	for kind in _shown:
		(_shown[kind] as Node3D).visible = at.has(kind)
	for kind: String in at:
		if not _shown.has(kind):
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = MultiMesh.new()
			mmi.multimesh.transform_format = MultiMesh.TRANSFORM_3D
			mmi.multimesh.mesh = _thing(kind)[0]
			mmi.material_override = RoomModels._solid_mat()
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mmi)
			_shown[kind] = mmi
		var mm: MultiMesh = (_shown[kind] as MultiMeshInstance3D).multimesh
		mm.instance_count = (at[kind] as Array).size()
		for k in mm.instance_count:
			mm.set_instance_transform(k, at[kind][k])


## Places for n pieces on one tray. The grid is the one of a full tray, so a
## missing piece is a gap and nothing moves when one is taken.
static func _lay(kind: String, n: int, middle: Vector3, size: Vector2) -> Array:
	var box: AABB = _thing(kind)[1]
	var full := pieces(kind, Items.per_square(kind))
	var best := 0.0
	var cols := 1
	for c in range(1, full + 1):
		var s := minf(size.x / (c * box.size.x), size.y / (ceili(float(full) / c) * box.size.z))
		if s > best:
			best = s
			cols = c
	var rows := ceili(float(full) / cols)
	var k := minf(best * 0.94, BIG)
	var step := Vector2(size.x / cols, size.y / rows)
	var mid := box.get_center()
	var out := []
	for i in n:
		var p := middle + Vector3((i % cols - (cols - 1) * 0.5) * step.x, 0, ((rows - 1) * 0.5 - i / cols) * step.y)
		out.append(Transform3D(Basis.from_scale(Vector3.ONE * k), p - Vector3(mid.x, box.position.y, mid.z) * k))
	return out


## One piece as a single vertex-coloured mesh: a full shelf is one draw.
static func _thing(kind: String) -> Array:
	if _baked.has(kind):
		return _baked[kind]
	var fig := CrewProps.make(kind)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := AABB()
	for mi: MeshInstance3D in fig.find_children("*", "MeshInstance3D", true, false):
		var at := mi.transform
		var up := mi.get_parent()
		while up != fig:
			at = (up as Node3D).transform * at
			up = up.get_parent()
		var col := _colour(mi.material_override)
		for k in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(k)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var idx = arr[Mesh.ARRAY_INDEX]
			var order: Array = Array(idx) if idx != null and not idx.is_empty() else range(v.size())
			for i: int in order:
				st.set_color(col)
				st.set_normal((at.basis * nn[i]).normalized())
				st.add_vertex(at * v[i])
		var b := at * mi.mesh.get_aabb()
		box = b if box.size == Vector3.ZERO else box.merge(b)
	fig.free()
	_baked[kind] = [st.commit(), box]
	return _baked[kind]


static func _colour(m: Material) -> Color:
	if m is BaseMaterial3D:
		var b := m as BaseMaterial3D
		if b.emission_enabled and b.emission.get_luminance() > b.albedo_color.get_luminance():
			return b.emission
		return b.albedo_color * SHADE
	if m is ShaderMaterial:
		for key in ["color", "albedo", "col"]:
			var c = (m as ShaderMaterial).get_shader_parameter(key)
			if c is Color:
				return c
	return Color(0.9, 0.86, 0.7)
