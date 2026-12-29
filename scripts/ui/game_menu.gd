class_name GameMenu
extends CanvasLayer
## Esc in a match: a small menu with Resume, the AT A GLANCE sheet for
## what you are doing, all sheets, Settings and Leave match.
## The arena adds it as its FIRST child, so it sees Esc last: any open panel
## (shipyard, trade, tutorial cards) closes on Esc first and keeps the key.
## The match keeps running behind it (it is a LAN game: nothing pauses).

var _panel: PanelContainer
var _settings: SettingsPanel
var _glance_btn: Button
var _list: PanelContainer
var _elsewhere_btn: Button   # held: leave your body and wake somewhere else
var _elsewhere_t := 0.0
var _race_btn: Button
var _who: VBoxContainer      # who plays for whom
var _leave_btn: Button
var _leave_t := 0.0          # still asked: seconds the second click counts
const LEAVE_ASKS := 5.0
const ELSEWHERE_HOLD := 2.0


func _ready() -> void:
	layer = 90
	_panel = PanelContainer.new()
	_panel.theme = MenuLook.theme()
	var sb := MenuLook.box(Color(MenuLook.PLATE, 1.0), MenuLook.EDGE, 1, Vector2(22, 18))
	_panel.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_panel.add_child(box)
	box.add_child(MenuLook.title("MENU", 26))
	box.add_child(MenuLook.text("The match keeps running.", 15))
	_who = VBoxContainer.new()
	box.add_child(_who)
	for b in [["Resume", close], ["At a glance", _open_mine], ["All AT A GLANCE sheets", _open_list],
			["Settings", open_settings], ["Race", open_races], ["Respawn elsewhere", Callable()], ["Leave match", _leave]]:
		var btn := Button.new()
		btn.name = b[0].replace(" ", "")
		btn.text = b[0]
		btn.custom_minimum_size = Vector2(300, 40)
		if b[0] == "Race":
			_race_btn = btn
		if b[0] == "Respawn elsewhere":
			_elsewhere_btn = btn
		else:
			btn.pressed.connect(b[1])
		box.add_child(btn)
		if b[0] == "At a glance":
			_glance_btn = btn
		if b[0] == "Leave match":
			_leave_btn = btn
	_panel.visible = false
	# The match behind it steps back: no line of it reads on past the menu's sides.
	var veil := ColorRect.new()
	veil.name = "Veil"
	veil.color = Color(0.01, 0.015, 0.03, 0.62)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.visible = false
	add_child(veil)
	_panel.visibility_changed.connect(func(): veil.visible = _panel.visible or _list != null and _list.visible)
	if TestFlight.on():
		TestFlight.way_back(self)
	add_child(_panel)
	_build_list(sb)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--glance-menu-shot="):
			_shot_run.call_deferred(a.trim_prefix("--glance-menu-shot="))


## Dev: stills of the in-match path (Esc menu, sheet list, the sheet for your
## job, F1 help and Enter from it) into PREFIX_*.png, then quit.
func _shot_run(prefix: String) -> void:
	await get_tree().create_timer(14.0).timeout
	var snap := func(n: String):
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [prefix, n])
		print("[glance-menu] ", n)
	open()
	await snap.call("1_menu")
	_open_list()
	await snap.call("2_list")
	_list.visible = false
	_panel.visible = true
	_open_mine()
	await snap.call("3_mine")
	for g in get_tree().get_nodes_in_group("glance_sheet"):
		g._close()
	close()
	var ctl = get_parent().get("controller")
	ctl._show_help = true
	await snap.call("4_help")
	var ev := InputEventKey.new()
	ev.keycode = KEY_ENTER
	ev.pressed = true
	Input.parse_input_event(ev)
	await snap.call("5_enter")
	print("[glance-menu] sheets open: ", get_tree().get_nodes_in_group("glance_sheet").size())
	get_tree().quit()


## "Respawn elsewhere" is held, never clicked: it costs you 10 s and what you
## carry. Greyed with the reason when you may not (Respawn.leave_block).
func _process(delta: float) -> void:
	if _leave_t > 0.0:
		_leave_t = _leave_t - delta if _panel.visible else 0.0
		if _leave_t <= 0.0:
			_leave_btn.text = "Leave match"
	if not _panel.visible or _elsewhere_btn == null:
		_elsewhere_t = 0.0
		return
	var arena := get_parent()
	var why := Respawn.leave_block(arena, multiplayer.get_unique_id())
	_elsewhere_btn.disabled = why != ""
	if why == "" and _elsewhere_btn.is_pressed():
		_elsewhere_t += delta
	else:
		_elsewhere_t = 0.0
	_elsewhere_btn.text = "Respawn elsewhere  (%s)" % why if why != "" \
		else ("Respawn elsewhere  (hold 2 s)" if _elsewhere_t <= 0.0 else "Respawn elsewhere  (keep holding: %.1f s)" % maxf(0.0, ELSEWHERE_HOLD - _elsewhere_t))
	if _elsewhere_t >= ELSEWHERE_HOLD:
		_elsewhere_t = 0.0
		close()
		arena.controller._call("leave_body")


## Every sheet, three columns, Back at the foot.
func _build_list(sb: StyleBox) -> void:
	_list = PanelContainer.new()
	_list.visibility_changed.connect(func(): get_node("Veil").visible = _panel.visible or _list.visible)
	_list.add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_list.add_child(box)
	_list.theme = MenuLook.theme()
	box.add_child(MenuLook.title("AT A GLANCE", 26))
	box.add_child(MenuLook.text("One page of pictures for each part of the game. The match keeps running.", 15))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	for c in GlanceSheet.courses():
		if not c.has("sheet") and not c.has("builder") or not GlanceSheet.listed(c):
			continue
		if c.has("builder") and str(c.get("builder", "")) != "school":
			continue   # one builder sheet (Build School and Fix this ship share it)
		var btn := Button.new()
		btn.text = str(c.get("title", c.get("id", "")))
		btn.custom_minimum_size = Vector2(280, 36)
		var id := str(c.get("id", ""))
		btn.pressed.connect(func(): _show_sheet(id))
		grid.add_child(btn)
	var back := Button.new()
	back.name = "Back"
	back.text = "Back  (Esc)"
	back.custom_minimum_size = Vector2(160, 36)
	back.pressed.connect(func():
		_list.visible = false
		_panel.visible = true)
	box.add_child(back)
	_list.visible = false
	add_child(_list)


func _my_sheet() -> String:
	return GlanceSheet.id_for(get_parent().get("controller") if get_parent() else null)


func _open_mine() -> void:
	_show_sheet(_my_sheet())


func _open_list() -> void:
	_panel.visible = false
	_list.visible = true
	await get_tree().process_frame
	_list.position = (_list.get_viewport_rect().size - _list.size) * 0.5


func _show_sheet(id: String) -> void:
	var from_list := _list.visible
	var g := GlanceSheet.open_in_match(self, id)
	if g == null:
		return
	_panel.visible = false
	_list.visible = false
	g.closed.connect(func():
		if from_list:
			_list.visible = true
		else:
			_panel.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)


func is_open() -> bool:
	return _panel.visible or _list.visible or (_races != null and is_instance_valid(_races)) or (_settings != null and is_instance_valid(_settings))


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if not k.pressed or k.echo or k.keycode != KEY_ESCAPE:
		return
	if GlanceSheet.any_open(get_tree()) or MatchBuilder.showing():
		return   # the sheet (or the builder) closes on Esc itself
	var ctl = get_parent().get("controller")
	if not is_open() and ctl != null and ctl._show_help:
		return   # so does the F1 help: the menu lay over it (crew, 28 Dec)
	var eco = get_parent().get("economy")
	if eco != null and eco.view != null and eco.view.hud.panel_open():
		return   # the yard, the Exchange and a post close on Esc themselves ("Y or Esc closes")
	get_viewport().set_input_as_handled()
	if TestFlight.on() or Net.settings.has("fly_here"):   # out of the builder, or a look at your own system: Esc is the way back
		_leave()
	elif _list.visible:
		_list.visible = false
		_panel.visible = true
	elif _races != null and is_instance_valid(_races):
		_races.close()
	elif _settings != null and is_instance_valid(_settings):
		_settings.close()
	elif _panel.visible:
		close()
	else:
		open()


var _offer_btns: Array = []
var _races: RacePanel


func open() -> void:
	_panel.visible = true
	for c in _who.get_children():
		c.queue_free()
	if get_parent().get("match_rules"):
		_who.add_child(WhoPlays.rows(get_parent(), multiplayer.get_unique_id()))
	_fill_offers()
	var c := GlanceSheet.course_by_id(_my_sheet())
	_glance_btn.text = "At a glance: %s" % str(c.get("title", "THE MATCH")) if not c.is_empty() else "At a glance"
	_glance_btn.visible = not c.is_empty()
	_race_btn.visible = "crew" in get_parent()
	if _race_btn.visible:
		_race_btn.text = "Race: %s" % str(get_parent().crew.get(multiplayer.get_unique_id(), {}).get("race", "human")).to_upper()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame
	_panel.position = (_panel.get_viewport_rect().size - _panel.size) * 0.5


func close() -> void:
	_panel.visible = false
	_list.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func open_settings() -> void:
	_panel.visible = false
	_settings = SettingsPanel.new()
	add_child(_settings)
	_settings.closed.connect(func():
		_settings = null
		_panel.visible = true)


## Your race: the same row as in the main menu. Another one starts your
## levels again, so the title says so before you click.
func open_races() -> void:
	var arena := get_parent()
	_panel.visible = false
	var p := RacePanel.new()
	p.now = str(arena.crew.get(multiplayer.get_unique_id(), {}).get("race", "human"))
	p.block = Skill.change_block(arena, multiplayer.get_unique_id())
	p.in_match = true
	p.team = int(arena.crew.get(multiplayer.get_unique_id(), {}).get("team", 0))
	add_child(p)
	_races = p
	p.picked.connect(func(r): arena.controller._call("change_race", [r]))
	p.closed.connect(func():
		_races = null
		_panel.visible = true)


static func leave_asks(free: bool, host: bool, others: int) -> String:
	if free:
		return ""
	if host and others > 0:
		return "Click again: it ends for everybody (%d)" % (others + 1)
	return "Click again: this match is over" if host else "Click again: the others play on"


## One wrong click used to end the evening of everybody in the match: a match
## asks once more and says what is lost. Test flights and lessons just end.
func _leave() -> void:
	var others := multiplayer.get_peers().size()
	var school: bool = get_tree().root.get_node("Net").settings.has("tutorial")
	var ask := leave_asks(TestFlight.on() or others == 0 and (school or not get_parent().get("match_rules")), multiplayer.is_server(), others)
	if ask != "" and _leave_t <= 0.0:
		_leave_t = LEAVE_ASKS
		_leave_btn.text = ask
		return
	get_tree().root.get_node("Net").leave()
	get_tree().change_scene_to_file(TestFlight.BUILDER if TestFlight.on() else "res://scenes/main_menu.tscn")


## Host, Skirmish on a network: ships players offered for their team (cold
## run 4). One button each: that player flies it, on their team.
func _fill_offers() -> void:
	for b in _offer_btns:
		b.queue_free()
	_offer_btns.clear()
	var ar := get_parent()
	if ar == null or not ("offers" in ar) or not multiplayer.is_server():
		return
	var box: Node = _panel.get_child(0)
	for peer in ar.offers:
		var o: Array = ar.offers[peer]
		var btn := Button.new()
		btn.text = "Use %s: %s flies it for their team" % [o[0], o[1]]
		btn.custom_minimum_size = Vector2(300, 40)
		var pp: int = peer
		btn.pressed.connect(func(): ar.bring_ship(pp, str(ar.offers[pp][0]) if ar.offers.has(pp) else ""); close())
		box.add_child(btn)
		box.move_child(btn, 3)   # under the title, its line and who plays
		_offer_btns.append(btn)
