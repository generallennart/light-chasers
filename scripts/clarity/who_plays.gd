class_name WhoPlays
extends Node
## Who is in this match and for which team: the first thing ten people round a table shout.
## You read your own team and against whom when you come in; the others read one quiet line
## when somebody comes or goes; the Esc page lists everybody. Only the team, never where.

const LEAVE_WAIT := 4.0   # s: somebody whose line broke for a moment comes back unsaid

var arena: Node
var controller: Node
var _known := {}          # peer -> [name, team]
var _gone := {}           # peer -> seconds missing
var _left := {}           # name -> true: said to have left
var _me_said := false
var _clock := 0.0


## The people of a match by team: [[peer, name], ...] per team, teams without one left empty.
static func by_team(crew: Dictionary, names: Dictionary, teams: int) -> Array:
	var out := []
	for t in teams:
		out.append([])
	for p in crew:
		var t := int(crew[p].get("team", -1))
		if names.has(p) and BotBoard.person(crew[p]) and t >= 0 and t < teams:
			out[t].append([p, str(names[p])])
	for l: Array in out:
		l.sort_custom(func(a, b): return a[1].naturalnocasecmp_to(b[1]) < 0)
	return out


static func _listed(names: Array) -> String:
	return names[0] if names.size() == 1 else ", ".join(names.slice(0, -1)) + " and " + names[-1]


## "YOU PLAY FOR RED with Mia · against Dana". Many names: the teams instead.
static func my_line(teams: Array, me: int) -> String:
	var mine := -1
	for t in teams.size():
		if teams[t].any(func(p): return p[0] == me):
			mine = t
	if mine < 0:
		return ""
	var mates: Array = teams[mine].filter(func(p): return p[0] != me).map(func(p): return p[1])
	var foes := []
	var sides := []
	for t in teams.size():
		if t != mine and not teams[t].is_empty():
			sides.append(Clarity.TEAM_NAMES[t % 4])
			foes.append_array(teams[t].map(func(p): return p[1]))
	var out: String = "YOU PLAY FOR %s" % Clarity.TEAM_NAMES[mine % 4]
	if mates.size() in [1, 2, 3]:
		out += " with " + _listed(mates)
	return out + " · against " + ("bots" if foes.is_empty() else _listed(foes if foes.size() <= 3 else sides))


static func came_line(who: String, team: int) -> String:
	return "%s plays for %s" % [who, Clarity.TEAM_NAMES[team % 4]]


static func back_line(who: String) -> String:
	return "%s is back" % who


static func left_line(who: String) -> String:
	return "%s left the game" % who


func _process(delta: float) -> void:
	_clock += delta
	if _clock < 0.5 or not arena.match_rules or LoadingScreen.active != null:
		return
	var dt := _clock
	_clock = 0.0
	var me := multiplayer.get_unique_id()
	var teams := by_team(arena.crew, Net.players, arena.team_count())
	var here := {}
	for t in teams.size():
		for p in teams[t]:
			if p[0] == me or not arena.crew[p[0]].get("covered", false):   # still choosing on their cover
				here[p[0]] = [p[1], t]
	if not here.has(me):
		return
	if not _me_said:
		_me_said = true
		_known = here
		if Net.players.size() > 1:
			controller._show_notice(my_line(teams, me))
		return
	for p in here:
		_gone.erase(p)
		if not _known.has(p) and not _known.values().any(func(k): return k[0] == here[p][0]):   # back under the same name: nothing to say
			controller._show_notice(back_line(here[p][0]) if _left.has(here[p][0]) else came_line(here[p][0], here[p][1]))
			_left.erase(here[p][0])
		_known[p] = here[p]
	for p in _known.keys():
		if here.has(p):
			continue
		_gone[p] = float(_gone.get(p, 0.0)) + dt
		if _gone[p] >= LEAVE_WAIT:
			var who: String = _known[p][0]
			_known.erase(p)
			_gone.erase(p)
			if not here.values().any(func(k): return k[0] == who):
				_left[who] = true
				controller._show_notice(left_line(who))


## The list on the Esc page: a row per team, its sign, its name, its people.
static func rows(arena_: Node, me: int) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var teams := by_team(arena_.crew, Net.players, arena_.team_count())
	for t in teams.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.tooltip_text = "Teams are chosen while joining."
		var sign := Control.new()
		sign.custom_minimum_size = Vector2(22, 22)
		var team: int = t
		sign.draw.connect(func(): TeamSign.draw(sign, Vector2(11, 11), 9.0, team))
		row.add_child(sign)
		var name := MenuLook.title(Clarity.TEAM_NAMES[t % 4], 16)
		name.custom_minimum_size.x = 70
		row.add_child(name)
		var who: Array = teams[t].map(func(p): return p[1] + (" (you)" if p[0] == me else ""))
		var said := ", ".join(who) if who else "bots"
		if arena_.team_out(t):
			said = "OUT · " + said
		row.add_child(MenuLook.text(said, 16, MenuLook.WORD if who else MenuLook.SOFT, 210))
		box.add_child(row)
	return box
