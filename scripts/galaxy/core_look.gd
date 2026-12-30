class_name CoreLook
extends RefCounted
## The match Core as a thing one sees (specs/core-seen-plan.md, vision 30 Dec 2026):
## one crystal everywhere. In its vault it stands on a cradle, aboard a ship it is
## strapped down in a storage room, loose in space it is a stone of 6 m.
##
## What nobody may learn from it (guards: --core-seen-test, tools/core_lan.sh):
##   - a ship or an Outpost looks the same from outside, with a Core or without: all of
##     this lies on Clarity.LAYER_ROOMS, which only the view of who walks inside draws;
##   - whoever walks inside learns what lies there from the host (MatchRules.lying_in),
##     for that one ship and as long as they are in it;
##   - a loose one is a small thing one finds when one is there: no halo that keeps its
##     size on the screen, and nothing past the dust's sight.

const TO_CAMERA := 0.8      # rad
const CORNER := 0.48        # m from the room's middle to a place in its corner, each way
const HALF := 0.42          # m, half its width as it stands there
const WALL := 0.635         # m, the narrow place at a wall
const NARROW := 0.27
const NARROW_SIZE := 0.62
const ROOM_SIZE := 0.74     # of art's frame (0.86 m wide), so that a person fits beside it in a cell of 2 m


## Every mesh and lamp of a thing in a room: only for who walks inside.
static func inside_only(n: Node) -> void:
	for v: VisualInstance3D in n.find_children("*", "VisualInstance3D", true, false):
		v.layers = Clarity.LAYER_ROOMS


## Where Cores stand in ship `s`, in its interior's metres: the vault of an Outpost, else
## where room_of finds it. Free places first: at a side wall, moved into the
## corner away from a door, so that a person comes in and stands before it.
static func places(s: Node) -> Array[Transform3D]:
	var room := room_of(s)
	return [] as Array[Transform3D] if room.x == 1 << 20 else places_in(s, room)


static func places_in(s: Node, room: Vector3i) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var mid := ShipInterior.tile_center(room) - Vector3(0, ShipInterior.BODY_Y, 0)
	for q: Vector3 in [Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(1, 0, -1), Vector3(-1, 0, -1)]:
		out.append(_facing(mid + q * CORNER, Vector3(q.x, 0, 0)).scaled_local(Vector3.ONE * ROOM_SIZE))
	# Doors before and behind: narrow, flat at the middle of a side wall without one.
	for x: int in [1, -1]:
		if not ShipInterior.connected(s, room, room + Vector3i(x, 0, 0)):
			out.append(Transform3D(Basis.looking_at(Vector3(x, 0, 0), Vector3.UP), mid + Vector3(x * WALL, 0, 0)).scaled_local(Vector3.ONE * NARROW_SIZE))
	var rank := {}
	for p in out:
		rank[p] = in_the_way(s, room, p.origin - mid).size() * 100 + out.find(p)
	out.sort_custom(func(a: Transform3D, b: Transform3D) -> bool: return rank[a] < rank[b])
	return out


## What a Core at `at` (from the middle of the room's floor) stands in the way of: a door,
## a ladder, a seat. A body of BODY_R must come from each of them to the middle.
static func in_the_way(s: Node, room: Vector3i, at: Vector3) -> Array:
	var out := []
	var half := HALF if absf(at.z) > 0.01 else NARROW
	var reach := half + ShipInterior.BODY_R
	for d: Vector3i in ShipInterior.FLAT:
		if ShipInterior.connected(s, room, room + d):
			# from the doorway straight to the middle: how far the frame's edge is from that way
			var side := absf(at.x) if d.x == 0 else absf(at.z)
			var along := at.dot(Vector3(d))
			if along > -half and side < reach:
				out.append("door %s" % [d])
	for dir: int in [1, -1]:
		if ShipInterior.has_ladder(s, room, dir):
			var spot: Vector3 = ShipInterior.ladder_spot_of(s, room if dir > 0 else room + Vector3i.DOWN)[0]
			if Vector2(spot.x - at.x, spot.z - at.z).length() < reach:
				out.append("ladder")
	return out


## Its back (-z) to `wall`.
static func _facing(at: Vector3, wall: Vector3) -> Transform3D:
	# At a side wall it turns towards the stern, where the camera on foot looks from:
	# edge on, neither the sign nor the empty cradle's outline would show.
	return Transform3D(Basis(Vector3.UP, wall.x * TO_CAMERA) * Basis.looking_at(wall, Vector3.UP), at)


## The vault, else the room where it stands least in the way: a corridor or a storage
## room, whose racks fill the corners; any other room without a seat only if there is none.
static func room_of(s: Node) -> Vector3i:
	var best := Vector3i(1 << 20, 0, 0)
	var least := INF
	for i: int in s.types.size():
		if s.hp[i] <= 0.0:
			continue
		var f := Defs.family(s.types[i])
		var worse := 0.0 if ShipInterior.is_structure(s.types[i]) else 0.5 if f == "cargo" else 10.0 if s.seat_of[i] == "" and not s.types[i] in Defs.BRAINS else 20.0
		for t: Vector3i in s.cells_of(i):
			if not ShipInterior.walkable(s, t):
				continue
			if f == "vault":
				return t
			var mid := ShipInterior.tile_center(t) - Vector3(0, ShipInterior.BODY_Y, 0)
			var n := worse + in_the_way(s, t, places_in(s, t)[0].origin - mid).size()
			if n < least:   # the first of the best: every machine finds the same
				least = n
				best = t
	return best


## The Cores in the ship I walk in, drawn: called by its interior a few times a second.
## lying = whose Cores stand there; null = I am not inside, and nothing may be told.
static func show_in(inside: Node3D, s: Node, lying) -> void:
	var vault: int = s.types.find("vault")
	var whole: bool = vault >= 0 and s.hp[vault] > 0.0
	var key := [lying, room_of(s), whole]
	if inside.get_meta("cores_key", []) == key:
		return
	inside.set_meta("cores_key", key)
	var old = inside.get_meta("cores_node") if inside.has_meta("cores_node") else null
	if is_instance_valid(old):
		old.free()
	if inside.has_meta("cores_node"):
		inside.remove_meta("cores_node")
	var at := places(s)
	_racks(inside, [])
	if lying == null or at.is_empty():
		return
	if not whole and not lying.is_empty():
		_racks(inside, at.slice(0, lying.size()))
	var root := Node3D.new()
	root.name = "Cores"
	inside.set_meta("cores_node", root)
	if whole:
		var c := CoreArt.cradle(s.team, s.team in lying)
		c.name = "Cradle" if s.team in lying else "EmptyCradle"
		c.transform = at[0]
		root.add_child(c)
	var k := int(whole)   # the first place in a vault is its own Core's
	for t: int in lying:
		if whole and t == s.team:
			continue
		var stone := CoreArt.strapped(t)
		stone.name = "Core%d" % t
		stone.transform = at[mini(k, at.size() - 1)]
		k += 1
		root.add_child(stone)
	inside._deck(room_of(s).y).add_child(root)
	inside_only(root)


## The bins of a storage room where a Core is strapped down are away as long.
static func _racks(inside: Node3D, at: Array) -> void:
	for m in inside._machines:
		if m == null or not (m.machine as Dictionary).has("stock"):
			continue
		var shelf: StockShelf = m.machine.stock
		var spot := Vector3.INF
		for p: Transform3D in at:
			var here: Vector3 = (shelf.get_parent() as Node3D).transform.affine_inverse() * p.origin - shelf.position
			if here.length() < 1.6 and absf(here.y) < 1.0:
				spot = here
		shelf.make_room(spot if spot != Vector3.INF else Vector3.ZERO, 1.15 if spot != Vector3.INF else 0.0)   # the art metres of the room, 1.5 to one of ours
