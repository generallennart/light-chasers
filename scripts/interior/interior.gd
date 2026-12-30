class_name ShipInterior
extends Node3D
## The inside of a ship: "ships have a life inside of them".
##
## ONE SHIP MODEL: the interior is the inside of the real ship. Every module
## cell of the ship's grid is a room (or corridor) in exactly the same place,
## on the deck of its own height: the shield generator inside sits where the
## shield generator is outside. Armour cells are solid. Decks connect through
## ladders where two rooms are stacked.
##
## The node is a child of the ship, scaled by combat_ship.CELL / TILE, so its
## own units are "crew metres" (a tile is TILE wide, a body 1.8 tall) while in
## the world each tile is exactly one ship cell. Crew positions are stored in
## these interior-local units. The host only uses the static layout
## functions; clients also build and animate the geometry.
##
## Tiles are Vector3i(x, deck, z) = the module cell itself.

const TILE := Unit.CELL
## Walls are cut down to waist-chest height (doll-house cutaway, like The
## Sims or FTL seen from above) so the raised camera sees into every room.
const WALL_H := 1.5
const BODY_Y := 0.9
const BODY_R := 0.35
## How far a crew member reaches from where they stand (to a tile centre).
const REACH := TILE * 0.8   # was 2.4 at 3 m cells: never quite the next tile centre
const STRUCTURE := ["hull", "armor"]
const FLAT := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const UPDOWN := [Vector3i(0, 1, 0), Vector3i(0, -1, 0)]


## Hull, armour and armour-shaped parts (wedge, nose): no machine, no room.
static func is_structure(type: String) -> bool:
	return Defs.family(type) in STRUCTURE

var ship: Node
var _tile_nodes: Dictionary = {}     # Vector3i -> {"floor": mat, "light": OmniLight3D, "root": Node3D}
var _machines: Array = []            # per module: {"mat", "node", "label"} or null
var _wall_mat: StandardMaterial3D
var _trim_mat: StandardMaterial3D
var _hl_part := -1
var _cap_mat: StandardMaterial3D
var _hl_node: Node3D
var _hl_mat: StandardMaterial3D
## Graphics Low fakes the room lamps (see _ready / the floor update).
var _fake_light := Quality.level == Quality.LOW
const CALM_ROOM := 0.6   # light of a calm floor's own, times its colour
const CALM_HALL := 0.8
const FAKE_LIGHT := Color(0.2, 0.19, 0.17)
var _fire_fx: Dictionary = {}        # Vector3i -> Node3D
var _door_nodes: Dictionary = {}     # Vector4i -> MeshInstance3D
var _breach_fx: Dictionary = {}      # Vector3i -> Node3D
var _sever_fx: Dictionary = {}       # Vector3i -> Node3D (destroyed corridor: hole onto space)
var _decks: Dictionary = {}          # deck -> Node3D (all geometry of that deck)
## Text shows only for the room you stand in (FTL: icons carry the meaning,
## words appear up close): [Label3D, [tiles it belongs to]].
var _near_labels: Array = []
## Tab room names for the flat overlay: [world position, text, colour, kind, you stand in it].
var near_flat: Array = []


# --- Layout (host and clients) ----------------------------------------------------

## Vector3i tile -> module indices in that cell.
static func tiles(s: Node) -> Dictionary:
	if s.has_meta("interior_tiles"):
		return s.get_meta("interior_tiles")
	var out := {}
	for i in s.cells.size():
		for t: Vector3i in s.cells_of(i):
			if not out.has(t):
				out[t] = []
			out[t].append(i)
	s.set_meta("interior_tiles", out)
	return out


## Floor height of a deck in interior units (the bottom of the ship cell).
static func floor_y(deck: int) -> float:
	return deck * TILE - TILE / 2.0


static func tile_of(local: Vector3) -> Vector3i:
	return Vector3i(roundi(local.x / TILE), roundi((local.y - BODY_Y + TILE / 2.0) / TILE), roundi(local.z / TILE))


## Where a standing body's centre is on tile t.
## Every body walks as one shape (BODY_R), but a Rock is wider than that: how
## far (x, z) to draw a figure off its spot so that its shoulders do not stand
## through a wall or a shut door. girth = half its width and half its depth.
static func stand_clear(s: Node, local: Vector3, yaw: float, girth: Vector2) -> Vector3:
	var c := tile_of(local)
	var mid := tile_center(c)
	var out := Vector3.ZERO
	for ax: int in [0, 2]:
		var reach := absf(cos(yaw)) * girth.x + absf(sin(yaw)) * girth.y if ax == 0 else absf(sin(yaw)) * girth.x + absf(cos(yaw)) * girth.y
		var room := {}
		for way: int in [-1, 1]:
			var n := c
			n[ax] += way
			if walkable(s, n) and connected(s, c, n) and not door_blocks(s, c, n):
				continue
			# The wall stands on the tile's edge.
			room[way] = TILE * 0.5 - WALL_HALF_T - way * (local[ax] - mid[ax]) - reach
		var push := 0.0
		for way: int in room:
			push -= way * maxf(0.0, -float(room[way]))
		out[ax] = clampf(push, -0.3, 0.3)
	return out


static func tile_center(t: Vector3i) -> Vector3:
	return Vector3(t.x * TILE, floor_y(t.y) + BODY_Y, t.z * TILE)


## Tiles you can walk on: any module cell that is not armour.
static func walkable(s: Node, t: Vector3i) -> bool:
	var c := _walk_cache(s)
	var v = c.get(t)
	if v == null:
		v = _walkable_raw(s, t) and not severed(s, t)
		c[t] = v
	return v


## Perf: walkable() answers per ship and tile, kept until a part is lost,
## rebuilt or retyped (checked once per tick; air, doors, paths and packing
## ask it thousands of times a second).
static func _walk_cache(s: Node) -> Dictionary:
	# Lost/rebuilt parts (tiny byte arrays) are checked every call; the part
	# types once per tick.
	var holes: int = hash(s.get("ghost")) ^ (hash(s.get("lost")) * 3)
	var stamp := Engine.get_physics_frames() * 4096 + Engine.get_process_frames() % 4096
	var m = s.get_meta("walk_cache") if s.has_meta("walk_cache") else null
	if m != null and m[0] == stamp and m[3] == holes:
		return m[2]
	var key: int = holes ^ (hash(s.types) * 7) ^ s.types.size()
	if m != null and m[1] == key:
		m[0] = stamp
		return m[2]
	var fresh := {}
	s.set_meta("walk_cache", [stamp, key, fresh, holes])
	return fresh


static func _walkable_raw(s: Node, t: Vector3i) -> bool:
	var col: Array = tiles(s).get(t, [])
	return not col.is_empty() and Defs.family(s.types[col[0]]) != "armor" and FloorPlan.cell_open(FloorPlan.of_ship(s), t)


## Pathways are targets (G 2026-12-09, as in Cosmoteer): a destroyed corridor
## cell is gone, open to space; crew beyond it are cut off until it is rebuilt
## (hold R from the edge) or they go round. PROVISIONAL knob: which families
## vanish when destroyed (rooms stay FTL-style broken and walkable).
const SEVER_FAMILIES: Array[String] = []   # G 2026-12-10: broken parts stay walkable (was ["hull"])
## PROVISIONAL (weapons' reading, with G via vision): every destroyed part is
## a hole, not only corridors. Unbuilt (ghost) parts, e.g. slots left by a
## section that broke off, are always holes.
const SEVER_ALL_DESTROYED := false


static func part_severed(s: Node, i: int) -> bool:
	# A PLANNED (never built) ghost slot is sealed floor you build from; only
	# parts destroyed in the match (part_gone: ghost + lost) are holes.
	# G 2026-12-10 answer 1: two stages for every part. Broken (hp 0) stays
	# walkable FTL-style; DESTROYED (weapons' ship.part_gone, stage 2) breaks
	# off and leaves a hole. Until that hook exists, the old knob rules.
	if s.has_method("part_gone"):
		return s.part_gone(i)
	return s.hp[i] <= 0.0 and (SEVER_ALL_DESTROYED or Defs.family(s.types[i]) in SEVER_FAMILIES)


static func severed(s: Node, t: Vector3i) -> bool:
	var col: Array = tiles(s).get(t, [])
	return not col.is_empty() and part_severed(s, col[0])


## Destroyed pathway tiles right now.
static func severed_tiles(s: Node) -> Array:
	var out := []
	for i in s.types.size():
		if part_severed(s, i):
			out.append_array(s.cells_of(i))
	return out


## All six neighbours (Doorways.STEPS holds only the three positive ones,
## enough for listing each pair once but not for walking).
const NEIGHBOURS: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, 1, 0), Vector3i(0, -1, 0)]


## Tiles a crew member at `from` can walk to (own crew pass closed doors).
## `past` (tile, next tile -> bool) false = no step from the one to the other.
static func reachable(s: Node, from: Vector3i, past := Callable()) -> Dictionary:
	# Kept with walkable()'s answers, until a part is lost or built (the empty
	# helm's plate asks in every picture).
	var kept := _walk_cache(s)
	var ask := [from, links(s).size()]
	if not past.is_valid() and kept.has(ask):
		return kept[ask].duplicate()
	var seen := {from: true}
	var todo := [from]
	while not todo.is_empty():
		var t: Vector3i = todo.pop_back()
		for d: Vector3i in NEIGHBOURS:
			var n: Vector3i = t + d
			if not seen.has(n) and walkable(s, n) and connected(s, t, n) and (not past.is_valid() or past.call(t, n)):
				seen[n] = true
				todo.append(n)
	if not past.is_valid():
		kept[ask] = seen.duplicate()
	return seen


## Is a tile next to a destroyed pathway (its air leaks out there)?
static func open_to_space(s: Node, t: Vector3i) -> bool:
	for d: Vector3i in NEIGHBOURS:
		var n: Vector3i = t + d
		if severed(s, n) and links(s).has(Doorways.key(t, n)):
			return true
	return false


## A body fits here: its tile is walkable, and wherever it reaches into a
## neighbouring tile there is a way through (same part, corridor to
## corridor, or a built door it stands in front of). Walls between parts
## are real (Doorways).
static func can_stand(s: Node, local: Vector3) -> bool:
	var c := tile_of(local)
	if not walkable(s, c):
		return false
	# Machines inside parts (FloorPlan spots) are solid.
	var plan := FloorPlan.of_ship(s)
	for d in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		if not FloorPlan.open(plan, FloorPlan.spot_of(local + Vector3(d.x, 0, d.y) * SPOT_R, c.y)):
			return false
	for d in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var t := tile_of(local + Vector3(d.x, 0, d.y) * BODY_R)
		if t != c and not _reach_into(s, c, t, local):
			return false
	return true


## Half the width of a doorway a body's centre must be within to lean or
## step through it (the visible opening is 1.3 m).
const DOOR_PASS := 0.42 * FloorPlan.SPOT   # 0.42 at 1 m spots
## How far a body reaches into machine spots (FloorPlan, 1 m lanes): a bit
## less than BODY_R so a 1 m lane between machines is easy to walk.
const SPOT_R := 0.22 * FloorPlan.SPOT   # scales with the spot (0.22 at 1 m spots)


## Can a body standing in tile c (centre at local) overlap neighbour t?
static func _reach_into(s: Node, c: Vector3i, t: Vector3i, local: Vector3) -> bool:
	if not walkable(s, t):
		return false
	var dx := t.x - c.x
	var dz := t.z - c.z
	if absi(dx) + absi(dz) == 1:
		return _through(s, c, t, local)
	var cx := c + Vector3i(dx, 0, 0)
	var cz := c + Vector3i(0, 0, dz)
	return (walkable(s, cx) and _through(s, c, cx, local) and connected(s, cx, t)) \
		or (walkable(s, cz) and _through(s, c, cz, local) and connected(s, cz, t))


## Same-deck neighbours: open passage, or a built door the body lines up with.
static func _through(s: Node, a: Vector3i, b: Vector3i, local: Vector3) -> bool:
	var k := Doorways.key(a, b)
	if not connected(s, a, b):
		return false
	if not s.door_set.has(k):
		return true   # open passage: same part or corridor to corridor
	return absf(_along_door(a, b, local)) <= DOOR_PASS


## Offset of a body from the middle of the doorway between a and b, along it.
static func _along_door(a: Vector3i, b: Vector3i, local: Vector3) -> float:
	if a.x != b.x:
		return local.z - a.z * TILE
	return local.x - a.x * TILE


## The cell of part i with the lowest x and z: where its floor plan starts.
static func low_corner(s: Node, i: int) -> Vector3i:
	var lo: Vector3i = s.cells[i]
	for c: Vector3i in s.cells_of(i):
		lo = Vector3i(mini(lo.x, c.x), lo.y, mini(lo.z, c.z))
	return lo


## Neighbouring tiles joined: free passage or a built door / deck hatch
## (open, closed or broken: closed doors only stop enemies, see door_blocks).
static func connected(s: Node, a: Vector3i, b: Vector3i) -> bool:
	return links(s).has(Doorways.key(a, b)) and not severed(s, a) and not severed(s, b)


## Every joined pair of neighbouring tiles as a Doorways key (cached: the
## grid and the built doors never change during a match; air and fire ask
## this every tick).
static func links(s: Node) -> Dictionary:
	if s.has_meta("interior_links"):
		return s.get_meta("interior_links")
	var out := {}
	for t: Vector3i in tiles(s):
		if not _walkable_raw(s, t):
			continue
		for d in Doorways.STEPS:
			var n: Vector3i = t + d
			if not _walkable_raw(s, n):
				continue
			var k := Doorways.key(t, n)
			if Doorways.free_pass(s.cell_owner, s.types, t, n, FloorPlan.of_ship(s)) or s.door_set.has(k):
				out[k] = true
	s.set_meta("interior_links", out)
	return out


## Air and fire pass between neighbouring tiles a and b: joined and not
## held by a closed door.
static func edge_open(s: Node, a: Vector3i, b: Vector3i) -> bool:
	return connected(s, a, b) and not door_blocks(s, a, b)


## A hand shot from a to b (ship-local) gets through: same deck, and every
## tile step along the line crosses free passage or an open door (walls,
## closed doors and decks stop pistol and drone shots; vision r4).
static func line_of_sight(s: Node, a: Vector3, b: Vector3) -> bool:
	var ta := tile_of(a)
	var tb := tile_of(b)
	if ta.y != tb.y:
		return false
	var flat := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var steps := maxi(1, ceili(flat.length() / (TILE * 0.25)))
	var t := ta
	for i in range(1, steps + 1):
		var p := a.lerp(b, float(i) / steps)
		var n := Vector3i(roundi(p.x / TILE), ta.y, roundi(p.z / TILE))
		if n == t:
			continue
		var dx := Vector3i(n.x - t.x, 0, 0)
		var dz := Vector3i(0, 0, n.z - t.z)
		if dx == Vector3i.ZERO or dz == Vector3i.ZERO:
			if not edge_open(s, t, n):
				return false
		elif not ((edge_open(s, t, t + dx) and edge_open(s, t + dx, n)) or (edge_open(s, t, t + dz) and edge_open(s, t + dz, n))):
			return false
		t = n
	return true


## Dedicated corridors (hull cells) walk faster than rooms full of machines
## (G 2026-12-09, as in Cosmoteer).
const CORRIDOR_SPEED := 1.5


static func walk_speed(s: Node, local: Vector3) -> float:
	var col: Array = tiles(s).get(tile_of(local), [])
	if not col.is_empty() and Defs.family(s.types[col[0]]) == "hull":
		return Defs.WALK_SPEED * CORRIDOR_SPEED
	return Defs.WALK_SPEED


## Slide a step along walls: try the full move, then each axis alone.
## Closed doors stop enemies (friendly crew open them as they pass). A body
## pushing at a wall next to a doorway is steered into the doorway.
static func move(s: Node, from: Vector3, step: Vector3, friendly := true) -> Vector3:
	step.y = 0.0
	for to in [from + step, from + Vector3(step.x, 0, 0), from + Vector3(0, 0, step.z)]:
		if to.distance_squared_to(from) < 0.000001:
			continue
		if can_stand(s, to) and _may(s, tile_of(from), tile_of(to), friendly):
			return to
	var funnel := _funnel(s, from, step)
	if funnel != from and can_stand(s, funnel) and _may(s, tile_of(from), tile_of(funnel), friendly):
		return funnel
	# Snagged on a machine corner: slide sideways toward the middle of the
	# 1 m lane you are walking along.
	var lane := _lane(from, step)
	if lane != from and can_stand(s, lane) and _may(s, tile_of(from), tile_of(lane), friendly):
		return lane
	return from


static func _may(s: Node, a: Vector3i, b: Vector3i, friendly: bool) -> bool:
	return (friendly or not door_blocks(s, a, b)) and not RoomSeal.stops(s, a, b)


static func _lane(from: Vector3, step: Vector3) -> Vector3:
	var len := step.length()
	if len < 0.0001:
		return from
	if absf(step.x) >= absf(step.z):
		var off := from.z - roundf(from.z / FloorPlan.SPOT) * FloorPlan.SPOT
		if absf(off) < 0.02:
			return from
		return from + Vector3(0, 0, -signf(off) * minf(len, absf(off)))
	var offx := from.x - roundf(from.x / FloorPlan.SPOT) * FloorPlan.SPOT
	if absf(offx) < 0.02:
		return from
	return from + Vector3(-signf(offx) * minf(len, absf(offx)), 0, 0)


## Walking into the wall beside a doorway: slide along the wall toward the
## doorway's middle so doors are easy to hit with WASD.
static func _funnel(s: Node, from: Vector3, step: Vector3) -> Vector3:
	var c := tile_of(from)
	var len := step.length()
	if len < 0.0001:
		return from
	for d: Vector3i in FLAT:
		if Vector3(d.x, 0, d.z).dot(step / len) < 0.5:
			continue
		var n := c + d
		if not walkable(s, n) or Doorways.free_pass(s.cell_owner, s.types, c, n, FloorPlan.of_ship(s)) or not s.door_set.has(Doorways.key(c, n)):
			continue
		var off := _along_door(c, n, from)
		if absf(off) <= DOOR_PASS:
			continue
		var move_by := -signf(off) * minf(len, absf(off) - DOOR_PASS * 0.5)
		return from + (Vector3(0, 0, move_by) if d.x != 0 else Vector3(move_by, 0, 0))
	return from


## Ladder: the tile above (dir 1) or below (dir -1) if both are rooms.
## Returns the new position, or from if there is no way.
static func climb(s: Node, from: Vector3, dir: int) -> Vector3:
	var t := tile_of(from)
	var n := t + Vector3i(0, dir, 0)
	if not walkable(s, n) or not connected(s, t, n) or RoomSeal.stops(s, t, n):
		return from
	var to := tile_center(n)
	to.x = from.x
	to.z = from.z
	if can_stand(s, to):
		return to
	# A machine stands right above/below the ladder: step off at the nearest
	# open spot of that tile (QA r4: the climb failed or put you in a wall).
	return open_spot(s, n, from)


## The standing spot of tile n nearest to `near` (flat); `near` if none.
static func open_spot(s: Node, n: Vector3i, near: Vector3) -> Vector3:
	var best := near
	var best_d := INF
	var c := tile_center(n)
	var steps := 7
	for ix in steps:
		for iz in steps:
			var p := c + Vector3((ix / float(steps - 1) - 0.5) * TILE * 0.9, 0, (iz / float(steps - 1) - 0.5) * TILE * 0.9)
			var d := Vector2(p.x - near.x, p.z - near.z).length()
			if d < best_d and tile_of(p) == n and can_stand(s, p):
				best_d = d
				best = p
	return best


## A ladder: a built deck hatch (or one tall part) joins t and the tile above/below.
static func has_ladder(s: Node, t: Vector3i, dir: int) -> bool:
	return walkable(s, t) and connected(s, t, t + Vector3i(0, dir, 0))


# --- Doors (FTL): between a room and its neighbours on the same deck -------------

const DOOR_OPEN := 0
const DOOR_CLOSED := 1
const DOOR_BROKEN := -1


## Door key: the lower tile plus the axis to its neighbour (0 = +x, 1 = +z).
static func door_key(a: Vector3i, b: Vector3i) -> Vector4i:
	var lo := a if (a.x < b.x or a.z < b.z) else b
	return Vector4i(lo.x, lo.y, lo.z, 0 if a.x != b.x else 1)


static func door_tiles(k: Vector4i) -> Array:
	var a := Vector3i(k.x, k.y, k.z)
	if is_hatch(k):
		return [a, a]
	return [a, a + (Vector3i(1, 0, 0) if k.w == 0 else Vector3i(0, 0, 1))]


## Outer hatches (part "hatch") live in the same door table: key w = 2 + the
## FLAT index of the outer wall they sit in. Open (or broken) = the room vents.
static func is_hatch(k: Vector4i) -> bool:
	return k.w >= 2


static func hatch_dir(k: Vector4i) -> Vector3i:
	return FLAT[clampi(k.w - 2, 0, 3)]


static func is_room(s: Node, t: Vector3i) -> bool:
	var col: Array = tiles(s).get(t, [])
	return not col.is_empty() and not is_structure(s.types[col[0]])


## Every doorway of the ship: its built doors, then its outer hatches.
static func door_edges(s: Node) -> Array:
	if s.has_meta("door_edges"):
		return s.get_meta("door_edges")
	var out := []
	# Built doors only (Doorways): a wall between parts has no door until one
	# is built. Deck hatches are ladders, not part of the door table.
	var built: Array = s.door_set.keys()
	built.sort()
	for k: Vector4i in built:
		if not Doorways.is_deck_hatch(k):
			out.append(k)
	# Outer hatches: in the first outer wall of the hatch cell (or its floor).
	for i in s.types.size():
		if s.types[i] == "hatch":
			var c: Vector3i = s.cells[i]
			var side := 0
			for n in FLAT.size():
				if not walkable(s, c + FLAT[n]):
					side = n
					break
			out.append(Vector4i(c.x, c.y, c.z, 2 + side))
	s.set_meta("door_edges", out)
	return out


static func default_doors(s: Node) -> Dictionary:
	var d := {}
	for k in door_edges(s):
		d[k] = DOOR_CLOSED
	return d


## True if air, fire and enemies can not pass between neighbouring tiles a, b.
## Ladders between decks are open hatches.
static func door_blocks(s: Node, a: Vector3i, b: Vector3i) -> bool:
	if a == b or a.y != b.y:
		return false
	return s.doors.get(door_key(a, b), DOOR_OPEN) == DOOR_CLOSED


## Nearest doorway on the same deck within reach of local (empty or [key]).
static func nearest_door(s: Node, local: Vector3, reach := 2.0) -> Array:
	var best = null
	var best_d := reach
	var deck := tile_of(local).y
	for k in door_edges(s):
		if k.y != deck:
			continue
		var mid := door_mid(k)
		var d := Vector2(mid.x - local.x, mid.z - local.z).length()
		if d < best_d:
			best_d = d
			best = k
	return [best] if best != null else []


## How far a body at `local` with facing `yaw` is turned away from `at`: 0 to
## PI. Right under your feet, or with no facing given, it is neither.
static func turned(local: Vector3, yaw: float, at: Vector3) -> float:
	var to := Vector2(at.x - local.x, at.z - local.z)
	if is_nan(yaw) or to.length() < 0.3:
		return PI / 3.0
	return absf(Vector2(-sin(yaw), -cos(yaw)).angle_to(to))


## Can hands get at door k from tile `here`: a door of your own tile, or of one
## beside it that is open to you. Never through a wall or another shut door (28
## Dec: a boarder broke the cockpit's door from the hatch, a room away).
static func at_hand(s: Node, here: Vector3i, k: Vector4i) -> bool:
	for t: Vector3i in door_tiles(k):
		if t == here or connected(s, here, t) and not door_blocks(s, here, t):
			return true
	return false


## The door R works on, among those in reach: the one you face, not the nearest
## (vision 24 Dec, QA r24). Without a facing the nearest. Boarders break shut
## ones, the crew (`ours`) mends broken or damaged ones; an open one has
## nothing to do.
static func work_door(s: Node, local: Vector3, yaw := NAN, ours := false) -> Array:
	var best := []
	var best_d := INF
	for k in door_edges(s):
		if k.y != tile_of(local).y:
			continue
		var state: int = s.doors.get(k, DOOR_OPEN)
		var hurt: Array = s.door_work.get(k, [0, false])
		if not (state == DOOR_CLOSED if not ours else state == DOOR_BROKEN or state == DOOR_CLOSED and float(hurt[0]) > 0.0 and not hurt[1]):
			continue
		var mid := door_mid(k)
		var d := Vector2(mid.x - local.x, mid.z - local.z).length()
		if d >= 1.6 or not at_hand(s, tile_of(local), k):
			continue
		d += turned(local, yaw, mid) * 4.0
		if d < best_d:
			best_d = d
			best = [k]
	return best


const DOOR_REACH := 2.2   # m, for E

## The door E opens, shuts or bolts: the one you face, like R's (QA, 25 Dec: up
## from the seat, eyes on the open door to a hole, and E opened the one behind).
## An open door your air goes out of comes first, wherever you look. A broken
## one is no door for E.
static func use_door(s: Node, local: Vector3, yaw := NAN) -> Array:
	var here := tile_of(local)
	var leak: Array = Hazards.hole_door(s, Hazards.leak_now(s, here)[1])
	var best := []
	var best_d := INF
	for k in door_edges(s):
		var mid := door_mid(k)
		var d := Vector2(mid.x - local.x, mid.z - local.z).length()
		if k.y != here.y or d >= DOOR_REACH or s.doors.get(k, DOOR_OPEN) == DOOR_BROKEN or not at_hand(s, here, k):
			continue
		if [k] == leak and s.doors.get(k, DOOR_OPEN) == DOOR_OPEN:
			return [k]
		d += turned(local, yaw, mid) * 4.0
		if d < best_d:
			best_d = d
			best = [k]
	return best


## What R does here besides fire and breach: {door} or {part} or {}. A door in
## reach goes first, unless you turn your back on it and face the part. Every
## peer asks this one function, so the prompt and the host agree.
static func fix_job(s: Node, local: Vector3, yaw: float, ours: bool) -> Dictionary:
	var door := work_door(s, local, yaw, ours)
	var part := work_target(s, local, ours, false, yaw)
	if not ours and part >= 0 and s.types[part] == "charge":
		return {"part": part}   # defusing goes before a door (QA r21)
	if not door.is_empty() and (part < 0 or turned(local, yaw, door_mid(door[0])) < PI / 3.0 + 0.01 \
			or turned(local, yaw, near_cell_point(s, part, local)) > PI / 4.0):
		return {"door": door[0]}
	return {"part": part} if part >= 0 else {}


## "THE DOOR TO THE MEDBAY", seen from `local` ("THE HATCH" for one).
static func door_name(s: Node, k: Vector4i, local: Vector3, locked := false) -> String:
	if is_hatch(k):
		return "THE HATCH"
	var ts: Array = door_tiles(k)
	var t: Vector3i = ts[1] if tile_center(ts[0]).distance_to(local) < tile_center(ts[1]).distance_to(local) else ts[0]
	var on: Array = tiles(s).get(t, [])
	var lock := "LOCKED " if locked else ""
	return "THE %sDOOR TO THE %s" % [lock, place_name(s.types[on[0]])] if not on.is_empty() else "THIS %sDOOR" % lock


## The same in a key row: "the door to the MEDBAY", "the hatch".
static func door_words(s: Node, k: Vector4i, local: Vector3) -> String:
	return door_name(s, k, local).replace("THE DOOR TO THE", "the door to the").replace("THE HATCH", "the hatch").replace("THIS DOOR", "this door")


## Floor point in the middle of a doorway.
static func door_mid(k: Vector4i) -> Vector3:
	if is_hatch(k):
		var d := Vector3(hatch_dir(k)) * (TILE * 0.45)
		return Vector3(k.x * TILE + d.x, floor_y(k.y), k.z * TILE + d.z)
	var t: Array = door_tiles(k)
	var a: Vector3i = t[0]
	var b: Vector3i = t[1]
	return Vector3((a.x + b.x) * 0.5 * TILE, floor_y(k.y), (a.z + b.z) * 0.5 * TILE)


static func in_reach(s: Node, local: Vector3, module: int) -> bool:
	return _reach_dist(s, local, module) <= REACH


static var _near := []   # [ship, spot, types, floor plan, parts]


## The parts within reach of this spot, lowest number first. Asked again and again
## for the same spot; only another spot or other parts change it.
static func near_parts(s: Node, local: Vector3) -> PackedInt32Array:
	var plan := FloorPlan.of_ship(s)
	var key: int = hash(s.types) ^ hash(s.cells)
	if _near.is_empty() or _near[0] != s.get_instance_id() or _near[1] != local or _near[2] != key or not is_same(_near[3], plan):
		var out := PackedInt32Array()
		for i in s.cells.size():
			if in_reach(s, local, i):
				out.append(i)
		_near = [s.get_instance_id(), local, key, plan, out]
	return _near[4]


## Flat distance from a body to the nearest cell of a module on its deck.
static func _reach_dist(s: Node, local: Vector3, module: int) -> float:
	var deck := tile_of(local).y
	var best := INF
	var plan := FloorPlan.of_ship(s)
	for c: Vector3i in s.cells_of(module):
		if c.y != deck:
			continue
		var center := tile_center(c)
		if FloorPlan.cell_open(plan, c):
			best = minf(best, Vector2(center.x - local.x, center.z - local.z).length())
		else:
			# An all-machine cell (thruster nozzle, gun barrel) is worked from
			# the next tile: reach its edge (QA r4: a Ranger thruster took no
			# battery from right beside it).
			var dx := maxf(0.0, absf(local.x - center.x) - TILE * 0.5)
			var dz := maxf(0.0, absf(local.z - center.z) - TILE * 0.5)
			best = minf(best, Vector2(dx, dz).length() + (REACH - EDGE_REACH))
	return best


## How far from a solid machine cell's edge you can still work it.
const EDGE_REACH := 1.1


## What R (fix) works on from here. Friendly ship: the most damaged part in
## reach. Enemy ship: the nearest working part, systems before hull
## (sabotage). Picking up and plugging in is USE (use_action), not R.
## Where a crew member working part i faces: the middle of its cells on
## their deck (the hero machine stands there; one-cell parts: the cell).
static func near_cell_point(s: Node, i: int, local: Vector3) -> Vector3:
	var deck := tile_of(local).y
	var sum := Vector3.ZERO
	var n := 0
	for c: Vector3i in s.cells_of(i):
		if c.y == deck:
			sum += tile_center(c)
			n += 1
	if n == 0:
		return tile_center(s.cells[i])
	return sum / float(n)


## A part at or above this share of its HP is repaired: R stops offering it
## and its scars clear (one number for both, vision lift 2: a part R had
## finished kept its scar between 99.5 and 99.9 %).
const REPAIRED_FRAC := 0.995

## The part R works on: with a facing the one you face, then the worst (your own
## ship) or the nearest machine (theirs). A live charge goes before all.
static func work_target(s: Node, local: Vector3, friendly: bool, _carrying := false, yaw := NAN) -> int:
	if friendly and s.wreck == 0.0:
		var need := Hulk.needs(s, local)   # aboard a wreck: what stands between you and it first
		if need.size() == 2 and need[1] >= 0 and in_reach(s, local, need[1]):
			return need[1]
	var best := -1
	var best_score := INF
	for i in near_parts(s, local):
		var frac: float = s.hp[i] / s.max_hp[i]
		var d := _reach_dist(s, local, i)
		var score := INF
		var turn := 0.0 if is_nan(yaw) else turned(local, yaw, near_cell_point(s, i, local))
		if friendly:
			if frac < REPAIRED_FRAC:   # (85 / 85 after rounding is not a job)
				score = frac * 10.0 + d * 0.1 + turn * 20.0
				if s.part_gone(i) and s.battle_left > 0.0:
					score += 1000.0   # nothing you can do now: any other job goes first (QA r54)
		elif s.hp[i] > 0.0:
			score = -100.0 if s.types[i] == "charge" else d + turn * 4.0 + (20.0 if is_structure(s.types[i]) else 0.0)
		if score < best_score:
			best_score = score
			best = i
	return best


## Is extinguisher cabinet `module` on ship s empty (someone carries its one)?
static func cabinet_empty(crew: Dictionary, s: Node, module: int) -> bool:
	for p in crew:
		var it: Dictionary = crew[p].get("item", {})
		if it.get("kind", "") == "extinguisher" and it.get("ship", 0) == s.ship_id and it.get("from", -1) == module:
			return true
	return false


## What USE (G) does here, for host and HUD alike: {"do", "module", "text",
## "hold"} or {} when nothing in reach takes or gives anything. c = the crew
## member's entry (carry, item). Hands hold one thing at a time.
##   plug      carrying a power cell: into a gun / shield gen / pod bay that wants it
##   take_cell empty hands at a working reactor whose banks are not full (hold)
##   take_ext  empty hands at a stocked extinguisher cabinet, while something burns
##   put_ext   carrying an extinguisher: back into its (or any empty) cabinet
##   econ_take / econ_put   storage squares and gun magazines (Economy.current)
static func use_action(s: Node, local: Vector3, c: Dictionary, crew: Dictionary, peer := 0) -> Dictionary:
	var carrying: bool = c.get("carry", 0) > 0
	var quick := 1.0 / Skill.rate(c, "carry")   # CARRY: quick hands (vision, 25 Dec)
	var arms_full: bool = c.get("carry", 0) >= Skill.arms(c)
	var item: Dictionary = c.get("item", {})
	var holding: String = item.get("kind", "")
	if s.wreck >= 0.0:
		# A wreck gives and takes nothing; its reactor can be shut down.
		var r := Hulk.reactor_here(s, local) if s.wreck > 0.0 else -1
		return {} if r < 0 else {"do": "shut_down", "module": r, "hold": true, "time": Hulk.SHUT, "text": "Hold {use}: SHUT DOWN THE " + source_word(s.types[r])}
	var econ: Storage = Storage.current
	var order := []
	var broken_sink := -1
	var bay := {}   # a drone bay that can only say why not
	for i in near_parts(s, local):
		order.append([_reach_dist(s, local, i), i])
	order.sort()
	for e in order:
		var i: int = e[1]
		var t: String = Defs.family(s.types[i])
		var ok: bool = s.hp[i] > 0.0
		if holding == "" and BayDrones.kind(s, i) != "":
			var b := BayDrones.use(s, i, int(c.get("carry", 0)))
			if b.get("do", "") != "":
				return b
			if bay.is_empty():
				bay = b
			continue
		if carrying:
			# Energy sinks: per-system batteries (weapons thread) answer
			# cell_sink_wants(i); until then the shared gun / shield banks.
			var wants: bool = s.cell_sink_wants(i) if s.has_method("cell_sink_wants") else ((Defs.MODULES[t].has("weapon") and s.fuel < 100.0) or (t == "shield" and s.shield_power < 100.0) or (t == "pod" and not s.pod_loaded))
			# A broken system "wants" nothing (wants_battery needs hp), so look
			# at its store directly to say why the battery does not go in.
			if not ok and broken_sink < 0 and Supply.kind(s.types[i]) == "energy" and i < s.store.size() and s.store[i] < s.store_max[i] - 0.05:
				broken_sink = i
			if ok and wants:
				return {"do": "plug", "module": i, "hold": true, "time": quick * Defs.CELL_PLUG_TIME, "text": "Hold {use}: plug a battery into the %s" % module_label(t).get_slice("\n", 0)}
			# Nothing wants it: back where it came from (vision, 30 Dec). In a fight you keep it.
			if t == "reactor" and ok and c.get("team", -1) == s.team and spare_battery(s) and s.battle_left <= 0.0:
				return {"do": "put_cell", "module": i, "hold": false, "text": "{use}: put the BATTERY back, nothing needs it"}
			# Arms not full: more batteries from the reactor (G answer 9).
			if not arms_full and t == "reactor" and ok and (s.cell_source_ready(i) if s.has_method("cell_source_ready") else true):
				return {"do": "take_cell", "module": i, "hold": true, "time": quick * Defs.CELL_PICKUP_TIME, "text": "Hold {use}: take another BATTERY (%d / %d)" % [int(c.get("carry", 0)), Skill.arms(c)]}
			continue
		if holding == "extinguisher":
			if t == "extinguisher" and cabinet_empty(crew, s, i):
				return {"do": "put_ext", "module": i, "hold": false, "text": "{use}: put the extinguisher back"}
			# Taking a battery or goods stows the extinguisher back in its
			# cabinet (playtest: holding it used to block every other job).
		elif holding != "":
			# Fresh out of this hold: more of it until the arms are full, and it
			# goes back only after a step away (a held key put it back at once).
			if econ and item.has("at") and t == "cargo":
				if ok and econ.can_pick_up(s, i) == holding and econ.can_take_more(peer, holding):
					return {"do": "econ_take", "module": i, "hold": true, "time": quick * Defs.ITEM_TAKE_TIME, "text": "Hold {use}: take more %s" % Items.label(holding)}
				continue
			if econ and econ.can_put_down(peer, s, i) and _takes(s, i, t, holding):
				if holding == FabGear.PLATE and t in ["armor", "spikes"]:
					return {"do": "econ_put", "module": i, "hold": true, "time": quick * Defs.ITEM_LOAD_TIME, "text": "Hold {use}: bolt the Neutronium plate onto this ARMOUR (%d of %d on this ship)" % [FabGear.plates(s) + 1, FabGear.MAX_PLATES]}
				return {"do": "econ_put", "module": i, "hold": true, "time": quick * Defs.ITEM_LOAD_TIME, "text": "Hold {use}: load the %s into the %s" % [Items.label(holding), module_label(t).get_slice("\n", 0)]}
			# More of the same kind fits in the arms (G answer 9).
			if econ and econ.can_pick_up(s, i) == holding and econ.has_method("can_take_more") and econ.can_take_more(peer, holding):
				return {"do": "econ_take", "module": i, "hold": true, "time": quick * Defs.ITEM_TAKE_TIME, "text": "Hold {use}: take more %s" % Items.label(holding)}
			continue
		# Only while something burns: without air it read as an order (vision, 29 Dec).
		if t == "extinguisher" and ok and not cabinet_empty(crew, s, i) and holding == "" and not s.fires.is_empty():
			return {"do": "take_ext", "module": i, "hold": false, "text": "{use}: take the FIRE EXTINGUISHER ({fix} at a fire is 3x faster with it)"}
		var source_ok: bool = s.cell_source_ready(i) if s.has_method("cell_source_ready") else (s.fuel < 100.0 or s.shield_power < 100.0 or not s.pod_loaded and s.types.has("pod"))
		if t == "reactor" and ok and source_ok:
			return {"do": "take_cell", "module": i, "hold": true, "time": quick * Defs.CELL_PICKUP_TIME, "text": "Hold {use}: take a BATTERY from the %s" % source_word(s.types[i])}
		var kind: String = econ.can_pick_up(s, i) if econ else ""
		if kind != "":
			return {"do": "econ_take", "module": i, "hold": true, "time": quick * Defs.ITEM_TAKE_TIME, "text": "Hold {use}: take %s from the %s" % [Items.label(kind), module_label(t).get_slice("\n", 0)]}
	if not bay.is_empty():
		return bay
	if carrying and broken_sink >= 0:
		# QA r4: a broken part takes no battery; say why instead of the
		# generic "walk to ..." line.
		return {"do": "", "module": -1, "broken": broken_sink, "hold": false, "text": "The %s is BROKEN: hold {fix} to repair it, then plug the battery in" % module_label(Defs.family(s.types[broken_sink])).get_slice("\n", 0)}
	if carrying:
		var n: int = c.get("carry", 0)
		var head := "CARRYING %d BATTERIES" % n if n > 1 else "CARRYING A BATTERY"
		# QA r9: a thruster that wanted it was 1.9 m away, just out of reach,
		# and the line said nothing about it. Name the nearest one that wants
		# a battery and that it is a step away.
		var near_i := -1
		var near_d := 4.0
		if s.has_method("cell_sink_wants"):
			for i in s.cells.size():
				if s.hp[i] > 0.0 and s.cell_sink_wants(i):
					var d := _reach_dist(s, local, i)
					if d < near_d:
						near_d = d
						near_i = i
		if near_i >= 0:
			return {"do": "", "module": -1, "near": near_i, "hold": false, "text": head + ": the %s needs one. Step closer and hold {use}" % module_label(Defs.family(s.types[near_i])).get_slice("\n", 0)}
		if c.get("team", -1) == s.team and spare_battery(s):
			if s.battle_left > 0.0:
				return {"do": "", "module": -1, "hold": false, "text": head + ": all are full, the fight empties one soon"}
			return {"do": "", "module": -1, "hold": false, "text": "NOTHING NEEDS A BATTERY · put it back at the %s" % source_word(Array(s.types).filter(func(t): return Defs.family(t) == "reactor")[0]) if s.has_power() else "NOTHING NEEDS A BATTERY: no reactor to put it back in"}
		return {"do": "", "module": -1, "hold": false, "text": head + ": walk to a gun, shield, cockpit, thruster or pod bay and hold {use}"}
	if holding == FabGear.PLATE and FabGear.plates(s) >= FabGear.MAX_PLATES:
		return {"do": "", "module": -1, "hold": false, "text": "This ship has its %d Neutronium plates: keep this one until one breaks" % FabGear.MAX_PLATES}
	if holding != "" and holding != "extinguisher" and econ:
		return {"do": "", "module": -1, "hold": false, "text": econ.item_label(peer)}
	return {}


## No part of this ship that works wants a battery: one in your arms has nowhere to go.
static func spare_battery(s: Node) -> bool:
	return not range(s.types.size()).any(func(i: int) -> bool: return s.cell_sink_wants(i))


## Would part i take carried goods of this kind? (Storage's sinks are per
## kind, not per part: without this every console offered to "load the
## shells".) Rounds only into a gun of that ammo with room, batteries only
## into a system that wants one; storage takes anything.
static func _takes(s: Node, i: int, fam: String, kind: String) -> bool:
	if fam == "cargo":
		return true
	if kind in ["shell", "rocket"]:
		return Supply.ammo_kind(s.types[i]) == kind and (s.ammo_room(i) > 0 if s.has_method("ammo_room") else true)
	if kind == "battery":
		return s.cell_sink_wants(i) if s.has_method("cell_sink_wants") else false
	if kind in [FabGear.PLATE, FabGear.DENSE, FabGear.WARHEAD, FabGear.SEED, WarheadDock.ITEM]:
		return FabGear.takes(s, i, kind)
	# Rare matter and Ferrite: only the fabricator works with them.
	return Fabricator.room(s, i, kind) > 0


## The tile where a seat's console stands: the module itself.
static func seat_tile(s: Node, seat: String) -> Vector3i:
	if seat == "helm" and FieldPost.is_post(s):
		return nearest_walkable(s, s.cells[Hulk.brain(s)])   # only to take it (Hulk)
	var i := seat_part(s, seat)
	if i < 0:
		return nearest_walkable(s, Vector3i.ZERO)
	var t: Vector3i = s.cells[i]
	return t if walkable(s, t) else nearest_walkable(s, t)


## The part you sit at for this seat: the first that works, else the first that
## is still there, else the first (QA r76: a station of two guns could not be
## manned once its first was shot off). -1 = none.
static func seat_part(s: Node, seat: String) -> int:
	var best := -1
	var rank := 0
	for i in s.types.size():
		if (seat == "helm" and s.types[i] in Defs.BRAINS) or (seat != "helm" and s.seat_of[i] == seat):
			if s.hp[i] > 0.0 and not s.ghost[i]:
				return i
			var r := 1 if s.ghost[i] or s.part_gone(i) else 2
			if r > rank:
				rank = r
				best = i
	return best


static func nearest_walkable(s: Node, t: Vector3i) -> Vector3i:
	var best := t
	var best_d := INF
	for k in tiles(s):
		if walkable(s, k):
			var d := Vector3(k - t).length()
			if d < best_d:
				best_d = d
				best = k
	return best


## Walkable tile on the side of the ship facing a direction (ship-local):
## where boarders come in.
static func edge_tile(s: Node, dir_local: Vector3) -> Vector3i:
	var d3 := dir_local.normalized()
	var best := Vector3i.ZERO
	var best_v := -INF
	for k in tiles(s):
		if walkable(s, k):
			var v := Vector3(k).dot(d3)
			if v > best_v:
				best_v = v
				best = k
	return best


## A part's name in a sentence ("REPAIR the HULL PLATING"): never empty.
static func part_name(type: String) -> String:
	var n := module_label(type).get_slice("\n", 0)
	return n if n != "" else ("HULL PLATING" if Defs.family(type) == "hull" else type.replace("_", " ").to_upper())


## The room a body stands in, by name (G: always know where you are):
## "CORRIDOR" for hull walkways, else its one name (alarm_room); "" outside.
static func room_here(s: Node, local: Vector3) -> String:
	var t := tile_of(local)
	return "" if tiles(s).get(t, []).is_empty() else alarm_room(s, t)


## The one name of a room, everywhere: a gun's room by its row in the ship bar
## ("GUN 1 ROOM", not "CANNON M"), so that everybody finds it.
static func alarm_room(s: Node, tile: Vector3i) -> String:
	var col: Array = tiles(s).get(tile, [])
	if col.is_empty():
		return "CORRIDOR"
	var seat: String = s.seat_of[col[0]]
	if seat.begins_with("gun") and Defs.MODULES.get(s.types[col[0]], {}).has("weapon"):
		return seat.to_upper().replace("GUN", "GUN ") + " ROOM"
	if seat == "helm" and Defs.family(s.types[col[0]]) != "pd" and Defs.MODULES.get(s.types[col[0]], {}).has("weapon"):
		return "PILOT GUNS ROOM"   # the ship bar's name for all of them
	var name := place_name(s.types[col[0]])
	return name if is_place(name) else name + " ROOM"


## Is it a place by itself? With its size too: "CONTROL ROOM L" (QA, 29 Dec), "MEDBAY S".
static func is_place(name: String) -> bool:
	var words := Array(name.split(" "))
	if words.size() > 1 and words[-1] in ["S", "M", "L", "XL"]:
		words.pop_back()
	return words[-1] in PLACES


## Names that are places by themselves; "BOARDERS IN THE LASER" was none (vision, 24 Dec).
const PLACES := ["CORRIDOR", "COCKPIT", "BRIDGE", "DECK", "MEDBAY", "BAY", "ROOM", "STORAGE", "HATCH", "VAULT", "DOCK", "CONTROL"]


## The room of a part as people say it; walkable hull is a corridor.
static func place_name(type: String) -> String:
	return "CORRIDOR" if Defs.family(type) == "hull" else part_name(type).to_upper()


## What gives a ship its batteries, by its one name everywhere: a shuttle's is
## the POWER CORE (vision, 18 Dec; "CORE" alone is always the team's).
static func source_word(type: String) -> String:
	return "POWER CORE" if type.begins_with("core") else "REACTOR"


static func module_label(type: String) -> String:
	if Defs.family(type) != type:
		# Variants by their own name (cheap laser, M cannon ...), never a blanket "BIG".
		return Clarity.part_name(type).to_upper()
	return {"helm": "COCKPIT", "bridge": "BRIDGE", "command": "COMMAND DECK", "gun_desk": "GUN CONTROL", "reactor": "REACTOR", "thruster": "THRUSTER", "shield": "SHIELD GEN",
		"laser": "LASER", "cannon": "CANNON", "rocket": "MISSILES", "pd": "POINT DEF",
		"medbay": "MEDBAY\nstand here to heal", "pod": Keybinds.fmt("BOARDING POD\n{use}: fire it where you look"), "dock_spike": "DOCKING SPIKE", "strange_seeder": "SEEDER", "scanner": "SCANNER", "deep_scanner": "DEEP SCANNER",
		"hull": "", "armor": "ARMOUR", "spikes": "SPIKE PLATES",
		"ion": "ION PULSER", "emp": "EMP LAUNCHER", "stunner": "STUN EMP", "halberd": "HALBERD BEAM",
		"emitter": "BEAM EMITTER", "prism": "FOCUS PRISM", "aperture": "BEAM MUZZLE", "tractor": "TRACTOR BEAM",
		"firebomb": "FIRE BOMBS", "breachbomb": "BREACH BOMBS", "probe": "HACKING PROBES",
		"charge": "CHARGE\npilot holds K", "saw": Keybinds.fmt("SAW ARM\npilot holds {saw}"), "grinder": "GRINDER", "cloak": Keybinds.fmt("CLOAK GENERATOR\npilot: {cloak}"), "mines": Keybinds.fmt("MINE RACK\npilot: {mine}"), "ram": "RAM SPIKE", "jump": "JUMP DRIVE", "jump_l": "JUMP DRIVE L", "fabricator": "FABRICATOR",
		"probe2": "HACKING PROBES II", "ward": "BOMB WARD", "drones": "MENDING DRONE BAY", "drones_watch": "WATCH DRONE BAY", "drones_guard": "GUARD DRONE BAY", "drones_fight": "FIGHTING DRONE BAY"}.get(type, type.replace("_", " ").to_upper())


# --- Visuals (clients) ------------------------------------------------------------------

## The ship changed hands (capture): the team trim along the wall tops takes
## the new team's colour. (Machine accents keep theirs until a rebuild.)
func retint() -> void:
	if _trim_mat != null:
		_trim_mat.albedo_color = Clarity.hull(ship.team)
		_trim_mat.emission = Clarity.hull(ship.team)


func _ready() -> void:
	# Exactly inside the hull: one tile = one ship cell.
	scale = Vector3.ONE * (ship.CELL / TILE)
	if DisplayServer.get_name() == "headless":
		return
	# Walls: dark gunmetal (Cosmoteer/FTL interiors), team colour only on the
	# thin trim along their tops.
	_wall_mat = StandardMaterial3D.new()
	_wall_mat.vertex_color_use_as_albedo = true
	_wall_mat.albedo_color = Color(0.4, 0.41, 0.44)
	_wall_mat.roughness = 0.65
	_wall_mat.metallic = 0.2
	RoomLook.wall(_wall_mat, TILE, WALL_H)
	_trim_mat = StandardMaterial3D.new()
	# rooms-allin: a quiet, thin team line (vision: people stand out more
	# than texture); it says whose ship, it doesn't frame every room.
	_trim_mat.albedo_color = Clarity.hull(ship.team).darkened(0.2)
	_trim_mat.emission_enabled = true
	_trim_mat.emission = Clarity.hull(ship.team)
	_trim_mat.emission_energy_multiplier = 0.25
	var armor_mat := StandardMaterial3D.new()
	armor_mat.vertex_color_use_as_albedo = true
	armor_mat.albedo_color = Color(0.46, 0.47, 0.5)   # lit steel: solid plating, not a void (QA r3)
	armor_mat.roughness = 0.7
	armor_mat.metallic = 0.2
	var armor_top := StandardMaterial3D.new()
	armor_top.albedo_color = Color(0.56, 0.57, 0.6)
	armor_top.roughness = 0.6
	armor_top.emission_enabled = true
	armor_top.emission = Color(0.56, 0.57, 0.6)
	armor_top.emission_energy_multiplier = 0.12   # reads from the close camera even in a dark corner
	RoomLook.lid(armor_top, TILE)
	if RoomLook.calm:   # plating nobody walks on: it steps back behind the rooms
		armor_top.albedo_color = Color(0.2, 0.21, 0.23)
		armor_top.emission_enabled = false
	var layout := tiles(ship)
	var corridor_tiles := []
	_machines.resize(ship.types.size())
	for t: Vector3i in layout:
		var c := Vector3(t.x * TILE, floor_y(t.y), t.z * TILE)
		var root := _deck(t.y)
		if not walkable(ship, t):
			# Armour: heavy plated block up to wall height (same plating as outside).
			var sk := HullSkin.meshes("armor", HullSkin.SQUARE if HullSkin.sloped else 0, absi(t.x * 7 + t.z * 3))
			for mesh in sk:
				var am := MeshInstance3D.new()
				am.mesh = mesh
				am.material_override = armor_mat
				am.scale = Vector3(TILE, WALL_H, TILE)
				am.position = c + Vector3(0, WALL_H / 2.0, 0)
				root.add_child(am)
			# Top: a raised cap plate with team trim on two edges (like the
			# outside armour), so the block reads as plating from above.
			var cap := MeshInstance3D.new()
			var cb := BoxMesh.new()
			cb.size = Vector3(TILE * 0.86, 0.06, TILE * 0.86)
			cap.mesh = cb
			cap.material_override = armor_top
			cap.position = c + Vector3(0, WALL_H + 0.03, 0)
			root.add_child(cap)
			for sx in ([] if RoomLook.calm else [-1.0, 1.0]):
				var tr := MeshInstance3D.new()
				var tb := BoxMesh.new()
				tb.size = Vector3(0.05, 0.07, TILE * 0.86)
				tr.mesh = tb
				tr.material_override = _trim_mat
				tr.position = c + Vector3(sx * TILE * 0.36, WALL_H + 0.04, 0)
				root.add_child(tr)
			continue
		var floor_mat := StandardMaterial3D.new()
		var main: int = layout[t][0]
		var room: bool = not is_structure(ship.types[main])
		# Steel deck plating; every system's room floor carries a hint of its
		# colour (Cosmoteer); corridors are dark grating with a guide strip.
		floor_mat.vertex_color_use_as_albedo = true
		floor_mat.albedo_color = RoomArt.floor_color(ship.types[main], room)
		floor_mat.roughness = 0.6
		floor_mat.metallic = 0.3
		floor_mat.emission_enabled = true
		floor_mat.emission = Color.BLACK
		if not RoomLook.calm:
			RoomLook.deck(floor_mat, TILE)
		var fl := MeshInstance3D.new()
		# Corridors (vision r5): solid deck plating along the walls, grating
		# down the walk, so wide corridor fields get a border and a lane.
		var edge := false
		if not room:
			for d0: Vector3i in FLAT:
				if not walkable(ship, t + d0):
					edge = true
					break
		fl.mesh = InteriorSkin.floor_plates(TILE, absi(t.x + t.z)) if (room or edge) else InteriorSkin.floor_grate(TILE)
		if RoomLook.calm:
			fl.mesh = InteriorSkin.floor_calm(TILE)
			fl.layers = Clarity.LAYER_FLOORS
		fl.material_override = floor_mat
		fl.position = c
		root.add_child(fl)
		fl.add_to_group("interior_floor")
		# Corridor guide strip so corridors read as corridors.
		# Walk lines are drawn by _walk_lines along door-to-door routes
		# (vision r6: a line on every cell row reads as a car park).
		var stripe_mi: MeshInstance3D = null
		var light := OmniLight3D.new()
		light.position = c + Vector3(0, WALL_H - 0.2, 0)
		light.omni_range = TILE * 1.7
		light.light_energy = 1.0
		light.light_color = Color(1.0, 0.96, 0.9)   # work light, a touch warm
		# Graphics Low: no per-tile lamps (each one is an extra pass in GL
		# Compatibility); the floor glows a little instead (_fake_light).
		light.visible = not _fake_light
		if RoomLook.calm:
			light.light_cull_mask = 0xFFFFF & ~Clarity.LAYER_FLOORS
		root.add_child(light)
		_tile_nodes[t] = {"floor": floor_mat, "light": light, "floor_mi": fl, "stripe": stripe_mi}
		if not room:
			corridor_tiles.append([t, c, root])
		# Calm pool of the room's system colour on the deck (FTL room tint),
		# there even when nothing happens; corridors stay neutral.
		if room and not RoomLook.calm:
			var pool := MeshInstance3D.new()
			pool.mesh = _pool_mesh()
			pool.material_override = _pool_mat(RoomArt.accent(ship.types[main]))
			pool.position = c + Vector3(0, 0.012, 0)
			root.add_child(pool)
		# Walls on edges that face no walkable tile, and partition walls
		# between parts with no door (Doorways), drawn once from the -x/-z side.
		for d: Vector3i in FLAT:
			if walkable(ship, t + d) and (d.x < 0 or d.z < 0 or connected(ship, t, t + d)):
				continue
			if walkable(ship, t + d):
				if one_room(ship, t, t + d):
					continue   # what stops one there is its machine, not a wall through it
				_walls[_edge(t, d)] = _partition(c, d, root)
				RoomLook.ao_strip(root, c, d, TILE)
				RoomLook.ao_strip(root, c + Vector3(d.x, 0, d.z) * TILE, -d, TILE)
				continue
			RoomLook.ao_strip(root, c, d, TILE)
			var off := Vector3(d.x, 0, d.z) * (TILE / 2.0 - 0.06)
			var wl := MeshInstance3D.new()
			wl.mesh = InteriorSkin.wall(TILE, WALL_H)
			wl.material_override = _wall_mat
			wl.position = c + off
			if d.x != 0:
				wl.rotation.y = PI / 2.0
			root.add_child(wl)
			_walls[_edge(t, d)] = [wl] + _wall_cap(c + off, d, root, true)
		# Ladders up and down (stacked rooms).
		if has_ladder(ship, t, 1):
			var sp := _ladder_spot(t)
			_ladder(c + sp[0], true, root, sp[1], sp[2])
		if has_ladder(ship, t, -1):
			var sp := _ladder_spot(t - Vector3i(0, 1, 0))
			_ladder(c + sp[0], false, root, sp[1], sp[2])
		for i in layout[t]:
			# One machine per part, in the middle of its footprint, once its first
			# tile one can stand on is laid. (An engine that points to the stern has
			# its nozzle in the first cell: its room stood empty in every version.)
			if t == machine_tile(ship, i):
				var mid: Vector3 = ship.cell_pos(i) / ship.CELL * TILE
				_build_machine(i, Vector3(mid.x, c.y, mid.z))
	_dress_corridors(corridor_tiles)
	RoomLook.ao_flush()
	RoomLook.conduit_flush()
	_build_doors()
	_build_windows()
	RoomLook.scuff_flush()



## Wear at a door (vision r2): a scuffed path from the doorway into each
## side's tile middle, and the room's name stencilled on the floor beside
## the door, inside the room. Paths are batched (RoomLook.scuff_flush).
var _sign_of := []   # sign, the part it names, the part it is read from (-1 = a corridor)

## The sign of the room you would enter, on the wall at your right hand, on your side
## of the door: a door between two rooms carries both, each for who stands outside.
func _door_signs(k: Vector4i, mid: Vector3, ax: Vector3, root: Node3D) -> void:
	var layout := tiles(ship)
	for t: Vector3i in door_tiles(k):
		if not layout.has(t) or is_structure(ship.types[layout[t][0]]):
			continue
		var into := Vector3(t.x * TILE, mid.y, t.z * TILE) - mid
		into = into.normalized()
		var right := into.cross(Vector3.UP)
		var sign := RoomLook.door_sign(ship.types[layout[t][0]])
		var at := Vector3(mid.x, floor_y(t.y) + WALL_H + 0.075, mid.z) - into * 0.16
		var aside := right * (0.65 + DoorArt.POST_W + 0.12)
		var ts := door_tiles(k)
		var out: Vector3i = ts[1] if ts[0] == t else ts[0]
		var from: int = -1 if not layout.has(out) or is_structure(ship.types[layout[out][0]]) else layout[out][0]
		# Not on another door's sign that is read from the same place; rather on a
		# corridor's, that one steps back (_show_signs).
		var worst := [0, 0]
		for k2 in 2:
			for q: Array in _sign_of:
				if q[0].position.distance_to(at + aside * (1 - 2 * k2)) < RoomLook.SIGN * 1.3:
					worst[k2] += 10 if q[2] == from else (1 if q[2] < 0 or from < 0 else 0)
		if worst[1] < worst[0]:
			aside = -aside
		sign.position = at + aside
		_sign_of.append([sign, layout[t][0], from])
		root.add_child(sign)


func _door_wear(k: Vector4i, mid: Vector3, along_x: bool, root: Node3D) -> void:
	if RoomLook.calm:
		return
	var layout := tiles(ship)
	for t: Vector3i in door_tiles(k):
		if not layout.has(t):
			continue
		var c := Vector3(t.x * TILE, floor_y(t.y), t.z * TILE)
		RoomLook.scuff(root, mid, c)
		var main: int = layout[t][0]
		if is_structure(ship.types[main]) or Quality.level == Quality.LOW:
			continue
		var into := (c - mid)
		into.y = 0.0
		into = into.normalized()
		var side := Vector3(into.z, 0, -into.x)
		# Letters read from the crew's camera or are not there (vision 24 Dec):
		# beside a door in a side wall they would have to lie on their side.
		# In a room one cell wide they would run into the wall.
		var next := t + Vector3i(roundi(side.x), 0, roundi(side.z))
		if absf(into.z) < 0.5 or not layout.has(next) or layout[next][0] != main:
			continue
		# A step in from the door and to its side (clear of the doorway and of
		# the room symbol).
		# A word stands there whole or not at all (vision, 29 Dec): a long one
		# starts past the door's plate, and in a drone bay the nest would hide
		# half of it; that room has its sign on the floor twice.
		if Defs.MODULES[ship.types[main]].get("bay", "") != "":
			continue
		var word := Clarity.part_name(ship.types[main]).to_upper()
		_stencil(word, mid + into * 0.42 + side * maxf(0.95, 0.7 + 0.045 * word.length()) + Vector3(0, 0.014, 0), 30, Color(0.08, 0.08, 0.1, 0.5), root)


## Corridors (vision r5): worn walk paths between corridor tiles, wall
## conduits along hull-side walls, and at junctions a stencilled deck number
## with arrows naming the first room down each branch. Walk lines stay.
func _dress_corridors(list: Array) -> void:
	var layout := tiles(ship)
	if not RoomLook.calm:
		_walk_lines(list, layout)
	var hue := Color(0.3, 0.31, 0.34) if RoomLook.calm else Clarity.glow(ship.team).darkened(0.35)
	var marked := []
	for e in list:
		var t: Vector3i = e[0]
		var c: Vector3 = e[1]
		var root: Node3D = e[2]
		var open := []
		for d: Vector3i in FLAT:
			var n := t + d
			if walkable(ship, n) and connected(ship, t, n):
				open.append(d)
				var nm: int = layout[n][0]
				if not RoomLook.calm and is_structure(ship.types[nm]) and (d.x > 0 or d.z > 0):
					RoomLook.scuff(root, c, Vector3(n.x * TILE, c.y, n.z * TILE))
			elif not walkable(ship, n):
				RoomLook.conduit(root, c, d, TILE, hue)
		# Junction marks only where a corridor really forks, and spaced out
		# (open corridor fields would otherwise stencil every tile).
		if not RoomLook.calm and open.size() >= 3 and open.size() < 4 and Quality.level != Quality.LOW and _far_from_marks(t, marked):
			marked.append(t)
			_junction_marks(t, c, open, root, layout)


## Walk lines: per corridor area, one network that joins every doorway and
## ladder by shared lanes (greedy Steiner tree); only its edges get the
## yellow line, so wide corridor fields show routes, not rows.
func _walk_lines(list: Array, layout: Dictionary) -> void:
	var corr := {}
	for e in list:
		corr[e[0]] = e
	var by_deck := {}
	for t: Vector3i in corr:
		var entry := has_ladder(ship, t, 1) or has_ladder(ship, t, -1)
		for d: Vector3i in FLAT:
			var n := t + d
			if layout.has(n) and not corr.has(n) and walkable(ship, n) and connected(ship, t, n):
				entry = true
		if entry:
			if not by_deck.has(t.y):
				by_deck[t.y] = []
			by_deck[t.y].append(t)
	var edges := []
	var seen := {}
	for y in by_deck:
		var entries: Array = by_deck[y]
		entries.sort()
		# Root each area's tree at a ladder if there is one (the spine runs
		# from the ladder to the doors).
		for k in entries.size():
			var lt: Vector3i = entries[k]
			if has_ladder(ship, lt, 1) or has_ladder(ship, lt, -1):
				entries.remove_at(k)
				entries.push_front(lt)
				break
		for start: Vector3i in entries:
			if seen.has(start):
				continue
			# Greedy Steiner tree (vision r6 "car park"): grow one network
			# from the start, each time adding the shortest path from the
			# network to the nearest door not yet reached, so lines share
			# lanes instead of fanning out in parallel.
			var tree := {start: true}
			var area := {start: true}
			var used := {}
			while true:
				var parent := {}
				var q: Array = tree.keys()
				for t0: Vector3i in q:
					parent[t0] = t0
				var qi := 0
				var goal := Vector3i(0, -999, 0)
				while qi < q.size():
					var t: Vector3i = q[qi]
					qi += 1
					if not tree.has(t) and entries.has(t):
						goal = t
						break
					for d: Vector3i in FLAT:
						var n := t + d
						if corr.has(n) and not parent.has(n) and connected(ship, t, n):
							parent[n] = t
							q.append(n)
				for t1: Vector3i in parent:
					area[t1] = true
				if goal.y == -999:
					break
				var t2 := goal
				while not tree.has(t2):
					tree[t2] = true
					var p2: Vector3i = parent[t2]
					edges.append([t2, p2])
					used[t2] = true
					t2 = p2
			for t: Vector3i in area:
				seen[t] = true
			# A lone doorway area with no second entry: a stub line at the door.
			if used.is_empty():
				edges.append([start, start])
	if edges.is_empty():
		return
	var col := Color(0.9, 0.75, 0.2)
	var tools := {}   # deck root -> SurfaceTool (lines hide with their deck)
	for ed in edges:
		var a: Vector3i = ed[0]
		var b: Vector3i = ed[1]
		var root: Node3D = corr[a][2]
		if not tools.has(root):
			var st0 := SurfaceTool.new()
			st0.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[root] = st0
		var st: SurfaceTool = tools[root]
		var pa: Vector3 = corr[a][1] + Vector3(0, 0.016, 0)
		var pb: Vector3 = corr[b][1] + Vector3(0, 0.016, 0)
		var dir := pb - pa
		if dir.length() < 0.01:
			dir = Vector3(0, 0, TILE * 0.45)
			pa -= dir * 0.5
			pb = pa + dir
		var mid := (pa + pb) * 0.5
		var along := dir * 0.5 + dir.normalized() * 0.04
		var side := Vector3(-dir.z, 0, dir.x).normalized() * 0.04
		RoomLook._box_tris(st, mid, along, Vector3(0, 0.004, 0), side, col)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.emission_enabled = true
	m.emission = col * 0.5
	for root: Node3D in tools.keys():
		var mi := MeshInstance3D.new()
		mi.name = "WalkLines"
		mi.mesh = (tools[root] as SurfaceTool).commit()
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)


func _far_from_marks(t: Vector3i, marked: Array) -> bool:
	for m: Vector3i in marked:
		if m.y == t.y and absi(m.x - t.x) + absi(m.z - t.z) < 4:
			return false
	return true


func _junction_marks(t: Vector3i, c: Vector3, open: Array, root: Node3D, layout: Dictionary) -> void:
	var ink := Color(0.08, 0.08, 0.1, 0.55)
	# A line of its own, above the names to its left and right.
	_stencil(DesignLib.deck_name(t.y), c + Vector3(0.0, 0.014, -0.42), 34, ink, root)
	for d: Vector3i in open:
		# Walk the branch to the first room tile; name it.
		var p := t + d
		var name := ""
		for step in 12:
			if not layout.has(p):
				break
			var m: int = layout[p][0]
			if not is_structure(ship.types[m]):
				name = Clarity.part_name(ship.types[m]).to_upper()
				break
			var nxt := p + d
			if not (walkable(ship, nxt) and connected(ship, p, nxt)):
				break
			p = nxt
		if name == "":
			continue
		var dv := Vector3(d.x, 0, d.z)
		var line: String = {Vector3i(1, 0, 0): "%s >", Vector3i(-1, 0, 0): "< %s", Vector3i(0, 0, -1): "^ %s", Vector3i(0, 0, 1): "v %s"}[d] % name
		_stencil(line, c + dv * TILE * 0.3 + Vector3(0, 0.014, 0), 24, ink, root)


## Words on the floor: always upright for the crew's camera (bow up the screen).
func _stencil(text: String, pos: Vector3, size: int, ink: Color, root: Node3D) -> void:
	var lab := Label3D.new()
	lab.text = text
	lab.font_size = size
	lab.pixel_size = 0.0045
	lab.outline_size = 0
	lab.modulate = ink
	lab.double_sided = true
	lab.shaded = false
	# Flat on the floor, facing up, readable from the high camera.
	lab.transform = Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), pos)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(lab)


## A full wall on the edge between two parts that have no door between them.
func _partition(c: Vector3, d: Vector3i, root: Node3D) -> Array:
	var off := Vector3(d.x, 0, d.z) * (TILE / 2.0)
	var wl := MeshInstance3D.new()
	wl.mesh = InteriorSkin.wall(TILE, WALL_H)
	wl.material_override = _wall_mat
	wl.position = c + off
	if d.x != 0:
		wl.rotation.y = PI / 2.0
	root.add_child(wl)
	return [wl] + _wall_cap(c + off, d, root, false)


## Wall top (rooms-allin, FTL read): a dark cap the full wall width, so rooms
## read as crisp dark outlines from above, in grey too. Outer walls also
## carry a thin, quiet team line (whose ship this is).
func _wall_cap(at: Vector3, d: Vector3i, root: Node3D, outer: bool) -> Array:
	if _cap_mat == null:
		_cap_mat = StandardMaterial3D.new()
		_cap_mat.albedo_color = Color(0.11, 0.12, 0.14)
		_cap_mat.roughness = 0.8
	var along_z := d.x != 0
	var size := Vector3(0.2, 0.05, TILE + 0.2) if along_z else Vector3(TILE + 0.2, 0.05, 0.2)
	var made := [_box(at + Vector3(0, WALL_H + 0.025, 0), size, _cap_mat, root)]
	if outer:
		var line := Vector3(0.045, 0.02, TILE) if along_z else Vector3(TILE, 0.02, 0.045)
		made.append(_box(at + Vector3(d.x, 0, d.z) * 0.06 + Vector3(0, WALL_H + 0.055, 0), line, _trim_mat, root))
	return made


## In a room only one cell deep the wall between you and the camera hides half
## the floor, with the bed or console on it. That wall sinks to a sill while
## you stand in the room; deeper rooms keep theirs, you see over them.
const WALL_SILL := 0.35
const WALL_SINK_RATE := 6.0   # full heights per second
var _walls := {}              # _edge -> [wall, cap, team line?]
var _wall_sunk := {}          # _edge -> 0 (full height) .. 1 (sill)
var _wall_want := {}          # _edge -> true for the walls that should sink
var _wall_want_at := -1000    # msec of the last show_room


static func _edge(t: Vector3i, d: Vector3i) -> Vector4i:
	var low := t + d if d.x < 0 or d.z < 0 else t
	return Vector4i(low.x, low.y, low.z, 0 if d.x != 0 else 1)


## The walls that hide a shallow room from a camera that stands towards
## `to_cam` (ship space) of somebody on tile `t`.
static func near_walls(s: Node, t: Vector3i, to_cam: Vector3) -> Array:
	var layout := tiles(s)
	if not layout.has(t):
		return []
	var room: int = layout[t][0]
	if is_structure(s.types[room]):
		return []
	var d := Vector3i(signi(roundi(to_cam.x)), 0, 0) if absf(to_cam.x) > absf(to_cam.z) else Vector3i(0, 0, signi(roundi(to_cam.z)))
	if d == Vector3i.ZERO:
		return []
	var out := []
	for q: Vector3i in layout:
		if q.y != t.y or not (room in layout[q]):
			continue
		if layout.has(q + d) and room in layout[q + d] or layout.has(q - d) and room in layout[q - d]:
			return []
		out.append(_edge(q, d))
	return out


## Called every tick by the player who walks this ship.
func show_room(t: Vector3i, to_cam: Vector3) -> void:
	_shade_for = t
	_wall_want.clear()
	_wall_want_at = Time.get_ticks_msec()
	for k: Vector4i in near_walls(ship, t, to_cam.normalized()):
		if _walls.has(k):
			_wall_want[k] = true
			if not _wall_sunk.has(k):
				_wall_sunk[k] = 0.0


## Light says where you are: every other room lies under a dark pane at the height of
## its walls. One MultiMesh, so it costs one piece on every graphics level. A room in
## trouble is never shaded.
const SIGN_M := 1.1   # m, a room's sign on the calm floor
const SHADE := 0.5
const SHADE_RATE := 4.0
var _shade: MultiMeshInstance3D
var _shade_tiles := []   # tile, how dark it is now
var _shade_for := Vector3i.ZERO
var _shade_was := Vector3i.ZERO
var _shade_asked := false
var _signs_for := -2


## What a corridor's doors lead to, and your own room's; where two would touch, yours.
func _show_signs(mine: int) -> void:
	var own := []
	for q: Array in _sign_of:
		q[0].visible = q[2] == mine and q[1] != mine and mine >= 0
		if q[0].visible:
			own.append(q[0].position)
	for q: Array in _sign_of:
		if q[2] < 0 and q[1] != mine:
			q[0].visible = not own.any(func(p: Vector3) -> bool: return p.distance_to(q[0].position) < RoomLook.SIGN * 1.3)


func _step_shade(delta: float) -> void:
	if not RoomLook.calm:
		return
	if _shade == null:
		for t: Vector3i in _tile_nodes:
			if not is_structure(ship.types[tiles(ship)[t][0]]):
				_shade_tiles.append([t, 0.0])
		var q := QuadMesh.new()
		q.size = Vector2(TILE, TILE)
		q.orientation = PlaneMesh.FACE_Y
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.vertex_color_use_as_albedo = true
		m.render_priority = -10   # signs, names and flames in there are drawn over it
		m.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
		m.stencil_flags = BaseMaterial3D.STENCIL_FLAG_READ
		m.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_NOT_EQUAL
		m.stencil_reference = RoomLook.STENCIL
		q.material = m
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = q
		mm.instance_count = _shade_tiles.size()
		_shade = MultiMeshInstance3D.new()
		_shade.multimesh = mm
		_shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for k in _shade_tiles.size():
			var t: Vector3i = _shade_tiles[k][0]
			mm.set_instance_transform(k, Transform3D(Basis(), Vector3(t.x * TILE, floor_y(t.y) + WALL_H, t.z * TILE)))
			mm.set_instance_color(k, Color(0.02, 0.025, 0.035, 0.0))
		add_child(_shade)
	var layout := tiles(ship)
	var asked := Time.get_ticks_msec() - _wall_want_at < 1500 and layout.has(_shade_for)
	var mine: int = layout[_shade_for][0] if asked else -1
	# After any cut (woke up, a ladder, another ship) your room is lit at once.
	var cut: bool = asked and (not _shade_asked or _shade_for.y != _shade_was.y or (_shade_for - _shade_was).length_squared() > 2)
	_shade_asked = asked
	if mine != _signs_for:
		_signs_for = mine
		_show_signs(mine)
	if asked:
		_shade_was = _shade_for
	for k in _shade_tiles.size():
		var t: Vector3i = _shade_tiles[k][0]
		var i: int = layout[t][0] if layout.has(t) else -1
		var want := SHADE if asked and i != mine and t.y <= _shade_for.y and ship.hp[i] > 0.0 and not ship.fires.has(t) and float(ship.air.get(t, 100.0)) >= AIR_PULSE else 0.0
		if _shade_tiles[k][1] != want:
			_shade_tiles[k][1] = want if cut else move_toward(_shade_tiles[k][1], want, delta * SHADE_RATE)
			_shade.multimesh.set_instance_color(k, Color(0.02, 0.025, 0.035, _shade_tiles[k][1]))


func _step_walls(delta: float) -> void:
	# Nobody asks any more (left the ship, took a seat): back up.
	if Time.get_ticks_msec() - _wall_want_at > 1500:
		_wall_want.clear()
	for k: Vector4i in _wall_sunk.keys():
		var f: float = move_toward(_wall_sunk[k], 1.0 if _wall_want.has(k) else 0.0, delta * WALL_SINK_RATE)
		var drop := (WALL_H - WALL_SILL) * f
		var parts: Array = _walls[k]
		(parts[0] as Node3D).scale.y = (WALL_H - drop) / WALL_H
		for i in range(1, parts.size()):
			(parts[i] as Node3D).position.y += (WALL_H - WALL_SILL) * (_wall_sunk[k] - f)
		if f <= 0.0:
			_wall_sunk.erase(k)
		else:
			_wall_sunk[k] = f


## All geometry of one deck hangs under one node, so viewers can cut away
## the decks above them.
func _deck(d: int) -> Node3D:
	if not _decks.has(d):
		var n := Node3D.new()
		n.name = "Deck%d" % d
		add_child(n)
		_decks[d] = n
		_leave(n, _left)
	return _decks[d]


# --- A hidden inside stays behind ---------------------------------------------------
## Nine in ten nodes of a ship are the rooms on its decks, and nobody looks into
## most ships. Each time a ship moves, the engine goes through all it carries. So
## while the inside is hidden its decks do not ride along; the moment it is shown,
## before anything of it is drawn, they stand in the ship again.
## Only the decks: this node, the people in it, bay drones and rings always ride
## with the ship, so interior.global_transform is right at any time. A deck keeps
## its own `transform`, too. For the world place of a thing ON a deck ask place_of().
static var rides_always := "--inside-rides" in OS.get_cmdline_user_args()   # the old way back
var _left := false


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
		var left := not rides_always and not is_visible_in_tree()
		if left != _left:
			_left = left
			for d in _decks:
				_leave(_decks[d], left)


static func _leave(deck: Node3D, left: bool) -> void:
	if left == deck.top_level:
		return
	if left and not deck.find_children("*", "AudioStreamPlayer3D", true, false).is_empty():
		return   # a fire or a breach is still heard from outside: this deck rides along
	var at := deck.transform
	deck.top_level = left
	deck.transform = at


## Where a thing in some ship's inside is in the world, hidden or not.
static func place_of(n: Node3D) -> Vector3:
	var deck: Node = n
	while deck != null and not deck.get_parent() is ShipInterior:
		deck = deck.get_parent()
	if deck is Node3D and (deck as Node3D).top_level:
		return (deck.get_parent() as Node3D).global_transform * n.global_position
	return n.global_position


## Show the decks up to and including `deck` (the ones above are cut away).
## Deck view (G v0.15: look before you climb; vision r2 "plan, not
## see-through"). While peeking from `deck` at ONE other deck (dir -1 below,
## +1 above) that deck is drawn as a flat outline plan in one plain tone on
## your own (dimmed) floor: room outlines with door gaps, each room's system
## symbol, crew dots, fire/breach marks, and - brightest of all - the ladders
## that join the two decks, with an arrow up or down. Your own deck stays
## solid. PROVISIONAL look knobs: PLAN_*.
const PLAN_COL := Color(0.86, 0.93, 1.0, 0.9)
const PLAN_LINE := 0.14
const PLAN_SHEET := Color(0.03, 0.06, 0.12, 0.62)
const PLAN_FLOOR_DIM := 0.45
const PLAN_LADDER_COL := Clarity.ACT
var _peek_deck := -999
var _peek_dir := -1
var _shown_to := 99
var _plan: Node3D
var _plan_dyn: Node3D   # the room label (Label3D)
var _plan_mat: StandardMaterial3D


## The deck being looked at, or -999.
func peek_target() -> int:
	return _peek_deck + _peek_dir if _peek_deck != -999 else -999


## Lowest and highest deck of the ship.
static func deck_range(s: Node) -> Vector2i:
	var lo := 1 << 20
	var hi := -(1 << 20)
	for t: Vector3i in tiles(s):
		lo = mini(lo, t.y)
		hi = maxi(hi, t.y)
	return Vector2i(lo, hi)


func peek(deck: int, dir: int = -1) -> void:
	if deck != -999 and not _decks.has(deck + dir):
		deck = -999   # nothing there to look at
	if deck == _peek_deck and dir == _peek_dir:
		return
	_peek_deck = deck
	_peek_dir = dir
	if _plan:
		_plan.queue_free()
		_plan = null
		_plan_dyn = null
	if deck != -999:
		_plan = _build_plan(deck, deck + dir)
		add_child(_plan)
	show_up_to(_shown_to)


func _plan_material(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Drawn over your own deck while the key is held (an overlay sheet):
	# your machines would hide most of it otherwise.
	m.no_depth_test = true
	m.render_priority = 2
	return m


func _build_plan(own: int, other: int) -> Node3D:
	# Vision r3: the whole-deck plan lives on the enlarged ship card
	# (DeckCard). The 3D view keeps only what you act on: the ladders that
	# join the two decks (brightest, arrow up or down) and one light label
	# naming the room straight above/below you.
	var root := Node3D.new()
	root.name = "DeckPlan"
	var y := floor_y(own) + 0.035
	var lo := mini(own, other)
	var lad := _plan_material(PLAN_LADDER_COL)
	lad.no_depth_test = false
	var ink := _plan_material(Color(0.1, 0.08, 0.0))
	ink.no_depth_test = false
	ink.render_priority = 3
	for t: Vector3i in tiles(ship):
		if t.y != lo or not has_ladder(ship, t, 1):
			continue
		var sp := _ladder_spot(t)
		var p: Vector3 = tile_center(Vector3i(t.x, own, t.z)) + (sp[0] as Vector3)
		# At the ladder's foot where you can stand (not under a console).
		p = open_spot(ship, Vector3i(t.x, own, t.z), p)
		p.y = y + 0.02
		# A pad lying on the floor with an arrow in it (same tag as the deck
		# card): depth-tested, so consoles in front still hide it.
		var pad := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(0.8, 0.8)
		pad.mesh = pm
		pad.material_override = lad
		pad.position = p
		pad.name = "LadderPad"
		root.add_child(pad)
		var arrow := MeshInstance3D.new()
		arrow.mesh = _flat_arrow_mesh(other > own)
		arrow.material_override = ink
		arrow.position = Vector3(0, 0.012, 0)
		arrow.name = "Arrow"
		pad.add_child(arrow)
	var label := Label3D.new()
	label.name = "Above"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 24
	label.pixel_size = 0.006
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.modulate = Color(PLAN_COL, 0.8)
	label.no_depth_test = true
	label.render_priority = 4
	# Starts right of your head: the deck card holds the left corner.
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.offset = Vector2(24, 0)
	root.add_child(label)
	_plan_dyn = label
	return root


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for v in [a, b, c, a, c, d]:
		st.add_vertex(v)


## A flat arrow on the floor: points to the ship's nose (-z) for up, aft for down.
static func _flat_arrow_mesh(up: bool) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var k := -1.0 if up else 1.0
	var tip := Vector3(0, 0, 0.3 * k)
	_quad(st, tip, Vector3(0.24, 0, 0.0), Vector3(-0.24, 0, 0.0), tip)
	_quad(st, Vector3(0.09, 0, 0.0), Vector3(0.09, 0, -0.28 * k), Vector3(-0.09, 0, -0.28 * k), Vector3(-0.09, 0, 0.0))
	return st.commit()


## A chunky 3D arrow (up or down) that reads from the high camera.
static func _arrow_mesh(up: bool) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var k := 1.0 if up else -1.0
	var tip := Vector3(0, 0.45 * k, 0)
	var base := -0.05 * k
	var shaft_end := -0.45 * k
	for r in [0.0, PI / 2.0]:
		var ax := Vector3(cos(r), 0, sin(r))
		_quad(st, tip, ax * 0.32 + Vector3(0, base, 0), -ax * 0.32 + Vector3(0, base, 0), tip)
		_quad(st, ax * 0.11 + Vector3(0, base, 0), ax * 0.11 + Vector3(0, shaft_end, 0), -ax * 0.11 + Vector3(0, shaft_end, 0), -ax * 0.11 + Vector3(0, base, 0))
	return st.commit()


## Pulse the ladder pads; keep the room label over your head (every frame).
func _update_plan(now: float) -> void:
	if _plan == null:
		return
	var pulse := 0.75 + 0.25 * sin(now * 5.0)
	for ch in _plan.get_children():
		if ch.name.begins_with("Ladder"):
			(ch as Node3D).scale = Vector3.ONE * (0.9 + 0.12 * pulse)
	var label := _plan_dyn as Label3D
	var me: Variant = _viewer_local()
	if label == null or me == null:
		return
	var mp: Vector3 = me
	var t := tile_of(mp)
	var other := peek_target()
	var above := Vector3i(t.x, other, t.z)
	var what := "open space"
	var col: Array = tiles(ship).get(above, [])
	if not col.is_empty():
		var ty: String = ship.types[col[0]]
		what = "hull" if is_structure(ty) else room_here(ship, tile_center(above))
	label.text = "%s: %s %s" % [DesignLib.deck_name(other), what, "above" if other > _peek_deck else "below"]
	label.position = Vector3(mp.x, floor_y(_peek_deck) + 2.35, mp.z)
	var cam := get_viewport().get_camera_3d()
	if cam and not cam.is_position_behind(label.global_position):
		var sp := cam.unproject_position(label.global_position)
		Clarity.add_block(Rect2(sp + Vector2(0, -18), Vector2(13.0 * label.text.length() + 40.0, 36)))


func show_up_to(deck: int) -> void:
	_shown_to = deck
	_rooms_at = -INF
	for d in _decks:
		_decks[d].visible = d <= deck


## How much a viewer sees: 2 = everything (own ship, deep scanner),
## 1 = rooms and systems only (basic scanner: no fires, breaches or crew).
var detail := 2
func set_detail(tier: int) -> void:
	detail = tier
	for t in _fire_fx:
		_fire_fx[t].visible = tier >= 2
	for t in _breach_fx:
		_breach_fx[t].visible = tier >= 2


## Where a ladder stands in tile `lower` (the lower of the two stacked
## tiles, so the hatch above lines up): flush against the right (+x) or front
## (+z) wall, clear of machinery (back), console (right-middle) and floor
## icon (front-left). Returns [offset from the tile's floor centre, rails along x].
func _ladder_spot(lower: Vector3i) -> Array:
	return ladder_spot_of(ship, lower)


## The spots of part i (FloorPlan, from its lowest corner) a ladder up or a
## hatch down takes.
func _ladder_spots(i: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for t: Vector3i in ship.cells_of(i):
		for dir in [1, -1]:
			if has_ladder(ship, t, dir):
				var at: Vector3 = _ladder_spot(t if dir > 0 else t + Vector3i.DOWN)[0]
				var in_tile := Vector2(at.x, at.z) / TILE + Vector2(0.5, 0.5)
				var c: Vector3i = t - ship.cells[i]
				out.append(Vector2i(c.x, c.z) * FloorPlan.SPOTS + Vector2i((in_tile * FloorPlan.SPOTS).clampf(0.0, FloorPlan.SPOTS - 1.0)))
	return out


## Where the ladder of tile `lower` stands (offset from the tile centre),
## whether it runs along x, and which way its back is (1 = +x / +z). It takes the
## corner to the right and near you, unless a big machine of either deck's room
## stands there (vision, 29 Dec: none stands on a ladder): then the next free one.
static func ladder_spot_of(s: Node, lower: Vector3i) -> Array:
	var kept := _walk_cache(s)
	var ask := [&"ladder", lower]
	if not kept.has(ask):
		var best := Vector2i.ONE
		for q: Vector2i in [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			if not _in_block(s, lower, q) and not _in_block(s, lower + Vector3i.UP, q):
				best = q
				break
		kept[ask] = _ladder_corner(s, lower, best)
	return kept[ask]


static func _ladder_corner(s: Node, lower: Vector3i, q: Vector2i) -> Array:
	var near := TILE / 2.0 - 0.14
	if not walkable(s, lower + Vector3i(q.x, 0, 0)):
		return [Vector3(near * q.x, 0, TILE * 0.32 * q.y), false, q.x]
	if not walkable(s, lower + Vector3i(0, 0, q.y)):
		return [Vector3(TILE * 0.32 * q.x, 0, near * q.y), true, q.y]
	return [Vector3(TILE * 0.32 * q.x, 0, TILE * 0.32 * q.y), true, q.y]


## Does a big machine (2 x 2 spots and more, FloorPlan) of the room on tile t
## stand in its corner q?
static func _in_block(s: Node, t: Vector3i, q: Vector2i) -> bool:
	var col: Array = tiles(s).get(t, [])
	if col.is_empty():
		return false
	var plan := FloorPlan.of_ship(s)
	var at := FloorPlan.centre(t) + Vector3i(q.x, 0, q.y)
	for dx in [0, q.x]:
		for dz in [0, q.y]:
			var o: Array = tiles(s).get(t + Vector3i(dx, 0, dz), [])
			if o.is_empty() or o[0] != col[0] or FloorPlan.open(plan, at + Vector3i(dx, 0, dz)):
				return false
	return true


static func one_room(s: Node, a: Vector3i, b: Vector3i) -> bool:
	var l := tiles(s)
	return l.has(a) and l.has(b) and l[a][0] == l[b][0]


## Vision, 29 Dec: no big machine stands on a ladder, in a door's way or on a
## seat. Returns what does.
static func machine_audit(s: Node) -> Array:
	var out := []
	var plan := FloorPlan.of_ship(s)
	for t: Vector3i in tiles(s):
		if has_ladder(s, t, 1):
			var foot: Vector3 = ladder_spot_of(s, t)[0]
			var q := Vector2i(1 if foot.x > 0.0 else -1, 1 if foot.z > 0.0 else -1)
			for up in 2:
				if _in_block(s, t + Vector3i(0, up, 0), q):
					out.append("%s: a machine stands on the ladder at %s" % [s.types[tiles(s)[t + Vector3i(0, up, 0)][0]], t])
	for k: Vector4i in door_edges(s):
		if is_hatch(k):
			continue
		var ab: Array = door_tiles(k)
		for sp: Vector3i in FloorPlan.edge_spots(ab[0], ab[1]):
			if not FloorPlan.open(plan, sp):
				out.append("a machine stands in the way of the door %s to %s" % [ab[0], ab[1]])
	for i in s.types.size():
		if s.seat_of[i] == "":
			continue
		var t: Vector3i = seat_tile(s, s.seat_of[i])
		if not can_stand(s, open_spot(s, t, tile_center(t))):
			out.append("%s: a machine stands on the seat %s" % [s.types[i], s.seat_of[i]])
	return out


## Ladder audit (crew test): from the foot of every ladder, up must land on
## the deck above and down from there must come back; returns problems.
## Standing spots (7x7 per walkable tile) of the given tiles, or of all tiles.
static func stand_spots(s: Node, only: Dictionary = {}) -> Array:
	var out := []
	for t in tiles(s):
		if not walkable(s, t) or (not only.is_empty() and not only.has(t)):
			continue
		var c := tile_center(t)
		for ix in 7:
			for iz in 7:
				var p := c + Vector3((ix / 6.0 - 0.5) * TILE * 0.9, 0, (iz / 6.0 - 0.5) * TILE * 0.9)
				if tile_of(p) == t and can_stand(s, p):
					out.append(p)
	return out


## The one check for "where do I stand to work part i": the standing spot
## nearest `near` from which in_reach (the same test use_action and work
## use) holds. null if none. Tools, audits and hints use this, so they
## cannot drift from play (QA r9: a tile's open_spot reached a thruster but
## the spot the avatar stood on in that tile did not).
static func reach_spot(s: Node, i: int, near: Vector3) -> Variant:
	var best: Variant = null
	var best_d := INF
	for p: Vector3 in stand_spots(s):
		if in_reach(s, p, i):
			var d := p.distance_to(near)
			if d < best_d:
				best_d = d
				best = p
	return best


## Every part that takes a battery can be reached from a spot a body can
## stand on, connected to the rest of the ship (QA r4-r7: a battery stayed
## in hand beside a thruster). Returns one line per unreachable part.
static func sink_audit(s: Node) -> Array:
	var out := []
	var stand: Array = stand_spots(s, reachable(s, seat_tile(s, "helm")))
	for i in s.types.size():
		if Supply.kind(s.types[i]) != "energy" or Defs.family(s.types[i]) == "reactor":
			continue
		var ok := false
		for p: Vector3 in stand:
			if in_reach(s, p, i):
				ok = true
				break
		if not ok:
			var md := INF
			var mp := Vector3.ZERO
			for p: Vector3 in stand:
				var d := _reach_dist(s, p, i)
				if d < md:
					md = d
					mp = p
			out.append("%s#%d at %s: no standing spot reaches it (nearest %.2f m at %s)" % [s.types[i], i, str(s.cells_of(i)), md, str(mp)])
	return out


static func ladder_audit(s: Node) -> Array:
	var out := []
	for t in tiles(s):
		if not has_ladder(s, t, 1):
			continue
		var foot: Vector3 = tile_center(t) + (ladder_spot_of(s, t)[0] as Vector3)
		if not can_stand(s, foot):
			foot = tile_center(t)
		var up := climb(s, foot, 1)
		if tile_of(up).y != t.y + 1:
			out.append("ladder %s: up does not climb" % str(t))
			continue
		var down := climb(s, up, -1)
		if tile_of(down).y != t.y:
			out.append("ladder %s: down from above does not come back" % str(t))
	return out


func _ladder(pos: Vector3, up: bool, root: Node3D, along_x := true, back_to := 1) -> void:
	# Up: a steel ladder no taller than the walls (a full-deck ladder pokes out
	# of the cutaway and, near the screen edge, reads as a plank lying on the
	# floor), topped by a hatch collar. Down: a floor hatch with a dark well
	# and the top rungs showing.
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.55, 0.57, 0.6)
	steel.metallic = 0.5
	steel.roughness = 0.4
	var amber := StandardMaterial3D.new()
	amber.albedo_color = Color("e69f00")
	amber.emission_enabled = true
	amber.emission = Color("e69f00") * 0.35
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.03, 0.03, 0.04)
	var h := WALL_H - 0.05
	var holder := Node3D.new()
	holder.position = pos
	if not along_x:
		holder.rotation.y = PI / 2.0
	if back_to < 0:
		holder.rotation.y += PI
	root.add_child(holder)
	var label_pos := pos
	pos = Vector3.ZERO
	root = holder
	if up:
		# Dark backing plate on the wall: the ladder reads as mounted. Not
		# when it stands free in a corridor field (vision r6: from behind it
		# was a tall black slab).
		var back := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
		var behind := tile_of(label_pos + back * (TILE * 0.5 * back_to) + Vector3(0, BODY_Y, 0))
		var here := tile_of(label_pos + Vector3(0, BODY_Y, 0))
		if behind == here or not walkable(ship, behind) or not connected(ship, here, behind):
			_box(pos + Vector3(0, h / 2.0, 0.1), Vector3(0.74, h, 0.03), dark, root)
		for side in [-0.28, 0.28]:
			_box(pos + Vector3(side, h / 2.0, 0), Vector3(0.06, h, 0.08), steel, root)
		for k in 4:
			_box(pos + Vector3(0, 0.3 + k * 0.33, 0), Vector3(0.56, 0.05, 0.06), steel, root)
		# Amber rail caps and a foot plate on the floor: from the high
		# camera the ladder spot reads as a marked floor patch, not a plank.
		for side in [-0.28, 0.28]:
			_box(pos + Vector3(side, h + 0.03, 0), Vector3(0.09, 0.06, 0.11), amber, root)
		_box(pos + Vector3(0, 0.012, -0.25), Vector3(0.8, 0.02, 0.5), RoomArt._stripe_mat(), root)
	else:
		_box(pos + Vector3(0, 0.012, -0.3), Vector3(0.72, 0.02, 0.72), dark, root)
		for e in [[Vector3(0, 0, -0.4), Vector3(0.88, 0.05, 0.08)], [Vector3(0, 0, 0.4), Vector3(0.88, 0.05, 0.08)],
				[Vector3(-0.4, 0, 0), Vector3(0.08, 0.05, 0.88)], [Vector3(0.4, 0, 0), Vector3(0.08, 0.05, 0.88)]]:
			_box(pos + Vector3(0, 0.025, -0.3) + e[0], e[1], amber, root)
		for side in [-0.28, 0.28]:
			_box(pos + Vector3(side, 0.03, -0.05), Vector3(0.05, 0.02, 0.05), steel, root)
		_box(pos + Vector3(0, 0.03, -0.05), Vector3(0.56, 0.02, 0.05), steel, root)
	var label := Label3D.new()
	label.text = Keybinds.fmt("LADDER UP: {ladder_up}" if up else "HATCH DOWN: {ladder_down}")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 24
	label.pixel_size = 0.006
	label.outline_size = 6
	label.position = label_pos + Vector3(0, 1.0 if up else 0.4, 0)
	holder.get_parent().add_child(label)
	_near_labels.append([label, [tile_of(label_pos + Vector3(0, BODY_Y, 0))], "ladder"])


func _box(pos: Vector3, size: Vector3, mat: Material, root: Node3D = null) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	m.position = pos
	(root if root else self).add_child(m)
	return m


## The tile with which part i gets its machinery: the first one can stand on.
static func machine_tile(s: Node, i: int) -> Vector3i:
	for t: Vector3i in s.cells_of(i):
		if walkable(s, t):
			return t
	return s.cells[i]


func _build_machine(i: int, floor_center: Vector3) -> void:
	var type: String = ship.types[i]
	if is_structure(type):
		return
	var col: Color = RoomArt.accent(type)
	var root := _deck(ship.cells[i].y)
	# FTL-style: the room holds the system's MACHINERY (not the part as seen
	# from outside) and a floor icon that shows the system and its state.
	var foot := Vector2i(1, 1)
	var mn := Vector3i(1 << 20, 0, 1 << 20)
	var mx := -mn
	for c: Vector3i in ship.cells_of(i):
		if c.y == ship.cells[i].y:
			mn = Vector3i(mini(mn.x, c.x), 0, mini(mn.z, c.z))
			mx = Vector3i(maxi(mx.x, c.x), 0, maxi(mx.z, c.z))
	if mx.x >= mn.x:
		foot = Vector2i(mx.x - mn.x + 1, mx.z - mn.z + 1)
	var machine := {}
	var plan := {}
	var size: Vector3i = ship.sizes[i]
	if RoomArt.PLAN_ART and Doorways.walkable_type(type):
		# Machinery on the part's floor plan (FloorPlan "x" spots).
		var base: Vector3i = Defs.MODULES.get(type, {}).get("size", Vector3i.ONE)
		var rot := 1 if size != base and size == Vector3i(base.z, base.y, base.x) else 0
		var facing: String = ship.facing_of[i] if i < ship.facing_of.size() else ""
		plan = FloorPlan.of_part(type, size, rot, facing)
		# The Outpost is drawn as if a command deck filled one cell, it fills
		# sixteen: the rooms drawn later have the rest. Its desks and its table
		# stay out of those, where walls cut them and people walked through.
		for sp: Vector2i in plan.keys() if Defs.family(type) in ["bridge", "command"] else []:
			if ship.cell_owner.get(ship.cells[i] + Vector3i(sp.x / FloorPlan.SPOTS, 0, sp.y / FloorPlan.SPOTS), i) != i:
				plan.erase(sp)
		machine = RoomArt.plan_machine(type, plan, size.x * FloorPlan.SPOTS, size.z * FloorPlan.SPOTS, RoomArt.metal(ship.team), Clarity.hull(ship.team), ship.seat_of[i] != "", _ladder_spots(i))
	else:
		machine = RoomArt.machine(type, foot, RoomArt.metal(ship.team), Clarity.hull(ship.team))
	var node: Node3D = machine.root
	# Cockpit forward screen: only where the bow wall is a wall (no door).
	# Cockpit canopies: the full arc, or the split one where a door opens
	# in the bow wall in front of that seat.
	for cf in node.get_children():
		if not cf.has_meta("canopy_split"):
			continue
		var cs: Node3D = cf.get_meta("canopy_split")
		var t0 := low_corner(ship, i) + Vector3i(int(cf.get_meta("cell_x", 0)), 0, 0)
		var door := walkable(ship, t0 + Vector3i(0, 0, -1)) and connected(ship, t0, t0 + Vector3i(0, 0, -1))
		var drop: Node3D = cf if door else cs
		(cs if door else cf as Node3D).visible = true
		(machine.get("models", []) as Array).erase(drop)
		drop.queue_free()
	for wf in node.get_children():   # pipes on a wall that has a door after all
		if wf.has_meta("wall_cell"):
			var wc := low_corner(ship, i) + Vector3i(wf.get_meta("wall_cell").x, 0, wf.get_meta("wall_cell").y)
			var wn := wc + Vector3i(wf.get_meta("wall_dir").x, 0, wf.get_meta("wall_dir").y)
			if links(ship).has(Doorways.key(wc, wn)):
				(machine.get("models", []) as Array).erase(wf)
				wf.queue_free()
	node.position = floor_center
	if plan.is_empty() and foot == Vector2i(1, 1):
		node.scale = Vector3.ONE * 1.12   # one bold silhouette per room
	elif not plan.is_empty():
		# Plan art is designed on 1 m spots; squeeze it across the floor to
		# the real spot size (2 m cells: 0.67 m), keep heights human-sized.
		var k := FloorPlan.SPOT / RoomArt.SPOT
		node.scale = Vector3(k, 1.0, k)
	root.add_child(node)
	_add_solids(node, ship.cells[i].y)
	# A part of several decks has its machines on every one of them: the floor
	# plan stops you there too, and used to do it with nothing to be seen.
	for up in range(1, size.y if not plan.is_empty() else 1):
		var over: Dictionary = RoomArt.plan_machine(type, plan, size.x * FloorPlan.SPOTS, size.z * FloorPlan.SPOTS, RoomArt.metal(ship.team), Clarity.hull(ship.team), false)
		over.root.position = floor_center + Vector3.UP * (tile_center(ship.cells[i] + Vector3i.UP * up).y - tile_center(ship.cells[i]).y)
		over.root.scale = node.scale
		_deck(ship.cells[i].y + up).add_child(over.root)
		var sign := RoomArt.floor_mark(type, TILE * minf(foot.x, foot.y) * 0.62)
		sign.position += over.root.position
		_deck(ship.cells[i].y + up).add_child(sign)
		machine["decks"] = machine.get("decks", []) + [over]
	if type in Defs.BRAINS and i == CloneTank.brain(ship) and Respawn.clone_cockpit(ship):
		# People come back here: the hull's tank, seen from inside, behind the
		# first seat in the corner nearest you, so it hides no desk. Its cable
		# comes from the right desk, where the battery goes in.
		var cell0 := floor_center + Vector3(1 - foot.x, 0, 1 - foot.y) * TILE * 0.5
		var h := TILE * 0.5 - 0.12
		var spot := Vector3(-h + TankInside.FOOT_R, 0, h - TankInside.FOOT_R)
		var tank := TankInside.build(spot, PackedVector3Array([Vector3(h - 0.32, 0, 0.0), Vector3(h - 0.32, 0, 0.5), Vector3(spot.x + TankInside.FOOT_R + 0.10, 0, 0.5)]))
		tank.position = cell0
		root.add_child(tank)
		_clear_units(machine, node, cell0 + spot, 0.45)
		machine["respawn_bed"] = tank
	var face: String = ship.facing_of[i] if i < ship.facing_of.size() else ""
	var ahead: Vector3 = {"back": Vector3.BACK, "left": Vector3.LEFT, "right": Vector3.RIGHT}.get(face, Vector3.FORWARD)
	if Defs.family(type) == "rocket" and machine.has("hero_pos"):
		var spot0: Vector3 = node.transform * (machine.hero_pos as Vector3)
		var reach := absf(ahead.x) * foot.x * TILE * 0.5 + absf(ahead.z) * foot.y * TILE * 0.5 - (spot0 - floor_center).dot(ahead)
		var rr := RoundRack.make(type, ahead, reach)
		rr.position = spot0
		_clear_units(machine, node, spot0 + ahead * (reach - 0.24), 0.72)
		root.add_child(rr)
		machine["rounds"] = rr
	elif type == "halberd":
		machine["tube"] = _halberd_tube(i, floor_center, ahead, root)
	elif type in ["grinder", "saw", "mines", "probe", "probe2"]:
		machine["works"] = _room_works(i, machine, node, floor_center, ahead, root)
	var bay: String = Defs.MODULES[type].get("bay", "")
	if bay != "" and machine.has("hero_pos"):
		var rack := BayRack.make(ship.team, bay)      # bodies at crew scale: beside the squeezed machinery
		rack.position = node.transform * (machine.hero_pos as Vector3)
		root.add_child(rack)
		machine["bay_rack"] = rack
	if machine.has("chart_r") and (Defs.family(type) in ["bridge", "command"] or type == "gun_desk"):
		var squeeze := node.transform.basis.get_scale()
		var chart := ChartTable.make(ship, float(machine.chart_r) * minf(squeeze.x, squeeze.z), i if type == "gun_desk" else -1)
		chart.position = node.transform * (machine.hero_pos as Vector3)
		root.add_child(chart)
		machine["chart"] = chart
	if type == "ward":
		var over := WardRing.make(ship.team)
		over.position = floor_center
		for q in [-1.0, 1.0]:
			_clear_units(machine, node, floor_center + Vector3(WardRing.CORNER, 0, WardRing.CORNER) * q, 0.4)
		root.add_child(over)
		machine["ward_ring"] = over
	if type == "strange_seeder":
		var seat := SeedStand.make()
		seat.position = floor_center
		root.add_child(seat)
		machine["seed_stand"] = seat
	if Defs.family(type) == "teleporter":
		var pad := TelePad.make(type == "teleporter_l")
		pad.position = floor_center
		for q in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(1, 0, 1)]:
			_clear_units(machine, node, floor_center + q * TelePad.CORNER, 0.4)
		root.add_child(pad)
		machine["tele_pad"] = pad
	if type == "pod" and machine.has("hero_pos"):
		var stand := PodStand.make(ship.team, PodStand.way_out(ship, i), size.x > size.z)
		stand.position = floor_center
		root.add_child(stand)
		machine["pod_stand"] = stand
	# Big painted symbol under the machines: the room's name at a glance.
	var mark := RoomArt.floor_mark(type, TILE * minf(foot.x, foot.y) * 0.62)
	mark.position += floor_center
	root.add_child(mark)
	if type == "pod":
		mark.position += Vector3(foot.x - 1, 0, foot.y - 1) * TILE * 0.5   # clear of the pod
	if type == "strange_seeder":
		mark.pixel_size *= 0.4
		mark.position += Vector3(foot.x, 0, foot.y) * TILE * 0.34   # off the cracked plate
	if bay != "":
		# The rack stands on the middle: the bay's sign lies in two opposite
		# corners instead, one of them before you from any door.
		mark.pixel_size *= 0.46
		mark.position += Vector3(foot.x, 0, foot.y) * TILE * 0.25
		var twin := mark.duplicate()
		twin.position = floor_center * 2.0 - mark.position
		twin.position.y = mark.position.y
		root.add_child(twin)
		mark.set_meta("twin", twin)
	var icon_size := 1.25 if foot.x * foot.y == 1 else 2.0
	var icon := RoomArt.floor_icon(type, icon_size)
	icon.root.position = floor_center + Vector3(-TILE * 0.18 * foot.x, 0, TILE * 0.22 * foot.y)
	if not plan.is_empty():
		# The icon lies on open floor nearest the room's middle, never under
		# a machine or on the station spot.
		var w := size.x * FloorPlan.SPOTS
		var h := size.z * FloorPlan.SPOTS
		var best := Vector2(INF, INF)
		for sp: Vector2i in plan:
			if plan[sp] == ".":
				var o := Vector2((sp.x - (w - 1) * 0.5) * FloorPlan.SPOT, (sp.y - (h - 1) * 0.5) * FloorPlan.SPOT)
				if o.length() < best.length() - 0.01 or (absf(o.length() - best.length()) < 0.01 and o.y > best.y):
					best = o
		if best.x < INF:
			icon.root.position = floor_center + Vector3(best.x, 0, best.y)
		icon.root.scale = Vector3.ONE * (0.8 if foot.x * foot.y == 1 else 0.6)
		if RoomLook.calm and best.x < INF and bay == "" and not type in ["pod", "strange_seeder"]:
			# One sign a room, small, on free floor, never half under a machine.
			mark.position = Vector3(floor_center.x + best.x, mark.position.y, floor_center.z + best.y)
			mark.pixel_size = minf(mark.pixel_size, SIGN_M / 128.0)
	root.add_child(icon.root)
	icon["mark"] = mark
	if mark.has_meta("twin"):
		icon["mark2"] = mark.get_meta("twin")
	# Vision r2 follow-up: where machinery hides the floor symbol (engine
	# blocks, cockpit desks, narrow rooms), the same symbol lies on top of
	# the biggest machine too, so the view from above always finds one.
	var fam := Defs.family(type)
	if not machine.has("chart") and fam in ["thruster", "helm", "bridge", "command", "control", "cannon", "pd", "laser", "beam"] or mini(foot.x, foot.y) <= 1 and not machine.has("stock") and not type in ["grinder", "saw", "mines"]:   # those keep their floor free
		var top := _top_of_biggest(node)
		if not top.is_empty():
			var m2 := RoomArt.floor_mark(type, clampf(float(top.size), 0.5, 1.4))
			m2.position = top.pos + Vector3(0, 0.02, 0)
			m2.set_meta("on_top", true)
			# Light ink on the dark machines; dark ink on the pale gun heroes.
			m2.modulate = RoomArt.mark_color(type, true)
			if fam in ["cannon", "pd", "laser", "beam"]:
				m2.set_meta("ink", Color(0.1, 0.11, 0.13, 0.9))
				m2.modulate = m2.get_meta("ink")
			root.add_child(m2)
			icon["mark2"] = m2
	icon.root.visible = false   # speaks only when the room is in trouble
	var label := Label3D.new()
	var seat: String = ship.seat_of[i]
	label.text = module_label(type).get_slice("\n", 0) + ("\n" + {"helm": "pilot's gun", "gun1": "GUNNER 1 station", "gun2": "GUNNER 2 station", "gun3": "GUNNER 3 station", "gun4": "GUNNER 4 station"}.get(seat, "") if seat != "" else "")
	if type in Defs.BRAINS:
		label.text = module_label(type).get_slice("\n", 0) + ("\nman the base here" if ship.design.get("base", false) else "\nfly the ship here")
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 34
	label.pixel_size = 0.006
	label.outline_size = 10
	label.modulate = col.lightened(0.45)
	label.no_depth_test = true
	label.render_priority = 2
	label.position = floor_center + Vector3(0, 2.1, -TILE * 0.3 * foot.y)
	root.add_child(label)
	var own_tiles := []
	for c: Vector3i in ship.cells_of(i):
		own_tiles.append(c)
	_near_labels.append([label, own_tiles, "room"])
	var spark := RoomArt.sparks()
	spark.position = floor_center + Vector3(0, 0, -TILE * 0.2)
	spark.visible = false
	root.add_child(spark)
	# Who mans what (G): a seated crew figure at the station's chair, with
	# the player's name (or BOT), shown while the seat is taken.
	var sitter: Node3D = null
	if machine.has("seat") and (seat != "" or type in Defs.BRAINS):
		sitter = RoomArt.crew_figure(ship.team)
		sitter.position = node.transform * (machine.seat[0] as Vector3) + Vector3(0, 0.58 * node.scale.y, 0)
		sitter.scale = node.scale
		sitter.rotation.y = machine.seat[1]
		RoomArt.crew_pose(sitter, "sit", 0.0, 0.0)
		var tag := Label3D.new()
		tag.name = "Tag"
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.font_size = 26
		tag.pixel_size = 0.006
		tag.outline_size = 8
		tag.position = Vector3(0, 1.05, 0)
		sitter.add_child(tag)
		sitter.visible = false
		root.add_child(sitter)
	# Somebody without a player at the same chair (CrewDrones.body); once shot
	# they fall and are gone. Players show as sitter.
	var drone: Node3D = null
	if sitter != null:
		drone = RoomArt.crew_figure(ship.team, CrewDrones.body(ship))
		drone.transform = sitter.transform
		RoomArt.crew_pose(drone, "sit", 0.0, 0.0)
		var dtag := Label3D.new()
		dtag.name = "Tag"
		dtag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		dtag.font_size = 26
		dtag.pixel_size = 0.006
		dtag.outline_size = 8
		dtag.position = Vector3(0, 1.05, 0)
		dtag.text = CrewDrones.word(ship)
		dtag.modulate = Color(0.75, 0.78, 0.82)
		drone.add_child(dtag)
		drone.visible = false
		root.add_child(drone)
	_machines[i] = {"node": node, "label": label, "col": col, "machine": machine, "icon": icon, "sparks": spark, "sitter": sitter,
		"drone": drone, "seat": "helm" if type in Defs.BRAINS else seat, "tile": machine_tile(ship, i)}


## Light as ship state (rooms-alive, vision 18 Dec). In a fight the work
## lamps drop ALERT_DIM and small amber lamps over every door breathe
## slowly; a hit anywhere on the ship is one soft dip of all lamps (no
## strobe: G's comfort rule). Unpowered rooms (not online, not broken =
## the ship bar's "off") go dark with low emergency strips round their
## floor edge. PROVISIONAL knobs.
const ALERT_DIM := 0.3
const ALERT_PER_ROOM := 2          # lit door lines per room (a 1-cell cockpit has 4 doors)
const ALERT_BAR_HALF := 0.3        # half length of the door line, m
const ALERT_COL := Color("c46a00") # a step darker and more orange than prompt yellow
var _alert_count := {}             # room part -> lines placed
const ALERT_PERIOD := 3.2
const HIT_DIP := 0.3
const HIT_DIP_T := 0.6
const OFF_LAMP := 0.0
const OFF_FLOOR_DIM := 0.82
const WRECK_WAY := 0.3   # corridors of a wreck: dark, but you still see where to walk


## The reactor aboard a wreck: swells while hot, low and steady once shut down.
func _wreck_glow() -> float:
	if ship.wreck <= 0.0:
		return 0.45
	return ship._hulk.glow if ship._hulk != null else 1.0


const EMERGENCY_COL := Color(1.0, 0.9, 0.72)   # cold white-amber: never the alert amber
var _alert := 0.0
var _alert_on := false
var _alert_check := 0.0
var _clock := 0.0
static var DEV_ALERT := "--alert" in OS.get_cmdline_user_args()   # dev stills/clips
var _hit_seen := -100.0
var _dip_t := 99.0
var _alert_mat: StandardMaterial3D
var _alert_st := {}      # deck root -> SurfaceTool (while building)
var _alert_glow_st := {}
var _alert_glow: StandardMaterial3D
var _alert_nodes: Array = []
var _emerg := {}         # part -> [MeshInstance3D per deck]
# Power coming back (lift 3, vision 18 Dec): a room switched back on does not
# snap lit. Its lamps rise once, in a short sweep from its door, and its
# screens boot once (dark, a dim first light, then content). One soft rise,
# never a blink. In a fight it goes straight to the (passed) fight light.
const POWER_RISE_T := 0.7      # s for one tile's lamps to come up
const POWER_SWEEP := 0.22      # s later per tile further from the door
const POWER_BOOT_T := 1.1      # s for the screens: dark -> dim -> on
var _power_on_at := {}   # part -> game clock when it came back on (rise in progress)
var _power_was_off := {} # part -> was it off last frame
var _power_door := {}    # part -> deck-local point of its door (sweep origin)
var _emerg_mat: StandardMaterial3D


## Dev (--room-state=FAMILY:off): parts drawn as unpowered.
var dev_off := {}


## Does it run, as whoever looks may know it (ShipSystems.seen_online)?
func _seen_on(i: int) -> bool:
	if not ship.has_method("is_online") or ship.is_online(i):
		return true
	return ship.arena_node != null and ShipSystems.seen_online(ship, i, int(_crew().get(multiplayer.get_unique_id(), {}).get("team", ship.team)))


## A room without power: built, not broken, not online (ship bar "off").
func room_off(i: int) -> bool:
	if ship.wreck >= 0.0 and Defs.family(ship.types[i]) == "reactor":
		return false   # the one thing still running aboard a wreck
	return ship.hp[i] > 0.0 and (not _seen_on(i) or dev_off.has(i))


## The lamp multiplier for this frame (fight dimming x hit dip); drives the
## door alert lamps.
func _ship_mood(now: float, delta: float) -> float:
	if now >= _alert_check:
		_alert_check = now + 0.5
		var arena := _arena()
		_alert_on = arena != null and ship.alive and (ShipSystems.in_fight(ship, arena) or DEV_ALERT)
	# Game time (delta), so recordings and slow frames keep the same feel.
	_clock += delta
	_alert = move_toward(_alert, 1.0 if _alert_on else 0.0, delta / 1.5)
	if _alert_mat != null:
		var breath := 0.9 + 0.6 * sin(_clock * TAU / ALERT_PERIOD)
		_alert_mat.emission_energy_multiplier = _alert * breath * 1.1
		_alert_glow.albedo_color.a = _alert * (0.35 + 0.08 * sin(_clock * TAU / ALERT_PERIOD))
		for nd: Node3D in _alert_nodes:
			nd.visible = _alert > 0.01
	var last := -100.0
	for h in ship.hit_time:
		last = maxf(last, float(h))
	if last > _hit_seen:
		if _hit_seen > -50.0 or now - last < 1.0:
			_dip_t = 0.0
		_hit_seen = last
	_dip_t += delta
	var dip := sin(PI * _dip_t / HIT_DIP_T) * HIT_DIP if _dip_t < HIT_DIP_T else 0.0
	return (1.0 - ALERT_DIM * _alert) * (1.0 - dip)


## A small amber lamp over the doorway on both faces (batched per deck).
func _alert_lamp(mid: Vector3, along_x: bool, root: Node3D, k: Vector4i = Vector4i.ZERO) -> void:
	if not _alert_st.has(root):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_alert_st[root] = st
	if not _alert_glow_st.has(root):
		var sg := SurfaceTool.new()
		sg.begin(Mesh.PRIMITIVE_TRIANGLES)
		_alert_glow_st[root] = sg
	var nrm := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
	var ax := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
	var dt: Array = door_tiles(k)
	for side in [-1.0, 1.0]:
		# Vision (small ships): an accent at every ship size. A thin lit
		# line over the door, on the ROOM side only (corridors stay plain),
		# at most ALERT_PER_ROOM per room, and a faint pool in front of it.
		var t: Vector3i = dt[0] if side < 0.0 else dt[1]
		if not is_room(ship, t):
			continue
		var room: int = tiles(ship)[t][0]
		var n: int = _alert_count.get(room, 0)
		if n >= ALERT_PER_ROOM:
			continue
		_alert_count[room] = n + 1
		RoomLook._box_tris(_alert_st[root], mid + Vector3(0, WALL_H - 0.1, 0) + nrm * side * 0.13, ax * ALERT_BAR_HALF, Vector3(0, 0.022, 0), nrm * 0.015, Color.WHITE)
		_glow_quad(_alert_glow_st[root], mid + nrm * side * 0.16 + Vector3(0, 0.024, 0), ax * 0.55, nrm * side * 0.7)


func _alert_flush() -> void:
	if _alert_st.is_empty():
		return
	_alert_mat = StandardMaterial3D.new()
	_alert_mat.albedo_color = Color(0.35, 0.22, 0.05)
	_alert_mat.emission_enabled = true
	_alert_mat.emission = ALERT_COL
	_alert_mat.emission_energy_multiplier = 0.0
	_alert_glow = _glow_mat("alert", ALERT_COL, 0.0)
	for root: Node3D in _alert_glow_st.keys():
		var gm := MeshInstance3D.new()
		gm.name = "AlertGlow"
		gm.mesh = (_alert_glow_st[root] as SurfaceTool).commit()
		gm.material_override = _alert_glow
		gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gm.visible = false
		root.add_child(gm)
		_alert_nodes.append(gm)
	_alert_glow_st.clear()
	for root: Node3D in _alert_st.keys():
		var mi := MeshInstance3D.new()
		mi.name = "AlertLamps"
		mi.mesh = (_alert_st[root] as SurfaceTool).commit()
		mi.material_override = _alert_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		root.add_child(mi)
		_alert_nodes.append(mi)
	_alert_st.clear()


static var _glow_tex: GradientTexture2D


## Additive soft wash: one shared material per kind (fades along v).
static func _glow_mat(kind: String, col: Color, a: float) -> StandardMaterial3D:
	if _glow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_glow_tex = GradientTexture2D.new()
		_glow_tex.gradient = g
		_glow_tex.fill_from = Vector2(0, 0)
		_glow_tex.fill_to = Vector2(0, 1)
		_glow_tex.width = 8
		_glow_tex.height = 64
	var m := StandardMaterial3D.new()
	m.resource_name = kind
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = _glow_tex
	m.albedo_color = Color(col.r, col.g, col.b, a)
	m.disable_receive_shadows = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## A flat quad on the floor: edge centre p, half-width along `half`,
## reaching `reach` inward (UV v 0 at the edge -> 1 at the far side).
static func _glow_quad(st: SurfaceTool, p: Vector3, half: Vector3, reach: Vector3) -> void:
	var q := [p - half, p + half, p + half + reach, p - half + reach]
	var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for k in [0, 2, 1, 0, 3, 2]:
		st.set_normal(Vector3.UP)
		st.set_uv(uv[k])
		st.add_vertex(q[k])


func _emerg_glow_st(y: int, by_glow: Dictionary) -> SurfaceTool:
	if not by_glow.has(y):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		by_glow[y] = st
	return by_glow[y]


## The fight / no-power looks appear mid-match: draw their two material
## kinds once from the start (a tiny quad under the deck) so their shaders
## compile while loading, not on the first alarm (first-draw rule).
func _warm_state_shaders() -> void:
	if _emerg_mat == null:
		_emerg_mat = StandardMaterial3D.new()
		_emerg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_emerg_mat.albedo_color = EMERGENCY_COL
	var q := QuadMesh.new()
	q.size = Vector2(0.01, 0.01)
	q.orientation = PlaneMesh.FACE_Y
	# Inside the floor slab of a real tile of the lowest deck (always shown,
	# in view whenever the ship is): drawn, never seen.
	var lo := deck_range(ship).x
	var at := Vector3.ZERO
	for t: Vector3i in tiles(ship):
		if t.y == lo and walkable(ship, t):
			at = tile_center(t) - Vector3(0, BODY_Y + 0.05, 0)
			break
	var air_warm := ShaderMaterial.new()
	air_warm.shader = preload("res://assets/shaders/air_hatch.gdshader")
	air_warm.render_priority = 1
	var soot_warm := StandardMaterial3D.new()   # the flat soot sprite's kind
	soot_warm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	soot_warm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	soot_warm.albedo_texture = _scar_texture()
	var creep_warm := ShaderMaterial.new()
	creep_warm.shader = FIRE_CREEP
	for m: Material in [_emerg_mat, _glow_mat("warm", Color.BLACK, 0.0), air_warm, soot_warm, creep_warm] + _scar_mats():
		var mi := MeshInstance3D.new()
		mi.name = "WarmState"
		mi.mesh = q
		mi.material_override = m
		mi.position = at
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_deck(lo).add_child(mi)


## Emergency strips of unpowered rooms: built the first time a room goes
## off, then only shown/hidden.
func _update_emergency() -> void:
	for i in _machines.size():
		if _machines[i] == null:
			continue
		var off := room_off(i)
		_track_power(i, off)
		if off and not _emerg.has(i):
			_emerg[i] = _emergency_strips(i)
		if _emerg.has(i):
			# The strips stay until the lamps are up: no dark gap between them.
			var rising := _power_on_at.has(i)
			for mi: Node3D in _emerg[i]:
				mi.visible = off or rising


## Off -> on: start the rise (not in a fight: there the room goes straight to
## the fight light). The rise ends POWER_RISE_T after the furthest tile starts.
func _track_power(i: int, off: bool) -> void:
	var was: bool = _power_was_off.get(i, off)
	_power_was_off[i] = off
	if off:
		_power_on_at.erase(i)
		return
	if was and not _alert_on:
		_power_on_at[i] = _clock
	elif _power_on_at.has(i) and _clock - float(_power_on_at[i]) > POWER_RISE_T + POWER_SWEEP * 6.0 + POWER_BOOT_T:
		_power_on_at.erase(i)
	if _alert_on:
		_power_on_at.erase(i)


## 0..1: how far tile T of part I has come back on (1 = fully lit, no rise).
func power_rise(i: int, t: Vector3i) -> float:
	if not _power_on_at.has(i):
		return 1.0
	if not _power_door.has(i):
		_power_door[i] = _room_door_point(i)
	var d: Vector3 = _power_door[i]
	var steps := Vector2(tile_center(t).x - d.x, tile_center(t).z - d.z).length() / TILE
	var u := clampf((_clock - float(_power_on_at[i]) - steps * POWER_SWEEP) / POWER_RISE_T, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


## The screens' boot: dark, a dim first light, then content (monotonic: no blink).
func power_boot(i: int) -> float:
	if not _power_on_at.has(i):
		return 1.0
	var u := (_clock - float(_power_on_at[i])) / POWER_BOOT_T
	return 0.0 if u < 0.3 else (0.25 if u < 0.65 else 1.0)


## The sweep's origin: the middle of the room's first built door, else its first tile.
func _room_door_point(i: int) -> Vector3:
	var own := {}
	var layout := tiles(ship)
	for t: Vector3i in layout:
		if i in (layout[t] as Array):
			own[t] = true
	for k: Vector4i in door_edges(ship):
		if is_hatch(k):
			continue
		for t in door_tiles(k):
			if own.has(t):
				return door_mid(k)
	for t in own:
		return tile_center(t)
	return Vector3.ZERO


func _emergency_strips(i: int) -> Array:
	if _emerg_mat == null:
		_emerg_mat = StandardMaterial3D.new()
		_emerg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_emerg_mat.albedo_color = EMERGENCY_COL
	var own := {}
	var layout := tiles(ship)
	for t: Vector3i in layout:
		if i in (layout[t] as Array):
			own[t] = true
	var by_deck := {}
	var by_glow := {}
	for t: Vector3i in own:
		if not by_deck.has(t.y):
			var st0 := SurfaceTool.new()
			st0.begin(Mesh.PRIMITIVE_TRIANGLES)
			by_deck[t.y] = st0
		var st: SurfaceTool = by_deck[t.y]
		var c := Vector3(t.x * TILE, floor_y(t.y) + 0.02, t.z * TILE)
		for d: Vector3i in FLAT:
			if own.has(t + d):
				continue
			# Long dashes (3 per edge, short gaps): bright, nearly continuous,
			# still never mistaken for a walk line; a soft amber wash spills
			# inward from them (the room's only light).
			var dn := Vector3(d.x, 0, d.z)
			var off := dn * (TILE / 2.0 - 0.1)
			var ax := Vector3(0, 0, 1) if d.x != 0 else Vector3(1, 0, 0)
			for k in 3:
				var at := ((k + 0.5) / 3.0 - 0.5) * (TILE - 0.2)
				RoomLook._box_tris(st, c + off + ax * at, ax * 0.27, Vector3(0, 0.012, 0), dn * 0.045, EMERGENCY_COL)
			_glow_quad(_emerg_glow_st(t.y, by_glow), c + dn * (TILE / 2.0 - 0.14) + Vector3(0, 0.006, 0), ax * (TILE / 2.0), -dn * 0.5)
	var out := []
	for y in by_glow:
		var gm := MeshInstance3D.new()
		gm.name = "EmergencyGlow"
		gm.mesh = (by_glow[y] as SurfaceTool).commit()
		gm.material_override = _glow_mat("emerg", EMERGENCY_COL, 0.22)
		gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_deck(y).add_child(gm)
		out.append(gm)
	for y in by_deck:
		var mi := MeshInstance3D.new()
		mi.name = "Emergency"
		mi.mesh = (by_deck[y] as SurfaceTool).commit()
		mi.material_override = _emerg_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_deck(y).add_child(mi)
		out.append(mi)
	return out


## HUD hook (room bar hover): outline one part's room on the floor, -1
## clears. A soft white frame that breathes, over every tile of the part
## (all decks), so it reads in grey and on any floor colour.
func highlight_part(i: int) -> void:
	if i == _hl_part:
		return
	_hl_part = i
	if _hl_node != null:
		_hl_node.queue_free()
		_hl_node = null
	if i < 0 or i >= ship.types.size() or DisplayServer.get_name() == "headless":
		return
	var own := {}
	var layout := tiles(ship)
	for t: Vector3i in layout:
		if i in (layout[t] as Array):
			own[t] = true
	if own.is_empty():
		return
	_hl_node = Node3D.new()
	_hl_node.name = "Highlight"
	add_child(_hl_node)
	if _hl_mat == null:
		_hl_mat = StandardMaterial3D.new()
		_hl_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_hl_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_hl_mat.no_depth_test = false
		_hl_mat.albedo_color = Color(1, 1, 1, 0.85)
	for t: Vector3i in own:
		var c := Vector3(t.x * TILE, floor_y(t.y) + 0.035, t.z * TILE)
		for d: Vector3i in FLAT:
			if own.has(t + d):
				continue
			var off := Vector3(d.x, 0, d.z) * (TILE / 2.0 - 0.18)
			var size := Vector3(0.09, 0.02, TILE - 0.27) if d.x != 0 else Vector3(TILE - 0.27, 0.02, 0.09)
			_box(c + off, size, _hl_mat, _hl_node)


## The part highlighted by highlight_part (-1 none).
func highlighted_part() -> int:
	return _hl_part


## Ship bar hover (HUD thread): the pointed room lights up in 3D, a pointed
## crew member gets a ring on their tile.
var _crew_ring: MeshInstance3D = null


func _follow_bar_pointer() -> void:
	var on := Clarity.pointed(ship.ship_id)
	if on and not Clarity.point_crew and not Clarity.point_parts.is_empty():
		highlight_part(int(Clarity.point_parts[0]))
	else:
		highlight_part(-1)
	var ring_at = null
	if on and Clarity.point_crew and not Clarity.point_tiles.is_empty():
		ring_at = Clarity.point_tiles[0]
	if ring_at is Vector3i:
		if _crew_ring == null:
			var tm := TorusMesh.new()
			tm.inner_radius = 0.42
			tm.outer_radius = 0.52
			_crew_ring = MeshInstance3D.new()
			_crew_ring.name = "CrewPointer"
			_crew_ring.mesh = tm
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color(1, 1, 1, 0.9)
			_crew_ring.material_override = m
			_crew_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(_crew_ring)
		var t: Vector3i = ring_at
		_crew_ring.position = Vector3(t.x * TILE, floor_y(t.y) + 0.05, t.z * TILE)
		_crew_ring.visible = true
	elif _crew_ring != null:
		_crew_ring.visible = false


const ROOMS_AGAIN := 0.5   # s: what was built in the rooms since then follows
var _rooms_at := -INF
static var rooms_outside := "--rooms-outside" in OS.get_cmdline_user_args()   # dev: the window on foot draws the rooms too, as before


## The window on foot shows the ship from outside. It drew every room again, inside
## the closed hull: three quarters of its pieces.
func _keep_rooms_in() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if rooms_outside or now < _rooms_at + ROOMS_AGAIN:
		return
	_rooms_at = now
	for v: VisualInstance3D in find_children("*", "VisualInstance3D", true, false):
		if v.layers & 1:
			v.layers = v.layers & ~1 | Clarity.LAYER_ROOMS
	_lamps_under_floors()


## The engine lights one picture with 256 lamps at most, picked by chance. Every ship
## and base has fewer in sight but the Lighthouse (440): there a lamp goes out while
## a floor lies over it and over all four tiles beside it, nobody sees that room.
const MANY_LAMPS := 200   # tiles
var _lamps_for := []      # deck and holes they were last put out for

func _lamps_under_floors() -> void:
	if _fake_light or _tile_nodes.size() <= MANY_LAMPS:
		return
	var now := [_shown_to, hash(ship.get("lost"))]
	if now == _lamps_for:
		return
	_lamps_for = now
	var top := {}   # x, z -> the highest shown floor there
	for t: Vector3i in _tile_nodes:
		if t.y <= _shown_to and not severed(ship, t):
			top[Vector2i(t.x, t.z)] = maxi(t.y, top.get(Vector2i(t.x, t.z), t.y))
	for d in _decks:
		for l: OmniLight3D in _decks[d].find_children("*", "OmniLight3D", true, false):
			var at := to_local(l.global_position)
			var c := Vector2i(roundi(at.x / TILE), roundi(at.z / TILE))
			var under := true
			for q: Vector2i in [c, c + Vector2i.LEFT, c + Vector2i.RIGHT, c + Vector2i.UP, c + Vector2i.DOWN]:
				under = under and int(top.get(q, -99)) > int(d)
			l.layers = 0 if under else Clarity.LAYER_ROOMS


func _process(delta: float) -> void:
	if _hl_mat != null and _hl_node != null:
		_hl_mat.albedo_color.a = 0.55 + 0.35 * sin(Time.get_ticks_msec() * 0.006)
	if _machines.is_empty() or not is_instance_valid(ship):
		return
	# Perf: a closed ship's interior is hidden (cutaway off); its lights,
	# icons and labels catch up the frame it is shown again.
	if not is_visible_in_tree():
		return
	_keep_rooms_in()
	_follow_bar_pointer()
	_step_walls(delta)
	_step_shade(delta)
	var now := Time.get_ticks_msec() / 1000.0
	var layout := tiles(ship)
	var mood := _ship_mood(now, delta)
	_update_emergency()
	_update_windows()
	# Room lights: a fresh hit flashes; a BROKEN system's room flickers cold
	# white (never orange: orange means fire); thin air tints the room blue.
	for t in _tile_nodes:
		var fresh := 99.0
		var broken := false
		for i in layout[t]:
			fresh = minf(fresh, now - ship.hit_time[i])
			if ship.hp[i] <= 0.0 and not is_structure(ship.types[i]) and not RefitYard.unmade(ship, i):
				broken = true
		var n: Dictionary = _tile_nodes[t]
		var flash := clampf(1.0 - fresh / 0.6, 0.0, 1.0)
		var a: float = ship.air.get(t, 100.0)
		# Low air DARKENS and greys the room in steps (G is colourblind and
		# prefers darken; vision r1: blue tint read as pretty, not danger).
		# Below 30 % the light breathes slowly. Colour never carries it alone.
		var dk := air_dark(a)
		# Unpowered room (same test as the ship bar's "off"): lamps nearly
		# out, the floor a step darker; emergency strips (_update_emergency)
		# keep its outline. Symbols, marks, crew and doors are unshaded or
		# lit apart, so they keep reading.
		var main0: int = layout[t][0]
		var off: bool = not is_structure(ship.types[main0]) and room_off(main0)
		# Power coming back: 0 = still dark (off look), 1 = fully on.
		var pw := 0.0 if off else (power_rise(main0, t) if not is_structure(ship.types[main0]) else (WRECK_WAY if ship.wreck >= 0.0 else 1.0))
		# Aboard a wreck only the reactor still burns: its room swells with it.
		var mood_t := mood * (_wreck_glow() if ship.wreck >= 0.0 and not off else 1.0)
		# A quiet room looks as it did in the last picture.
		var quiet: Array = [] if broken or flash > 0.0 or a < AIR_PULSE else [a, pw, mood_t, t.y == _peek_deck, detail, main0 == _signs_for]
		if not quiet.is_empty() and n.get("quiet") == quiet:
			continue
		n["quiet"] = quiet
		var fm: StandardMaterial3D = n.floor
		if not n.has("albedo"):
			n["albedo"] = fm.albedo_color
		fm.albedo_color = (n.albedo as Color).darkened(minf(0.85, air_floor(dk) + (PLAN_FLOOR_DIM if t.y == _peek_deck else 0.0) + OFF_FLOOR_DIM * (1.0 - pw)))
		var lit := (1.0 - dk) * mood_t * lerpf(OFF_LAMP, 1.0, pw)
		if RoomLook.calm:   # the floor's own light, the same on every graphics level
			if main0 == _signs_for:   # you see where you stand, also with the power off
				lit = maxf(lit, 0.5 * (1.0 - dk))
			if broken:
				lit *= 0.4 if fmod(now * 7.0 + t.x * 0.3 + t.z * 0.7, 1.0) < 0.3 else 1.0
			fm.emission = Color(1.0, 0.9, 0.8) * flash * 0.35 + fm.albedo_color * (CALM_HALL if is_structure(ship.types[main0]) else CALM_ROOM) * lit
		else:
			fm.emission = Color(1.0, 0.9, 0.8) * flash * 0.35 + (FAKE_LIGHT * lit if _fake_light else Color.BLACK)
		var breathe := (0.7 + 0.3 * sin(now * 2.2)) if a < AIR_PULSE else 1.0
		# FTL: an airless room is STRIPED, a shape and not only a tint (vision,
		# G colourblind): faint hatch below AIR_PULSE, stronger below the last step.
		var hatch_a := 0.0 if a >= AIR_PULSE else (AIR_HATCH_LOW if a >= AIR_STEPS[-1] else AIR_HATCH_OUT)
		if hatch_a > 0.0 and not n.has("hatch") and detail >= 2:
			n["hatch"] = _air_hatch(t)
		if n.has("hatch"):
			var hm: MeshInstance3D = n.hatch
			hm.visible = hatch_a > 0.0 and detail >= 2
			# Dark wash + pale cold stripes (r2): dark stripes alone vanished.
			(hm.material_override as ShaderMaterial).set_shader_parameter("amount", 1.0 if hatch_a >= AIR_HATCH_OUT else 0.0)
		# Less air: fewer, emptier bubbles on the floor; struck through at 0.
		var lvl := air_badge(a)
		var low: bool = lvl != "" and detail >= 2
		if low and not n.has("o2"):
			var o2 := RoomArt._flat_sprite(RoomArt.tex("icon_o2_2"), 0.9)
			o2.position = tile_center(t) - Vector3(0, BODY_Y - 0.05, 0) + Vector3(TILE * 0.28, 0, -TILE * 0.28)
			_deck(t.y).add_child(o2)
			n["o2"] = o2
		if n.has("o2"):
			var o2s: Sprite3D = n.o2
			o2s.visible = low
			if low:
				o2s.texture = RoomArt.tex(lvl)
				o2s.modulate = Color(0.92, 0.95, 1.0, 0.55 + 0.45 * breathe)
		var light: OmniLight3D = n.light
		if broken:
			light.light_color = Color(0.75, 0.85, 1.0)
			light.light_energy = (0.25 if fmod(now * 7.0 + t.x * 0.3 + t.z * 0.7, 1.0) < 0.3 else 0.8) * (1.0 - 0.6 * dk) * mood
		else:
			# Warm light, spilled with the room's system colour (Cosmoteer/FTL).
			if not n.has("tint"):
				var main: int = layout[t][0]
				n["tint"] = Color(1.0, 0.96, 0.9) if is_structure(ship.types[main]) else Color(1.0, 0.96, 0.9).lerp(RoomArt.accent(ship.types[main]), 0.06)
			light.light_color = (n.tint as Color).lerp(Color(0.62, 0.62, 0.64), dk * 0.7)
			# Rooms: a dimmer work lamp, the hero's key light does the rest
			# (pools of light, darker corners; vision r1).
			if not n.has("lamp"):
				n["lamp"] = 0.9 if is_structure(ship.types[layout[t][0]]) else 0.55
			light.light_energy = (float(n.lamp) + flash) * (1.0 - AIR_LAMP_DIM * dk) * breathe * mood_t * lerpf(OFF_LAMP, 1.0, pw)
	_update_hazard_fx(now)
	_update_plan(now)
	_fade_badges()
	_update_doors()
	_update_vents(_clock)   # game clock: the rush lasts game seconds (clips run slower than real time)
	_update_near_labels()
	_show_stock()
	for i in _machines.size():
		var m = _machines[i]
		if m == null:
			continue
		var frac: float = ship.hp[i] / ship.max_hp[i]
		var online: bool = _seen_on(i) and not dev_off.has(i)
		var unmade: bool = frac < 1.0 and RefitYard.unmade(ship, i)
		if unmade:   # dark and whole: nothing in it is broken
			frac = 1.0
			online = false
		var burning: bool = ship.wreck >= 0.0 and not room_off(i) and frac > 0.0
		# (Not the short dip of a hit: that stays with the lamps.)
		m.machine["room_light"] = (1.0 - ALERT_DIM * _alert)
		RoomArt.set_working(m.machine, frac, online or burning, now)
		for over: Dictionary in (m.machine as Dictionary).get("decks", []):
			over["room_light"] = float(m.machine.room_light) * pow(1.0 - AIR_LAMP_DIM * air_dark(ship.air.get(m.tile + Vector3i.UP, 100.0)), 2.0)
			RoomArt.set_working(over, frac, online or burning, now)
		if ship.types[i] == "cloak" and ship.get("_cloak_look"):
			RoomArt.set_veil(m.machine, ship._cloak_look._lit)
		if burning:   # a wreck's reactor: its glow is the clock you can see
			for gm: StandardMaterial3D in (m.machine as Dictionary).get("lights", []):
				gm.emission_energy_multiplier *= _wreck_glow()
			if (m.machine as Dictionary).has("key"):
				((m.machine as Dictionary).key.light as OmniLight3D).light_energy *= _wreck_glow()
		if (m.machine as Dictionary).has("rounds"):
			var t0: String = ship.types[i]
			if Warhead.loaded(ship, i) and frac > 0.0:   # inside, the cage is the only sign of it
				(m.machine.rounds as RoundRack).follow(1, "antimatter_warhead")
			else:
				(m.machine.rounds as RoundRack).follow(Supply.shots_left(ship, i).x if frac > 0.0 else 0, "strange_warhead" if Supply.is_warhead(t0) else "")
		if (m.machine as Dictionary).has("works"):
			(m.machine.works as RoomWorks).follow(online and frac > 0.0, _works_state(i), get_process_delta_time())
		if (m.machine as Dictionary).has("tube"):
			(m.machine.tube as ChargeTube).follow(ship.charges[i] if frac > 0.0 and i < ship.charges.size() else 0.0)
		if (m.machine as Dictionary).has("ward_ring"):
			(m.machine.ward_ring as WardRing).follow(online and frac > 0.0, 1.0 - ShipSystems.ward_left(ship, i) / Defs.WARD_RECHARGE)
		if (m.machine as Dictionary).has("seed_stand"):
			var secs := Boarding.seed_left(ship, i)
			(m.machine.seed_stand as SeedStand).follow(frac > 0.0 and not FabGear.seedless(ship, i),
				1.0 - secs / float(Defs.MODULES[ship.types[i]].seeder.arm) if secs >= 0.0 else -1.0)
		if (m.machine as Dictionary).has("tele_pad"):
			(m.machine.tele_pad as TelePad).follow(online and frac > 0.0)
		if (m.machine as Dictionary).has("pod_stand"):
			(m.machine.pod_stand as PodStand).follow(online and frac > 0.0, ship.pod_ready(i), PodStand.is_away(ship, i),
				ship.cell_sink_wants(i) and _my_battery())
		if (m.machine as Dictionary).has("bay_rack"):
			(m.machine.bay_rack as BayRack).follow(BayDrones.bodies(ship, i), online and frac > 0.0, ship.house_drones.has(i))
			var mine: Dictionary = _crew().get(multiplayer.get_unique_id(), {})
			var load: int = mine.get("carry", 0) if mine.get("walk", 0) == ship.ship_id and mine.get("team", -1) == ship.team else 0
			(m.machine.bay_rack as BayRack).socket(ship.house_drones.has(i), load > 0 and BayDrones.use(ship, i, load).get("do", "") == "drone_start")
		if (m.machine as Dictionary).has("respawn_bed") and ship.has_method("respawn_state"):
			(m.machine.respawn_bed as RespawnBed).follow(ship.respawn_state(), i, frac, online)
		if (m.machine as Dictionary).has("fab"):
			FabArt.show(m.machine, Fabricator.state(ship, i), frac > 0.0 and Fabricator.has_power(ship, i), now,
				(Fabricator.RECIPES.keys() + ["ferrite"]).any(func(k): return Fabricator.room(ship, i, k) > 0), ship, ship.cell_pos(i))
		# Power coming back: screens boot once (dark, dim, on), the glow
		# strips and key light come up with the room's lamps.
		if online and frac > 0.0 and _power_on_at.has(i):
			var boot := power_boot(i)
			for md in (m.machine as Dictionary).get("models", []):
				RoomModels.set_power(md, boot * (1.0 if frac >= 0.5 else 0.5))
			var rise := power_rise(i, ship.cells[i])
			for gm: StandardMaterial3D in (m.machine as Dictionary).get("lights", []):
				gm.emission_energy_multiplier *= rise
			if (m.machine as Dictionary).has("key"):
				var kd0: Dictionary = (m.machine as Dictionary).key
				(kd0.light as OmniLight3D).light_energy *= rise
				(kd0.mat as StandardMaterial3D).albedo_color.a *= rise
		# No air (r2): the hero's key light and floor glow dim with the room,
		# so an airless room is one clear step darker than its neighbours.
		var mk: Dictionary = m.machine
		if mk.has("key"):
			var adk := air_dark(float(ship.air.get(m.tile, 100.0)))   # where it stands, not at a nozzle
			if adk > 0.0:
				var kd: Dictionary = mk.key
				# Twice as hard as the lamps: it is most of the light on the floor.
				var left := pow(1.0 - AIR_LAMP_DIM * adk, 2.0)
				(kd.light as OmniLight3D).light_energy *= left
				(kd.mat as StandardMaterial3D).albedo_color.a *= left
		var was_on: bool = m.get("on", online and frac > 0.0)   # first seen dark: it is not going off now
		var on_now: bool = online and frac > 0.0
		if was_on and not on_now and detail >= 2 and not SelfSound.says_off(ship) and not SeatFirst.says_off(ship, i) and not _blown_off(i):
			Sfx.power_off((m.machine.root as Node3D).global_position)
		m["on"] = on_now
		# The three FTL states stay apart: broken = wrench + sparks.
		var state := "ok" if frac >= 1.0 else ("damaged" if frac > 0.0 else "broken")
		RoomArt.set_icon_state(m.icon, state, now)
		_fade_marks_under_hud(m.icon)
		_update_scars(i, frac)
		var sp: Node3D = m.sparks
		sp.visible = frac <= 0.0 or (frac < 0.5 and fmod(now * 0.7 + i * 0.37, 1.0) < 0.25)
		if sp.visible:
			var burst := fmod(now * 1.3 + i * 0.53, 1.0) < 0.12
			(sp.get_node("Spark") as CPUParticles3D).emitting = burst or frac > 0.0
			(sp.get_node("Flash") as OmniLight3D).light_energy = 0.35 if burst else 0.0
		if m.sitter:
			_update_sitter(m, i)
		_update_energy_art(m.machine, i, now)
		if ship.types[i] == "extinguisher":
			var bottle: Node3D = (m.machine.root as Node3D).get_node_or_null("Bottle")
			if bottle:
				bottle.visible = not cabinet_empty(_crew(), ship, i)
		m.label.modulate = Color(1, 1, 1) if frac <= 0.0 else m.col.lightened(0.45)
		var doom: float = ship.part_doom(i) if ship.has_method("part_doom") else 0.0
		_update_doom(m, i, doom, now)
		var status := "BROKEN" if frac <= 0.0 else ("%d %%" % roundi(frac * 100) if frac < 1.0 else "")
		if frac <= 0.0 and doom > 0.0:
			status = "BREAKING UP"
		if frac > 0.0 and not online:
			status = "OFF: needs more crew"
		if unmade:
			status = "NOT BUILT YET"
		_set_status(m.label, status)


## A broken part close to being destroyed (weapons' part_doom 0..1, G
## 2026-12-10: "red or smoking or cracked tiles" show it is not long for this
## world): thick dark smoke that grows with each step, and a red glow pulsing
## faster as it nears the end (red, not orange: orange means fire).
func _update_doom(m: Dictionary, i: int, doom: float, now: float) -> void:
	var fx: Node3D = m.get("doom_fx")
	var step := roundi(doom * 4.0)
	if step <= 0 or detail < 2:
		if fx:
			fx.visible = false
		return
	if fx == null or int(m.get("doom_step", 0)) != step:
		if fx:
			fx.queue_free()
		fx = Node3D.new()
		var mr: Node3D = m.machine.root
		fx.position = mr.position
		var smoke := ArtFx.room_smoke(TILE, 0.5 + 0.25 * step)
		smoke.position.y = TILE * 0.45
		fx.add_child(smoke)
		var glow := OmniLight3D.new()
		glow.name = "Glow"
		glow.light_color = Color(1.0, 0.12, 0.06)
		glow.omni_range = TILE * 1.8
		glow.omni_attenuation = 0.7
		glow.position = Vector3(0, 0.9, 0)
		fx.add_child(glow)
		mr.get_parent().add_child(fx)
		m["doom_fx"] = fx
		m["doom_step"] = step
	fx.visible = true
	var rate := 1.0 + 2.0 * step
	(fx.get_node("Glow") as OmniLight3D).light_energy = (1.5 + 2.5 * step / 4.0) * (0.35 + 0.65 * absf(sin(now * rate * PI + i)))


## Somebody without a player died here: down beside the chair, to a side that is
## free, or where they stood.
func _falls(m: Dictionary, dr: Node3D, i: int) -> void:
	var f := RoomArt.crew_figure(ship.team, str(dr.get_meta("race")))
	f.transform = dr.transform
	dr.get_parent().add_child(f)
	var base := floor_y(ship.cells[i].y)
	if m.has("chair"):
		RoomArt.crew_pose(f, "idle", 0.0, 0.0)
		RoomArt.crew_fall(f, base)
		return
	RoomArt.crew_pose(f, "sit", 0.0, 0.0)
	var to := dr.transform.basis.x.normalized() * 0.8
	var at := Vector3(dr.position.x, base + BODY_Y, dr.position.z)
	RoomArt.crew_fall(f, base, to if can_stand(ship, at + to) or not can_stand(ship, at - to) else -to)


## A bot that left its station (BotFix) is where it walks, not in its chair.
func _bot_on_feet(m: Dictionary, dr: Node3D, i: int) -> void:
	var o = ship.bot_out.get(m.seat)
	if o == null:
		if m.has("chair"):
			dr.transform = m.chair
			m.erase("chair")
			HandSound.mate(ship, dr, {})
		return
	if not i in tiles(ship).get(seat_tile(ship, m.seat), []):
		dr.visible = false   # one body, not one at each of its guns
	var up: Vector3 = global_transform * (o.at as Vector3)
	if not m.has("chair"):
		m["chair"] = dr.transform
		dr.global_position = up
	var was := dr.global_position
	dr.global_position = was.lerp(up, 0.25)
	m["pace"] = lerpf(float(m.get("pace", 0.0)), was.distance_to(dr.global_position) / maxf(get_process_delta_time(), 0.001), 0.2)
	dr.rotation.y = lerp_angle(dr.rotation.y, float(o.yaw), 0.2)
	if dr.visible:
		HandSound.mate(ship, dr, o)


## Seated figure: the player in that seat (name), else a seat bot (BOT)
## where bots man empty seats; hidden when nobody mans it.
func _update_sitter(m: Dictionary, i: int) -> void:
	var arena := _arena()
	var fig: Node3D = m.sitter
	var who := ""
	var crew := _crew()
	for p in crew:
		if crew[p].get("ship", 0) == ship.ship_id and crew[p].get("seat", "") == m.seat:
			who = str(Net.players.get(p, "Crew"))
			RoomArt.figure_race(fig, ship.team, str(crew[p].get("race", "human")))
	if who == "" and arena and arena.has_method("_bots_allowed") and ship.hp[i] > 0.0:
		if arena.bot_at(ship, m.seat) and (m.seat != "helm" or ship.has_family("thruster")) and ship.wreck < 0.0:
			who = "DRONE"
	# Just killed: they go down where they were.
	var was_drone: bool = m.get("drone_was", false)
	m["drone_was"] = who == "DRONE"
	var dfig: Node3D = m.get("drone")
	if was_drone and who == "" and m.seat in ship.drones_down and dfig != null and dfig.is_visible_in_tree():
		_falls(m, dfig, i)
	# The pilot seat shows only at the main helm (the one seat_tile points to).
	if m.seat == "helm" and seat_tile(ship, "helm") != ship.cells[i]:
		who = ""
	var dr: Node3D = m.get("drone")
	if dr != null:
		dr.visible = who == "DRONE" and detail >= 2
		m["drone_live"] = who == "DRONE"
		_bot_on_feet(m, dr, i)
		if dr.visible:
			RoomArt.figure_race(dr, ship.team, CrewDrones.body(ship))
			var job: String = ship.bot_out[m.seat].get("job", "") if ship.bot_out.has(m.seat) else ""
			if not m.has("chair"):
				RoomArt.crew_pose(dr, "sit_work", 0.0, _clock, _since_hit(m, i))
			elif job in ["seal", "fire"]:
				RoomArt.crew_pose(dr, "seal" if job == "seal" else "spray", 0.0, _clock)
			else:
				RoomArt.crew_pose(dr, "walk" if float(m.get("pace", 0.0)) > 0.3 else "idle", float(m.get("pace", 0.0)), _clock)
		var marked: bool = Engine.get_process_frames() - int(m.get("marked_f", -100)) <= 2   # the HUD mark shows it
		if dr.visible and ship.arena_node != null:
			(dr.get_node("Tag") as Label3D).text = CrewDrones.tag(ship, int(ship.arena_node.crew.get(multiplayer.get_unique_id(), {}).get("team", -1)))
		(dr.get_node("Tag") as Label3D).visible = who == "DRONE" and not marked and not _foe_words() and _tag_clear(dr.get_node("Tag") as Label3D, who)
	fig.visible = who != "" and who != "DRONE" and detail >= 2
	if fig.visible and fig.is_visible_in_tree() and (not _fake_light or Engine.get_process_frames() % 4 == i % 4):
		# Crew at work (rooms-alive r2): the seated figure works its
		# station; a new hit on the room starts a flinch on the game clock,
		# so clips keep the real feel.
		RoomArt.crew_pose(fig, "sit_work", 0.0, _clock, _since_hit(m, i))
	var tag := fig.get_node("Tag") as Label3D
	tag.text = who
	# Name tags give way to HUD prompts, cards and the peek label.
	if fig.visible:
		tag.visible = _tag_clear(tag, who) and not _foe_words()
	tag.modulate = Clarity.glow(ship.team).lightened(0.5)
	TeamSign.beside(tag, ship.team)


## Seconds since this room was last hit, for the figure in its chair.
func _since_hit(m: Dictionary, i: int) -> float:
	var ht := float(ship.hit_time[i])
	if ht != float(m.get("hit_seen", ht)):
		m["flinch_at"] = _clock
	m["hit_seen"] = ht
	return _clock - float(m.get("flinch_at", -100.0))


## I walk about in this ship: FoeWords names everybody at a station.
func _foe_words() -> bool:
	var arena := _arena()
	return arena != null and FoeWords.on_my_ship(arena, self)


func _tag_clear(tag: Label3D, who: String) -> bool:
	var cam := _root_cam()
	if cam == null or cam.is_position_behind(tag.global_position):
		return true
	var sp := cam.unproject_position(tag.global_position)
	var w := 14.0 * who.length() + 10.0
	var r := Rect2(sp - Vector2(w / 2.0, 14.0), Vector2(w, 28.0))
	return not (Clarity.under_hud(r) or Clarity.under_marks(r) or Clarity.card_windows.any(func(c): return c.intersects(r)))


## Where the local player stands on this ship (interior units), or null.
func _viewer_local() -> Variant:
	var arena := _arena()
	var ctl = arena.get("controller") if arena else null
	if ctl == null or not is_instance_valid(ctl):
		return null
	if ctl.my().get("walk", 0) != ship.ship_id:
		return null
	return ctl._walk_pos


func _update_near_labels() -> void:
	# Vision r3 (crew round 3): room names + health only on Tab (G: numbers
	# on Tab), for rooms near you; the normal view reads state from the big
	# floor symbol. Badge words (fire/breach) follow the same rule.
	var at = _viewer_local()
	var here := Vector3i(1 << 20, 0, 0)
	if at != null:
		here = tile_of(at)
	var tab: bool = Clarity.informed
	_near_labels = _near_labels.filter(func(e): return is_instance_valid(e[0]))
	near_flat.clear()
	for e in _near_labels:
		var lab: Label3D = e[0]
		var show := false
		var in_it := false
		if tab:
			for t: Vector3i in e[1]:
				if t.y == here.y and absi(t.x - here.x) <= NEAR_LABEL_TILES and absi(t.z - here.z) <= NEAR_LABEL_TILES:
					show = true
				if t == here:
					in_it = true
		# The words are drawn flat by crew_overlay (vision batch 3: a world-
		# size label grew huge near the camera, ran over panels and was cut;
		# Tab must be the tidiest screen). The 3D label only keeps the text.
		# (Lost once in a merge that took one side's whole file; the crew
		# test guards it now.)
		lab.visible = false
		if show and e[2] != "badge" and lab.text.strip_edges() != "":
			near_flat.append([lab.global_position, lab.text, lab.modulate, e[2], in_it])


const NEAR_LABEL_TILES := 3


## Machinery you cannot walk through (client side: you move yourself, the
## host trusts it). Pieces near a doorway or hatch stay walk-through so no
## machine can wall a door off. Knob: MACHINES_SOLID.
const MACHINES_SOLID := false   # FloorPlan "x" spots are the solid machinery now (layouts); mesh solids disagreed with them (QA r2: trapped in the Vanguard bridge)
var _solids: Dictionary = {}   # Vector3i tile -> Array[Rect2] (interior x/z)


func _add_solids(node: Node3D, deck: int) -> void:
	if not MACHINES_SOLID:
		return
	# Each doorway keeps a clear approach on both sides: 1.3 m wide (+ body),
	# 0.75 m deep. A machine piece inside it stays walk-through.
	var lanes: Array[Rect2] = []
	for k: Vector4i in door_edges(ship):
		if k.y != deck:
			continue
		var mid := door_mid(k)
		var nrm := Vector3(hatch_dir(k)) if is_hatch(k) else (tile_center(door_tiles(k)[1]) - tile_center(door_tiles(k)[0])).normalized()
		var half := Vector2(0.75, 0.65 + BODY_R) if absf(nrm.x) > 0.5 else Vector2(0.65 + BODY_R, 0.75)
		lanes.append(Rect2(Vector2(mid.x, mid.z) - half, half * 2.0))
	for r: Rect2 in RoomArt.solids(node):
		var sc := node.scale.x
		var rr := Rect2(Vector2(node.position.x, node.position.z) + r.position * sc, r.size * sc)
		var near_door := false
		for lane in lanes:
			if lane.intersects(rr):
				near_door = true
		if near_door:
			continue
		for x in range(floori((rr.position.x) / TILE + 0.5), floori(rr.end.x / TILE + 0.5) + 1):
			for z in range(floori((rr.position.y) / TILE + 0.5), floori(rr.end.y / TILE + 0.5) + 1):
				var t := Vector3i(x, deck, z)
				if not _solids.has(t):
					_solids[t] = []
				_solids[t].append(rr)


## Pushes a body at local out of machinery (radius BODY_R).
func push_out(local: Vector3) -> Vector3:
	var list: Array = _solids.get(tile_of(local), [])
	var p := Vector2(local.x, local.z)
	for _pass in 2:
		for r: Rect2 in list:
			var g := r.grow(BODY_R)
			if not g.has_point(p):
				continue
			var opts := [Vector2(g.position.x - 0.001, p.y), Vector2(g.end.x + 0.001, p.y), Vector2(p.x, g.position.y - 0.001), Vector2(p.x, g.end.y + 0.001)]
			var best: Vector2 = opts[0]
			for o: Vector2 in opts:
				if o.distance_to(p) < best.distance_to(p):
					best = o
			p = best
	return Vector3(p.x, local.y, p.y)


## Reactor racks: one slot per battery it can hold (ready / charging / empty);
## system sockets: lit segments = shots in its battery, amber pulse when the
## viewer carries a battery it would take. Only crew of this ship see the
## "wants" pulse; sounds: cell_ready when a battery finishes charging.
func _update_energy_art(mach: Dictionary, i: int, _now: float) -> void:
	if mach.has("rack"):
		var n := int(Supply.REACTOR_STORE)
		var have: float = ship.reactor_store if ship.hp[i] > 0.0 else 0.0
		var states := []
		for k in n:
			states.append(1.0 if have >= k + 1 else (clampf(have - k, 0.0, 0.99) if have > k else -1.0))
		Art.rack_set(mach.rack, states)
		var full := int(have)
		if full > int(mach.get("last_full", full)):
			Sfx.play("cell_ready", (mach.rack as Node3D).global_position)
		mach["last_full"] = full
		# A soft charging hum while a battery is being made.
		var charging: bool = ship.hp[i] > 0.0 and have < n - 0.01 and detail >= 2
		var hum: Node = mach.get("hum", null)
		if charging and (hum == null or not is_instance_valid(hum)):
			mach["hum"] = Sfx.loop("charge_loop", mach.rack, -6.0)
		elif not charging and hum != null and is_instance_valid(hum):
			hum.queue_free()
			mach["hum"] = null
	elif mach.has("socket") and i < ship.store.size():
		var me: Dictionary = _crew().get(multiplayer.get_unique_id(), {})
		var wants := false
		if me.get("carry", 0) > 0 and me.get("walk", 0) == ship.ship_id and me.get("team", -1) == ship.team:
			wants = ship.cell_sink_wants(i) if ship.has_method("cell_sink_wants") else false
		var seg: int = mach.segments
		var filled: int = floori(ship.store[i] + 0.01) if Supply.kind(ship.types[i]) == "energy" else (1 if ship.pod_ready(i) else 0)
		Art.socket_set(mach.socket, filled if ship.hp[i] > 0.0 else 0, seg, wants)


## Low-air look in steps: 0 at >= 70 %, 1 below 15 %.
const AIR_STEPS := [70.0, 50.0, 30.0, 15.0]
const AIR_PULSE := 30.0
# QA r11 (vision): an airless room was murky (lamp -85 %, floor -80 %,
# plus the screen grey). Dim it a clear step, keep it readable; the
# stripes, chip and breathing say NO AIR.
const AIR_LAMP_DIM := 0.55
## The floor's own darkening, one for each step of air_dark. Below half of its
## air a room must be a fifth darker than a healthy one, any room (vision,
## 29 Dec); the last steps have their stripes and stay readable.
const AIR_FLOOR_DIM := [0.0, 0.18, 0.46, 0.52, 0.55]
static func air_floor(dk: float) -> float:
	return AIR_FLOOR_DIM[roundi(dk * AIR_STEPS.size())]


static func air_dark(a: float) -> float:
	var k := 0
	for v: float in AIR_STEPS:
		if a < v:
			k += 1
	return k / float(AIR_STEPS.size())


const AIR_PLANE_Y := 0.1
const AIR_HATCH_LOW := 0.3
const AIR_HATCH_OUT := 0.55


## Diagonal stripes over one tile's floor (art may redraw air_hatch.png).
func _air_hatch(t: Vector3i) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(TILE, TILE) * 0.98
	m.mesh = pm
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://assets/shaders/air_hatch.gdshader")
	mat.render_priority = 1
	m.material_override = mat
	# Above the room's floor plating rims (cockpit plates stood over it).
	m.position = tile_center(t) - Vector3(0, BODY_Y - AIR_PLANE_Y, 0)
	_deck(t.y).add_child(m)
	return m


## Lowest air (%) over a part's tiles, for the ship bar's row word (HUD):
## < AIR_PULSE (30) = LOW AIR, < 5 = NO AIR, same words as the room chip.
static func room_air(s: Node, part: int) -> float:
	var lo := 100.0
	for c: Vector3i in s.cells_of(part):
		lo = minf(lo, float(s.air.get(c, 100.0)))
	return lo


static func air_word(a: float) -> String:
	if a >= AIR_PULSE:
		return ""
	return "NO AIR" if a < 5.0 else "LOW AIR"


## Floor badge for a room's air: "" (fine), two, one, or a struck bubble.
static func air_badge(a: float) -> String:
	if a >= AIR_PULSE:
		return ""   # above 30 % darkening alone says it (bubbles everywhere cluttered pale floors)
	if a >= 15.0:
		return "icon_o2_2"
	return "icon_o2_1" if a >= 5.0 else "icon_o2_0"


## The arena that owns this ship (ships hang under its "Ships" node).
func _arena() -> Node:
	var n := ship.get_parent()
	while n != null and not ("crew" in n):
		n = n.get_parent()
	return n


func _crew() -> Dictionary:
	var arena := _arena()
	return arena.crew if arena and "crew" in arena else {}


func _set_status(label: Label3D, status: String) -> void:
	var base: String = label.get_meta("base", label.text)
	label.set_meta("base", base)
	label.text = base if status == "" else base + "\n" + status


# --- Fire and breach effects --------------------------------------------------------

# --- Fire can jump here (lift 1, vision 18 Dec) ---------------------------------
# Hazards.step lets a fire jump through any open edge to a tile not burning.
# Where that edge is a built door, a slow pale-warm creep runs along the floor
# from the burning tile through the doorway: a dark ragged soot tongue with a
# pale-warm moving lip (r2: the fire's front, not an abstract arrow). Shut the
# door and it is gone the same frame (closed doors hold fire back). Not
# fire-coloured, no flame, no flicker. Only doors: a fire spreading inside its
# own room has no door to shut.
const FIRE_CREEP := preload("res://assets/shaders/fire_creep.gdshader")
const CREEP_Y := 0.1          # over the floor plates and the door strip
const CREEP_LEN := 2.4        # m along the spread: from inside the fire room to past the door
const CREEP_W := 1.4          # m across (the doorway is 1.3; the ragged sides stay inside)
var _creep := {}              # "t>n" -> MeshInstance3D
var _creep_mat: ShaderMaterial = null


## [fire tile, neighbour tile] pairs where the real spread rule can carry fire
## through a built, open door. Static so tests and HUD can ask too.
static func fire_jumps(s: Node) -> Array:
	var out := []
	for t: Vector3i in s.fires.keys():
		for d: Vector3i in FLAT:
			var n := t + d
			if s.fires.has(n) or not s.door_set.has(door_key(t, n)):
				continue
			if edge_open(s, t, n):
				out.append([t, n])
	return out


func _update_spread_warn(clock: float) -> void:
	if _creep_mat != null:
		_creep_mat.set_shader_parameter("phase", clock)
	var want := {}
	for pr in fire_jumps(ship):
		want["%s>%s" % [pr[0], pr[1]]] = pr
	for key in _creep.keys():
		if not want.has(key):
			(_creep[key] as Node).queue_free()
			_creep.erase(key)
	for key in want:
		if _creep.has(key):
			continue
		if _creep_mat == null:
			_creep_mat = ShaderMaterial.new()
			_creep_mat.shader = FIRE_CREEP
		var t: Vector3i = want[key][0]
		var n: Vector3i = want[key][1]
		var dir := Vector3(n - t)
		var mi := MeshInstance3D.new()
		mi.name = "FireCreep"
		var q := PlaneMesh.new()
		q.size = Vector2(CREEP_W, CREEP_LEN)   # local X across, local Z along
		mi.mesh = q
		mi.material_override = _creep_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mid := door_mid(door_key(t, n))
		mi.position = mid + dir * 0.15 + Vector3(0, CREEP_Y, 0)
		# PlaneMesh UV.y grows toward local +Z: local +Z along the spread, so
		# UV.y = 0 on the fire side.
		mi.basis = Basis.looking_at(-dir, Vector3.UP)
		mi.visible = detail >= 2
		_deck(t.y).add_child(mi)
		_creep[key] = mi



## Blown off with a break of its own just now: what is gone does not wind down
## (vision, 28 Dec). A section that drifts away has no other sound and keeps it.
func _blown_off(i: int) -> bool:
	var h: Array = ship.get_meta("heard_break", [-1, 0.0])
	return ship.part_gone(i) and h[0] == i and Defs.game_time() - float(h[1]) < 0.5


## On foot a fire and a hole are heard from their side, not only nearer or farther.
func _from_its_side(name: String, fx: Node3D) -> void:
	var p := Sfx.loop(name, fx)
	if p:
		p.set_meta("db", p.volume_db)
		fx.set_meta("snd", p)


func _side_loops() -> void:
	var walks: bool = _crew().get(multiplayer.get_unique_id(), {}).get("walk", 0) == ship.ship_id
	for fx: Node3D in _fire_fx.values() + _breach_fx.values():
		if fx.has_meta("snd"):
			var p: AudioStreamPlayer3D = fx.get_meta("snd")
			p.panning_strength = Sfx.LEAN if walks else 1.0
			p.volume_db = float(p.get_meta("db")) + (LEAN_TAKES if walks else 0.0)

const LEAN_TAKES := 0.7   # dB the leaning takes from the level


func _update_hazard_fx(now: float) -> void:
	for t in _fire_fx.keys():
		if not ship.fires.has(t):
			_fire_fx[t].queue_free()
			_fire_fx.erase(t)
	for t in ship.fires:
		if not _fire_fx.has(t):
			_fire_fx[t] = _make_fire(t)
			_from_its_side("fire_loop", _fire_fx[t])
			_fire_fx[t].visible = detail >= 2
		var f: Node3D = _fire_fx[t]
		var k: float = ship.fires[t]
		f.scale = Vector3.ONE * (0.5 + 0.5 * k)
		var light: OmniLight3D = f.get_node("Light")
		light.light_energy = (1.5 + 0.8 * sin(now * 13.0 + t.x) + 0.5 * sin(now * 7.0 + t.z)) * k
	_side_loops()
	_update_spread_warn(_clock)
	# Destroyed corridors (pathways are targets): the deck is torn open onto
	# space until the cell is repaired above 0 hp.
	var cut := {}
	for t in severed_tiles(ship):
		cut[t] = true
		if not _sever_fx.has(t) and _tile_nodes.has(t):
			_sever_fx[t] = _make_sever(t)
			_sync_breach_floor(t)
	for t in _sever_fx.keys():
		if not cut.has(t):
			_sever_fx[t].queue_free()
			_sever_fx.erase(t)
			_sync_breach_floor(t)
	for t in _breach_fx.keys():
		if not ship.breaches.has(t):
			_breach_fx[t].queue_free()
			_breach_fx.erase(t)
			_sync_breach_floor(t)
	for t in ship.breaches:
		if not _breach_fx.has(t):
			_breach_fx[t] = _make_breach(t)
			_from_its_side("breach_loop", _breach_fx[t])
			_breach_fx[t].visible = detail >= 2
			_sync_breach_floor(t)
		for c in _breach_fx[t].get_children():
			if c.has_node("Label"):
				(c.get_node("Label") as Label3D).text = "HULL BREACH  %d %%" % roundi(ship.breaches[t] * 100)


## A breached tile shows the holed floor in place of its plain one.
func _sync_breach_floor(t: Vector3i) -> void:
	if not _tile_nodes.has(t) or not _tile_nodes[t].has("floor_mi"):
		return
	var fx: Node3D = _breach_fx.get(t)
	var holed := fx != null and is_instance_valid(fx) and fx.visible and not fx.is_queued_for_deletion()
	var gone := _sever_fx.has(t)
	(_tile_nodes[t].floor_mi as Node3D).visible = not holed and not gone
	if _tile_nodes[t].get("stripe") != null:
		(_tile_nodes[t].stripe as Node3D).visible = not holed and not gone
	if _tile_nodes[t].get("light") != null:
		(_tile_nodes[t].light as OmniLight3D).visible = not gone
	if gone and holed:
		fx.visible = false   # the whole tile is open now; no breach hole on top


static var _pool_m: Mesh
static func _pool_mesh() -> Mesh:
	if _pool_m == null:
		var q := QuadMesh.new()
		q.size = Vector2(TILE * 1.1, TILE * 1.1)
		q.orientation = PlaneMesh.FACE_Y
		_pool_m = q
	return _pool_m


static var _pool_mats: Dictionary = {}
static var _pool_tex: Texture2D
static func _pool_mat(col: Color) -> Material:
	var key := col.to_html()
	if _pool_mats.has(key):
		return _pool_mats[key]
	if _pool_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))   # before the point between them
		g.add_point(0.55, Color(1, 1, 1, 0.55))
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill = GradientTexture2D.FILL_RADIAL
		gt.fill_from = Vector2(0.5, 0.5)
		gt.fill_to = Vector2(1.0, 0.5)
		gt.width = 64
		gt.height = 64
		_pool_tex = gt
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = _pool_tex
	m.albedo_color = Color(col.r, col.g, col.b, 0.09)
	m.disable_receive_shadows = true
	_pool_mats[key] = m
	return m


func _make_fire(t: Vector3i) -> Node3D:
	var root := Node3D.new()
	root.position = tile_center(t) - Vector3(0, BODY_Y, 0)
	# The art thread's looping volumetric flames, plus smoke under the ceiling
	# (both expect the middle of the cell, not the floor).
	var flames := ArtFx.room_fire(TILE, 1.0)
	flames.position.y = TILE / 2.0
	root.add_child(flames)
	var smoke := ArtFx.room_smoke(TILE, 0.6)
	smoke.position.y = TILE / 2.0
	root.add_child(smoke)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = Color(1.0, 0.5, 0.15)
	light.omni_range = TILE * 1.8
	light.position = Vector3(0, 1.2, 0)
	root.add_child(light)
	root.add_child(_badge("icon_flame", RoomArt.FIRE_COL, "FIRE", t))
	_deck(t.y).add_child(root)
	return root


func _make_breach(t: Vector3i) -> Node3D:
	var root := Node3D.new()
	root.position = tile_center(t) - Vector3(0, BODY_Y, 0) + Vector3(TILE * 0.08, 0, TILE * 0.05)
	# Torn hole in the deck (art): this tile's floor swaps for a holed one
	# with a shaft into black space; air streaks pull into it.
	var hole := Vector2(TILE * 0.08, TILE * 0.05)
	var seed := absi(t.x * 31 + t.z * 17 + t.y * 7)
	var holed := MeshInstance3D.new()
	holed.name = "HoledFloor"
	holed.mesh = InteriorSkin.floor_holed(TILE, hole, 0.66, seed)
	holed.material_override = (_tile_nodes[t].floor as Material) if _tile_nodes.has(t) else null
	holed.position = Vector3(-hole.x, 0, -hole.y)
	root.add_child(holed)
	var void_mi := InteriorSkin.breach_void(0.66, seed)
	void_mi.position.y = -0.37
	root.add_child(void_mi)
	root.add_child(ArtFx.air_streaks(TILE))
	root.visibility_changed.connect(_sync_breach_floor.bind(t))
	var b := _badge("icon_crack", RoomArt.BREACH_COL, "HULL BREACH", t)
	root.add_child(b)
	_deck(t.y).add_child(root)
	return root


const SPACE_WINDOW := preload("res://assets/shaders/space_window.gdshader")
static var _space_mat: ShaderMaterial


## A destroyed corridor cell: the deck is torn away down to a ragged lip
## at the tile's edges, a dark shaft of torn plating, and open space with
## stars below. Repair (hp above 0) swaps the plain floor back.
func _make_sever(t: Vector3i) -> Node3D:
	var root := Node3D.new()
	root.name = "Severed"
	root.position = tile_center(t) - Vector3(0, BODY_Y, 0)
	var seed := absi(t.x * 31 + t.z * 17 + t.y * 7) + 5
	var lip := MeshInstance3D.new()
	lip.mesh = InteriorSkin.floor_holed(TILE, Vector2.ZERO, TILE * 0.4, seed)
	var scorch := StandardMaterial3D.new()
	scorch.vertex_color_use_as_albedo = true
	scorch.albedo_color = Color(0.3, 0.29, 0.28)
	scorch.roughness = 0.8
	scorch.metallic = 0.3
	scorch.emission_enabled = true
	scorch.emission = Color(1.0, 0.35, 0.08)
	scorch.emission_energy_multiplier = 0.04   # the torn edge still warm
	lip.material_override = scorch
	root.add_child(lip)
	if _space_mat == null:
		_space_mat = ShaderMaterial.new()
		_space_mat.shader = SPACE_WINDOW
	# Space under the hole: a box open at the top, so stars show at any
	# angle the crew camera looks in from.
	var sp := MeshInstance3D.new()
	var bx := BoxMesh.new()
	bx.size = Vector3(TILE * 0.98, 1.6, TILE * 0.98)
	bx.flip_faces = true
	sp.mesh = bx
	sp.material_override = _space_mat
	sp.position.y = -0.4 - 0.8
	root.add_child(sp)
	_deck(t.y).add_child(root)
	return root


## A trouble badge floating over the room: the FTL-style icon + one word.
## Shape first (flame / crack), colour second.
## Trouble badges fade out near the camera (close crew camera: a flame ring
## right in front of the lens covered a quarter of the screen; the walk HUD
## chips already say "1 FIRE").
var _badges: Array = []


## The main window's current camera, looked up once per frame for all ships
## (a whole-tree search with a debug print ran here per seated figure, per
## frame: HUD audit 18 Dec).
static var _rc_frame := -1
static var _rc: Camera3D = null
func _root_cam() -> Camera3D:
	var f := Engine.get_process_frames()
	if f != _rc_frame or not is_instance_valid(_rc):
		_rc_frame = f
		_rc = get_viewport().get_camera_3d() if is_inside_tree() else null
		if is_inside_tree() and get_tree().root.get_camera_3d() != null:   # asked, not searched for: the search took a third of a frame on foot in a base (QA, 29 Dec)
			_rc = get_tree().root.get_camera_3d()
	return _rc


# --- Rooms keep the fight (lift 1) ------------------------------------------------
# A hurt room carries scars: a soot splat on the floor with scattered chips,
# and where the tile has a plain wall, a sprung panel.
# Count follows the damage (SCARS_MAX at broken), so a repair clears them:
# what you see is what's still wrong. Never fire (no orange, no glow, no
# flicker), never breach (no blue, no hole), never broken (no wrench, no
# sparks): dark, matte, still. A fresh scar puffs grey dust once.
const SCARS_MAX := 2
const SCAR_INK := Color(0.16, 0.13, 0.11)   # burnt brown-grey, not a hole's black
const SCAR_PANEL := Color(0.7, 0.7, 0.71)   # bare bent metal: lighter than floor and walls
static var _scar_tex: ImageTexture = null
var _scars := {}        # part -> Array[Node3D]
var _scar_chip_mat: StandardMaterial3D = null
var _scar_panel_mat: StandardMaterial3D = null
var _scar_dust_mat: StandardMaterial3D = null
var _scar_geo_mat: StandardMaterial3D = null


static func scar_count(frac: float) -> int:
	if frac >= REPAIRED_FRAC:
		return 0
	return clampi(ceili((1.0 - frac) * SCARS_MAX), 1, SCARS_MAX)


static func _scar_texture() -> ImageTexture:
	if _scar_tex != null:
		return _scar_tex
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7311
	# Irregular splat: a few overlapping lobes, ragged edge, darker core.
	var lobes := []
	for k in 6:
		var ang := rng.randf() * TAU
		var r := rng.randf_range(0.2, 0.5)
		lobes.append([Vector2(cos(ang), sin(ang)) * r, rng.randf_range(0.25, 0.42)])
	for y in n:
		for x in n:
			var p := Vector2(x, y) / float(n - 1) * 2.0 - Vector2.ONE
			var v := maxf(0.0, 1.0 - p.length() / 0.7)
			for l in lobes:
				v = maxf(v, 1.0 - (p - (l[0] as Vector2)).length() / float(l[1]))
			var grain := 0.75 + 0.25 * sin(x * 1.7 + y * 2.3) * sin(x * 0.9 - y * 1.3)
			var a := clampf(smoothstep(0.0, 0.5, v) * grain, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_scar_tex = ImageTexture.create_from_image(img)
	return _scar_tex


static var _burst_tex: ImageTexture = null
static var _no_scars := "--no-scars" in OS.get_cmdline_user_args()

## Impact scorch (scars r2, vision): a small near-black core, short ragged
## rays outward (a burst, not a round shadow), burnt brown-grey between
## the rays. Colour is in the texture; the sprite stays white-modulated.
static func _burst_texture() -> ImageTexture:
	if _burst_tex != null:
		return _burst_tex
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4421
	var rays := []
	for k in 11:
		rays.append([rng.randf() * TAU, rng.randf_range(0.5, 1.0), rng.randf_range(0.07, 0.16)])
	for y in n:
		for x in n:
			var p := Vector2(x, y) / float(n - 1) * 2.0 - Vector2.ONE
			var r := p.length()
			var th := atan2(p.y, p.x)
			# Ray reach at this angle: the strongest ray near it.
			var reach := 0.34 + 0.06 * sin(th * 7.0 + 1.3) + 0.04 * sin(th * 13.0)
			for ry in rays:
				var dth := absf(wrapf(th - float(ry[0]), -PI, PI))
				var w: float = ry[2]
				reach = maxf(reach, float(ry[1]) * (1.0 - smoothstep(0.0, w, dth)))
			var body := 1.0 - smoothstep(reach * 0.75, reach, r)
			var core := 1.0 - smoothstep(0.08, 0.14, r)
			var grain := 0.8 + 0.2 * sin(x * 2.1 + y * 1.4) * sin(x * 0.7 - y * 2.6)
			var col := Color(0.24, 0.2, 0.16).lerp(Color(0.13, 0.1, 0.08), maxf(core, 0.35 * (1.0 - r / maxf(reach, 0.01))))
			# a pale scraped rim round the core: bare metal where it blew out
			var rim := smoothstep(0.12, 0.15, r) * (1.0 - smoothstep(0.17, 0.22, r))
			col = col.lerp(Color(0.62, 0.6, 0.57), rim * 0.7)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, clampf(maxf(body * 0.9 * grain, core), 0.0, 1.0)))
	_burst_tex = ImageTexture.create_from_image(img)
	return _burst_tex


func _update_scars(i: int, frac: float) -> void:
	# Graphics Low: broken rooms only, one scar each.
	var want := scar_count(frac) if (detail >= 2 and not _fake_light) or frac <= 0.0 else 0
	if ship.cells_of(i).size() == 1:
		want = mini(want, 1)   # one-cell rooms: one small scar at most (vision)
	if detail < 2 or _fake_light:
		want = mini(want, 1)
	if _no_scars:
		want = 0   # dev: cost compare
	var have: Array = _scars.get(i, [])
	if have.size() == want:
		_fade_scars_under_hud(have)
		return
	while have.size() > want:
		var nd: Node3D = have.pop_back()
		if is_instance_valid(nd):
			nd.queue_free()
	while have.size() < want:
		var sc := _make_scar(i, have.size(), _clock > 1.0)
		if sc == null:
			break
		have.append(sc)
	_scars[i] = have


## A scar under a prompt row or panel drops to a quarter, like the floor
## marks (vision: never under a prompt row).
func _fade_scars_under_hud(list: Array) -> void:
	if list.is_empty() or Engine.get_process_frames() % 4 != 0:
		return
	var cam := _root_cam()
	if cam == null:
		return
	for r in list:
		if not (r is Node3D and is_instance_valid(r) and r.has_meta("soot")):
			continue
		var sp: Sprite3D = r.get_meta("soot")
		var c := sp.global_position
		var a := 0.95
		if not cam.is_position_behind(c):
			var p0 := cam.unproject_position(c)
			var rad := maxf(10.0, p0.distance_to(cam.unproject_position(c + cam.global_basis.x * sp.pixel_size * 64.0)))
			if Clarity.under_hud(Rect2(p0 - Vector2(rad, rad), Vector2(rad, rad) * 2.0)):
				a = 0.95 * MARK_UNDER_HUD
		sp.modulate.a = a


## Scar materials, made once (and drawn at load by _warm_state_shaders).
func _scar_mats() -> Array:
	if _scar_chip_mat == null:
		_scar_chip_mat = StandardMaterial3D.new()
		_scar_chip_mat.albedo_color = SCAR_INK.lightened(0.08)
		_scar_chip_mat.roughness = 0.95
		_scar_panel_mat = StandardMaterial3D.new()
		_scar_panel_mat.albedo_color = SCAR_PANEL
		_scar_panel_mat.roughness = 0.6
		_scar_panel_mat.metallic = 0.4
		_scar_geo_mat = StandardMaterial3D.new()
		_scar_geo_mat.vertex_color_use_as_albedo = true
		_scar_geo_mat.roughness = 0.7
		_scar_geo_mat.metallic = 0.3
		_scar_dust_mat = StandardMaterial3D.new()
		_scar_dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_scar_dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_scar_dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_scar_dust_mat.billboard_keep_scale = true
		_scar_dust_mat.vertex_color_use_as_albedo = true
		_scar_dust_mat.albedo_texture = _scar_texture()
	return [_scar_chip_mat, _scar_panel_mat, _scar_dust_mat, _scar_geo_mat]


## A box of SIZE at XFORM into ST, one colour (scar geometry, one mesh).
static func _box_into(st: SurfaceTool, size: Vector3, xform: Transform3D, col: Color) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	var arr := bm.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for j in idx:
		st.set_color(col)
		st.set_normal((xform.basis * nrm[j]).normalized())
		st.add_vertex(xform * v[j])


## World points scars keep off, with radii: floor symbols' centres, seats,
## machines and doorways of this room's tiles.
func _scar_keepout(i: int) -> Array:
	var out := []
	var m = _machines[i] if i < _machines.size() else null
	if m != null:
		var icon: Dictionary = m.icon
		for key in ["mark", "mark2"]:
			var mk = icon.get(key)
			if mk is Node3D and is_instance_valid(mk) and mk.is_inside_tree():
				out.append([(mk as Node3D).global_position, TILE * 0.45])
		if m.sitter is Node3D and is_instance_valid(m.sitter) and (m.sitter as Node3D).is_inside_tree():
			out.append([(m.sitter as Node3D).global_position, TILE * 0.45])
		var node = m.node
		if node is Node3D and is_instance_valid(node) and (node as Node3D).is_inside_tree():
			out.append([(node as Node3D).global_position, TILE * 0.35])
	var mine := {}
	for c: Vector3i in ship.cells_of(i):
		mine[c] = true
	for kd: Vector4i in door_edges(ship):
		var dt: Array = door_tiles(kd)
		if mine.has(dt[0]) or (dt.size() > 1 and mine.has(dt[1])):
			out.append([_deck(kd.y).transform * door_mid(kd), TILE * 0.45])
	return out


func _make_scar(i: int, k: int, fresh: bool) -> Node3D:
	var cells: Array = ship.cells_of(i)
	if cells.is_empty():
		return null
	var h := absi(hash([ship.types[i], i, k]))
	# Roll-out rules (vision): never on a floor symbol's centre, a seat, a
	# ladder or a door tile, nor on a machine; one-cell rooms one small scar.
	var keep := _scar_keepout(i)
	var t := Vector3i.ZERO
	var ang := 0.0
	var spot := Vector3.ZERO
	var found := false
	for attempt in 16:
		var tt: Vector3i = cells[(h + attempt + k) % cells.size()]
		if not walkable(ship, tt) or has_ladder(ship, tt, 1) or has_ladder(ship, tt, -1):
			continue
		var aa := float(h % 628) / 100.0 + PI * 0.8 * float(k) + 1.1 * float(attempt)
		var sp := tile_center(tt) - Vector3(0, BODY_Y, 0) + Vector3(cos(aa), 0, sin(aa)) * TILE * 0.28
		var w := _deck(tt.y).transform * sp
		var clear := true
		for kp in keep:
			if w.distance_to(kp[0]) < float(kp[1]):
				clear = false
				break
		for other in _scars.get(i, []):
			if other is Node3D and is_instance_valid(other) and other.has_meta("w") and w.distance_to(other.get_meta("w")) < TILE * 0.7:
				clear = false
		if clear:
			t = tt
			ang = aa
			spot = sp
			found = true
			break
	if not found:
		var none := Node3D.new()   # counted, so the search is not retried every frame
		none.name = "ScarNone"
		add_child(none)
		return none
	_scar_mats()
	var root := Node3D.new()
	root.name = "Scar"
	root.set_meta("w", _deck(t.y).transform * spot)
	var c := tile_center(t) - Vector3(0, BODY_Y, 0)
	var off := spot - c
	var one_cell := cells.size() == 1
	var big := (0.75 if one_cell else 1.0) + 0.3 * float(k)   # the second scar of a broken room is worse
	var soot := RoomArt._flat_sprite(_burst_texture(), TILE * (0.6 + 0.06 * float(h % 3)) * big)
	soot.modulate = Color(1, 1, 1, 0.95)
	soot.position = spot + Vector3(0, 0.035, 0)
	soot.rotation.y = ang
	soot.render_priority = 0
	root.add_child(soot)
	root.set_meta("soot", soot)
	# One mesh per scar (draw cost): chips, buckled petals, the wall gap and
	# the hanging panel, coloured per vertex.
	var geo := SurfaceTool.new()
	geo.begin(Mesh.PRIMITIVE_TRIANGLES)
	var chip_col := SCAR_INK.lightened(0.08)
	# Chips: small dark plates thrown round the core.
	for q in 4 + 2 * k:
		var a2 := ang + q * 1.7
		var p := spot + Vector3(cos(a2), 0, sin(a2)) * (0.5 + 0.1 * q) * big + Vector3(0, 0.03, 0)
		_box_into(geo, Vector3(0.09 + 0.03 * (q % 2), 0.025, 0.06), Transform3D(Basis(Vector3.UP, a2 * 2.3), p), chip_col)
	# Buckled floor plate edges round the core: pale petals bent up and
	# outward, catching the room light (r2: an impact, not a stain).
	var petals := 4 + k
	for q in petals:
		var a3 := ang + q * TAU / float(petals) + 0.3 * sin(float(h % 97) + q)
		var out := Vector3(cos(a3), 0, sin(a3))
		# long side across the radius, lifted on its outer edge
		var basis := Basis(Vector3.UP, -a3 + PI / 2.0) * Basis(Vector3.RIGHT, -0.5 - 0.15 * float(q % 2))
		_box_into(geo, Vector3(0.26 * big, 0.022, 0.12 * big), Transform3D(basis, spot + out * 0.2 * big + Vector3(0, 0.07, 0)), SCAR_PANEL)
	# Wall: the nearest side of this tile with a plain wall (not a door,
	# not the same room): a sprung panel (soot on the dark walls did not read).
	var best := Vector3i.ZERO
	var best_d := -2.0
	for d: Vector3i in FLAT:
		var nb: Vector3i = t + d
		if cells.has(nb) or edge_open(ship, t, nb) or door_edges(ship).has(door_key(t, nb)):
			continue
		# Prefer a wall the play camera faces (far walls show, near ones are cut).
		var dd := Vector3(d.x, 0, d.z).dot(off.normalized()) * 0.3
		var cam := _root_cam()
		if cam:
			dd += (global_basis * Vector3(d.x, 0, d.z)).normalized().dot(-cam.global_basis.z)
		if dd > best_d:
			best_d = dd
			best = d
	if best != Vector3i.ZERO and (not one_cell or best_d > 0.3):
		var n := Vector3(best.x, 0, best.z)
		var along := Vector3(absf(n.z), 0, absf(n.x)) * (1.0 if h % 2 == 0 else -1.0)
		var wall_at := c + n * (TILE / 2.0 - 0.06 - WALL_HALF_T - 0.01) + along * TILE * 0.18
		var yaw := atan2(-n.x, -n.z)
		# The opening it fell from: a dark gap flush on the wall.
		_box_into(geo, Vector3(0.5, 0.36, 0.01), Transform3D(Basis(Vector3.UP, yaw), wall_at - n * 0.005 + Vector3(0, 0.78, 0)), Color(0.03, 0.03, 0.035))
		# The panel hangs from its top corner: one corner dropped, swung out.
		var side := 1.0 if h % 2 == 0 else -1.0
		var hinge := wall_at - n * 0.03 + Vector3(0, 0.96, 0) + along * side * 0.25
		var pbasis := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, side * 0.75) * Basis(Vector3.RIGHT, -0.25)
		_box_into(geo, Vector3(0.5, 0.36, 0.03), Transform3D(pbasis, hinge + pbasis * Vector3(-side * 0.25, -0.18, 0)), SCAR_PANEL)
	var bits := MeshInstance3D.new()
	bits.mesh = geo.commit()
	bits.material_override = _scar_geo_mat
	bits.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(bits)
	if fresh and detail >= 2:
		var dust := CPUParticles3D.new()
		dust.one_shot = true
		dust.emitting = true
		dust.amount = 14
		dust.lifetime = 1.6
		dust.explosiveness = 0.9
		dust.direction = Vector3.UP
		dust.spread = 60.0
		dust.initial_velocity_min = 0.4
		dust.initial_velocity_max = 1.1
		dust.gravity = Vector3(0, -0.4, 0)
		dust.scale_amount_min = 0.12
		dust.scale_amount_max = 0.22
		var qm := QuadMesh.new()
		qm.size = Vector2(1, 1)
		qm.material = _scar_dust_mat
		dust.mesh = qm
		var gr := Gradient.new()
		gr.set_color(0, Color(0.55, 0.55, 0.56, 0.55))
		gr.set_color(1, Color(0.55, 0.55, 0.56, 0.0))
		dust.color_ramp = gr
		dust.position = spot + Vector3(0, 0.2, 0)
		root.add_child(dust)
		get_tree().create_timer(2.5).timeout.connect(func(): if is_instance_valid(dust): dust.queue_free())
	_deck(t.y).add_child(root)
	return root


## Big floor marks under a HUD block (prompt rows, panels) drop to a
## quarter (QA r11 + HUD thread: a half-cut wrench beside a plate reads
## worse than a faint one). Runs after set_icon_state, which resets colour.
const MARK_UNDER_HUD := 0.25
func _fade_marks_under_hud(icon: Dictionary) -> void:
	var cam := _root_cam()
	if cam == null:
		return
	for key in ["mark", "mark2"]:
		var mk = icon.get(key)
		if not (mk is Sprite3D and is_instance_valid(mk) and (mk as Sprite3D).is_visible_in_tree()):
			continue
		var sp := mk as Sprite3D
		var c := sp.global_position
		if cam.is_position_behind(c):
			continue
		var half := sp.pixel_size * (sp.texture.get_width() if sp.texture else 128) * 0.5 * sp.global_basis.get_scale().x
		var p0 := cam.unproject_position(c)
		var r := maxf(8.0, p0.distance_to(cam.unproject_position(c + cam.global_basis.x * half)))
		var k := MARK_UNDER_HUD if Clarity.under_hud(Rect2(p0 - Vector2(r, r), Vector2(r, r) * 2.0)) else 1.0
		# The mark and its state sprite (a sibling, edges as its children:
		# modulate carries down) get their colour reset every frame by
		# set_icon_state, so a plain multiply does not build up.
		sp.modulate.a *= k
		var st = sp.get_meta("state_node") if sp.has_meta("state_node") else null
		if st is Sprite3D and is_instance_valid(st):
			(st as Sprite3D).modulate.a *= k


func _fade_badges() -> void:
	var cam := _root_cam()
	if cam == null:
		return
	for k in range(_badges.size() - 1, -1, -1):
		var sp = _badges[k]
		if not is_instance_valid(sp):
			_badges.remove_at(k)
			continue
		var d: float = (sp as Sprite3D).global_position.distance_to(cam.global_position)
		var a := clampf((d - 2.5) / 3.0, 0.12, 1.0)
		var col: Color = sp.get_meta("col")
		# In-world marks keep off the top lines and panels, like notices
		# and gauges (vision: a fire ring lay over the title and HEALTH).
		if not cam.is_position_behind(sp.global_position):
			var bp := cam.unproject_position(sp.global_position)
			if Clarity.under_hud(Rect2(bp - Vector2(26, 26), Vector2(52, 52))):
				a = 0.0
			# Over your own head (and your BURNING / air tag): you are on it,
			# the prompt and the tag already say it; the badge would cover you.
			var lab = sp.get_parent().get_node_or_null("Label")
			var lr := Rect2(bp - Vector2(40, 70), Vector2(80, 96))   # icon + its word above
			if Clarity.head_tag_on() and Clarity.head_rect.intersects(lr):
				a = 0.0
			if lab is Label3D:
				(lab as Label3D).visible = a > 0.0
		(sp as Sprite3D).modulate = Color(col, a)


func _badge(icon: String, col: Color, word: String, t: Vector3i) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(0, 2.3, 0)
	var sp := Sprite3D.new()
	sp.texture = RoomArt.tex(icon)
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sp.pixel_size = 0.75 / 128.0
	sp.modulate = col
	sp.no_depth_test = true
	sp.render_priority = 3
	sp.shaded = false
	sp.set_meta("col", col)
	n.add_child(sp)
	_badges.append(sp)
	var label := Label3D.new()
	label.name = "Label"
	label.text = word
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 30
	label.pixel_size = 0.006
	label.outline_size = 10
	label.modulate = col
	label.no_depth_test = true
	label.render_priority = 3
	label.position = Vector3(0, 0.62, 0)
	n.add_child(label)
	_near_labels.append([label, [t], "badge"])
	return n


# --- Doors ------------------------------------------------------------------------------

## The biggest machine piece under node (by footprint): its top centre and
## the smaller side of its footprint, in the deck's space. {} if none.
func _top_of_biggest(node: Node3D) -> Dictionary:
	var best := {}
	var best_a := 0.0
	var todo := [[node, node.transform]]
	while not todo.is_empty():
		var it: Array = todo.pop_back()
		var n: Node3D = it[0]
		var xf: Transform3D = it[1]
		for c in n.get_children():
			if c is Node3D:
				todo.append([c, xf * (c as Node3D).transform])
		var mi := n as MeshInstance3D
		if mi and mi.mesh and not mi.get_meta("soft", false):
			var bb: AABB = xf * mi.mesh.get_aabb()
			var a := bb.size.x * bb.size.z
			if a > best_a and bb.size.y > 0.3:
				best_a = a
				best = {"pos": Vector3(bb.get_center().x, bb.end.y, bb.get_center().z), "size": minf(bb.size.x, bb.size.z) * 0.8}
	return best


# --- Windows (rooms-alive item 3; art owns the outside slot, WindowSlots) ----
## Rooms that may have a window: calm crew rooms only (never armour, guns,
## thrusters, shields, reactors; art + vision 18 Dec).
const WINDOW_ROOMS := ["helm", "bridge", "command", "control", "control_l", "medbay", "o2", "storage", "storage_l", "cargo", "extinguisher"]
## Parts that keep windows a cell away (mounts and nozzles on the hull).
const WINDOW_KEEP_OFF := ["thruster", "booster", "laser", "cannon", "rocket", "pd", "shield", "scanner", "deep_scanner", "hook", "tractor", "collector", "stunner", "halberd", "emitter", "teleporter", "spike", "reactor"]
## Slot centre above the cell centre, in cells (inside: 1.05 m above the
## floor, under the cut-down wall top WALL_H; art centres the outside slot).
const WINDOW_EYE := 0.025
const WINDOW_H := 0.35
const WINDOW_HULL_MAX := 3   # plain hull cells a window may look through
const WALL_HALF_T := 0.06    # InteriorSkin.wall thickness / 2
## At most one per room; side faces only. Index into HullSkin.DIRS.
const _WIN_DIRS := [0, 1, 4, 5]   # +x, -x, +z, -z (never top/bottom)

## [[cell, dir (HullSkin.DIRS index), powered, room_cell, part], ...] for
## this ship: cell/dir = the outer hull face (art's slot), room_cell = the
## room tile whose wall shows it inside. Pure; WindowSlots rebuilds when
## window_version(ship) changes.
static func window_faces(s: Node) -> Array:
	var occ := {}
	for i in s.cells.size():
		for c: Vector3i in s.cells_of(i):
			occ[c] = i
	var hatch_faces := {}
	for k: Vector4i in door_edges(s):
		if is_hatch(k):
			hatch_faces[[Vector3i(k.x, k.y, k.z), hatch_dir(k)]] = true
	var out := []
	var done := {}
	for i in s.types.size():
		if done.has(i) or not Defs.family(s.types[i]) in WINDOW_ROOMS and not s.types[i] in WINDOW_ROOMS:
			continue
		if s.hp[i] <= 0.0 and s.has_method("part_gone") and s.part_gone(i):
			continue
		var best: Array = []
		for di in _WIN_DIRS:
			var d: Vector3i = HullSkin.DIRS[di]
			for c: Vector3i in s.cells_of(i):
				# The face is the room's own outer face, or the outer face of
				# up to WINDOW_HULL_MAX plain hull cells in front of it (never armour).
				var f: Vector3i = c
				var steps := 0
				while occ.has(f + d) and steps < WINDOW_HULL_MAX and Defs.family(s.types[occ[f + d]]) == "hull":
					f += d
					steps += 1
				if occ.has(f + d):
					continue
				if hatch_faces.has([c, d]) or hatch_faces.has([f, d]):
					continue
				if HullSign.stands(s, f, d):
					continue   # the team's shape is there
				var clear := true
				var along := Vector3i(abs(d.z), 0, abs(d.x))
				for a in [-1, 0, 1]:
					for b in [0, 1]:
						var q: Vector3i = f + along * a + d * b
						if occ.has(q) and (Defs.family(s.types[occ[q]]) in WINDOW_KEEP_OFF or s.types[occ[q]] in WINDOW_KEEP_OFF or Defs.family(s.types[occ[q]]) == "armor"):
							clear = false
				if clear:
					best = [f, di, c]
					break
			if not best.is_empty():
				break
		if best.is_empty():
			continue
		done[i] = true
		var powered: bool = s.hp[i] > 0.0 and (s.is_online(i) if s.has_method("is_online") else true)
		out.append([best[0], best[1], powered, best[2], i])
	if Outpost.is_base(s):
		_more_windows(s, occ, hatch_faces, out)
	return out


## A base is a house, not a ship: every second free outer wall of its passages
## and stores has a window, so home looks lived in (art, 29 Dec).
static func _more_windows(s: Node, occ: Dictionary, hatch_faces: Dictionary, out: Array) -> void:
	var had := {}
	for w in out:
		had[[w[0], w[1]]] = true
		had[w[0]] = true
	for i in s.types.size():
		if not Defs.family(s.types[i]) in ["hull", "cargo", "medbay", "refinery", "yard"] or s.has_method("part_gone") and s.part_gone(i):
			continue
		for c: Vector3i in s.cells_of(i):
			for di in _WIN_DIRS:
				var d: Vector3i = HullSkin.DIRS[di]
				var along := Vector3i(absi(d.z), 0, absi(d.x))
				if occ.has(c + d) or posmod(c.x * along.x + c.z * along.z, 2) == 1 or hatch_faces.has([c, d]) or HullSign.stands(s, c, d):
					continue
				if had.has(c) or had.has([c + along, di]) or had.has([c - along, di]):
					continue
				var on: bool = s.is_online(i) if s.has_method("is_online") else true
				had[c] = true   # one to a cell: a room is no glass house
				out.append([c, di, on, c, i])


var _win_mat: ShaderMaterial = null
var _win_top: ShaderMaterial = null     # wall-top strip: lighter glass
var _win_light: ShaderMaterial = null   # floor patch from the window
var _win_t := 0.0
var _win_n := Vector3.ZERO              # dev --win-sun: first window's outward normal

## Inside half of each window: a pane in the room's outer wall at
## WINDOW_EYE, a glass strip in the wall top (what the play camera sees),
## both with a pale frame drawn in the shader (no lip boxes = 3 draws a
## window), and a patch of light on the floor on the real side of the star.
func _build_windows() -> void:
	var wf: Array = window_faces(ship)
	if wf.is_empty() or "--no-windows" in OS.get_cmdline_user_args():   # dev: cost compare
		return
	var sh: Shader = load("res://assets/shaders/window_view.gdshader")
	_win_mat = ShaderMaterial.new()
	_win_mat.shader = sh
	_win_mat.set_shader_parameter("frame_w", Vector2(0.025, 0.08))
	_win_top = ShaderMaterial.new()
	_win_top.shader = sh
	_win_top.set_shader_parameter("glass", 1.0)
	_win_top.set_shader_parameter("frame_w", Vector2(0.035, 0.22))
	_win_light = ShaderMaterial.new()
	_win_light.shader = load("res://assets/shaders/window_light.gdshader")
	for w in wf:
		var t: Vector3i = w[3]
		var d: Vector3i = HullSkin.DIRS[int(w[1])]
		var c := Vector3(t.x * TILE, floor_y(t.y), t.z * TILE)
		var n := Vector3(d.x, 0, d.z)
		if _win_n == Vector3.ZERO:
			_win_n = n
		var y := TILE / 2.0 + WINDOW_EYE * TILE
		var wall_in := n * (TILE / 2.0 - 0.06 - WALL_HALF_T - 0.012)   # just proud of the inner wall face
		var root := _deck(t.y)
		var face := atan2(-n.x, -n.z)   # QuadMesh faces +Z; turn it to face into the room (-n)
		var pane := MeshInstance3D.new()
		pane.name = "WindowPane"
		var q := QuadMesh.new()
		q.size = Vector2(1.1, WINDOW_H)
		pane.mesh = q
		pane.material_override = _win_mat
		pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pane.position = c + wall_in + n * 0.01 + Vector3(0, y, 0)
		pane.rotation.y = face
		pane.add_to_group("window_pane")
		root.add_child(pane)
		# From the play camera (high, behind) a wall pane is near edge-on,
		# so the window also cuts through the wall top: a strip of glass
		# in the dark cap, lighter than the cap, in a pale frame.
		var top := MeshInstance3D.new()
		top.name = "WindowPane"
		var tq := QuadMesh.new()
		tq.size = Vector2(1.2, 0.16)
		top.mesh = tq
		top.material_override = _win_top
		top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		top.position = c + n * (TILE / 2.0 - 0.06) + Vector3(0, WALL_H + 0.054, 0)
		# Lying flat, face up, long side along the wall.
		top.basis = Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP) if n.x == 0 else Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP)
		top.add_to_group("window_pane")
		root.add_child(top)
		# Floor light: local +Z into the room, origin at the wall face.
		var lp := MeshInstance3D.new()
		lp.name = "WindowLight"
		var pm := PlaneMesh.new()
		pm.size = Vector2(2.0 - 0.14, 1.85)
		pm.center_offset = Vector3(0, 0, 1.85 / 2.0)
		lp.mesh = pm
		lp.material_override = _win_light
		lp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lp.position = c + n * (TILE / 2.0 - 0.06 - WALL_HALF_T) + Vector3(0, 0.025, 0)
		lp.rotation.y = atan2(-n.x, -n.z)
		lp.add_to_group("window_light")
		root.add_child(lp)
	_update_windows(true)


## The star's side, twice a second: the galaxy's system star, else the
## scene's sun light (what lights the hull outside).
func _update_windows(force := false) -> void:
	if _win_mat == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if not force and now < _win_t:
		return
	_win_t = now + 0.5
	var arena := _arena()
	var g = arena.get("galaxy") if arena else null
	var dir := Vector3.ZERO
	if g != null and is_instance_valid(g) and g.has_method("ship_system"):
		var sd: Dictionary = g.system(g.ship_system(ship))
		if not str(sd.get("type", "")).is_empty():
			dir = (sd.get("offset", Vector3.ZERO) as Vector3) - ship.global_position
	if dir == Vector3.ZERO and is_inside_tree():
		for l in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
			if (l as DirectionalLight3D).visible:
				dir = (l as DirectionalLight3D).global_basis.z
				break
	if _win_dev_sun(dir) != Vector3.ZERO:
		dir = _win_dev_sun(dir)
	for m: ShaderMaterial in [_win_mat, _win_top, _win_light]:
		m.set_shader_parameter("sun_on", 1.0 if dir != Vector3.ZERO else 0.0)
		if dir != Vector3.ZERO:
			m.set_shader_parameter("sun_dir", dir.normalized())


## Dev (review stills): --win-sun=near|far turns the scene's sun light to
## the first window's side or away from it, so the hull outside and the
## window light agree. Returns the world direction to the sun, or ZERO.
func _win_dev_sun(_dir: Vector3) -> Vector3:
	var want := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--win-sun="):
			want = a.get_slice("=", 1)
	if want.is_empty() or _win_n == Vector3.ZERO or ship == null:
		return Vector3.ZERO
	var out: Vector3 = (ship.global_basis * _win_n).normalized()
	if want == "far":
		out = -out
	out = (out + Vector3(0, 0.6, 0)).normalized()
	for l in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		if (l as DirectionalLight3D).visible:
			(l as DirectionalLight3D).look_at_from_position(Vector3.ZERO, -out, Vector3.FORWARD if abs(out.y) > 0.99 else Vector3.UP)
			break
	return out


## Bumps when the window list or any window's power changes (art rebuilds
## its batched slot mesh on a change, not every frame).
static func window_version(s: Node) -> int:
	var key := str(window_faces(s).hash())
	if str(s.get_meta("win_key", "")) != key:
		s.set_meta("win_key", key)
		s.set_meta("win_ver", int(s.get_meta("win_ver", 0)) + 1)
	return int(s.get_meta("win_ver", 0))


# --- Hatches and venting you can read (lift 3) --------------------------------------
# The hatch itself tells its state (vision r1: no meter, no new symbol). The
# wall door is hard to see from the crew camera above, so a flat hatch PLATE
# lies just inside the striped strip and mirrors it by SHAPE, in grey too:
# CLOSED = a solid slab with a pale edge, strip calm; CYCLING (own crew through
# the airlock, HATCH_CYCLE s) = the slab slides aside and back while a pale
# bar sweeps the strip (floor shows under it, never space); OPEN TO SPACE = no
# slab, a dark cut-out with stars through it, and the room's air streams into
# the opening for the first VENT_RUSH s. A new breach pulls the room's air
# into the hole the same way, then stops. Streaks are pale and cold, thin and
# fast: never smoke or fire. Nothing blinks.
const HATCH_CYCLE := 3.0
const VENT_RUSH := 4.0
const VENT_MIN_AIR := 5.0
const PLATE_W := 1.2      # m along the doorway
const PLATE_D := 0.5      # m into the room
const PLATE_Y := 0.08     # m above the deck (floor plates sit under ~0.05)
const PLATE_SLIDE := 0.6  # m the slab slides aside at the middle of a cycle (half its length)
const PLATE_COL := Color(0.46, 0.47, 0.49)
const PLATE_EDGE := Color(0.86, 0.84, 0.78)
const PLATE_RIM := Color(0.16, 0.17, 0.19)
var _hatch_fx := {}     # door key -> {"slab", "space", "sweep", "flow", "cycle_at", ...}
var _vent_flow := {}    # breach tile -> {"flow", "seen", "had_air"}
var _cycle_seen := {}   # peer -> last hatch_at value seen
var _plate_mat: StandardMaterial3D = null
var _hatch_space_mat: ShaderMaterial = null


## Room-side air of a hatch: the tile it belongs to.
func _hatch_air(k: Vector4i) -> float:
	return float(ship.air.get(Vector3i(k.x, k.y, k.z), 100.0))


func _plate_mats() -> void:
	if _plate_mat != null:
		return
	_plate_mat = StandardMaterial3D.new()
	_plate_mat.vertex_color_use_as_albedo = true
	_plate_mat.roughness = 0.55
	_plate_mat.metallic = 0.35
	# Bigger, fewer stars than a severed corridor's: the cut-out is small and
	# must read as "space" from the crew camera.
	_hatch_space_mat = ShaderMaterial.new()
	_hatch_space_mat.shader = SPACE_WINDOW
	_hatch_space_mat.set_shader_parameter("density", 48.0)


func _make_hatch_fx(k: Vector4i) -> Dictionary:
	_plate_mats()
	var root := _deck(k.y)
	var n := Vector3(hatch_dir(k))
	var mid := door_mid(k)
	var inner := mid - n * (DoorArt.POST_D * 0.5 + 0.02)
	var g := Node3D.new()
	g.name = "HatchPlate"
	g.position = inner - n * (DoorArt.STRIP_D + PLATE_D / 2.0 + 0.04) + Vector3(0, PLATE_Y, 0)
	g.rotation.y = atan2(-n.x, -n.z)   # local +Z = into the room, X = along the doorway
	root.add_child(g)
	# Dark rim (always): the opening's frame, heavy like the hatch posts.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rim := 0.07
	for e in [[Vector3(PLATE_W + rim * 2.0, 0.05, rim), Vector3(0, 0, -PLATE_D / 2.0 - rim / 2.0)], [Vector3(PLATE_W + rim * 2.0, 0.05, rim), Vector3(0, 0, PLATE_D / 2.0 + rim / 2.0)],
			[Vector3(rim, 0.05, PLATE_D), Vector3(-PLATE_W / 2.0 - rim / 2.0, 0, 0)], [Vector3(rim, 0.05, PLATE_D), Vector3(PLATE_W / 2.0 + rim / 2.0, 0, 0)]]:
		_box_into(st, e[0], Transform3D(Basis(), e[1]), PLATE_RIM)
	var frame := MeshInstance3D.new()
	frame.mesh = st.commit()
	frame.material_override = _plate_mat
	g.add_child(frame)
	# Space under the opening: an open-topped box, stars at any camera angle.
	var space := MeshInstance3D.new()
	var bx := BoxMesh.new()
	bx.size = Vector3(PLATE_W, 0.8, PLATE_D)
	bx.flip_faces = true
	space.mesh = bx
	space.material_override = _hatch_space_mat
	space.position.y = -0.42
	space.visible = false
	g.add_child(space)
	# The slab: mid-grey, a pale edge all round and a raised bar across it
	# (the door's own look, so the floor plate reads as the hatch).
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box_into(st2, Vector3(PLATE_W, 0.04, PLATE_D), Transform3D(), PLATE_EDGE)
	_box_into(st2, Vector3(PLATE_W - 0.08, 0.02, PLATE_D - 0.08), Transform3D(Basis(), Vector3(0, 0.02, 0)), PLATE_COL)
	_box_into(st2, Vector3(PLATE_W - 0.24, 0.025, 0.1), Transform3D(Basis(), Vector3(0, 0.035, 0)), PLATE_COL.darkened(0.25))
	var slab := MeshInstance3D.new()
	slab.mesh = st2.commit()
	slab.material_override = _plate_mat
	g.add_child(slab)
	# Cycling: a pale bar sweeping across the floor strip, inside.
	var sweep := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(1.3, 0.02, 0.1)
	sweep.mesh = sb
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.albedo_color = PLATE_EDGE
	sweep.material_override = fm
	sweep.visible = false
	sweep.rotation.y = atan2(-n.x, -n.z)
	root.add_child(sweep)
	return {"plate": g, "slab": slab, "space": space, "sweep": sweep, "inner": inner, "n": n, "cycle_at": -100.0, "flow": null, "open_at": -1.0, "air_last": 100.0}


## Pale cold streaks pulled from the room toward TARGET (deck-local): the
## emitter sits at the target, the streaks start over the room's tiles
## (EMISSION_SHAPE_POINTS) and a radial pull draws them in.
func _make_flow(target: Vector3, deck: int, from_tiles: Array) -> CPUParticles3D:
	var p: CPUParticles3D = ArtFx.air_streaks(TILE)
	p.name = "VentFlow"
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_POINTS
	var pts := PackedVector3Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = absi(hash(target))
	for k in 48:
		var t: Vector3i = from_tiles[k % from_tiles.size()]
		var q := tile_center(t) - Vector3(0, BODY_Y, 0) + Vector3(rng.randf_range(-0.42, 0.42), 0, rng.randf_range(-0.42, 0.42)) * TILE
		if q.distance_to(target) < 0.5:
			continue
		pts.append(q - target + Vector3(0, 0.25 + rng.randf() * 0.5, 0))
	p.emission_points = pts
	p.mesh = _flow_mesh()
	p.amount = 40
	p.lifetime = 0.55   # long enough to reach the opening, then gone: no clump there
	p.radial_accel_min = -12.0
	p.radial_accel_max = -8.0
	p.position = target
	p.local_coords = true
	_deck(deck).add_child(p)
	return p


## A vent streak that reads on a pale floor and in grey: a pale core with dark
## cold edges, drawn mixed (not added), thin and long: wind, never smoke.
static var _flow_streak: ArrayMesh = null
static func _flow_mesh() -> ArrayMesh:
	if _flow_streak != null:
		return _flow_streak
	# Texture across the streak: dark cold edge | pale core | dark cold edge.
	# (Particle colour only fades it; a mesh's own vertex colours are lost.)
	var img := Image.create(16, 4, false, Image.FORMAT_RGBA8)
	for x in 16:
		var u := absf(x - 7.5) / 8.0
		var c := Color(0.92, 0.96, 1.0, 0.95) if u < 0.4 else (Color(0.1, 0.14, 0.22, 0.75) if u < 0.85 else Color(0.1, 0.14, 0.22, 0.0))
		for y in 4:
			img.set_pixel(x, y, c)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	# Two crossed strips, long along the flight (align_y): read from any side.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ax in [Vector3.RIGHT, Vector3.BACK]:
		var hw: Vector3 = ax * 0.05
		for e in [[-hw, -0.3, 0.0], [hw, -0.3, 1.0], [hw, 0.3, 1.0], [-hw, -0.3, 0.0], [hw, 0.3, 1.0], [-hw, 0.3, 0.0]]:
			st.set_color(Color.WHITE)
			st.set_uv(Vector2(e[2], 0.5))
			st.add_vertex(e[0] + Vector3(0, e[1], 0))
	_flow_streak = st.commit()
	_flow_streak.surface_set_material(0, m)
	return _flow_streak


## Only on a change: setting emitting again each tick can restart the stream.
static func _set_emit(p: CPUParticles3D, on: bool) -> void:
	if p.emitting != on:
		p.emitting = on


## The tiles a vent draws from: the target tile and its open neighbours.
func _vent_tiles(t: Vector3i) -> Array:
	var out := [t]
	for d: Vector3i in FLAT:
		if walkable(ship, t + d) and edge_open(ship, t, t + d):
			out.append(t + d)
	return out


var _stock_next := 0.0

## Takes the wall units off a place where something else now stands.
func _clear_units(machine: Dictionary, node: Node3D, at: Vector3, near: float) -> void:
	for old in (machine.get("models", []) as Array).duplicate():
		var gap := node.transform * (old as Node3D).position - at
		if Vector2(gap.x, gap.z).length() < near:
			(machine.models as Array).erase(old)
			old.queue_free()


## The inside of a machine that works outside the hull, on the front wall; the
## mines hang along the longer wall and leave by the stern.
func _room_works(i: int, machine: Dictionary, node: Node3D, floor_center: Vector3, ahead: Vector3, root: Node3D) -> RoomWorks:
	var type: String = ship.types[i]
	var size: Vector3i = ship.sizes[i]
	var half := Vector3(size.x, 0, size.z) * TILE * 0.5
	var works: RoomWorks
	if type == "mines":
		var long := Vector3.BACK if size.z >= size.x else Vector3.RIGHT
		var side := long.cross(Vector3.UP)   # the wall it hangs on; the crew's camera looks at both sides
		works = RoomWorks.make(type, ship.team, maxf(size.x, size.z) * TILE - 0.1)
		works.basis = Basis(long, Vector3.UP, long.cross(Vector3.UP))
		works.position = floor_center - side * (absf(side.dot(half)) - 0.06)
	else:
		works = RoomWorks.make(type, ship.team)
		works.basis = Basis(Vector3.UP.cross(-ahead), Vector3.UP, -ahead)
		works.position = floor_center + ahead * (absf(ahead.dot(half)) - 0.06)
		var across := ahead.cross(Vector3.UP)
		for q in ([-0.65, 0.0, 0.65] if type in ["grinder", "saw"] else [works.basis.x.dot(across) * RoomWorks.TUBE_X]):
			_clear_units(machine, node, works.position - ahead * 0.3 + across * float(q), 0.42)
	root.add_child(works)
	return works


## Whether I carry a battery aboard this ship of my team.
func _my_battery() -> bool:
	var me: Dictionary = _crew().get(multiplayer.get_unique_id(), {})
	return me.get("carry", 0) == 1 and me.get("walk", 0) == ship.ship_id and me.get("team", -1) == ship.team


## What a RoomWorks shows: the same numbers as the ship's own bar and tiles.
func _works_state(i: int) -> Variant:
	match ship.types[i]:
		"grinder":
			return Grinder.runs(ship, i)
		"saw":
			for k in range(0, ship.saws.size(), 3):
				if ship.saws[k] == i:
					return true
			return false
		"mines":
			return [Mines.out_of(ship.arena_node, ship).size() if ship.arena_node else 0, Mines.ready_in(ship, i)]
	return ship.charges[i] if i < ship.charges.size() else 0.0


## The Halberd's glass tube on the long wall with fewer doors, the outer one if
## both have as many: high up, so it crosses only the top of a doorway.
func _halberd_tube(i: int, floor_center: Vector3, ahead: Vector3, root: Node3D) -> ChargeTube:
	var side := Vector3i(ahead.cross(Vector3.UP).round())
	var best := side
	var least := INF
	for d: Vector3i in [side, -side]:
		var n := 0.0
		for c: Vector3i in ship.cells_of(i):
			var hole: bool = links(ship).has(Doorways.key(c, c + d))
			n += 1.0 if hole else (0.0 if not ship.cell_owner.has(c + d) else 0.1)
		if n < least:
			least = n
			best = d
	var tube := ChargeTube.make(ship.cells_of(i).size() * TILE - 0.2)
	tube.basis = Basis(Vector3(best), Vector3.UP, Vector3(best).cross(Vector3.UP))
	if tube.basis.z.dot(ahead) > 0.0:
		tube.basis = Basis(-tube.basis.x, Vector3.UP, -tube.basis.z)
		for m: Node3D in tube.get_children():     # its brackets reach for the wall
			if m is MeshInstance3D and (m as MeshInstance3D).mesh is BoxMesh:
				m.position.x = -m.position.x
	tube.position = floor_center + Vector3(best) * (TILE * 0.5 - 0.30)
	root.add_child(tube)
	return tube


## The storages' trays hold what the ship holds (the same squares the hold's
## window shows). Four looks a second are plenty.
func _show_stock() -> void:
	if _clock < _stock_next and _clock > _stock_next - 1.0:
		return
	_stock_next = _clock + 0.25
	if Storage.current == null:
		return
	var by := {}
	for i in _machines.size():
		if _machines[i] != null and (_machines[i].machine as Dictionary).has("stock"):
			by[i] = []
	if by.is_empty():
		return
	for sq in Storage.current.squares(ship, Storage.current.view(ship.ship_id)):
		if by.has(sq.module):
			by[sq.module].append(sq)
	for i in by:
		(_machines[i].machine.stock as StockShelf).follow(by[i])


func _update_vents(now: float, force := false) -> void:
	if detail < 2 and not force:
		return
	# Own crew through an airlock: crew[peer].hatch_at = [ship_id, key, time].
	var arena := _arena()
	var cycled := {}
	if arena and "crew" in arena:
		for peer in arena.crew:
			var ha = arena.crew[peer].get("hatch_at")
			if ha is Array and ha.size() == 3 and int(ha[0]) == ship.ship_id:
				if _cycle_seen.get(peer) != ha:
					_cycle_seen[peer] = ha
					cycled[ha[1]] = true
	var dev_cycle := "--hatch-cycle" in OS.get_cmdline_user_args()
	for k: Vector4i in door_edges(ship):
		if not is_hatch(k) or not walkable(ship, Vector3i(k.x, k.y, k.z)):
			continue
		if not _hatch_fx.has(k):
			_hatch_fx[k] = _make_hatch_fx(k)
		var fx: Dictionary = _hatch_fx[k]
		if cycled.has(k) or (dev_cycle and now - float(fx.cycle_at) > HATCH_CYCLE + 1.0):
			fx.cycle_at = now
		var open: bool = ship.doors.get(k, DOOR_CLOSED) != DOOR_CLOSED
		var air := _hatch_air(k)
		var cyc := now - float(fx.cycle_at)
		var cycling := cyc >= 0.0 and cyc < HATCH_CYCLE and not open
		var slab: MeshInstance3D = fx.slab
		slab.visible = not open
		(fx.space as MeshInstance3D).visible = open
		# aside and back: a smooth hump, held a moment at the far end
		var u := clampf(cyc / HATCH_CYCLE, 0.0, 1.0) if cycling else 0.0
		slab.position.x = -PLATE_SLIDE * clampf(sin(u * PI) * 1.25, 0.0, 1.0)
		var sweep: MeshInstance3D = fx.sweep
		sweep.visible = cycling
		if cycling:
			var n: Vector3 = fx.n
			sweep.position = (fx.inner as Vector3) - n * (0.05 + DoorArt.STRIP_D * fmod(cyc, 1.0)) + Vector3(0, PLATE_Y, 0)
		# The room's air rushes out for the first seconds after the hatch opens
		# (if there was air to lose), then stops: the room is empty.
		if open and float(fx.get("open_at", -1.0)) < 0.0:
			fx.open_at = now if float(fx.get("air_last", 100.0)) > VENT_MIN_AIR else 1.0e9
		elif not open:
			fx.open_at = -1.0
		fx.air_last = air
		var venting := open and now - float(fx.open_at) < VENT_RUSH and now >= float(fx.open_at)
		if venting and fx.flow == null:
			var tt := Vector3i(k.x, k.y, k.z)
			fx.flow = _make_flow(door_mid(k) - (fx.n as Vector3) * 0.3, k.y, _vent_tiles(tt))
		if fx.flow != null:
			_set_emit(fx.flow, venting)
	# Breaches: the room's air rushes into a new hole, then stops.
	for t in ship.breaches:
		if not _vent_flow.has(t):
			var target := tile_center(t) - Vector3(0, BODY_Y, 0) + Vector3(TILE * 0.08, 0.1, TILE * 0.05)
			_vent_flow[t] = {"flow": _make_flow(target, t.y, _vent_tiles(t)), "seen": now,
					"had_air": float(ship.air.get(t, 100.0)) > VENT_MIN_AIR}
		var vf: Dictionary = _vent_flow[t]
		var rush: bool = vf.had_air and now - float(vf.seen) < VENT_RUSH
		_set_emit(vf.flow, rush)
		# the hole's own streaks stop too once there is no air left to pull
		if _breach_fx.has(t):
			var own_streaks := (_breach_fx[t] as Node3D).get_node_or_null("AirStreaks") as CPUParticles3D
			if own_streaks:
				_set_emit(own_streaks, float(ship.air.get(t, 100.0)) > VENT_MIN_AIR)
	for t in _vent_flow.keys():
		if not ship.breaches.has(t):
			var f = _vent_flow[t].flow
			if is_instance_valid(f):
				f.queue_free()
			_vent_flow.erase(t)


## Each doorway: wall stubs either side and a DoorArt door in the middle.
func _build_doors() -> void:
	# Doors you can see (art, v0.15): DoorArt = lit posts proud of the wall,
	# a floor strip across the doorway, state told by shape (open gap /
	# closed pale bar / broken bent leaf + stripes). Hatches are the heavy kind.
	var opening := 1.3
	var posts := {}   # deck -> [Vector3]: posts already standing (junctions share one)
	for k: Vector4i in door_edges(ship):
		var mid := door_mid(k)
		var root := _deck(k.y)
		var along_x := k.w == 1     # tiles stacked in z: the doorway runs along x
		var hatch := is_hatch(k)
		if hatch:
			along_x = hatch_dir(k).z != 0
		else:
			var stub := (TILE - opening) / 2.0
			for side in [-1, 1]:
				var off: float = (opening / 2.0 + stub / 2.0) * side
				var wl := MeshInstance3D.new()
				wl.mesh = InteriorSkin.wall(stub, WALL_H)
				wl.material_override = _wall_mat
				wl.position = mid + (Vector3(off, 0, 0) if along_x else Vector3(0, 0, off))
				if not along_x:
					wl.rotation.y = PI / 2.0
				root.add_child(wl)
		var pw := DoorArt.POST_W * (1.4 if hatch else 1.0)
		var ax := Vector3(1, 0, 0) if along_x else Vector3(0, 0, -1)   # the door's local +x after its turn
		var placed: Array = posts.get(k.y, [])
		var skip := 0
		for si in 2:
			var pp: Vector3 = mid + ax * (opening / 2.0 + pw / 2.0) * (-1.0 if si == 0 else 1.0)
			var near := false
			for q: Vector3 in placed:
				if Vector2(q.x - pp.x, q.z - pp.z).length() < 0.9:
					near = true
					break
			if near:
				skip |= 1 << si
			else:
				placed.append(pp)
		posts[k.y] = placed
		if not hatch:
			_door_wear(k, mid, along_x, root)
			if RoomLook.calm:
				_door_signs(k, mid, ax, root)
		var d := DoorArt.make(opening, WALL_H, hatch, skip)
		d.position = mid
		if not along_x:
			d.rotation.y = PI / 2.0
		root.add_child(d)
		DoorArt.set_state(d, ship.doors.get(k, DOOR_OPEN), 1.0)
		_door_nodes[k] = d
		if not hatch:
			_alert_lamp(mid, along_x, root, k)
	_alert_flush()
	_warm_state_shaders()


var _hatch_m: StandardMaterial3D
func _hatch_mat() -> StandardMaterial3D:
	if _hatch_m == null:
		_hatch_m = StandardMaterial3D.new()
		_hatch_m.albedo_color = Color(0.55, 0.58, 0.62)
		_hatch_m.emission_enabled = true
		_hatch_m.emission = Color("e69f00")
		_hatch_m.emission_energy_multiplier = 0.25
	return _hatch_m


var _door_heard: Dictionary = {}     # door -> last state we played a sound for
var _bolt_heard := {}   # door -> bolted, as last heard


func _update_doors() -> void:
	# Ship sounds only while someone looks inside: doors (FTL whoosh-clunk)
	# and the machine-room hum of the ship around you.
	var heard := visible and is_visible_in_tree()
	for k in _door_nodes:
		var door: Node3D = _door_nodes[k]
		var state: int = ship.doors.get(k, DOOR_OPEN)
		var was: int = _door_heard.get(k, state)
		if was != state and heard:
			var snd := "door_broken" if state == DOOR_BROKEN else "hatch" if is_hatch(k) else ("door" if state == DOOR_OPEN else "door_close")
			Sfx.play(snd, door.global_position, 0.0, 0.05)
		_door_heard[k] = state
		var bolted: bool = ship.has_method("door_locked") and ship.door_locked(k)
		if bolted != bool(_bolt_heard.get(k, bolted)) and heard and state != DOOR_BROKEN:
			# A lockdown bolts every door at once: only the ones around you.
			var cam := get_viewport().get_camera_3d()
			if cam and cam.global_position.distance_to(door.global_position) < 14.0:
				Sfx.play("door_bolt" if bolted else "door_unbolt", door.global_position, 0.0, 0.05)
		_bolt_heard[k] = bolted
		DoorArt.set_state(door, state, get_process_delta_time(), bolted)
