extends "res://scripts/dev/draw_test.gd"
## LAN guard, two games on one drawing (DrawLine): both click at random, one has
## a slow line, then one is gone. tools/draw_lan.sh runs both, twice:
##   --draw-lan=owner | guest   whose drawing it is; the host is one or the other
##   --draw-late=0.2            delay on every message this game gets

var arena: Node
var role := ""
var line: DrawLine
var _ends := false
var _sum_there := []
var _done_there := false


func _ready() -> void:
	name = "DrawLan"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--draw-lan="):
			role = a.trim_prefix("--draw-lan=")
	_go.call_deferred()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _until(what: Callable, secs: float) -> bool:
	var t := 0.0
	while not what.call():
		if t > secs:
			return false
		await _wait(0.1)
		t += 0.1
	return true


func _end(why: String) -> void:
	print("DRAWLAN %s %s" % [role.to_upper(), "PASS" if why == "" else "FAIL: " + why])
	await _wait(0.5)
	get_tree().quit(0 if why == "" else 1)


@rpc("any_peer", "reliable")
func _my_sum(sum: int, parts: int) -> void:
	_sum_there = [sum, parts]


@rpc("any_peer", "reliable")
func _finished() -> void:
	_done_there = true


func _other() -> int:
	return multiplayer.get_peers()[0] if not multiplayer.get_peers().is_empty() else 0


func _go() -> void:
	rng.seed = 5 if role == "owner" else 17
	if not await _until(func(): return _other() != 0 and arena.crew.has(multiplayer.get_unique_id()) and arena.crew.has(_other()) and arena.economy != null, 80.0):
		await _end("nobody joined")
		return
	await _wait(2.0)
	line = DrawLine.of(arena)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--draw-late="):
			line.late = float(a.trim_prefix("--draw-late="))
	line.told.connect(func(t): print("DRAWLAN %s reads: %s" % [role, t]))
	if arena.crew[_other()].team != arena.crew[multiplayer.get_unique_id()].team:
		await _end("not in one team: start the host with --together")
		return
	await _wait(2.0)
	var mb := MatchBuilder.of(arena)
	var why := mb.open("Vanguard")
	if why != "":
		await _end("the builder does not open: " + why)
		return
	b = mb.builder
	await _wait(1.0)
	if role == "owner":
		if line.owner_id == 0:   # the open builder offers it by itself
			line.offer(b)
	else:
		if not await _until(func(): return not line.to_join().is_empty(), 20.0):
			await _end("I never hear that my teammate draws")
			return
		b._new()
		line.join(line.to_join()[0][0], b)
	if not await _until(func(): return line.shared() and line._desk != null, 20.0):
		await _end("we never come together")
		return
	var began := DrawSteps.sum(_five())
	var steps := 0
	for n in 60:
		var was := b._acts as int
		b._snapshot()
		_act()
		b._rebuild()
		if rng.randf() < 0.15:
			await _wait(0.05)
			b._do_undo()
		steps += int(b._acts != was)
		if n % 20 == 19:
			print("DRAWLAN %s: %d of 60 after %d s" % [role, n + 1, Time.get_ticks_msec() / 1000])
		await _wait(0.1)
	_finished.rpc()
	if not await _until(func(): return _done_there and line._desk.waiting.is_empty(), 30.0):
		await _end("%d of my steps never got an answer" % line._desk.waiting.size())
		return
	await _wait(3.0)
	_my_sum.rpc(DrawSteps.sum(_five()), b.cells.size())
	if not await _until(func(): return not _sum_there.is_empty(), 20.0):
		await _end("the other says nothing")
		return
	if _sum_there[0] != DrawSteps.sum(_five()):
		await _end("two ships: mine has %d parts, the other's %d" % [b.cells.size(), _sum_there[1]])
		return
	if DrawSteps.sum(_five()) == began:
		await _end("nothing was drawn: nothing is proved")
		return
	print("DRAWLAN %s: %d actions, same ship of %d parts, %d of my steps to undo" % [role, steps, b.cells.size(), line._desk.undo.size()])
	why = await _guest_buttons()
	if why != "":
		await _end(why)
		return
	# One is gone without a word, the other draws on with what stands there.
	if not multiplayer.is_server():
		await _wait(1.0)
		await _end("")
		return
	var stood := DrawSteps.sum(_five())
	if not await _until(func(): return not line.shared(), 30.0):
		await _end("the other is gone and I still draw with them")
		return
	if DrawSteps.sum(_five()) != stood:
		await _end("the other left and took parts along")
		return
	b._snapshot()
	b._do_op({"op": "remove", "at": b.cells.keys()[0]})
	b._reskin()
	await _wait(0.5)
	b._do_undo()
	await _end("" if DrawSteps.sum(_five()) == stood else "alone again, and Undo does not bring my part back")


## Name and paint are the owner's and travel; a guest's Save is a copy beside a
## ship of the same name, and Delete takes nothing.
func _guest_buttons() -> String:
	if role == "owner":
		b._name_edit.text = "Joint"
		b._name_edit.text_changed.emit("Joint")
		b._set_paint("shade", 2)
		return "" if await _until(func(): return _done_buttons, 30.0) else "the guest never tried its buttons"
	if not await _until(func(): return b.design_name == "Joint" and int(b.paint.shade) == 2, 15.0):
		return "the owner's name and paint never come: %s, %s" % [b.design_name, b.paint]
	var own := DesignLib.get_design("Dart").duplicate(true)
	own.name = "Joint"
	DesignLib.save(own)
	var was := DesignLib.to_code(DesignLib.get_design("Joint"))
	b._save_btn.pressed.emit()
	b._save_btn.pressed.emit()
	b._delete_btn.pressed.emit()
	await _wait(0.3)
	var copies := DesignLib.names().filter(func(n): return n.begins_with("Joint"))
	if copies.size() != 2 or DesignLib.to_code(DesignLib.get_design("Joint")) != was or b.design_name != "Joint" or not line.shared():
		return "a guest's Save and Delete: %s, the drawing is called %s, together %s" % [copies, b.design_name, line.shared()]
	if b._delete_dlg != null and b._delete_dlg.visible or b._name_edit.editable:
		return "a guest can delete or name the owner's ship"
	_buttons_done.rpc()
	await _wait(0.5)
	return ""


var _done_buttons := false


@rpc("any_peer", "reliable")
func _buttons_done() -> void:
	_done_buttons = true
