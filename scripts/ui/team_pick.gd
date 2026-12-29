class_name TeamPick
extends VBoxContainer
## The teams on the loading cover: who plays where, and a click changes your own.
## Before you wake or not at all (vision, 29 Dec): a home shows where a Core lies.
## Whoever clicks nothing wakes where the game put them.

static var READ := 6.0      # s the choice stands at least when there is anybody to choose ...
static var ALL := 20.0      # ... and never longer than this for all clicks together

var _line: Label
var _says: Label       # what a click does, and the count
var _sign: Control
var _team := 0
var _row: HBoxContainer
var _shown := ""       # what is drawn, to build it again only when it changes
var _born := 0         # ticks when it first stood
var _since := 0        # ticks of the last change of team: the six seconds start again
var _go := false       # they clicked the team they are in: no more waiting
var loaded := false    # the game behind the cover is ready (LoadingScreen)
var _mouse := -1       # the match's own mouse mode, given back at the end
var _people := false


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pick-read="):   # dev: the count on a computer that loads for minutes
			READ = float(a.trim_prefix("--pick-read="))
			ALL = maxf(ALL, READ)
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 8)
	# Its own dark band: the picture behind may be a star.
	var band := PanelContainer.new()
	band.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", MenuLook.box(Color(0.01, 0.015, 0.03, 0.88), Color.TRANSPARENT, 0, Vector2(14, 6), 4))
	add_child(band)
	var words := HBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_theme_constant_override("separation", 12)
	band.add_child(words)
	_sign = Control.new()
	_sign.custom_minimum_size = Vector2(28, 28)
	_sign.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sign.draw.connect(func(): TeamSign.draw(_sign, Vector2(14, 14), 10.0, _team))
	words.add_child(_sign)
	_line = MenuLook.title("", 26, MenuLook.LIT)
	words.add_child(_line)
	_says = MenuLook.text("", 18, MenuLook.WORD, 0)
	_says.autowrap_mode = TextServer.AUTOWRAP_OFF
	_says.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_child(_says)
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
		_since = _born
	visible = true
	if free:
		if _mouse < 0 or Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			_mouse = Input.mouse_mode if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE else maxi(_mouse, 0)
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if mine != _team and _shown != "":
		_since = Time.get_ticks_msec()   # moved: time to look again
		_go = false
	_team = mine
	_says.text = _saying(free)
	_says.visible = _says.text != ""
	var now := str([teams, mine, free, range(teams.size()).map(func(t): return arena.team_out(t))])
	if now == _shown:
		return
	_shown = now
	_line.text = join_line(teams, mine, me, arena.crew[me].get("back", false))
	_sign.queue_redraw()
	for c in _row.get_children():
		_row.remove_child(c)
		c.queue_free()
	if not free:
		return
	if _clicks.is_empty():
		for a in OS.get_cmdline_user_args():   # guard: real mouse clicks on these teams' cards
			if a.begins_with("--pick-click="):
				_clicks = Array(a.trim_prefix("--pick-click=").split(","))
				_click_all.call_deferred()
	for t in teams.size():
		_row.add_child(_card(arena, teams[t], t, t == mine, me))


var _clicks := []

func _click_all() -> void:
	for t in _clicks:
		await get_tree().create_timer(2.0).timeout
		await _click(int(t))


func _click(team: int) -> void:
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
	b.pressed.connect(func():
		if team == _team:
			_go = true
		else:
			arena.choose_team.rpc_id(1, team))
	return b


## Is the mouse over the teams? Everything else on the cover hears no click.
func over(at: Vector2) -> bool:
	return visible and _row.get_child_count() > 0 and _row.get_global_rect().has_point(at)


## What a click does. The count runs only when nothing but the reading holds the cover:
## while the game still loads, the bar speaks alone.
func _saying(free: bool) -> String:
	if not free:
		return ""
	var left := left_secs()
	if _go:
		return "" if loaded else "starts when it is loaded"
	if not _people or left <= 0.0:   # it starts by itself as soon as it is loaded
		return "" if loaded else "click another team to change"
	return "click your team to start, another to change" + ("  ·  starts in %d s" % ceili(left) if loaded else "")


func left_secs() -> float:
	var now := Time.get_ticks_msec()
	return minf(READ - (now - _since) / 1000.0, ALL - (now - _born) / 1000.0)


## Long enough to be read and clicked? With nobody else in the match nobody waits.
func read() -> bool:
	return not _people or _go or _born > 0 and left_secs() <= 0.0


func shut() -> void:
	if _born > 0:
		print("[loading] the teams stood %.1f s, %s" % [(Time.get_ticks_msec() - _born) / 1000.0, "held for them" if _people else "nobody to wait for"])
	for b in _row.get_children():
		b.disabled = true
	if _mouse >= 0:
		Input.mouse_mode = _mouse as Input.MouseMode
