class_name FloorPlan
## What is inside a part, Cosmoteer-style: every 3 m cell is split into 3x3
## spots of 1 m. A spot is floor you walk on, the station spot where you
## work the part, or machine you walk around. G (2026-12-09): "right now all
## is 1 block instead of how it is in Cosmoteer. Building should show the
## internal stuff too."
##
## Rules every plan keeps, so the rest of the game can stay tile-based:
## - a cell is either all machine (a nozzle, a barrel: you can't enter it)
##   or its centre spot is open (crew stand on tile centres);
## - doors sit on the middle spot of a cell edge: a door can only stand
##   where that spot is open on both sides;
## - inside one part the open spots of all its cells join up.
## Plans are written for the part's default orientation (front = row 0 =
## -z, x to the right) and turned with the part (rot, thruster facing).

const SPOTS := 3              # spots per cell edge
const SPOT := Unit.CELL / SPOTS   # metres per spot (2 m cell: 0.67 m)
const FLOOR := "."
const STATION := "s"
const MACHINE := "x"

## Per part type, rows front to back, SPOTS characters per cell across.
## Types not listed get GENERIC per cell (machine in the corners, station in
## the middle, doors possible on every side).
## Few machines, one of them big (vision, 29 Dec): where it stands tells the
## room before its sign does. A door can stand at every middle of an outer edge.
## Rows and size must fit the part (audit): else it gets GENERIC and looks like
## every other room.
const PLANS := {
	"hull": ["...", "...", "..."],
	"hatch": ["...", ".s.", "..."],
	"extinguisher": ["...", ".s.", "..."],
	"helm": ["x.x", ".s.", "..."],
	"bridge": ["x.xx.x", ".s..s.", "......", "......", "..xx..", "..xx..", "......", "......", "x....x"],
	"command": ["x.xx.xx.xx.x", ".s..s..s..s.", "............", "............", "............", "x....xx....x", "x....xx....x", "............", "............", "............", "............", "x.xx....xx.x"],
	# Control rooms: a monitor wall in front, the operator right behind it.
	"control": ["x.xx.x", ".s..s.", "..xx..", "..xx..", "......", "x....x"],
	"control_l": ["x.xx.xx.x", ".s..s..s.", ".........", ".........", ".........", ".....xx..", ".....xx..", ".........", "x.......x"],
	"core_s": ["x.x", ".s.", "x.x"],
	"reactor": ["x....x", "......", "..xx..", "..xx..", ".s..s.", "x....x"],
	"reactor_l": ["x.......x", ".........", ".........", "...xxx...", "...xxx...", "...xxx...", ".........", ".s..s..s.", "x.......x"],
	# Thrusters: engine room in front, nozzle behind (turned to the exhaust).
	"thruster": ["x.x", ".s.", "x.x", "xxx", "xxx", "xxx"],
	"thruster_l": ["x....x", ".s..s.", "......", "......", "......", "......", "..xx..", "..xx..", "x.xx.x"],
	"shield": ["x....x", ".s..s.", "......", "..xx..", "..xx..", "..xx..", "......", "......", "x....x"],
	"shield_l": ["x.......x", ".s..s..s.", ".........", ".........", ".........", ".........", ".........", ".........", "..xx.xx..", "..xx.xx..", ".........", ".........", ".........", ".........", ".........", ".........", ".........", "x.......x"],
	# Guns: the gun itself in the middle of the front wall, its loading station
	# behind it, free floor all round. Rockets lie on a rack further back.
	"laser_m": ["x.xx.x", "..xx..", "..xx..", "..xx..", ".s....", "......", "......", "......", "x....x"],
	"cannon_m": ["x.xx....x", "..xx.....", "..xx.....", "..xx.....", ".s.......", ".........", ".........", ".........", "x.......x"],
	"rocket_m": ["x....x", ".s..s.", "......", "..xx..", "..xx..", "......", "......", "......", "x.xx.x"],
	"pd_l": ["xxx", "x.x", "...", "x.x", ".s.", "..."],
	"laser_l": ["x.xx.x", "..xx..", "..xx..", "..xx..", ".s....", "......", "......", "......", "......", "......", "......", "x.xx.x"],
	"laser_base": ["x.xx.x", "..xx..", "..xx..", "..xx..", ".s....", "......", "......", "......", "x....x"],
	"laser_heavy": ["x.xx.x", "..xx..", "..xx..", "..xx..", ".s....", "......", "......", "......", "......", "......", "......", "x.xx.x"],
	"cannon_l": ["x.xx.xx.xx.x", ".....xx.....", ".....xx.....", ".....xx.....", "....s.......", "............", "............", "............", "............", "............", "............", "x.xx....xx.x"],
	"rocket_l": ["x.......x", ".s..s..s.", ".........", ".........", ".........", ".....xx..", ".....xx..", ".........", ".........", ".........", ".........", "x.xx.xx.x"],
	"mining": ["x.xx.x", "..xx..", "..xx..", "......", ".s..s.", "......", "......", "......", "x....x"],
	"medbay": ["x.xx.x", ".s....", "..xx..", "..xx..", "......", "x....x"],   # the respawn bed in the middle: in sight whichever way you look (QA round 51); the healing bed on a wall
	"medbay_s": ["x.x", "s..", "x..", "x..", "...", "x.x"],   # 1x2: the one bed is the respawn bed
	"pod": ["x..", ".s.", "x.x", "x.x", "...", "..x"],   # the pod on one side of the middle, its battery post on the other (PodStand)
	"tractor": ["x.......x", ".s..s..s.", ".........", ".........", ".........", "..xx.....", "..xx.....", ".........", "x.......x"],
	"deep_scanner": ["x.......x", ".s..s..s.", ".........", ".........", ".........", ".....xx..", ".....xx..", ".........", "x.......x"],
	"o2": ["x..", ".s.", "..."],
	"gun_desk": ["x.x", "...", ".x."],   # one stands at its desk, whose back is to the wall; no seat (vision, 29 Dec)
	# The press in the middle, IN and OUT in two opposite corners: whichever way
	# you look you see the press and one of them before you.
	"fabricator": ["x.....", "......", "..xx..", "..xx..", "......", ".....x"],
	# Their machine fills the front wall.
	"grinder": ["xxx", ".s.", "x.x", "x.x", ".s.", "x.x"],
	"saw": ["xxx", ".s.", "x.x", "x.x", ".s.", "x.x"],
	"cannon": ["x.xx.x", "..xx..", "..xx..", "..xx..", ".s....", "x....x"],
	"rocket": ["x....x", ".s..s.", "..xx..", "..xx..", "......", "x....x"],
	"cargo": ["x.x", "...", "x.x"],
	"storage_l": ["x.xx.x", "......", "x.xx.x", "x.xx.x", "......", "x.xx.x"],
}
const GENERIC := ["x.x", ".s.", "x.x"]


## The plan of one part as placed: {Vector2i(i, k): char} over its
## footprint, i across x, k along z, in spots from the part's lowest corner.
static func of_part(type: String, size: Vector3i, rot: int, facing: String) -> Dictionary:
	var fam := Defs.family(type)
	var base_size: Vector3i = Defs.MODULES.get(type, {}).get("size", Vector3i.ONE)
	var rows: Array = _rows(type, base_size)
	var q := 1 if rot % 2 == 1 else 0
	if type in ["grinder", "saw"] or (fam == "thruster" or fam == "booster") and not Defs.MODULES.get(type, {}).get("side_nozzle", false):
		# Turn the nozzle to the exhaust: plans have it behind (+z). The
		# grinder and the saw have their work in front (-z).
		match facing:
			"back":
				q = 2
			"left":
				q = 1
			"right":
				q = 3
	var g := _turn(rows, q)
	var w: int = size.x * SPOTS
	var h: int = size.z * SPOTS
	if g.size() != h or (g.size() > 0 and g[0].length() != w):
		g = _turn(rows, 1 if rot % 2 == 1 else 0)
	if g.size() != h or (g.size() > 0 and g[0].length() != w):
		g = _generic(size.x, size.z)
	var out := {}
	for k in h:
		for i in w:
			out[Vector2i(i, k)] = g[k][i]
	return out


static func _rows(type: String, size: Vector3i) -> Array:
	var p: Array = PLANS.get(type, PLANS.get(Defs.family(type), []))
	if p.size() == size.z * SPOTS and p[0].length() == size.x * SPOTS:
		return p
	return _generic(size.x, size.z)


static func _generic(sx: int, sz: int) -> Array:
	var out := []
	for cz in sz:
		for r in SPOTS:
			var line := ""
			for cx in sx:
				line += GENERIC[r]
			out.append(line)
	return out


## Quarter turns seen from above (x right, z back): q = 1 takes +z to +x.
static func _turn(rows: Array, q: int) -> Array:
	var g: Array = rows.duplicate()
	for _n in posmod(q, 4):
		var h: int = g.size()
		var w: int = g[0].length() if h > 0 else 0
		var t := []
		for k2 in w:
			var line := ""
			for i2 in h:
				# new (i2, k2) <- old (i, k) with i2 = k, k2 = w - 1 - i
				line += g[i2][w - 1 - k2]
			t.append(line)
		g = t
	return g


## Spot map of a whole design or ship: Vector3i(spot x, deck, spot z) ->
## char. Spot (3 * cell.x + i, y, 3 * cell.z + k) for i, k in -1..1, so a
## cell's centre spot is (3 * x, y, 3 * z). Armour has no spots (solid).
## entries: design cells [type, x, y, z, seat, facing, rot, ghost].
static func build(entries: Array) -> Dictionary:
	var out := {}
	for e in entries:
		var type: String = str(e[0])
		if not Doorways.walkable_type(type):
			continue
		var rot: int = int(e[6]) if e.size() > 6 else 0
		var size := DesignLib.footprint(type, rot)
		var facing: String = str(e[5]) if e.size() > 5 else ""
		var plan := of_part(type, size, rot, facing)
		for y in size.y:
			for sp: Vector2i in plan:
				out[Vector3i(int(e[1]) * SPOTS - 1 + sp.x, int(e[2]) + y, int(e[3]) * SPOTS - 1 + sp.y)] = plan[sp]
	return out


## The same entries for a built ship (its cells, sizes, facings).
static func ship_entries(s: Node) -> Array:
	var out := []
	for i in s.types.size():
		var base: Vector3i = Defs.MODULES.get(s.types[i], {}).get("size", Vector3i.ONE)
		var rot := 1 if s.sizes[i] != base and s.sizes[i] == Vector3i(base.z, base.y, base.x) else 0
		var f: String = s.facing_of[i] if i < s.facing_of.size() else ""
		out.append([s.types[i], s.cells[i].x, s.cells[i].y, s.cells[i].z, "", f, rot])
	return out


## Cached spot map of a ship (meta "floor_plan").
static func of_ship(s: Node) -> Dictionary:
	if s.has_meta("floor_plan"):
		return s.get_meta("floor_plan")
	var m := build(ship_entries(s))
	s.set_meta("floor_plan", m)
	return m


static func centre(c: Vector3i) -> Vector3i:
	return Vector3i(c.x * SPOTS, c.y, c.z * SPOTS)


static func open(plan: Dictionary, spot: Vector3i) -> bool:
	return plan.get(spot, MACHINE) != MACHINE


## A cell you can stand in: its centre spot is open.
static func cell_open(plan: Dictionary, c: Vector3i) -> bool:
	return open(plan, centre(c))


## The spots either side of the edge between neighbouring cells a and b on
## one deck (the middle of the shared wall: where a door would stand).
static func edge_spots(a: Vector3i, b: Vector3i) -> Array:
	var d := b - a
	return [centre(a) + d, centre(b) - d]


## Both sides of the edge between a and b are open (a doorway can be there).
static func edge_open(plan: Dictionary, a: Vector3i, b: Vector3i) -> bool:
	if a.y != b.y:
		return cell_open(plan, a) and cell_open(plan, b)
	var sp := edge_spots(a, b)
	return open(plan, sp[0]) and open(plan, sp[1])


## Spot under a point in ship-interior units (Interior: 3 m tiles, origin at
## cell centres).
static func spot_of(local: Vector3, deck: int) -> Vector3i:
	return Vector3i(roundi(local.x / SPOT), deck, roundi(local.z / SPOT))


## Plan rules check (crew test): returns problems as text.
static func audit() -> Array:
	var out := []
	for t in Defs.MODULES:
		if not Doorways.walkable_type(t):
			continue
		var size: Vector3i = Defs.MODULES[t].get("size", Vector3i.ONE)
		var rows: Array = PLANS.get(t, [])
		if not rows.is_empty() and (rows.size() != size.z * SPOTS or str(rows[0]).length() != size.x * SPOTS):
			out.append("%s: its own floor plan is for another size, %d x %d cells" % [t, size.x, size.z])
		var plan := of_part(t, size, 0, "")
		var open_spots := []
		for cz in size.z:
			for cx in size.x:
				var any := false
				for k in SPOTS:
					for i in SPOTS:
						if plan[Vector2i(cx * SPOTS + i, cz * SPOTS + k)] != MACHINE:
							any = true
				if any and plan[Vector2i(cx * SPOTS + 1, cz * SPOTS + 1)] == MACHINE:
					out.append("%s: cell %d,%d has floor but a machine on its centre" % [t, cx, cz])
		for sp: Vector2i in plan:
			if plan[sp] != MACHINE:
				open_spots.append(sp)
		if open_spots.is_empty():
			continue
		var seen := {open_spots[0]: true}
		var todo := [open_spots[0]]
		while not todo.is_empty():
			var q: Vector2i = todo.pop_back()
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = q + d
				if plan.has(n) and plan[n] != MACHINE and not seen.has(n):
					seen[n] = true
					todo.append(n)
		if seen.size() != open_spots.size():
			out.append("%s: its floor is split in two by machines" % t)
	return out
