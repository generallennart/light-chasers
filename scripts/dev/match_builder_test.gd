extends Node
## Dev: plays the builder over a running match as a player would (keys and
## clicks through the viewport) and checks the promises of
## specs/match-builder-plan.md section 9. Needs a window (xvfb):
##   --offline --galaxy --seed=3 --bots=3 --match-builder-test[=DIR for stills]
## Prints MATCH BUILDER PASS / FAIL.

var arena: Node
var dir := ""
var fails: Array[String] = []
var mb: MatchBuilder


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


func _ok(cond: bool, what: String) -> void:
	print("[mb] %s %s" % ["ok  " if cond else "FAIL", what])
	if not cond:
		fails.append(what)


## Clip (--match-builder-test=clip with --write-movie): two pirates jump a
## player who designs 1.4 km from base and does nothing about it.
func _clip(s: Node) -> void:
	var secs := func(t: float):
		for i in int(t * 30.0):
			await get_tree().process_frame
	s.global_position += Vector3(0, 300, 1400)
	await secs.call(1.0)
	print("[mb] CLIP START frame %d" % Engine.get_process_frames())
	await secs.call(1.5)
	await _key(KEY_Y)
	await secs.call(1.2)
	var y := _yard()
	await _click(y.global_position + Vector2(y.W - 282 + 90, 26))
	await secs.call(1.0)
	var fwd: Vector3 = -s.global_basis.z
	for k in 2:
		arena.spawn_design(8, "Ranger", s.global_position + fwd * 700.0 + s.global_basis.x * (k * 160.0 - 80.0), s.global_rotation.y + PI, 0, {}, int(s.system))
	await _key(KEY_1)
	for at in [Vector2(653, 280), Vector2(653, 320), Vector2(653, 360)]:
		await secs.call(0.5)
		await _click(at)
	var i := 0
	while mb.is_open and i < 1200:
		i += 1
		await get_tree().process_frame
	print("[mb] closed by itself after %d frames, ship alive %s" % [i, s.alive])
	await secs.call(4.0)
	get_tree().quit(0)


func _wall(s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < s * 1000.0:
		await get_tree().process_frame


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _key(k: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(2)


func _click(at: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = at
		e.global_position = at
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(2)


func _snap(n: String) -> void:
	if dir == "":
		return
	await _frames(3)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, n])


## Clicks a drawn button of the strip by its words' order (0 = back).
func _strip_click(i: int) -> void:
	await _click((mb._btns[i][0] as Rect2).get_center())


func _yard() -> Control:
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("shipyard_panel.gd"):
			return n
	return null


func _loading() -> bool:
	for n in get_tree().root.get_children():
		if n is LoadingScreen:
			return true
	return false


func _run() -> void:
	var c = arena.controller
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 240000:
		await get_tree().process_frame
		var m0: Dictionary = arena.crew.get(1, {})
		if arena.economy != null and m0.get("ship", 0) != 0 and arena.ships.has(m0.ship) and arena.ships[m0.ship].alive and _yard() != null and not _loading():
			break
	mb = MatchBuilder.of(arena)
	var s: Node = mb.ship()
	if s == null:
		_ok(false, "seated in a ship")
		_done()
		return
	print("[mb] in %s, seat %s, after %.0f s" % [s.display_name(), arena.crew[1].seat, (Time.get_ticks_msec() - t0) / 1000.0])
	if dir == "clip":
		await _clip(s)
		return
	if dir.begins_with("print:"):   # only the prints, stills to the folder after it
		dir = dir.trim_prefix("print:")
		await _prints()
		_done()
		return
	if dir.begins_with("refit:"):   # CHANGE MY SHIP and FIT IT TO MY SHIP
		dir = dir.trim_prefix("refit:")
		await _refits(dir.get_slice(":", 0) if ":" in dir else "")
		_done()
		return
	await _wall(3.0)
	var rules_was := str(Net.settings)
	# 1. The yard, and in.
	await _key(KEY_Y)
	var y := _yard()
	_ok(y.is_visible_in_tree(), "Y opens the yard")
	y.category = "Boarding"
	y.selected = "Siege Barge"
	await _snap("1-yard")
	_ok(not c._globe.visible or not Clarity.modal_rect.intersects(c._globe.get_global_rect()), "the yard panel cuts no globe in half")
	_ok(mb.refusal() == "", "docked and calm: no refusal (%s)" % mb.refusal())
	await _click(y.global_position + Vector2(y.W - 282 + 90, 26))
	await _frames(4)
	_ok(mb.is_open and not y.visible, "DESIGN A SHIP opens the builder")
	if not mb.is_open:
		_done()
		return
	await _wall(3.0)
	await _snap("2-calm")
	var b = mb.builder
	# 2. Nothing pressed here reaches the match.
	var before := [c._jump_presses, c._ejump_presses, c._volley, c._detonates, arena.crew[1].seat, _map()]
	for k in [KEY_SPACE, KEY_W, KEY_M, KEY_G, KEY_1, KEY_2, KEY_F, KEY_N, KEY_Y, KEY_TAB]:
		await _key(k)
	await _click(Vector2(640, 420))
	_ok(before == [c._jump_presses, c._ejump_presses, c._volley, c._detonates, arena.crew[1].seat, _map()], "no key or click reaches the ship")
	_ok(not y.visible, "Y does not open the yard under it")
	var i0: Dictionary = s.inputs.get("helm", {})
	_ok(i0.get("hold_vel", null) == Vector3.ZERO, "the helm holds still")
	# 3. A real edit, then an attack nobody answers.
	b.cells[Vector3i(1, 0, 0)] = ["hull", "", "", 0, false]
	b._rebuild_owner()
	b._reskin()
	b._rebuild()
	var code: String = DesignLib.to_code(b._design())
	ShipSystems.mark_foe_hit(s, 1 - int(s.team))
	var t1 := Time.get_ticks_msec()
	await _wall(0.5)
	_ok(mb.left > 0.0, "an attack starts the count (%.1f)" % mb.left)
	var worst := 0
	var last := Time.get_ticks_msec()
	while mb.is_open and last - t1 < 12000:
		await get_tree().process_frame
		worst = maxi(worst, Time.get_ticks_msec() - last)
		last = Time.get_ticks_msec()
	# This machine's slow frames are not the game's: two are allowed on top.
	var took := (mb.closed_ms - t1) / 1000.0
	_ok(not mb.is_open and took < 6.0 + worst / 500.0, "back in the seat by itself after %.1f s (longest frame %d ms)" % [took, worst])
	_ok(not c.designing and arena.crew[1].seat == "helm" and not arena.crew[1].get("designing", true), "same seat, no longer designing")
	_ok(c.ship_bar.gone_word({"peer": 1, "you": true, "bot": false, "foe": false}) == "", "your chip no longer says designing")
	_ok(not get_viewport().disable_3d or c._split._main_off, "the match picture is back")
	await _snap("4-back")
	_ok(mb.refusal() != "", "refused in the fight: %s" % mb.refusal())
	await _key(KEY_Y)
	await _snap("5-refused")
	await _key(KEY_Y)
	# 4. Open again: the same draft; keep designing through an attack.
	s.set_meta("foe_hit_t", -100.0)
	_ok(mb.open() == "", "opens again when calm")
	await _wall(1.0)
	_ok(DesignLib.to_code(b._design()) == code, "the draft is as it was")
	ShipSystems.mark_foe_hit(s, 1 - int(s.team))
	await _wall(0.5)
	# The count itself on the still, however slow this machine draws.
	mb.dev_hold = true
	mb.left = 4.6
	await _snap("3-attack")
	mb.dev_hold = false
	await _strip_click(1)
	await _wall(6.5)
	_ok(mb.is_open, "Keep designing keeps it open")
	await _snap("6-kept")
	s.set_meta("foe_hit_t", -100.0)
	await _wall(9.0)
	var base: Node = mb._home()
	if base:
		ShipSystems.mark_foe_hit(base, 1 - int(s.team))
		await _wall(1.0)
		_ok(mb.status().text.begins_with("YOUR BASE") and mb.left < 0.0, "base attacked: said, no count")
		await _snap("7-base")
		base.set_meta("foe_hit_t", -100.0)
	arena.controller._show_notice("CORE: Blue carries your Core toward the Outpost")
	await _snap("8-news")
	await _key(KEY_F1)
	await _wall(0.5)
	await _snap("9-learn")
	await _key(KEY_ESCAPE)
	_ok(mb.is_open, "Esc closes the sheet only")
	await _key(KEY_F10)
	_ok(not mb.is_open, "F10 goes back")
	_ok(str(Net.settings) == rules_was, "the match's settings are untouched")
	# One word for the whole count, and shots meant for you are an attack.
	s.set_meta("foe_hit_t", -100.0)
	s.set_meta("last_fire", -100.0)
	mb.open()
	var foe: Node = arena.ships[arena.spawn_design(8, "Ranger", s.global_position + Vector3(0, 0, 900), 0.0, 0, {}, int(s.system))]
	foe.set_meta("last_fire", Defs.game_time())
	foe.target_id = 0
	mb.left = -1.0
	mb._keep = false
	mb._watch(0.0)
	var w1 := str(mb.status().text)
	foe.target_id = s.ship_id
	mb._watch(0.0)
	var w2 := str(mb.status().text)
	mb.left = -1.0
	mb._watch(0.0)
	var w3 := str(mb.status().text)
	_ok("IS IN A FIGHT: back" in w1 and w2 == w1, "the word stays for the whole count (%s / %s)" % [w1, w2])
	_ok("IS UNDER ATTACK: back" in w3, "a foe shooting at you is an attack before it hits (%s)" % w3)
	mb.close()
	arena.ships.erase(foe.ship_id)
	foe.queue_free()
	await _prints()
	# 5. Dead while designing.
	mb.open()
	await _wall(0.5)
	arena.crew[1]["dead"] = 14.0
	arena.crew[1]["cause"] = "Laser S from Dart"
	await _frames(3)
	print("[mb] dead line: ", mb.status().text)
	_ok(str(mb.status().text).begins_with("YOU") and mb.left < 0.0, "dead: said, no count")
	await _snap("10-dead")
	arena.crew[1]["dead"] = 0.0
	arena.crew[1].erase("cause")
	mb.close()
	_done()


## PRINT: what you own of what it costs, what does not get printed, and the
## strip from the order to READY (hand play 2026-12-23).
func _prints() -> void:
	var s := mb.ship()
	s.set_meta("foe_hit_t", -100.0)
	_ok(mb.open() == "", "opens to print")
	var b = mb.builder
	b._load("Dart")
	b._layer_ui.visible = true
	await _wall(1.5)
	_ok("Ferrite" in b._price.text and "! " not in b._price.text and "NOT ATTACHED" not in b._price.text and b._test_btn.text.strip_edges() == "PRINT  (T)", "the price, nothing short: %s" % b._price.text)
	b._load("Lighthouse")
	b._show_price()
	_ok("! " in b._price.text and " of " in b._price.text, "a ship too dear: how much there is: %s" % b._price.text)
	await _snap("11-short")
	# The dearest words of the line: names to come and loose parts at once.
	b._load("Vanguard")
	for i in 12:
		b.cells[Vector3i(19, 0, i)] = ["hull", "", "", 0, false]
	b._rebuild_owner()
	b._rebuild()
	b._show_price()
	await _frames(3)
	_ok(get_viewport().get_visible_rect().encloses(b._test_btn.get_global_rect()) and "FLIES NOW" in b._price.text and "NOT ATTACHED" in b._price.text, "PRINT stays on the screen with loose parts: %s %s" % [b._test_btn.get_global_rect(), b._price.text])
	b._load("Dart")
	b.cells[Vector3i(20, 0, 0)] = ["hull", "", "", 0, false]
	b._rebuild_owner()
	b._rebuild()
	b._show_price()
	_ok("NOT ATTACHED: not printed" in b._price.text, "a loose part is told before you pay: %s" % b._price.text)
	await _snap("12-loose")
	b._load("Dart")
	b._show_price()
	b._print(true)
	await _wall(2.5)
	print("[mb] order: ", mb.print_line(), " | ", b._test_btn.text)
	_ok("Dart: ready in " in mb.print_line() or "waits for" in mb.print_line(), "the strip follows the print")
	_ok("ANOTHER" in b._test_btn.text, "a second one is called another")
	await _snap("13-ordered")
	# Without a material the yard says which one.
	var jobs: Array = arena.economy.prints.filter(func(j): return j.peer == 1 and not j.free)
	_ok(jobs.size() == 1, "one order in the yard")
	if jobs.size() == 1:
		var real: Array = jobs[0].costs.duplicate(true)
		jobs[0].costs[mini(jobs[0].next, real.size() - 1)] = {"ferrite": 1.0e6}
		jobs[0].work = 1.0e9
		arena.economy._step_prints(0.0)
		_ok(str(jobs[0].get("short", "")) == "ferrite", "a print out of ferrite names it")
		jobs[0].costs = real
		jobs[0].started = true
		await _wall(2.0)
		jobs[0].next = jobs[0].order.size()
		await _wall(3.0)
		_ok("Dart READY: F10" in mb.print_line(), "and says when it is ready: %s" % mb.print_line())
		await _snap("14-ready")
	mb.close()


## A Ranger at the dock with somebody at its helm: its medbay becomes a scanner room.
## `big`: only a bigger class and a drawing without a cockpit.
func _refits(which: String) -> void:
	dir = dir.trim_prefix(which + ":") if which != "" else dir
	var e = arena.economy
	var team: int = arena.crew[1].team
	var base: Node = e.yard_of(team)
	var id: int = arena.spawn_design(team, "Ranger", base.global_position + Vector3(0, base.radius + 40.0, 0), 0.0, 0, {}, e.sys_of(base))
	arena.request_seat.rpc_id(1, id, "helm")
	e.set_materials(base, {"ferrite": 900.0, "volatiles": 200.0})
	await _wall(2.0)
	await _key(KEY_Y)
	await _wall(1.0)
	await _snap("r1-yard")
	var y := _yard()
	await _click(y.global_position + Vector2(y.W - 282 - y.MINE_W + 60, 24))
	await _wall(1.5)
	_ok(mb.is_open, "CHANGE MY SHIP opens the builder")
	var b = mb.builder
	if not mb.is_open:
		return
	b._layer_ui.visible = true
	var bar: RefitBar = b.refit_bar
	_ok(bar.visible and bar.q.same and bar.btn.disabled and b.design_name == "Ranger", "with the ship as it flies: %s, %s" % [b.design_name, bar.words.text])
	await _snap("r2-same")
	_ok(b._test_btn.get_meta("main") == false and not b.mirror, "PRINT is quiet, and no mirror on a ship that is not alike on both sides")
	if which == "big":
		await _refits_big(b, bar, id, base)
		return
	if which == "grow":
		await _refits_grow(b, bar, id, base)
		return
	if which == "seat":
		await _refits_seat(b, id, base)
		return
	if which == "move":
		await _refits_move(b, bar, id, base)
		return
	# The medbay makes room for a scanner.
	var bay = b.cells.keys().filter(func(c): return Defs.family(b.cells[c][0]) == "medbay")[0]
	b.cells[bay] = ["scanner", "", "", 0, false]
	b._rebuild_owner()
	b._rebuild()
	await _frames(15)
	print("[mb] ", bar.btn.text, " | ", bar.price.text, " | ", bar.words.text)
	_ok(not bar.btn.disabled and "Medbay" in bar.words.text and "Keeps 38, loses 1 of 39 parts." in bar.words.text and " s" in bar.price.text, "price, time, what goes and what stays")
	_ok(get_viewport().get_visible_rect().encloses(bar.get_global_rect()) and not bar.get_global_rect().intersects(b._side.get_global_rect()) and not bar.get_global_rect().intersects(b._ed.get_global_rect()), "it covers nothing: %s" % bar.get_global_rect())
	await _snap("r3-change")
	var ship: Node = arena.ships[id]
	await _click(bar.btn.get_global_rect().get_center())
	await _frames(15)
	await _snap("r4-ordered")
	_ok(e.prints.any(func(j): return int(j.get("refit", 0)) == id) or arena.ships[id] != ship, "the yard has it: %s" % b._status.text)
	_ok(bar.btn.disabled, "and is asked once: %s" % bar.words.text)
	for k in 90:
		if bar.q.same and not RefitBar.in_queue(arena, id):
			break
		await _wall(0.5)
	var now: Node = arena.ships[id]
	_ok(now.types.has("scanner") and now.count_alive("scanner") == 1 and not Array(now.types).any(func(t): return Defs.family(t) == "medbay"), "the ship has its scanner and no medbay")
	_ok(arena.crew[1].ship == id and arena.crew[1].seat == "helm", "you still sit in it")
	await _wall(1.0)
	_ok(bar.q.same, "the drawing is the ship: %s | %s" % [bar.words.text, mb.print_line()])
	_ok(str(now.design.name) == "Ranger" and b.design_name == "Ranger mk2", "it keeps its name, the drawing is %s" % b.design_name)
	_ok(b._status.text != b.ORDERED, "nothing old stands under the grid: '%s'" % b._status.text)
	_ok("is changed" in mb.print_line(), "and the line at the top says so: %s" % mb.print_line())
	await _snap("r5-done")
	mb.close()


## Cold run at the dock, 29 Dec: a part dragged while the draft saves, a gun
## moved, and a change that takes the cockpit from under the pilot.
func _refits_move(b, bar: RefitBar, id: int, base: Node) -> void:
	var e = arena.economy
	e.set_materials(base, {"ferrite": 900.0, "volatiles": 300.0})
	var ship: Node = arena.ships[id]
	var gun: int = Array(ship.types).find("laser_lite") if Array(ship.types).has("laser_lite") else Array(ship.seat_of).find("helm", 1)
	for i in ship.types.size():
		if Defs.family(ship.types[i]) == "laser":
			gun = i
	var from: Vector3i = ship.cells[gun]
	b._empty_hand()
	b.part_move.press(from, Vector2.ZERO)
	mb._save_t = 11.0
	await _frames(3)
	_ok(b.part_move.held(), "the draft waits while the mouse is down on a part")
	b.part_move.drag(Vector2(500, 0))
	mb._save_t = 11.0
	await _frames(3)
	_ok(b.part_move.on(), "and while it hangs on the mouse")
	b.part_move.back()
	await _frames(3)
	_ok(not b.part_move.held() and mb._save_t < 11.0, "then it saves")
	# The same gun two rows further back beside the ship.
	var kind: String = ship.types[gun]
	var entry: Array = b.cells[from]
	b.cells.erase(from)
	b._rebuild_owner()
	var sz := DesignLib.footprint(kind, entry[3])
	var to := from
	for z in range(-6, 8):
		for x in range(-6, 7):
			var p := Vector3i(x, 0, z)
			if to == from and p != from and b._fits(p, sz) and b._exhaust_conflict(p, kind, entry[2], entry[3]) == "" and (absi(x - from.x) + absi(z - from.z)) > 2 \
						and range(sz.x).any(func(k): return b._owner.has(p + Vector3i(k, 0, sz.z)) or b._owner.has(p - Vector3i(-k, 0, 1))):
				to = p
	b.cells[to] = entry
	b._rebuild_owner()
	b._rebuild()
	await _frames(15)
	print("[mb] ", bar.btn.text, " | ", bar.price.text, " | ", bar.words.text)
	_ok("moves 1 of 39 parts" in bar.words.text and "Moved: " in bar.words.text and "yard's time only" in bar.words.text and not "Goes: Laser" in bar.words.text, "a moved gun is said to be moved")
	await _snap("r10-moved")
	var ship_cells: Array = Array(ship.cells).duplicate()
	var cost: Dictionary = bar.q.cost
	ship.set_module_hp(gun, ship.max_hp[gun] * 0.3)   # as late as can be: the dock mends
	b.fit_to_ship(true, "now")
	await _frames(10)
	_ok(e.prints.any(func(j): return int(j.get("refit", 0)) == id) or arena.ships[id] != ship, "ordered: %s" % b._status.text)
	var least := 1.0   # the dock mends it from then on, so the first look counts
	for k in 900:
		await get_tree().process_frame
		var n: Node = arena.ships[id]
		if n == ship:
			continue
		for i in n.types.size():
			if n.types[i] == kind and n.hp[i] > 0.0 and ship_cells.find(n.cells[i]) < 0:
				least = minf(least, n.hp[i] / n.max_hp[i])
		if not RefitBar.in_queue(arena, id):
			break
	var now: Node = arena.ships[id]
	_ok(least < 0.9, "it stands elsewhere with its damage (%.2f)" % least)
	_ok(cost.is_empty() or cost.values().all(func(v): return v < 0.5), "and costs nothing: %s" % cost)
	# Another ship altogether: no cockpit for some seconds.
	ship = now
	b._load("Dart")
	await _frames(15)
	print("[mb] ", bar.btn.text, " | ", bar.price.text, " | ", bar.words.text)
	_ok("You stand up until" in bar.words.text, "the seat is told before the press")
	_ok(get_viewport().get_visible_rect().encloses(bar.get_global_rect()) and not bar.get_global_rect().intersects(b._ed.get_global_rect()), "it covers nothing: %s" % bar.get_global_rect())
	await _snap("r11-other")
	b.fit_to_ship(true, "now")
	var stood := false
	var kept := true
	var alarm := false
	for k in 400:
		await get_tree().process_frame
		now = arena.ships[id]
		if now != ship and arena.crew[1].seat == "":
			if not stood:
				await _frames(4)
				await _snap("r12-stands")
			stood = true
			kept = kept and (bar.visible or not RefitBar.in_queue(arena, id))
			now._check_destroyed(arena)
			alarm = alarm or preload("res://scripts/clarity/near_end.gd").look(now).get("kind", "") == "whole"
			alarm = alarm or mb._news.any(func(t): return "BROKEN" in t or "LOST" in t)
		if now != ship and not RefitBar.in_queue(arena, id) and k > 30:
			break
		if k % 10 == 0:
			await _wall(0.2)
	_ok(now != ship and now.alive and stood and kept and not alarm, "no cockpit: stood %s, the bar stayed %s, alarm %s, alive %s" % [stood, kept, alarm, now.alive])
	_ok(arena.crew[1].ship == id and arena.crew[1].seat == "helm", "and the seat is theirs again")
	_ok(str(now.design.name) == "Dart", "it took the whole Dart from the list and is called %s" % now.design.name)
	await _snap("r13-back")
	mb.close()


func _refits_big(b, bar: RefitBar, id: int, base: Node) -> void:
	var e = arena.economy
	# Into a bigger class, with little in the store.
	e.set_materials(base, {"ferrite": 90.0, "volatiles": 20.0})
	b._load("Vanguard")
	await _frames(15)
	print("[mb] ", bar.btn.text, " | ", bar.price.text, " | ", bar.words.text)
	_ok("becomes a FRIGATE, crew needed " in bar.btn.text and "! 90 of " in bar.price.text, "a bigger class is said on the button")
	_ok(get_viewport().get_visible_rect().encloses(bar.get_global_rect()) and bar.get_global_rect().encloses(bar.btn.get_global_rect()), "and fits: %s" % bar.get_global_rect())
	await _snap("r6-bigger")
	_ok(b._test_btn.get_global_rect().end.x <= get_viewport().get_visible_rect().end.x, "PRINT stays on the page: %s" % b._price.text)
	# No thruster and no laser of its own to move: the medbay makes room for a scanner.
	b._load("Ranger")
	for c in b.cells.keys():
		if Defs.family(b.cells[c][0]) == "medbay":
			b.cells[c] = ["scanner", "", "", 0, false]
	b._rebuild_owner()
	b._rebuild()
	e.set_materials(base, {"ferrite": 5.0, "volatiles": 0.0})
	await _frames(15)
	b.fit_to_ship(true, "now")
	await _frames(15)
	_ok("waits for " in mb.print_line() and arena.ships[id].types.size() < 45, "without the goods the ship stays as it is: %s" % mb.print_line())
	await _snap("r8-waits")
	_ok(bar.state == "waits" and "Nothing has been taken off" in bar.words.text and "CALL IT OFF" in bar.btn.text, "and says so beside CALL IT OFF: %s" % bar.words.text)
	_ok("set aside 5 Ferrite" in bar.words.text, "what the store gave is said")
	mb.close()
	await _key(KEY_Y)
	await _frames(10)
	await _snap("r9-yard-waits")
	await _key(KEY_Y)
	mb.open()
	await _frames(15)
	await _click(bar.btn.get_global_rect().get_center())
	await _frames(15)
	_ok(bar.state == "" and e.prints.is_empty(), "called off: %s, the store has %s" % [b._status.text, e.team_refined(arena.crew[1].team)])
	# Opened to design a ship: PRINT is the button, and FIT IT asks before it scraps mine.
	mb.close()
	mb.open("Mosquito")
	await _frames(15)
	_ok(b.design_name == "Mosquito" and bar.visible and bar.btn.get_meta("main") == false and b._test_btn.get_meta("main") == true, "after EDIT THIS DESIGN PRINT is the button, FIT IT is quiet")
	await _snap("r6b-edit")
	await _click(bar.btn.get_global_rect().get_center())
	await _frames(5)
	_ok(b._fly_dlg != null and b._fly_dlg.visible and e.prints.is_empty(), "and asks once more: loses %d of %d" % [bar.q.gone.size(), bar.q.of])
	await _snap("r6c-asks")
	b._fly_dlg.answered.emit("stay")
	b._fly_dlg.visible = false
	await _frames(5)
	_ok(e.prints.is_empty(), "Stay orders nothing")
	b._new()
	await _frames(15)
	_ok(not bar.visible and b._test_btn.get_meta("main") == true, "after New the docked ship is left alone, PRINT is the button")
	# Without a cockpit it asks once more.
	b._load("Dart")
	for c in b.cells.keys():
		if Defs.family(b.cells[c][0]) == "helm":
			b.cells[c][0] = "hull"
	b._rebuild_owner()
	b._rebuild()
	await _frames(15)
	b.fit_to_ship()
	await _frames(5)
	_ok(b._fly_dlg != null and b._fly_dlg.visible and not e.prints.any(func(j): return int(j.get("refit", 0)) == id), "a STOP asks once more")
	await _snap("r7-stop")
	mb.close()


## The cockpit stays, the store runs dry: what the pilot sees in the yard.
func _refits_seat(b, id: int, base: Node) -> void:
	var e = arena.economy
	e.set_materials(base, {"ferrite": 150.0, "volatiles": 10.0})
	var plate: Array = b.cells.values().filter(func(q): return q[0] == "armor")[0]
	for x in range(-9, 9):   # plates along one side, far more than the store pays for
		for z in range(-8, 8):
			var p := Vector3i(x, 0, z)
			if b._fits(p, Vector3i.ONE) and b._owner.has(p + Vector3i(0, 0, 1)) and b._exhaust_conflict(p, "armor", "", 0) == "":
				b.cells[p] = plate.duplicate()
	b._rebuild_owner()
	b._rebuild()
	await _frames(15)
	print("[mb] quoted: ", refit_price(b))
	b.fit_to_ship(true, "now")
	await _wall(6.0)
	for j in e.prints:
		print("[mb] the yard's clock: %.1f of %.1f s, %d of %d parts" % [j.left, j.total, j.next, j.order.size()])
	var s: Node = arena.ships[id]
	_ok(RefitYard.in_yard(s) and s.display_name() == "Ranger, in the yard", "START NOW: the yard is at it, %s" % s.display_name())
	mb.close()
	await _wall(3.0)
	await _snap("r7-seat")
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.physical_keycode = KEY_SHIFT
	shift.pressed = true
	Input.parse_input_event(shift)
	await _wall(0.6)
	await _snap("r7-shift")
	shift = shift.duplicate()
	shift.pressed = false
	Input.parse_input_event(shift)
	await _wall(3.0)
	await _snap("r7-seat2")


func refit_price(b) -> String:
	return b.refit_bar.price.text


## A Ranger grown into a Vanguard with a store that is short (cold run, 29 Dec).
func _refits_grow(b, bar: RefitBar, id: int, base: Node) -> void:
	var e = arena.economy
	e.set_materials(base, {"ferrite": 90.0, "volatiles": 20.0})
	# The store lacks something: asked, and WAIT FOR ALL leaves the ship whole.
	b._load("Vanguard")
	await _frames(15)
	b.fit_to_ship()
	await _frames(5)
	_ok(b._fly_dlg.visible and "The store lacks " in b._fly_dlg._title.text and e.prints.is_empty(), "a short store is asked about: %s" % b._fly_dlg._title.text)
	await _snap("r6d-lacks")
	await _click(b._fly_dlg.buttons["all"].get_global_rect().get_center())
	await _frames(10)
	e.set_materials(base, {"ferrite": 1500.0, "volatiles": 380.0})
	await _wall(3.0)
	_ok(e.prints.size() == 1 and e.prints[0].all and not e.prints[0].swapped and arena.ships[id].types.size() == 39, "WAIT FOR ALL: with most of it there the ship is still whole: %s" % bar.words.text)
	e.set_materials(base, {"ferrite": 200.0, "volatiles": 60.0})
	await _wall(3.0)
	var grows: Node = arena.ships[id]
	_ok(e.prints[0].swapped and grows.display_name() == "Vanguard, in the yard", "then it begins, and is called %s" % grows.display_name())
	await _snap("r6e-works")
	# By hand: a touch is no built room, a whole one the yard need not do.
	var j: Dictionary = e.prints[0]
	var news: String = mb.trouble(grows)
	_ok(news == "", "the yard's own work is no damage: '%s'" % news)
	while j.next < j.order.size() and j.order[j.next] < 0:   # doors come among the rooms
		await _frames(1)
	var at: int = j.next + 1
	while j.order[at] < 0:
		at += 1
	grows.heal_module(j.order[at], 5.0, 0)
	await _frames(3)
	_ok(j.next <= at and grows.hp[j.order[at]] > 0.0, "one touch is not a built room (%d of %d)" % [j.next, at])
	var left: float = j.left
	var n: int = j.next
	var gives: float = j.works[n] / maxf(j.value, 0.01) * j.total
	while grows.hp[j.order[n]] < grows.max_hp[j.order[n]]:
		grows.heal_module(j.order[n], 200.0, 0)
	await _frames(3)
	_ok(j.next > n and j.left <= left - gives * 0.4, "a room built by hand: %.1f s left, before %.1f, the room is %.1f" % [j.left, left, gives])
	mb.close()
	await _frames(20)
	var row: Array = CrewLine.state(arena, grows)
	_ok(row[0] == "dock" and row[1] == CrewLine.YARD, "the ship's bar: %s" % [row])
	await _snap("r6f-outside")
	for k in 3:
		await _wall(4.0)
		await _snap("r6g-later%d" % k)


func _map() -> int:
	for n in get_tree().root.find_children("*", "Control", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("galaxy_hud.gd"):
			return n.map_mode
	return -1


func _done() -> void:
	print("MATCH BUILDER %s %s" % ["PASS" if fails.is_empty() else "FAIL", fails])
	get_tree().quit(0 if fails.is_empty() else 1)
