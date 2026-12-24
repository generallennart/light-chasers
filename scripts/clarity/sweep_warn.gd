class_name SweepWarn
## A beam that sweeps round a system (a microquasar's jet, a pulsar's beam):
## when it will reach your ship, and which way leads out of its path.
## Vision 23 Dec (specs/unnamed-hazards-plan.md): a thing that kills without
## a name is the worst clarity fault. World label, map word and swept path,
## and a warning with the arrow family's mark. Rank of the arrows by what
## they cost you: kills (JET), burns, slows (CLEAR WAY); one at a time.
##
## Geometry only: the rules stay in Phenomena (jets) and Galaxy (pulsar).

const WARN_MIN := 15.0      # s ahead at least (a slow ship gets more)
const WARN_MAX := 60.0      # enough for the slowest preset (design audit)
const PULSAR_MAX := 12.0    # it comes every 20 s and takes shields only: no standing alarm
const REACT := 5.0          # s to read it and turn
const KEEP := 60.0          # m past the deadly edge before it counts as clear
const STILL := 60.0         # m more before a shown warning goes (no flicker)
const STEP := 0.5           # s between looks along your course
const EVERY := 0.1          # s between updates
const TURN := 2.1           # rad: a nose lying along the path and a bit more
const AIM := 400.0          # m past the edge where the mark stands
const PULSAR_IN := 150.0    # m from the star where the strip begins

const JET_LINE := "JET · destroys any ship it touches"
const PULSAR_LINE := "PULSAR BEAM · strips shields, stops cruise"
const SHEATH_LINE := "JET · burns shields off, get away from the beam"
const NAME := {"jet": "JET", "pulsar": "PULSAR BEAM"}

static var active := false
static var kind := ""
static var eta := INF               # s until it is on you (0 = now)
static var point := Vector3.ZERO    # world: the way out
static var sheath := false          # shields burning in a jet's hot sheath or end lobe
static var _side := 0.0
static var _next := 0.0
static var _at := 0.0               # clock when eta was measured


static func clear() -> void:
	active = false
	sheath = false
	kind = ""
	eta = INF
	_side = 0.0


## One jet seen from a local point: [m off its cone (+ = outside), s until it
## comes round, unit vector off the cone outward, half its width in s].
static func jet_look(s: Dictionary, k: int, local: Vector3, clock: float, half: float) -> Array:
	var d := maxf(local.length(), 1.0)
	var f := PhenomenaArt._jet_frame(s)
	var sg := 1.0 if k == 0 else -1.0
	var u := local / d * sg
	var ct := clampf(u.dot(f[0]), -1.0, 1.0)
	var st := maxf(sqrt(1.0 - ct * ct), 0.001)
	var off := d * (acos(ct) - Phenomena.JET_CONE)
	var now := TAU * clock / Phenomena.JET_PERIOD + float(s.id) - PhenomenaArt.JET_LAG * d / GalaxyGen.radius_of(s)
	var wait := fposmod(atan2(u.dot(f[2]), u.dot(f[1])) - now, TAU) / TAU * Phenomena.JET_PERIOD
	# Off the middle it meets the beam's rounder side: a shorter chord.
	var wide := sqrt(maxf(half * half - off * off, 0.0)) / (d * sin(Phenomena.JET_CONE)) / TAU * Phenomena.JET_PERIOD
	return [off, wait, (u * ct - f[0]).normalized() * sg, wide]


## The pulsar's two beams: [m above the plane, s until the next comes round, up, half
## its width in s].
static func pulsar_look(local: Vector3, clock: float) -> Array:
	var r := maxf(Vector2(local.x, local.z).length(), 1.0)
	var p: float = Phenomena.PULSAR_PERIOD
	var wait := fposmod(atan2(local.z, local.x) - TAU * fmod(clock / p, 1.0), PI) / TAU * p
	return [local.y, wait, Vector3.UP, Phenomena.pulsar_half(r).x / r / TAU * p]


## The first beam that will be on a ship holding this course within `ahead` s:
## {} or {kind, k, eta, off, out, edge}. `edge` = how far off the middle of the
## swept path it still reaches.
static func next_hit(s: Dictionary, local: Vector3, vel: Vector3, radius: float, clock: float, ahead: float, extra := 0.0) -> Dictionary:
	var fx: Array = SystemTypes.T.get(str(s.get("type", "")), {}).get("effects", [])
	var beams: Array = []
	if "jets" in fx:
		beams = [["jet", 0], ["jet", 1]]
	elif str(s.get("type", "")) == "pulsar":
		beams = [["pulsar", 0]]
	var best := {}
	for b in beams:
		var edge: float = Phenomena.JET_RADIUS + radius if b[0] == "jet" else Phenomena.pulsar_half(Vector2(local.x, local.z).length()).y
		var period: float = Phenomena.JET_PERIOD if b[0] == "jet" else Phenomena.PULSAR_BEAT
		var look := func(t: float) -> Array:   # [off, s to it (signed), out, half width]
			var p := local + vel * t
			var l: Array = jet_look(s, b[1], p, clock + t, edge) if b[0] == "jet" else pulsar_look(p, clock + t)
			if l[1] > period * 0.5:
				l[1] -= period
			return l
		var here: Array = look.call(0.0)
		var prev: float = here[1]
		var hit_t := -1.0
		var then: Array = here
		if absf(here[1]) <= here[3]:
			hit_t = 0.0
		var t := STEP
		while hit_t < 0.0 and t <= ahead + STEP:
			var l: Array = look.call(t)
			# It comes round between two looks: find the moment (a fast ship
			# crosses the thin path well inside one step).
			if prev >= 0.0 and l[1] < 0.0 and prev - float(l[1]) < period * 0.5:
				var lo := t - STEP
				var hi := t
				for i in 12:
					var m := (lo + hi) * 0.5
					if float(look.call(m)[1]) >= 0.0:
						lo = m
					else:
						hi = m
				then = look.call(hi)
				if _reaches(then, b[0], local + vel * hi, edge, extra):
					hit_t = maxf(hi - float(then[3]), 0.0)
			prev = l[1]
			t += STEP
		if hit_t < 0.0 or hit_t > ahead or hit_t >= float(best.get("eta", INF)) or not _reaches(then, b[0], local + vel * hit_t, edge, extra):
			continue
		# The way out is measured from where the ship is now.
		best = {"kind": b[0], "k": b[1], "eta": hit_t, "off": here[0], "out": here[2], "edge": edge}
	return best


static func _reaches(l: Array, k: String, at: Vector3, edge: float, extra: float) -> bool:
	if k == "pulsar":   # a fan: higher the farther out
		edge = Phenomena.pulsar_half(Vector2(at.x, at.z).length()).y
	return absf(float(l[0])) < edge + KEEP + extra and (k == "jet" or Vector2(at.x, at.z).length() > PULSAR_IN)


## Seconds a ship needs to leave the middle of a swept path from rest: turn
## the nose out (up to TURN), stop turning, then fly ahead up to its top speed (ships have next
## to no side thrust, Defs.RCS_FLOOR).
static func time_out(edge: float, accel: float, turn := Vector2(1.0, 4.0)) -> float:
	var way := edge + KEEP
	var top := Defs.PILOT_SPEED_FRAC * accel / Defs.DAMPING
	var run := top * top / (2.0 * accel)   # m until it is at its top speed
	var fly := sqrt(2.0 * way / accel) if run >= way else top / accel + (way - run) / top
	return TURN / turn.x + 2.0 * turn.x / turn.y + fly


static func ahead_for(edge: float, accel: float, turn := Vector2(1.0, 4.0)) -> float:
	return clampf(time_out(edge, accel, turn) + REACT, WARN_MIN, WARN_MAX)


## [forward push in m/s^2, turn limits]. From the parts, not fwd_accel: that
## one is only worked out on the host.
static func power(ship: Node) -> Array:
	var by: Dictionary = ship.thrust_by_dir()
	var mass := maxf(float(ship.total_cells), 1.0)
	var fwd: float = float(by.get(Vector3i(0, 0, -1), 0.0)) * 6.0 / mass
	return [maxf(fwd, Defs.DRIFT_ACCEL), ship.turn_limits(ship.turn_thrusters(), mass)]


## In a jet's hot sheath or end lobe now (shields burn there, Phenomena).
static func in_sheath(g, s: Dictionary, local: Vector3) -> bool:
	if not "jets" in SystemTypes.T.get(str(s.get("type", "")), {}).get("effects", []):
		return false
	var rr := GalaxyGen.radius_of(s)
	var d := local.length()
	for k in 2:
		var jd := PhenomenaArt.jet_dir_at(s, g.phenomena.clock(), d / rr, k)
		var along := local.dot(jd)
		if along > 0.0 and (local - jd * along).length() < Phenomena.JET_RADIUS * Phenomena.JET_SHEATH:
			return true
		if local.distance_to(PhenomenaArt.jet_dir_at(s, g.phenomena.clock(), 0.92, k) * rr * 0.92) < Phenomena.JET_LOBE_R:
			return true
	return false


static func update(g, ship: Node, force := false) -> void:
	if g == null or g.get("phenomena") == null or ship == null or not ship.alive or ship.get("stowed"):
		clear()
		return
	var clock: float = g.phenomena.clock()
	if not force and clock < _next and clock > _next - 1.0:
		return
	_next = clock + EVERY
	var s: Dictionary = g.system(g.ship_system(ship))
	if s.is_empty():
		clear()
		return
	var local: Vector3 = ship.global_position - s.offset
	sheath = in_sheath(g, s, local)
	var pw := power(ship)
	var jet: bool = "jets" in SystemTypes.T.get(str(s.type), {}).get("effects", [])
	var edge: float = Phenomena.JET_RADIUS + ship.radius if jet else Phenomena.pulsar_half(Vector2(local.x, local.z).length()).y
	var ahead := ahead_for(edge, pw[0], pw[1])
	if not jet:
		ahead = minf(ahead, PULSAR_MAX)
	var h := next_hit(s, local, ship.velocity, ship.radius, clock, ahead + (1.0 if active else 0.0), STILL if active else 0.0)
	# The pulsar takes shields and cruise: with neither up there is nothing to
	# lose and nothing to say.
	if h.is_empty() or (h.kind == "pulsar" and float(ship.shield_hp) <= 0.0 and int(ship.get("cruise_state")) != 2):
		active = false
		kind = ""
		eta = INF
		_side = 0.0
		return
	if not active or kind != h.kind or _side == 0.0:
		# The side you are on, or already drifting to; it does not change
		# while the warning stands.
		var lean: float = float(h.off) + ship.velocity.dot(h.out) * 3.0
		_side = 1.0 if lean >= 0.0 else -1.0
	active = true
	kind = h.kind
	eta = h.eta
	_at = clock
	point = ship.global_position + (h.out as Vector3) * (_side * (float(h.edge) + AIM) - float(h.off))


## Words on the arrow: the way out and the one clock.
static func plate() -> String:
	if kind == "pulsar":
		return "ABOVE THE BEAM" if _side > 0.0 else "BELOW THE BEAM"
	return "AWAY FROM THE JET"


## The where-you-are line ("" = nothing to say).
static func line() -> String:
	if active:
		var t := "now" if eta < 0.5 else "in %d s" % ceili(eta)
		return ("PULSAR BEAM · here %s · strips shields, stops cruise" if kind == "pulsar" else "JET · here %s · destroys any ship it touches") % t
	return SHEATH_LINE if sheath else ""
