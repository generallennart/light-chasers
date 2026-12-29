class_name CrewDoing
extends RefCounted
## What another person aboard is on the way to: "TO THE FIRE" on their chip in
## CREW ABOARD (specs/late-fight.md). Two people aboard both got up for one
## fire, or neither did. Vision's condition (25 Dec): true or absent. So it is
## never read from where their arrow points, only from their feet: the words
## stand while their way to it, over doors and ladders, really gets shorter, and
## go STAYS seconds after it last did.

const STAYS := 3.0    # seconds after the last step toward it
const STEPS := 2      # tiles nearer before it is said: one step is no plan
const LOW := 0.5      # a part with less than this share in store wants a battery

var _seen := {}       # peer -> {key: [steps when they turned to it, nearest since, when last nearer]}


## Steps from `from` to every tile a crew member can walk to.
static func steps(s: Node, from: Vector3i) -> Dictionary:
	var far := {from: 0}
	var todo: Array[Vector3i] = [from]
	var at := 0
	while at < todo.size():
		var t := todo[at]
		at += 1
		for d: Vector3i in ShipInterior.NEIGHBOURS:
			var n := t + d
			if not far.has(n) and ShipInterior.walkable(s, n) and ShipInterior.connected(s, t, n):
				far[n] = far[t] + 1
				todo.append(n)
	return far


## All there is to go to: {key: [words, tiles]}. Read from the ship itself,
## which every peer has.
static func goals(s: Node, carries: bool) -> Dictionary:
	var out := {}
	var tiles: Dictionary = ShipInterior.tiles(s)
	if BoarderNeeds.helm_first(s.arena_node, s):   # nobody flies: whoever goes says so
		_add(out, "helm", "TO THE " + Clarity.brain_word(s), ShipInterior.seat_tile(s, "helm"))
	for t: Vector3i in s.fires:
		_add(out, "fire", "TO THE FIRE", t)
	for t: Vector3i in s.breaches:
		_add(out, "breach", "TO THE BREACH", t)
	for t: Vector3i in tiles:
		if (tiles[t] as Array).is_empty():
			continue
		var i: int = tiles[t][0]
		if s.ghost[i] or ShipInterior.is_structure(s.types[i]) or Defs.family(s.types[i]) in ["hull", "armor"]:
			continue
		if s.hp[i] <= 0.0 and not s.part_gone(i):
			_add(out, "part %d" % i, "TO THE REPAIR", t)
		elif carries and s.hp[i] > 0.0 and Supply.kind(s.types[i]) == "energy" and s.store_max[i] > 0.0 and s.store[i] < s.store_max[i] * LOW:
			_add(out, "store %d" % i, "BRINGS A BATTERY", t)
	return out


static func _add(out: Dictionary, key: String, words: String, t: Vector3i) -> void:
	if not out.has(key):
		out[key] = [words, []]
	out[key][1].append(t)


## The job that person's own arrow and plate give them: [key, words, tiles], [] =
## none known here. On foot the arrow's own sharing, at a seat who flies next:
## both screens work it out alike (JobShare).
static func told(arena: Node, s: Node, over: Control, me: Dictionary, peer: int) -> Array:
	if over == null:
		return []
	var helm := ShipInterior.seat_part(s, "helm")
	if int(me.get("walk", 0)) != s.ship_id:
		return ["cockpit", "TO THE COCKPIT", [ShipInterior.seat_tile(s, "helm")]] if over._cockpit_empty(s) and JobShare.who_flies(arena, s, over) == peer else []
	var job: int = over.share.job_of(peer)
	if not over.share.has_job(peer):
		if over.jobs.size() != 1:
			return []
		job = over.jobs.keys()[0]   # one job aboard is shared out to nobody: every arrow leads there
	if job == over.door_job and job != 0:
		return ["door", "TO THE BOARDER", ShipInterior.door_tiles(over._door_seen[0]) if not over._door_seen.is_empty() else []]
	if not over.jobs.has(job):
		return []
	match str(over.jobs[job][1]):
		"COCKPIT": return ["cockpit", "TO THE COCKPIT", [ShipInterior.seat_tile(s, "helm")]] if job == helm else []
		"FIRE": return ["fire", "", []]
		"HULL BREACH": return ["breach", "", []]
		"BROKEN": return ["part %d" % job, "", []]
	return []


## The words for one person on foot at `from`, "" = say the room. Of two things
## that get nearer, the one they were told (vision, 29 Dec: "TO THE FIRE" on the
## chip, "go to the cockpit" on that friend's own plate).
func words(peer: int, s: Node, from: Vector3i, carries: bool, now: float, order: Array = []) -> String:
	var far := steps(s, from)
	var was: Dictionary = _seen.get(peer, {})
	var is_now := {}
	var best := ""
	var best_way := 9999
	var all := goals(s, carries)
	var mine: String = order[0] if not order.is_empty() else ""
	if mine != "" and not all.has(mine) and not order[2].is_empty():
		all[mine] = [order[1], order[2]]
	for key: String in all:
		var way := 9999
		for t: Vector3i in all[key][1]:
			way = mini(way, far.get(t, 9999))
			for d: Vector3i in ShipInterior.NEIGHBOURS:   # a thruster is mended from beside it
				way = mini(way, far.get(t + d, 9999))
		if way == 9999:
			continue
		var e: Array = was.get(key, [way, way, -INF])
		if way < e[1]:
			e = [e[0], way, now]
		elif now - e[2] > STAYS or way > e[1] + 1:
			e = [way, way, -INF]   # turned away, or stood still: from here on anew
		is_now[key] = e
		if e[0] - e[1] >= STEPS and now - e[2] <= STAYS and (way < best_way or key == mine):
			best = all[key][0]
			best_way = -1 if key == mine else way
	_seen[peer] = is_now
	return best


func forget(peer: int) -> void:
	_seen.erase(peer)
