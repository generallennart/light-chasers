extends Node
## Guard, needs a window: C lays exactly one mine and leaves the charges alone;
## K, short or held, is for the charges only.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      --my-ship=Bomber@armor>mines --enemy-ship=Vanguard --mine-keys

var arena: Node


func _ready() -> void:
	_go.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _press(key: Key, secs: float) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = key
		e.physical_keycode = key
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await _wait(secs if down else 0.4)


func _go() -> void:
	var me: Node = null
	while me == null:
		await get_tree().process_frame
		me = arena.ships.get(arena._aboard())
	await _wait(3.0)
	var fails := []
	var c: Key = Keybinds.key("mine")
	if Mines.rack(me) < 0 or me.count_alive("charge") == 0:
		fails.append("the test ship has no rack or no charges")
	else:
		me.cooldown[Mines.rack(me)] = 0.0
		await _press(KEY_K, 0.15)
		if not arena.mines.is_empty():
			fails.append("a short K laid a mine")
		await _press(c, 0.15)
		if arena.mines.size() != 1:
			fails.append("C laid %d mines" % arena.mines.size())
		if me.charge_hold != 0.0:
			fails.append("C armed the charges")
		me.cooldown[Mines.rack(me)] = 0.0
		await _press(c, 1.2)
		if arena.mines.size() != 2:
			fails.append("C held laid %d mines" % (arena.mines.size() - 1))
		me.cooldown[Mines.rack(me)] = 0.0
		var armed := [false]
		var look := func(): armed[0] = armed[0] or me.charge_hold > 0.5
		get_tree().physics_frame.connect(look)
		await _press(KEY_K, 1.5)
		get_tree().physics_frame.disconnect(look)
		if not armed[0]:
			fails.append("a held K did not arm the charges")
		if arena.mines.size() != 2:
			fails.append("a held K laid a mine")
	for f in fails:
		print("  FAIL: ", f)
	print("MINE KEYS ", "PASS" if fails.is_empty() else "FAIL")
	get_tree().quit(int(not fails.is_empty()))
