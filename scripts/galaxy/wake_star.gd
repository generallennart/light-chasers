class_name WakeStar
## Sleeping stars in a stellar nursery (specs/stellar-nursery-plan.md, vision 29 Dec:
## a trial first). Shots wake one: a count of COUNT s, then for BURN s the fog is
## gone within `light` m of it, sensors reach as far as anywhere, and whoever is in
## the light is seen by everyone in the system. Then the fog closes and it sleeps.
## The host decides when one wakes; all else follows from that one time (`t0`, in
## Phenomena.clock), so every machine has the same light at the same moment.

const TYPE := "nebula"
const N := 5
const R := 160.0            # m: the lump itself
const NEED := 360.0         # damage that wakes it (about 10 s of a Ranger's guns)
const FORGET := 30.0        # s after the last hit until it has forgotten them
const COUNT := 25.0         # s: the slowest ship, cold and nose against it, is 20 m off by then (--wake-off)
const COUNT_NEAR := 5000.0  # m: who is this near is told the count
const OPEN := 4.0           # s the light takes to spread
const BURN := 300.0         # s from the flare until the fog is back ...
const CLOSE := 40.0         # ... of which it closes, from the rim inward
const REST := 240.0
const BET_NEAR := 2500.0    # m: who comes this near reads the bet
const HOT := 0.35           # heat at the flare, when the dust gives way
const LAST := 0.23          # heat at its last second: its light still stands in a tenth of the dust (tools: --wake-guard)
const SHUT := 0.6           # s the last cracks take to close, and it is solid again
const ORDER := "get off it, awake it kills on touch"
const ASLEEP := -1.0e6
static var on := not "--no-wake" in OS.get_cmdline_user_args()
static var light := _num("--wake-light=", 16000.0)       # m (vision: fly 16 and 21 km)
static var shown := _num("--wake-shown=", INF)           # m: how far off who stands in it is seen


static func _num(key: String, or_else: float) -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(key):
			return float(a.trim_prefix(key))
	return or_else


## s.wake = [{at (local), t0, hurt, hit_t}]; the fog's features hold the same list,
## so that CloudShape itself has the holes. Same on every machine.
static func setup(s: Dictionary) -> void:
	if not on or str(s.type) != TYPE or not s.has("jumps"):
		return
	s["wake"] = []
	for at in places(s):
		s.wake.append({"at": at, "t0": -OPEN if s.wake.size() < _num("--wake-awake=", 0.0) else ASLEEP, "hurt": 0.0, "hit_t": -100.0})   # (dev: the first N shine from the start)
	for f in s.features:
		if CloudShape.is_cloud(f) and str(f.kind).begins_with("nebula_"):
			f["holes"] = s.wake


## In the fog, 1.6 lights apart; the first two by the straight way between two gates,
## the others where most ore lies; never by a gate or on an ore field.
static func places(s: Dictionary) -> Array:
	var gates: Array = s.jumps.values()
	var rad: float = GalaxyGen.radius_of(s)
	var step := rad / 27.0
	var free: Array = []
	for i in range(-22, 23):
		for j in range(-22, 23):
			var q := Vector3(i * step, 0, j * step)
			if q.length() < rad * 0.2 or q.length() > rad * 0.82 or gates.any(func(g): return q.distance_to(g) < 10000.0):
				continue
			if s.pockets.any(func(p): return q.distance_to(p.pos) < 1200.0) or not GalaxyGen.cloud_at(s, q):
				continue
			free.append(q)
	var ore: Array = s.pockets.filter(func(p): return GalaxyGen.cloud_at(s, p.pos))
	var out: Array = []
	while out.size() < N:
		var best := Vector3.INF
		var most := -1.0
		for q: Vector3 in free:
			if out.any(func(o): return q.distance_to(o) < 26000.0):
				continue
			var v := 0.0
			for p in ore:
				if q.distance_to(p.pos) < 16000.0 and not out.any(func(o): return (p.pos as Vector3).distance_to(o) < 16000.0):
					v += 3.0 if p.rich else 1.0
			if out.size() < 2:
				for a in gates.size():
					for b in range(a + 1, gates.size()):
						if Geometry3D.get_closest_point_to_segment(q, gates[a], gates[b]).distance_to(q) < 9000.0:
							v += 50.0
			if v > most:
				most = v
				best = q
		if best == Vector3.INF:
			break
		out.append(best)
	return out


## m the light reaches at time t (0 = asleep, counting or resting).
static func reach(w: Dictionary, t: float) -> float:
	var a := t - float(w.t0)
	if a <= 0.0 or a >= BURN:
		return 0.0
	return light * minf(smoothstep(0.0, OPEN, a), clampf((BURN - a) / CLOSE, 0.0, 1.0))


## How hot it glows, 0 asleep .. 1 awake: it warms while it counts, never at once.
static func heat(w: Dictionary, t: float) -> float:
	var a := t - float(w.t0)
	if a < -COUNT or a >= BURN + SHUT:
		return 0.0
	if a >= BURN:
		return LAST * (1.0 - (a - BURN) / SHUT)
	if a < 0.0:
		return HOT * smoothstep(-COUNT, 0.0, a)
	return minf(lerpf(HOT, 1.0, smoothstep(0.0, OPEN, a)), lerpf(LAST, 1.0, clampf((BURN - a) / CLOSE, 0.0, 1.0)))


## Awake it is a star like any other: who touches it burns up (vision and art, 29 Dec).
## Asleep and burnt out it is solid like a rock.
static func deadly(w: Dictionary, t: float) -> bool:
	return t >= float(w.t0) and t < float(w.t0) + BURN


static func deadly_body(ph: Node, b: Array) -> bool:
	return b.size() > 5 and b[3] == "sleeper" and deadly(ph.galaxy.system(int(b[4])).wake[int(b[5].wake)], ph.clock())


## Only a ship with a person aboard wakes one (vision, 29 Dec: bots not until people
## have flown a match with it).
static func may(arena: Node, ship: Node) -> bool:
	return ship != null and (ship.has_meta("test_helm") or ship.has_meta("dev_helm") or not arena.people_on(ship).is_empty())


static func in_hole(holes: Array, local: Vector3, t: float) -> bool:
	for w in holes:
		if float(w.t0) > ASLEEP and local.distance_to(w.at) < reach(w, t):
			return true
	return false


static func lit(s: Dictionary, local: Vector3, t: float) -> bool:
	return s.has("wake") and in_hole(s.wake, local, t)


static func lit_ship(g: Node, ship: Node) -> bool:
	var s: Dictionary = g.system(g.ship_system(ship))
	return lit(s, ship.global_position - s.offset, g.phenomena.clock())


## How much faster ore is cut where this ship is (V883 Orionis: an outburst drives the
## line where ice melts outward). 1 = as everywhere.
static var ore_k := _num("--wake-ore=", 2.0)
static func thaw(g: Node, ship: Node) -> float:
	return ore_k if g != null and g.phenomena != null and lit_ship(g, ship) else 1.0


static func sleeps(w: Dictionary, t: float) -> bool:
	return t > float(w.t0) + BURN + REST


static func counting(w: Dictionary, t: float) -> float:
	return maxf(0.0, float(w.t0) - t)


# --- Words ---------------------------------------------------------------------------

static func label(w: Dictionary, t: float) -> String:
	if counting(w, t) > 0.0:
		return "A STAR WAKES in %d s" % ceili(counting(w, t))
	if reach(w, t) > 0.0:
		return "AWAKE · %sfog back in %s" % ["kills on touch · " if deadly(w, t) else "", left(w, t)]
	return "SLEEPING STAR · solid · shots wake it for 5 minutes" if sleeps(w, t) else "BURNT OUT · solid · sleeps again in %s" % _min(float(w.t0) + BURN + REST - t)


## The star a shot at `pos` has hit, {} = none.
static func at(g: Node, sys: int, pos: Vector3) -> Dictionary:
	var s: Dictionary = g.system(sys)
	for w in s.get("wake", []):
		if (pos - s.offset).distance_to(w.at) < R + 30.0:
			return w
	return {}


## s this seat's guns take to wake one, all hits; 0 = they have no steady rate.
static func seconds(ship: Node, seat: String) -> float:
	var sum := 0.0
	for i in ship.types.size():
		if ship.hp[i] > 0.0 and ship.seat_of[i] == seat and ship.is_online(i) and Defs.MODULES[ship.types[i]].has("weapon"):
			sum += GunSum.dps(ship.types[i])
	return NEED / sum if sum > 0.0 else 0.0


## In place of the volley's line, for who shoots at one; "" = it does not sleep.
static func warms(w: Dictionary, t: float, secs: float) -> String:
	if counting(w, t) > 0.0:
		return "THE STAR WAKES"
	if not sleeps(w, t):
		return ""
	var k := clampf(float(w.hurt) / NEED, 0.0, 1.0)
	var n := maxi(1, ceili(secs))
	return "STAR WARMS · %d %%" % floori(k * 100.0) if secs <= 0.0 else "STAR WARMS · %d of %d s" % [floori(k * n), n]


static func left(w: Dictionary, t: float) -> String:
	return _min(float(w.t0) + BURN - t)


static func _min(secs: float) -> String:
	return "%d s" % ceili(secs) if secs < 60.0 else "%d min" % roundi(secs / 60.0)


## Its count, for every ship within COUNT_NEAR, whoever's shots woke it; "" = none.
static func count_line(g: Node, ship: Node) -> String:
	var s: Dictionary = g.system(g.ship_system(ship))
	var l := "" if not s.has("wake") else line(g, ship)
	return l if l.begins_with("A STAR WAKES") else ""


## The pilot's plate: the count near one that wakes, else the light it is in; "" = neither.
static func line(g: Node, ship: Node) -> String:
	var s: Dictionary = g.system(g.ship_system(ship))
	var t: float = g.phenomena.clock()
	var local: Vector3 = ship.global_position - s.get("offset", Vector3.ZERO)
	for w in s.get("wake", []):
		if counting(w, t) > 0.0 and local.distance_to(w.at) < COUNT_NEAR:
			return "A STAR WAKES in %d s · %s" % [ceili(counting(w, t)), ORDER if local.distance_to(w.at) < R + 500.0 else "awake it kills on touch"]
	for w in s.get("wake", []):
		if local.distance_to(w.at) < reach(w, t):
			return "STARLIGHT · the fog comes back in %s" % left(w, t) if t - float(w.t0) > BURN - CLOSE else "STARLIGHT · ore is cut %s, everybody sees you" % times()
	# The bet, before the first shot: what it gives, for how long, and its price.
	for w in s.get("wake", []):
		if sleeps(w, t) and local.distance_to(w.at) < BET_NEAR:
			return "SLEEPING STAR · shots wake it: ore cut %s for 5 min · every team sees you there" % times()   # (one row beside the globe at 1280: at most 90 letters)
	return ""


static func times() -> String:
	return "twice as fast" if ore_k == 2.0 else "%s times as fast" % String.num(ore_k, 1).trim_suffix(".0")


# --- Host ------------------------------------------------------------------------------

static func hit(ph: Node, sys: int, i: int, damage: float) -> void:
	var w: Dictionary = ph.galaxy.system(sys).wake[i]
	var t: float = ph.clock()
	if not sleeps(w, t):
		return
	if t - float(w.hit_t) > FORGET:
		w.hurt = 0.0
	w.hit_t = t
	w.hurt = float(w.hurt) + damage
	ph.warm_rpc.rpc(sys, i, w.hurt)
	if float(w.hurt) < NEED:
		return
	w.hurt = 0.0
	ph.wake_rpc.rpc(sys, i, t + COUNT)
	ph.arena.log_event("star_woken", {"system": ph.galaxy.system(sys).name, "star": i})


## Once, at the flare: all in the system are told.
static func step(ph: Node, s: Dictionary, t: float) -> void:
	for w in s.get("wake", []):
		if float(w.t0) <= ASLEEP or t < float(w.t0) or float(w.get("told", ASLEEP)) == float(w.t0):
			continue
		w["told"] = w.t0
		ph._announce(s, "STARLIGHT", "A star has woken for 5 minutes: ore in its light is cut %s, and all see who is there" % times())
