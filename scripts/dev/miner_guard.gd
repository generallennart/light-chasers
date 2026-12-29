extends "res://scripts/dev/lock_shots.gd"
## A mining ship's pilot sees N with the state it is in, and HOLD FULL without
## Tab (specs/hud-doors-shots-hold-xp-plan.md, 3). Needs a display (xvfb):
##   --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading --miner-guard[=DIR]

const SIZES := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1920, 1080)]

var hud: Control
var _me: Node
var _size: Vector2i
var _view: Node = preload("res://scripts/dev/guard_view.gd").new()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--miner-guard="):
			_dir = a.trim_prefix("--miner-guard=")
	add_child(_view)
	_run.call_deferred()


func _snap(what: String) -> void:
	await _view.still("" if _dir == "" else "%s/%s_%d.png" % [_dir, what, get_window().size.x])


func _run() -> void:
	await _wait(4.0)
	var c: Dictionary = arena.crew[1]
	var dart: Node = arena.ships.get(c.ship)
	var id: int = arena.spawn_ship_at(c.team, "Gleaner", DesignLib.get_design("Gleaner"), dart.global_position + Vector3(0, 400, 0), 0.0, int(dart.system))
	await _wait(0.5)
	var no_laser := await _without_laser(dart)
	arena._put_in_seat(1, id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	c = arena.crew[1]
	_me = arena.ships.get(id)
	hud = arena.controller._pilot_hud
	var bad := no_laser if _me != null and c.seat == "helm" else "not at the helm (%s)" % c
	for size: Vector2i in SIZES:
		if bad == "":
			_size = size
			get_window().size = size
			await _wait(0.5)
			bad = await _miner()
			if bad == "":
				bad = await preload("res://scripts/dev/notice_check.gd").run(self, _me, ["helm", "foot"])
	print("MINER GUARD %s" % ("PASS" if bad == "" else "FAIL: " + bad))
	get_tree().quit(0 if bad == "" else 1)


## N at the helm of a ship without a mining laser says so and switches nothing.
func _without_laser(ship: Node) -> String:
	arena._put_in_seat(1, ship.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await _wait(1.0)
	var said := []
	var hear := func(text: String) -> void: said.append(text)
	arena.controller.said.connect(hear)
	var e := InputEventKey.new()
	e.keycode = KEY_N
	e.physical_keycode = KEY_N
	e.pressed = true
	Input.parse_input_event(e)
	await _wait(0.6)
	arena.controller.said.disconnect(hear)
	await _snap("no_laser")
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)
	arena.economy.toggle_mining(ship.ship_id)
	if ship.types.has("mining"):
		return "the first ship has a mining laser: this part tests nothing"
	if not said.any(func(t): return t.begins_with("NO MINING LASER")):
		return "N without a mining laser: %s" % [said]
	return "N switches a laser the ship hasn't got" if arena.economy.mining_off.has(ship.ship_id) else ""


func _miner() -> String:
	var econ: Node = arena.economy
	Clarity.hint_t = 0.0
	if hud._miner != [true, false]:
		return "laser on, hold empty: the row knows %s (%s: %s)" % [hud._miner, _me.design.name, econ.view.snap.get("ships", {}).get(_me.ship_id)]
	econ.toggle_mining(_me.ship_id)
	await _wait(0.6)
	if hud._miner != [false, false]:
		return "laser off: the row knows %s" % [hud._miner]
	econ.toggle_mining(_me.ship_id)
	# Every square in use, and a pickup refused.
	econ.store().put(_me, "ferrite_ore", 1e6)
	_me.set_meta("hold_full", true)
	Clarity.hint_t = 1e6   # the hints have faded: a full hold still shows
	var mid := Rect2()
	for i in 200:   # caught as it comes: three seconds pass quickly on a slow screen
		await get_tree().process_frame
		mid = hud.full_centre
		if mid.size.x > 0.0:
			break
	await _snap("hold_full")
	# At the centre too, once, for 3 s, clear of everything.
	if mid.size.x <= 0.0 or absf(mid.get_center().x - hud.get_viewport_rect().size.x / 2.0) > 2.0:
		return "the hold filled, and nothing says so at the centre (%s)" % mid
	for b: Rect2 in Clarity.hud_blocks + [Clarity.travel_row_rect, Clarity.own_ship_rect]:
		if b.intersects(mid):
			return "HOLD FULL at the centre, %s, lies on %s" % [mid, b]
	await _wait(hud.FULL_SAID + 0.5)
	if hud.full_centre.size.x > 0.0:
		return "HOLD FULL stays at the centre"
	var r: Rect2 = hud.full_plate
	if hud._miner != [true, true] or r.size.x <= 0.0:
		return "a full hold is not said (%s, %s)" % [hud._miner, r]
	if not hud.get_viewport_rect().encloses(r):
		return "HOLD FULL leaves the screen: %s" % r
	for b: Rect2 in Clarity.hud_blocks + [Clarity.travel_row_rect, Clarity.status_block, Clarity.own_ship_rect]:
		if b.intersects(r):
			return "HOLD FULL at %s lies on %s" % [r, b]
	econ.store().take(_me, "ferrite_ore", 1e6)
	hud._full_at = -100.0
	Clarity.hint_t = 0.0
	await _wait(0.8)
	await _snap("hold_free")
	if hud._miner != [true, false] or hud.full_plate.size.x > 0.0:
		return "there is room again, and HOLD FULL stays"
	return ""
