extends Control
## The start menu: FLIGHT SCHOOL, PLAY WITH FRIENDS, PLAY ALONE, BUILDER, SETTINGS, QUIT.
## A game found on the network can be joined with one press from the first page.

const ARENA := "res://scenes/combat_arena.tscn"
const BUILDER := "res://scenes/ship_builder.tscn"
const SEARCH_TIME := 1.5

var _status: Label
var _name_edit: LineEdit
var _ip_edit: LineEdit
var _game_list: VBoxContainer
var _play: Button
var _bots: OptionButton
var _scenario: OptionButton
var _my_ship: OptionButton
var _bring_box: CheckBox
var _enemy_ship: OptionButton
var _duel_row: HBoxContainer
var _swap: CheckBox
var _fleet_info: Label
var _teams: OptionButton
var _pirates: OptionButton
var _economy: OptionButton
var _net_note: Label          # what joining a quick fight means for your ship


func _ready() -> void:
	if FirstStart.needed():   # no menu yet: it comes when the game is prepared
		FirstStart.begin(get_tree())
		return
	# Back from a builder test flight: the menu's own mode returns.
	if Net.settings.has("mode_before_test"):
		Net.settings.mode = Net.settings["mode_before_test"]
		Net.settings.erase("mode_before_test")
	if Net.settings.has("recipe_before"):   # ... and so do its galaxy and bots
		if Net.settings.recipe_before.is_empty():
			Net.settings.erase("recipe")
		else:
			Net.settings.recipe = Net.settings.recipe_before
		Net.settings.bots = Net.settings.bots_before
		Net.settings.erase("recipe_before")
		Net.settings.erase("bots_before")
	for k in ["lab_my_count", "lab_enemy_count"] if Net.settings.has("fly_here") else []:
		Net.settings.erase(k)
	Net.settings.erase("fly_here")
	TestFlight.end()
	_build_ui()
	Net.games_changed.connect(_refresh_games)
	Net.session_started.connect(_on_session_started)
	Net.session_failed.connect(func(r): _set_status(r); _set_buttons(true))
	_refresh_games(Net.games())
	if Net.last_fail != "":
		_set_status(Net.last_fail)
		show_notice(Net.last_fail)
		Net.last_fail = ""
	_handle_command_line()
	if not GalaxiesPanel.flown.is_empty():   # back from FLY HERE: the editor as you left it
		_open_galaxies()


## The start page: six choices, the ships beside them, nothing to set (vision, 29 Dec).
## Everything that can be set lies one press deeper: PLAY WITH FRIENDS, PLAY ALONE, and
## from both CHANGE THE RULES; the TEST LAB opens from Settings. A game found on the
## network gets a big plate of its own, in a place that is kept free for it.
const COLUMN := 430.0
var _home: Control
var _pages := {}              # id -> Control
var _page := ""               # the one that is open, "" = the start page
var _back: Array[String] = []
var _join_plate: PanelContainer
var _veil: TextureRect
var _pickers := {}            # Net.settings key -> [OptionButton, ...]: all show the same pick
var _together_btns: Array[Button] = []

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = MenuLook.theme()
	var bg := ColorRect.new()
	bg.color = MenuLook.GROUND
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# Live 3D backdrop (art): a fleet drifting past a planet. The dark behind the words
	# fades out to the right, so the ships are never behind glass.
	add_child(MenuBackdrop.new())
	var g := Gradient.new()
	g.set_color(0, Color(0.01, 0.015, 0.03, 0.9))
	g.set_color(1, Color(0.01, 0.015, 0.03, 0.0))
	g.add_point(0.45, Color(0.01, 0.015, 0.03, 0.72))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 128
	gt.height = 4
	_veil = TextureRect.new()
	_veil.texture = gt
	_veil.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	_veil.anchor_right = 0.62
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_veil)

	_status = Label.new()   # what went wrong is shown by show_notice; the line keeps the last words
	_status.visible = false
	add_child(_status)
	_build_home()
	_build_join_plate()
	_build_friends()
	_build_alone()
	_build_rules()
	_build_lab()
	_show_page("")
	_refresh_fleet()


func _build_home() -> void:
	_home = Control.new()
	_home.name = "Home"
	_home.set_anchors_preset(Control.PRESET_FULL_RECT)
	_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_home)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 9)
	col.anchor_bottom = 1.0
	col.offset_left = 56
	col.offset_right = 56 + COLUMN
	col.offset_top = 28
	col.offset_bottom = -22
	_home.add_child(col)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/textures/brand/title.png")
	logo.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	logo.custom_minimum_size = Vector2(COLUMN, 84)
	col.add_child(logo)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	col.add_child(gap)

	var Tut = load("res://scripts/tutorial/tutorial.gd")
	var fresh: bool = Tut.done_chapters().is_empty()
	var school := MenuLook.choice("FLIGHT SCHOOL", "New here? Start with this. A short story, alone." if fresh else "Done. Play it again any time.", fresh)
	school.pressed.connect(func(): _start_tutorial(Tut.next_chapter()))
	col.add_child(school)
	if fresh:   # while a friend's game waits, JOIN is the one lit plate
		var calm := MenuLook.choice("FLIGHT SCHOOL", "New here? Start with this. A short story, alone.")
		calm.pressed.connect(func(): _start_tutorial(Tut.next_chapter()))
		calm.visible = false
		col.add_child(calm)
		_school = [school, calm]
	_play = MenuLook.choice("PLAY WITH FRIENDS", "One of you starts a game, the others join it.", not fresh)
	_play.pressed.connect(func(): _show_page("friends"))
	col.add_child(_play)
	for c in [
			["PLAY ALONE", "Against bots, or short drills to practise.", func(): _show_page("alone")],
			["BUILDER", "Design your own ship and test it.", func(): get_tree().change_scene_to_file(BUILDER)],
			["SETTINGS", "Screen, graphics, sound and keys.", _open_settings],
			["QUIT", "", func(): get_tree().quit()]]:
		var b := MenuLook.choice(c[0], c[1], false, 62.0 if c[1] != "" else 44.0)
		b.pressed.connect(c[2])
		col.add_child(b)
	(school if fresh else _play).grab_focus.call_deferred()

	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(fill)
	var who := HBoxContainer.new()
	who.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = "Your name"
	l.add_theme_color_override("font_color", MenuLook.SOFT)
	who.add_child(l)
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Your name"
	_name_edit.text = Net.player_name
	_name_edit.max_length = 24
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_changed.connect(func(t: String):
		if t.strip_edges() != "":
			Net.keep_name(t.strip_edges()))
	who.add_child(_name_edit)
	col.add_child(who)
	var version := Label.new()
	version.name = "Version"
	version.text = "%s  ·  F11: full screen or window" % Net.version
	version.add_theme_font_size_override("font_size", 14)
	version.add_theme_color_override("font_color", MenuLook.SOFT)
	col.add_child(version)


func _open_settings() -> void:
	Quality.load_settings()
	GameSettings.load_settings()
	var sp := SettingsPanel.new()
	sp.lab.connect(func(): _show_page("lab"))
	add_child(sp)


var _school: Array = []   # [lit, calm]: the same button in two dresses


## A friend's game: seen at once, joined with one press, wherever one is in the menu.
func _build_join_plate() -> void:
	_join_plate = PanelContainer.new()
	_join_plate.name = "GameFound"
	_join_plate.add_theme_stylebox_override("panel", MenuLook.box(MenuLook.PLATE, MenuLook.LIT, 3, Vector2(20, 14)))
	_join_plate.anchor_left = 1.0
	_join_plate.anchor_right = 1.0
	_join_plate.offset_left = -620
	_join_plate.offset_right = -40
	_join_plate.offset_top = 32
	_join_plate.visible = false
	_home.add_child(_join_plate)


func _fill_join_plate(games: Array) -> void:
	for c in _join_plate.get_children():
		_join_plate.remove_child(c)
		c.queue_free()
	var others := Net.other_games()
	_join_plate.visible = not games.is_empty() or not others.is_empty()
	if not _school.is_empty():
		_school[0].visible = games.is_empty()
		_school[1].visible = not games.is_empty()
	if not _join_plate.visible:
		return
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_join_plate.add_child(v)
	if games.is_empty():
		v.add_child(MenuLook.title("A FRIEND HAS ANOTHER VERSION", 22))
		v.add_child(MenuLook.text(Net.other_version(others[0]), 16, MenuLook.WORD, 500))
	else:
		v.add_child(MenuLook.title("GAME FOUND" if games.size() == 1 else "GAMES FOUND", 22))
		for g in games.slice(0, 3):
			v.add_child(_join_row(g))
	_join_plate.reset_size()


## One game on the network: whose, what, how many, JOIN.
func _join_row(g: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var t := VBoxContainer.new()
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.add_theme_constant_override("separation", 0)
	row.add_child(t)
	var a := MenuLook.title(str(g.name), 26)
	a.clip_text = true
	t.add_child(a)
	var n := int(g.players)
	var d := Label.new()
	d.text = "%s · %d player%s" % ["Galaxy match" if str(g.get("mode", "test")) == "galaxy" else "Quick fight", n, "" if n == 1 else "s"]
	d.add_theme_color_override("font_color", MenuLook.SOFT)
	t.add_child(d)
	var j := MenuLook.choice("JOIN", "", true, 66)
	(j.get_child(0).get_child(0) as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	j.custom_minimum_size.x = 130
	j.set_meta("starts", true)
	j.pressed.connect(_start_join.bind(g.ip, g.port))
	row.add_child(j)
	return row


## Who you are aboard: one of eight. Beside the match it is for, with what it means;
## the first page does not ask a newcomer (vision, 29 Dec).
func _race_row(parent: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var b := RacePanel.button(self)
	b.custom_minimum_size = Vector2(230, 40)
	row.add_child(b)
	var l := Label.new()
	l.text = "What you are aboard. Human is good at everything."
	l.add_theme_color_override("font_color", MenuLook.SOFT)
	row.add_child(l)
	parent.add_child(row)


# --- The pages ---------------------------------------------------------------

## A page beside the ships: its name, BACK, and room that scrolls when it must.
func _new_page(id: String, title: String, says: String, wide := 760.0) -> VBoxContainer:
	var p := PanelContainer.new()
	p.name = "Page_" + id
	p.add_theme_stylebox_override("panel", MenuLook.box(MenuLook.PLATE, Color(0.42, 0.5, 0.63, 0.45), 1, Vector2(26, 20), 6))
	p.anchor_bottom = 1.0
	p.offset_left = 40
	p.offset_right = 40 + wide
	p.offset_top = 28
	p.offset_bottom = -28
	p.visible = false
	add_child(p)
	_pages[id] = p
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var t := MenuLook.title(title, 32)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var back := Button.new()
	back.name = "Back"
	back.text = "BACK   Esc"
	back.custom_minimum_size = Vector2(130, 40)
	back.pressed.connect(_go_back)
	head.add_child(back)
	if says != "":
		v.add_child(MenuLook.text(says))
	var roll := ScrollContainer.new()
	roll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(roll)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roll.add_child(body)
	return body


func _show_page(id: String, remember := true) -> void:
	if remember and id != "" and id != _page:
		_back.append(_page)
	if id == "":
		_back.clear()
	_page = id
	_home.visible = id == ""
	for k in _pages:
		_pages[k].visible = k == id
	_sync_pickers()
	_refresh_fleet()
	if id != "":
		var back := _pages[id].find_child("Back", true, false) as Button
		back.grab_focus.call_deferred()


func _go_back() -> void:
	var to: String = _back.pop_back() if not _back.is_empty() else ""
	_show_page(to, false)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_pressed() and not event.is_echo() and (event as InputEventKey).keycode == KEY_ESCAPE and _page != "":
		get_viewport().set_input_as_handled()
		_go_back()


func _section(parent: Control, words: String) -> void:
	var l := MenuLook.title(words, 19, MenuLook.SKY)
	parent.add_child(l)


func _build_friends() -> void:
	var v := _new_page("friends", "PLAY WITH FRIENDS", "Everybody is on the same network and has the same version of the game (%s)." % Net.version)
	_section(v, "JOIN A GAME")
	_game_list = VBoxContainer.new()
	_game_list.add_theme_constant_override("separation", 8)
	v.add_child(_game_list)
	# Joining a quick fight: you crew the team's ship unless you bring yours.
	_duel_row = HBoxContainer.new()
	_duel_row.add_theme_constant_override("separation", 10)
	var yl := Label.new()
	yl.text = "Your ship:"
	_duel_row.add_child(yl)
	_my_ship = _ship_picker("my_ship")
	_duel_row.add_child(_my_ship)
	v.add_child(_duel_row)
	_bring_box = CheckBox.new()
	_bring_box.text = "Bring my own ship"
	_bring_box.tooltip_text = "Your pick joins your team's fleet and you fly it.\nOff: you crew your team's ship, and offer yours to the host."
	_bring_box.button_pressed = Net.bring_own
	_bring_box.toggled.connect(func(on): Net.bring_own = on; _refresh_fleet())
	v.add_child(_bring_box)
	_net_note = MenuLook.text("", 16, MenuLook.WORD)
	_net_note.visible = false
	v.add_child(_net_note)
	_section(v, "START A GAME")
	var big := MenuLook.choice("GALAXY MATCH", "The whole game: star systems, mining, bases, big ships. About an hour.", true, 70)
	big.set_meta("starts", true)
	big.pressed.connect(func(): _start_mine("galaxy"))
	v.add_child(big)
	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 10)
	var sl := Label.new()
	sl.text = "Friends play:"
	sides.add_child(sl)
	for k in [["AGAINST EACH OTHER", false], ["TOGETHER AGAINST BOTS", true]]:
		var b := Button.new()
		b.toggle_mode = true
		b.set_meta("on", k[1])
		b.set_meta("word", k[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 40)
		b.add_theme_stylebox_override("pressed", MenuLook.box(Color(0.2, 0.26, 0.38), Color.WHITE, 2))
		b.add_theme_stylebox_override("hover_pressed", MenuLook.box(Color(0.24, 0.31, 0.45), Color.WHITE, 2))
		b.pressed.connect(func(): _set_together(k[1]))
		_together_btns.append(b)
		sides.add_child(b)
	v.add_child(sides)
	var quick := MenuLook.choice("QUICK FIGHT", "One star system, ships ready, fight at once.", false, 62)
	quick.set_meta("starts", true)
	quick.pressed.connect(func(): _start_mine("test"))
	v.add_child(quick)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var rules := Button.new()
	rules.text = "CHANGE THE RULES..."
	rules.custom_minimum_size = Vector2(230, 40)
	rules.pressed.connect(func(): _show_page("rules"))
	row.add_child(rules)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "Address, if none shows"
	_ip_edit.custom_minimum_size = Vector2(230, 0)
	_ip_edit.text_submitted.connect(func(t): _start_join(t.strip_edges()))
	row.add_child(_ip_edit)
	var join_ip := Button.new()
	join_ip.text = "Join address"
	join_ip.pressed.connect(func(): _start_join(_ip_edit.text.strip_edges()))
	row.add_child(join_ip)
	v.add_child(row)
	_race_row(v)


## Two friends always landed in opposite teams (vision, 28 Dec): the host may put
## everybody into the first one. Bots fly the others then.
func _set_together(on: bool) -> void:
	Net.settings.together = on
	Net.settings.galaxy_bots = on or bool(Net.settings.get("galaxy_bots", false)) and not bool(get_meta("bots_for_together", false))
	set_meta("bots_for_together", on)
	_show_sides.call()


var _show_sides := func() -> void: pass   # the rules page sets it


func _build_alone() -> void:
	var v := _new_page("alone", "PLAY ALONE", "")
	var tr := MenuLook.choice("TRAINING", "Short drills, one for each part of the game, with a page of pictures.", false, 66)
	tr.name = "Training"
	tr.pressed.connect(_open_training)
	v.add_child(tr)
	var ga := MenuLook.choice("GALAXY MATCH AGAINST BOTS", "The whole game: mine, build, find their base, take their Core.", true, 66)
	ga.pressed.connect(func(): _practice("galaxy", 1))
	v.add_child(ga)
	var gr := Button.new()
	gr.text = "CHANGE THE RULES..."
	gr.custom_minimum_size = Vector2(230, 38)
	gr.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	gr.pressed.connect(func(): _show_page("rules"))
	v.add_child(gr)
	var qf := MenuLook.choice("QUICK FIGHT AGAINST BOTS", "Your ship against theirs, in one star system.", false, 66)
	qf.pressed.connect(func(): _practice("test", 1))
	v.add_child(qf)
	_ship_pair(v)
	_solo_note = MenuLook.text("", 15)
	v.add_child(_solo_note)
	_race_row(v)


var _solo_note: Label


func _ship_pair(parent: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	for k in [["You fly:", "my_ship"], ["Against:", "enemy_ship"]]:
		var l := Label.new()
		l.text = k[0]
		row.add_child(l)
		row.add_child(_ship_picker(k[1]))
	parent.add_child(row)


func _row(grid: GridContainer, words: String, what: Control) -> void:
	var l := Label.new()
	l.text = words
	grid.add_child(l)
	what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(what)


func _choices(items: Array, at: int, chosen: Callable, tip := "") -> OptionButton:
	var o := OptionButton.new()
	for k in items:
		o.add_item(str(k))
	o.selected = at
	o.fit_to_longest_item = false
	o.tooltip_text = tip
	o.item_selected.connect(chosen)
	return o


func _build_rules() -> void:
	var v := _new_page("rules", "THE RULES", "For the games you start. Leave them as they are for a good first match.")
	_section(v, "GALAXY MATCH")
	var opts := GridContainer.new()
	opts.columns = 2
	opts.add_theme_constant_override("h_separation", 16)
	opts.add_theme_constant_override("v_separation", 7)
	v.add_child(opts)
	_galaxy_row(opts)
	_teams = _choices([2, 3, 4], clampi(int(Net.settings.get("teams", 2)) - 2, 0, 2), func(i): Net.settings.teams = i + 2)
	_row(opts, "Teams:", _teams)
	_show_teams()
	var tg := _choices(["Split over the teams", "Together against bots"], 0, func(i): _set_together(i == 1),
		"Split: every player who joins goes to the team with the fewest players.\nTogether: all players are on BLUE, bots fly the other teams.")
	_row(opts, "Players:", tg)
	var bt := _choices(["Off", "On"], 0, func(i): Net.settings.galaxy_bots = i == 1,
		"On: teams with no players are flown by bots.\nOff: only players fly; empty teams just keep their base.")
	_row(opts, "Bot teams:", bt)
	_show_sides = func() -> void:
		var on := bool(Net.settings.get("together", false))
		tg.selected = 1 if on else 0
		bt.disabled = on
		bt.selected = 1 if on or bool(Net.settings.get("galaxy_bots", false)) else 0
		for b in _together_btns:
			var mine: bool = b.get_meta("on") == on
			b.set_pressed_no_signal(mine)
			b.text = ("●  " if mine else "○  ") + str(b.get_meta("word"))   # by shape, not by colour alone
	_show_sides.call()
	_pirates = _choices(["Off", "Normal", "Heavy"], clampi(int(Net.settings.get("pirates", 1)), 0, 2), func(i): Net.settings.pirates = i)
	_row(opts, "Pirates:", _pirates)
	_economy = _choices(["On", "Off"], 0 if bool(Net.settings.get("economy", true)) else 1, func(i): Net.settings.economy = i == 0,
		"On: mine, refine, print ships, pay for ammo and jump fuel.\nOff: free rebuilds, like a quick fight.")
	_row(opts, "Economy:", _economy)
	var ff := _ff_box()
	ff.text = "Your shots hit friends too"
	_row(opts, "Friendly fire:", ff)

	_section(v, "QUICK FIGHT")
	_ship_pair(v)
	var q := GridContainer.new()
	q.columns = 2
	q.add_theme_constant_override("h_separation", 16)
	q.add_theme_constant_override("v_separation", 7)
	v.add_child(q)
	_scenario = _choices(Scenarios.names(), int(Net.settings.get("scenario", Scenarios.DUEL)), func(i): Net.settings.scenario = i; _refresh_fleet())
	_row(q, "Fleets:", _scenario)
	_bots = _choices(Net.BOT_MODES, Net.settings.bots, func(i): Net.settings.bots = i)
	_row(q, "Bots:", _bots)
	_swap = CheckBox.new()
	_swap.text = "Play the other side"
	_swap.button_pressed = Net.settings.get("swap", false)
	_swap.toggled.connect(func(on): Net.settings.swap = on; _refresh_fleet())
	_row(q, "", _swap)
	_fleet_info = MenuLook.text("", 15)
	v.add_child(_fleet_info)


## Test lab (G: "testing modes where you can setup anything from free building to
## nonfighting enemies"): quick tests plus a free setup row. Opened from Settings.
func _build_lab() -> void:
	var pr := _new_page("lab", "TEST LAB", "Alone and offline: set up any situation and try it.", 860)
	var pr_row := HBoxContainer.new()
	pr_row.add_theme_constant_override("separation", 12)
	pr.add_child(pr_row)
	for opt in [
			["TARGET DUMMIES", "Enemy ships hold still and never shoot. Learn aiming and the guns.", Net.BOTS_DUMMIES],
			["MOVING DUMMIES", "Enemy ships fly around but never shoot. Practise leading your shots.", Net.BOTS_MOVING_DUMMIES]]:
		var bots: int = opt[2]
		var b := MenuLook.choice(opt[0], opt[1], false, 62)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = opt[1]
		b.pressed.connect(func(): _practice("test", bots))
		pr_row.add_child(b)
	_section(pr, "YOUR OWN TEST")
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	pr.add_child(grid)
	_lab_where = _lab_pick(grid, "Where", LAB_WHERE)
	_lab_enemies = _lab_pick(grid, "Enemies", LAB_ENEMIES)
	_lab_my = _lab_ships(grid, "Your ships", "my_ship", 1, 4)
	_lab_en = _lab_ships(grid, "Enemy ships", "enemy_ship", 0, 4)
	_lab_solo = MenuLook.text("", 15)
	var lab_names := DesignLib.names()
	var show_solo := func(i: int) -> void:
		_lab_solo.text = DesignLib.solo_note(lab_names[i])
		_lab_solo.visible = _lab_solo.text != ""
	_lab_my[0].item_selected.connect(show_solo)
	show_solo.call(_lab_my[0].selected)
	_lab_seat = _lab_pick(grid, "Start as", LAB_SEATS.map(func(x): return x[0]))
	_lab_drill = _lab_pick(grid, "Drill", LAB_DRILLS.map(func(x): return x[0]))
	_system_pick_row(grid)
	pr.add_child(_lab_solo)
	var go_row := HBoxContainer.new()
	go_row.add_theme_constant_override("separation", 12)
	pr.add_child(go_row)
	_lab_rich = CheckBox.new()
	_lab_rich.text = "Unlimited money, instant building (galaxy)"
	_lab_rich.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go_row.add_child(_lab_rich)
	var go := MenuLook.choice("START TEST", "", true, 46)
	go.custom_minimum_size.x = 190
	go.pressed.connect(_start_lab)
	go_row.add_child(go)
	pr.add_child(MenuLook.text("Enemy ships 0 = nobody else out there. Drills keep giving your own ship fires, hull breaches or broken parts to fix. A ship you save in the BUILDER shows up in these lists."))


## Which galaxy to play: a new random one, or one saved earlier (GalaxyLib).
## The host's choice travels to everyone in Net.settings.recipe.
var _galaxy_opt: OptionButton

func _galaxy_row(opts: GridContainer) -> void:
	var l := Label.new()
	l.text = "Galaxy:"
	opts.add_child(l)
	_galaxy_opt = OptionButton.new()
	_galaxy_opt.fit_to_longest_item = false
	_galaxy_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_galaxy_opt.tooltip_text = "Random: a new galaxy every match.\nOr one you saved: the same systems and lanes every time. Friends who join get it from you."
	_galaxy_opt.item_selected.connect(_pick_galaxy)
	opts.add_child(_galaxy_opt)
	_refresh_galaxies()
	var l2 := Label.new()
	opts.add_child(l2)
	var make := Button.new()
	make.text = "DESIGN A GALAXY..."
	make.tooltip_text = "Roll one, change its stars, save it and play in it."
	make.pressed.connect(_open_galaxies)
	opts.add_child(make)


func _refresh_galaxies() -> void:
	_galaxy_opt.clear()
	_galaxy_opt.add_item("Random")
	var cur := str(Net.settings.get("recipe", {}).get("title", ""))
	for t in GalaxyLib.names():
		_galaxy_opt.add_item(t)
		if t == cur:
			_galaxy_opt.selected = _galaxy_opt.item_count - 1


## The Galaxies screen. PLAY there always starts your own game.
func _open_galaxies() -> GalaxiesPanel:
	var gp := GalaxiesPanel.new()
	gp.theme = MenuLook.theme()
	gp.recipe = Net.settings.get("recipe", {}).duplicate(true)
	gp.closed.connect(func():
		_refresh_galaxies()
		if _galaxy_opt.selected <= 0:
			Net.settings.erase("recipe")   # the saved one it showed is gone
		_show_teams())
	gp.play.connect(func(recipe):
		Net.settings.recipe = recipe
		_set_mode("galaxy")
		_start_host())
	gp.fly.connect(_fly_here)
	add_child(gp)
	return gp


## The star system editor's FLY HERE: your ship alone in that system. Leaving
## opens the editor again.
func _fly_here(recipe: Dictionary, sys: int, at: Variant) -> void:
	if not Net.settings.has("mode_before_test"):
		Net.settings["mode_before_test"] = str(Net.settings.get("mode", "galaxy"))
	_set_mode("galaxy")
	Net.settings["recipe_before"] = Net.settings.get("recipe", {})
	Net.settings.recipe = recipe
	Net.settings.lab_my_count = 1
	Net.settings.lab_enemy_count = 0
	Net.settings["bots_before"] = Net.settings.get("bots", 1)
	Net.settings.bots = 0
	Net.settings["fly_here"] = {"sys": sys, "at": at}
	_start_offline()


func _pick_galaxy(i: int) -> void:
	Net.settings.erase("recipe")
	if i > 0:
		var got := GalaxyLib.load_named(_galaxy_opt.get_item_text(i))
		if got[1] == "":
			Net.settings.recipe = got[0]
		else:
			_status.text = "%s can't be played: %s." % [_galaxy_opt.get_item_text(i), got[1]]
			_galaxy_opt.selected = 0
	_show_teams()


## A saved galaxy brings its number of teams.
func _show_teams() -> void:
	var saved: bool = Net.settings.has("recipe")
	_teams.disabled = saved
	_teams.selected = clampi(int(Net.settings.recipe.teams if saved else Net.settings.get("teams", 2)) - 2, 0, 2)
	_teams.tooltip_text = "Set by the saved galaxy." if saved else ""


## Testing option (G 2026-12-16): choose which kinds of systems a galaxy
## generates. Off = random (the baseline); also used by Test Lab galaxies.
## Settings: system_pick (bool), system_pick_types (type keys).
var _pick_btn: Button
var _pick_opt: OptionButton

func _system_pick_row(opts: GridContainer) -> void:
	var l := Label.new()
	l.text = "System types (test):"
	opts.add_child(l)
	var row := HBoxContainer.new()
	opts.add_child(row)
	var o := OptionButton.new()
	for k in ["Random", "Pick (testing)"]:
		o.add_item(k)
	o.selected = 1 if bool(Net.settings.get("system_pick", false)) else 0
	_pick_opt = o
	o.tooltip_text = "Random: every galaxy rolls its own mix of systems (normal play).\nPick: only the system types you tick are generated, for testing."
	row.add_child(o)
	_pick_btn = Button.new()
	_pick_btn.text = "Choose..."
	_pick_btn.visible = o.selected == 1
	_pick_btn.pressed.connect(_open_system_pick)
	row.add_child(_pick_btn)
	o.item_selected.connect(func(i):
		Net.settings.system_pick = i == 1
		_pick_btn.visible = i == 1
		if i == 1:
			_open_system_pick())
	_update_pick_text()


func _update_pick_text() -> void:
	if _pick_btn == null:
		return
	var n: int = Array(Net.settings.get("system_pick_types", [])).size()
	_pick_btn.text = "Choose... (%d)" % n if n > 0 else "Choose... (none: random)"


func _open_system_pick() -> void:
	var ST = load("res://scripts/galaxy/system_types.gd")
	var dlg := AcceptDialog.new()
	dlg.title = "System types for test galaxies"
	dlg.ok_button_text = "Done"
	var v := VBoxContainer.new()
	dlg.add_child(v)
	var note := Label.new()
	note.text = "Only ticked types are generated. Homes use a ticked type that can be a home (calm, no black hole), else a calm star. A ticked deadly type on the only route between homes is swapped for a calm one, so homes stay connected. Nothing ticked = random."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	note.custom_minimum_size = Vector2(1000, 0)
	v.add_child(note)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(1030, 430)
	v.add_child(sc)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	sc.add_child(grid)
	var picked: Array = Array(Net.settings.get("system_pick_types", []))
	var boxes := {}
	var keys: Array = ST.T.keys()
	keys.sort_custom(func(a, b): return [ST.hostility(a), str(ST.T[a].name)] < [ST.hostility(b), str(ST.T[b].name)])
	for k in keys:
		var b := CheckBox.new()
		b.text = "%s  (level %d)" % [str(ST.T[k].name), ST.hostility(k)]
		b.tooltip_text = str(ST.T[k].get("real", ""))
		b.button_pressed = k in picked
		if ST.roll_weight(k) <= 0.0:
			# Never rolled at match start (a lone hole is made by a devouring
			# hole): shown greyed with the reason, not hidden (vision).
			b.text = "%s  (never at start)" % str(ST.T[k].name)
			b.tooltip_text = "Never exists at match start: a devouring black hole turns into one during a match." if k == "lone_bh" else "Never exists at match start."
			b.button_pressed = false
			b.disabled = true
		grid.add_child(b)
		boxes[k] = b
	var save := func():
		var out := []
		for k in keys:
			if boxes[k].button_pressed:
				out.append(k)
		Net.settings.system_pick_types = out
		_update_pick_text()
	for k in boxes:
		boxes[k].toggled.connect(func(_on): save.call())
	var all_row := HBoxContainer.new()
	v.add_child(all_row)
	for pair in [["Tick all", true], ["Clear", false]]:
		var bb := Button.new()
		bb.text = pair[0]
		var on: bool = pair[1]
		bb.pressed.connect(func():
			for k in boxes:
				if not boxes[k].disabled:
					boxes[k].set_pressed_no_signal(on)
			save.call())
		all_row.add_child(bb)
	dlg.confirmed.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()


## The TRAINING list: one row per drill (scripts/tutorial/tutorial.gd
## COURSES), with what it teaches and whether you've done it.
func _open_training() -> void:
	var Tut = load("res://scripts/tutorial/tutorial.gd")
	var done: Array = Tut.done_chapters()
	var pp := PopupPanel.new()
	pp.name = "TrainingList"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("0d1322")
	sb.border_color = Color("8ccbff")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(18)
	pp.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	pp.add_child(v)
	var head := Label.new()
	head.text = "TRAINING  ·  one short drill per part of the game"
	head.add_theme_font_size_override("font_size", 24)
	v.add_child(head)
	# Two columns of compact tiles: all 13 rows fit one 1280x720 screen.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(1180, minf(get_viewport_rect().size.y - 150.0, 580.0))
	v.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	var courses: Array = Tut.COURSES
	for k in courses.size():
		var c: Dictionary = courses[k]
		if not GlanceSheet.listed(c):
			continue
		var tx := VBoxContainer.new()
		tx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tx.custom_minimum_size = Vector2(570, 0)
		tx.add_theme_constant_override("separation", 2)
		grid.add_child(tx)
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 8)
		tx.add_child(r)
		var t := Label.new()
		t.text = str(c.title) + ("   ✓" if done.has(c.id) else "")
		t.add_theme_font_size_override("font_size", 18)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		t.clip_text = true
		r.add_child(t)
		# AT A GLANCE: the one-screen picture sheet of this aspect.
		var sh := _big_button(r, "AT A GLANCE", Color("8ccbff"), 14)
		sh.custom_minimum_size = Vector2(124, 34)
		sh.visible = c.has("sheet") or c.has("builder")   # FIRST MATCH has none: its goals open the other lessons' sheets
		sh.tooltip_text = "Everything about %s on one screen: pictures and short notes." % str(c.title).to_lower()
		var b := _big_button(r, "PLAY" if not c.has("builder") else "PLAY  in builder", Color("8ccbff"), 16 if not c.has("builder") else 14)
		b.custom_minimum_size = Vector2(84 if not c.has("builder") else 140, 34)
		b.visible = c.has("acts") or c.has("builder")   # (a sheet alone has nothing to play)
		b.tooltip_text = "Play the drill (%s, alone and offline)." % str(c.get("length", "3 min"))
		var bl := Label.new()
		bl.text = str(c.blurb)
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD
		bl.custom_minimum_size = Vector2(560, 0)
		bl.add_theme_font_size_override("font_size", 14)
		bl.modulate = Color(1, 1, 1, 0.78)
		tx.add_child(bl)
		var idx := k
		var play := func():
			pp.hide()
			if c.has("builder"):
				_start_build_school(str(c.builder))
			else:
				_start_tutorial(1 + idx)
		b.pressed.connect(play)
		sh.pressed.connect(func():
			pp.hide()
			_open_sheet(c, play))
		if k == 0:
			b.grab_focus.call_deferred()
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(foot)
	var back := _big_button(foot, "Back  (Esc)", Color("8ccbff"), 16)
	back.custom_minimum_size = Vector2(130, 34)
	back.pressed.connect(func(): pp.hide())
	add_child(pp)
	pp.popup_centered(Vector2i(1220, 0))


## One aspect's AT A GLANCE sheet; building uses the builder's own
## (BuildGlance), the rest GlanceSheet from the course data.
func _open_sheet(c: Dictionary, play: Callable) -> void:
	var sheet: Node
	var leaving := [false]
	var go := func():
		leaving[0] = true
		play.call()
	if c.has("builder"):
		var path := "res://scripts/builder/build_glance.gd"
		if not ResourceLoader.exists(path):
			_open_training()
			return
		sheet = load(path).open(self, true)
		sheet.play_school.connect(func():
			leaving[0] = true
			_start_build_school("school"))
		if sheet.has_signal("play_fix"):
			sheet.connect("play_fix", func():
				leaving[0] = true
				_start_build_school("fix"))
	else:
		sheet = GlanceSheet.open(self, c, true)
		sheet.play_drill.connect(go)
	# Back from the sheet = back to the TRAINING list.
	sheet.closed.connect(func():
		if not leaving[0]:
			_open_training())


func _glance_dev(id: String, args: PackedStringArray) -> void:
	if id == "training":
		_open_training()
	else:
		var c := GlanceSheet.course_by_id(id)
		if not c.is_empty():
			_open_sheet(c, func(): pass)
	var out := ""
	for a in args:
		if a.begins_with("--glance-shot="):
			out = a.trim_prefix("--glance-shot=")
	if out == "":
		return
	await get_tree().create_timer(1.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("[glance] saved ", out)
	get_tree().quit()


## The builder's lessons: "school" = Build School (the guide, as Flight
## School's ending), "fix" = Fix this ship (builder thread).
func _start_build_school(which := "school") -> void:
	Net.settings.erase("tutorial")
	Net.settings.erase("builder_design")
	if which == "fix":
		Net.settings["builder_lesson"] = "fix"
	else:
		Net.settings["builder_guide"] = true
	get_tree().change_scene_to_file("res://scenes/ship_builder.tscn")


func _start_tutorial(chapter: int) -> void:
	_set_mode("test")
	Net.settings.tutorial = chapter
	_start_offline()


## Full friendly fire (G): your shots hit allies as easily as enemies. One
## setting for every mode; both cards show the same box.
var _ff_boxes: Array[CheckBox] = []

func _ff_box() -> CheckBox:
	var b := CheckBox.new()
	b.text = "Friendly fire"
	b.tooltip_text = "On: your shots hit allied ships too (aim lines warn you).\nOff: shots pass through allies."
	b.button_pressed = bool(Net.settings.get("friendly_fire", true))
	b.toggled.connect(func(on):
		Net.settings.friendly_fire = on
		for o in _ff_boxes:
			o.set_pressed_no_signal(on))
	_ff_boxes.append(b)
	return b


func _card(parent: Control, accent: Color, stretch: float) -> VBoxContainer:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("131a2b")
	sb.border_color = accent
	sb.set_border_width_all(2)
	sb.border_width_top = 6
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	if stretch > 0.0:
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_stretch_ratio = stretch
	parent.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	return v


func _big_button(parent: Control, text: String, accent: Color, font: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 84)
	b.add_theme_font_size_override("font_size", font)
	var lit := accent == Clarity.ACT   # the one to press: a full pale plate, dark words (darkened it looks switched off)
	if lit:
		for st in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(st, Color("0b0f17"))
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = accent.darkened(0.45 if st == "normal" else (0.2 if st == "hover" else 0.6))
		if lit:
			sb.bg_color = accent.darkened(0.06 if st == "normal" else (0.0 if st == "hover" else 0.25))
		if st == "focus":
			sb.bg_color = Color(0, 0, 0, 0)
			sb.border_color = Color.WHITE
			sb.set_border_width_all(2)
		sb.set_corner_radius_all(6)
		b.add_theme_stylebox_override(st, sb)
	parent.add_child(b)
	return b


func _card_text(parent: Control, t: String) -> void:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size = Vector2(200, 0)
	l.modulate = Color(1, 1, 1, 0.8)
	parent.add_child(l)


## The buttons decide the mode; command-line runs keep their own defaults.
## A skirmish with no fleets picked yet is a duel (your ship vs theirs).
func _set_mode(m: String) -> void:
	Net.settings.erase("tutorial")
	Net.settings.mode = m
	for k in ["no_enemies", "econ_bank", "econ_print_mult", "lab_my_count", "lab_enemy_count", "lab_seat", "lab_drill", "lab_start", "fly_here"]:
		Net.settings.erase(k)   # test lab extras never leak into a normal game
	if m == "test" and not Net.settings.has("scenario"):
		Net.settings.scenario = Scenarios.DUEL


const LAB_WHERE := ["One system", "Galaxy (Outposts, mining, Core)", "Galaxy, start in Tangled space (folded hollows)"]
const LAB_ENEMIES := ["Fight back", "Fly around, never shoot", "Hold still, never shoot"]
const LAB_SEATS := [["Pilot", "helm"], ["Gunner", "gun"], ["On foot inside", "foot"]]
const LAB_DRILLS := [["None", ""], ["Fires", "fire"], ["Hull breaches", "breach"], ["Broken parts", "broken"], ["All at once", "all"]]
var _lab_where: OptionButton
var _lab_enemies: OptionButton
var _lab_seat: OptionButton
var _lab_drill: OptionButton
var _lab_my: Array   # [OptionButton, SpinBox]
var _lab_solo: Label   # "built for N crew" note for the picked ship
var _lab_en: Array
var _lab_rich: CheckBox


func _lab_pick(parent: Control, label: String, items: Array) -> OptionButton:
	var l := Label.new()
	l.text = label + ":"
	parent.add_child(l)
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.fit_to_longest_item = false
	o.custom_minimum_size = Vector2(150, 0)
	parent.add_child(o)
	return o


func _lab_ships(parent: Control, label: String, key: String, lo: int, hi: int) -> Array:
	var l := Label.new()
	l.text = label + ":"
	parent.add_child(l)
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var o := OptionButton.new()
	var names := DesignLib.names()
	for n in names:
		o.add_item(n)
	o.selected = maxi(0, names.find(str(Net.settings.get(key, "Ranger"))))
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.fit_to_longest_item = false
	o.custom_minimum_size = Vector2(110, 0)
	row.add_child(o)
	var x := Label.new()
	x.text = " x "
	row.add_child(x)
	var n := SpinBox.new()
	n.min_value = lo
	n.max_value = hi
	n.value = 1
	row.add_child(n)
	parent.add_child(row)
	return [o, n]


## Test lab START: one place to combine map, ships, enemy behaviour, seat, drills and money.
func _start_lab() -> void:
	var galaxy := _lab_where.selected >= 1
	_set_mode("galaxy" if galaxy else "test")
	if _lab_where.selected == 2:
		Net.settings.lab_start = "tangle"
		Net.settings.erase("recipe")   # a saved galaxy may have no tangled space
	var names := DesignLib.names()
	Net.settings.scenario = Scenarios.DUEL
	Net.settings.swap = false
	Net.settings.my_ship = names[_lab_my[0].selected]
	Net.settings.enemy_ship = names[_lab_en[0].selected]
	Net.settings.lab_my_count = int(_lab_my[1].value)
	Net.settings.lab_enemy_count = int(_lab_en[1].value)
	Net.settings.bots = [1, Net.BOTS_MOVING_DUMMIES, Net.BOTS_DUMMIES][_lab_enemies.selected]
	if galaxy and int(_lab_en[1].value) == 0:
		Net.settings.bots = 0   # galaxy: the enemy team keeps its base but nobody flies it
	Net.settings.lab_seat = LAB_SEATS[_lab_seat.selected][1]
	Net.settings.lab_drill = LAB_DRILLS[_lab_drill.selected][1]
	if _lab_rich.button_pressed and galaxy:
		Net.settings.econ_bank = 1000000
		Net.settings.econ_print_mult = 50.0
	_bots.selected = clampi(Net.settings.bots, 0, _bots.item_count - 1)
	_start_offline()


func _practice(mode: String, bots: int) -> void:
	_set_mode(mode)
	# Galaxy alone is the explicit "play against bots" choice.
	Net.settings.galaxy_bots = mode == "galaxy"
	Net.settings.bots = bots
	_bots.selected = bots
	_start_offline()


## A game of your own. With none in sight it looks once more: of two friends who
## press at the same moment, the second lands in the first one's game.
func _start_mine(mode: String) -> void:
	var seen := not Net.games().is_empty()
	_set_mode(mode)
	if seen:
		_set_buttons(false)
		_start_host()
	else:
		_on_play()


## Ship list: your own saved ships first (YOUR SHIPS), then the presets.
## Your side opens on the ship you saved last in the builder (cold run 4:
## the picker still showed Ranger, the new ship was item 28 of 28).
func _ship_picker(key: String) -> OptionButton:
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var all := DesignLib.names()
	var own: Array = all.filter(func(n): return not DesignLib.is_preset(n))
	var names: Array = []
	if not own.is_empty():
		o.add_separator("YOUR SHIPS")
		for n in own:
			o.add_item(n, names.size())
			names.append(n)
		o.add_separator("PRESETS")
	for n in all:
		if DesignLib.is_preset(n):
			o.add_item(n, names.size())
			names.append(n)
	var cur := str(Net.settings.get(key, "Ranger"))
	if key == "my_ship":
		var cfg := ConfigFile.new()
		var last := str(cfg.get_value("builder", "last_saved", "")) if cfg.load("user://builder.cfg") == OK else ""
		if last != "" and last in own and last != _last_offered:
			cur = last   # once per new save: a later pick in the menu stays
			_last_offered = last
	var at := maxi(0, names.find(cur))
	o.select(o.get_item_index(at))
	Net.settings[key] = names[at]
	o.set_meta("names", names)
	o.fit_to_longest_item = false
	_pickers.get_or_add(key, []).append(o)
	o.item_selected.connect(func(i):
		Net.settings[key] = names[o.get_item_id(i)]
		_sync_pickers()
		_refresh_fleet())
	return o


static var _last_offered := ""


## Every ship list of the menu shows the same pick.
func _sync_pickers() -> void:
	for key in _pickers:
		for o: OptionButton in _pickers[key]:
			var at: int = o.get_meta("names").find(str(Net.settings.get(key, "Ranger")))
			if at >= 0:
				o.select(o.get_item_index(at))


func _refresh_fleet() -> void:
	if _fleet_info == null:
		return
	# A quick fight on the network: the host's ships are the fleet, and only what this
	# player chooses is asked (their ship, bring it or not). The picker never pretends.
	var games := Net.games()
	var fight := not games.is_empty() and str(games[0].get("mode", "test")) != "galaxy"
	_duel_row.visible = fight
	_bring_box.visible = fight
	_net_note.visible = not games.is_empty()
	var shown := Net.settings.duplicate()
	if not shown.has("scenario"):
		shown.scenario = Scenarios.DUEL
	_fleet_info.text = Scenarios.describe(shown)
	_solo_note.text = DesignLib.solo_note(str(Net.settings.get("my_ship", "")))
	_solo_note.visible = _solo_note.text != ""
	if fight:
		var mine := str(Net.settings.get("my_ship", ""))
		var what := "You bring %s: it joins your team's fleet and you fly it." % mine
		if not Net.bring_own:
			what = ("You crew your team's ship. %s is offered to the host, who may pick it for you." % mine) if not DesignLib.is_preset(mine) \
				else "You crew your team's ship; the host picks the ships."
		_net_note.text = what
	elif not games.is_empty():
		_net_note.text = "Ships you drew yourself are printed at your shipyard, in the match."


func _refresh_games(games: Array) -> void:
	if _game_list == null:
		return
	_refresh_fleet()
	_fill_join_plate(games)
	for c in _game_list.get_children():
		c.queue_free()
	for g in Net.other_games():
		_game_list.add_child(MenuLook.text(Net.other_version(g), 16, MenuLook.WORD))
	if games.is_empty():
		_game_list.add_child(MenuLook.text("None yet. When a friend starts one, it shows up here by itself." if Net.other_games().is_empty() else "No game of your version yet."))
	for g in games:
		_game_list.add_child(_join_row(g))


var _told_version := false   # once; the second press starts a game of your own


func _on_play() -> void:
	_set_buttons(false)
	var games := Net.games()
	if games.is_empty():
		_set_status("Looking for games...")
		await get_tree().create_timer(SEARCH_TIME).timeout
		games = Net.games()
	if games.is_empty() and not Net.other_games().is_empty() and not _told_version:
		_told_version = true
		_set_status(Net.other_version(Net.other_games()[0]) + " Press again to start your own.")
		_set_buttons(true)
	elif games.is_empty():
		_start_host()
	else:
		_start_join(games[0].ip, games[0].port)


func _start_host() -> void:
	_apply_name()
	_set_status("Starting a game...")
	Net.host()


func _start_offline() -> void:
	_apply_name()
	Net.start_offline()


func _start_join(ip: String, port: int = Net.GAME_PORT) -> void:
	if ip == "":
		_set_status("Type an address first.")
		return
	_apply_name()
	for g in Net.games():   # the cover says at once what is joined; the host's rules come a moment later
		if g.ip == ip:
			Net.settings.mode = str(g.get("mode", "test"))
	Net.settings.erase("tutorial")
	Net.my_pick = str(Net.settings.get("my_ship", ""))   # the host's settings replace it on join
	_set_buttons(false)
	_set_status("Joining %s..." % ip)
	Net.join(ip, port)


func _on_session_started() -> void:
	LoadingScreen.go(get_tree(), ARENA)


func _apply_name() -> void:
	var n := _name_edit.text.strip_edges()
	if n != "":
		Net.player_name = n


## A notice in view at the top of the menu (QA r17: "The host ended the
## game." sat in the status line below the fold at 1280x720). Click or any
## menu action hides it.
var notice: PanelContainer


func show_notice(t: String) -> void:
	if notice == null:
		notice = PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.07, 0.12, 0.94)
		sb.border_color = Color("f2c14e")
		sb.set_border_width_all(2)
		sb.set_content_margin_all(14)
		notice.add_theme_stylebox_override("panel", sb)
		var l := Label.new()
		l.name = "Text"
		l.add_theme_font_size_override("font_size", 24)
		l.add_theme_color_override("font_color", Color("ffe6a8"))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		notice.add_child(l)
		notice.mouse_filter = Control.MOUSE_FILTER_STOP
		notice.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: notice.visible = false)
		add_child(notice)
	notice.get_node("Text").text = t
	notice.visible = true
	notice.reset_size()
	var vw := get_viewport_rect().size
	notice.position = Vector2(vw.x - notice.size.x - 40.0, vw.y - notice.size.y - 40.0)   # clear of the choices and of GAME FOUND


func _set_status(t: String) -> void:
	_status.text = t
	if t != "":
		show_notice(t)   # the line itself is below the fold in a small window (QA, 28 Dec)


func _set_buttons(enabled: bool) -> void:
	for b: Button in find_children("*", "Button", true, false):
		if b.has_meta("starts"):
			b.disabled = not enabled


## Supports: --name=X  --bots=0|1|2|3|4  --play  --offline  --host  --join=IP  (after "--" on the command line)
static var _launched := false


func _handle_command_line() -> void:
	var args := OS.get_cmdline_user_args()
	if "--settings-test" in args:
		add_child(load("res://scripts/dev/settings_test.gd").new())
		return
	# --glance=ID [--glance-shot=PNG]: open a TRAINING sheet (review stills);
	# --glance=training shows the TRAINING list itself.
	for a in args:
		if a.begins_with("--glance="):
			for b in args:
				if b.begins_with("--glance-parts="):
					GlanceSheet.only_parts = Array(b.trim_prefix("--glance-parts=").split(","))
			_glance_dev(a.trim_prefix("--glance="), args)
			return
	# Offline from the command line = galaxy alone: bot teams on, unless
	# --no-bot-teams. Hosting keeps the lobby default (off); --bot-teams on.
	if "--offline" in args:
		Net.settings.galaxy_bots = true
	if "--sun-test" in args:
		# The sun test needs a plain single star: ordinary systems unless the
		# command line names types (a random galaxy may have none).
		Net.settings.system_types = ["common", "common", "common"]
	for a in args:
		if a == "--bot-teams":
			Net.settings.galaxy_bots = true
		elif a == "--no-bot-teams":
			Net.settings.galaxy_bots = false
		elif a.begins_with("--name="):
			_name_edit.text = a.trim_prefix("--name=")
		elif a == "--galaxy":
			Net.settings.mode = "galaxy"
		elif a.begins_with("--galaxies-test"):   # [=FOLDER for stills]
			var gt = load("res://scripts/dev/galaxies_test.gd").new()
			set_meta("galaxies_test", gt)   # keeps it alive while it waits
			gt.run(self, a.trim_prefix("--galaxies-test").trim_prefix("="))
		elif a.begins_with("--drive=") and not get_tree().root.has_node("Drive"):   # a cold run by hand, from a shell
			var dr: Node = load("res://scripts/dev/drive.gd").new()
			dr.name = "Drive"
			dr.dir = a.trim_prefix("--drive=")
			get_tree().root.add_child.call_deferred(dr)
		elif a.begins_with("--system-editor-test") and not get_tree().root.has_meta("system_editor_test"):   # [=FOLDER for stills]
			var et = load("res://scripts/dev/system_editor_test.gd").new()
			set_meta("system_editor_test", et)
			et.run(self, a.trim_prefix("--system-editor-test").trim_prefix("="))
		elif a.begins_with("--galaxy-code=") or a.begins_with("--galaxy-file="):
			# A saved galaxy: --galaxy-code=LCG1:... or --galaxy-file=TITLE
			var got := GalaxyLib.from_code(a.trim_prefix("--galaxy-code=")) if a.begins_with("--galaxy-code=") else GalaxyLib.load_named(a.trim_prefix("--galaxy-file="))
			if got[1] == "":
				Net.settings.recipe = got[0]
			else:
				push_error("saved galaxy: " + got[1])
		elif a == "--bring-own":
			Net.bring_own = true
		elif a == "--no-ff":
			Net.settings.friendly_fire = false
			for o in _ff_boxes:
				o.set_pressed_no_signal(false)
		elif a == "--test-mode":
			Net.settings.mode = "test"
		elif a == "--together":
			Net.settings["together"] = true
		elif a.begins_with("--teams="):
			Net.settings.teams = clampi(int(a.trim_prefix("--teams=")), 2, 4)
		elif a.begins_with("--base-haul="):
			Net.settings.base_staff_haul = float(a.trim_prefix("--base-haul="))
		elif a.begins_with("--outpost-structure="):
			Net.settings.outpost_structure = float(a.trim_prefix("--outpost-structure="))
		elif a.begins_with("--outpost-vault="):
			Net.settings.outpost_vault = float(a.trim_prefix("--outpost-vault="))
		elif a.begins_with("--outpost-systems="):
			Net.settings.outpost_systems = float(a.trim_prefix("--outpost-systems="))
		elif a == "--outpost-soft-vault":
			Net.settings.outpost_vault_armor = false
		elif a.begins_with("--outpost-shields="):
			Net.settings.outpost_shields = int(a.trim_prefix("--outpost-shields="))
		elif a.begins_with("--pirates-wander="):
			Net.settings.pirates_wander_minutes = float(a.trim_prefix("--pirates-wander="))
		elif a.begins_with("--seed="):
			Net.settings.galaxy_seed = int(a.trim_prefix("--seed="))
		elif a.begins_with("--systems="):
			Net.settings.systems = clampi(int(a.trim_prefix("--systems=")), 3, 5)
		elif a.begins_with("--cool-kind="):
			Net.settings.cool_kind = a.trim_prefix("--cool-kind=")
		elif a.begins_with("--system-types="):
			# Galaxy variety: force system types by index, e.g. common,blue_giant,common
			Net.settings.system_types = Array(a.trim_prefix("--system-types=").split(","))
		elif a.begins_with("--system-pick="):
			# Testing option from the command line: only these types roll.
			Net.settings.system_pick = true
			Net.settings.system_pick_types = Array(a.trim_prefix("--system-pick=").split(","))
		elif a.begins_with("--home-type="):
			Net.settings.home_type = a.trim_prefix("--home-type=")
		elif a.begins_with("--wormholes="):
			Net.settings.wormholes = float(a.trim_prefix("--wormholes="))
		elif a.begins_with("--wormhole-kind="):
			Net.settings.wormhole_kind = a.trim_prefix("--wormhole-kind=")   # permanent | announced | random (tests)
		elif a.begins_with("--hostility="):
			Net.settings.hostility = float(a.trim_prefix("--hostility="))
		elif a == "--no-economy":
			Net.settings.economy = false
			_economy.selected = 1
		elif a.begins_with("--pirates="):
			Net.settings.pirates = clampi(int(a.trim_prefix("--pirates=")), 0, 2)
		elif a.begins_with("--core-countdown="):
			Net.settings.core_countdown = float(a.trim_prefix("--core-countdown="))
		elif a.begins_with("--raid-minute="):
			Net.settings.bot_raid_minute = float(a.trim_prefix("--raid-minute="))
		elif a == "--no-hangar":
			Net.settings.spares_in_hangar = false
			Net.settings.spare_launch_away = false
		elif a.begins_with("--raid-value="):
			Net.settings.bot_raid_value = float(a.trim_prefix("--raid-value="))
		elif a.begins_with("--carrier-cruise="):
			Net.settings.carrier_cruise = float(a.trim_prefix("--carrier-cruise="))
		elif a.begins_with("--scenario="):
			Net.settings.mode = "test"
			Net.settings.scenario = clampi(int(a.trim_prefix("--scenario=")), 0, Scenarios.LIST.size() - 1)
			_scenario.selected = Net.settings.scenario
			_refresh_fleet()
		elif a.begins_with("--my-ship="):
			Net.settings.my_ship = a.trim_prefix("--my-ship=")
			if not Array(OS.get_cmdline_user_args()).any(func(x): return x.begins_with("--scenario=")):
				Net.settings.scenario = Scenarios.DUEL   # picking ships only means something in a duel
		elif a.begins_with("--enemy-ship="):
			Net.settings.enemy_ship = a.trim_prefix("--enemy-ship=")
		elif a == "--swap":
			Net.settings.swap = true
		elif a == "--no-enemies":
			Net.settings.lab_enemy_count = 0
		elif a.begins_with("--lab-") and "=" in a:   # --lab-seat=foot, --lab-drill=all, --lab-my-count=2 ...
			var kv := a.trim_prefix("--").split("=")
			Net.settings[kv[0].replace("-", "_")] = int(kv[1]) if kv[1].is_valid_int() else kv[1]
		elif a == "--race-panel":   # with --menu-shot: the race pick open
			(find_child("Race", true, false) as Button).pressed.emit()
		elif a.begins_with("--menu-page="):   # with --menu-shot: one of its pages
			_show_page(a.trim_prefix("--menu-page="))
		elif a.begins_with("--menu-shot="):
			_menu_shot(a.trim_prefix("--menu-shot="))
			return
		elif a == "--designs-report":
			_designs_report()
			return
		elif a.begins_with("--tutorial="):
			Net.settings.mode = "test"
			Net.settings.tutorial = int(a.trim_prefix("--tutorial="))
		elif a.begins_with("--bots="):
			Net.settings.bots = clampi(int(a.trim_prefix("--bots=")), 0, Net.BOT_MODES.size() - 1)
			_bots.selected = Net.settings.bots
	_refresh_fleet()
	# Dev: the builder cold run walks through the menu itself; the launch
	# flags (--builder ...) must not send it back.
	if Net.settings.get("coldrun_menu", false):
		return
	# Launch flags act once per run: a client sent back to the menu (host
	# ended the game) must read why, not be sent off again by --play.
	if _launched:
		return
	_launched = true
	for a in args:
		if a == "--builder" or a.begins_with("--builder="):
			get_tree().change_scene_to_file.call_deferred(BUILDER)
			return
		if a == "--offline":
			_start_offline()
		elif a == "--play":
			_on_play()
		elif a == "--host":
			_start_host()
		elif a.begins_with("--join="):
			_start_join(a.trim_prefix("--join="))


## Prints every preset's numbers and rule checks, then quits (for tests).
func _designs_report() -> void:
	var bad := 0
	for n in DesignLib.names():
		var d := DesignLib.get_design(n)
		var st := DesignLib.stats(d)
		var ck := DesignLib.check(d)
		print("[design] %-10s %-10s score %3d (power %3d + CP %2d) tiles %3d seats %d value %5d cp %2d/%2d speed %4.1f turn %3.0f deg/s shield %4d hp %5d guns %s" % [
			n, st["class"], st.class_score, st.power_used, st.cp_used, st.tiles, st.seats.size(), st.value, st.cp_cost, st.cp_supply, st.top_speed, st.turn_deg, st.shield, st.hp, str(st.guns)])
		for e in ck.errors:
			print("[design]    ERROR ", e)
			bad += 1
		for w in ck.warnings:
			print("[design]    warn  ", w)
	var code := DesignLib.to_code(DesignLib.get_design("Lighthouse"))
	var back := DesignLib.from_code(code)
	print("[design] code roundtrip: %s (%d chars)" % ["ok" if back.cells.size() == DesignLib.get_design("Lighthouse").cells.size() else "FAILED", code.length()])
	for i in Scenarios.LIST.size():
		print("[scenario] %d %s\n%s" % [i, Scenarios.LIST[i].name, Scenarios.describe({"scenario": i})])
	get_tree().quit(1 if bad > 0 else 0)


func _menu_shot(path: String) -> void:
	if "--menu-bare" in OS.get_cmdline_user_args():   # the view alone, for the loading screen
		for c in get_children():
			if c is CanvasItem and not c is MenuBackdrop:
				c.visible = false
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit(0)
