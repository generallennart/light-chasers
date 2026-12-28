class_name ControlLinks
## Control rooms run linked systems (G 2026-12-09, answer 8). One player in
## the "control" seat (crew thread: ship.control_manned / control_link_range)
## fires every gun within the room's link range that has no gunner of its
## own, and runs mining lasers within a much longer range, so one player can
## work a whole battery of them. Mining lasers must be manned: by a linked
## control room, by a pilot sitting close to them, or by a bot crew.

## Mining lasers reach this many times the room's link range (G: "one room can
## easily control ridiculous numbers of them").
const MINING_LINK_MULT := 3.0
## A pilot runs mining lasers this many cells from the cockpit (small farmers
## need no control room).
const HELM_MINING_LINK := 4.0


## Cells from part i to the nearest working control part that lists kind.
static func link_dist(s: Node, i: int, kind: String) -> float:
	var best := INF
	for c in s.types.size():
		if Defs.family(s.types[c]) == "control" and s.hp[c] > 0.0 and kind in Defs.MODULES[s.types[c]].get("controls", []):
			best = minf(best, (s.cell_pos(i) - s.cell_pos(c)).length() / s.CELL)
	return best


static func in_link(s: Node, i: int, kind: String) -> bool:
	var r: float = float(s.control_link_range(kind)) * (MINING_LINK_MULT if kind == "mining" else 1.0)
	return r > 0.0 and link_dist(s, i, kind) <= r


## The seat that fires gun i this tick: its own seat while a player mans it
## (or it is the pilot's), else the control room when manned and linked.
static func gun_seat(s: Node, i: int, control_guns: bool) -> String:
	var seat: String = s.seat_of[i]
	if not control_guns or seat == "helm" or seat in s.manned_seats:
		return seat
	return "control" if in_link(s, i, "guns") else seat


## The guns somebody at this seat works, as its bars and its sight show them: a
## gunner's own, or every gun linked to the control room that has no gunner.
## Point defence works alone and is not among them.
static func guns_at(s: Node, seat: String) -> Array[int]:
	var out: Array[int] = []
	for i in s.types.size():
		if s.ghost[i] or not Defs.MODULES.get(s.types[i], {}).has("weapon"):
			continue
		if s.seat_of[i] == seat if seat != "control" else s.seat_of[i] != "" and Defs.family(s.types[i]) != "pd" and gun_seat(s, i, true) == "control":
			out.append(i)
	return out


## "GUN 2", or where that gunner has more than one gun "GUN 2 LEFT" and "GUN 2
## RIGHT": two tiles with the same name told nobody which was which.
static func gun_num(s: Node, i: int) -> String:
	var seat: String = s.seat_of[i]
	var out := seat.to_upper().replace("GUN", "GUN ")
	var mine := guns_at(s, seat)
	if mine.size() < 2:
		return out
	# Above or below first, then across, then along the ship, as far as it takes
	# to tell this one from the others.
	for axis: Array in [[1, "LOW", "TOP"], [0, "LEFT", "RIGHT"], [2, "FRONT", "BACK"]]:
		var here: float = s.cell_pos(i)[axis[0]]
		var at := mine.map(func(g): return s.cell_pos(g)[axis[0]])
		if mine.size() < 2 or at.max() - at.min() < 1.0:
			continue
		out += " " + ("MID" if here > at.min() + 0.5 and here < at.max() - 0.5 else str(axis[1] if here <= at.min() + 0.5 else axis[2]))
		mine = mine.filter(func(g): return absf(s.cell_pos(g)[axis[0]] - here) < 1.0)
	return out


## The same with its weapon, for one line of words.
static func gun_name(s: Node, i: int) -> String:
	return gun_num(s, i) + " " + Clarity.part_name(s.types[i]).to_upper()


## A gun under the hull: its own ship is above it and nothing below, so the eye
## sits under the gun. Over it you looked into your own rooms.
static func hangs(s: Node, i: int) -> bool:
	if i < 0:
		return false
	var above := false
	for c: Vector3i in s.cells_of(i):
		if int(s.cell_owner.get(c + Vector3i.DOWN, i)) != i:
			return false
		above = above or int(s.cell_owner.get(c + Vector3i.UP, i)) != i
	return above


## The control room looks from over ONE of its guns, the eye, and all of them
## fire at the point under its crosshair: guns ten metres apart that fired side by
## side would pass a shuttle on both sides. Way from gun i to that point.
static func dir_of(s: Node, i: int, eye: int, aim: Vector3, reach: float) -> Vector3:
	if eye < 0 or eye >= s.types.size() or i == eye:
		return aim
	return (s.global_basis * (s.cell_pos(eye) - s.cell_pos(i)) + aim * maxf(reach, 40.0)).normalized()


## True if mining laser i is manned (host).
static func mining_manned(s: Node, i: int, arena: Node) -> bool:
	if not arena._has_human(s.ship_id):
		return true   # bot crews and test ships run their own lasers
	# The ones beside the cockpit are the pilot's alone: a person at the control
	# room works the others by hand (HandCut), and nothing cuts by itself.
	if s.control_manned("mining") and in_link(s, i, "mining") and (HandCut.person(s, arena) == 0 or not near_helm(s, i)):
		return true
	return helm_mines(s, i, arena)


## Host: whether whoever flies runs mining laser i. A bot pilot counts as well:
## with one person at the gun and a bot at the helm the miner dug nothing (24 Dec).
static func helm_mines(s: Node, i: int, arena: Node) -> bool:
	return ("helm" in s.manned_seats or arena.bot_at(s, "helm") and not s.bot_out.has("helm")) and near_helm(s, i)


## Whether part i lies within a pilot's reach for mining lasers.
static func near_helm(s: Node, i: int) -> bool:
	for h in s.types.size():
		if s.types[h] in Defs.BRAINS and s.hp[h] > 0.0 and (s.cell_pos(i) - s.cell_pos(h)).length() / s.CELL <= HELM_MINING_LINK:
			return true
	return false
