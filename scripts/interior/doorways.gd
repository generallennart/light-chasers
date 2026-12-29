class_name Doorways
## Doors are BUILT (G, 2026-12-09: "like in Cosmoteer, where you actually do
## have to build the doors, and it costs some resource"). Design doc:
## https://claude.ai/artifact/DTz48HamP6TQDZtjCFaf9t
##
## Who passes where, on the ship grid (one cell = one interior tile):
## - inside one part (a bridge, a 2x2 store): free, it is one room;
## - between two corridor cells (part "hull") on the same deck: free;
## - every other edge between two walkable cells is a WALL until a door is
##   built on it; between decks a deck hatch (a ladder through the floor)
##   is the door.
## A design lists its doors as [x, y, z, w]: the lower cell and w = 0 (door
## to +x), 1 (door to +z) or DECK_HATCH (hatch to the deck above). A design
## without a "doors" list gets auto doors: the fewest doors that let a crew
## member walk from the helm to every room, preferring doors over hatches.
## Pure layout functions: the builder (design entries) and the ship (its
## cell_owner and types) both use them, so they always agree.

const DECK_HATCH := 6
## What one door or deck hatch costs (the economy adds it to the design).
const COST := {"ferrite": 4, "lumen": 1}
const HATCH_WEIGHT := 2.0     # auto doors take two doors before one hatch
const SIX := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, 1, 0), Vector3i(0, -1, 0)]
const STEPS := [Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 1, 0)]


static func key(a: Vector3i, b: Vector3i) -> Vector4i:
	if a.y != b.y:
		var low := a if a.y < b.y else b
		return Vector4i(low.x, low.y, low.z, DECK_HATCH)
	var lo := a if (a.x < b.x or a.z < b.z) else b
	return Vector4i(lo.x, lo.y, lo.z, 0 if a.x != b.x else 1)


static func is_deck_hatch(k: Vector4i) -> bool:
	return k.w == DECK_HATCH


## The two cells a door or deck hatch joins.
static func cells_of(k: Vector4i) -> Array:
	var a := Vector3i(k.x, k.y, k.z)
	var d := Vector3i(0, 1, 0) if k.w == DECK_HATCH else (Vector3i(1, 0, 0) if k.w == 0 else Vector3i(0, 0, 1))
	return [a, a + d]


static func walkable_type(t: String) -> bool:
	return Defs.family(t) != "armor"


static func corridor_type(t: String) -> bool:
	return Defs.family(t) == "hull"


## A cell crew can stand in: a walkable part whose floor plan leaves the
## cell's centre open (a nozzle or barrel cell is all machine).
static func open_cell(at: Dictionary, types: Array, c: Vector3i, plan := {}) -> bool:
	var i: int = at.get(c, -1)
	return i >= 0 and walkable_type(types[i]) and (plan.is_empty() or FloorPlan.cell_open(plan, c))


## at: cell -> part index, types: part types. Neighbouring cells a, b.
## plan: FloorPlan spots; machines in the way close an edge.
static func free_pass(at: Dictionary, types: Array, a: Vector3i, b: Vector3i, plan := {}) -> bool:
	var ia: int = at.get(a, -1)
	var ib: int = at.get(b, -1)
	if not open_cell(at, types, a, plan) or not open_cell(at, types, b, plan):
		return false
	if not plan.is_empty() and not FloorPlan.edge_open(plan, a, b):
		return false
	if ia == ib:
		return true
	return a.y == b.y and corridor_type(types[ia]) and corridor_type(types[ib])


## True where a door (or deck hatch) could stand: two walkable cells that
## do not join by themselves.
## The door stands on the middle of the shared wall: both sides of it must
## be open floor in the parts' floor plans.
static func can_hold(at: Dictionary, types: Array, k: Vector4i, plan := {}) -> bool:
	var ab := cells_of(k)
	if not open_cell(at, types, ab[0], plan) or not open_cell(at, types, ab[1], plan):
		return false
	if not plan.is_empty() and not FloorPlan.edge_open(plan, ab[0], ab[1]):
		return false
	return not free_pass(at, types, ab[0], ab[1], plan)


static func _layout(cells: Array) -> Array:
	var types := []
	for c in cells:
		types.append(str(c[0]))
	return [DesignLib.owners(cells), types, FloorPlan.build(cells)]


## The doors of a design as keys: its own list (only those that still fit),
## or auto doors when it has none.
static func of_design(d: Dictionary) -> Array:
	var cells: Array = d.get("cells", [])
	if not d.has("doors"):
		return auto(cells)
	var lay := _layout(cells)
	var out := []
	for e in d.doors:
		if e is Array and e.size() >= 4:
			var k := Vector4i(int(e[0]), int(e[1]), int(e[2]), int(e[3]))
			if can_hold(lay[0], lay[1], k, lay[2]) and not out.has(k):
				out.append(k)
	out.sort()
	return out


static func to_list(keys: Array) -> Array:
	var out := []
	for k: Vector4i in keys:
		out.append([k.x, k.y, k.z, k.w])
	return out


## Rooms: walkable cells joined by free passage get one room id.
static func _rooms(at: Dictionary, types: Array, plan := {}) -> Dictionary:
	var room := {}
	var cells: Array = at.keys()
	cells.sort()
	var next := 0
	for c: Vector3i in cells:
		if room.has(c) or not open_cell(at, types, c, plan):
			continue
		var todo := [c]
		room[c] = next
		while not todo.is_empty():
			var t: Vector3i = todo.pop_back()
			for d in SIX:
				var n: Vector3i = t + d
				if not room.has(n) and free_pass(at, types, t, n, plan):
					room[n] = next
					todo.append(n)
		next += 1
	return room


## The cell crew start from: the best command part (helm, bridge ...),
## else the first walkable cell.
static func _start(at: Dictionary, types: Array, cells: Array, plan := {}) -> Vector3i:
	var best := -1
	var best_cp := 0
	for i in cells.size():
		var cp: int = Defs.MODULES.get(types[i], {}).get("cp_supply", 0)
		if cp > best_cp:
			best_cp = cp
			best = i
	if best >= 0:
		for p in DesignLib.covered(cells[best]):
			if open_cell(at, types, p, plan):
				return p
	var keys: Array = at.keys()
	keys.sort()
	for c: Vector3i in keys:
		if open_cell(at, types, c, plan):
			return c
	return Vector3i.ZERO


## Fewest doors that connect every room to the helm by the shortest walk
## (Dijkstra over rooms; a door costs 1, a deck hatch HATCH_WEIGHT; ties go
## to the lowest key, so every machine computes the same doors).
static func auto(cells: Array) -> Array:
	return complete(cells, [], [])


## The doors a design keeps plus the fewest new ones that make every room
## reachable from the helm (builder "auto doors": your own doors stay, a new
## part gets one door on the shortest walk if it can't be reached yet).
static func complete(cells: Array, keep: Array, banned := []) -> Array:
	var lay := _layout(cells)
	var at: Dictionary = lay[0]
	var types: Array = lay[1]
	var plan: Dictionary = lay[2]
	var room := _rooms(at, types, plan)
	if room.is_empty():
		return []
	# Room graph: room -> [[weight, key, other room], ...]
	var kept := {}
	for k in keep:
		if can_hold(at, types, k, plan):
			kept[k] = true
	var links := {}
	var keys := {}
	for c: Vector3i in room:
		for d in STEPS:
			var n: Vector3i = c + d
			if not room.has(n) or room[n] == room[c]:
				continue
			var k := key(c, n)
			if keys.has(k) or banned.has(k) or not can_hold(at, types, k, plan):
				continue
			keys[k] = true
			var w := HATCH_WEIGHT if d.y != 0 else 1.0
			if kept.has(k):
				w = 0.0
			for pair in [[room[c], room[n]], [room[n], room[c]]]:
				if not links.has(pair[0]):
					links[pair[0]] = []
				links[pair[0]].append([w, k, pair[1]])
	for r in links:
		links[r].sort()
	var start: Vector3i = _start(at, types, cells, plan)
	var root: int = room.get(start, room.values().min())
	var dist := {root: 0.0}
	var done := {}
	var via := {}
	var out := []
	while true:
		var best := -1
		var best_d := INF
		for r in dist:
			if not done.has(r) and dist[r] < best_d:
				best_d = dist[r]
				best = r
		if best < 0:
			break
		done[best] = true
		if via.has(best) and not kept.has(via[best]):
			out.append(via[best])
		for l in links.get(best, []):
			var nd: float = best_d + l[0]
			if not done.has(l[2]) and (not dist.has(l[2]) or nd < dist[l[2]] or (nd == dist[l[2]] and l[1] < via[l[2]])):
				dist[l[2]] = nd
				via[l[2]] = l[1]
	out.append_array(kept.keys())
	out.sort()
	return out


## Every edge where a door or deck hatch could stand (a door everywhere).
static func every_spot(cells: Array) -> Array:
	var lay := _layout(cells)
	var out := {}
	for c: Vector3i in lay[0]:
		for d in STEPS:
			var k := key(c, c + d)
			if can_hold(lay[0], lay[1], k, lay[2]):
				out[k] = true
	var keys: Array = out.keys()
	keys.sort()
	return keys


## Part indices no crew member can walk to from the helm with these doors
## (walkable parts only; armour does not count).
## reached, when given, is filled with every cell they do walk to.
static func unreachable(cells: Array, doors: Array, reached := {}) -> Array:
	var lay := _layout(cells)
	var at: Dictionary = lay[0]
	var types: Array = lay[1]
	var plan: Dictionary = lay[2]
	if at.is_empty():
		return []
	var built := {}
	for k in doors:
		built[k] = true
	var start := _start(at, types, cells, plan)
	var seen := reached
	seen[start] = true
	var todo := [start]
	while not todo.is_empty():
		var t: Vector3i = todo.pop_back()
		for d in SIX:
			var n: Vector3i = t + d
			if seen.has(n) or not at.has(n):
				continue
			if free_pass(at, types, t, n, plan) or (built.has(key(t, n)) and can_hold(at, types, key(t, n), plan)):
				seen[n] = true
				todo.append(n)
	var out := []
	for i in cells.size():
		if not walkable_type(types[i]):
			continue
		var ok := false
		var any_open := false
		for p in DesignLib.covered(cells[i]):
			any_open = any_open or open_cell(at, types, p, plan)
			if seen.has(p):
				ok = true
				break
		if not ok and any_open:
			out.append(i)
	return out


## Doors and deck hatches in a list of keys: Vector2i(doors, hatches).
static func count(keys: Array) -> Vector2i:
	var out := Vector2i.ZERO
	for k: Vector4i in keys:
		if is_deck_hatch(k):
			out.y += 1
		else:
			out.x += 1
	return out
