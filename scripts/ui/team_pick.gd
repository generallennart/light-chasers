class_name TeamPick
extends VBoxContainer
## The teams on the loading cover: who plays where, and a click changes your own.
## Before you wake or not at all (vision, 29 Dec): a home shows where a Core lies.
## Whoever clicks nothing wakes where the game put them.

const READ := 6.0      # s the choice stands at least when there is anybody to choose

var _line: Label
var _row: HBoxContainer
var _shown := ""       # what is drawn, to build it again only when it changes
var _born := 0         # ticks when it first stood
var _mouse := -1       # the match's own mouse mode, given back at the end
var _people := false


func _init() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)
	_line = MenuLook.title("", 26, MenuLook.LIT)
	_line.add_theme_constant_override("outline_size", 5)   # it stands on the picture itself
	_line.add_theme_color_override("font_outline_color", Color(0.01, 0.015, 0.03, 0.85))
	add_child(_line)
	_row = HBoxContainer.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override("separation", 12)
	add_child(_row)
	var gap := Control.new()
	gap.custom_minimum_size.y = 14
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(gap)


## "YOU JOIN RED with Dana": the big line over the teams.
static func join_line(teams: Array, team: int, me: int, back := false) -> String:
	var mates: Array = teams[team].filter(func(p): return p[0] != me).map(func(p): return p[1])
	return "%s %s%s" % ["YOU PLAY ON FOR" if back else "YOU JOIN", Clarity.TEAM_NAMES[team % 4], "" if mates.is_empty() else " with " + WhoPlays._listed(mates)]


func fill(arena: Node) -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	var me := multiplayer.get_unique_id()
	if arena == null or arena.get("match_rules") == null or arena.get("tutorial") != null or not arena.crew.has(me):
		return
	var teams := WhoPlays.by_team(arena.crew, Net.players, arena.team_count())
	var mine := int(arena.crew[me].team)
	var free: bool = arena.may_choose_team(me)
	_people = free and teams.any(func(l): return l.any(func(p): return p[0] != me))
	if mine < 0 or mine >= teams.size():
		return
	if _born == 0:
		_born = Time.get_ticks_msec()
	visible = true
	if free:
		if _mouse < 0 or Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			_mouse = Input.mouse_mode if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE else maxi(_mouse, 0)
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var now := str([teams, mine, free, range(teams.size()).map(func(t): return arena.team_out(t))])
	if now == _shown:
		return
	_shown = now
	_line.text = join_line(teams, mine, me, arena.crew[me].get("back", false)) + ("  ·  click a team to change" if free else "")
	for c in _row.get_children():
		_row.remove_child(c)
		c.queue_free()
	if not free:
		return
	if _clicks.is_empty():
		for a in OS.get_cmdline_user_args():   # guard: a real mouse click on this team's card
			if a.begins_with("--pick-click="):
				_clicks = [int(a.trim_prefix("--pick-click="))]
				_click.call_deferred(_clicks[0])
	for t in teams.size():
		_row.add_child(_card(arena, teams[t], t, t == mine, me))


var _clicks := []

func _click(team: int) -> void:
	await get_tree().create_timer(1.0).timeout
	var at: Vector2 = (_row.get_child(team) as Control).get_global_rect().get_center()
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		Input.parse_input_event(e)
		await get_tree().process_frame


func _card(arena: Node, people: Array, team: int, mine: bool, me: int) -> Button:
	var names: Array = people.map(func(p): return "you" if p[0] == me else p[1])
	if names.size() > 4:   # a card's width; the big line names your own mates
		names = names.slice(0, 3) + ["%d more" % (names.size() - 3)]
	var who := ", ".join(names) if people else "bots"
	var out: bool = arena.team_out(team)
	var b := MenuLook.choice("      " + Clarity.TEAM_NAMES[team % 4], "OUT" if out else who, mine)
	b.custom_minimum_size.x = 280 if arena.team_count() > 2 else 340
	b.disabled = out
	b.focus_mode = Control.FOCUS_NONE
	var sign := Control.new()
	sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(sign)
	sign.draw.connect(func(): TeamSign.draw(sign, Vector2(35, 22), 9.0, team))
	b.pressed.connect(func(): arena.choose_team.rpc_id(1, team))
	return b


## Is the mouse over the teams? Everything else on the cover hears no click.
func over(at: Vector2) -> bool:
	return visible and _row.get_child_count() > 0 and _row.get_global_rect().has_point(at)


## Long enough to be read and clicked? With nobody else in the match nobody waits.
func read() -> bool:
	return not _people or _born > 0 and Time.get_ticks_msec() - _born >= READ * 1000.0


func shut() -> void:
	if _born > 0:
		print("[loading] the teams stood %.1f s, %s" % [(Time.get_ticks_msec() - _born) / 1000.0, "held for them" if _people else "nobody to wait for"])
	for b in _row.get_children():
		b.disabled = true
	if _mouse >= 0:
		Input.mouse_mode = _mouse as Input.MouseMode
