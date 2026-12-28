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


## The words for one person on foot at `from`, "" = say the room.
func words(peer: int, s: Node, from: Vector3i, carries: bool, now: float) -> String:
	var far := steps(s, from)
	var was: Dictionary = _seen.get(peer, {})
	var is_now := {}
	var best := ""
	var best_way := 9999
	var all := goals(s, carries)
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
		if e[0] - e[1] >= STEPS and now - e[2] <= STAYS and way < best_way:
			best = all[key][0]
			best_way = way
	_seen[peer] = is_now
	return best


func forget(peer: int) -> void:
	_seen.erase(peer)
