class_name GunsLost
extends RefCounted
## A ship whose guns are all shot away (vision, 30 Dec): its pilot is told at once, where
## the gun tiles stood, and the other pilot reads it in the target window. Broken guns
## that are still on the ship are not lost: a hand can mend them, their tiles say so.

const HOME := " · fly home, the dock rebuilds them"
const NOT_GUNS := ["hook", "tractor", "probe", "probe2"]


## [shot away, still on the ship and whole, still on the ship and broken]; seat "" = the whole ship.
static func count(s: Node, seat := "") -> Array:
	var out := [0, 0, 0]
	for i in s.types.size():
		var m: Dictionary = Defs.MODULES.get(s.types[i], {})
		if not m.has("weapon") or Defs.family(s.types[i]) in NOT_GUNS or seat != "" and s.seat_of[i] != seat:
			continue
		if s.part_gone(i):
			out[0] += 1
		elif not s.ghost[i]:
			out[1 if s.hp[i] > 0.0 else 2] += 1
	return out


## For whoever flies: [words, is it an order], [] = it has a gun, never had one, or a dock
## already rebuilds them.
static func pilot(arena: Node, s: Node) -> Array:
	if s == null or not s.alive or arena.economy != null and (arena.economy.is_base(s) or arena.economy.docked_base(s) != null):
		return []
	var mine := count(s, "helm")
	if mine[0] == 0 or mine[1] + mine[2] > 0:
		return []
	var all := count(s)
	if all[1] > 0:
		return ["YOUR OWN GUNS ARE LOST · %s left with the crew" % ("1 gun" if all[1] == 1 else "%d guns" % all[1]), false]
	return ["YOUR GUNS ARE LOST" + HOME, true] if dock_left(arena, int(s.team)) else ["YOUR GUNS ARE LOST", false]


## Whether a dock of that team still stands anywhere.
static func dock_left(arena: Node, team: int) -> bool:
	return arena.economy != null and arena.economy.team_bases(team).any(func(b: Node) -> bool: return b.alive and b.count_alive("dock") > 0)


## In the target window: this ship cannot shoot at you. "" = it can, or it was never armed.
static func target(s: Node) -> String:
	var c := count(s)
	return "ITS GUNS ARE LOST: it cannot shoot" if s.alive and c[0] > 0 and c[1] + c[2] == 0 else ""
