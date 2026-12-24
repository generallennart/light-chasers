class_name EvaMend
extends RefCounted
## Mending a hull from outside, on a spacewalk (specs/outside-repair-plan.md,
## passed by vision 23 Dec). The skin outside, the machines inside: plating
## mends Defs.OUTSIDE_MEND times as fast as from within, everything else is an
## inside job. You hold on to the hull while you work; a star's heat forbids
## it unless a shield arc stands between.

const REACH := 3.0          # m from the suit to the part
const LET_GO := 0.3         # s without a word from the worker


## What a suit at `at` would work on: {} = nothing near needs it, else
## {ship, part, why}. why "" = go; else what is in the way: "inside" (part is
## the machine), "hot", "moving", "material", "fight".
## `keep` = the part you are at: you finish it before the next one.
static func find(arena: Node, at: Vector3, team: int, sys: int, keep := [0, -1]) -> Dictionary:
	var no := {}
	for id in arena.ships:
		var s: Node = arena.ships[id]
		if not is_instance_valid(s) or not Hulk.ours(s, team) or not (s.alive or Hulk.is_wreck(s)) or not Eva._in_sys(arena, s, sys):
			continue
		if s.global_position.distance_to(at) > s.radius + REACH + Unit.CELL:
			continue
		var local: Vector3 = s.global_transform.affine_inverse() * at
		var best := -1
		var best_f := 2.0
		for i in s.types.size():
			var f: float = 0.0 if s.ghost[i] else s.hp[i] / maxf(s.max_hp[i], 1.0)
			if f >= 1.0 or _off(s, i, local) > REACH:
				continue
			if not Defs.family(s.types[i]) in ShipInterior.STRUCTURE:
				if no.is_empty() and s.hp[i] > 0.0:
					no = {"ship": s, "part": i, "why": "inside"}
				continue
			if s.part_gone(i) and s.battle_left > 0.0:
				if no.is_empty() or no.why == "inside":
					no = {"ship": s, "part": i, "why": "fight"}
				continue
			if s.ghost[i] and Economy.current and not Economy.current.can_rebuild(s, i, team):
				if no.is_empty() or no.why == "inside":
					no = {"ship": s, "part": i, "why": "material"}
				continue
			if id == keep[0] and i == keep[1]:
				f = -1.0
			if f < best_f:
				best = i
				best_f = f
		if best >= 0:
			var why := ""
			if too_hot(arena, s, at):
				why = "hot"
			elif s.cruise or s.boosting:
				why = "moving"
			return {"ship": s, "part": best, "why": why}
	return no


## Metres from a point (ship space) to part i's box.
static func _off(s: Node, i: int, local: Vector3) -> float:
	var half: Vector3 = Vector3(s.sizes[i]) * Unit.CELL * 0.5
	var d: Vector3 = (local - s.cell_pos(i)).abs() - half
	return d.max(Vector3.ZERO).length()


## A star (or what burns like one) reaches this spot and no shield arc stands
## between.
static func too_hot(arena: Node, s: Node, at: Vector3) -> bool:
	if arena.galaxy == null or arena.galaxy.phenomena == null:
		return false
	return burns(s, at, arena.galaxy.phenomena.heat_on(at, int(s.system)))


## heat = [] or [where it comes from, can a shield hold it].
static func burns(s: Node, at: Vector3, heat: Array) -> bool:
	if heat.is_empty():
		return false
	if not heat[1]:
		return true
	var src: Vector3 = at + ((heat[0] as Vector3) - at).normalized() * (s.radius * 2.0 + 30.0)
	var arc: int = s.shield_arc_for(src, 0.0, at)
	return arc < 0 or arc >= s.shield_arc_hp.size() or s.shield_arc_hp[arc] <= 0.0


## Host, per suit and tick, before it moves. True = it holds on to the hull.
static func step(arena: Node, e: Dictionary, delta: float, peer := 0) -> bool:
	if arena._time - float(e.get("mend_t", -9.0)) > LET_GO or e.has("forcing"):
		e.erase("mend")
		return false
	var old: Dictionary = e.get("mend", {})
	var job := find(arena, e.pos, int(e.team), int(e.get("sys", -1)), [old.get("ship", 0), old.get("part", -1)])
	if job.is_empty() or not job.why in ["", "moving"]:
		e.erase("mend")
		return false
	var s: Node = job.ship
	if old.get("ship", 0) != s.ship_id:
		old = {"at": s.global_transform.affine_inverse() * (e.pos as Vector3)}
	e["mend"] = {"ship": s.ship_id, "part": job.part, "why": job.why, "at": old.at}
	e.pos = s.global_transform * (old.at as Vector3)
	e.vel = s.velocity
	e["frame"] = -1   # the hull's frame is taken anew on letting go
	if job.why == "":
		# Skill adds to the three times, it does not multiply it.
		var c: Dictionary = arena.crew.get(peer, {})
		var had: float = s.hp[job.part]
		var full: float = Defs.REPAIR_RATE * (Defs.OUTSIDE_MEND - 1.0 + Skill.rate(c, "fix")) * delta * Hulk.mend_rate(s, int(e.team))
		s.heal_module(job.part, full, int(e.team))
		Skill.earn_mend(arena, peer, s, job.part, had, full, delta)
	return true


## How many hurt plates are in reach of a suit at `at`.
static func hurt_near(s: Node, at: Vector3) -> int:
	var local: Vector3 = s.global_transform.affine_inverse() * at
	var n := 0
	for i in s.types.size():
		if (s.ghost[i] or s.hp[i] < s.max_hp[i]) and _off(s, i, local) <= REACH and Defs.family(s.types[i]) in ShipInterior.STRUCTURE:
			n += 1
	return n


static func part_word(s: Node, i: int) -> String:
	match Defs.family(s.types[i]):
		"hull":
			return "plate"
		"armor", "spikes":
			return "armor"
	return ShipInterior.part_name(s.types[i]).to_lower()


## The words of the R row on a spacewalk: what R does here, or why it does not.
## A row with no key to press starts in capitals.
static func line(job: Dictionary, holding: bool) -> String:
	if job.is_empty():
		return ""
	var s: Node = job.ship
	var name := part_word(s, job.part)
	match job.why:
		"inside":
			return "INSIDE JOB   the %s is mended from within" % name.to_upper()
		"hot":
			return "TOO HOT OUT HERE   leave the sun or stay behind a shield"
		"fight":
			return "GONE   rebuild this %s after the fight" % name
		"material":
			return "GONE   rebuilding this %s needs material aboard" % name
		"moving":
			return "HOLD ON   the ship is boosting"
	if holding:
		return "%s the %s" % ["rebuilding" if s.ghost[job.part] else "mending", name]
	if s.ghost[job.part]:
		return "rebuild the %s (costs parts)" % name
	return "mend the %s   %d %%" % [name, roundi(100.0 * s.hp[job.part] / maxf(s.max_hp[job.part], 1.0))]
