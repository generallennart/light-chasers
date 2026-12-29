class_name GunCut
extends RefCounted
## A person at a gunner's laser cuts ore (vision, 24 Dec, specs/crew-line-plan.md):
## something to do for a crew on a mining trip. A bolt works on the very piece
## it hits, so the bright ones pay and the grey ones only lie in the way (QA 24
## Dec: a button held down at the middle of the rock was a chore); the ship's own collector brings the ore in, as with a mining
## laser. Never the pilot's own laser, never a bot, never another kind of gun,
## and not while the pilot has mining switched off (N).

const BATTERY := 0.25   # of what a shot takes from the gun's battery: whoever cuts keeps it for a fight
static var SHARE := 1.0   # of one mining laser, for a whole seat that keeps hitting ore
const GREY := 0.3    # of that on a grey piece: aiming at the bright ones is the work


## Whether gun i is one that cuts.
static func cuts(s: Node, i: int) -> bool:
	return s.seat_of[i] != "helm" and Defs.family(s.types[i]) == "laser" and s.hp[i] > 0.0 and not s.ghost[i]


static func guns(s: Node, seat: String) -> Array:
	return range(s.types.size()).filter(func(i): return s.seat_of[i] == seat and cuts(s, i))


## The rock with ore that lies nearest to ship s within a mining laser's reach,
## -1 = none. Every peer.
static func rock_near(arena: Node, s: Node) -> int:
	var econ = arena.economy
	if econ == null:
		return -1
	var best := -1
	var least := EconDefs.MINING_RANGE
	for i in mini(econ.rock_info.size(), arena.rocks.size()):
		var d: float = s.global_position.distance_to(arena.rocks[i][0]) - arena.rocks[i][1]
		if d < least and _ore(econ, s, i):
			least = d
			best = i
	return best


static func _ore(econ: Node, s: Node, i: int) -> bool:
	return econ.rock_info[i].amount > 0.01 and econ.asteroids.minable(i) and econ.same_sys(econ.sys_of(s), econ.rock_sys(i))


## Host: whether a shot of this seat along dir goes to cut ore. Such work is no
## fight: it must not put off repairs, the jump or the yard.
static func works(arena: Node, s: Node, i: int, dir: Vector3) -> bool:
	if arena.economy == null or not cuts(s, i) or arena.economy.mining_off.has(s.ship_id) or _person(arena, s.ship_id, s.seat_of[i]) == 0:
		return false
	var from: Vector3 = s.global_transform * s.cell_pos(i)
	for k in mini(arena.economy.rock_info.size(), arena.rocks.size()):
		var r: Array = arena.rocks[k]
		if from.distance_to(r[0]) - r[1] < EconDefs.MINING_RANGE and _ore(arena.economy, s, k) \
				and Geometry3D.segment_intersects_sphere(from, from + dir * (EconDefs.MINING_RANGE + 2.0 * float(r[1])), r[0], r[1]).size() > 0:
			return true
	return false


## Host: shot p met rock rk (a row of arena.rocks) at this point.
static func hit(arena: Node, p: Dictionary, rk: Array, at: Vector3) -> void:
	var econ = arena.economy
	var s = arena.ships.get(p.owner)
	if econ == null or s == null or not s.alive:
		return
	if p.seat == "helm":
		_tell_pilot(arena, s, rk)
		return
	if econ.mining_off.has(s.ship_id):
		return
	var who := _person(arena, s.ship_id, p.seat)
	if who == 0:
		return
	var same: Array = guns(s, p.seat)
	if not same.any(func(i): return Defs.MODULES[s.types[i]].weapon == p.weapon):
		return
	var k: int = arena.rocks.find_custom(func(r): return is_same(r, rk))
	if k < 0 or k >= econ.rock_info.size() or not _ore(econ, s, k) or s.global_position.distance_to(rk[0]) - rk[1] > EconDefs.MINING_RANGE:
		return
	var w: Dictionary = Defs.WEAPONS[p.weapon]
	# One seat's lasers together do SHARE, however many or big they are.
	var secs: float = w.charge / float(w.burst * w.get("barrels", 1)) / same.size()   # of the seat's work in this bolt
	econ.asteroids.chip(s, k, at, (p.vel as Vector3 - s.velocity).normalized(), SHARE * EconDefs.CUT_RATE * econ.gather_mult() * secs)
	s.set_meta("mined_t", econ.time + float(w.charge))   # the crew line says MINING, also while the gun reloads
	Skill.earn(arena, who, "station", Skill.PER_CUT * secs)


## Host: a pilot who shoots at ore in a ship without a mining laser gets one quiet
## line, once a ship: nothing else says why no ore comes (vision, 25 Dec).
## It names what does cut on this very ship, and says no more where nothing does.
const PILOT_LINE := "PILOT GUNS DO NOT CUT ORE"
static func pilot_line(s: Node) -> String:
	for i in s.types.size():
		if cuts(s, i) and s.is_online(i):
			return "%s: somebody at %s does" % [PILOT_LINE, str(s.seat_of[i]).to_upper().replace("GUN", "GUN ")]   # the seat, not the gun
	return PILOT_LINE


static func _tell_pilot(arena: Node, s: Node, rk: Array) -> void:
	if s.has_meta("ore_told") or s.count_alive("mining") > 0:
		return
	var who := _person(arena, s.ship_id, "helm")
	var k: int = arena.rocks.find_custom(func(r): return is_same(r, rk))
	if who == 0 or ShipSystems.in_fight(s, arena) or k < 0 or k >= arena.economy.rock_info.size() or not _ore(arena.economy, s, k):
		return
	s.set_meta("ore_told", true)
	arena.economy._tell(who, pilot_line(s))


## How far over (+) or under (-) the nose a bot pilot at a rock keeps it, so
## that the hull is not between a person's laser and the ore (QA 24 Dec: the
## gun reached it 60 of 95 s). 0 = nobody cuts by hand.
const RISE := 0.35   # sine of the angle
static func rise(arena: Node, s: Node) -> float:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.ship == s.ship_id and not c.seat in ["", "helm"] and BotBoard.person(c):
			var g := guns(s, c.seat)
			if not g.is_empty():
				return RISE if s.cell_pos(g[0]).y >= -0.1 else -RISE
	return 0.0


## The person at that seat, 0 = nobody or a bot.
static func _person(arena: Node, ship_id: int, seat: String) -> int:
	for p in arena.crew:
		var c: Dictionary = arena.crew[p]
		if c.ship == ship_id and c.seat == seat and BotBoard.person(c):
			return p
	return 0


## What the gunner's click is for at a rock, "" = the gun can't reach where it
## points: another line says why.
static func cue(arena: Node, s: Node, from: Vector3, dir: Vector3) -> String:
	if Clarity.gun_blocked():
		return ""
	for i in mini(arena.economy.rock_info.size(), arena.rocks.size()):
		var r: Array = arena.rocks[i]
		if from.distance_to(r[0]) - r[1] < EconDefs.MINING_RANGE and _ore(arena.economy, s, i) \
				and Geometry3D.segment_intersects_sphere(from, from + dir * (EconDefs.MINING_RANGE + 2.0 * float(r[1])), r[0], r[1]).size() > 0:
			return "[CLICK] cut ore: aim at the %s pieces" % ("dark" if Items.is_rare(arena.economy.rock_info[i].material) else "bright")
	return "aim at a rock near by to cut ore"


## For the bar of guns: whether a click cuts ore now. My own screen; looked up
## four times a second.
static var _said := false
static var _said_at := -1.0

static func offered(arena: Node, s: Node, seat: String) -> bool:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _said_at > 0.25 or now < _said_at:
		_said_at = now
		_said = false
		if arena.economy != null and seat != "helm" and not guns(s, seat).is_empty():
			var e: Array = arena.economy.view.snap.get("ships", {}).get(s.ship_id, []) if arena.economy.view != null else []
			_said = (e.size() < 8 or not e[7]) and rock_near(arena, s) >= 0
	return _said
