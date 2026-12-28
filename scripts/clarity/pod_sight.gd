class_name PodSight
## What a boarder is told about the pod's way, at the loaded pod and in flight: one
## line, true by the flight's own reckoning (PodFlight). It is no scanner: a room is
## named only where your ship's scanner shows it, a hidden ship is not foreseen, and
## who is in there is never said (vision, 28 Dec).

const EVERY := 0.1     # s between two looks at the way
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


## The look itself: the camera on foot always looks down into the rooms.
static func aim(ctl: Node, home: Node) -> Vector3:
	return (home.global_basis.orthonormalized() * Basis.from_euler(Vector3(ctl._look_pitch, ctl._walk_yaw, 0.0)) * Vector3.FORWARD).normalized()


static func at_pod(arena: Node, ctl: Node, home: Node, bay: int) -> void:
	if home == null or bay < 0 or not home.is_online(bay) or not home.pod_ready(bay):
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


static var _fly_next := 0.0
static func in_flight(arena: Node, home: Node, p: Dictionary, left: float) -> void:
	on = false
	var now := Time.get_ticks_msec() / 1000.0
	if now < _fly_next and not course.is_empty():
		return
	_fly_next = now + 0.05
	_tell(arena, p, left, home)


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
	return ["MISSES", "look at " + Sides.named(t)]


## The dotted way, its end and, off the picture, the arrow toward the ship. c = the
## control that draws it, cam = what it lies over.
static func draw(c: Control, cam: Camera3D, sz: Vector2) -> void:
	if course.is_empty():
		return
	var good: bool = course.end == "hull"
	var col := GOOD if good else BAD
	var way: PackedVector3Array = course.way
	for i in range(1, way.size(), 2):
		if not cam.is_position_behind(way[i]):
			c.draw_circle(cam.unproject_position(way[i]), 3.2, Color(0, 0, 0, 0.7))
			c.draw_circle(cam.unproject_position(way[i]), 2.0, col)
	if course.end != "fuel" and not cam.is_position_behind(course.at):
		var p := cam.unproject_position(course.at)
		for ink: Array in [[Color.BLACK, 6.0], [Color.WHITE if good else col, 2.5]]:
			if good:
				c.draw_rect(Rect2(p - Vector2(11, 11), Vector2(22, 22)), ink[0], false, ink[1])
			else:
				c.draw_line(p - Vector2(11, 11), p + Vector2(11, 11), ink[0], ink[1])
				c.draw_line(p + Vector2(11, -11), p + Vector2(-11, 11), ink[0], ink[1])
	if good or foe == null or not is_instance_valid(foe) or said[0] != "MISSES":
		return
	var at := cam.unproject_position(foe.global_position)
	var behind := cam.is_position_behind(foe.global_position)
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
	var good: bool = course.get("end", "") == "hull"
	var col := Color.WHITE if good else BAD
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
