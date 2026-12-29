class_name NamesRest
extends RefCounted
## The name of what can hurt you, but does not where you are, rests after STANDS seconds
## on the screen (vision, 29 Dec: GLOWING NEBULA, HEAT BAND and STAR stood over a miner's
## rock for minutes). It is back at once when you move towards it, it moves or grows
## towards you, it hurts you, or with TAB. Only the name rests: the thing stays drawn.

const STANDS := 6.0        # s a name stands while nothing brings you nearer
const FADE := 0.6          # s it takes to go
const COMING := 300.0      # s: on its way to you is what gets here within this long
const CLOSING := 2.0       # m/s nearer each second: less is drifting beside a rock
const LOOKS := 24          # places looked at along the way
const ASKED_EVERY := 0.4   # s

static var _stood := {}    # name -> s it has stood since nothing brought it nearer
static var _asked := {}    # name -> [when, answer]
static var _was := {}      # label or region -> [when, metres to it, its radius]


static func clear() -> void:
	_stood.clear()
	_asked.clear()
	_was.clear()


## Does it rest at all? A way out, a place, a find or a sleeping star has a name of its own right.
static func can_rest(l: Label3D) -> bool:
	if not " · " in l.text or l.text.begins_with("JUMP") or l.text.begins_with("WORMHOLE") or l.text == PhenomenaArt.ORE_LINE:
		return false
	for m in ["compass", "label_zone", "label_within", "site", "reads_from", "first_out", "label_tab", "no_rest"]:
		if l.has_meta(m):
			return false
	return true   # also what hurts nobody: it greets you, TAB and the map have it after (vision, 29 Dec)


static func harms(l: Label3D) -> bool:
	return l.has_meta("star_reach") or l.has_meta("rest_r") or deadly(l) or Galaxy.HURTS.any(func(w: String) -> bool: return w in l.text.get_slice(" · ", 1))


static func deadly(l: Label3D) -> bool:
	return "kill" in l.text or "no way back" in l.text or "crush" in l.text


## How much of the name is there, 0 to 1. `dt` = s since the last call.
static func ink(name_of: String, coming: bool, dt: float) -> float:
	if coming:
		_stood[name_of] = 0.0
		return 1.0
	_stood[name_of] = float(_stood.get(name_of, 0.0)) + dt
	return clampf((STANDS + FADE - _stood[name_of]) / FADE, 0.0, 1.0)


## Is there a reason for it to stand, as last asked?
static func stands(name_of: String) -> bool:
	return bool(_asked.get(name_of, [0.0, false])[1])


## Does any of the things called `name_of` come nearer, or hurt already? Asked a few times a second.
static func coming(name_of: String, all: Array, g: Node, ship: Node3D, now: float) -> bool:
	var a: Array = _asked.get(name_of, [-10.0, true])
	if now - float(a[0]) < ASKED_EVERY and now >= float(a[0]):
		return a[1]
	var yes := false
	for l: Label3D in all:
		yes = region_comes(g.system(g.view_system), str(l.get_meta("region_f").kind), ship.global_position, ship.velocity, g.phenomena.clock() if g.phenomena else 0.0, now) if l.has_meta("region_f") else _body_comes(l, g, ship, now) or yes
		if yes:
			break
	_asked[name_of] = [now, yes]
	return yes


## A body: its middle and how far out it hurts. What kills on touch keeps its name as
## long as your ship could be in it within the seconds a warning takes.
static func _body_comes(l: Label3D, g: Node, ship: Node3D, now: float) -> bool:
	var mid: Vector3 = g._named_at(l)
	var r := l.global_position.distance_to(mid)   # its name stands just over it
	for m in ["star_reach", "rest_r"]:
		if l.has_meta(m):
			mid = (l.get_parent() as Node3D).global_position
			r = float(l.get_meta(m))
	var gap := ship.global_position.distance_to(mid) - r
	if not harms(l):   # only your own way there is a reason
		return _nearer(l, gap, now) and ship.velocity.length() > CLOSING
	return gap <= 0.0 or deadly(l) and gap < ship.boost_speed() * g.STAR_SOON or _nearer(l, gap, now)


## Measured, not reckoned: so a thing that moves or grows counts like a ship that flies.
static func _nearer(key: Variant, gap: float, now: float) -> bool:
	var was: Array = _was.get(key, [])
	_was[key] = [now, gap]
	if was.is_empty() or now - float(was[0]) <= 0.0 or now - float(was[0]) > 2.0:
		return false
	var v := (float(was[1]) - gap) / (now - float(was[0]))
	return v > CLOSING and gap / v < COMING


## Clouds, belts, arms and fields: any piece of that kind (one name stands for a whole
## bank). In it, on a course into it, or it comes over you by itself: the same places and
## clocks the game uses, looked at ahead of time.
static func region_comes(s: Dictionary, kind: String, world: Vector3, vel: Vector3, t: float, now: float) -> bool:
	var arm := WindArm.of(s)
	var at: Vector3 = world - (s.offset as Vector3)
	for f: Dictionary in s.features + ([arm] if not arm.is_empty() and not arm in s.features else []):
		if str(f.kind) != kind or Galaxy._in_region(f, Vector3.INF) == null:
			continue
		var far: float = at.distance_to(_middle(f, kind, t)) - float(f.radius)
		if _nearer(f.get("id", hash(str(f.kind) + str(f.pos) + str(f.get("phase", 0.0)))), far, now) and far > 0.0:
			return true
		var moves: bool = f.has("motion") or f.has("orbit") or f.has("arm") or f.has("gone_until")
		var secs := minf(COMING, 3.0 * float(f.radius) / maxf(1.0, vel.length()))
		if far > (vel.length() + 50.0) * COMING:
			continue
		var clock := WindArm.clock
		var hit := false
		for k in (LOOKS if moves or vel.length() > CLOSING else 1):
			var dt := (COMING if moves else secs) * pow(float(k) / LOOKS, 2.0)   # close by looked at closely
			WindArm.clock = clock + dt
			if Galaxy._in_region(f, at + vel * dt - _middle(f, kind, t + dt)):
				hit = true
				break
		WindArm.clock = clock
		if hit:
			return true
	return false


static func _middle(f: Dictionary, kind: String, t: float) -> Vector3:
	return Vector3.ZERO if kind in ["belt", "burn_ring"] or f.has("arm") else GalaxyGen.feature_pos(f, t)
