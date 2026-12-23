class_name ShadeWay
## SHADE (vision plan PASS 23 Dec, specs/shade-arrow-plan.md): a blast from the
## star is coming (flare, nova, giant eruption: Phenomena.BLASTS). Everyone
## aboard reads on the plate when it is here and what helps THIS ship; the
## pilot also gets the way mark to the nearest shade, but only while the ship
## can still get there in time: an arrow to a place out of reach is a lie.
## Shows in a fight too (the star does not wait). Arrow rank by what it costs
## you: kills (JET), burns (SHADE), slows (CLEAR WAY); one at a time.
##
## Geometry only: what shades, what the blast does and its clock are
## Phenomena's (shelter_for, in_shadow, flare_due).

const EVERY := 1.0          # s between looks for a shelter
const LOOK := 0.2           # s between looks at the shadow line
const REACT := 3.0          # s to read it
const SPARE := 5.0          # s it must be there before the blast (to show the arrow)
const DROP := 2.0           # s too late before a shown arrow goes (no flicker)
const BETTER := 0.6         # another shelter takes over only this much quicker
const ROUTE_M := 2500.0     # nearer than this it is flown straight
const NEXT_M := 300.0
const EDGE := 0.6
const HAND_M := 200.0       # the last bit to a rock's narrow shade is flown without cruise
const NEAR_M := 1500.0      # rocks this near first, the wider look (3 km) a second later: it builds belt cells
const JUMP_SPARE := 3.0     # s to spare for an emergency jump
const TURN := 0.6           # rad on top of the turn still to make (corners, settling)
const STEP := 0.5           # s, travel time estimate

static var active := false          # a blast is coming at your system
static var arrow := false           # a shelter in reach: the way mark stands
static var at_helm := false        # you fly it: the plate names the key
static var safe := false            # in the shade now
static var event := ""              # FLARE / NOVA / GIANT ERUPTION
static var due := -1.0              # s until it is here
static var point := Vector3.ZERO    # world: where the arrow points now
static var goal := Vector3.ZERO     # world: the shade spot
static var body := ""               # planet / moon / rock
static var need := INF              # s this ship needs to be there
static var way_m := 0.0             # m still to fly
static var sys_id := -1
static var why_not := ""            # what helps without shade
static var _c := Vector3.ZERO       # the shading body (local) and its radius
static var _cr := 0.0
static var _pi := -1                # the world it is (it moves: the spot moves with it), -1 = rock
static var _next := 0.0
static var _look := 0.0
static var _wide := false


static func clear() -> void:
	active = false
	arrow = false
	safe = false
	event = ""
	due = -1.0
	need = INF
	sys_id = -1
	_next = 0.0
	_look = 0.0
	_wide = false


static func plate() -> String:
	return "SHADE · %s" % ("%.1f km" % (way_m / 1000.0) if way_m >= 1000.0 else "%d m" % (roundi(way_m / 10.0) * 10))


## The where-you-are line ("" = nothing coming).
static func line() -> String:
	if not active:
		return ""
	var t := "now" if due < 0.5 else "in %d s" % ceili(due)
	var what := "no shade near: " + why_not
	if safe:
		what = "safe here, stay in the shade"
	elif arrow:
		what = "get behind the " + body
	return "%s · here %s · %s" % [event, t, what]


## Per frame from body_warn, for the ship you are on. `pilot`: the arrow too.
static func update(g, ship: Node, force := false) -> void:
	if g == null or g.get("phenomena") == null or ship == null or not ship.alive or ship.get("stowed"):
		clear()
		return
	var ph = g.phenomena
	var sid: int = g.ship_system(ship)
	var d: float = ph.flare_due(sid)
	if d < 0.0:
		clear()
		return
	if sid != sys_id or not active:
		clear()
	active = true
	sys_id = sid
	due = d
	event = ph.flare_name(sid)
	var s: Dictionary = g.system(sid)
	var now := Defs.game_time()
	if force or now >= _look:
		_look = now + LOOK
		safe = ph.in_shadow(s, ship)
	if force or now >= _next:
		_next = now + EVERY
		_choose(g, ph, s, sid, ship)
	if arrow and _pi >= 0 and _pi < s.planets.size():
		var c: Vector3 = GalaxyGen.planet_pos(s.planets[_pi], ph.clock())
		goal += c - _c
		_c = c
	if arrow:
		var pts := _path(g, s, sid, ship, goal, _c, _cr)
		point = pts[1]
		way_m = _length(pts)


static func _choose(g, ph, s: Dictionary, sid: int, ship: Node) -> void:
	var local: Vector3 = ship.global_position - s.offset
	why_not = _else_words(g, ship)
	var near: Array = ph.shelter_for(s, ship, 3000.0 if _wide else NEAR_M)
	_wide = near.is_empty() or float(near[1]) > NEAR_M
	var best: Array = []   # [s needed, shelter, world index]
	for sh in [near, ph.shelter_for(s, ship, 0.0, true)]:
		if sh.is_empty():
			continue
		var pi := -1
		if sh[2] == "world":
			for i in s.planets.size():
				if GalaxyGen.planet_pos(s.planets[i], ph.clock()).distance_to(sh[3]) < 1.0:
					pi = i
		if pi >= 0:
			sh[0] = near_side(sh[0], sh[3], float(sh[4]), local)
		var t := seconds_to(g, s, sid, ship, _path(g, s, sid, ship, (sh[0] as Vector3) + s.offset, sh[3], sh[4]), pi < 0)
		# The one you are flying to keeps a head start: no arrow that jumps.
		var same: bool = arrow and pi == _pi and (pi >= 0 or (sh[3] as Vector3).distance_to(_c) < 1.0)
		var rank: float = t * (BETTER if same else 1.0)
		if best.is_empty() or rank < float(best[3]):
			best = [t, sh, pi, rank]
	# Flying to a rock that is no longer the nearest: only a much quicker one
	# takes over.
	if arrow and _pi < 0 and not best.is_empty() and (int(best[2]) >= 0 or (best[1][3] as Vector3).distance_to(_c) >= 1.0):
		var t := seconds_to(g, s, sid, ship, _path(g, s, sid, ship, goal, _c, _cr), true)
		if t * BETTER < float(best[0]):
			need = t
			arrow = need < due + DROP
			return
	if best.is_empty():
		arrow = false
		return
	var pick: Array = best[1]
	goal = (pick[0] as Vector3) + s.offset
	_c = pick[3]
	_cr = pick[4]
	_pi = best[2]
	body = "rock" if _pi < 0 else ("moon" if str(s.planets[_pi][3]) == "moon" else "planet")
	need = best[0]
	arrow = need < due + DROP if arrow else need + SPARE < due


## A world's shadow is as wide as the world: not its middle line but the spot
## well inside its edge (EDGE of the radius) on your side.
static func near_side(spot: Vector3, c: Vector3, cr: float, local: Vector3) -> Vector3:
	var away := c.normalized()
	var side := local - away * local.dot(away)
	return spot + side.limit_length(cr * EDGE)


## What helps a ship that cannot reach shade. Every word true for this ship:
## a jump only if one can start here and be gone in time, a shield only if it
## has one up (the arcs facing the star take the blast, Phenomena._flare).
static func _else_words(g, ship: Node) -> String:
	if int(ship.jump_kind) == 2 and float(ship.jump_charge) > 0.0:
		return "you are jumping out"
	var out: Array = []
	var wait: float = ShipSystems.emergency_secs(ship, g.arena)
	if due > wait + JUMP_SPARE and g.emergency_allowed(ship) == "" and ShipSystems.can_jump_size(ship) == "":
		out.append("HOLD %s to jump out" % Keybinds.label("jump").to_upper() if at_helm else "jump out")
	if float(ship.shield_hp) > 0.0:
		out.append("turn your best shield to the star")
	return " or ".join(out) if not out.is_empty() else "it will burn your hull"


## World points from the ship to the shade: round what stops a cruise on the
## way (CLEAR WAY's grid), and round the shading body itself.
static func _path(g, s: Dictionary, sid: int, ship: Node, to: Vector3, c: Vector3, cr: float) -> Array:
	var off: Vector3 = s.offset
	var a: Vector3 = ship.global_position - off
	var b: Vector3 = to - off
	var pts: Array = [a]
	if a.distance_to(b) > ROUTE_M:
		var t: float = g.phenomena.clock()
		if ClearWay.build(g, sid, s, t, ClearWay.BUILD_MS * 4.0):
			var r := ClearWay.way(g, sid, s, a, b, t)
			var gone := 0.0
			for i in range(1, r.size() - 1):
				var q: Vector3 = r[i]
				q.y = lerpf(a.y, b.y, float(i) / (r.size() - 1))
				gone = a.distance_to(q)
				if i > 1 or gone > NEXT_M:
					pts.append(q)
	# The body itself in the way: past its side.
	var last: Vector3 = pts[-1]
	var keep: float = cr * 1.15 + ship.radius + 40.0
	var cp := Geometry3D.get_closest_point_to_segment(c, last, b)
	if last.distance_to(b) > 60.0 and cp.distance_to(c) < keep * 0.9:
		var side: Vector3 = cp - c
		if side.length() < 1.0:
			side = (b - last).cross(Vector3.UP)
		pts.append(c + side.normalized() * keep * 1.25)
	pts.append(b)
	return pts.map(func(p): return p + off)


static func _length(pts: Array) -> float:
	var m := 0.0
	for i in pts.size() - 1:
		m += (pts[i] as Vector3).distance_to(pts[i + 1])
	return m


## Seconds this ship needs along the way: turn, then cruise (plain thrust in
## a fight), with Galaxy.cruise_mult's own numbers for where it runs slower,
## and a stop at the end.
static func seconds_to(g, s: Dictionary, sid: int, ship: Node, pts: Array, by_hand: bool) -> float:
	var pw := SweepWarn.power(ship)
	var top: float = Defs.PILOT_SPEED_FRAC * float(pw[0]) / Defs.DAMPING
	var spool := 1.0 / Defs.DAMPING     # s from rest to top speed, and back
	var turn: Vector2 = pw[1]
	var left := _length(pts)
	var nose: float = (-ship.global_basis.z).angle_to((pts[1] - pts[0]).normalized()) if left > 1.0 else 0.0
	var t: float = (0.0 if arrow else REACT) + (nose + TURN) / maxf(turn.x, 0.05) + spool * 0.5
	var fight: bool = ShipSystems.in_fight(ship, g.arena) or g.in_fight(ship)
	var seg := 0
	var at: Vector3 = pts[0]
	var v: float = maxf(ship.velocity.dot((pts[1] - pts[0]).normalized()), 0.0)
	var pulse := 0.0
	while left > 1.0 and t < 200.0:
		var m := 1.0
		if by_hand and left <= HAND_M + 0.5:
			v = minf(v, top)
		elif not fight:
			var here: Array = g.cruise_speed_at(sid, s, at, pulse)
			m = here[0]
			pulse = here[1] + STEP
		v = move_toward(v, top * m, float(pw[0]) * m * STEP) if v < top * m else lerpf(v, top * m, 0.3)
		var go := minf(maxf(v, 1.0) * STEP, left - HAND_M if by_hand and left > HAND_M else left)
		t += STEP * go / (maxf(v, 1.0) * STEP)
		left -= go
		while go > 0.0 and seg < pts.size() - 1:
			var to: Vector3 = pts[seg + 1]
			var dd := at.distance_to(to)
			if dd > go:
				at += (to - at) / dd * go
				break
			go -= dd
			at = to
			seg += 1
	return t
