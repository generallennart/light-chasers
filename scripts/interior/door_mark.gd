class_name DoorMark
extends RefCounted
## One look for a door on every ship plan (vision 23 Dec): closed is a solid
## bar, LOCKED the same bar with a square block in its middle, open a gap,
## broken an X. Told apart by shape alone, so it works in grey.

const LIGHT := Color("fffbe8")
const DARK := Color(0.02, 0.03, 0.06)
const BROKEN := Color("d55e00")
const CROSS := Color("ffb884")   # the broken X: light enough to read in grey
const CRYSTAL := Color("bfe9ff")
const MIN_CROSS := 5.0
const MIN_BLOCK := 3.0   # half side in px: smaller and it reads as a thick bar


## p = middle of the door, wall = from there to the bar's end. work = [percent
## broken, being broken now] (CombatShip.door_work) or []; swell = how bright
## its alarm is now (RoomAlarm.swell).
static func draw(on: CanvasItem, p: Vector2, wall: Vector2, state: int, locked: bool, work: Array = [], swell := 1.0) -> void:
	if locked and state == ShipInterior.DOOR_CLOSED:
		wall *= 1.45   # the bar must stick out on both sides of the block, also on a small plan
	var h := wall.length()
	var dir := wall / maxf(h, 0.01)
	var side := dir.orthogonal()
	on.draw_line(p - wall, p + wall, DARK, 6.0)
	if state == ShipInterior.DOOR_OPEN:
		on.draw_line(p - wall, p - wall * 0.45, LIGHT, 3.0)
		on.draw_line(p + wall * 0.45, p + wall, LIGHT, 3.0)
	elif state == ShipInterior.DOOR_BROKEN:
		cross(on, p, maxf(h * 0.75, MIN_CROSS))
	else:
		on.draw_line(p - wall, p + wall, LIGHT, 3.5)
		if locked:
			var b := maxf(h * 0.36, MIN_BLOCK)
			on.draw_colored_polygon(_square(p, dir, side, b + 1.5), DARK)
			on.draw_colored_polygon(_square(p, dir, side, b), LIGHT)
			# The same cracks as on the bolt itself: one from a third, two from two thirds.
			var hurt: float = float(work[0]) / 100.0 if not work.is_empty() else 0.0
			if hurt >= 1.0 / 3.0:
				on.draw_line(p + (dir - side) * b, p + (side - dir) * b, DARK, 1.5)
			if hurt >= 2.0 / 3.0:
				on.draw_line(p + (dir + side) * b, p - (dir + side) * b, DARK, 1.5)
	if not work.is_empty() and work[1]:
		# Someone is breaking it: a ring that swells with the blows, the same colour as the one at the door.
		on.draw_arc(p, h + 4.0, 0.0, TAU, 20, DARK, 4.0)
		on.draw_arc(p, h + 4.0, 0.0, TAU, 20, Color(BROKEN, swell), 2.5)


## The X of something broken: on a dark patch, so the wall line it sits in
## never runs through it (vision: in grey it vanished into the wall).
static func cross(on: CanvasItem, p: Vector2, q: float) -> void:
	var a := Vector2(q, q)
	var b := Vector2(q, -q)
	on.draw_rect(Rect2(p - a * 1.45, a * 2.9), DARK)
	on.draw_line(p - a, p + a, CROSS, 3.0)
	on.draw_line(p - b, p + b, CROSS, 3.0)


## An enemy in this room (the Slug's sight), n of them: a light body on a dark
## disc, so it stands out on a red hull and in grey. r = the disc.
static func person(on: CanvasItem, p: Vector2, r: float, n := 1) -> void:
	on.draw_circle(p, r + 2.5, Color(0, 0, 0, 0.9))
	on.draw_circle(p, r, Color(0.09, 0.03, 0.03, 0.95))
	on.draw_circle(p - Vector2(0, r * 0.3), r * 0.3, LIGHT)
	var body := PackedVector2Array()
	for a in 13:
		body.append(p + Vector2(0, r * 0.68) + Vector2(cos(PI + PI * a / 12.0) * r * 0.58, sin(PI + PI * a / 12.0) * r * 0.55))
	on.draw_colored_polygon(body, LIGHT)
	on.draw_arc(p, r, 0, TAU, 32, Color("ff7a5c"), 2.0)
	if n > 1:
		var font := ThemeDB.fallback_font
		on.draw_string_outline(font, p + Vector2(r + 3, 5), str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 5, Color(0, 0, 0, 0.9))
		on.draw_string(font, p + Vector2(r + 3, 5), str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)


## Somebody is somewhere in this room (the Slug's sight on a plan): the room
## in dashes round the figure. A figure without dashes is the exact spot.
static func room(on: CanvasItem, r: Rect2, n := 1) -> void:
	var q := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for k in 4:
		on.draw_line(q[k], q[(k + 1) % 4], DARK, 5.0)
	for k in 4:
		on.draw_dashed_line(q[k], q[(k + 1) % 4], Color("ff7a5c"), 2.5, 6.0)
	person(on, r.get_center(), clampf(minf(r.size.x, r.size.y) * 0.3, 7.0, 12.0), n)


const SEEN_LEAST := 24.0   # px: a room smaller than this gets no outline


static func box_of(outline: PackedVector2Array) -> Rect2:
	var box := Rect2(outline[0], Vector2.ZERO)
	for q in outline:
		box = box.expand(q)
	return box


## The same on the hull of a ship outside (G's Slug; vision passed the plan 23
## Dec): the room's outline in dashes, a figure and how many. No ring, that is
## the aiming circle's shape; no spot, only the room is known. White with a
## dark edge, for red and blue hulls and for grey. Under 24 px across only the
## figure and the number are left. a = how strong, 0..1.
static func room_seen(on: CanvasItem, outline: PackedVector2Array, n: int, a := 1.0) -> void:
	var box := box_of(outline)
	if minf(box.size.x, box.size.y) >= SEEN_LEAST:
		for pass_ in 2:
			var left := 0.0   # the dashes run on round the corners
			for k in outline.size():
				var from := outline[k]
				var to := outline[(k + 1) % outline.size()]
				var far := from.distance_to(to)
				var at := 0.0
				while at < far:
					var phase := fmod(left + at, 11.0)
					var end := minf(far, at + (7.0 if phase < 7.0 else 11.0) - phase)
					if phase < 7.0:
						var edge := (to - from) / far * (1.5 if pass_ == 0 else 0.0)
						on.draw_line(from.lerp(to, at / far) - edge, from.lerp(to, end / far) + edge, Color(DARK, a) if pass_ == 0 else Color(1, 1, 1, a), 5.5 if pass_ == 0 else 2.5)
					at = end + 0.01
				left += far
	var h := clampf(minf(box.size.x, box.size.y) * 0.4, 13.0, 26.0)
	var p := box.get_center() - Vector2(h * 0.35 if n > 1 else 0.0, 0)
	for pass_ in 2:
		var col := Color(DARK, a) if pass_ == 0 else Color(1, 1, 1, a)
		var fat := 2.0 if pass_ == 0 else 0.0
		on.draw_circle(p - Vector2(0, h * 0.26), h * 0.23 + fat, col)
		var body := PackedVector2Array([p + Vector2(h * 0.42 + fat, h * 0.5 + fat), p + Vector2(-h * 0.42 - fat, h * 0.5 + fat)])
		for k in 13:
			body.append(p + Vector2(0, h * 0.5) + Vector2(cos(PI + PI * k / 12.0) * (h * 0.42 + fat), sin(PI + PI * k / 12.0) * (h * 0.44 + fat)))
		on.draw_colored_polygon(body, col)
	if n > 1:
		var font := ThemeDB.fallback_font
		var size := int(h * 0.95)
		var at := p + Vector2(h * 0.55, h * 0.42)
		on.draw_string_outline(font, at, str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(DARK, a))
		on.draw_string(font, at, str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1, 1, 1, a))


## A room without air (a Lanius is in it): the words, on a light plate.
static func no_air(on: CanvasItem, p: Vector2) -> void:
	var font := ThemeDB.fallback_font
	var w := font.get_string_size("NO AIR", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	var r := Rect2(p.x - w * 0.5 - 4.0, p.y - 7.0, w + 8.0, 14.0)
	on.draw_rect(r.grow(1.5), DARK)
	on.draw_rect(r, LIGHT)
	on.draw_string(font, Vector2(r.position.x + 4.0, r.end.y - 3.0), "NO AIR", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, DARK)


## A way in filled by a Crystal (RoomSeal): a row of spikes across the wall,
## the outer two leaning out. No other door mark has points.
static func spikes(on: CanvasItem, p: Vector2, wall: Vector2) -> void:
	var h := maxf(wall.length() * 1.5, 7.0)
	var dir := wall.normalized()
	var side := dir.orthogonal()
	for q in [[DARK, 2.0], [CRYSTAL, 0.0]]:
		for k in [-1, 0, 1]:
			var c: Vector2 = p + dir * h * 0.62 * k
			for s in [-1.0, 1.0]:
				var tip: Vector2 = c + side * s * (h * (0.95 if k == 0 else 0.6) + q[1]) + dir * h * 0.25 * k
				var w: float = h * 0.3 + q[1]
				on.draw_colored_polygon(PackedVector2Array([c - dir * w, tip, c + dir * w]), q[0])


static func _square(p: Vector2, dir: Vector2, side: Vector2, b: float) -> PackedVector2Array:
	return PackedVector2Array([p + (dir + side) * b, p + (dir - side) * b, p - (dir + side) * b, p + (side - dir) * b])
