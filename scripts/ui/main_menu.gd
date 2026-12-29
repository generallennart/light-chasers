extends Control
## Main menu: SKIRMISH (the one obvious button), GALAXY MATCH, BUILDER. Both play buttons join a game found on the LAN, or
## hosts a new one if none is running. Everything else is optional.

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
var _scenario_row: HBoxContainer
var _net_note: Label          # what SKIRMISH really does when it joins a network game
var _host_rows: Array = []    # options the host decides: hidden while a network game is found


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


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Art.ui_theme()   # visible check boxes (art)
	var bg := ColorRect.new()
	bg.color = Color("0b0f1a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# Live 3D backdrop (art): a fleet drifting past a planet; a dark veil keeps
	# the panels readable.
	add_child(MenuBackdrop.new())
	var veil := ColorRect.new()
	veil.color = Color(0.03, 0.04, 0.07, 0.55)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.anchor_right = 0.64
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)

	# Panels live in the left ~62% so the fleet backdrop shows on the right.
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.anchor_right = 0.62
	scroll.offset_left = 24
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(920, 0)
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)

	var title := Label.new()
	title.text = "LIGHT CHASERS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 52)
	box.add_child(title)
	var version := Label.new()
	version.name = "Version"
	version.text = "%s · everyone in a match needs the same version · F11: full screen or window" % Net.version
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	version.add_theme_font_size_override("font_size", 15)
	version.modulate = Color(1, 1, 1, 0.7)
	box.add_child(version)

	var name_row := HBoxContainer.new()
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Your name"
	_name_edit.text = Net.player_name
	_name_edit.max_length = 24
	_name_edit.custom_minimum_size = Vector2(320, 0)
	name_row.add_child(_name_edit)
	# The one Settings page: graphics, camera shake, sound, keys (G 2026-12-16).
	Quality.load_settings()
	GameSettings.load_settings()
	var set_btn := Button.new()
	set_btn.name = "Settings"
	set_btn.text = "SETTINGS"
	set_btn.tooltip_text = "Graphics, camera shake, sound volume and keys."
	set_btn.pressed.connect(func():
		var sp := SettingsPanel.new()
		add_child(sp))
	name_row.add_child(RacePanel.button(self))
	name_row.add_child(set_btn)
	box.add_child(name_row)

	_tutorial_card(box)

	# Three big choices. SKIRMISH is the one obvious button (G: friends press
	# one button and are playing): it joins a game on the network, or hosts one.
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 16)
	box.add_child(cards)

	var sk := _card(cards, Color("2f7dd1"), 1.4)
	_play = _big_button(sk, "SKIRMISH", Color("2f7dd1"), 40)
	_play.pressed.connect(_on_skirmish)
	_card_text(sk, "Pick a ship and fight right away in one system. Joins a game on your network, or starts one.")
	_duel_row = HBoxContainer.new()
	_my_ship = _ship_picker("my_ship")
	_enemy_ship = _ship_picker("enemy_ship")
	var vs := Label.new()
	vs.text = " vs "
	_duel_row.add_child(_my_ship)
	_duel_row.add_child(vs)
	_duel_row.add_child(_enemy_ship)
	_host_rows.append_array([vs, _enemy_ship])
	sk.add_child(_duel_row)
	# Network Skirmish: you crew the team's ship unless you bring yours.
	_bring_box = CheckBox.new()
	_bring_box.text = "Bring my own ship (network game)"
	_bring_box.tooltip_text = "Joining a game on your network: your pick joins your team's fleet and you fly it.\nOff: you crew your team's ship, and offer yours to the host."
	_bring_box.button_pressed = Net.bring_own
	_bring_box.toggled.connect(func(on): Net.bring_own = on; _refresh_fleet())
	sk.add_child(_bring_box)
	_net_note = Label.new()
	_net_note.autowrap_mode = TextServer.AUTOWRAP_WORD
	_net_note.custom_minimum_size = Vector2(200, 0)
	_net_note.add_theme_color_override("font_color", Clarity.ACT)
	_net_note.visible = false
	sk.add_child(_net_note)
	var bots_row := HBoxContainer.new()
	var bots_label := Label.new()
	bots_label.text = "Bots:"
	bots_row.add_child(bots_label)
	_bots = OptionButton.new()
	for m in Net.BOT_MODES:
		_bots.add_item(m)
	_bots.selected = Net.settings.bots
	_bots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bots.item_selected.connect(func(i): Net.settings.bots = i)
	bots_row.add_child(_bots)
	sk.add_child(bots_row)
	var sc_row := HBoxContainer.new()
	var sc_label := Label.new()
	sc_label.text = "Fleets:"
	sc_row.add_child(sc_label)
	_scenario = OptionButton.new()
	for n in Scenarios.names():
		_scenario.add_item(n)
	_scenario.selected = int(Net.settings.get("scenario", Scenarios.DUEL))
	_scenario.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scenario.fit_to_longest_item = false
	_scenario.custom_minimum_size = Vector2(200, 0)
	_scenario.item_selected.connect(func(i): Net.settings.scenario = i; _refresh_fleet())
	sc_row.add_child(_scenario)
	sk.add_child(sc_row)
	_scenario_row = sc_row
	_swap = CheckBox.new()
	_swap.text = "Play the other side"
	_swap.button_pressed = Net.settings.get("swap", false)
	_swap.toggled.connect(func(on): Net.settings.swap = on; _refresh_fleet())
	sk.add_child(_swap)
	var ffb := _ff_box()
	sk.add_child(ffb)
	_host_rows.append_array([bots_row, sc_row, _swap, ffb])
	_fleet_info = Label.new()
	_fleet_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	_fleet_info.modulate = Color(1, 1, 1, 0.7)
	sk.add_child(_fleet_info)

	var gx := _card(cards, Color("e0a030"), 1.2)
	var gx_btn := _big_button(gx, "GALAXY MATCH", Color("e0a030"), 26)
	gx_btn.pressed.connect(_on_galaxy)
	_card_text(gx, "The full game: 3-5 solar systems, mining, bases and the Core. Steal their Core and hold it, or destroy every enemy ship and base.")
	var opts := GridContainer.new()
	opts.columns = 2
	gx.add_child(opts)
	_galaxy_row(opts)
	var tl := Label.new()
	tl.text = "Teams:"
	opts.add_child(tl)
	_teams = OptionButton.new()
	for k in [2, 3, 4]:
		_teams.add_item("%d" % k)
	_teams.selected = clampi(int(Net.settings.get("teams", 2)) - 2, 0, 2)
	_teams.item_selected.connect(func(i): Net.settings.teams = i + 2)
	opts.add_child(_teams)
	_show_teams()
	var pl := Label.new()
	pl.text = "Pirates:"
	opts.add_child(pl)
	_pirates = OptionButton.new()
	for k in ["Off", "Normal", "Heavy"]:
		_pirates.add_item(k)
	_pirates.selected = clampi(int(Net.settings.get("pirates", 1)), 0, 2)
	_pirates.item_selected.connect(func(i): Net.settings.pirates = i)
	opts.add_child(_pirates)
	var bl := Label.new()
	bl.text = "Bot teams:"
	opts.add_child(bl)
	var bt := OptionButton.new()
	for k in ["Off", "On"]:
		bt.add_item(k)
	bt.selected = 1 if bool(Net.settings.get("galaxy_bots", false)) else 0
	bt.tooltip_text = "On: teams with no players are flown by bots.\nOff: only players fly; empty teams just keep their base."
	bt.item_selected.connect(func(i): Net.settings.galaxy_bots = i == 1)
	opts.add_child(bt)
	# Two friends always landed in opposite teams (vision, 28 Dec): the host may
	# put everybody into the first one. Bots fly the others then.
	var gl := Label.new()
	gl.text = "Players:"
	opts.add_child(gl)
	var tg := OptionButton.new()
	for k in ["Split over the teams", "Together against bots"]:
		tg.add_item(k)
	tg.tooltip_text = "Split: every player who joins goes to the team with the fewest players.\nTogether: all players are on BLUE, bots fly the other teams."
	var show_together := func():
		var on := bool(Net.settings.get("together", false))
		tg.selected = 1 if on else 0
		bt.disabled = on
		bt.selected = 1 if on or bool(Net.settings.get("galaxy_bots", false)) else 0
	tg.item_selected.connect(func(i):
		Net.settings.together = i == 1
		if i == 1:
			Net.settings.galaxy_bots = true
		show_together.call())
	show_together.call()
	opts.add_child(tg)
	var el := Label.new()
	el.text = "Economy:"
	opts.add_child(el)
	_economy = OptionButton.new()
	for k in ["On", "Off"]:
		_economy.add_item(k)
	_economy.selected = 0 if bool(Net.settings.get("economy", true)) else 1
	_economy.tooltip_text = "On: mine, refine, print ships, pay for ammo and jump fuel.\nOff: free rebuilds, like a skirmish."
	_economy.item_selected.connect(func(i): Net.settings.economy = i == 0)
	opts.add_child(_economy)
	var fl := Label.new()
	fl.text = "Friendly fire:"
	opts.add_child(fl)
	var ff := _ff_box()
	ff.text = "On"
	opts.add_child(ff)
	_system_pick_row(opts)

	var bd := _card(cards, Color("9aa4b8"), 0.8)
	var builder := _big_button(bd, "BUILDER", Color("9aa4b8"), 28)
	builder.pressed.connect(func(): get_tree().change_scene_to_file(BUILDER))
	_card_text(bd, "Design ships cell by cell, load the presets, save your own and share them as a text code.")

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_status)

	# Test lab (G: "testing modes where you can setup anything from free
	# building to nonfighting enemies"): quick tests plus a free setup row.
	var pr := _card(box, Color("5fb3a8"), 0.0)
	var pr_title := Label.new()
	pr_title.text = "TEST LAB  (offline, just you; ships come from the Skirmish card)"
	pr.add_child(pr_title)
	var pr_row := HBoxContainer.new()
	pr_row.add_theme_constant_override("separation", 12)
	pr.add_child(pr_row)
	for opt in [
			["VS BOTS", "Bots fly the enemy; your own ship is yours alone. A normal fight, just offline.", "test", 1],
			["TARGET DUMMIES", "Enemy ships hold still and never shoot. Learn aiming and the guns.", "test", Net.BOTS_DUMMIES],
			["MOVING DUMMIES", "Enemy ships fly around but never shoot. Practise leading your shots.", "test", Net.BOTS_MOVING_DUMMIES],
			["GALAXY ALONE", "The full galaxy match offline with bots: explore, mine, try the Core.", "galaxy", 1]]:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pr_row.add_child(col)
		var b := Button.new()
		b.text = opt[0]
		b.custom_minimum_size = Vector2(0, 44)
		var mode: String = opt[2]
		var bots: int = opt[3]
		b.pressed.connect(func(): _practice(mode, bots))
		col.add_child(b)
		_card_text(col, opt[1])
	# Free setup: pick each part of the situation, then START TEST.
	var lab_title := Label.new()
	lab_title.text = "Or set up any test yourself:"
	pr.add_child(lab_title)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	pr.add_child(grid)
	_lab_where = _lab_pick(grid, "Where", LAB_WHERE)
	_lab_enemies = _lab_pick(grid, "Enemies", LAB_ENEMIES)
	_lab_my = _lab_ships(grid, "Your ships", "my_ship", 1, 4)
	_lab_en = _lab_ships(grid, "Enemy ships", "enemy_ship", 0, 4)
	_lab_solo = Label.new()
	_lab_solo.autowrap_mode = TextServer.AUTOWRAP_WORD
	_lab_solo.modulate = Color(1, 1, 1, 0.75)
	var lab_names := DesignLib.names()
	var show_solo := func(i: int) -> void:
		_lab_solo.text = DesignLib.solo_note(lab_names[i])
		_lab_solo.visible = _lab_solo.text != ""
	_lab_my[0].item_selected.connect(show_solo)
	show_solo.call(_lab_my[0].selected)
	_lab_seat = _lab_pick(grid, "Start as", LAB_SEATS.map(func(x): return x[0]))
	_lab_drill = _lab_pick(grid, "Drill", LAB_DRILLS.map(func(x): return x[0]))
	pr.add_child(_lab_solo)
	var go_row := HBoxContainer.new()
	go_row.add_theme_constant_override("separation", 12)
	pr.add_child(go_row)
	_lab_rich = CheckBox.new()
	_lab_rich.text = "Unlimited money, instant building (galaxy)"
	_lab_rich.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	go_row.add_child(_lab_rich)
	var go := Button.new()
	go.text = "START TEST"
	go.custom_minimum_size = Vector2(170, 40)
	go.pressed.connect(_start_lab)
	go_row.add_child(go)
	_card_text(pr, "Enemy ships 0 = nobody else out there. Drills keep giving your own ship fires, hull breaches or broken parts to fix. Free building: the BUILDER card; save a ship and it shows up in these lists.")

	# Network: games found on the LAN, join by address, host or play offline.
	var net := _card(box, Color("3a4560"), 0.0)
	var games_title := Label.new()
	games_title.text = "Games on your network (joining uses the host's mode)"
	net.add_child(games_title)
	_game_list = VBoxContainer.new()
	net.add_child(_game_list)
	var row := HBoxContainer.new()
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "Join by address (optional)"
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_ip_edit)
	var join_ip := Button.new()
	join_ip.text = "Join"
	join_ip.pressed.connect(func(): _start_join(_ip_edit.text.strip_edges()))
	row.add_child(join_ip)
	var host_btn := Button.new()
	host_btn.text = "Host new skirmish"
	host_btn.pressed.connect(func(): _set_mode("test"); _start_host())
	row.add_child(host_btn)
	net.add_child(row)
	_refresh_fleet()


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
	make.text = "GALAXIES..."
	make.tooltip_text = "Roll a galaxy, change it, save it and play in it."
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


## FLIGHT SCHOOL (scripts/tutorial): offline, one chapter at a time. On first
## launch the card glows and its button is the first thing focused.
func _tutorial_card(box: Container) -> void:
	var Tut = load("res://scripts/tutorial/tutorial.gd")
	var done: Array = Tut.done_chapters()
	var fresh := done.is_empty()
	var tc := _card(box, Clarity.ACT if fresh else Color("8ccbff"), 0.0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	tc.add_child(row)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	var t := Label.new()
	t.text = "FLIGHT SCHOOL" + ("   ·   new here? start with this" if fresh else "   ·   done, play it again any time")
	t.add_theme_font_size_override("font_size", 22)
	left.add_child(t)
	_card_text(left, "A short story, alone and offline (5-10 minutes): fix your damaged ship, do a mining job, trade at the Exchange, build a gun and beat a pirate. Then the match simply carries on.")
	var go := _big_button(row, "START" if fresh else "PLAY AGAIN", Clarity.ACT if fresh else Color("8ccbff"), 30)
	go.custom_minimum_size = Vector2(240, 84)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	go.pressed.connect(func(): _start_tutorial(Tut.next_chapter()))
	if fresh:
		go.grab_focus.call_deferred()
	# TRAINING (G 2026-12-18): one short drill per aspect of the game.
	var tr := _big_button(row, "TRAINING", Color("8ccbff"), 24)
	tr.name = "Training"
	tr.custom_minimum_size = Vector2(200, 84)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.tooltip_text = "Short drills, one per part of the game: flying, travel, guns, crew work and more."
	tr.pressed.connect(_open_training)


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


func _on_skirmish() -> void:
	_set_mode("test")
	_on_play()


func _on_galaxy() -> void:
	_set_mode("galaxy")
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
	o.item_selected.connect(func(i): Net.settings[key] = names[o.get_item_id(i)]; _refresh_fleet())
	return o


static var _last_offered := ""


func _refresh_fleet() -> void:
	# A network game decides fleets, bots and the rest: the card shows only
	# what this player chooses (their ship, bring it or not) and what happens.
	var net := not Net.games().is_empty()
	for c in _host_rows:
		c.visible = not net
	_fleet_info.visible = not net
	_net_note.visible = net
	var galaxy := net and str(Net.games()[0].get("mode", "test")) == "galaxy"
	_bring_box.visible = not galaxy   # a galaxy match prints ships at its yard instead
	_duel_row.visible = (net and not galaxy) or (not net and int(Net.settings.get("scenario", Scenarios.DUEL)) == Scenarios.DUEL)
	var shown := Net.settings.duplicate()
	if not shown.has("scenario"):
		shown.scenario = Scenarios.DUEL
	_fleet_info.text = Scenarios.describe(shown)
	if _duel_row.visible:
		var solo := DesignLib.solo_note(str(Net.settings.get("my_ship", "")))
		if solo != "":
			_fleet_info.text += "\n" + solo
	# The picker never pretends (vision): with a game on the network,
	# SKIRMISH joins it, and the host's ships are the fleet.
	if galaxy:
		_net_note.text = "Galaxy match found: GALAXY MATCH or SKIRMISH joins it. Your own ships print at its shipyard (Y)."
	elif net:
		var mine := str(Net.settings.get("my_ship", ""))
		var what := "You bring %s: it joins your team's fleet and you fly it." % mine
		if not Net.bring_own:
			what = ("You crew your team's ship. %s is offered to the host, who may pick it for you." % mine) if not DesignLib.is_preset(mine) \
				else "You crew your team's ship (the host picks the ships). Tick Bring my own ship to fly %s." % mine
		_net_note.text = "Network game found: SKIRMISH or GALAXY MATCH joins it. " + what


func _refresh_games(games: Array) -> void:
	if _fleet_info and _duel_row:
		_refresh_fleet()
	for c in _game_list.get_children():
		c.queue_free()
	for g in Net.other_games():
		var other := Label.new()
		other.text = Net.other_version(g)
		other.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_game_list.add_child(other)
	if games.is_empty():
		var none := Label.new()
		none.text = "None yet. SKIRMISH or GALAXY MATCH starts one." if Net.other_games().is_empty() else "SKIRMISH or GALAXY MATCH starts your own."
		none.modulate = Color(1, 1, 1, 0.6)
		_game_list.add_child(none)
		return
	for g in games:
		var b := Button.new()
		b.text = "%s  (%d players)" % [g.name, g.players]
		b.pressed.connect(_start_join.bind(g.ip, g.port))
		_game_list.add_child(b)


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
	notice.position = Vector2(clampf(vw.x * 0.31 - notice.size.x / 2.0, 12.0, vw.x - notice.size.x - 12.0), 18.0)


func _set_status(t: String) -> void:
	_status.text = t
	if t != "":
		show_notice(t)   # the line itself is below the fold in a small window (QA, 28 Dec)


func _set_buttons(enabled: bool) -> void:
	_play.disabled = not enabled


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
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit(0)
