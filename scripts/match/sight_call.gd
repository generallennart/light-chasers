class_name SightCall
extends RefCounted
## Your Outpost calls when it sees armed ships come, not only at their first hit (vision,
## 29 Dec, provisional): 11 to 27 s are little time to reach a gun. Only what the base
## itself can see. Amber and with the call of "enemies closing" for those in its system,
## white and silent elsewhere; after the Lookout has called this raid only a quiet line
## at home (economy, 29 Dec).

const COUNTS := 1.0    # s from the first one seen: a group is one call
const OVER := 60.0     # s without one in sight: the next is news again, as with a hit
const AT := "on your Outpost"
const HOME := "HOME: "
const NEAR := " near your Outpost"

var _met := {}         # Outpost's ship id -> {first, last, told, words, hits}


static func here_words(them: Array) -> String:
	return Closing.who(them) + Closing.MARK + AT


## `place` = "" for those in its system.
static func quiet_words(them: Array, place: String) -> String:
	return HOME + Closing.who(them) + NEAR + ("" if place == "" else " in " + place)


## Armed enemies this base sees for itself: no eye of the team elsewhere, no cloak, no cloud.
static func seen(arena: Node, b: Node) -> Array:
	var g = arena.galaxy
	return Closing.foes(arena, b, g.sensor_range(b)).filter(func(o): return o.global_position.distance_to(b.global_position) <= VoidSight.reach(g, o))


func _lookout_told(arena: Node, b: Node, them: Array) -> bool:
	var roof = arena.economy.roof if arena.economy != null else null
	var w: Dictionary = roof._raids.get(b.ship_id, {}) if roof != null else {}
	return w.get("told", false) and them.any(func(o): return o.ship_id in w.known)


## `last_hit` = s since the last hit on it, INF = none yet.
func step(arena: Node, b: Node, now: float, last_hit: float) -> void:
	var them := seen(arena, b)
	var m: Dictionary = _met.get_or_add(b.ship_id, {"first": -1.0, "last": -INF, "told": false, "words": [], "hits": 0})
	var hits := int(b.get_meta("foe_hit_n", 0))
	# The first hit says more, or they are gone.
	if not m.words.is_empty() and (them.is_empty() or hits != m.hits):
		if arena.economy != null:
			for t: String in m.words:
				arena.economy.drop_notice(b.team, t)
		m.words = []
	if them.is_empty():
		if now - m.last > OVER:
			m.first = -1.0
			m.told = false
		return
	m.last = now
	if m.told:
		return
	if last_hit < OVER:
		m.told = true   # under fire already: that call was made
		return
	if m.first < 0.0:
		if not them.any(func(o): return Closing.comes(b, o)):
			return
		m.first = now
	if now - m.first < COUNTS:
		return
	m.told = true
	m.hits = hits
	_tell(arena, b, them, m, _lookout_told(arena, b, them))


func _tell(arena: Node, b: Node, them: Array, m: Dictionary, known: bool) -> void:
	var here := quiet_words(them, "") if known else here_words(them)
	var away := "" if known else quiet_words(them, str(arena.galaxy.system(arena.galaxy.ship_system(b)).name))
	m.words = [here] if known else [here, away]
	arena.log_event("base_sees", {"team": b.team, "ships": them.size(), "lookout": known})
	if arena.team_out(b.team):
		return
	for q in arena.crew:
		var c: Dictionary = arena.crew[q]
		if c.team != b.team:
			continue
		var s: Node = arena.ships.get(int(c.get("ship", 0)), arena.ships.get(int(c.get("walk", 0))))
		var says := here if s != null and (s == b or arena.same_system(s, b)) else away
		if says != "":
			arena._tile_notice_to(q, says, "")


## Is this line the loud one, with the call? Asked where it is read.
static func is_loud(text: String) -> bool:
	return text.ends_with(Closing.MARK + AT)
