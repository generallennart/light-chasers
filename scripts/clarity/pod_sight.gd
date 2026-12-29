class_name PodSight
## What a boarder is told about the pod's way, at the loaded pod and in flight: one
## line, true by the flight's own reckoning (PodFlight). It is no scanner: a room is
## named only where your ship's scanner shows it, a hidden ship is not foreseen, and
## who is in there is never said (vision, 28 Dec).

const EVERY := 0.1     # s between two looks at the way
const AHEAD := 0.12    # radians between the ship and where to look, from which it is said
const HOLD := 1.0      # s the key is held to fire a pod that would kill you
const GOOD := Color("8ccbff")
const BAD := Clarity.AMBER

static var on := false          # you stand at a loaded pod: the window is its sight
static var course := {}         # PodFlight.course
static var said := ["", ""]     # [what comes, what to do or what it means]
static var foe: Node = null     # whom it is about
static var from := Vector3.ZERO
static var dir := Vector3.FORWARD
static var _next := 0.0


static func clear() -> void:
	on = false
	course = {}
	said = ["", ""]
	foe = null


static func seen(s: Node, team: int) -> bool:
	return Clarity.here(s) and s.visible and not Cloak.hides(s, team)


## Would firing now end you?
static func deadly() -> bool:
	return on and str(course.get("end", "")) != "hull"


## Against a small ship the foreseen way ends now on it, now just beside it: a new word
## stands only after STEADY of the same answer, what breaks the pod at once. The word
## you fired on goes with you into the flight (controls flew it, 28 Dec).
const STEADY := 0.3
const AT_ONCE := ["SHIELD THERE", "POINT DEFENCE THERE", "ROCK IN THE WAY"]
static var lands := false       # what the line says: it lands
static var _told := ["", ""]    # the line as it stands
static var _told_at := -9.0
static var _new := ""           # the word that wants to stand, and since when
static var _new_since := 0.0

static func _settle() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var fresh := now - _told_at > 1.0   # you came to the pod only now
	_told_at = now
	if not fresh and said[0] != _told[0] and not said[0] in AT_ONCE:
		if said[0] != _new:
			_new = said[0]
			_new_since = now
		if now - _new_since < STEADY:
			said = _told.duplicate()
			return
	_new = ""
	_told = said.duplicate()
	lands = str(course.end) == "hull"


## The look itself: the camera on foot always looks down into the rooms.
static func aim(ctl: Node, home: Node) -> Vector3:
	return (home.global_basis.orthonormalized() * Basis.from_euler(Vector3(ctl._look_pitch, ctl._walk_yaw, 0.0)) * Vector3.FORWARD).normalized()


const NO_WAY := "NO WAY OUT, every side of its bay is walled in"
static var _shut := [0, -1, -9.0, false]   # ship, bay, when looked at, closed in

## Closed in on every side, the bay lets no pod out: refused, as at a drone bay (28 Dec).
static func shut(home: Node, bay: int) -> bool:
	if home == null or bay < 0:
		return false
	var now := Time.get_ticks_msec() / 1000.0
	if _shut[0] != home.get_instance_id() or _shut[1] != bay or now - _shut[2] > 0.25:
		_shut = [home.get_instance_id(), bay, now, OutDrones.pod_shut(home, bay)]
	return _shut[3]


static func at_pod(arena: Node, ctl: Node, home: Node, bay: int) -> void:
	if home == null or bay < 0 or not home.is_online(bay) or not home.pod_ready(bay) or shut(home, bay):
		clear()
		return
	dir = aim(ctl, home)
	var p := PodFlight.start(arena, home, bay, dir)
	from = p.pos
	var now := Time.get_ticks_msec() / 1000.0
	if on and now < _next:
		return
	on = true
	_next = now + EVERY
	_tell(arena, p, Defs.POD_FUEL_TIME, home)
	_settle()


static var _fly_next := 0.0
static func in_flight(arena: Node, home: Node, p: Dictionary, left: float) -> void:
	on = false
	var now := Time.get_ticks_msec() / 1000.0
	if now < _fly_next and not course.is_empty():
		return
	if now - _fly_next > 1.0:
		_start_search()   # a new flight
	_fly_next = now + 0.05
	_tell(arena, p, left, home)
	_way_out(arena, p, left)
	_settle()


## In flight a warning carries its order (vision, 28 Dec): the way that still gets you
## aboard, or plainly that none does. Found by flying it in thought: out to one side for
## a while, then in again. Too short a while ends as the straight way does, too long a
## one passes the ship, so the right one is found by halving.
const LOST := Color("aeb6c2")   # nothing saves you any more: no amber, there is no order
const LONGEST := 4.5            # s out to a side
const EDGE := 0.1
const LAG := 0.08               # s from what you see to what the pod does, and one picture more
const TRIES := 3                # ways flown in thought at one look
static var steer = null         # where to look now to get aboard, a point in space; null = no such way
static var lost := false
static var _side := 0           # the side looked at, 0-3
static var _short := 0.0        # s known to be too short on it, and too long
static var _long := LONGEST
static var _misses := 0         # sides in a row with no way
static var _keep := -1.0        # s still to fly out to _side: the way found, -1 = none
static var _side_dir := Vector3.ZERO
static var _was := 0.0          # game time of the last look

static func _start_search() -> void:
	steer = null
	lost = false
	_side = 0
	_short = 0.0
	_long = LONGEST
	_misses = 0
	_keep = -1.0


static func _way_out(arena: Node, p: Dictionary, left: float) -> void:
	var gone: float = clampf(Defs.game_time() - _was, 0.0, 1.0)
	_was = Defs.game_time()
	if str(course.end) == "hull" and _keep < 0.0:
		_start_search()
		return
	if foe == null:
		_start_search()
		return   # nobody to land on in sight: "MISSES, no enemy in sight"
	if str(said[0]) == "TOO FAR":   # more way than fuel: nothing to look for
		_start_search()
		lost = true
		return
	var eyes := seen.bind(p.team)
	# Your hand and the way to the host take their time: reckon from where it is then.
	p = p.duplicate()
	var lag := LAG + 1.0 / clampf(Engine.get_frames_per_second(), 5.0, 120.0)
	PodFlight.step(arena, p, lag, eyes)
	left -= lag
	var straight := PodFlight.course(arena, p, left, eyes, [Vector3.FORWARD, 0.0], foe)
	if str(straight.end) == "hull":   # just look at it
		_start_search()
		if str(course.end) != "hull":
			steer = PodFlight.meet(p, foe)
			said = [words(course, foe, p, left, false)[0], _look(p, foe)]
		return
	var head: String = words(straight if str(course.end) in ["fuel", "hull"] else course, foe, p, left, false)[0]
	if _keep >= 0.0:
		_keep = maxf(0.0, _keep - gone)
		_short = maxf(0.0, _keep - 0.4)
		_long = _keep + 0.4
		if str(PodFlight.course(arena, p, left, eyes, [_side_dir, _keep], foe).end) != "hull":
			_keep = -1.0   # flown a little otherwise: look again, near it first
			_misses = 0
	if _keep < 0.0:
		var ways := PodFlight.sides(p, foe)
		for n in TRIES:
			var secs := (_short + _long) * 0.5
			var c := PodFlight.course(arena, p, left, eyes, [ways[_side], secs], foe)
			if str(c.end) == "hull":
				_keep = secs
				_side_dir = ways[_side]
				_misses = 0
				lost = false
				break
			if str(c.end) == "fuel":
				_long = secs
			else:
				_short = secs
			if _long - _short < 0.06:
				_side = (_side + 1) % 4
				_short = 0.0
				_long = LONGEST
				_misses += 1
		if _misses >= 5:   # all four, and the one begun near the old way
			lost = true
	if _keep > EDGE:   # to the middle of what lands: at its edges a hand that is late fails
		var sooner: bool = str(PodFlight.course(arena, p, left, eyes, [_side_dir, _keep - EDGE], foe).end) == "hull"
		var later: bool = str(PodFlight.course(arena, p, left, eyes, [_side_dir, _keep + EDGE], foe).end) == "hull"
		if sooner != later:
			_keep += EDGE * 0.5 if later else -EDGE * 0.5
	if _keep >= 0.0:
		steer = p.pos + _side_dir * 200.0 if _keep > 0.05 else PodFlight.meet(p, foe)
		said = [head, "steer along the arrow, round it"]
	elif lost:
		steer = null
		said = [head, "no way aboard any more"]
	else:   # still looking; a course past it is no use in any case
		steer = PodFlight.meet(p, foe) if str(course.end) == "fuel" else null


static func _tell(arena: Node, p: Dictionary, left: float, home: Node) -> void:
	course = PodFlight.course(arena, p, left, seen.bind(p.team))
	foe = course.get("ship")
	if foe == null:
		foe = _meant(arena, p, home)
	said = words(course, foe, p, left, scans(home, foe))


## Whom you want: the ship's target, else the nearest foe.
static func _meant(arena: Node, p: Dictionary, home: Node) -> Node:
	var t = arena.ships.get(home.target_id) if home != null else null
	if t != null and Hulk.boardable(t, p.team) and seen(t, p.team):
		return t
	var best: Node = null
	for s in arena.ships.values():
		if Hulk.boardable(s, p.team) and seen(s, p.team) and (best == null or s.global_position.distance_to(p.pos) < best.global_position.distance_to(p.pos)):
			best = s
	return best


## Does your ship's scanner show the rooms of ship t?
static func scans(home: Node, t: Node) -> bool:
	return home != null and t != null and t.alive and home.target_id == t.ship_id and home.scan_tier() > 0 and t.global_position.distance_to(home.global_position) <= Defs.SCAN_RANGE


## "look at RED Ranger", or ahead of it while it flies across: the arrow shows where.
static var _ahead_at := Vector3.ZERO   # there, a point in space
static func _look(p: Dictionary, t: Node) -> String:
	_ahead_at = PodFlight.meet(p, t)
	var apart: float = (_ahead_at - p.pos).angle_to(t.global_position - p.pos)
	return ("look ahead of " if apart > AHEAD else "look at ") + Sides.named(t)


static func words(c: Dictionary, t: Node, p: Dictionary, left: float, scanned: bool) -> Array:
	match str(c.end):
		"hull":
			return ["LANDS IN THE " + ShipInterior.alarm_room(t, ShipInterior.nearest_walkable(t, Vector3i(c.cell))) if scanned else "LANDS ABOARD", Sides.named(t)]
		"shield":
			return ["SHIELD THERE", "the pod breaks on it, you die"]
		"shot":
			return ["POINT DEFENCE THERE", "it shoots the pod, you die"]
		"rock":
			return ["ROCK IN THE WAY", "the pod breaks on it, you die"]
	if t == null:
		return ["MISSES", "no enemy in sight"]
	var far: float = t.global_position.distance_to(p.pos) - t.radius
	if far > left * Defs.POD_SPEED:
		return ["TOO FAR", "%s, the pod flies %s" % [Clarity.metres(far), Clarity.metres(left * Defs.POD_SPEED)]]
	if far + left * t.velocity.dot((t.global_position - p.pos).normalized()) > left * Defs.POD_SPEED:
		return ["TOO FAR", "%s flies away" % Sides.named(t)]
	return ["MISSES", _look(p, t)]


## The dotted way, its end and, off the picture, the arrow toward the ship. c = the
## control that draws it, cam = what it lies over.
static func draw(c: Control, cam: Camera3D, sz: Vector2) -> void:
	if course.is_empty():
		return
	var good := lands
	var col := GOOD if good else LOST if lost and not on else BAD
	var way: PackedVector3Array = course.way
	for i in range(1, way.size(), 2):
		if not cam.is_position_behind(way[i]):
			c.draw_circle(cam.unproject_position(way[i]), 3.2, Color(0, 0, 0, 0.7))
			c.draw_circle(cam.unproject_position(way[i]), 2.0, col)
	if course.end != "fuel" and good == (course.end == "hull") and not cam.is_position_behind(course.at):
		var p := cam.unproject_position(course.at)
		for ink: Array in [[Color.BLACK, 6.0], [Color.WHITE if good else col, 2.5]]:
			if good:
				c.draw_rect(Rect2(p - Vector2(11, 11), Vector2(22, 22)), ink[0], false, ink[1])
			else:
				c.draw_line(p - Vector2(11, 11), p + Vector2(11, 11), ink[0], ink[1])
				c.draw_line(p + Vector2(11, -11), p + Vector2(-11, 11), ink[0], ink[1])
	var there = steer if not on else _ahead_at if foe != null and is_instance_valid(foe) and said[0] == "MISSES" else null
	if good or there == null:
		return
	var at := cam.unproject_position(there)
	var behind := cam.is_position_behind(there)
	var mid := sz * 0.5
	var d := ((mid - at) if behind else (at - mid)).normalized()
	if d == Vector2.ZERO:
		return
	# From the middle, where you look, toward the ship: that is the order.
	var reach := minf(at.distance_to(mid) - 14.0, sz.y * 0.32) if not behind else sz.y * 0.32
	if reach < 26.0:
		return
	var tip := mid + d * reach
	var o := d.orthogonal()
	var tri := PackedVector2Array([tip, tip - d * 18.0 + o * 10.0, tip - d * 18.0 - o * 10.0])
	c.draw_line(mid + d * 20.0, tip - d * 16.0, Color.BLACK, 6.0)
	c.draw_line(mid + d * 20.0, tip - d * 16.0, Color.WHITE, 3.0)
	c.draw_colored_polygon(tri, Color.WHITE)
	c.draw_polyline(tri + PackedVector2Array([tri[0]]), Color.BLACK, 2.0)


## The line on its plate, middle at x, top at y.
static func plate(c: Control, x: float, y: float, fs: int) -> Rect2:
	var f := ThemeDB.fallback_font
	var good := lands
	var col := Color.WHITE if good else LOST if lost else BAD
	var a: String = said[0]
	var b: String = "  ·  " + said[1]
	var aw := f.get_string_size(a, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w := aw + f.get_string_size(b, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 2).x
	var r := Rect2(x - w * 0.5 - 10.0, y, w + 20.0, fs + 12.0)
	c.draw_rect(r, Color(0.02, 0.03, 0.06, 0.86))
	c.draw_rect(r, col, false, 2.0)
	var base := Vector2(r.position.x + 10.0, r.end.y - 9.0)
	c.draw_string(f, base, a, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	c.draw_string(f, base + Vector2(aw, 0), b, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 2, Color.WHITE)
	return r
