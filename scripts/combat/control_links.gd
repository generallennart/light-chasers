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


## True if mining laser i is manned (host).
static func mining_manned(s: Node, i: int, arena: Node) -> bool:
	if not arena._has_human(s.ship_id):
		return true   # bot crews and test ships run their own lasers
	if s.control_manned("mining") and in_link(s, i, "mining"):
		return true
	# A bot pilot counts as well: with one person at the gun and a bot at the
	# helm the miner dug nothing (24 Dec).
	if "helm" in s.manned_seats or arena.bot_at(s, "helm") and not s.bot_out.has("helm"):
		for h in s.types.size():
			if s.types[h] in Defs.BRAINS and s.hp[h] > 0.0 and (s.cell_pos(i) - s.cell_pos(h)).length() / s.CELL <= HELM_MINING_LINK:
				return true
	return false
