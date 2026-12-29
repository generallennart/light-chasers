class_name CloakWords
extends RefCounted
## What everybody reads about a cloak (clarity, specs/cloak-plan-clarity.md):
## the word at the ship's name, the target window's line, the ring LAST SEEN and
## the pilot's own line. One word for one thing: CLOAKED on both sides.

const RING_PX := 15.0       # the ring LAST SEEN, on screen
const TAIL_PX := 14.0
const INK := Color(0.80, 0.84, 0.92)

static var drawn: Array = []   # guard: what the last frame showed of LAST SEEN: [ship id, words, on screen]
static var mute := false      # guard: the pictures are compared without the ring and its clock


## Follows the distance on its name plate: "Ranger 480 m · CLOAKING".
static func plate(s: Node) -> String:
	if s.cloak == Cloak.FADING:
		return " · CLOAKING"
	if Cloak.thin(s):
		return " · CLOAKED"
	return " · CLOAK OFF" if Cloak.just_off(s) else ""


## The line in the target window. Only the hull stops the fade, so it says hull.
static func window(s: Node) -> String:
	if s.cloak == Cloak.FADING:
		return "CLOAKING · hit the hull within %d s to stop it" % maxi(1, ceili(s.cloak_t))
	if s.cloak == Cloak.HIDDEN:
		return "CLOAKED · back within %d s" % maxi(1, ceili(s.cloak_t))
	return ""


static func last(s: Node, ago: float) -> String:
	return "LAST SEEN · %s, %d s ago" % [Sides.named(s), floori(ago)]


## The one who cloaks: [key works now, words, is he seen]. [] = no generator aboard.
static func pilot(s: Node, arena: Node) -> Array:
	if not "cloak" in s.types:
		return []
	match s.cloak:
		Cloak.FADING:
			return [true, "cancel · cloaked in %d s · a hull hit stops it" % maxi(1, ceili(s.cloak_t)), false]
		Cloak.HIDDEN:
			var seen := seen_by(s, arena)
			return [true, "end the cloak · %d s left, %s" % [maxi(1, ceili(s.cloak_t)), seen if seen != "" else "seen within %d m" % int(Cloak.SEE)], seen != ""]
	var why := Cloak.why_not(arena, s)
	return [why == "", "cloak: %d s, shields down" % int(Cloak.HIDE) if why == "" else why, false]


## "" while nobody of the others sees it.
static func seen_by(s: Node, arena: Node) -> String:
	if s.cloak != Cloak.HIDDEN or s.cloak_seen == 0:
		return ""
	var o = arena.ships.get(s.cloak_by)
	if o != null:   # one your own team does not see is not given away
		return "" if Cloak.hides(o, s.team) else SeenWords.by(s, o)
	return "SEEN by somebody outside" if s.cloak_by == Cloak.BY_SUIT else "SEEN by somebody aboard"


## Every ship that is gone for this team and was in its sight: [ship, place, way, s ago].
static func lost(arena: Node, team: int) -> Array:
	if mute:
		return []
	var out := []
	for id in arena.ships:
		var s = arena.ships[id]
		var l := Cloak.last_seen(s, team)
		if not l.is_empty() and Clarity.here(s):
			out.append([s, l[0], l[1], l[2]])
	return out


## The ring at p with a short tail for the way it went (screen direction).
static func ring(ci: CanvasItem, p: Vector2, way: Vector2, r := RING_PX) -> void:
	for ink in [[Color(0, 0, 0, 0.75), 5.0], [INK, 2.0]]:
		for k in 6:   # dashed: the past, not a sight
			ci.draw_arc(p, r, TAU * k / 6.0, TAU * (k + 0.62) / 6.0, 6, ink[0], ink[1], true)
		if way.length() > 0.01:
			var d := way.normalized()
			ci.draw_line(p + d * r, p + d * (r + TAIL_PX), ink[0], ink[1], true)


## The small mark at the screen's edge, pointing out.
static func edge(ci: CanvasItem, p: Vector2, dir: Vector2) -> void:
	ring(ci, p, dir, 6.0)


## A pilot who clicks to lock and finds nobody: the ship he had is there, hidden
## (QA: "No enemy ..." reads as if it had gone). Only his LAST TARGET
## is named, wherever the nose points: a line that hung on the place he clicks,
## or on who else is hidden, would find cloaked ships (vision, 24 Dec).
static func no_lock(ship: Node, arena: Node) -> String:
	var last = arena.ships.get(ship.cloak_lock)
	if last != null and Cloak.hides(last, ship.team):
		return "%s is CLOAKED: nothing to lock on to" % Sides.opens(last)
	# The lock takes whoever is in sight, also behind you: so nobody is, and how
	# far you see is why (QA round 58: 600 m in tangled space).
	var far := " · you see only %s here" % Clarity.metres(Clarity.fog_limit) if Clarity.fog_limit < Clarity.SIGHT_RADIUS else ""
	return "No enemy in sight to lock on to" + far
