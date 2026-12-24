class_name FixHold
## What R (fix) works on inside a ship, for the host, the row, the pose and the
## light alike, and vision's rule of 24 December: one hold, one job. When the
## job a hold began is done, that hold does nothing more until R is let go.
##
## A job is [kind, key]: fire / breach [tile], charge / part [part],
## door [edge], probe [hack], array [part].

const Interior := preload("res://scripts/interior/interior.gd")


## The job R does from here, or []. `part` = what the one who holds R works on
## (Interior.work_target), -1 for none.
static func job(s: Node, local: Vector3, yaw: float, ours: bool, part: int) -> Array:
	if part >= s.cells.size() or part >= 0 and not Interior.in_reach(s, local, part):
		part = -1
	if ours:
		var hz := Hazards.at_hand(s, local, yaw)
		if not hz.is_empty():
			return [hz.kind, hz.tile]
	elif part >= 0 and s.types[part] == "charge" and s.hp[part] > 0.0:
		return ["charge", part]
	var j := Interior.fix_job(s, local, yaw, ours)
	if j.has("door"):
		return ["door", j.door]
	if ours:
		var held := ShipSystems.crew_job(s, local)
		if not held.is_empty():
			return held
	return ["part", part] if part >= 0 else []


## Nothing left to do on that job.
static func over(s: Node, j: Array, ours: bool) -> bool:
	match j[0]:
		"fire":
			return not s.fires.has(j[1])
		"breach":
			return float(s.breaches.get(j[1], 1.0)) >= 1.0
		"door":
			var state: int = s.doors.get(j[1], Interior.DOOR_OPEN)
			return state == Interior.DOOR_OPEN or (state == Interior.DOOR_CLOSED and float(s.door_work.get(j[1], [0, false])[0]) <= 0.0 if ours else state != Interior.DOOR_CLOSED)
		"probe":
			return not s.hacks.has(j[1])
		"array":
			return not s.array_locked and s.array_heat <= 30.0
	if j[1] >= s.cells.size():
		return true
	return s.hp[j[1]] / s.max_hp[j[1]] >= Interior.REPAIRED_FRAC if ours else s.hp[j[1]] <= 0.0


## One tick of holding R. `hold` counts the presses: a new number is a new
## press. `mem` remembers this person's hold ({hold, ship, job, done}). The job
## to do now, or [].
static func step(mem: Dictionary, hold: int, s: Node, local: Vector3, yaw: float, ours: bool, part: int) -> Array:
	if mem.get("hold", -1) != hold:
		mem.clear()
		mem.merge({"hold": hold, "ship": s.ship_id, "job": [], "done": false})
	if mem.done:
		return []
	var now := job(s, local, yaw, ours, part)
	if not mem.job.is_empty() and mem.ship == s.ship_id and over(s, mem.job, ours):
		# The flames beside it are still the same fire.
		if mem.job[0] != "fire" or now.is_empty() or now[0] != "fire":
			mem.done = true
			return []
	if not now.is_empty():
		mem.job = now
		mem.ship = s.ship_id
	return now
