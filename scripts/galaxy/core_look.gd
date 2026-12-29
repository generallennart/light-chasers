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
const WALL := 0.56          # m from the room's middle to a place at its wall


## Every mesh and lamp of a thing in a room: only for who walks inside.
static func inside_only(n: Node) -> void:
	for v: VisualInstance3D in n.find_children("*", "VisualInstance3D", true, false):
		v.layers = Clarity.LAYER_ROOMS


## Where Cores stand in ship `s`, in its interior's metres: the vault of an Outpost, else
## the first whole storage room, else the first corridor. The places at the walls without
## a door, back to the wall: beside the door first (across from it, one sees the back of it),
## then the corners.
static func places(s: Node) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	var room := room_of(s)
	if room.x == 1 << 20:
		return out
	var walls: Array[Vector3i] = []
	for d: Vector3i in ShipInterior.FLAT:
		if not ShipInterior.connected(s, room, room + d):
			walls.append(d)
	walls.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return not _across(s, room, a) and _across(s, room, b))
	var mid := ShipInterior.tile_center(room) - Vector3(0, ShipInterior.BODY_Y, 0)
	for d in walls:
		out.append(_facing(mid + Vector3(d) * WALL, Vector3(d)))
	for q: Vector3 in [Vector3(-1, 0, 1), Vector3(1, 0, 1), Vector3(-1, 0, -1), Vector3(1, 0, -1)]:
		out.append(_facing(mid + q * WALL, Vector3(q.x, 0, 0)))
	return out


## Its back (-z) to `wall`.
static func _facing(at: Vector3, wall: Vector3) -> Transform3D:
	# At a side wall it turns towards the stern, where the camera on foot looks from:
	# edge on, neither the sign nor the empty cradle's outline would show.
	return Transform3D(Basis(Vector3.UP, wall.x * TO_CAMERA) * Basis.looking_at(wall, Vector3.UP), at)


static func _across(s: Node, room: Vector3i, d: Vector3i) -> bool:
	return ShipInterior.connected(s, room, room - d)


static func room_of(s: Node) -> Vector3i:
	var hall := Vector3i(1 << 20, 0, 0)
	for want: String in ["vault", "cargo", ""]:
		for i: int in s.types.size():
			if s.hp[i] <= 0.0 or want != "" and Defs.family(s.types[i]) != want:
				continue
			for t: Vector3i in s.cells_of(i):
				if ShipInterior.walkable(s, t):
					return t
	return hall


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
	if lying == null or at.is_empty():
		return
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
