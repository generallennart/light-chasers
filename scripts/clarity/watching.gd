class_name Watching
extends Control
## A team that is out watches the ones still in (specs/team-out-plan.md, vision
## 25 Dec). First your last picture with the cause, then the view of one ship of
## a living team, from its helm: E goes to the next ship, over all teams, those in
## a fight first, Q back. The
## plate at the top says whose eyes. The host sends only what that team knows, so
## a view of another team waits in the dark until its answer is there.

const READ := 6.0     # s your last picture stands, to read why
const GONE := 4.0     # s the last place of a ship that is gone stands
const DARK := 0.25    # s into the dark, and the same out of it

var arena: Node
var controller: Node
var ship: Node = null      # whose view this is; null while you read why, or in the dark
var since := -1.0          # s your team is out; -1 = it plays
var plate := Rect2()
var said := ""             # guard: the plate's words this frame
var keys_shown := false    # guard
var keys_said := ""
var _id := 0               # the ship last watched, also after it is gone
var _team := -1            # the team it flew for
var _to := 0               # the ship that comes next, after the dark
var _dark := 0.0
var _gone := -1.0          # s since it is gone; -1 = it is there
var _name := ""
var _seen := {}            # ship -> [when you left it, whether it was in a fight then]
var _trail: Array = []     # the ships before this one, for Q

const FRESH := 20.0        # s a ship you have just seen is not shown again while there are others


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Do you watch at this moment (your team is out, you have no body)?
func on() -> bool:
	return since >= 0.0


## Why your team is out still stands over your last picture.
func reading() -> bool:
	return on() and since < READ


## Every tick without a body. False: you play.
func step(me: Dictionary, delta: float) -> bool:
	if not arena.team_out(int(me.get("team", -1))) or int(me.get("ship", 0)) != 0 or int(me.get("walk", 0)) != 0:
		stop()
		return false
	since = maxf(since, 0.0) + delta
	if reading():
		queue_redraw()
		return true
	if _id == 0 and _to == 0:   # the line under the globe says it from here on
		controller.news_read("YOUR TEAM IS OUT")
	var eyes: int = arena.eyes(multiplayer.get_unique_id())
	if not is_instance_valid(ship):
		ship = null
	if _id != 0 and _gone < 0.0 and (ship == null or not ship.alive or ship.team != _team or arena.team_out(_team)):
		# What became of it stands where it was, then the next one of its team.
		_name = "%s %s" % [_name, "is destroyed" if ship == null or not ship.alive else "is out" if arena.team_out(_team) else "was taken by " + str(Clarity.TEAM_NAMES[int(ship.team) % 4])]
		_gone = 0.0
	if _gone >= 0.0:
		_gone += delta
	if _to == 0 and (_id == 0 or _gone >= GONE):
		var next := _first(eyes)
		if next != null:
			_go(next, _team != int(next.team))
	if _to != 0:
		var s: Node = arena.ships.get(_to)
		if s == null or not s.alive or arena.team_out(s.team):
			_to = 0   # it went while you were on the way
		else:
			_dark = minf(1.0, _dark + delta / DARK)
			if _dark >= 1.0 and eyes == int(s.team):
				_show(s)
	elif _dark > 0.0:
		_dark = maxf(0.0, _dark - delta / DARK)
	queue_redraw()
	return true


func stop() -> void:
	if on():
		since = -1.0
		ship = null
		_id = 0
		_team = -1
		_to = 0
		_dark = 0.0
		_gone = -1.0
		_seen = {}
		_trail = []
		plate = Rect2()
		said = ""
		queue_redraw()


## E (1): the next ship, those in a fight first. Q (-1): back to the one before.
func turn(by: int) -> void:
	if not on() or reading():
		return
	var s := next() if by > 0 else before()
	if s == null:
		return
	var here := _to if _to != 0 else _id
	var left: Node = arena.ships.get(here)
	if left != null:
		_seen[here] = [since, fights(left)]
	if by > 0:
		_trail.append(here)
		if _trail.size() > 40:
			_trail.pop_front()
	else:
		_trail = _trail.slice(0, _trail.rfind(s.ship_id))
	_go(s, s.team != _team)


func fights(s: Node) -> bool:
	return s != null and is_instance_valid(s) and s.alive and ShipSystems.in_fight(s, arena)


## The ship E goes to: one in a fight you have not just seen, else the next one
## in the round you have not just seen, else the next one.
func next() -> Node:
	var here := _to if _to != 0 else _id
	var all := around()
	var ids := all.map(func(s: Node) -> int: return s.ship_id)
	var at := ids.find(here)
	if at < 0:   # it is gone: from the first of its team
		at = maxi(0, all.map(func(s: Node) -> int: return s.team).find(_team)) - 1
	var round := range(1, all.size() + 1).map(func(k: int) -> Node: return all[posmod(at + k, all.size())]).filter(func(s: Node) -> bool: return s.ship_id != here)
	if round.is_empty():
		return null
	var calm: Node = null
	for s: Node in round:
		var was: Array = _seen.get(s.ship_id, [-INF, false])
		if fights(s) and (since - was[0] > FRESH or not was[1]):
			return s
		if calm == null and since - was[0] > FRESH:
			calm = s
	if calm != null:
		return calm
	_seen = {}   # once round: the fights come first again
	for s: Node in round:
		if fights(s):
			return s
	return round[0]


## The ship Q goes back to; null = there is none.
func before() -> Node:
	var all := around()
	for k in range(_trail.size() - 1, -1, -1):
		for s: Node in all:
			if s.ship_id == _trail[k] and s.ship_id != (_to if _to != 0 else _id):
				return s
	return null


func _go(s: Node, dark: bool) -> void:
	if dark or _to != 0:
		_to = s.ship_id
		if arena.eyes(multiplayer.get_unique_id()) != int(s.team):
			arena.watch_team.rpc_id(1, int(s.team))
	else:
		_show(s)


func _show(s: Node) -> void:
	ship = s
	_id = s.ship_id
	_team = s.team
	_to = 0
	_gone = -1.0


## Every ship you can watch: one team after the other, in each ships with a person
## first, the Outpost last.
func around() -> Array:
	var out := []
	var key := {}
	for id in arena.ships:
		var s: Node = arena.ships[id]
		if not s.alive or s.team < 0 or s.team > 3 or arena.team_out(s.team) or s.get("stowed") == true or FieldPost.is_post(s):
			continue
		key[id] = s.team * 10 + (2 if MatchRules.is_base(s) else 0 if CoreWords.who_flies(arena, s) != s.mark_name() else 1)
		out.append(s)
	out.sort_custom(func(a: Node, b: Node) -> bool: return key[a.ship_id] < key[b.ship_id] or key[a.ship_id] == key[b.ship_id] and a.ship_id < b.ship_id)
	return out


## Where it opens and goes on: the team's ship nearest to the last one, else one
## in a fight, else its first.
func _first(team: int) -> Node:
	var own := around().filter(func(s: Node) -> bool: return s.team == team)
	if own.is_empty():
		own = around()
	if own.is_empty():
		return null
	var last: Node = arena.ships.get(_id if _id != 0 else int(controller.my().get("last_ship", 0)))
	var best: Node = null
	var near := INF
	for s: Node in own:
		if last != null and s != last and not MatchRules.is_base(s) and arena.same_system(last, s) and s.global_position.distance_to(last.global_position) < near:
			near = s.global_position.distance_to(last.global_position)
			best = s
	if best != null:
		return best
	for s: Node in own:
		if ShipSystems.in_fight(s, arena):
			return s
	return own[0]


func _draw() -> void:
	said = ""
	plate = Rect2()
	keys_shown = false
	if not on():
		return
	if _dark > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, _dark))
	if reading() or _team < 0:
		return
	var font := ThemeDB.fallback_font
	if is_instance_valid(ship):   # everything else keeps off it, as off your own
		var at_ship = controller._pilot_hud._ship_rect(ship, controller._pilot_hud._view())
		if at_ship != null:
			Clarity.own_ship_rect = at_ship
			Clarity.own_ship_frame = Engine.get_process_frames()
	if ship != null and _gone < 0.0:
		var who := CoreWords.who_flies(arena, ship)
		_name = ship.mark_name() if who == ship.mark_name() else "%s's %s" % [who, ship.mark_name()]
	var fs := 20
	var a := "WATCHING "
	var b: String = Clarity.TEAM_NAMES[_team] + ": "
	var c := FIGHTS if ship != null and _gone < 0.0 and fights(ship) else ""
	said = a + b + _name + c
	var wa := font.get_string_size(a, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var wb := font.get_string_size(b, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w := TeamSign.ROOM + wa + wb + font.get_string_size(_name + c, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 24.0
	plate = Rect2(roundf((size.x - w) * 0.5), 10.0, w, 34.0)
	draw_rect(plate, Color(0.02, 0.03, 0.06, 0.86))
	var at := plate.position + Vector2(12, 24)
	TeamSign.before(self, at, fs, _team)
	at.x += TeamSign.ROOM
	draw_string(font, at, a, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	draw_string(font, at + Vector2(wa, 0), b, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Clarity.ink(Clarity.glow(_team)))
	draw_string(font, at + Vector2(wa + wb, 0), _name + c, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	Clarity.add_block(plate)
	if around().size() > 1 and not Clarity.map_open:
		_keys(font)


const FIGHTS := " · in a fight"

func _keys(font: Font) -> void:
	keys_shown = true
	var fs := 14
	var row := [["E", "next ship" + (FIGHTS if fights(next()) else "")]]
	if before() != null:
		row.push_front(["Q", "back"])
	keys_said = " ".join(row.map(func(k: Array) -> String: return "[%s] %s" % k))
	var w := -18.0
	for k: Array in row:
		w += 32.0 + font.get_string_size(k[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 18.0
	var box := Rect2(roundf((size.x - w) * 0.5) - 10.0, size.y - 46.0, w + 20.0, 32.0)
	draw_rect(box, Color(0, 0, 0, 0.7))
	var x := box.position.x + 10.0
	for e: Array in row:
		var k: String = e[0]
		var cap := Rect2(x, box.position.y + 5.0, 24.0, 22.0)
		draw_rect(cap, Color(0.02, 0.03, 0.06, 0.9))
		draw_rect(cap, Color.WHITE, false, 1.5)
		Clarity.key_string(self, font, Vector2(x + 12.0 - font.get_string_size(k, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x * 0.5, box.position.y + 21.0), k, fs, Color.WHITE)
		draw_string(font, Vector2(x + 32.0, box.position.y + 21.0), e[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
		x += 32.0 + font.get_string_size(e[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 18.0
	Clarity.add_block(box)
