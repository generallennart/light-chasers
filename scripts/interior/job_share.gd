class_name JobShare
extends RefCounted
## Two people on foot, two jobs (vision, 28 Dec, specs/idle-gunner-plan.md): the
## nearer one gets the nearer job, and nobody is led to a job somebody else is
## led to while another one is open. Every screen works it out from the same
## places, so all agree without a word over the network.

const LOOK := 0.25       # s between two looks
const SEATED := 1000.0   # who sits gets only what nobody on foot is led to
const OWN_ROOM := 400.0  # fire, hole or boarder in a person's own room is theirs, whatever else is open
const ONE_FLIES := 200.0 # of two on foot one flies, before the second fire (vision, 28 Dec): both plates sent them there, and nobody went to the reactor's door
const DOOR_JOB := -(1 << 40)   # no person's number reaches it: job = this - the part behind the door
const DOOR_FIRST := 350.0   # a boarder at the reactor's or cockpit's door never waits (vision, 29 Dec)
const FIRE_FIRST := 300.0   # ... but a fire at the reactor or beside the cockpit goes before that (vision, 29 Dec)
const TAKEN := 10000.0   # a job a friend is led to comes after all others

var given := {}          # job -> the friend who is led to it (never you)
var urgent := {}         # fires that go before flying: job -> where, in words
var _had := {}           # person -> job, also you: a step does not swap two people
var _at := -1.0


## Friends on foot aboard ship s with their hands free, not me.
static func hands(arena: Node, s: Node, me: int) -> Array:
	var out := []
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if p == me or c.team != s.team or int(c.get("walk", 0)) != s.ship_id or c.get("seat", "") != "" or c.get("dead", 0.0) > 0.0 \
				or c.get("away", false) or c.get("designing", false) or int(c.get("carry", 0)) > 0 or not c.get("item", {}).get("kind", "") in ["", "extinguisher"] \
				or not arena.avatar_pos.has(p) or arena.person_stun(p) > 0.0 or float(c.get("hp", Defs.CREW_HP)) < 0.4 * Defs.CREW_HP:
			continue
		out.append(p)
	return out


## found: job -> [cost for me, kind, deck, tile or exact place] as the arrow has
## it. Fills `given`. deck_way: metres a ladder trip counts.
## seated: gunners without a shot, who come after everybody on foot (IdleGun).
func look(arena: Node, s: Node, me: int, here: Vector3, found: Dictionary, now: float, deck_way: float, stick: float, seated: Array = []) -> void:
	if now - _at < LOOK and now >= _at:
		return
	_at = now
	var mates := hands(arena, s, me)
	if BaseRaid.on(arena, s, s.team):
		mates.erase(BaseRaid.flier(arena, s))   # goes to the ship at the dock
	urgent = {}
	for job in found:
		if found[job][1] == "FIRE" and found[job][3] is Vector3i:
			var word := fire_first(s, found[job][3])
			if word != "":
				urgent[job] = word
	given = {}
	if seated.is_empty() and (mates.is_empty() or found.size() < 2):
		_had = {}
		return
	var way := func(from: Vector3, to: Variant) -> float:
		var c: Vector3 = to if to is Vector3 else ShipInterior.tile_center(to)
		return c.distance_to(from) + absf(ShipInterior.tile_of(c).y - ShipInterior.tile_of(from).y) * deck_way
	var cut: bool = not ShipInterior.severed_tiles(s).is_empty()
	var pairs := []   # [cost, person, job]
	var all := [me] + mates
	for p in seated:
		if not p in all:
			all.append(p)
	for p in all:
		var at: Vector3 = here if p == me else ShipInterior.tile_center(ShipInterior.seat_tile(s, arena.crew[p].seat)) if p in seated else arena.avatar_pos[p][1]
		var reach: Dictionary = ShipInterior.reachable(s, ShipInterior.tile_of(at)) if cut and p != me else {}
		for job in found:
			var f: Array = found[job]
			var t: Vector3i = f[3] if f[3] is Vector3i else ShipInterior.tile_of(f[3])
			if not reach.is_empty() and not reach.has(t):
				continue
			# What the job is worth is the same for all, only the way differs.
			var cost: float = f[0] - way.call(here, f[3]) + way.call(at, f[3]) + (SEATED if p in seated else 0.0)
			if f[1] in ["FIRE", "HULL BREACH", "BOARDER"] and int(job) > DOOR_JOB / 2 and Hazards.same_room(s, ShipInterior.tile_of(at), t):
				cost -= OWN_ROOM
			elif int(job) <= DOOR_JOB / 2:
				cost -= DOOR_FIRST
			elif urgent.has(job):
				cost -= FIRE_FIRST
			elif f[1] == "COCKPIT" and not found.has(DOOR_JOB - int(job)):   # a boarder at its door: who stops them flies
				cost -= ONE_FLIES
			pairs.append([cost - (stick if _had.get(p, null) == job else 0.0), p, job])
	pairs.sort_custom(func(a, b): return a[0] < b[0] if absf(a[0] - b[0]) > 0.01 else a[1] < b[1] if a[1] != b[1] else a[2] < b[2])
	_had = {}
	var gone := {}
	for q: Array in pairs:
		if _had.has(q[1]) or gone.has(q[2]):
			continue
		_had[q[1]] = q[2]
		gone[q[2]] = true
		if q[1] != me:
			given[q[2]] = q[1]


## A fire that takes the ship with it: where it burns, "" = any other. Beside the
## cockpit = in it, or one doorway from it.
static func fire_first(s: Node, t: Vector3i) -> String:
	var tiles := ShipInterior.tiles(s)
	var on: Array = tiles.get(t, [])
	if on.is_empty():
		return ""
	if Defs.family(s.types[on[0]]) == "reactor":
		return "in the %s room" % ShipInterior.part_name(s.types[on[0]]).to_lower()
	var helm := ShipInterior.seat_part(s, "helm")
	for q: Vector3i in tiles:
		if not helm in tiles[q]:
			continue
		if Hazards.same_room(s, t, q):
			return "in the cockpit"
		for d: Vector3i in ShipInterior.NEIGHBOURS:
			if d.y == 0 and ShipInterior.walkable(s, q + d) and ShipInterior.connected(s, q, q + d) and Hazards.same_room(s, t, q + d):
				return "beside the cockpit"
	return ""


## Who is led to that job, 0 = nobody but maybe you.
func whose(job: int) -> int:
	return int(given.get(job, 0))


func has_job(p: int) -> bool:
	return _had.has(p)


func job_of(p: int) -> int:
	return int(_had.get(p, 0))


static var _helms := {}   # ship id -> the share that says who flies next


## Who goes to the empty cockpit of ship s: the one on foot whom the arrow leads
## there, with nobody on foot the one whose seat lies nearest. 0 = nobody can, or
## somebody flies. The same on every screen; `over`: the crew overlay, for prices.
static func who_flies(arena: Node, s: Node, over: Control) -> int:
	var i := ShipInterior.seat_part(s, "helm")
	if i < 0 or s.hp[i] <= 0.0 or arena.seat_taken(s.ship_id, "helm"):
		_helms.erase(s.ship_id)
		return 0
	var goal := ShipInterior.seat_tile(s, "helm")
	var reach := ShipInterior.reachable(s, goal)
	var way := func(t: Vector3i) -> float:
		return ShipInterior.tile_center(t).distance_to(ShipInterior.tile_center(goal)) + absf(t.y - goal.y) * over.DECK_WAY
	var walkers := hands(arena, s, 0).filter(func(p): return not BotBoard.is_bot(arena, p) and reach.has(ShipInterior.tile_of(arena.avatar_pos[p][1])))
	if walkers.size() == 1:
		return walkers[0]
	if not walkers.is_empty():
		var here: Vector3 = arena.avatar_pos[walkers[0]][1]
		var found := IdleGun.jobs(s, ShipInterior.tile_of(here), over)
		for q in found:
			if found[q][1] == "BROKEN":
				found[q][0] += 1000.0   # everybody flies first, as the arrow has it
		found[i] = [way.call(ShipInterior.tile_of(here)) + over.WORTH["COCKPIT"], "COCKPIT", goal.y, goal]
		if not _helms.has(s.ship_id):
			_helms[s.ship_id] = JobShare.new()
		var share: JobShare = _helms[s.ship_id]
		share.look(arena, s, walkers[0], here, found, Defs.game_time(), over.DECK_WAY, over.STICK)
		for p in walkers:
			if share.has_job(p) and share.job_of(p) == i:
				return p
		walkers.sort_custom(func(a, b): return way.call(ShipInterior.tile_of(arena.avatar_pos[a][1])) < way.call(ShipInterior.tile_of(arena.avatar_pos[b][1])))
		return walkers[0]
	var best := 0
	var best_d := INF
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.team != s.team or int(c.get("ship", 0)) != s.ship_id or str(c.get("seat", "")) in ["", "helm"] or c.get("dead", 0.0) > 0.0 \
				or c.get("away", false) or c.get("designing", false) or arena.person_stun(p) > 0.0 or BotBoard.is_bot(arena, p):
			continue
		var at := ShipInterior.seat_tile(s, c.seat)
		var d: float = way.call(at)
		if reach.has(at) and (d < best_d - 0.01 or d < best_d + 0.01 and p < best):
			best_d = d
			best = p
	return best
