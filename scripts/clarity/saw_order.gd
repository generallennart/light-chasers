class_name SawOrder
## A saw in our hull, or its line on it: what the person at `seat` can shoot off to end
## it. Each seat reads the one order it can carry out, never the pilot's at a gun, and
## it stands only while that gun reaches the part (specs/saw-screen-plan.md, vision
## 28 Dec). The part wears the sign of "shoot this" (BoarderNeeds.shoot_at) as long.

const ARM := "shoot the saw arm"
const LAUNCHER := "shoot its hook launcher"


## [enemy ship, part, words], [] = nothing for this seat.
static func of(arena: Node, s: Node, seat: String) -> Array:
	if s == null or not s.alive or seat == "":
		return []
	var on := Saws.on_us(s, arena)
	if not on.is_empty():
		var by: Node = on[1]
		if seat == "helm" and not pilot_shoots(s, int(on[0]), by):
			return []
		for n in range(0, by.saws.size(), 3):
			if by.saws[n + 1] == s.ship_id and BoarderNeeds.reaches(s, seat, [by.saws[n]], by, "saw"):
				return [by, by.saws[n], ARM]
		return []
	var from := Saws.reeled_by(s, arena)
	if from == null and torn_from(arena, s) != null:
		# Its boost is empty and its hooks rest: the time to end it (vision, QA 29 Dec).
		var saw: Node = torn_from(arena, s)
		for i in Saws.arms(saw):
			if BoarderNeeds.reaches(s, seat, [i], saw, "saw"):
				return [saw, i, ARM]
		return []
	if from == null or from.hook_mod < 0 or seat == "helm" and s.can_boost() and ShipSystems.boost_blocked(s, arena) == "":
		return []   # a boost tears the line: the pilot's own way
	return [from, from.hook_mod, LAUNCHER] if BoarderNeeds.reaches(s, seat, [from.hook_mod], from, "hook") else []


## Every peer: the ship whose saw or line we just tore out of, until it can boost again;
## null = none. Known from having seen it on us: its empty boost alone may be another's work.
static func torn_from(arena: Node, s: Node) -> Node:
	var on := Saws.on_us(s, arena)
	var by: Node = on[1] if not on.is_empty() else Saws.reeled_by(s, arena)
	if by != null:
		s.set_meta("saw_was", by.ship_id)
		return null
	var was = arena.ships.get(s.get_meta("saw_was", -1))
	if was == null or not was.alive or was.boost_empty <= 0.0 or Saws.arms(was).is_empty():
		return null
	return was


## At the helm the way out comes first; the arm only when the disc is in what the ship
## cannot lose, backing off is that way, and the pilot's guns are quicker than it.
static func pilot_shoots(s: Node, lost: int, by: Node) -> bool:
	if lost < 0 or lost >= s.types.size() or not Saws.vital(s, lost) or Saws.scrapes(s, lost, by) or not Saws.back_off(s, by):
		return false
	var arm: float = Saws.arms(by).reduce(func(a, i): return maxf(a, by.hp[i]), 0.0)
	return s.arena_node.controller._pilot_dps(s) * s.hp[lost] / Saws.EAT > arm


## The parts of `foe` that wear the sign for this person.
static func marked(arena: Node, s: Node, seat: String, foe: Node) -> Array:
	var o := of(arena, s, seat)
	return [o[1]] if not o.is_empty() and o[0] == foe else []


## In the big picture, on whoever saws, your target or not. Returns what it took.
static func draw(ci: CanvasItem, arena: Node, s: Node, seat: String, cam: Camera3D, area: Rect2) -> Array:
	var o := of(arena, s, seat)
	if o.is_empty():
		return []
	var foe: Node = o[0]
	var mid := cam.unproject_position(foe.global_position)
	var tile: float = mid.distance_to(cam.unproject_position(foe.global_position + cam.global_basis.x * foe.CELL))
	var at := func(m: int) -> Variant:
		var w: Vector3 = foe.global_transform * foe.cell_pos(m)
		return null if cam.is_position_behind(w) else cam.unproject_position(w)
	return BoarderNeeds.draw(ci, [o[1]], at, area, clampf(tile * 0.45, 8.0, 20.0), s.target_module if foe.ship_id == s.target_id else -1)
