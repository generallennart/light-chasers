extends "res://scripts/dev/systems_test.gd"
## Review stills / clip of the respawn stations (crew thread, 23 Dec).
##   -- --offline --galaxy --seed=7 --pirates=0 --bots=0 --respawn-shots=DIR
## You and two crewmates die aboard a Vanguard in a fight 3 km from the
## Outpost; then the same on a Ranger (clone cockpit). The fight itself is
## staged (foe_hit_t held fresh); every wait is the game's own, only skipped
## ahead between stills. --respawn-clip: no stills, runs through at game speed.

var _dir := ""
var _own: Node
var _fight := false
var _clip := "--respawn-clip" in OS.get_cmdline_user_args()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--respawn-shots="):
			_dir = a.trim_prefix("--respawn-shots=")
	_go()


func _physics_process(_d: float) -> void:
	if is_instance_valid(_own):
		_own.set_meta("last_fire", -100.0)
		_own.set_meta("foe_hit_t", Defs.game_time() if _fight else -100.0)
		for id in arena.ships:   # another ship of ours in its own fight: the greyed row
			if arena.ships[id].design_name == "Dart" and arena.ships[id].team == 0:
				arena.ships[id].set_meta("foe_hit_t", Defs.game_time())


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	if _clip:
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("[respawn] ", n, "  ", Respawn.plate(arena, 1) if arena.crew[1].dead > 0.0 else "awake")


func _key(k: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = k
		ev.physical_keycode = k
		ev.pressed = down
		Input.parse_input_event(ev)
	await _wait(0.6)


## The head's time, moved on (stills only).
func _skip_to(left: float) -> void:
	if arena._respawn_lines.has(_own.ship_id):
		arena._respawn_lines[_own.ship_id].left = left
	await _wait(0.7)


const NAMES := {901: "Mara", 902: "Jonas", 903: "Tilda", 904: "Oskar", 905: "Bartholomew", 906: "Yusuf", 907: "Ines", 908: "Pavel", 909: "Greta"}


func _crew_up(design: String, mates := [901, 902]) -> void:
	var base = arena.match_rules.home_base(0)
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	var at: Vector3 = base.global_position + Vector3(0, 60, 3000)
	arena._spawner.spawn({"id": id, "team": 0, "design": design, "design_data": DesignLib.get_design(design), "slot": 0,
		"pos": at, "yaw": 0.0, "sys": arena.galaxy.ship_system(base)})
	_own = arena.ships[id]
	await _wait(1.0)
	arena._put_in_seat(1, id, "helm")
	for p in mates:
		Net.players[p] = NAMES[p]
		arena.crew[p] = {"team": 0, "ship": 0, "seat": "", "walk": id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}, "last_ship": id}
		arena._put_on_foot(p, id, Interior.open_spot(_own, Interior.seat_tile(_own, "helm"), Interior.tile_center(Interior.seat_tile(_own, "helm"))))
	arena._sync_crew.rpc(arena.crew)


func _stations(hp: float) -> void:
	for i in _own.types.size():
		if Defs.family(_own.types[i]) in Respawn.STATIONS:
			_own.hp[i] = hp


func _die(cause: String, others: Array = []) -> void:
	for p in others:
		arena._kill(p, "room_hit")
	if not others.is_empty():
		await _wait(1.0)
	arena._kill(1, cause)
	arena._sync_crew.rpc(arena.crew)


## --respawn-part=line | wake | menu | clone: one part per run (they can run
## side by side); without it all four.
func _go() -> void:
	var part := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--respawn-part="):
			part = a.trim_prefix("--respawn-part=")
	await _wait(3.0)
	if part in ["", "line"]:
		await _crew_up("Vanguard")
		_fight = true
		await _wait(0.5)
		await _die("room_hit", [901])
		await _wait(4.0)
		await _still("01_second_in_line")
		await _key(KEY_R)
		await _still("02_picker_in_fight")
		await _key(KEY_R)
		_stations(0.0)
		await _wait(1.0)
		await _still("03_medbay_broken")
	if part in ["", "wake"]:
		await _crew_up("Vanguard")
		_fight = true
		await _die("fire")
		await _wait(4.0)
		await _skip_to(14.0)
		await _still("04_you_are_next")
		await _skip_to(1.0)
		await _wait(2.5)
		await _still("05_awake_in_the_medbay")
		arena._kill(902, "fire")
		arena._sync_crew.rpc(arena.crew)
		await _wait(2.0)
		await _still("12_teammate_in_line")
	if part == "clip":
		# The whole wait in one take; the line's time is moved on twice so it
		# fits half a minute (never the last 6 s of either wake).
		await _crew_up("Vanguard")
		_fight = true
		await _wait(0.5)
		await _die("room_hit", [901])
		await _wait(6.0)
		await _skip_to(6.0)
		await _wait(8.0)
		await _skip_to(7.0)
		await _wait(11.0)
	if part in ["", "menu"]:
		await _crew_up("Vanguard")
		_fight = true
		for c in arena.find_children("*", "CanvasLayer", true, false):
			if c is GameMenu:
				c.open()
				await _wait(0.5)
				await _still("06_menu_in_a_fight")
				_fight = false
				await _wait(0.5)
				await _still("07_menu_out_of_a_fight")
				c.close()
		await _die("left")
		await _wait(1.5)
		await _still("08_respawn_elsewhere")
	if part in ["", "clone"]:
		await _crew_up("Lancer")
		_fight = true
		await _die("fire", [901])
		await _wait(4.0)
		await _still("09_clone_cockpit_line")
		await _skip_to(1.0)
		await _wait(2.5)
		await _skip_to(1.0)
		await _wait(2.5)
		await _still("10_awake_at_the_cockpit")
	if part == "take":
		await _take_shots()
	if part in ["", "full"]:
		# The tallest ship bar: the preset with the most rows, five aboard,
		# nearly every system broken (each one takes a named row).
		for dn in ["Beacon", "Lighthouse"]:
			await _crew_up(dn, NAMES.keys())
			await _wait(1.0)
			for i in _own.types.size():
				if not Defs.family(_own.types[i]) in ["helm", "reactor", "hull", "armor"]:
					_own.hp[i] = 0.0
			_fight = true
			arena._kill(904, "fire")
			arena._sync_crew.rpc(arena.crew)
			await _wait(1.0)
			var b: Control = arena.controller.ship_bar
			print("[respawn] %s bar: top %d, %d high" % [dn, b.position.y, b.size.y])
			await _still("30_fullest_bar_" + dn.to_lower())
			_fight = false
	if part in ["", "hud"]:
		# The HUD's own cases: five in line with you in it, then you alive
		# with people waiting for the medbay and for a clone cockpit.
		await _crew_up("Vanguard", [901, 902, 903, 904])
		_fight = true
		await _die("fire", [901, 902, 903])
		await _wait(0.5)
		arena._kill(904, "fire")
		await _wait(3.0)
		await _still("20_five_in_line")
		for k in 4:
			await _skip_to(0.5)
			await _wait(1.0)
		await _wait(2.0)
		for p in [901, 902]:
			arena._kill(p, "fire")
		arena._sync_crew.rpc(arena.crew)
		await _skip_to(14.0)
		await _still("21_two_in_line_seen_aboard")
		_stations(0.0)
		await _wait(1.0)
		await _still("22_medbay_broken_with_a_line")
		await _crew_up("Lancer")
		await _wait(2.0)
		await _still("23_clone_cockpit_nobody_waits")
		_fight = true
		arena._kill(901, "fire")
		arena._sync_crew.rpc(arena.crew)
		await _wait(1.5)
		await _still("24_clone_cockpit_one_in_line")
	get_tree().quit(0)


func _until_awake() -> void:
	while arena.crew[1].dead > 0.0:
		await _wait(0.5)
	await _wait(4.0)   # the RESPAWNED notice goes


## Capture with respawn stations: the owner's wait and the list after the loss,
## then the boarder's prompt at the medbay and a take a waking owner stops.
func _take_shots() -> void:
	await _crew_up("Vanguard")
	_fight = true
	var helm := Interior.tile_center(Interior.seat_tile(_own, "helm"))
	arena.crew[950] = {"team": 1, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	await _die("shot:950", [901, 902])
	arena._put_on_foot(950, _own.ship_id, helm)
	arena._start_capture(950, _own)
	arena._sync_crew.rpc(arena.crew)
	await _wait(5.0)
	await _still("20_owner_waits_too_late")
	_skip_to(8.0)
	await _wait(1.0)
	await _still("20b_owner_waits_in_time")
	arena._capture_ship(_own, 950)
	await _wait(1.0)
	await _still("21_ship_lost_list_opens")
	arena.crew.erase(950)
	_fight = false
	await _until_awake()
	await _crew_up("Ranger")
	_own.set_team(1)
	for p in [901, 902]:
		arena.crew[p].team = 1
	arena._put_on_foot(902, _own.ship_id, helm)
	var med: int = Respawn.station(_own).part
	arena._put_on_foot(1, _own.ship_id, Respawn.wake_spot(_own, med))
	arena._sync_crew.rpc(arena.crew)
	await _wait(2.5)
	await _still("22_boarder_at_the_medbay")
	arena._kill(901, "shot:1")
	arena._kill(902, "shot:1")
	arena._put_on_foot(1, _own.ship_id, Interior.tile_center(Interior.seat_tile(_own, "helm")))
	arena._start_capture(1, _own)
	arena._sync_crew.rpc(arena.crew)
	await _wait(5.0)
	await _still("23_taking")
	Respawn.wake(arena, 901, _own)
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	await _still("24_an_owner_woke")
