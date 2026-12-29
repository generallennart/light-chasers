class_name Closing
extends RefCounted
## Armed enemies your team sees come at you in peace (vision, 29 Dec, from sound's
## flight with eyes closed: two pirates came from 4.9 km to 280 m in four seconds
## and nothing named them before their first hit). One rule for the line and for the
## call sound hangs on it: once per meeting, one for a group, never in a fight.

const NEAR := 2000.0      # m: they are told of
const FAR := 4000.0       # m: a meeting is over after AGAIN s with none this near
const AGAIN := 30.0
const COMES := 5.0        # m/s of their own way towards you: who stands still does not close in
const ABOUT := 2500.0     # m: whom you were told of is still about
const LOOK := 0.25        # s between two looks, and between two numbers
const STAY := 5.0
const LEAST := 3.0        # s it can be read, also when the fight starts at once
const MARK := " CLOSING · "
const SIGHT := " IN SIGHT · "   # called from the light of a woken star, at first sight

## The ships the line tells of: past the sight radius too they have the edge arrow or
## the corners every enemy has, for as long as it stands.
static var shown := {}
## Enemies you were told of are still about: from the first word until none is near.
## Leaving is worth a thought all that time, not only while the line stands.
static var about := false

var line := ""            # as it stands now, "" = none
var told := 0             # meetings told so far
var _met := false
var _called := {}         # ship id -> when it was last in sight from starlight
var _sight := false       # the line that stands is such a call
var _seen_t := -INF       # when such a call last rang
var _gone := 0.0          # s with none within FAR
var _since := 0.0
var _t := 0.0
var _next := 0.0
var _base_until := 0.0    # until when those stand marked that the Outpost told of


## The ship you are aboard while it is one of your team's, at a seat or on foot. In
## your suit the one you left: any shot close by kills you there (29 Dec).
static func mine(arena: Node, me: Dictionary) -> Node:
	if me.is_empty() or float(me.get("dead", 0.0)) > 0.0 or me.has("pod"):
		return null
	var s: Node = arena.ships.get(int(me.get("out_of", 0)) if me.get("eva", false) else int(me.get("ship", 0)) if int(me.get("ship", 0)) != 0 else int(me.get("walk", 0)))
	return s if s != null and s.alive and s.team == me.team else null


## Armed enemies in this place that my team sees, nearest first. No base, no post
## and no miner.
static func foes(arena: Node, s: Node, within: float) -> Array:
	var out: Array = arena.ships.values().filter(func(o: Node) -> bool:
		return o.alive and ShipSystems.fight_foe(s, o) and not o.design.get("base", false) and not Hulk.is_wreck(o) and arena.same_space(s, o) \
			and o.global_position.distance_to(s.global_position) < within and o.count_alive("mining") == 0 and BaseRaid.armed(o) and BotBrain.sees(s, o, arena))
	out.sort_custom(func(a, b): return a.global_position.distance_to(s.global_position) < b.global_position.distance_to(s.global_position))
	return out


static func comes(s: Node, o: Node) -> bool:
	return o.velocity.dot((s.global_position - o.global_position).normalized()) > COMES


## "2 PIRATES CLOSING · 1.8 km", "RED RANGER CLOSING · 900 m": who, and the nearest.
static func words(s: Node, them: Array, mark := MARK) -> String:
	var d: float = them[0].global_position.distance_to(s.global_position)
	return who(them) + mark + Clarity.metres(d if d >= 1000.0 else snappedf(d, 10.0))


static func who(them: Array) -> String:
	var teams := {}
	for o: Node in them:
		teams[o.team] = true
	var team: int = them[0].team
	var name := "ENEMIES"
	if teams.size() == 1:
		var side: String = Clarity.TEAM_NAMES[team] if team < Clarity.TEAM_NAMES.size() else ""
		if them.size() == 1:
			name = "PIRATE" if side == "" else "%s %s" % [side, str(them[0].design.get("name", "SHIP")).to_upper()]
		else:
			name = "PIRATES" if side == "" else side + " SHIPS"
	return ("%d " % them.size() if them.size() > 1 else "") + name


## Every frame. "" = nothing changed, "new" = `line` is to be said, "turn" = it
## reads otherwise now (`was` before), "over" = it goes.
var was := ""

func step(arena: Node, s: Node, delta: float) -> String:
	_t += delta
	if _base_until > 0.0 and _t > _base_until:
		_base_until = 0.0
		if line == "":
			shown = {}
	if s == null:
		about = false
		return _end() if line != "" else ""
	if _t < _next:
		return ""
	var past := LOOK + _t - _next
	_next = _t + LOOK
	var fight := ShipSystems.in_fight(s, arena)
	var all := foes(arena, s, maxf(FAR, VoidSight.CRUISE_SEEN))
	_gone = 0.0 if not all.is_empty() or fight else _gone + past
	if _gone >= AGAIN:
		_met = false
	if fight:
		_met = true   # met without a word: what fires at you needs none
	var near := all.filter(func(o): return o.global_position.distance_to(s.global_position) < (maxf(NEAR, VoidSight.CRUISE_SEEN) if VoidSight.cruising(o) else NEAR) and comes(s, o))
	about = _met and (line != "" or all.any(func(o): return o.global_position.distance_to(s.global_position) < ABOUT))
	var fresh := _in_light(arena, s, fight)
	if line != "" and _sight:   # it comes now: the nearer word takes the place
		if not _met and not near.is_empty():
			return _end()
		all = foes(arena, s, INF).filter(func(o): return _called.has(o.ship_id))
		if all.is_empty() or _t - _since >= (LEAST if fight else STAY):
			return _end()
		was = line
		line = words(s, all, SIGHT)
		_show(all)
		return "turn" if line != was else ""
	if line == "" and not fresh.is_empty() and (_met or near.is_empty()):
		_sight = true
		told += 1
		_since = _t
		line = words(s, fresh, SIGHT)
		_show(fresh)
		return "new"
	if line == "":
		if _met or near.is_empty():
			return ""
		_met = true
		about = true
		told += 1
		_since = _t
		line = words(s, near)
		_show(near)
		return "new"
	if _t - _since >= (LEAST if fight else STAY) or all.is_empty():
		return _end()
	was = line
	line = words(s, near if not near.is_empty() else all)
	_show(near if not near.is_empty() else all)
	return "turn" if line != was else ""


## Who stands in a woken star's light is seen by all, so armed enemies are called the
## moment they are on the scopes, each once; not why they fly (vision, 29 Dec). The
## same rule as the Outpost's call at sight (SightCall).
func _in_light(arena: Node, s: Node, fight: bool) -> Array:
	var g = arena.get("galaxy")
	if g == null or g.phenomena == null or not WakeStar.lit_ship(g, s):
		_called.clear()
		return []
	var out := []
	for o: Node in foes(arena, s, INF):
		if _t - float(_called.get(o.ship_id, -INF)) > AGAIN and not fight:
			out.append(o)
			if line != "" and not _sight:
				continue   # another's CLOSING stands: it is called as soon as that goes
		_called[o.ship_id] = _t
	return out


## The new line rings, unless it is "it comes near" soon after "in sight" rang for the
## same meeting (vision, 29 Dec).
func rings() -> bool:
	if _sight:
		_seen_t = _t
	return _sight or _t - _seen_t >= AGAIN


## A line of this class, with the call and in amber?
static func calls(text: String) -> bool:
	return text.contains(MARK) or text.contains(SIGHT)


func _show(them: Array) -> void:
	shown = {}
	for o: Node in them:
		shown[o.ship_id] = true


## The Outpost has told you of them (SightCall): not once more as they come near it.
func told_by_base(arena: Node, me: Dictionary) -> void:
	var s := mine(arena, me)
	var b: Node = arena.match_rules.home_base(s.team) if s != null and arena.get("match_rules") != null else null
	if b != null and (s == b or arena.same_space(s, b) and s.global_position.distance_to(b.global_position) < NEAR):
		_met = true
		_gone = 0.0
		if line == "":   # its line names them, so they have their arrow or corners as with a line of mine
			_show(foes(arena, s, FAR))
			_base_until = _t + STAY


func _end() -> String:
	shown = {}
	was = line
	line = ""
	_sight = false
	return "over"
