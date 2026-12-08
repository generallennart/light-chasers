extends Control
## Main menu: one big Play button. It joins a game found on the LAN, or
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
var _enemy_ship: OptionButton
var _duel_row: HBoxContainer
var _swap: CheckBox
var _fleet_info: Label
var _mode: OptionButton
var _galaxy_row: HBoxContainer
var _teams: OptionButton
var _pirates: OptionButton
var _economy: OptionButton
var _scenario_row: HBoxContainer


func _ready() -> void:
	_build_ui()
	Net.games_changed.connect(_refresh_games)
	Net.session_started.connect(_on_session_started)
	Net.session_failed.connect(func(r): _set_status(r); _set_buttons(true))
	_refresh_games(Net.games())
	_handle_command_line()


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("0b0f1a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.custom_minimum_size = Vector2(420, 0)
	box.position = Vector2(-210, -300)
	box.add_theme_constant_override("separation", 12)
	add_child(box)

	var title := Label.new()
	title.text = "LIGHT CHASERS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 44)
	box.add_child(title)

	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Your name"
	_name_edit.text = Net.player_name
	_name_edit.max_length = 24
	box.add_child(_name_edit)

	_play = Button.new()
	_play.text = "PLAY"
	_play.custom_minimum_size = Vector2(0, 72)
	_play.add_theme_font_size_override("font_size", 32)
	_play.pressed.connect(_on_play)
	box.add_child(_play)

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(_status)

	var games_title := Label.new()
	games_title.text = "Games on your network"
	box.add_child(games_title)
	_game_list = VBoxContainer.new()
	box.add_child(_game_list)

	var row := HBoxContainer.new()
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "Join by address (optional)"
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_ip_edit)
	var join_ip := Button.new()
	join_ip.text = "Join"
	join_ip.pressed.connect(func(): _start_join(_ip_edit.text.strip_edges()))
	row.add_child(join_ip)
	box.add_child(row)

	var host_btn := Button.new()
	host_btn.text = "Host a new game"
	host_btn.pressed.connect(_start_host)
	box.add_child(host_btn)

	var practice := Button.new()
	practice.text = "Play-test offline (just you and bots)"
	practice.pressed.connect(_start_offline)
	box.add_child(practice)

	var bots_row := HBoxContainer.new()
	var bots_label := Label.new()
	bots_label.text = "Bots when you host:"
	bots_row.add_child(bots_label)
	_bots = OptionButton.new()
	for m in Net.BOT_MODES:
		_bots.add_item(m)
	_bots.selected = Net.settings.bots
	_bots.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bots.item_selected.connect(func(i): Net.settings.bots = i)
	bots_row.add_child(_bots)
	box.add_child(bots_row)

	# Mode: the real game (galaxy match) or a quick test fight.
	if not Net.settings.has("mode"):
		Net.settings.mode = "galaxy"
	var mode_row := HBoxContainer.new()
	var mode_label := Label.new()
	mode_label.text = "Mode:"
	mode_row.add_child(mode_label)
	_mode = OptionButton.new()
	_mode.add_item("Galaxy match: systems, bases, the Core")
	_mode.add_item("Test fight: pick a scenario")
	_mode.selected = 0 if Net.settings.mode == "galaxy" else 1
	_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode.item_selected.connect(func(i): Net.settings.mode = "galaxy" if i == 0 else "test"; _refresh_fleet())
	mode_row.add_child(_mode)
	box.add_child(mode_row)
	_galaxy_row = HBoxContainer.new()
	var tl := Label.new()
	tl.text = "Teams:"
	_galaxy_row.add_child(tl)
	_teams = OptionButton.new()
	for k in [2, 3, 4]:
		_teams.add_item("%d" % k)
	_teams.selected = clampi(int(Net.settings.get("teams", 2)) - 2, 0, 2)
	_teams.item_selected.connect(func(i): Net.settings.teams = i + 2)
	_galaxy_row.add_child(_teams)
	var pl := Label.new()
	pl.text = "  Pirates:"
	_galaxy_row.add_child(pl)
	_pirates = OptionButton.new()
	for k in ["Off", "Normal", "Heavy"]:
		_pirates.add_item(k)
	_pirates.selected = clampi(int(Net.settings.get("pirates", 1)), 0, 2)
	_pirates.item_selected.connect(func(i): Net.settings.pirates = i)
	_galaxy_row.add_child(_pirates)
	var el := Label.new()
	el.text = "  Economy:"
	_galaxy_row.add_child(el)
	_economy = OptionButton.new()
	for k in ["On", "Off"]:
		_economy.add_item(k)
	_economy.selected = 0 if bool(Net.settings.get("economy", true)) else 1
	_economy.tooltip_text = "On: mine, refine, print ships, pay for ammo and jump fuel.\nOff: free rebuilds, like the test fights."
	_economy.item_selected.connect(func(i): Net.settings.economy = i == 0)
	_galaxy_row.add_child(_economy)
	box.add_child(_galaxy_row)

	# Scenario: which fleets fight (host only). See scripts/builder/scenarios.gd.
	var sc_row := HBoxContainer.new()
	var sc_label := Label.new()
	sc_label.text = "Scenario:"
	sc_row.add_child(sc_label)
	_scenario = OptionButton.new()
	for n in Scenarios.names():
		_scenario.add_item(n)
	_scenario.selected = int(Net.settings.get("scenario", 0))
	_scenario.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scenario.item_selected.connect(func(i): Net.settings.scenario = i; _refresh_fleet())
	sc_row.add_child(_scenario)
	box.add_child(sc_row)
	_scenario_row = sc_row
	_duel_row = HBoxContainer.new()
	_my_ship = _ship_picker("my_ship")
	_enemy_ship = _ship_picker("enemy_ship")
	var vs := Label.new()
	vs.text = " vs "
	_duel_row.add_child(_my_ship)
	_duel_row.add_child(vs)
	_duel_row.add_child(_enemy_ship)
	box.add_child(_duel_row)
	_swap = CheckBox.new()
	_swap.text = "Play the other side"
	_swap.button_pressed = Net.settings.get("swap", false)
	_swap.toggled.connect(func(on): Net.settings.swap = on; _refresh_fleet())
	box.add_child(_swap)
	_fleet_info = Label.new()
	_fleet_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	_fleet_info.modulate = Color(1, 1, 1, 0.75)
	box.add_child(_fleet_info)
	var builder := Button.new()
	builder.text = "Ship builder"
	builder.pressed.connect(func(): get_tree().change_scene_to_file(BUILDER))
	box.add_child(builder)
	_refresh_fleet()


func _ship_picker(key: String) -> OptionButton:
	var o := OptionButton.new()
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var names := DesignLib.names()
	for n in names:
		o.add_item(n)
	var cur := str(Net.settings.get(key, "Ranger"))
	o.selected = maxi(0, names.find(cur))
	Net.settings[key] = names[o.selected]
	o.item_selected.connect(func(i): Net.settings[key] = names[i]; _refresh_fleet())
	return o


func _refresh_fleet() -> void:
	var galaxy: bool = Net.settings.get("mode", "galaxy") == "galaxy"
	_galaxy_row.visible = galaxy
	_scenario_row.visible = not galaxy
	_swap.visible = not galaxy
	_duel_row.visible = not galaxy and int(Net.settings.get("scenario", 0)) == Scenarios.DUEL
	if galaxy:
		_fleet_info.text = "3-5 solar systems, one Outpost and Core per team. Steal a Core and hold it 5 minutes, or destroy every enemy ship and base. M opens the map."
	else:
		_fleet_info.text = Scenarios.describe(Net.settings)


func _refresh_games(games: Array) -> void:
	for c in _game_list.get_children():
		c.queue_free()
	if games.is_empty():
		var none := Label.new()
		none.text = "None yet. Press Play to start one."
		none.modulate = Color(1, 1, 1, 0.6)
		_game_list.add_child(none)
		return
	for g in games:
		var b := Button.new()
		b.text = "%s  (%d players)" % [g.name, g.players]
		b.pressed.connect(_start_join.bind(g.ip, g.port))
		_game_list.add_child(b)


func _on_play() -> void:
	_set_buttons(false)
	var games := Net.games()
	if games.is_empty():
		_set_status("Looking for games...")
		await get_tree().create_timer(SEARCH_TIME).timeout
		games = Net.games()
	if games.is_empty():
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
	_set_buttons(false)
	_set_status("Joining %s..." % ip)
	Net.join(ip, port)


func _on_session_started() -> void:
	get_tree().change_scene_to_file.call_deferred(ARENA)


func _apply_name() -> void:
	var n := _name_edit.text.strip_edges()
	if n != "":
		Net.player_name = n


func _set_status(t: String) -> void:
	_status.text = t


func _set_buttons(enabled: bool) -> void:
	_play.disabled = not enabled


## Supports: --name=X  --bots=0|1|2|3|4  --play  --offline  --host  --join=IP  (after "--" on the command line)
func _handle_command_line() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--name="):
			_name_edit.text = a.trim_prefix("--name=")
		elif a == "--galaxy":
			Net.settings.mode = "galaxy"
		elif a == "--test-mode":
			Net.settings.mode = "test"
		elif a.begins_with("--teams="):
			Net.settings.teams = clampi(int(a.trim_prefix("--teams=")), 2, 4)
		elif a.begins_with("--seed="):
			Net.settings.galaxy_seed = int(a.trim_prefix("--seed="))
		elif a.begins_with("--systems="):
			Net.settings.systems = clampi(int(a.trim_prefix("--systems=")), 3, 5)
		elif a == "--no-economy":
			Net.settings.economy = false
			_economy.selected = 1
		elif a.begins_with("--pirates="):
			Net.settings.pirates = clampi(int(a.trim_prefix("--pirates=")), 0, 2)
		elif a.begins_with("--core-countdown="):
			Net.settings.core_countdown = float(a.trim_prefix("--core-countdown="))
		elif a.begins_with("--raid-minute="):
			Net.settings.bot_raid_minute = float(a.trim_prefix("--raid-minute="))
		elif a.begins_with("--scenario="):
			Net.settings.mode = "test"
			Net.settings.scenario = clampi(int(a.trim_prefix("--scenario=")), 0, Scenarios.LIST.size() - 1)
			_scenario.selected = Net.settings.scenario
			_refresh_fleet()
		elif a.begins_with("--my-ship="):
			Net.settings.my_ship = a.trim_prefix("--my-ship=")
		elif a.begins_with("--enemy-ship="):
			Net.settings.enemy_ship = a.trim_prefix("--enemy-ship=")
		elif a == "--swap":
			Net.settings.swap = true
		elif a.begins_with("--menu-shot="):
			_menu_shot(a.trim_prefix("--menu-shot="))
			return
		elif a == "--designs-report":
			_designs_report()
			return
		elif a.begins_with("--bots="):
			Net.settings.bots = clampi(int(a.trim_prefix("--bots=")), 0, Net.BOT_MODES.size() - 1)
			_bots.selected = Net.settings.bots
	_refresh_fleet()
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
