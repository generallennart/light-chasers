extends Node
## Dev: stills of the saw arm (Saws, SawArt) from both seats.
##   -- --offline --bots=0 --scenario=1 --test-mode --no-loading
##      "--my-ship=Ranger@laser>saw" --enemy-ship=Vanguard --saw-shots=DIR
## With a saw on the enemy ship instead, that one saws on us.
## From our own seat it is a guard too (SAW GUARD PASS): the pilot's keys and
## hints lie neither on the disc nor on the ship it eats (vision, 24 Dec).

var arena: Node
var _dir := ""
var _on := false
var _hold: Callable


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--saw-shots="):
			_dir = a.trim_prefix("--saw-shots=")
	DirAccess.make_dir_recursive_absolute(_dir)
	process_physics_priority = 1000
	_go.call_deferred()


func _physics_process(delta: float) -> void:
	if _hold.is_valid():
		_hold.call(delta)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout


func _still(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, n])
	print("[saw] %s: %s" % [n, arena.controller._incoming.text.replace("\n", " / ")])


var _bad := ""


## Where the pilot's lines stand, against the ship with its disc and the bracket.
func _lines(cutting: bool) -> void:
	var ctl: Node = arena.controller
	var bar: Control = ctl._volley_bar
	var row: Rect2 = Clarity.travel_row_rect
	var tool := Rect2(bar.global_position + bar.note_rect.position, bar.note_rect.size) if bar.tool_now != "" else Rect2()
	if _bad != "":
		return
	if not Clarity.travel_row_on() or row.position.y < bar.global_position.y + 40.0:
		_bad = "the key row %s stands over the weapon bar %s" % [row, bar.get_global_rect()]
	elif row.intersects(Clarity.own_ship_rect) or tool.intersects(Clarity.own_ship_rect) or tool.intersects(row):
		_bad = "row %s, hint %s, ship with its disc %s" % [row, tool, Clarity.own_ship_rect]
	elif cutting and bar.tool_now != "":
		_bad = "while it saws the hint says '%s'" % bar.tool_now
	elif not cutting and "hook" in arena.ships[ctl.my().ship].types and bar.tool_now != "[CLICK] fire the hook, 260 m":
		_bad = "the hook's hint says '%s'" % bar.tool_now
	elif ctl._volley_label.is_visible_in_tree() and ctl._volley_label.text.strip_edges() != "":
		_bad = "a sentence in the middle of the fight: '%s'" % ctl._volley_label.text


## Saw, hook and tractor on one ship: weapon bar, key row, hint and the bottom
## keys must still stand clear of each other, free and locked on (vision).
func _worst(me: Node, foe: Node) -> void:
	var ctl: Node = arena.controller
	var bar: Control = ctl._volley_bar
	var gun: int = range(me.types.size()).filter(func(i): return me.seat_of[i] == "helm" and str(me.types[i]).begins_with("laser")).front()
	var was: String = me.types[gun]
	me.types[gun] = "tractor"
	for locked: bool in [false, true]:
		me.target_id = foe.ship_id if locked else 0
		ctl._lock_on = locked
		me.last_hit = Defs.game_time()
		for holds: bool in [false, true]:
			await _wait(1.2 if not holds else 0.1)   # the bar slides up when you lock on
			me.hook_on = "ship:%d:0" % foe.ship_id if holds else ""
			me.hook_len = 260.0
			me.tractor_on = "Frigate Vanguard" if holds else ""
			for f in 3:
				await get_tree().process_frame
			# Before the next step finds nothing on the line and lets go.
			me.hook_on = "ship:%d:0" % foe.ship_id if holds else ""
			me.tractor_on = "Frigate Vanguard" if holds else ""
			await _still("worst_%s_%s" % ["locked" if locked else "free", "holds" if holds else "ready"])
			var tool := Rect2(bar.global_position + bar.note_rect.position, bar.note_rect.size)
			var under: Array = ctl._pilot_hud.small_rows
			var row: Rect2 = Clarity.travel_row_rect if Clarity.travel_row_on() else Rect2()
			var left: float = ctl._pilot_hud._left_end()
			if _bad != "":
				continue
			if locked != ctl.pilot_locked():
				_bad = "locked on: %s, wanted %s" % [ctl.pilot_locked(), locked]
			elif tool.size.x < 10.0 or (holds and not bar.tool_now.contains("AND TRACTOR HOLD")):
				_bad = "with hook and tractor the hint says '%s'" % bar.tool_now
			elif under.is_empty() or under.any(func(r): return r.grow(3.0).intersects(tool)):
				_bad = "hint %s stands on the bottom keys %s (locked %s, holds %s)" % [tool, under, locked, holds]
			elif row.has_area() and row.intersects(tool):
				_bad = "hint %s stands on the key row %s (locked %s, holds %s)" % [tool, row, locked, holds]
			elif tool.position.x < left + 4.0 or tool.end.x > get_viewport().get_visible_rect().size.x - 4.0:
				_bad = "hint %s runs into the panels at the left (%d)" % [tool, left]
	me.hook_on = "ship:%d:0" % foe.ship_id
	if _bad == "" and ("[E]" in ctl.tool_line(me, "helm") or "[Q]" in ctl.tool_line(me, "helm")):
		_bad = "the pilot is offered keys that fly the ship: %s" % ctl.tool_line(me, "helm")
	me.types[gun] = was
	me.hook_on = ""
	me.tractor_on = ""
	me.target_id = 0
	ctl._lock_on = false
	await _wait(1.2)


func _go() -> void:
	var me: Node = null
	while me == null:
		await get_tree().process_frame
		me = arena.ships.get(arena._aboard())
	var foe: Node = null
	for id in arena.ships:
		if arena.ships[id].team != me.team:
			foe = arena.ships[id]
	await _wait(3.0)
	var mine: bool = not Saws.arms(me).is_empty()
	var saw: Node = me if mine else foe
	var cut: Node = foe if mine else me
	var tag := "own" if mine else "enemy"
	var arm: int = Saws.arms(saw)[0]
	if "--saw-tear" in OS.get_cmdline_user_args():
		await _tear(saw, cut, me)
		return
	await _still(tag + "_idle")
	if mine:
		_lines(false)
		if "hook" in me.types:
			await _worst(me, foe)
	# The disc in the side of the other ship, a room of the outermost column.
	var row := 1
	var outer := func() -> int:
		var k := -1
		for i in cut.types.size():
			if cut.hp[i] > 0.0 and cut.cells[i].y == 0 and cut.cells[i].z == row and (k < 0 or cut.cells[i].x > cut.cells[k].x):
				k = i
		return k
	saw.global_basis = cut.global_basis * Basis(Vector3.UP, PI * 0.5)
	_hold = func(_delta: float) -> void:
		var k: int = outer.call()
		saw.online.fill(1)
		saw.velocity = Vector3.ZERO
		cut.velocity = Vector3.ZERO
		saw.global_basis = cut.global_basis * Basis(Vector3.UP, PI * 0.5)
		saw.global_position += cut.global_transform * cut.cell_pos(k) + cut.global_basis.x * cut.CELL * (Saws.TOUCH - 0.35) - saw.global_transform * Saws.disc(saw, arm)
		if saw != me:
			saw.inputs["helm"] = {"saw": true}
		if saw != me:
			Saws.step(saw, _delta, arena)
	if mine:   # the real key
		var e := InputEventKey.new()
		e.keycode = Keybinds.key("saw")
		e.physical_keycode = Keybinds.key("saw")
		e.pressed = true
		Input.parse_input_event(e)
	if "--saw-clip" in OS.get_cmdline_user_args():   # with --write-movie: sawing without a cut, for the flash check
		await _clip(saw, cut, arm)
		return
	await _wait(0.9)
	await _still(tag + "_cutting")
	if mine:
		_lines(true)
	if "--saw-close" in OS.get_cmdline_user_args():
		await _close(saw, arm)
	else:
		await _wait(1.2)
	await _still(tag + "_through")
	if mine:
		print("SAW GUARD %s" % ("PASS" if _bad == "" else "FAIL: " + _bad))
	get_tree().quit(0 if _bad == "" else 1)


## --saw-tear, "--my-ship=Ranger" --enemy-ship=Sawfish (or the other way round): the
## moment a ship tears free. The bow shield of the saw ship must be seen to break.
func _tear(saw: Node3D, cut: Node3D, me: Node3D) -> void:
	var at: Vector3 = cut.global_position - cut.global_basis.z * (cut.radius + saw.radius + 45.0)
	_hold = func(_delta: float) -> void:
		saw.global_position = at
		saw.velocity = Vector3.ZERO
		cut.velocity = Vector3.ZERO
		saw.look_at(cut.global_position)
	me.target_id = (saw if me == cut else cut).ship_id
	cut.set_meta("saw_was", saw.ship_id)
	await _wait(1.5)
	await _still("tear_0_before")
	Saws.thrown_off(saw, cut, arena)
	for k in 6:
		await _wait([0.03, 0.08, 0.12, 0.25, 0.6, 1.0][k])
		await _still("tear_%d" % (k + 1))
	print("SAW TEAR %s" % ("PASS" if Saws.bare_for(saw) > 0 else "FAIL: the shield stands"))
	get_tree().quit()


## The disc itself from a camera beside it, without the display.
func _close(saw: Node3D, arm: int) -> void:
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	arena.controller._split.set_process(false)
	arena.controller.set_process(false)
	get_viewport().disable_3d = false
	var cam := Camera3D.new()
	cam.far = 200000.0
	arena.add_child(cam)
	cam.make_current()
	var k := 0
	for v in [Vector3(14, 9, 10), Vector3(-3, 16, 20), Vector3(55, 25, 40), Vector3(150, 60, 110)]:
		var at: Vector3 = saw.global_transform * Saws.disc(saw, arm)
		cam.look_at_from_position(at + saw.global_basis * v, at, saw.global_basis.y)
		await _wait(0.15)
		await _still("close_%d" % k)
		k += 1


## 4 s of sawing in one take: from the pilot's seat, or with --saw-close from
## beside the disc. The part under the saw is kept whole, so nothing else moves.
func _clip(saw: Node3D, cut: Node, arm: int) -> void:
	var whole: Array = Array(cut.hp)
	var hold := _hold
	_hold = func(delta: float) -> void:
		hold.call(delta)
		for i in whole.size():
			cut.hp[i] = whole[i]
	if "--saw-close" in OS.get_cmdline_user_args():
		for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
			n.visible = false
		arena.controller._split.set_process(false)
		arena.controller.set_process(false)
		get_viewport().disable_3d = false
		var cam := Camera3D.new()
		cam.far = 200000.0
		arena.add_child(cam)
		cam.make_current()
		await _wait(0.4)   # the saw is in place
		var at: Vector3 = saw.global_transform * Saws.disc(saw, arm)
		cam.look_at_from_position(at + saw.global_basis * Vector3(14, 9, 10), at, saw.global_basis.y)
	await _wait(0.4)
	print("[saw] take from frame %d" % Engine.get_frames_drawn())
	await _wait(4.0)
	print("[saw] take to frame %d" % Engine.get_frames_drawn())
	get_tree().quit()
