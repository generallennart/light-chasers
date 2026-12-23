extends Node
## Dev: stills of LOCKED doors from the real rules.
##   -- --offline --bots=0 --scenario=1 --my-ship=Ranger --enemy-ship=Vanguard --lock-shots=DIR
## With --lock-plans too: the ship plans instead (control room, on foot, deck
## peek), doors in all states, and the four door pictures of the Learn sheet.

var arena: Node
var _dir := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--lock-shots="):
			_dir = a.trim_prefix("--lock-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	_go.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("[lock] " + n)


func _press(action: String, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = Keybinds.key(action)
	ev.keycode = Keybinds.key(action)
	ev.pressed = down
	Input.parse_input_event(ev)


## The door of the medbay (else any room) and a spot in front of it: [key, spot].
func _door(s: Node) -> Array:
	var best := []
	for k: Vector4i in ShipInterior.door_edges(s):
		if ShipInterior.is_hatch(k):
			continue
		var ts: Array = ShipInterior.door_tiles(k)
		for flip in [0, 1]:
			var at: Vector3 = ShipInterior.tile_center(ts[flip])
			var on: Array = ShipInterior.tiles(s).get(ts[1 - flip], [])
			if on.is_empty() or not ShipInterior.can_stand(s, at):
				continue
			if best.is_empty() or Defs.family(s.types[on[0]]) == "medbay":
				best = [k, at]
	return best


func _plans(s: Node) -> void:
	var states := func(skip = null) -> void:
		var n := 0
		var d: Dictionary = s.doors.duplicate()
		var lk := {}
		for k: Vector4i in ShipInterior.door_edges(s):
			if ShipInterior.is_hatch(k) or k == skip:
				continue
			d[k] = [ShipInterior.DOOR_CLOSED, ShipInterior.DOOR_OPEN, ShipInterior.DOOR_BROKEN, ShipInterior.DOOR_CLOSED][n % 4]
			if n % 4 == 3:
				lk[k] = true
			n += 1
		s.doors = d
		s.locked_doors = lk
	states.call()
	arena.crew[1].seat = "control"
	arena._sync_crew.rpc(arena.crew)
	await _wait(0.5)
	_tab(true)
	await _wait(1.5)
	await _still("plan_1_control")
	_tab(false)
	var dk := _door(s)
	arena._put_on_foot(1, s.ship_id, dk[1])
	arena._sync_crew.rpc(arena.crew)
	await _wait(4.0)
	var lk: Vector4i = s.locked_doors.keys()[0]
	for half in [false, true]:
		if half:
			s.door_work = {lk: [70.0, true]}
		_tab(true)
		await _wait(1.5)
		await _still("plan_3_attacked" if half else "plan_2_foot")
		_tab(false)
	s.door_work = {}
	arena.controller._dev_peek = "up"
	await _wait(1.5)
	await _still("plan_4_peek")
	arena.controller._dev_peek = ""
	await _wait(1.5)
	# The four pictures of the sheet: one door, no panels.
	for c in arena.controller.find_children("*", "CanvasLayer", true, false):
		c.visible = false
	for st in [["closed", ShipInterior.DOOR_CLOSED], ["locked", ShipInterior.DOOR_CLOSED], ["open", ShipInterior.DOOR_OPEN], ["broken", ShipInterior.DOOR_BROKEN]]:
		arena._set_door(s, dk[0], st[1])
		s.locked_doors = {dk[0]: true} if st[0] == "locked" else {}
		await _wait(1.5)
		await _still("door_" + st[0])
	get_tree().quit(0)


func _tab(down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_TAB
	ev.keycode = KEY_TAB
	ev.pressed = down
	Input.parse_input_event(ev)


func _go() -> void:
	await _wait(3.0)
	var mine: Node = arena.ships[arena.crew[1].ship]
	if "--lock-plans" in OS.get_cmdline_user_args():
		_plans(mine)
		return
	var foe: Node
	for id in arena.ships:
		if arena.ships[id].team != mine.team:
			foe = arena.ships[id]
	for s in [mine, foe]:
		var d := _door(s)
		var k: Vector4i = d[0]
		var who := "own" if s == mine else "boarder"
		arena._put_on_foot(1, s.ship_id, d[1])
		arena._sync_crew.rpc(arena.crew)
		await _wait(5.0)
		await _still(who + "_1_shut")
		if s == mine:
			_press("use", true)
			await _wait(0.7)
			await _still("own_2_locking")
			await _wait(0.6)
			_press("use", false)
		else:
			arena._set_door(s, k, ShipInterior.DOOR_CLOSED)
			s.locked_doors = {k: true}
		await _wait(1.2)
		await _still(who + "_3_locked")
		if s == mine:
			# Someone else breaks it from the other side.
			for i in 24:
				arena._door_hurt[[s.ship_id, k]] = 0.3 + i * 0.01
				arena._door_hit[[s.ship_id, k]] = arena._time
				arena._show_door_work(s, k)
				await _wait(0.05)
			await _still("own_4_under_attack")
			arena._door_hurt.clear()
			s.door_work = {}
			s.locked_doors = {}
		else:
			_press("fix", true)
			await _wait(4.0)
			await _still("boarder_4_breaking")
			await _wait(7.0)
			_press("fix", false)
			await _still("boarder_5_broken")
			await _sabotage(s)
	get_tree().quit(0)


## The boarder at a machine: the chip names the same work as the line.
func _sabotage(s: Node) -> void:
	for i in s.types.size():
		if Defs.family(s.types[i]) != "shield":
			continue
		for t: Vector3i in ShipInterior.tiles(s):
			var at: Vector3 = ShipInterior.tile_center(t)
			if ShipInterior.can_stand(s, at) and ShipInterior.nearest_door(s, at, 1.6).is_empty() and i in ShipInterior.tiles(s)[t]:
				arena._put_on_foot(1, s.ship_id, at)
				arena._sync_crew.rpc(arena.crew)
				await _wait(2.0)
				_press("fix", true)
				await _wait(1.5)
				await _still("boarder_6_sabotage")
				_press("fix", false)
				return
	print("[lock] no machine to sabotage")
