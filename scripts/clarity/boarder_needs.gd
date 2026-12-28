class_name BoarderNeeds
## Somebody of yours stands at a loaded pod and it would kill them: what the pilot and
## the gunners can do about it (specs/boarder-needs-plan.md, vision 28 Dec). A request,
## no danger: white, one at a time, only while true, gone the moment the pod can land.
## The boarder's own machine reckons it (PodSight) and sends the cause with where they
## stand (avatar_state): both sides read one thing.

const SHOOT := "shoot off point defence"
const KIND := "pod"      # the job told with the avatar
const AFTER := 1.0       # s the pod would kill them before anybody is asked
const STAYS := 1.0       # s a gun that swung off the part still counts as reaching it
const CAUSES := ["shield", "shot", "far"]   # rocks and a look past it are the boarder's own to mend

static var _bad_for := 0.0
static var _reached := {}   # seat -> game time its gun last reached what is asked for


## At the pod: the job to send with your place, "" = nothing to ask for.
static func job(delta: float) -> String:
	var why := cause()
	_bad_for = _bad_for + delta if why != "" else 0.0
	return "%s|%s|%d" % [KIND, why, PodSight.foe.ship_id] if why != "" and _bad_for >= AFTER else ""


static func cause() -> String:
	if not PodSight.deadly() or PodSight.foe == null or not is_instance_valid(PodSight.foe):
		return ""
	var end := str(PodSight.course.end)
	if end == "fuel":
		end = "far" if PodSight.said[0] == "TOO FAR" else ""
	return end if end in CAUSES else ""


## Nobody flies and somebody could: that is everybody's first job, the pod waits, and the
## screen says so already (vision, 28 Dec: "Mara goes to the cockpit" over MARA's request).
static func helm_first(arena: Node, s: Node) -> bool:
	var i := ShipInterior.seat_part(s, "helm")
	return i >= 0 and s.hp[i] > 0.0 and not arena.seat_taken(s.ship_id, "helm")


## The one request aboard ship s: {peer, why, foe}, {} = none. Never your own.
static func asked(arena: Node, s: Node, me: int) -> Dictionary:
	if s == null or not s.alive or helm_first(arena, s):
		return {}
	var peers: Array = arena.avatar_pos.keys()
	peers.sort()
	for p: int in peers:
		var c: Dictionary = arena.crew.get(p, {})
		if p == me or int(c.get("walk", 0)) != s.ship_id or c.get("team", -1) != s.team or float(c.get("dead", 0.0)) > 0.0:
			continue
		var j: Dictionary = arena.avatar_job(p)
		if j.get("kind", "") != KIND:
			continue
		var foe = arena.ships.get(int(j.frac))
		if foe != null and foe.alive and PodSight.seen(foe, s.team):
			return {"peer": p, "why": str(j.label), "foe": foe}
	return {}


## What it asks of whoever sits at `seat`, "" = nothing they can do.
static func words(arena: Node, s: Node, seat: String, me: int) -> String:
	var a := asked(arena, s, me)
	if a.is_empty() or seat == "":
		return ""
	var pilot := seat == "helm"
	match str(a.why):
		"far":
			return "fly nearer" if pilot else ""
		"shield":
			return "get round the shield" if pilot else "shoot the shield down" if reaches(s, seat, [-1], a.foe) else ""
	var on := parts(a.foe)
	return SHOOT if not on.is_empty() and (pilot or reaches(s, seat, on, a.foe)) else ""


## The parts to shoot off: every unbroken point defence, as anybody sees it on the hull.
## Which of them is switched on is not told: that the pod's reckoning alone knows.
static func parts(foe: Node) -> Array:
	return range(foe.types.size()).filter(func(i): return Defs.family(foe.types[i]) == "pd" and foe.hp[i] > 0.0 and not foe.ghost[i])


## The same parts, but only for whom they are marked: who is asked to shoot them off.
static func marked(arena: Node, s: Node, seat: String, me: int, foe: Node) -> Array:
	var a := asked(arena, s, me)
	if a.is_empty() or a.why != "shot" or a.foe != foe or words(arena, s, seat, me) == "":
		return []
	return parts(foe)


## Can a gun of this seat fire at one of these parts now (-1 = the ship)?
static func reaches(s: Node, seat: String, on: Array, foe: Node, what := "") -> bool:
	var now := Defs.game_time()
	for i in s.types.size():
		if s.hp[i] <= 0.0 or not Defs.MODULES[s.types[i]].has("weapon") or ControlLinks.gun_seat(s, i, s.get("control_guns") == true) != seat:
			continue
		var from: Vector3 = s.global_transform * s.cell_pos(i)
		for m: int in on:
			var to: Vector3 = (foe.global_position if m < 0 else foe.global_transform * foe.cell_pos(m)) - from
			if to.length() <= Defs.part_reach(s.types[i]) and Gunnery.can_bear(s, i, to.normalized()) == "":
				_reached[seat + what] = now
				return true
	return now - float(_reached.get(seat + what, -INF)) < STAYS


## The pod's sign beside the request: a white ring with an arrow into it, on black, so
## it reads in grey.
static func sign_at(ci: CanvasItem, at: Vector2, h: float) -> void:
	ci.draw_circle(at, h + 3.0, Color.BLACK)
	ci.draw_arc(at, h, 0.0, TAU, 24, Color.WHITE, 2.0, true)
	var a := at + Vector2(-h * 0.45, -h * 0.45)
	var b := at + Vector2(h * 0.4, h * 0.4)
	ci.draw_line(a, b, Color.WHITE, 2.0)
	ci.draw_colored_polygon(PackedVector2Array([b, b + Vector2(-h * 0.75, 0), b + Vector2(0, -h * 0.75)]), Color.WHITE)


## px a wedge is long: with the part, so it stands out close by too.
static func wedge(h: float) -> float:
	return clampf(h * 0.75, 8.0, 15.0)

## "Shoot this", on a part: four white wedges that point at it from outside, edged in
## black. No ring (a turning saw draws one), no diamond (cockpits and reactors wear
## it), no corners (the target's bracket). The part itself stays free to see.
static func shoot_at(ci: CanvasItem, at: Vector2, h: float, long := wedge(h)) -> void:
	for k in 4:
		var d := Vector2.from_angle(k * PI * 0.5 + PI * 0.25)
		var side := d.orthogonal()
		for e: Array in [[2.5, Color.BLACK], [0.0, Color.WHITE]]:
			var g: float = e[0]
			var tip: Vector2 = at + d * (h - g * 1.6)
			var back: Vector2 = at + d * (h + long + g)
			ci.draw_colored_polygon(PackedVector2Array([tip, back + side * (long * 0.56 + g), back - side * (long * 0.56 + g)]), e[1])


## Draws the sign on each part `on` of a ship's picture; the part you aim at keeps its
## own mark. Returns what it took.
static func draw(ci: CanvasItem, on: Array, at: Callable, area: Rect2, h: float, aim := -1) -> Array:
	var out := []
	for m: int in on:
		var p = at.call(m) if m != aim else null
		if p == null:
			continue
		var r := Rect2(p - Vector2(h, h), Vector2(h, h) * 2.0).grow(wedge(h))
		if area.encloses(r) and not out.any(func(q): return q.intersects(r)):
			shoot_at(ci, p, h)
			out.append(r)
	return out


## Everything of `foe` that person `me` at `seat` of ship s is told to shoot off: for a
## boarder of theirs, or a saw's arm (SawOrder).
static func draw_told(ci: CanvasItem, arena: Node, s: Node, seat: String, me: int, foe: Node, at: Callable, area: Rect2, h: float, aim := -1) -> Array:
	return draw(ci, marked(arena, s, seat, me, foe), at, area, h, aim) + draw(ci, SawOrder.marked(arena, s, seat, foe), at, area, h, aim)
