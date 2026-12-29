class_name ChartTable
extends Node3D
## The captain's table in a bridge or command deck: the ship you are in lies on
## it as light, seen from above, its bow where the ship's bow is and an arrow on
## the table's rim ahead of it. The outline comes first: one bright line round a
## dark hull. What the ship bar lists lies on it as pale tiles, worn as the bar
## says (PartWear): hurt = amber, taller and brighter; broken = the
## same, struck through; lost = a hole. No power, no picture. One draw
## call. The table itself is RoomArt._hero_monitors.
## The desk of an Outpost's gun control place is the same table with only the guns
## on it (guns_from): a gun that answers is light and has a line to the desk, one
## that is off is dark and has none; worn and lost as on the captain's table.

const TOP := 0.80         # m, the table's glass
const OVER := 0.04        # m between the glass and the light
const FILL := 0.96        # of the glass
const CUT := 1.62          # the glass is a square with its corners cut: |x| + |z| up to this
const LINE := 0.024       # m, the outline
const LOOK := 0.5         # s between two looks at the ship
const TALL := 0.022       # m, a tile; a hurt one stands three times as tall
const AMBER := Color(1.0, 0.78, 0.34)

static var _mat: ShaderMaterial

var ship: Node
var reach := 0.5          # m, the glass from its middle to a side
var count := 0            # parts shown (guard)
var hurt := 0
var guns_from := -1       # the gun control place this desk stands in; -1 = the captain's table
var answers := 0          # guns that answer (guard)
var _seen := 0
var _cell := 0.0          # m a cell on the table; 0 = not measured yet
var _on := []             # per part: its shape on the table, the same with the line round it
var _plain: Array[bool] = []   # per part: structure, no system
var _t := 0.0
var _light: MeshInstance3D
var _v: PackedVector3Array
var _c: PackedColorArray


static func make(s: Node, glass: float, desk := -1) -> ChartTable:
	var c := ChartTable.new()
	c.name = "ChartTable"
	c.ship = s
	c.reach = glass
	c.guns_from = desk
	if _mat == null:
		# Painted in the order it is built, far to near: its layers lie
		# millimetres apart, too close for the depth of a far camera.
		_mat = ShaderMaterial.new()
		_mat.shader = preload("res://assets/shaders/chart_table.gdshader")
	c._light = MeshInstance3D.new()
	c._light.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(c._light)
	c.refresh()
	return c


func _process(dt: float) -> void:
	_t += dt
	if _t < LOOK or not is_visible_in_tree():
		return
	_t = 0.0
	refresh()


func refresh() -> void:
	if _plain.size() != ship.types.size():
		_plain.assign(Array(ship.types).map(PartWear.plain if guns_from < 0 else func(t: String) -> bool: return not is_gun(t)))
	var state := PackedByteArray()
	if ship.has_power():
		for i in ship.types.size():
			var w := PartWear.of(ship, i)
			# The bar has no row for plain hull: there it is only there or gone.
			state.append(PartWear.FINE if w != PartWear.GONE and _plain[i] else w)
	var on := PackedByteArray()
	if guns_from >= 0 and not state.is_empty():
		for i in state.size():
			on.append(int(not _plain[i] and state[i] < PartWear.BROKEN and i < ship.online.size() and ship.online[i] == 1))
	var sum := hash([state, on])
	if sum == _seen:
		return
	_seen = sum
	_draw(state, on)


## A gun the control places run (CombatShip.cp_group): not point defence, not a tractor.
static func is_gun(type: String) -> bool:
	return Defs.MODULES[type].has("cp") and Defs.MODULES[type].has("weapon") and Defs.family(type) != "pd"


func _draw(state: PackedByteArray, on: PackedByteArray) -> void:
	count = 0
	answers = on.count(1)
	hurt = 0
	_light.mesh = null
	if state.is_empty():
		return
	_v = PackedVector3Array()
	_c = PackedColorArray()
	if _on.size() != state.size():
		_measure()
	var k := _cell
	var hull := Clarity.hull(ship.team)
	var line := hull.lightened(0.55)
	var dark := hull.darkened(0.62)
	var tile := hull.lightened(0.18)
	var there := range(state.size()).filter(func(i: int) -> bool: return state[i] != PartWear.GONE)
	count = there.size()
	if guns_from >= 0:   # the guns' own desk: a gap is a lost gun, never a lost room
		there = range(state.size())
	# Every part's shape grown by the line, then all shapes in dark on top: what
	# is left to see is one line round the ship and round each hole.
	for i: int in there:
		_flat(_on[i][1], 0.0, line)
	for i: int in there:
		_flat(_on[i][0], 0.0, dark)
	# The systems, worn ones last (they lie on top), each lot from the far side.
	there = there.filter(func(i: int) -> bool: return not _plain[i])
	there.sort_custom(func(a: int, b: int) -> bool:
		var wa := state[a] != PartWear.FINE
		var wb := state[b] != PartWear.FINE
		return wb if wa != wb else _on[a][0][0].y < _on[b][0][0].y)
	if guns_from >= 0:
		_guns(state, on, line, dark, hull.darkened(0.25))
		there = []
	for i: int in there:
		if state[i] == PartWear.FINE:
			_block(_grown(_on[i][0], -0.11 * k), TALL, tile)
			continue
		hurt += 1
		_block(_on[i][0], TALL * 3.0, AMBER)
		if state[i] == PartWear.BROKEN:
			# Struck through; a hole would read as lost, also in grey.
			var o: PackedVector2Array = _on[i][0]
			var far_end: Vector2 = o[2]
			var wide := (far_end - o[0]).normalized().orthogonal() * minf(0.16 * k, 0.02)
			_flat(PackedVector2Array([o[0] + wide, far_end + wide, far_end - wide, o[0] - wide]), TALL * 3.0, dark)
	# The bow: an arrow on the rim, ahead of the ship.
	var b := reach * 1.03
	_flat(PackedVector2Array([Vector2(0, -b - 0.10), Vector2(0.10, -b + 0.03), Vector2(-0.10, -b + 0.03)]), 0.0, line)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _v
	a[Mesh.ARRAY_COLOR] = _c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	m.surface_set_material(0, _mat)
	_light.mesh = m


## Where every part lies on the table, once. Lost parts count too: the picture
## never moves or grows.
func _measure() -> void:
	var shapes: Array[PackedVector2Array] = []
	var a := Vector2(INF, INF)
	var z := -a
	for i in ship.types.size():
		shapes.append(_outline(i))
		for p in shapes[i]:
			a = a.min(p)
			z = z.max(p)
	var mid := (a + z) * 0.5
	var far := 0.1
	for o in shapes:
		for p in o:
			var q := (p - mid).abs()
			far = maxf(far, maxf(maxf(q.x, q.y), (q.x + q.y) / CUT))
	_cell = (reach * FILL - LINE) / far
	var line := minf(LINE, 0.3 * _cell)   # a hole one cell wide stays a hole
	_on = []
	for o in shapes:
		var at := PackedVector2Array()
		for p in o:
			at.append((p - mid) * _cell)
		_on.append([at, _grown(at, line)])


## Part i from above, in cells: its box, or the slope of a wedge or a nose.
## Clockwise on the page (x right, z down).
func _outline(i: int) -> PackedVector2Array:
	var c := Vector2(ship.cells[i].x, ship.cells[i].z)
	var shape := PartShapes.shape_of(ship.types[i])
	var out := PackedVector2Array()
	if shape != "":
		var f := Art.part_facing(ship, i)
		var way := ("right" if f.x > 0.0 else "left") if absf(f.x) > absf(f.z) else "back" if f.z > 0.0 else "front"
		for p in PartShapes.outline(shape, way):
			out.append(c + p)
		return out
	var a := c - Vector2(0.5, 0.5)
	var z := a + Vector2(ship.sizes[i].x, ship.sizes[i].z)
	return PackedVector2Array([a, Vector2(z.x, a.y), z, Vector2(a.x, z.y)])


## The guns as round stands: light with a line to the desk = answers; dimmer and
## without one = off; a bare ring = lost; amber, taller, bitten = hurt; struck through = broken.
func _guns(state: PackedByteArray, on: PackedByteArray, line: Color, dark: Color, dim: Color) -> void:
	var from := _middle(guns_from)
	var r := 0.92 * _cell
	var at := {}
	for i in state.size():
		if _plain[i]:
			continue
		var p := _middle(i)
		for _try in 5:   # two decks, one place: beside it, towards the middle
			if not at.values().any(func(o: Vector2) -> bool: return o.distance_to(p) < 2.1 * r):
				break
			p.x -= (1.0 if p.x > 0.0 else -1.0) * 0.5 * r
		at[i] = p
		if on[i] == 1:
			var side := (p - from).normalized().orthogonal() * 0.005
			_flat(PackedVector2Array([from + side, p + side, p - side, from - side]), 0.0, line)
	var q := Vector2(0.7, 0.7) * _cell
	_block(PackedVector2Array([from - q, from + Vector2(q.x, -q.y), from + q, from + Vector2(-q.x, q.y)]), TALL, line)
	for i: int in at:
		if state[i] == PartWear.GONE:
			_flat(_disc(at[i], r), 0.0, dim)
			_flat(_disc(at[i], r * 0.72), 0.0, Color(0.02, 0.03, 0.045))
		elif state[i] == PartWear.FINE:
			_block(_disc(at[i], r), TALL * (2.0 if on[i] == 1 else 1.0), line if on[i] == 1 else dim)
		else:
			hurt += 1
			_block(_disc(at[i], r), TALL * 3.0, AMBER)
			if state[i] == PartWear.BROKEN:
				var d := Vector2(0.7, 0.7) * r
				var wide := Vector2(-0.11, 0.11) * r
				_flat(PackedVector2Array([at[i] - d + wide, at[i] + d + wide, at[i] + d - wide, at[i] - d - wide]), TALL * 3.0, dark)
			else:   # a bite out of its rim, so that grey tells it too
				var out := (at[i] as Vector2).normalized()
				var bite := PackedVector2Array([at[i]])
				for n in 4:
					bite.append(at[i] + out.rotated(0.62 * (n / 1.5 - 1.0)) * r * 1.02)
				_flat(bite, TALL * 3.0, dark)


static func _disc(p: Vector2, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for n in 10:
		out.append(p + Vector2.from_angle(TAU * n / 10.0) * r)
	return out


func _middle(i: int) -> Vector2:
	return (_on[i][0][0] + _on[i][0][2]) * 0.5


static func _grown(at: PackedVector2Array, by: float) -> PackedVector2Array:
	if is_zero_approx(by):
		return at
	var all := Geometry2D.offset_polygon(at, by, Geometry2D.JOIN_MITER)
	return at if all.is_empty() else all[0]


func _flat(at: PackedVector2Array, y: float, col: Color) -> void:
	for n in range(2, at.size()):
		_face(at[0], at[n - 1], at[n], y, col)


func _face(p: Vector2, q: Vector2, r: Vector2, y: float, col: Color) -> void:
	if (q - p).cross(r - p) < 0.0:   # clockwise from above is the front
		var t := q
		q = r
		r = t
	for o: Vector2 in [p, q, r]:
		_v.append(Vector3(o.x, TOP + OVER + y, o.y))
		_c.append(col)


## A flat tile with sides in shade.
func _block(at: PackedVector2Array, tall: float, col: Color) -> void:
	var side := col.darkened(0.45)
	var turn := 1.0 if (at[1] - at[0]).cross(at[2] - at[0]) > 0.0 else -1.0
	for n in at.size():
		var p := at[n]
		var q := at[(n + 1) % at.size()]
		if turn < 0.0:
			var t := p
			p = q
			q = t
		var h := TOP + OVER
		for v: Vector3 in [Vector3(p.x, h + tall, p.y), Vector3(p.x, h, p.y), Vector3(q.x, h, q.y), Vector3(p.x, h + tall, p.y), Vector3(q.x, h, q.y), Vector3(q.x, h + tall, q.y)]:
			_v.append(v)
			_c.append(side)
	_flat(at, tall, col)
