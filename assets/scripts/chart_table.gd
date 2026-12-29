class_name ChartTable
extends Node3D
## The captain's table in a bridge or command deck: the ship you are in stands
## on it as light, part by part, its bow where the ship's bow is. A lost part is
## a gap, a badly hurt one glows amber and stands out brighter. No power, no
## picture. One draw call. The table itself is RoomArt._hero_monitors.

const WIDE := 1.04        # m, the ship's longest side on the table
const TOP := 0.80         # m, the table's glass
const OVER := 0.10        # m between the glass and the ship's lowest deck
const HURT := 0.5         # this share of its strength or less is badly hurt
const LOOK := 0.5         # s between two looks at the ship
const AMBER := Color(1.0, 0.72, 0.30)

static var _cube: BoxMesh
static var _mat: StandardMaterial3D

var ship: Node
var count := 0            # parts shown (guard)
var hurt := 0
var _seen := 0
var _t := 0.0
var _light: MultiMeshInstance3D


static func make(s: Node) -> ChartTable:
	var c := ChartTable.new()
	c.name = "ChartTable"
	c.ship = s
	if _cube == null:
		_cube = BoxMesh.new()
		_cube.size = Vector3.ONE
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 0.6
		_mat.emission_enabled = true
		_mat.emission = Color(0.10, 0.16, 0.24)
		_cube.material = _mat
	c._light = MultiMeshInstance3D.new()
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
	var on: bool = ship.has_power()
	var state := PackedByteArray()
	for i in ship.types.size():
		state.append(0 if not on or ship.ghost[i] or ship.part_gone(i) else (1 if ship.hp[i] > ship.max_hp[i] * HURT else 2))
	var sum := hash(state)
	if sum == _seen:
		return
	_seen = sum
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for c: Vector3i in ship.cell_owner:
		lo = lo.min(Vector3(c))
		hi = hi.max(Vector3(c))
	var rows := []   # [middle, size, colour], in cells
	var hull := Clarity.hull(ship.team)
	hurt = 0
	for i in state.size():
		if state[i] == 0:
			continue
		var a := Vector3(INF, INF, INF)
		var z := -a
		for c: Vector3i in ship.cells_of(i):
			a = a.min(Vector3(c))
			z = z.max(Vector3(c))
		var plain: bool = Defs.family(ship.types[i]) in ShipInterior.STRUCTURE or Defs.family(ship.types[i]) in ["armor", "wedge", "nose", "spikes"]
		var col: Color = hull.darkened(0.35) if plain else hull.lightened(0.5)
		if state[i] == 2:
			hurt += 1
			col = AMBER.darkened(0.25) if plain else AMBER
		var gap := 0.04 if plain else 0.22   # plates join up, what works stands apart
		rows.append([(a + z) * 0.5 + Vector3(0, 0.0 if plain else 0.12, 0), z - a + Vector3.ONE * (1.0 - gap), col])
	count = rows.size()
	var k := WIDE / (maxf(hi.x - lo.x, hi.z - lo.z) + 1.0)
	var mid := Vector3((lo.x + hi.x) * 0.5, lo.y - 0.5, (lo.z + hi.z) * 0.5)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _cube
	mm.instance_count = count
	for n in count:
		var at: Vector3 = ((rows[n][0] as Vector3) - mid) * k
		mm.set_instance_transform(n, Transform3D(Basis.IDENTITY.scaled(rows[n][1] * k), at + Vector3(0, TOP + OVER, 0)))
		mm.set_instance_color(n, rows[n][2])
	_light.multimesh = mm
