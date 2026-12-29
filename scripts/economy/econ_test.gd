extends Node
## Headless economy tests (CI). Run with tools/econ_test.sh.
##   --econ-test   mine -> haul -> unload -> refine -> print -> ghost parts ->
##                 ammo -> lose a ship -> salvage the wreck. Exits 0 on pass.
##   --greed-test  a farming-only team of four upgrades its farmers, then saves
##                 for a Behemoth (Lighthouse). Prints the minute it can pay and
##                 the minute it launches (the bible expects ~22 and ~30).
## Both run in simulated time (--fixed-fps), so 30 minutes take seconds.

var econ: Node
var arena: Node
var mode := ""
var _phase := 0
var _t0 := 0.0
var _fails: Array = []
var _notes: Array = []
var _ids: Dictionary = {}
var _greed := {"small": -1.0, "afford": -1.0, "order": -1.0, "launch": -1.0, "prospectors": [], "next": 0.0}
const LIMIT_TEST := 900.0
const LIMIT_GREED := 3600.0
const FARMERS := 4
const BIBLE_BEHEMOTH := 10000.0
## The smallest ship worth the name (G: size and system power, not a fixed ship).
const SMALL_BEHEMOTH := 6000.0


func _ready() -> void:
	name = "EconTest"
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	print("[econ] test %s started" % mode)


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server() or econ == null:
		return
	# Ships the test orders have no player: let the bots fly them.
	for id in econ.parked.keys():
		if arena.ships.has(id) and arena.ships[id].team == 0 and _phase < 10:
			econ.parked.erase(id)
	_mining_shots()
	if mode == "trade":
		_trade_test()
	elif mode == "econ":
		_econ_test()
	else:
		_greed_test()


## --mining-shot=PATH (with a window, not --headless): screenshots of the
## Gleaner cutting a rock and its collector pulling the loose chunks in.
var _shots_done := 0
func _mining_shots() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mining-shot="):
			path = a.trim_prefix("--mining-shot=")
	if path == "" or _shots_done >= 4 or not _ids.has("farmer") or not arena.ships.has(_ids.farmer):
		return
	# Shoot only while the farmer's laser is cutting a rock, 12 s apart.
	var cut = null
	for bm in econ.beams:
		if bm[0] == _ids.farmer and bm.size() > 4 and bm[2] == "rock":
			cut = bm[4]
	if cut == null or econ.time < _ids.get("next_shot", 0.0):
		return
	_ids.next_shot = econ.time + 20.0
	_shots_done += 1
	var f = arena.ships[_ids.farmer]
	var look: Vector3 = cut
	# Close on the cut, the ship behind it, off to one side.
	var mid: Vector3 = look.lerp(f.global_position, 0.3)
	var dist: float = 45.0 if _shots_done % 2 == 1 else 75.0
	# Borrow the player camera (the controller moves it every frame).
	var ctl = arena.controller
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	if ctl:
		ctl.set_process(false)
		ctl.set_physics_process(false)
	print("[econ] shot camera %s" % cam.get_path())
	var back: Vector3 = (f.global_position - look).normalized()
	var side: Vector3 = back.cross(Vector3.UP).normalized()
	cam.global_position = mid + (back * 0.25 + side + Vector3.UP * 0.45).normalized() * dist
	cam.look_at(mid)
	var file := "%s_%d.png" % [path, _shots_done]
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(file)
	var rk: int = f.get_meta("farm_rock", -1)
	var mdl: Dictionary = econ.asteroids.model(rk) if rk >= 0 else {}
	print("[econ] mining shot %s (cut %.0f m from the ship; rock %d r %.0f chunks %d/%d ore left %d; %d pickups adrift; view %s)" % [file, look.distance_to(f.global_position), rk, arena.rocks[rk][1] if rk >= 0 else 0.0, mdl.get("left", 0), mdl.get("pts", []).size(), mdl.get("ore_left", 0), econ.drift.items.size(), str(econ.asteroids._views.has(rk))])
	if ctl:
		ctl.set_process(true)
		ctl.set_physics_process(true)


## Mining lasers at a control room (HandCut): only while a person holds the
## button, only the piece they look at; the pilot's laser leaves that one alone.
func _hand_cut_test() -> void:
	var rk := -1
	for k in econ.rock_info.size():
		if econ.asteroids.minable(k) and float(econ.rock_info[k].amount) > 50.0 and econ.asteroids.model(k).ore_left > 3:
			rk = k
			break
	var d := DesignLib.normalize({"name": "HandCut", "layers": {0: ["h h h h ", "h h h h ", "h h h h ", "h h h h ", "h h h h ", "h h h h ", "h h h h ", "h h h h ", "h H h h ", "T R + T ", "+ + + + "]}})
	d.cells.append(["control_l", 0, 1, 0, "control", "", 0])
	d.cells.append(["mining", -2, 1, -5, "", "", 0])
	d.cells.append(["mining", 1, 1, -5, "", "", 0])
	var home: Vector3 = arena.rocks[rk][0] + Vector3(0, 0, float(arena.rocks[rk][1]) + 45.0)
	var s = arena.ships[arena.spawn_design(0, "HandCut", home, 0.0, 0, d, econ.rock_sys(rk))]
	s.set_meta("farm_rock", rk)
	arena.crew[991] = {"team": 0, "ship": s.ship_id, "seat": "control", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	s.manned_seats = PackedStringArray(["control"])
	var mine: Array = HandCut.lasers(s)
	var beams := func() -> Array: return econ.beams.filter(func(b): return b[0] == s.ship_id)
	_check(mine.size() == 2 and mine.all(func(i): return s.is_online(i)), "a control room has its two mining lasers (%s)" % [mine])
	s.inputs["control"] = {"aim": Vector3.FORWARD, "volley": 0}
	econ._step_mining(0.05)
	_check(beams.call().is_empty(), "nobody holds the button: they rest")
	_check(mine.all(func(i): return ControlLinks.mining_manned(s, i, arena)), "they count as manned")
	var m: Dictionary = econ.asteroids.model(rk)
	var eye: Vector3 = home + Vector3(0, 8, 0)
	var look: Vector3 = (econ.asteroids.world_of(rk, econ.asteroids.pick_chunk(rk, home)) - eye).normalized()
	var at: Array = HandCut.under(arena, s, eye, look)
	_check(at.size() == 2 and at[0] == rk and HandCut.under(arena, s, eye, -look).is_empty(), "the piece under the crosshair, none beside the rock (%s)" % [at])
	if at.size() == 2:
		_check(m.left < m.pts.size() or m.ore[at[1]] == 1, "a rock nobody has cut starts at a bright piece")
		s.inputs["control"]["cut"] = at
		var was: float = m.hp[at[1]]
		econ._step_mining(0.05)
		_check(beams.call().size() == 2 and m.hp[at[1]] < was and beams.call().all(func(b): return b[4] == econ.asteroids.world_of(rk, at[1])), "held: both cut that very piece")
		_check(absf(was - m.hp[at[1]] - 2.0 * 1.5 * EconDefs.CUT_RATE * econ.gather_mult() * 0.05) < 0.001, "each half again as fast as a pilot's (%.2f)" % (was - m.hp[at[1]]))
		_check(econ.asteroids.pick_chunk(rk, home, at[1]) != at[1], "the pilot's laser takes another piece")
		m.hp[at[1]] = 0.001
		econ._step_mining(0.05)
		econ._step_mining(0.05)
		_check(m.alive[at[1]] == 0 and beams.call().is_empty(), "the piece is gone: no beam until the next one is looked at")
		s.inputs["control"]["cut"] = [rk, 99999]
		econ._step_mining(0.05)
		_check(beams.call().is_empty(), "a piece that does not exist is refused")
	var w: int = econ._next_wreck if "_next_wreck" in econ else 987654
	econ.wrecks[w] = {"pos": home + Vector3(60, 0, 0), "radius": 8.0, "pool": {"ferrite": 200.0}, "team": 1, "born": econ.time, "sys": econ.rock_sys(rk)}
	var line: Array = HandCut.under(arena, s, eye, (econ.wrecks[w].pos - eye).normalized())
	s.inputs["control"]["cut"] = line
	econ._step_mining(0.05)
	_check(line == ["wreck", w] and beams.call().size() == 2 and econ.wrecks[w].pool.ferrite < 200.0, "a wreck under the crosshair is cut the same way (%s)" % [line])
	econ.wrecks.erase(w)
	arena.crew.erase(991)
	s.alive = false
	arena.ships.erase(s.ship_id)
	s.queue_free()
	_pilot_cut_test(rk, home)


## The pilot's own lasers (specs/mining-alone-plan.md): they cut by themselves as
## ever, half again as fast while the pilot holds the button on a bright piece.
func _pilot_cut_test(rk: int, home: Vector3) -> void:
	var p = arena.ships[arena.spawn_design(0, "Prospector", home, 0.0, 0, DesignLib.get_design("Prospector"), econ.rock_sys(rk))]
	p.set_meta("farm_rock", rk)
	arena.crew[992] = {"team": 0, "ship": p.ship_id, "seat": "helm", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	p.manned_seats = PackedStringArray(["helm"])
	var m: Dictionary = econ.asteroids.model(rk)
	var mine: Array = HandCut.lasers(p, "helm")
	_check(mine.size() == 2 and HandCut.lasers(p).is_empty(), "both lasers of a Prospector are the pilot's (%s)" % [mine])
	var open: Array = range(m.pts.size()).filter(func(j): return econ.asteroids.open(rk, j) and mine.all(func(i): return (p.global_transform * p.cell_pos(i)).distance_to(econ.asteroids.world_of(rk, j)) < EconDefs.MINING_RANGE))
	var step := func(cut: Array) -> float:   # what one step takes off the rock
		p.inputs["helm"] = {"cut": cut} if not cut.is_empty() else {}
		for j in m.hp.size():
			m.hp[j] = 1000.0
		econ._step_mining(0.05)
		var off := 0.0
		for j in m.hp.size():
			off += 1000.0 - m.hp[j]
		return off
	var hp: PackedFloat32Array = m.hp.duplicate()
	var alone: float = step.call([])
	var bright: Array = open.filter(func(j): return m.ore[j] == 1)
	var grey: Array = open.filter(func(j): return m.ore[j] == 0)
	_check(alone > 0.0, "nobody holds the button: the pilot's lasers cut by themselves")
	if not bright.is_empty():
		_check(absf(step.call([rk, bright[0]]) / alone - HandCut.STRENGTH) < 0.01 and m.hp[bright[0]] < 1000.0, "held on a bright piece: half again as fast, that very piece")
	if not grey.is_empty():
		_check(absf(step.call([rk, grey[0]]) - alone) < 0.01, "on a grey one no faster and no slower")
	_check(absf(step.call([rk, 99999]) - alone) < 0.01, "a piece that does not exist changes nothing")
	arena.crew.erase(992)
	if not bright.is_empty():
		_check(absf(step.call([rk, bright[0]]) - alone) < 0.01 or step.call([rk, bright[0]]) == 0.0, "no person at the helm: never faster")
	m.hp = hp
	p.alive = false
	arena.ships.erase(p.ship_id)
	p.queue_free()
	var ns := func(have: Dictionary, brought: Dictionary) -> Array: return NextShip.count({"ferrite": 715.0, "volatiles": 188.0}, have, brought, {"ferrite": 90.0, "volatiles": 30.0})
	_check(NextShip.ship() == "Ranger" and ns.call({"ferrite": 300.0, "volatiles": 200.0}, {"ferrite": 130.0}) == [2, "ferrite"] \
		and ns.call({"ferrite": 715.0, "volatiles": 190.0}, {"ferrite": 130.0}) == [] and ns.call({"ferrite": 700.0, "volatiles": 20.0}, {"ferrite": 130.0}) == [0, "volatiles"] \
		and ns.call({"ferrite": 0.0, "volatiles": 200.0}, {"ferrite": 10.0}) == [0, "ferrite"], "the store is about 2 loads short of a Ranger; no number when the short kind never came or it is over 5")
	_check(Economy.unloaded_words({"ferrite": 160.0}, true) == "UNLOADED · 160 Ferrite · would cost 240 Scrip to buy", "what a load would cost: '%s'" % Economy.unloaded_words({"ferrite": 160.0}, true))
	_check(Economy.unloaded_words({"ferrite": 1200.0, "volatiles": 30.0}, false) == "UNLOADED · 1,200 Ferrite and 30 Volatiles", "no price where nothing is sold: '%s'" % Economy.unloaded_words({"ferrite": 1200.0, "volatiles": 30.0}, false))


func _check(ok: bool, what: String) -> void:
	if ok:
		_notes.append("PASS " + what)
	else:
		_fails.append("FAIL " + what)
	print("[econ] %s %s" % ["PASS" if ok else "FAIL", what])


func _finish() -> void:
	print("[econ] stats team0 %s" % JSON.stringify(econ.stats[0]))
	print("[econ] %s: %d passed, %d failed" % ["OK" if _fails.is_empty() else "FAILED", _notes.size(), _fails.size()])
	get_tree().quit(0 if _fails.is_empty() else 1)


func _st(key: String) -> float:
	return econ.stats[0].get(key, 0.0)


func _rock_near(team: int) -> Vector3:
	var home: Vector3 = arena.TEAM_SPAWNS[team]
	var best := Vector3.ZERO
	var best_d := INF
	for k in econ.rock_info.size():
		if econ.rock_info[k].amount > 50.0:
			var d: float = arena.rocks[k][0].distance_to(home)
			if d < best_d:
				best_d = d
				best = arena.rocks[k][0]
	return best


## Passive Scrip, who counts as home, and the base's market (home_market.gd).
## Two full jumps are part of a ship's price (vision, 29 Dec): the store has
## enough; it is short and BUY THE REST buys them along; neither suffices, and
## the ship is printed all the same, with an empty tank that is said.
func _fuel_in_price(b: Node) -> void:
	var m = econ.merchants
	var h = econ.home
	var panel: GDScript = preload("res://scripts/economy/shipyard_panel.gd")
	var waiting: Array = econ.prints.duplicate()
	var purse: float = m.team_scrip(0)
	var sold: float = h.can_sell.get(0, 0.0)
	var parts := EconDefs.design_cost(DesignLib.flying(DesignLib.get_design("Ranger")))
	var bill: Dictionary = econ.quote(0, "Ranger")
	var got := []
	for case in [["enough", bill.fuel, 0.0], ["money", 0.0, 500.0], ["neither", 0.0, 0.0]]:
		econ.prints.clear()
		econ.set_materials(b, {"ferrite": parts.ferrite + 1.0, "volatiles": parts.volatiles + case[1]})
		m.scrip[0] = case[2]
		h.can_sell[0] = 600.0
		econ.order_print(0, "Ranger")
		var lacks: Dictionary = econ.print_lacks()[0]
		h.buy_rest(0, "Ranger")
		var words: Array = panel.tank_words(bill.cost, bill.fuel, econ.team_refined(0))
		var before: Array = arena.ships.keys()
		for k in 4000:
			if econ.prints.is_empty():
				break
			econ._step_prints(1.0)
		var made: Array = arena.ships.keys().filter(func(id): return not id in before)
		got.append([lacks.get("volatiles", 0.0), words[0], int(econ.jumps_left.get(made[0], 0)) if not made.is_empty() else -1])
		for id in made:
			var s = arena.ships[id]
			s.alive = false
			arena.ships.erase(id)
			s.queue_free()
	econ.prints = waiting
	m.scrip[0] = purse
	h.can_sell[0] = sold
	var full := "With fuel for 2 jumps: %d Volatiles" % int(bill.fuel)
	var ink := func(purse: float, market: float) -> String: return panel.tank_words(bill.cost, bill.fuel, {"volatiles": bill.cost.volatiles - bill.fuel}, purse, market)[1]
	var price: float = bill.fuel * HomeMarket.price("volatiles", true)
	var worth: float = bill.fuel * EconDefs.MATERIALS.volatiles.value
	_check(ink.call(price, worth) == "buy" and ink.call(price - 1.0, worth) == "wait" and ink.call(price, worth - 1.0) == "wait" and panel.tank_words(bill.cost, bill.fuel, bill.cost)[1] == "full",
		"the empty tank is amber only while purse and market can cover it")
	_check(bill.fuel == 2.0 * ceilf(MatchRules.with_jump_drive(DesignLib.flying(DesignLib.get_design("Ranger"))).cells.size() / 10.0) and got == [[0.0, full, 2], [bill.fuel, full, 2], [bill.fuel, "JUMP TANK EMPTY: %d Volatiles short" % int(bill.fuel), 0]], "fuel for two jumps is in a ship's price, and a short store never holds the order back %s" % [got])


## A docked Vanguard's medbay becomes a big hold (RefitYard): nothing goes
## before the new rooms can be paid, then the price, the time, the goods and the people.
func _refit_checks(b: Node) -> void:
	var waiting: Array = econ.prints.duplicate()
	econ.prints.clear()
	var crew_was: Dictionary = arena.crew.duplicate(true)
	var s: Node = arena.ships[arena.spawn_design(0, "Vanguard", b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
	var id: int = s.ship_id
	econ.clear_materials(s)
	var med: int = s.types.find("medbay")
	var at: Vector3i = s.cells[med]
	var hurt: int = s.types.size() - 1 if s.types.size() - 1 != med else s.types.size() - 2
	var hurt_at: Vector3i = s.cells[hurt]
	s.hp[hurt] = s.max_hp[hurt] * 0.5
	for p in [990, 991, 992]:
		arena.crew[p] = {"team": 0, "ship": id if p != 991 else 0, "seat": {990: "helm", 992: "gun1"}.get(p, ""), "walk": id if p == 991 else 0, "dead": 0.0}
	arena.avatar_pos[991] = [id, preload("res://scripts/interior/interior.gd").tile_center(at), 0.0]
	var d: Dictionary = s.design.duplicate(true)
	var none: String = RefitYard.order(econ, 990, id, d)
	d.cells = d.cells.filter(func(c): return Vector3i(c[1], c[2], c[3]) != at)
	d.cells.append(["storage_l", at.x, at.y, at.z, "", "", 0, false])   # its doors stay: a new one would be paid from the store, which is emptied below
	var x: Dictionary = RefitYard.quote(econ, s, d)
	econ.set_materials(b, {"ferrite": 5.0, "volatiles": 5.0})
	var gunner: String = RefitYard.order(econ, 992, id, d)
	var yes: String = RefitYard.order(econ, 990, id, d)
	var twice: String = RefitYard.order(econ, 990, id, d)
	econ._step_prints(1.0)
	var held: bool = arena.ships[id] == s and s.hp[med] > 0.0
	var says: String = econ.prints[0].wait
	_check(none.begins_with("This is the ship") and gunner.begins_with("Only the pilot") and yes == "" and twice.begins_with("The yard is changing"),
		"only the pilot changes the ship, once at a time, and only if something changes %s" % [[none, gunner, yes, twice]])
	_check(held and says.begins_with("waits for "), "the medbay stays until the store can pay what comes in its place (%s)" % says)
	_check(econ.team_refined(0).get("ferrite", 0.0) == 0.0 and econ.prints[0].aside.get("ferrite", 0.0) == 5.0, "what comes in is set aside for the change that waits %s" % [econ.prints[0].aside])
	var at_dock: Vector3 = s.global_position
	s.global_position += Vector3(0, 9000, 0)
	econ._step_prints(1.0)
	_check(econ.team_refined(0).get("ferrite", 0.0) == 5.0 and econ.prints[0].wait == "waits until the ship is docked" and s.hp[med] > 0.0, "a ship that undocks has its change wait, and the store has its goods back")
	s.global_position = at_dock
	econ._step_prints(1.0)
	var crew_me = arena.crew.get(1)
	arena.crew[1] = {"team": 0, "ship": 0, "seat": "", "walk": b.ship_id, "dead": 0.0}
	var off: Array = econ.print_lacks()
	econ.cancel_print(0)
	if crew_me == null:
		arena.crew.erase(1)
	else:
		arena.crew[1] = crew_me
	_check(econ.prints.is_empty() and econ.team_refined(0).get("ferrite", 0.0) == 5.0 and arena.ships[id] == s and s.hp[med] > 0.0, "a change that waits can be called off: all goods back, the ship as it was")
	_check(absf(float(off[0].get("ferrite", 0.0)) - (ceilf(x.cost.ferrite) - 5.0)) <= 1.0, "what it lacks leaves out what is set aside %s of %s" % [off[0], x.cost])
	RefitYard.order(econ, 990, id, d)
	econ._step_prints(1.0)
	_check(RefitYard.call_off(econ, 990, id) == "" and econ.prints.is_empty() and econ.team_refined(0).get("ferrite", 0.0) == 5.0, "so does the builder's CALL IT OFF")
	RefitYard.order(econ, 990, id, d)
	econ.set_materials(b, {"ferrite": 500.0, "volatiles": 300.0})
	var have: Dictionary = econ.team_refined(0).duplicate()
	var steps := 0
	var after := {}
	while not econ.prints.is_empty() and steps < 200:
		econ._step_prints(0.5)
		if steps == 0:
			var fresh: Node = arena.ships[id]
			_check(fresh != s and fresh.types.count("medbay") == 0 and range(fresh.types.size()).filter(func(i): return fresh.types[i] == "storage_l" and fresh.hp[i] <= 0.0).size() == 1, "the old room goes first, the new one stands there as a planned part")
			after = econ.team_refined(0).duplicate()
			_check(RefitYard.call_off(econ, 990, id).begins_with("Too late") and econ.print_lacks()[0].is_empty(), "a change that has begun is not called off, and lacks nothing")
			econ.set_materials(b, {})   # somebody spends all the rest: what replaces the old room is paid already
		steps += 1
	var now: Node = arena.ships[id]
	var spent := {}
	for m in have:
		if have[m] - after.get(m, 0.0) > 0.01:
			spent[m] = have[m] - after.get(m, 0.0)
	var built: Array = range(now.types.size()).filter(func(i): return now.types[i] == "storage_l" and now.hp[i] == now.max_hp[i])
	_check(built.size() == 1 and x.words == "Goes: Medbay. Nothing back for it." and EconDefs.value_of(spent) == x.value and absf(steps * 0.5 - x.time) <= 1.0,
		"the new rooms stand after %.1f s (%.1f) for exactly their price %s, %s" % [steps * 0.5, x.time, spent, x.words])
	var same: int = now.cell_owner[hurt_at]
	_check(is_equal_approx(now.hp[same], now.max_hp[same] * 0.5), "what stays keeps its damage")
	var room: GDScript = preload("res://scripts/interior/interior.gd")
	_check(arena.crew[990].seat == "helm" and arena.crew[992].seat == "gun1" and arena.crew[991].walk == id and room.can_stand(now, arena.avatar_pos[991][1]),
		"pilot and gunner stay seated, and whoever stood in the medbay stands on a floor")
	# A hold that goes: its goods go into the store, or it stays.
	econ.clear_materials(now)
	now.set_meta("take_along", {})
	var holds: Array = range(now.types.size()).filter(func(i): return Defs.family(now.types[i]) == "cargo")
	Storage.current.put(now, "ferrite", 200.0)
	var full: float = Storage.current.count(now, "ferrite")
	d = now.design.duplicate(true)
	var gone: Array = holds.map(func(i): return now.cells[i])
	d.cells = d.cells.filter(func(c): return not Vector3i(c[1], c[2], c[3]) in gone)
	econ.set_materials(b, {"ferrite": 1.0e6, "volatiles": 1.0e6})
	_check(RefitYard.order(econ, 990, id, d) == "", "a ship may lose its hold")
	var doors: float = RefitYard.quote(econ, now, d).cost.get("ferrite", 0.0)   # the walls stand elsewhere: a few new doors
	var before: float = econ.refined(b.ship_id, "ferrite") + full
	for k in 10:
		econ._step_prints(1.0)
	var out: float = econ.held_owed.get(0, {}).get("ferrite", 0.0)
	_check(full > 0.0 and out > 0.0 and arena.ships[id] != now and econ.prints.is_empty() and absf(econ.refined(b.ship_id, "ferrite") + out + doors - before) < 0.1,
		"a hold goes at once, and what the full store cannot take is owed (%.0f of %.0f, %s)" % [out, full, econ.prints.map(func(j): return j.wait)])
	econ.clear_materials(b)
	econ._step_prints(1.0)
	_check(absf(econ.refined(b.ship_id, "ferrite") - out) < 0.1 and econ.held_owed.is_empty(), "it comes in as soon as there is room (%.0f)" % econ.refined(b.ship_id, "ferrite"))
	now = arena.ships[id]
	_rounds_kept(b)
	_goods_stay(b)
	_paid_once(b)
	_by_hand(b)
	_sooner(b)
	_doors_of(b)
	_grown(b)
	_tank_waits(b)
	_moved(b)
	_mates_back(b)
	arena.crew = crew_was
	arena.avatar_pos.erase(991)
	arena.avatar_pos.erase(992)
	econ.prints = waiting
	now.alive = false
	arena.ships.erase(id)
	now.queue_free()


## A room's goods are paid once, whoever builds it: the yard, a person, or one after
## the other (vision, 29 Dec).
func _paid_once(b: Node) -> void:
	for all in [false, true]:
		for who in ["yard", "person", "a touch, then the yard", "in turn"]:
			var s: Node = arena.ships[arena.spawn_design(0, "Ranger", b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
			var id: int = s.ship_id
			econ.clear_materials(s)
			s.set_meta("take_along", {})
			arena.crew[990] = {"team": 0, "ship": id, "seat": "helm", "walk": 0, "dead": 0.0}
			econ.clear_materials(b)
			# What finds no room lies outside and comes in as room gets free: a small
			# store (paid storage switched off) must pay a big change all the same.
			var outside := {"ferrite": 2000.0, "volatiles": 600.0}
			var brought := {}
			for m in outside:
				outside[m] -= econ.store().put(b, m, outside[m])
			var d: Dictionary = DesignLib.get_design("Vanguard")
			var cost: Dictionary = RefitYard.quote(econ, s, d).cost
			var had: Dictionary = econ.team_refined(0).duplicate()
			var why: String = RefitYard.order(econ, 990, id, d, all)
			var hands := 0
			var steps := 0
			while not econ.prints.is_empty() and steps < 900:
				steps += 1
				for m in outside:
					var came: float = econ.store().put(b, m, outside[m]) if outside[m] > 0.0 else 0.0
					outside[m] -= came
					brought[m] = brought.get(m, 0.0) + came
				econ._step_prints(0.5)
				econ._clear_paid()
				var now: Node = arena.ships[id]
				if econ.prints.is_empty() or not econ.prints[0].swapped:
					continue
				for i in now.types.size():
					if now.hp[i] < now.max_hp[i] and (who == "person" or who == "in turn" and i % 2 == 0 or who.begins_with("a touch") and now.hp[i] <= 0.0):
						now.heal_module(i, 5.0 if who.begins_with("a touch") else 40.0, 0)
						hands += 1
				econ._clear_paid()
				econ._dock_repair(now, b, 0.5)
			var spent := {}
			var off := 0.0
			for m in cost:
				spent[m] = snappedf(had.get(m, 0.0) + brought.get(m, 0.0) - econ.team_refined(0).get(m, 0.0), 0.1)
				off = maxf(off, absf(spent[m] - cost[m]))
			var ship: Node = arena.ships[id]
			var left: Array = range(ship.types.size()).filter(func(i): return ship.hp[i] <= 0.0)
			_check(why == "" and econ.prints.is_empty() and left.is_empty() and off < 0.5 and had.get("ferrite", 0.0) + brought.get("ferrite", 0.0) > cost.ferrite and (hands > 0) == (who != "yard") and (steps > 200 or not who.begins_with("a touch")),
				"a change is paid once, built by %s%s: %s of %s, %.0f s %s" % [who, ", waited for all" if all else "", spent, cost, steps * 0.5, [why, left.size(), had, Array(ship.store).reduce(func(x, y): return x + y, 0.0)]])
			econ.prints.clear()
			ship.alive = false
			arena.ships.erase(id)
			ship.queue_free()


## One person building all of it, without the walk: how long against the yard; and in
## a fight a hand builds no faster than it mends (vision, 29 Dec).
func _by_hand(b: Node) -> void:
	for pair in [["Ranger", "Vanguard"], ["Dart", "Ranger"], ["Vanguard", "Citadel"]]:
		var s: Node = arena.ships[arena.spawn_design(0, pair[0], b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
		var id: int = s.ship_id
		econ.clear_materials(s)
		s.set_meta("take_along", {})
		arena.crew[990] = {"team": 0, "ship": id, "seat": "helm", "walk": 0, "dead": 0.0}
		var d: Dictionary = DesignLib.get_design(pair[1])
		var q: Dictionary = RefitYard.quote(econ, s, d)
		RefitYard.order(econ, 990, id, d)
		econ.prints[0].aside = q.cost   # paid already, whatever the store holds
		econ._step_prints(0.01)
		var now: Node = arena.ships[id]
		var secs := 0.0
		for i in now.types.size():
			if now.hp[i] <= 0.0 and not ShipInterior.is_structure(now.types[i]):
				secs += now.max_hp[i] / Defs.REPAIR_RATE
		var all := 0.0
		var j: Dictionary = econ.prints[0]
		for i in now.types.size():
			if now.hp[i] <= 0.0:
				all += now.max_hp[i] / Defs.REPAIR_RATE
		print("[econ] by hand %s to %s: yard %.0f s; one person alone %.0f s, the rooms without hull and armour %.0f s, at the rate of mending" % [pair[0], pair[1], j.total, all, secs])
		if pair[1] == "Vanguard":
			var none: int = range(now.types.size()).filter(func(i): return now.hp[i] <= 0.0)[0]
			var hurt: int = range(now.types.size()).filter(func(i): return now.hp[i] > 100.0)[0]
			econ._rebuild_paid[Vector2i(id, none)] = true
			now.battle_left = 20.0
			now.heal_module(none, 1.0, 0)
			now.hp[hurt] = 50.0
			var was: float = now.hp[none]
			now.heal_module(none, 5.0, 0)
			now.heal_module(hurt, 5.0, 0)
			_check(now.hp[none] - was <= now.hp[hurt] - 50.0 + 0.01, "in a fight a hand builds no faster than it mends (%.1f, %.1f)" % [now.hp[none] - was, now.hp[hurt] - 50.0])
		econ.prints.clear()
		now.alive = false
		arena.ships.erase(id)
		now.queue_free()


## The yard and people together, who pick the rooms that save most and need 1.2 s from
## one to the next (QA): never sooner than vision's floor, whoever they are.
func _sooner(b: Node) -> void:
	for pair in [["Ranger", "Vanguard"], ["Dart", "Ranger"]]:
		var says := []
		var good := true
		for who in [[1, 1.0], [3, 1.0], [1, 2.0], [3, 2.0], [6, 2.0]]:
			var s: Node = arena.ships[arena.spawn_design(0, pair[0], b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
			var id: int = s.ship_id
			econ.clear_materials(s)
			s.set_meta("take_along", {})
			arena.crew[990] = {"team": 0, "ship": id, "seat": "helm", "walk": 0, "dead": 0.0}
			var d: Dictionary = DesignLib.get_design(pair[1])
			RefitYard.order(econ, 990, id, d)
			econ.prints[0].aside = RefitYard.quote(econ, s, d).cost
			econ._step_prints(0.01)
			var now: Node = arena.ships[id]
			var j: Dictionary = econ.prints[0]
			var rooms := range(j.order.size()).filter(func(k): return j.order[k] >= 0 and now.hp[j.order[k]] <= 0.0)
			rooms.sort_custom(func(x, y): return j.works[x] / now.max_hp[j.order[x]] > j.works[y] / now.max_hp[j.order[y]])
			for k in rooms:
				econ._rebuild_paid[Vector2i(id, j.order[k])] = true
			var at := {}
			var free := {}
			var t := 0.0
			while not econ.prints.is_empty() and t < 300.0:
				t += 0.1
				econ._step_prints(0.1)
				for p in int(who[0]):
					if t < free.get(p, 0.0):
						continue
					var i: int = at.get(p, -1)
					if i >= 0 and now.hp[i] >= now.max_hp[i]:
						at.erase(p)
						free[p] = t + 1.2
						continue
					if i < 0:
						while not rooms.is_empty() and now.hp[j.order[rooms[0]]] > 0.0:
							rooms.pop_front()
						if rooms.is_empty():
							continue
						i = j.order[rooms.pop_front()]
						at[p] = i
					now.heal_module(i, Defs.REPAIR_RATE * 0.1 * who[1] * RefitYard.hand(now, i, 700 + p), 0)
			says.append("%d%s %.0f s" % [who[0], " Engi" if who[1] > 1.0 else "", t])
			good = good and t >= j.total * RefitYard.SOONEST[0 if who[0] == 1 else 1] * 0.97 and t < j.total
			econ.prints.clear()
			now.alive = false
			arena.ships.erase(id)
			now.queue_free()
		_check(good, "hands help, and never too much, %s to %s: %s" % [pair[0], pair[1], ", ".join(says)])


## A changed ship has the doors of its drawing and every room can be walked to, as on
## the same ship printed (QA, 29 Dec: 28 of 51 doors, 24 of 153 tiles).
func _doors_of(b: Node) -> void:
	const I := preload("res://scripts/interior/interior.gd")
	var up: Vector3 = b.global_position + Vector3(0, b.radius + 40.0, 0)
	var less: Dictionary = DesignLib.get_design("Vanguard").duplicate(true)   # the same ship without three rooms
	less.cells = less.cells.filter(func(c): return not Defs.family(c[0]) in ["medbay", "o2", "teleporter"])
	less.erase("doors")
	for way in [["Ranger", "Vanguard"], ["Vanguard", "Ranger"], ["", "Vanguard"], ["Vanguard", "Citadel"], ["Dart", "Ranger"]]:
		var to: Dictionary = DesignLib.get_design(way[1])
		var s: Node = arena.ships[arena.spawn_design(0, "Vanguard" if way[0] == "" else way[0], up, 0.0, 0, less if way[0] == "" else {}, econ.sys_of(b))]
		var id: int = s.ship_id
		econ.clear_materials(s)
		s.set_meta("take_along", {})
		var keep = null   # a door in both, left open: it stays open
		var plan := Doorways.of_design(to)
		for k in s.doors:
			if keep == null and k in plan:
				keep = k
				s.doors[k] = I.DOOR_OPEN
		arena.crew[990] = {"team": 0, "ship": id, "seat": "helm", "walk": 0, "dead": 0.0}
		arena.crew[991] = {"team": 0, "ship": 0, "seat": "", "walk": id, "dead": 0.0}
		arena.avatar_pos[991] = [id, I.tile_center(I.nearest_walkable(s, s.cells[s.types.size() - 1])), 0.0]
		var why: String = RefitYard.order(econ, 990, id, to)
		econ.prints[0].aside = RefitYard.quote(econ, s, to).cost
		var early := -1
		for k in 900:
			if econ.prints.is_empty():
				break
			econ._step_prints(0.5)
			if early < 0 and arena.ships[id] != s:
				early = I.reachable(arena.ships[id], I.tile_of(arena.avatar_pos[991][1])).size()
				_check(I.can_stand(arena.ships[id], arena.avatar_pos[991][1]), "%s to %s: whoever walked aboard stands on a floor" % way)
		var now: Node = arena.ships[id]
		var new: Node = arena.ships[arena.spawn_design(0, way[1], up + Vector3(0, 400, 0), 0.0, 0, to, econ.sys_of(b))]
		var a: Dictionary = I.reachable(now, I.nearest_walkable(now, now.cells[0]))
		var p: Dictionary = I.reachable(new, I.nearest_walkable(new, new.cells[0]))
		var shut: Array = Doorways.unreachable(now.design.cells, now.door_set.keys())
		var stay: bool = keep == null or now.doors.get(keep, -1) == I.DOOR_OPEN
		var same: bool = now.door_set.keys().all(func(k): return new.door_set.has(k)) and now.door_set.size() == new.door_set.size() and I.default_doors(new).keys().all(func(k): return now.doors.has(k)) and now.doors.size() == I.default_doors(new).size()
		_check(why == "" and econ.prints.is_empty() and same and shut.is_empty() and stay and a.size() == p.size() and a.keys().all(func(t): return p.has(t)),
			"%s to %s: %d of %d doors, %d of %d tiles to walk (%d while it is built), shut off %s, open stays open %s %s" % [way[0], way[1], now.door_set.size(), new.door_set.size(), a.size(), p.size(), early, shut, stay, why])
		econ.prints.clear()
		arena.avatar_pos.erase(991)
		arena.crew.erase(991)
		for o in [now, new]:
			o.alive = false
			arena.ships.erase(o.ship_id)
			o.queue_free()


## Rockets of a hold that goes, the store full of Ferrite: the change begins, and
## they are all there again however it ends (cold run, 29 Dec).
func _rounds_kept(b: Node) -> void:
	for how in ["done", "away", "lost", "off"]:
		var s: Node = arena.ships[arena.spawn_design(0, "Vanguard", b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
		var id: int = s.ship_id
		econ.clear_materials(s)
		s.set_meta("take_along", {})
		arena.crew[990] = {"team": 0, "ship": id, "seat": "helm", "walk": 0, "dead": 0.0}
		var st: Storage = Storage.current
		for k in st.store(id).keys():
			st.take(s, k, 1.0e9)
		st.put(s, "rocket", 24.0)
		# Its hold goes, a bigger one comes elsewhere: the Citadel's.
		var d: Dictionary = DesignLib.get_design("Citadel")
		econ.clear_materials(b)
		for k in st.store(b.ship_id).keys():
			st.take(b, k, 1.0e9)
		var fill := func():   # every storage taken by something else
			for k in ["ferrite", "volatiles", "shell"] + Items.ORDER:
				if not k in ["rocket", "core"]:
					st.put(b, k, 1.0e9)
		fill.call()
		var had := st.count(s, "rocket")
		var all := func() -> float:
			var n: float = st.count(b, "rocket") + econ.held_owed.get(0, {}).get("rocket", 0.0)
			for j in econ.prints:
				n += j.get("held", {}).get("rocket", 0.0)
			return n + (st.count(arena.ships[id], "rocket") if arena.ships.has(id) and arena.ships[id].alive else 0.0)
		var why: String = RefitYard.order(econ, 990, id, d)
		var held := 0.0
		if how == "off":
			why += RefitYard.call_off(econ, 990, id)
		else:
			econ.prints[0].aside = RefitYard.quote(econ, s, d).cost   # paid already, so that the store stays full
			econ._step_prints(0.5)
			held = econ.prints[0].held.get("rocket", 0.0)
			if how == "away":
				arena.ships[id].global_position += Vector3(0, 9000, 0)
			elif how == "lost":
				arena.ships[id].alive = false
			for k in 400:
				if econ.prints.is_empty():
					break
				fill.call()
				econ._step_prints(1.0)
		if how == "lost":
			had = held   # what still lay aboard is lost with the ship
		_check(why == "" and had > 0.0 and (held > 0.0) == (how != "off") and econ.prints.is_empty() and absf(all.call() - had) < 0.01 and (how != "done" or st.count(arena.ships[id], "rocket") > 0.0),
			"rockets without room in the store hold no change up and none is lost, %s: %.0f held, %.0f of %.0f there, %s" % [how, held, all.call(), had, [why, econ.held_owed]])
		econ.prints.clear()
		econ.held_owed.clear()
		econ.bank_owed.erase(0)
		for k in st.store(b.ship_id).keys():
			st.take(b, k, 1.0e9)
		s = arena.ships[id]
		s.alive = false
		arena.ships.erase(id)
		s.queue_free()


## Whatever comes aboard, nothing that lies there loses its place (QA, 29 Dec: one
## shell threw 8 of 12 rockets out). Storages of any size, goods in any order.
func _goods_stay(b: Node) -> void:
	var zones_of := func(sizes: Array) -> Array:
		var zs := []
		for k in sizes.size():
			zs.append({"cells": range(sizes[k]).map(func(c): return Vector3i(k * 9, 0, c)), "squares": sizes[k]})
		return zs
	var at_of := func(lay: Dictionary) -> Dictionary:
		var at := {}
		for kind in lay.taken:
			at[kind] = lay.taken[kind].map(func(zi): return lay.zones[zi].cells[0])
		return at
	var qa: Array = zones_of.call([6, 2])
	var was: Dictionary = Storage.lay_out(qa, {"rocket": 12.0})
	var now: Dictionary = Storage.lay_out(qa, {"rocket": 12.0, "shell": 1.0}, at_of.call(was))
	_check(was.taken.rocket == [0] and now.taken == {"shell": [1], "rocket": [0]} and now.short.is_empty(), "one shell takes the small storage beside the rockets, not theirs %s" % [now.taken])
	var rng := RandomNumberGenerator.new()
	rng.seed = 29
	var kinds: Array = Items.ORDER.filter(func(k): return k != "core")
	var bad := []
	for round in 300:
		var sizes: Array = range(rng.randi_range(1, 7)).map(func(_i): return rng.randi_range(1, 9))
		sizes.sort()
		sizes.reverse()
		var zs: Array = zones_of.call(sizes)
		var st := {}
		var lies := {}
		for turn in 25:
			var kind: String = kinds[rng.randi() % kinds.size()]
			var lay: Dictionary = Storage.lay_out(zs, st, lies)
			if not lay.short.is_empty():
				bad.append([sizes, st.duplicate(), lay.short])
				break
			lies = at_of.call(lay)
			var had: float = st.get(kind, 0.0)
			if rng.randf() < 0.4:
				st[kind] = had * rng.randf()   # some of it is used
				continue
			var sq := 0   # as room_for
			for zi in lay.taken.get(kind, []) + lay.free:
				sq += zs[zi].squares
			st[kind] = had + (sq * Items.per_square(kind) - had) * (1.0 if rng.randf() < 0.5 else rng.randf())
	_check(bad.is_empty(), "nothing that lies aboard loses its place, 300 ships with any storages %s" % [bad.slice(0, 2)])
	# Our own ships leave the yard with what they are given, and a real one keeps it.
	var s: Node = arena.ships[arena.spawn_design(0, "Vanguard", b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
	var st: Storage = Storage.current
	st.store(s.ship_id).clear()
	st.put(s, "rocket", 6.0)
	st.put(s, "ferrite", 1.0e6)
	var full: Dictionary = st.store(s.ship_id).duplicate()
	st.put(s, "shell", 1.0)
	st._spill_over(s)
	_check(full.ferrite > 0.0 and range(2).all(func(k): return st.count(s, ["rocket", "ferrite"][k]) == full[["rocket", "ferrite"][k]]), "a full Vanguard keeps all of it when shells are offered %s" % [st.store(s.ship_id)])
	s.alive = false
	arena.ships.erase(s.ship_id)
	s.queue_free()


## A part that only moves costs the yard's time: it keeps its damage and its load.
## Shot before the yard begins it is made new and paid; mended before that it moves.
func _moved(b: Node) -> void:
	for how in ["whole", "shot", "mended"]:
		var s: Node = arena.ships[arena.spawn_design(0, "Vanguard", b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
		var id: int = s.ship_id
		econ.clear_materials(s)
		arena.crew[990] = {"team": 0, "ship": id, "seat": "helm", "walk": 0, "dead": 0.0}
		var gun: int = range(s.types.size()).filter(func(i): return s.store_max[i] > 0.0 and Array(s.types).count(s.types[i]) == 1 or Defs.family(s.types[i]) == "laser")[0]
		var kind: String = s.types[gun]
		var d: Dictionary = s.design.duplicate(true)
		d.erase("doors")
		var c: Array = d.cells.filter(func(e): return Vector3i(e[1], e[2], e[3]) == s.cells[gun])[0]
		var to := Vector3i.ZERO
		for n in 1000:   # the first free place on the hull that does not touch the old one
			to = Vector3i(n % 10 - 5, n / 100 - 4, n / 10 % 10 - 5)
			c[1] = to.x
			c[2] = to.y
			c[3] = to.z
			if not DesignLib.covered(c).any(func(e): return s.cell_owner.has(e)) and DesignLib.loose_count(d) == 0:
				break
		var price: float = EconDefs.value_of(econ._part_cost_full(kind))
		var hurt: float = s.max_hp[gun] * 0.5
		s.hp[gun] = 0.0 if how == "mended" else hurt
		s.store[gun] = s.store_max[gun] * 0.25
		var q: Dictionary = RefitYard.quote(econ, s, d)
		var yes: String = RefitYard.order(econ, 990, id, d)
		s.hp[gun] = 0.0 if how == "shot" else hurt
		econ.set_materials(b, {"ferrite": 900.0, "volatiles": 900.0})
		var had: float = EconDefs.value_of(econ.team_refined(0))
		var steps := 0
		while not econ.prints.is_empty() and steps < 200:
			econ._step_prints(0.5)
			steps += 1
		var paid: float = had - EconDefs.value_of(econ.team_refined(0))
		var now: Node = arena.ships[id]
		var there: Array = range(now.types.size()).filter(func(i): return now.types[i] == kind and now.cells[i] == to)
		var free: bool = how != "shot"
		var doors: float = EconDefs.value_of(q.cost) - (price if how == "mended" else 0.0)
		_check(yes == "" and there.size() == 1 and absf(paid - doors - (0.0 if free else price)) < 0.5 and q.value >= price
			and is_equal_approx(now.hp[there[0]], now.max_hp[there[0]] * (0.5 if free else 1.0)) and (not free or absf(now.store[there[0]] - now.store_max[there[0]] * 0.25) < 0.05 * maxf(1.0, now.store_max[there[0]])),
			"a %s that moves, %s: paid %.0f of %.0f, doors %.0f, %.1f s, part %s, %s" % [kind, how, paid, price, doors, steps * 0.5, there.map(func(i): return [now.hp[i], now.max_hp[i], now.store[i], now.store_max[i]]), yes])
		now.alive = false
		arena.ships.erase(id)
		now.queue_free()


## Until its medbay stands a growing ship is one without a medbay: its bridge must
## not pay for the respawn tank meanwhile (cold run, 29 Dec: 3 of 12 batteries left).
## Launched before that, away from the yard, it pays like any other.
func _tank_waits(b: Node) -> void:
	var id: int = arena.spawn_design(0, "Ranger", b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))
	arena.crew[990] = {"team": 0, "ship": id, "seat": "helm", "walk": 0, "dead": 0.0}
	econ.prints.clear()
	econ.set_materials(b, {"ferrite": 3000.0, "volatiles": 900.0})
	var why: String = RefitYard.order(econ, 990, id, DesignLib.get_design("Vanguard"))
	econ._step_prints(0.01)
	var s: Node = arena.ships[id]
	var j: Dictionary = econ.prints[0] if not econ.prints.is_empty() else {"order": []}
	var last: int = range(j.order.size()).filter(func(k): return j.order[k] >= 0 and Defs.family(s.types[j.order[k]]) in Respawn.STATIONS).pop_back() if why == "" else -1
	for list in ["order", "costs", "works"]:   # the medbay comes last
		j[list].append(j[list].pop_at(last))
	for i in 400:
		if j.next >= j.order.size() - 1:
			break
		if i % 20 == 0:
			econ.set_materials(b, {"ferrite": 900.0, "volatiles": 400.0})
		j.work = minf(j.work, j.works[j.next])   # one part at a time: not the medbay in the same step
		econ._step_prints(1.0)
	var c: int = Supply.cockpit_of(s)
	var tank := func() -> float:
		var was: float = s.store[c]
		for i in 100:
			Supply._clone_drain(s, 1.0, arena)
		return was - s.store[c]
	var waits: float = tank.call()
	var full: bool = is_equal_approx(s.store[c], s.store_max[c])
	var there: String = Respawn.station(s).why
	econ.prints.clear()   # it leaves the yard with the medbay only planned
	var left: float = tank.call()
	_check(why == "" and Respawn.clone_cockpit(s) and waits == 0.0 and full and there == "" and left > 1.0,
		"the bridge stays full while the yard has the medbay left to build, and you can wake up there; away from the yard the tank takes %.1f in 100 s (in the yard %.1f, %.1f of %.0f, %s)" % [left, waits, s.store[c] + left, s.store_max[c], [why, there]])
	s.alive = false
	arena.ships.erase(id)
	s.queue_free()


## Hired crewmates through a change (QA, 29 Dec: one that sat at a gun carried goods
## afterwards): a gun that stays keeps its crewmate all the time; one whose gun goes
## waits for the nearest of its kind, else for the seat of that name, else it carries.
func _mates_back(b: Node) -> void:
	for how in ["other name", "other gun", "other ship", "gone"]:
		var s: Node = arena.ships[arena.spawn_design(0, "Vanguard", b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
		var id: int = s.ship_id
		econ.clear_materials(s)
		s.set_meta("take_along", {})
		s.set_meta("crew_rule", true)
		s.set_meta("crew_start", 2)
		arena.crew[990] = {"team": 0, "ship": id, "seat": "helm", "walk": 0, "dead": 0.0}
		CrewDrones.step(arena, s, 0.05)
		CrewDrones.give(arena, s, 0, "gun1")
		s.crew_sits[0] = "gun1"   # there already
		CrewDrones.step(arena, s, 0.05)
		var had := [Array(s.crew_jobs), Array(s.hand_seats)]
		var part: int = range(s.types.size()).filter(func(i): return s.seat_of[i] == "gun1")[0]
		var d: Dictionary = s.design.duplicate(true)
		if how == "other ship":
			d = DesignLib.get_design("Citadel")
		for c in d.cells:
			if how == "other name" and str(c[4]) in ["gun1", "gun2"]:
				c[4] = "gun2" if str(c[4]) == "gun1" else "gun1"
			if how == "other name" and c[0] == "medbay":   # a new name alone is no change
				c[0] = "storage_l"
			if how == "other gun" and Vector3i(c[1], c[2], c[3]) == s.cells[part]:
				c[0] = "laser_m" if c[0] != "laser_m" else "cannon_m"
		if how == "gone":
			d.cells = d.cells.filter(func(c): return str(c[4]) != "gun1")
		econ.set_materials(b, {"ferrite": 1.0e6, "volatiles": 1.0e6})
		var why: String = RefitYard.order(econ, 990, id, d)
		var first := []
		for k in 400:
			if econ.prints.is_empty():
				break
			econ.set_materials(b, {"ferrite": 1.0e6, "volatiles": 1.0e6})
			econ._step_prints(1.0)
			CrewDrones.step(arena, arena.ships[id], 0.05)
			if k == 0:
				first = [Array(arena.ships[id].crew_jobs), Array(arena.ships[id].hand_seats)]
		var now: Node = arena.ships[id]
		var job: String = now.crew_jobs[0]
		var ok: bool = why == "" and econ.prints.is_empty() and had == [["gun1", "carry"], ["gun1"]] and now.crew_drones == 2 and now.crew_jobs[1] == "carry"
		match how:
			"other name": ok = ok and job == "gun2" and first == [["gun2", "carry"], ["gun2"]]
			"other gun": ok = ok and job == "gun1" and first[0] == ["carry", "carry"]
			"other ship": ok = ok and job.begins_with("gun") and job in CrewDrones.guns(now)
			"gone": ok = ok and job == "carry"
		_check(ok, "a crewmate at a gun, %s: %s, then %s, in the end %s %s" % [how, had, first, now.crew_jobs, why])
		arena.crew.erase(990)
		econ.prints.clear()
		now.alive = false
		arena.ships.erase(id)
		now.queue_free()


## A ship may grow into a bigger class, but never for less than the recipe of what it
## becomes (vision, 29 Dec), and it is a FRIGATE when the part that tips it stands.
func _grown(b: Node) -> void:
	var cheap := []
	var worth := func(n: String) -> float: return EconDefs.design_value(DesignLib.flying(DesignLib.get_design(n)))
	var tips := []
	for n in ["Wayfarer", "Dart", "Ranger", "Lancer"]:
		var s: Node = arena.ships[arena.spawn_design(0, n, b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
		var id: int = s.ship_id
		for to in ["Ranger", "Vanguard", "Citadel"]:   # what stays has its worth, what comes its whole price, rounds and doors too
			var q: Dictionary = RefitYard.quote(econ, s, DesignLib.get_design(to))
			var stays: float = EconDefs.value_of(EconDefs.part_cost("door")) * Doorways.of_design(s.design).filter(func(k): return k in Doorways.of_design(q.design)).size()
			for i in q.kept:
				stays += EconDefs.value_of(econ._part_cost_full(s.types[i]))
			if stays + q.value < worth.call(to) - 0.01:
				cheap.append([n, to, stays + q.value, worth.call(to)])
		if n == "Ranger":
			var plain: Dictionary = RefitYard.quote(econ, s, DesignLib.get_design("Vanguard"))
			Net.settings["refit_class_more"] = 0.25
			var dear: Dictionary = RefitYard.quote(econ, s, DesignLib.get_design("Vanguard"))
			var same: Dictionary = RefitYard.quote(econ, s, DesignLib.get_design("Lancer"))
			Net.settings.erase("refit_class_more")
			_check(absf(dear.value - plain.value * 1.25) < 1.0 and same.value == RefitYard.quote(econ, s, DesignLib.get_design("Lancer")).value and plain.keeps == 10 and plain.of == s.types.size(),
				"the knob for a bigger class asks more only for a bigger class, and is off (%.0f, %.0f); keeps %d of %d parts" % [plain.value, dear.value, plain.keeps, plain.of])
			# Step by step: another room, then the whole of a Vanguard around it.
			var paid: float = worth.call(n)
			var d: Dictionary = s.design.duplicate(true)
			var right := 0
			for p in s.cell_owner:
				right = maxi(right, p.x)
			var first := d.duplicate(true)
			first.erase("doors")
			var drive := 0.0   # the yard's free gift to every printed ship
			for c in d.cells:
				if Defs.family(c[0]) == "jump":
					drive += EconDefs.value_of(EconDefs.part_cost(c[0]))
			var recipe := 0.0
			for k in 3:   # a second Ranger beside the first, in two steps; then a Vanguard
				if k < 2:
					var add: Array = d.cells.filter(func(c): return k == 1 or Defs.family(c[0]) in ["hull", "armor"]).duplicate(true)
					for c in add:
						c[1] += right * 2 + 1
					first.cells = d.cells.duplicate(true) + add
				else:
					recipe = EconDefs.design_value(DesignLib.normalize(first))
					_check(paid + drive >= recipe - 0.01 and s.hp.count(0.0) == 0, "a ship grown in two steps paid %.0f, its recipe is %.0f with a drive of %.0f that is free, %d parts missing" % [paid, recipe, drive, s.hp.count(0.0)])
					first = DesignLib.get_design("Vanguard")
				var q2: Dictionary = RefitYard.quote(econ, s, first)
				paid += q2.value
				arena.crew[990] = {"team": 0, "ship": id, "seat": "helm", "walk": 0, "dead": 0.0}
				econ.prints.clear()
				econ.set_materials(b, {"ferrite": 3000.0, "volatiles": 900.0})
				var why: String = RefitYard.order(econ, 990, id, first)
				tips.append([q2.becomes, str(arena.ships[id].design["class"]), why])
				for i in 400:
					if econ.prints.is_empty():
						break
					if i % 20 == 0:
						econ.set_materials(b, {"ferrite": 900.0, "volatiles": 400.0})
					econ._step_prints(1.0)
					var word := str(arena.ships[id].design["class"])
					if i == 0 or word != tips[-1][1]:
						tips[-1].insert(1, word)
				s = arena.ships[id]
			_check(tips[2][0] == "Frigate" and "Corvette" in tips[2] and s.design["class"] == "Frigate" and s.display_name() == "Frigate Ranger", "it keeps its name and changes its class when the part that tips it stands: %s" % [tips])
		s.alive = false
		arena.ships.erase(id)
		s.queue_free()
	_check(cheap.is_empty(), "a grown ship never costs less than its last drawing %s" % [cheap])


## The shipyard's board of contracts: goods go aboard at the dock, stay there,
## are not burnt as jump fuel, and are plain cargo again when the contract is over.
func _board_checks(st: Dictionary, m) -> void:
	var b: Node = econ.team_bases(0)[0]
	var s: Node = arena.ships[arena.spawn_design(0, "Wayfarer", b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0, 0, {}, econ.sys_of(b))]
	econ.clear_materials(s)
	econ.set_materials(b, {"ferrite": 500.0, "volatiles": 300.0})
	var q := {"id": 996, "kind": "deliver", "item": "volatiles", "n": 90.0, "reward": 396.0, "until": econ.time + 300.0, "text": "Deliver 90 Volatiles here"}
	st.quests.append(q)
	var can: String = econ.load_why(s, "volatiles", 90.0)
	econ.load_for(s, q)
	var got: float = Storage.current.count(s, "volatiles")
	var q2 := {"id": 995, "kind": "deliver", "item": "volatiles", "n": 45.0, "reward": 198.0, "until": econ.time + 300.0, "text": "Deliver 45 Volatiles here"}
	st.quests.append(q2)
	econ.load_for(s, q2)
	var both: float = Storage.current.count(s, "volatiles")
	st.quests.erase(q2)
	econ.count_along(s)
	econ._unload(s, b, 100.0)
	_check(both == 135.0 and s.get_meta("take_along_for", []) == [996], "goods for two contracts lie side by side, and one that is over gives its own back (%.0f)" % both)
	econ._unload(s, b, 100.0)
	econ.jumps_left[s.ship_id] = 0
	econ._fuel_from_hold(s)
	var fuel: bool = econ.has_fuel(s)
	_check(can == "" and got == 90.0 and Storage.current.count(s, "volatiles") == 90.0 and not fuel and econ.refined(b.ship_id, "volatiles") == 210.0,
		"a contract's goods go from the base into the hold and stay there: not unloaded, not burnt (%s, %.0f)" % [can, got])
	econ._fuel_at_dock(s)
	econ._fuel_at_dock(s)
	econ._fuel_at_dock(s)
	_check(econ.jumps_left[s.ship_id] == EconDefs.START_JUMPS, "the dock fills the jump tank for %d jumps and no more" % econ.jumps_left[s.ship_id])
	var paid: Array = s.get_meta("dock_fuel", [])
	var per: float = econ._jump_cost(s)
	econ.jumps_left[s.ship_id] = 0
	s.remove_meta("dock_fuel")
	econ.set_materials(b, {"ferrite": 500.0, "volatiles": per + 1.0})
	for i in 3:
		econ._fuel_at_dock(s)
	_check(paid == [2, 2.0 * per] and econ.jumps_left[s.ship_id] == 1 and s.get_meta("dock_fuel") == [1, per] and econ.refined(b.ship_id, "volatiles") == 1.0,
		"the dock's bill is what it took (%s), and a poor store fills the tank for one jump" % [paid])
	econ.jumps_left[s.ship_id] = 2
	econ.take_fuel(s, per * Defs.EMERGENCY_FUEL_MULT)
	_check(econ.jumps_left[s.ship_id] == 0, "an emergency jump burns fuel for two")
	var tanks := []
	for case in [[false, 100.0], [true, 100.0], [false, 0.0]]:   # bought, free, and a store without Volatiles
		econ.set_materials(b, {"ferrite": 500.0, "volatiles": case[1]})
		var before: Array = arena.ships.keys()
		econ._finish({"team": 0, "yard": b.ship_id, "design": "Dart", "peer": 1, "free": case[0], "seat": true})
		var fresh = arena.ships[arena.ships.keys().filter(func(id): return not id in before)[0]]
		tanks.append([int(econ.jumps_left.get(fresh.ship_id, 0)), roundi((case[1] - econ.refined(b.ship_id, "volatiles")) / econ._jump_cost(fresh))])
		fresh.alive = false
		arena.ships.erase(fresh.ship_id)
		fresh.queue_free()
	_check(tanks == [[2, 2], [2, 2], [0, 0]], "a new ship leaves the yard with a full tank, bought or free, and the store pays; a poor store leaves it empty %s" % [tanks])
	_fuel_in_price(b)
	_refit_checks(b)
	st.quests.erase(q)
	m.step(0.0, econ.time)
	econ.set_materials(b, {"ferrite": 50.0, "volatiles": 50.0})   # the changes above may have filled the store
	econ._unload(s, b, 100.0)
	_check(Storage.current.count(s, "volatiles") == 0.0 and econ.load_why(s, "volatiles", 9000.0) != "", "a contract that is over leaves plain cargo: the dock takes it back")
	_check(Merchants.short_words("Deliver 90 Ferrite here") == "Deliver 90 Ferrite" and Merchants.short_words("Survey Nyil: keep a ship there for 20 s") == "Survey Nyil"
		and Merchants.short_words("Destroy 1 pirate ship in Nyil") == "Destroy 1 pirate ship", "the board uses the Exchange's own first words")
	s.alive = false
	arena.ships.erase(s.ship_id)
	s.queue_free()


func _home_checks() -> void:
	var h: HomeMarket = econ.home
	var m: Merchants = econ.merchants
	var b: Node = h.base_of(0)
	var keep_crew: Dictionary = arena.crew.duplicate(true)
	var keep_store: Dictionary = econ.store().store(b.ship_id).duplicate()
	var keep_scrip := m.team_scrip(0)
	arena.crew.clear()
	h.home_for.clear()
	var earn := func(secs: float) -> float:
		var was := m.team_scrip(0)
		for k in roundi(secs * 10.0):
			h.step(0.1)
		return m.team_scrip(0) - was
	econ.set_materials(b, {"ferrite": 300.0, "volatiles": 100.0})
	var alone: float = earn.call(60.0)
	_check(absf(alone - HomeMarket.TEAM_PER_MIN) < 0.5 and absf(EconDefs.value_of(econ.team_refined(0)) - 500.0) < 0.5, "a team earns %d Scrip a minute by itself, and no material" % roundi(alone))
	var who := func(ship: int, walk: int, dead := 0.0) -> Dictionary:
		return {"team": 0, "ship": ship, "seat": "helm" if ship else "", "walk": walk, "hp": 100.0, "dead": dead, "carry": 0}
	var ds: int = arena.spawn_design(0, "Dart", b.global_position + Vector3(0, 0, b.radius + 40.0), 0.0, 0, {}, econ.sys_of(b))
	var s = arena.ships[ds]
	arena.crew[71] = who.call(0, b.ship_id)
	arena.crew[72] = who.call(ds, 0)
	arena.crew[73] = who.call(0, 0, 20.0)
	var first: float = earn.call(9.5)
	_check(h.at_home(0).is_empty() and absf(first - alone * 9.5 / 60.0) < 0.5, "coming home starts to pay after %d s" % int(HomeMarket.HOME_AFTER))
	earn.call(1.0)
	_check(h.at_home(0) == [71, 72, 73], "home: on foot in the base, in a docked ship, waiting to wake up")
	var three: float = earn.call(60.0)
	_check(absf(three - alone - 3.0 * HomeMarket.HOME_PER_MIN) < 0.5, "three at home bring %d Scrip a minute" % roundi(three))
	s.battle_left = 5.0
	var in_fight := h.is_home(72)
	s.battle_left = 0.0
	s.global_position += Vector3(0, 0, 1000)   # flying about the home system is not home (vision, 28 Dec)
	var out := h.is_home(72)
	s.global_position -= Vector3(0, 0, 1000)
	b.battle_left = 5.0
	var raided := h.is_home(71) or h.is_home(73)
	b.battle_left = 0.0
	# The quick mending is for calm (vision, 28 Dec): in a fight it is the dock's one arm.
	var quick := []
	for f in [[5.0, 0.0], [0.0, 5.0], [0.0, 0.0]]:
		s.battle_left = f[0]
		b.battle_left = f[1]
		s.set_module_hp(0, s.max_hp[0] * 0.5)
		econ._dock_repair(s, b, 0.5)
		quick.append(s.hp[0] > s.max_hp[0] * 0.5 + 1.0)
	s.set_module_hp(0, s.max_hp[0])
	_check(quick == [false, false, true], "the dock mends every part at once in calm, not while ship or base is in a fight %s" % [quick])
	_check(not in_fight and not out and not raided and h.is_home(72), "nobody is home in a fight, out flying, or while the base is attacked")
	# Prices: always a loss, and an Exchange is always better.
	m.scrip[0] = 1000.0
	h.can_sell[0] = 600.0
	h.can_take[0] = 600.0
	var got := h.buy(0, "ferrite", 100.0)
	var paid := 1000.0 - m.team_scrip(0)
	var back := h.sell(0, "ferrite", 100.0)
	_check(got == 100.0 and absf(paid - 150.0) < 0.1 and absf(back - 50.0) < 0.1, "100 Ferrite cost %d Scrip at the base and bring %d back" % [roundi(paid), roundi(back)])
	var dear := []
	for k in m.stations.size():
		var keep_demand: Dictionary = m.stations[k].demand.duplicate()
		for d in [0.4, 1.0, 1.6]:
			for g in HomeMarket.GOODS:
				m.stations[k].demand[g] = d
				if m.buy_price(k, g) >= HomeMarket.price(g, true) or m.sell_price(k, g) <= HomeMarket.price(g, false) or m.sell_price(k, g) >= HomeMarket.price(g, true):
					dear.append("%s at demand %.1f" % [g, d])
		m.stations[k].demand = keep_demand
	_check(dear.is_empty(), "an Exchange is always the better deal, whatever it wants, and base goods cannot be flown there for a profit (%s)" % ", ".join(dear))
	# The limit, both ways.
	econ.set_materials(b, {"ferrite": 100.0})
	m.scrip[0] = 5000.0
	h.can_sell[0] = 120.0
	var cut := h.buy(0, "ferrite", 500.0)
	var none := h.buy(0, "ferrite", 500.0)
	_check(cut == 120.0 and none == 0.0, "the market sells what it has (%d of 500), then nothing" % int(cut))
	arena.crew.clear()
	earn.call(60.0)
	_check(absf(h.left_to_buy(0) - HomeMarket.FLOW_PER_MIN) < 0.5, "a minute later it has %d value again" % roundi(h.left_to_buy(0)))
	h.can_take[0] = 30.0
	_check(absf(h.sell(0, "ferrite", 100.0) - 15.0) < 0.1, "it also takes only so much")
	m.scrip[0] = 30.0
	h.can_sell[0] = 600.0
	_check(h.buy(0, "volatiles", 50.0) == 10.0 and m.team_scrip(0) >= 0.0 and h.buy(0, "strange_matter", 1.0) == 0.0 and h.buy(0, "ferrite", -5.0) == 0.0 and h.sell(0, "ferrite", -5.0) == 0.0, "never more than the purse holds, no rare matter, no negative amounts")
	# BUY THE REST makes a short store pay a whole ship.
	var cost: Dictionary = econ.quote(0, "Dart").cost
	econ.set_materials(b, {"ferrite": floorf(cost.ferrite * 0.6), "volatiles": floorf(cost.volatiles * 0.6)})
	m.scrip[0] = 5000.0
	h.can_sell[0] = 600.0
	var was_full: bool = econ.quote(0, "Dart").full
	var rest := HomeMarket.rest_of(econ.team_refined(0), cost)
	h.buy_rest(0, "Dart")
	_check(not was_full and econ.quote(0, "Dart").full and absf(5000.0 - m.team_scrip(0) - rest.scrip) < 0.1, "BUY THE REST pays a Dart in full for %d Scrip" % roundi(rest.scrip))
	# A frame that stands still says what it lacks, and one press buys that.
	var waiting: Array = econ.prints.duplicate()
	econ.prints.clear()
	econ.order_print(0, "Ranger")
	econ.order_print(0, "Dart")
	var need := {}
	for c0 in econ.prints[0].costs:
		EconDefs.add_to(need, c0)
	need.volatiles += econ.prints[0].fuel   # the jump tank is in the price
	econ.set_materials(b, {"ferrite": need.ferrite + 20.0, "volatiles": need.volatiles - 40.0})
	var lacks: Array = econ.print_lacks()
	var first_ok: bool = lacks[0].size() == 1 and lacks[0].get("volatiles", 0.0) == 40.0 and lacks[1].has("ferrite") and lacks[1].has("volatiles")
	h.can_sell[0] = 600.0
	m.scrip[0] = 31.0
	var some: Dictionary = h.buy_lack(0, lacks[0], "volatiles")
	m.scrip[0] = 5000.0
	var more: Dictionary = h.buy_lack(0, econ.print_lacks()[0], "volatiles")
	var nothing: Dictionary = HomeMarket.to_be_had({"volatiles": 40.0}, "", 0.0, 600.0, func(_k): return 99.0)
	_check(first_ok and some == {"volatiles": 10.0} and more == {"volatiles": 30.0} and econ.print_lacks()[0].is_empty() and nothing.units.is_empty() and nothing.why == "too little Scrip: mine or sell",
		"a frame that lacks 40 Volatiles gets them in one press, as far as the purse goes (%s, %s, %s)" % [lacks[0], some, more])
	var said: Array = [HomeMarket.offer_words("volatiles", 180.0, 540.0, [110.0, [], 600.0, 600.0]), HomeMarket.offer_words("volatiles", 180.0, 539.0, [110.0, [], 600.0, 600.0]), HomeMarket.offer_words("volatiles", 180.0, 900.0, [110.0, [], 300.0, 600.0]), HomeMarket.offer_words("volatiles", 180.0, 900.0, [])]
	_check(said == ["  ·  the yard sells them for 540 Scrip", "", "", ""], "in flight the yard's price is named only when it can be paid (%s)" % [said])
	var even: Dictionary = HomeMarket.to_be_had({"ferrite": 200.0, "volatiles": 100.0}, "", 5000.0, 200.0, func(_k): return 999.0)
	_check(even.units == {"ferrite": 100.0, "volatiles": 50.0}, "a frame still printing gets an even share of both (%s)" % even.units)
	econ.prints = waiting
	# A bot team turns its Scrip into both materials by itself.
	econ.set_materials(b, {"ferrite": 100.0, "volatiles": 100.0})
	m.scrip[0] = 0.0
	h.can_sell[0] = 0.0
	econ.team_bots_on = true
	earn.call(600.0)
	econ.team_bots_on = false
	var bot := EconDefs.value_of(econ.team_refined(0)) - 300.0
	_check(absf(bot / 10.0 - HomeMarket.TEAM_PER_MIN / HomeMarket.BUY_AT) < 5.0, "a bot team buys %d value a minute with it (the old income: %d)" % [roundi(bot / 10.0), int(EconDefs.BASE_INCOME_PER_MIN)])
	arena.ships.erase(ds)
	s.queue_free()
	arena.crew = keep_crew
	h.home_for.clear()
	m.scrip[0] = keep_scrip
	econ.clear_materials(b)
	econ.store().store(b.ship_id).merge(keep_store)


## The fabricator room: rare matter in by hand, Ferrite from the store next
## door, JOB_TIME later the thing lies ready; a hit costs what is inside; the
## words at the machine say each step.
func _fabricator_checks() -> void:
	var F := Fabricator
	var I := preload("res://scripts/interior/interior.gd")
	var st := Storage.current
	var b: Node = econ.team_bases(0)[0]
	_check(DesignLib.is_later(F.PART) != F.on(), "the fabricator is on the builder's list only with its switch")
	var s = arena.ships[arena.spawn_design(0, "Fabricator test", b.global_position + Vector3(0, 900, 0), 0.0, 0, FabShots.design())]
	var i: int = s.types.find(F.PART)
	st.store(s.ship_id).clear()
	var run := func(ship: Node, secs: float) -> void:
		for k in int(secs * 10.0):
			F.step(econ, ship, 0.1)
	var said := [F.line(s, i), F.line(s, i, "exotics")]
	# By hand, through the same path as the E key.
	var spot: Vector3 = I.tile_center(FabShots.ROOM[2])
	var c := {"team": 0, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {"kind": "neutronium", "n": 1}}
	arena.crew[901] = c
	var act: Dictionary = I.use_action(s, spot, c, arena.crew, 901)
	var into: bool = act.get("do", "") == "econ_put" and act.module == i and st.put_down(901, s, i) and st.item_of(901).is_empty()
	said.append(F.line(s, i))
	c["item"] = {"kind": "exotics", "n": 1}
	var refused: bool = not st.put_down(901, s, i) and I.use_action(s, spot, c, arena.crew, 901).get("do", "") == ""
	c["item"] = {"kind": "ferrite", "n": 20}
	var no_gun := true
	for k in s.types.size():
		no_gun = no_gun and (k == i or Defs.family(s.types[k]) == "cargo" or not I._takes(s, k, Defs.family(s.types[k]), "ferrite"))
	c["item"] = {}
	_check(into and refused and no_gun, "E loads rare matter into the fabricator, nothing it cannot use, and Ferrite into no other machine (%s)" % act.get("text", ""))
	F.bring(s, i, "neutronium", 1)
	run.call(s, 1.0)
	said.append(F.line(s, i))
	st.put(s, "ferrite", 60)
	run.call(s, 10.0)
	said.append(F.line(s, i))
	var paid := 60.0 - st.count(s, "ferrite")
	run.call(s, 21.0)
	said.append(F.line(s, i))
	act = I.use_action(s, spot, c, arena.crew, 901)
	var out: bool = act.get("do", "") == "econ_take" and act.module == i and st.pick_up(901, s, i) and st.item_of(901) == {"kind": "plate", "n": 1.0}
	_check(out and paid == 20.0 and F.state(s, i).kind == "", "2 neutronium + 20 Ferrite from the store next door make one plate (%s)" % act.get("text", ""))
	c["item"] = {}
	F.bring(s, i, "heavy_metals", 1)
	run.call(s, 31.0)
	said.append(F.line(s, i, "neutronium"))
	_check(F.state(s, i).out == 6 and F.room(s, i, "neutronium") == 0, "1 heavy metals makes 6 dense shells, and the tray must be empty for another kind")
	# A hit: the finished shells stay, the matter inside is gone.
	F.bring(s, i, "heavy_metals", 1)
	for k in 40:   # a fire eats at the room: slow damage is no hit
		s.hp[i] -= 1.0
		F.step(econ, s, 0.1)
	var burnt: bool = F.state(s, i).left > 0.0
	s.hp[i] -= 40.0
	run.call(s, 0.2)
	said.append(F.line(s, i))
	_check(burnt and F.state(s, i).left == 0.0 and F.state(s, i).rare == 0 and F.state(s, i).out == 6, "a hit loses what is in the press, not what lies ready")
	print("[econ] fabricator lines: ", said)
	_check(said[0] == "FABRICATOR: bring rare matter" and said[1] == "Exotic matter: sell it at an Exchange" and said[2] == "Neutronium plate: 1 more Neutronium"
		and said[3] == "Neutronium plate: 20 Ferrite missing" and said[4].begins_with("Neutronium plate: 2") and said[5] == "Neutronium plate ready: take it"
		and said[7] == "FABRICATOR HIT: the Heavy metals inside is lost", "the machine says each step")
	s.hp[i] = 0.0
	run.call(s, 0.1)
	_check(F.state(s, i).is_empty() and F.ready(s, i) == "", "a destroyed fabricator loses all in it")
	arena.crew.erase(901)
	# Out there a miner holds ore and no Ferrite.
	var raw = arena.ships[arena.spawn_design(0, "Fabricator test", b.global_position + Vector3(0, 2100, 0), 0.0, 0, FabShots.design())]
	st.store(raw.ship_id).clear()
	st.put(raw, "ferrite_ore", 30)
	F.bring(raw, i, "neutronium", 2)
	for k in 310:
		F.step(econ, raw, 0.1)
	_check(int(F.state(raw, i).out) == 1 and st.count(raw, "ferrite_ore") == 10.0, "with no Ferrite aboard the press takes Ferrite ore")
	# On a base: from the store and back into it, by itself.
	var home = arena.ships[arena.spawn_design(0, "Fabricator test", b.global_position + Vector3(0, 1500, 0), 0.0, 0, FabShots.design(true))]
	st.store(home.ship_id).clear()
	st.put(home, "neutronium", 2)
	st.put(home, "ferrite", 40)
	run.call(home, 32.0)
	_check(econ.is_base(home) and st.count(home, "plate") == 1.0 and st.count(home, "ferrite") == 20.0 and st.count(home, "neutronium") == 0.0, "a base's fabricator works from its own store")
	for g in [s, raw, home]:
		st.store(g.ship_id).clear()
		g.alive = false
		arena.ships.erase(g.ship_id)
		g.queue_free()


## What the fabricator makes: plates on armour, dense shells in cannons.
func _fab_gear_checks() -> void:
	var I := preload("res://scripts/interior/interior.gd")
	var st := Storage.current
	var b: Node = econ.team_bases(0)[0]
	var s = arena.ships[arena.spawn_design(0, "Vanguard", b.global_position + Vector3(0, 2100, 0), 0.0)]
	st.store(s.ship_id).clear()
	# A plate: somebody aboard can reach an armour block and bolt it on.
	var c := {"team": 0, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {"kind": "plate", "n": 1}}
	arena.crew[901] = c
	var reach := {}
	var words := ""
	for t: Vector3i in I.tiles(s):
		if not I.walkable(s, t):
			continue
		for d in [Vector3.ZERO, Vector3(0.6, 0, 0), Vector3(-0.6, 0, 0), Vector3(0, 0, 0.6), Vector3(0, 0, -0.6)]:
			var a: Dictionary = I.use_action(s, I.tile_center(t) + d, c, arena.crew, 901)
			if a.get("do", "") == "econ_put" and Defs.family(s.types[a.module]) == "armor":
				reach[a.module] = true
				words = a.text
	var armour := range(s.types.size()).filter(func(k): return Defs.family(s.types[k]) == "armor")
	print("[econ] a crew on foot reaches %d of a Vanguard's %d armour blocks" % [reach.size(), armour.size()])
	var i: int = reach.keys()[0] if not reach.is_empty() else armour[0]
	var hp0: float = s.max_hp[i]
	var on: bool = st.put_down(901, s, i)
	_check(on and not reach.is_empty() and s.max_hp[i] == hp0 * 2.0 and s.hp[i] == hp0 * 2.0 and not FabGear.takes(s, i, "plate"), "a plate is bolted on from inside and doubles the block (%s)" % words)
	var sent: Array = FabGear.pack(s)
	# Four plates to a ship: the fifth is refused in words and stays in the hands,
	# until one breaks.
	var more: Array = armour.filter(func(k): return k != i)
	for k in more:
		FabGear.fit(s, k)
	var full: int = FabGear.plates(s)
	c.item = {"kind": "plate", "n": 1}
	var no: Dictionary = I.use_action(s, I.tile_center(I.tiles(s).keys().filter(func(t: Vector3i): return I.walkable(s, t))[0]), c, arena.crew, 901)
	var kept: bool = not st.put_down(901, s, more[-1]) and not st.item_of(901).is_empty()
	var worn: int = s.get_meta("plates").keys()[-1]
	var worn_hp: float = s.hp[worn]
	s.hp[worn] = 0.0
	FabGear.step(s)
	_check(full == FabGear.MAX_PLATES and no.get("do", "-") == "" and str(no.text).contains("has its 4") and kept and FabGear.plates(s) == full - 1 and FabGear.takes(s, more[-1], "plate"),
		"the fifth plate is refused and kept ('%s'), a broken one makes room" % no.get("text", ""))
	s.hp[worn] = minf(worn_hp, s.max_hp[worn])
	for k in s.get_meta("plates").keys():
		if k != i:
			FabGear._set_plate(s, k, false)
			s.hp[k] = minf(s.hp[k], s.max_hp[k])
	c.item = {}
	# Dense shells: 4 into a full magazine, the shells they push out go to the hold.
	var g: int = range(s.types.size()).filter(func(k): return Supply.ammo_kind(s.types[k]) == "shell")[0]
	var cap := int(Supply.capacity(s.types[g]))
	var seat: String = s.seat_of[g]
	s.store[g] = 0.0
	var took: int = FabGear.load_dense(s, g, 9)
	var unasked: bool = FabGear.spend(s, g) or Supply.can_fire(s, g)
	var word := FabGear.tile_word(s, g)
	FabGear.switch_seat(s, seat)
	var word2 := FabGear.tile_word(s, g)
	var gear: Array = FabGear.pack(s)
	var fires: bool = Supply.can_fire(s, g)
	var shots := 0
	while FabGear.spend(s, g):
		shots += 1
	_check(took == cap and not unasked and fires and shots == cap and FabGear.dense(s, g) == 0 and not FabGear.armed(s, g) and s.store[g] == 0.0 and FabGear.tile_word(s, g) == "" and gear[2].has(g),
		"dense shells lie beside the magazine and are fired only when the gunner switches (%s, then %s), then it is normal shells again" % [word, word2])
	FabGear.load_dense(s, g, 2)
	FabGear.bot_choice(s, seat, null)
	var bare: bool = FabGear.armed(s, g)
	FabGear.bot_choice(s, seat, s)
	_check(not bare and FabGear.armed(s, g), "a bot gunner takes dense shells only against armour")
	FabGear.person_sits(s, s.seat_of[g], 901, arena)
	_check(not FabGear.armed(s, g) and FabGear.dense(s, g) > 0, "a person who sits down starts on normal shells")
	var ctl = arena.controller
	ctl.plates.say("%sJ for dense, 2 left" % FabGear.SITS, TopPlates.rank_of(FabGear.SITS), 0.0, false)
	var stood: bool = ctl.plates.now.get("text", "").begins_with(FabGear.SITS) or ctl.plates.waiting.any(func(e): return e.text.begins_with(FabGear.SITS))
	FabGear.switch_seat(s, s.seat_of[g])
	arena._shells_switched(s.ship_id, FabGear.pack(s), multiplayer.get_unique_id())
	_check(stood and not ctl.plates.now.get("text", "").begins_with(FabGear.SITS) and not ctl.plates.waiting.any(func(e): return e.text.begins_with(FabGear.SITS)),
		"the line about the key goes the moment the shells are switched")
	ctl.plates.aside = {"text": FabGear.SITS + "J for dense, 2 left", "until": INF}   # where "YOU ARE: GUNNER 1" sends it in a match
	arena._shells_switched(s.ship_id, FabGear.pack(s), multiplayer.get_unique_id())
	_check(ctl.plates.aside.is_empty(), "it goes from the key row too")
	while FabGear.spend(s, g):
		pass
	# Through bare armour into what is behind; a plate stops it like any shell.
	var w: Dictionary = Defs.WEAPONS.cannon
	var front := -1
	var behind := -1
	for k in armour:
		var q: int = s.cell_owner.get(s.cells[k] + Vector3i(0, 0, 1), -1)
		if k != i and q >= 0 and Defs.family(s.types[q]) != "armor" and not s.ghost[q] and s.sizes[k] == Vector3i.ONE:
			front = k
			behind = q
			break
	var dir: Vector3 = s.global_basis * Vector3(0, 0, 1)
	var was: float = s.hp[behind]
	var plain: Array = Gunnery.pierce_hit(s, front, Vector3.ZERO, dir, w, arena)
	var splash: float = was - s.hp[behind]
	s.hp[front] = s.max_hp[front]
	s.hp[behind] = s.max_hp[behind]
	var dense: Array = Gunnery.pierce_hit(s, front, Vector3.ZERO, dir, w, arena, true)
	s.hp[front] = s.max_hp[front]
	s.hp[behind] = s.max_hp[behind]
	w = w.duplicate()
	w.damage = 100000.0
	w.splash = 0.0
	Gunnery.pierce_hit(s, front, Vector3.ZERO, dir, w, arena, true)
	var half: float = s.hp[behind] / s.max_hp[behind]
	w = Defs.WEAPONS.cannon
	s.hp[front] = s.max_hp[front]
	s.hp[behind] = s.max_hp[behind]
	FabGear.fit(s, front)
	var stopped: Array = Gunnery.pierce_hit(s, front, Vector3.ZERO, dir, w, arena, true)
	_check(plain.size() == 1 and dense.size() >= 2 and dense[1][0] == behind and stopped.size() == 1 and absf(half - 0.5) < 0.01, "a dense shell passes bare armour (%s behind it took %d, a normal shell %d), a plate stops it, and no shell takes more than half a room" % [s.types[behind], int(dense[1][1]) if dense.size() > 1 else 0, int(splash)])
	s._hurt(i, 1000.0, arena)
	FabGear.step(s)
	_check(not FabGear.plated(s, i) and s.max_hp[i] == hp0, "a block that breaks loses its plate")
	var front0: float = s.max_hp[front] / 2.0   # it carries a plate now
	FabGear.unpack(s, [])
	FabGear.unpack(s, sent)
	_check(FabGear.plated(s, i) and s.max_hp[i] == hp0 * 2.0 and not FabGear.plated(s, front) and s.max_hp[front] == front0, "a player who joins late sees the same plates")
	arena.crew.erase(901)
	st.store(s.ship_id).clear()
	s.alive = false
	arena.ships.erase(s.ship_id)
	s.queue_free()
	var alone: Dictionary = FabShots.design()
	var warns := func(d: Dictionary) -> bool: return DesignLib.check(d).issues.any(func(it): return it.kind == "fab_alone")
	var fine: bool = not warns.call(alone)
	alone.cells = alone.cells.filter(func(e): return Defs.family(e[0]) != "cargo")
	_check(fine and warns.call(alone), "the builder warns of a fabricator with no storage room beside it")


## The antimatter warhead: made in the fabricator and carried to a large
## launcher, or bought at the dock; what it costs to own one.
func _warhead_checks() -> void:
	var F := Fabricator
	var W := WarheadDock
	var I := preload("res://scripts/interior/interior.gd")
	var st := Storage.current
	var had := [Net.settings.get("fabricator", true), Net.settings.get("warhead", true)]
	var b: Node = econ.team_bases(0)[0]
	var bank: Dictionary = st.store(b.ship_id).duplicate()
	var s = arena.ships[arena.spawn_design(0, "Fabricator test", b.global_position + Vector3(0, 900, 0), 0.0, 0, FabShots.design())]
	var i: int = s.types.find(F.PART)
	Net.settings["warhead"] = false
	_check(F.room(s, i, W.MATTER) == 0 and F.line(s, i, W.MATTER) == "Antimatter: sell it at an Exchange", "without its switch nobody hears of the warhead (%s)" % F.line(s, i, W.MATTER))
	Net.settings["warhead"] = true
	_check(F.room(s, i, W.MATTER) == 0, "the fabricator makes no antimatter warheads by itself, a dock sells them")
	Net.settings["fabricator_warhead"] = true
	# Made: 2 antimatter, 40 Ferrite, 30 s.
	st.store(s.ship_id).clear()
	st.put(s, "ferrite", 40)
	var said := [F.line(s, i, W.MATTER)] + F.strange_lines(s, i, W.MATTER)
	F.bring(s, i, W.MATTER, 2)
	for k in 310:
		F.step(econ, s, 0.1)
	said.append(F.line(s, i))
	var spot: Vector3 = I.tile_center(FabShots.ROOM[2])
	var c := {"team": 0, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	arena.crew[903] = c
	var took: bool = I.use_action(s, spot, c, arena.crew, 903).get("do", "") == "econ_take" and st.pick_up(903, s, i)
	_check(took and st.item_of(903) == {"kind": W.ITEM, "n": 1.0} and st.count(s, "ferrite") == 0.0 and said[0] == "Antimatter warhead: 2 Antimatter and 40 Ferrite"
		and said[3] == W.DANGER and said[4] == "Antimatter warhead ready: take it", "2 antimatter + 40 Ferrite make one antimatter warhead (%s)" % [said])
	# Carried into a large launcher, and into nothing else.
	var gun = arena.ships[arena.spawn_design(0, "Watchtower", b.global_position + Vector3(0, 1500, 0), 0.0)]
	var l: int = gun.types.find(Warhead.LAUNCHER)
	_check(l >= 0, "a Watchtower has a large launcher")
	var takers := range(gun.types.size()).filter(func(k): return Defs.family(gun.types[k]) != "cargo" and I._takes(gun, k, Defs.family(gun.types[k]), W.ITEM))
	var only: bool = takers.all(func(k): return gun.types[k] == Warhead.LAUNCHER)
	var put: bool = st.put_down(903, gun, l)
	_check(only and put and st.item_of(903).is_empty() and Warhead.loaded(gun, l) and not I._takes(gun, l, "rocket", W.ITEM) and not Warhead.armed(gun, l), "it goes by hand into a large launcher, one at a time, and nowhere else (%d takers)" % takers.size())
	# A base makes none by itself and docking leaves the antimatter aboard.
	var home = arena.ships[arena.spawn_design(0, "Fabricator test", b.global_position + Vector3(0, 2100, 0), 0.0, 0, FabShots.design(true))]
	st.store(home.ship_id).clear()
	st.put(home, W.MATTER, 2)
	st.put(home, "ferrite", 80)
	for k in 320:
		F.step(econ, home, 0.1)
	_check(st.count(home, W.MATTER) == 2.0 and st.count(home, W.ITEM) == 0.0, "a base makes none unasked")
	# A destroyed room with one inside goes off: counted by the log.
	st.store(home.ship_id).clear()
	st.put(home, W.ITEM, 1)
	W.watch(home, arena)
	var rooms: Array = home.get_meta("war_rooms", []).duplicate()
	var bangs: int = W.went_off
	home.hp[rooms[0]] = 0.0
	W.watch(home, arena)
	W.watch(home, arena)
	_check(rooms.size() == 1 and W.went_off == bangs + 1 and st.count(home, W.ITEM) == 0.0, "a storage room destroyed with one inside goes off, once (%d)" % (W.went_off - bangs))
	F.bring(s, i, W.MATTER, 2)
	F.bring(s, i, "ferrite", 40)
	F.step(econ, s, 0.1)
	s.hp[i] = 0.0
	F.step(econ, s, 0.1)
	_check(W.went_off == bangs + 2, "a fabricator destroyed while it makes one goes off")
	# Sold with the fabricator off, and no word leads there.
	Net.settings["fabricator"] = had[0]
	# Bought: 60 s docked, one at a time, money back when he leaves.
	Warhead._mark(gun, "warhead", l, false)
	var seat: String = gun.seat_of[l]
	econ.set_materials(b, {"ferrite": 700, "volatiles": 100})
	_check(not econ.war.press(gun, seat, 1) and W.lines(gun, "helm", econ.war.snapshot(), econ.team_refined(0)).is_empty(), "away from the dock the key keeps its old meaning")
	gun.global_position = b.global_position + Vector3(0, b.radius + 40.0, 0)
	var words := [W.lines(gun, seat, econ.war.snapshot(), econ.team_refined(0))[0][0]]
	var refused: bool = econ.war.press(gun, seat, 1) and econ.war.orders.is_empty()
	econ.set_materials(b, {"ferrite": 900, "volatiles": 300})
	words.append(W.lines(gun, seat, econ.war.snapshot(), econ.team_refined(0))[0][0])
	econ.war.press(gun, seat, 1)
	econ.war.step(20.0)
	words.append(W.lines(gun, seat, econ.war.snapshot(), econ.team_refined(0))[0][0])
	var paid: bool = st.count(b, "ferrite") == 300.0 and st.count(b, "volatiles") == 100.0
	gun.global_position += Vector3(0, 3000, 0)
	econ.war.step(0.1)
	var back: bool = st.count(b, "ferrite") == 900.0 and st.count(b, "volatiles") == 300.0 and econ.war.orders.is_empty()
	gun.global_position -= Vector3(0, 3000, 0)
	econ.war.press(gun, seat, 1)
	econ.war.press(gun, seat, 1)
	back = back and st.count(b, "ferrite") == 900.0 and econ.war.orders.is_empty()
	_check(refused and paid and back, "1,000 value is taken at once and comes back when he leaves or presses again")
	econ.war.press(gun, seat, 1)
	econ.war.step(59.0)
	var early: bool = Warhead.loaded(gun, l)
	econ.war.step(1.1)
	var second = arena.ships[arena.spawn_design(0, "Watchtower", b.global_position + Vector3(b.radius + 60.0, 0, 0), 0.0)]
	econ.set_materials(b, {"ferrite": 900, "volatiles": 300})
	econ.war.press(second, seat, 1)
	words.append(W.lines(second, seat, econ.war.snapshot(), econ.team_refined(0))[0][0])
	var one: bool = econ.war.orders.is_empty() and not early and Warhead.loaded(gun, l)
	Warhead._mark(gun, "warhead", l, false)   # it has flown
	econ.war.step(0.1)
	econ.war.press(second, seat, 1)
	_check(one and econ.war.orders.has(0), "one bought warhead per team: the next after it has flown")
	# Under a roof: no sale, no loading by hand, and the reason in words.
	econ.war.orders.clear()
	second.set_meta("roofed", {"n": second.types.size(), l: true})
	var why: Array = W.lines(second, seat, econ.war.snapshot(), econ.team_refined(0))
	_check(not econ.war.press(second, seat, 1) and econ.war.orders.is_empty() and why.size() == 1 and why[0][0] == W.ROOF and not I._takes(second, l, "rocket", W.ITEM)
		and not Warhead.covered(gun, l), "a launcher under a roof takes none and the dock says why (%s)" % [why])
	print("[econ] warhead lines: ", words)
	var all: String = " ".join(words + why[0].slice(0, 1) + [W.CARD, W.CARD2, W.DANGER, Keybinds.title("shells")]).to_lower()
	_check(F.on() or not (all.contains("fabricat") or all.contains("craft") or all.contains("make")), "with the fabricator off no word at the dock names it")
	var ranger := EconDefs.design_value(DesignLib.get_design("Ranger"))
	var price := EconDefs.value_of(W.cost())
	Net.settings["warhead_price"] = 1.5
	_check(absf(price - ranger) <= 100.0 and EconDefs.value_of(W.cost()) == price * 1.5 and econ.war.snapshot().cost == W.cost(), "it costs about what a Ranger does, and the knob moves it (%d, a Ranger %d)" % [price, ranger])
	Net.settings.erase("warhead_price")
	_check(words[0] == "ANTIMATTER WARHEAD: 200 short" and words[1].ends_with("ANTIMATTER WARHEAD") and words[2].begins_with("ANTIMATTER WARHEAD in 40 s") and words[3].contains("your team has one"), "the dock says price, time and why not")
	arena.crew.erase(903)
	econ.war.orders.clear()
	st.stores[b.ship_id] = bank
	for g in [s, gun, home, second]:
		st.store(g.ship_id).clear()
		g.alive = false
		arena.ships.erase(g.ship_id)
		g.queue_free()
	Net.settings["fabricator"] = had[0]
	Net.settings["warhead"] = had[1]
	Net.settings.erase("fabricator_warhead")


## Strange matter in the fabricator: warned first, one switch, one load at a
## time, never used by a base unasked, and dangerous when the room is lost.
func _strange_checks() -> void:
	var F := Fabricator
	var st := Storage.current
	var S := F.STRANGE
	var b: Node = econ.team_bases(0)[0]
	var s = arena.ships[arena.spawn_design(0, "Fabricator test", b.global_position + Vector3(0, 900, 0), 0.0, 0, FabShots.design())]
	var i: int = s.types.find(F.PART)
	st.store(s.ship_id).clear()
	st.put(s, "ferrite", 200)
	var run := func(ship: Node, secs: float) -> void:
		for k in int(secs * 10.0):
			F.step(econ, ship, 0.1)
	var bare_ship: bool = s.shield_hp <= 0.0
	var rows = preload("res://scripts/clarity/walk_hud.gd")
	var before := [F.line(s, i, S)] + F.strange_lines(s, i, S)
	if bare_ship:
		_check(before[1] == F.NO_SHIELD and rows.is_warning_row(before[1]) and rows.warnings_first([["E", "x"], ["", F.NO_SHIELD]])[0][1] == F.NO_SHIELD,
			"without a shield the machine warns first, on the amber plate")
		before.remove_at(1)
	var quiet: bool = F.strange_lines(s, i, "neutronium").is_empty() and F.strange_lines(s, i).is_empty()
	_check(quiet and before[0] == "Strange warhead: 3 Strange matter and 30 Ferrite" and "make a Strange seed instead (6 and 100 Ferrite)" in before[1] and "strangelets" in before[2] and before.size() == 3,
		"before strange matter is loaded the machine says what it makes, the other use and the danger (%s)" % " / ".join(before))
	var took: int = F.bring(s, i, S, 9)
	var open: int = F.strange_in(s)
	run.call(s, 1.0)
	var busy: bool = not F.switch(s, i) and F.strange_in(s) == 3
	run.call(s, 30.0)
	var closed: bool = F.strange_in(s) == 0 and F.holds_strange(F.state(s, i))
	var still: bool = not F.switch(s, i)
	var line: String = F.line(s, i)
	_check(took == 3 and open == 3 and busy and closed and still and line == "Strange warhead ready: take it", "the tray takes one load, the switch waits until the warhead is out")
	var got: int = F.fetch(s, i, FabGear.WARHEAD, 1)
	var sw: bool = F.switch(s, i)
	var six: int = F.bring(s, i, S, 9)
	run.call(s, 31.0)
	var seed_out: bool = F.ready(s, i) == FabGear.SEED and st.count(s, "ferrite") == 70.0 and F.fetch(s, i, FabGear.SEED, 1) == 1
	_check(got == 1 and sw and six == 6 and seed_out, "switched, 6 strange matter and 100 Ferrite make a seed")
	# Into the launcher and the used seeder.
	var bare: Dictionary = FabShots.design()
	bare.cells = bare.cells.duplicate(true)
	var l = arena.ships[arena.spawn_design(0, "Strange test", b.global_position + Vector3(0, 1200, 0), 0.0, 0,
		{"name": "Strange test", "cells": bare.cells + [["strange_launcher", -1, 1, -1, "", "", 0, false], ["strange_seeder", 1, 1, 0, "", "", 0, false]]})]
	var li: int = l.types.find("strange_launcher")
	var se: int = l.types.find("strange_seeder")
	l.store[li] = 0.0
	var crew := {"team": 0, "ship": 0, "seat": "", "walk": l.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {"kind": FabGear.WARHEAD, "n": 1}}
	arena.crew[901] = crew
	var in1: bool = st.put_down(901, l, li) and l.store[li] == 1.0 and not FabGear.takes(l, li, FabGear.WARHEAD)
	crew["item"] = {"kind": FabGear.SEED, "n": 1}
	var no: bool = not st.put_down(901, l, se)
	FabGear.set_seedless(l, se, true)
	var sent: Array = FabGear.pack(l)
	var in2: bool = st.put_down(901, l, se) and not FabGear.seedless(l, se)
	FabGear.unpack(l, sent)
	var late: bool = FabGear.seedless(l, se)
	FabGear.unpack(l, [])
	_check(in1 and no and in2 and late and not FabGear.seedless(l, se), "a warhead goes into an empty launcher, a seed only into a used seeder, late joiners see it")
	_seed_test(l, se)
	arena.crew.erase(901)
	# Lost with the room: a strangelet cloud at that place.
	F.bring(s, i, S, 1)
	var clouds: int = arena.strange_clouds.size()
	s.hp[i] = 0.0
	F.step(econ, s, 0.1)
	_check(arena.strange_clouds.size() == clouds + 1 and F.strange_in(s) == 0, "the room destroyed with strange matter inside leaves a strangelet cloud")
	arena.strange_clouds.clear()
	# A base keeps its strange matter until somebody carries it.
	var base = arena.ships[arena.spawn_design(0, "Fabricator base", b.global_position + Vector3(0, 1500, 0), 0.0, 0, FabShots.design(true))]
	st.store(base.ship_id).clear()
	st.put(base, S, 4)
	st.put(base, "ferrite", 60)
	run.call(base, 40.0)
	_check(st.count(base, S) == 4.0 and st.count(base, FabGear.WARHEAD) == 0.0, "a base never uses strange matter by itself")
	for x in [s, l, base]:
		st.store(x.ship_id).clear()
		x.alive = false
		arena.ships.erase(x.ship_id)
		x.queue_free()


## Buying a crew drone: at your base only, paid once, never more than there are
## stations, and its worth is in the ship's wreck.
## A grinder held against a wreck: three times a mining laser, into the hold,
## without a collector; nothing while it is away from it.
func _grinder_checks() -> void:
	var b: Node = econ.team_bases(0)[0]
	var s = arena.ships[arena.spawn_design(0, "Gleaner@mining>grinder@collector>hull", b.global_position + Vector3(0, b.radius + 4000.0, 0), 0.0)]
	s.online.fill(1)
	s.hook_on = ""
	var i: int = s.types.find("grinder")
	var had := EconDefs.value_of(Storage.current.store(s.ship_id))
	var mouth: Vector3 = s.global_transform * Grinder.mouth(s, i)
	var w: int = econ.add_wreck(mouth - s.global_basis.z * 60.0, 10.0, {"ferrite": 800.0}, 1, null, false, [], Basis.IDENTITY, econ.sys_of(s))
	for f in 120:
		Grinder.step(s, 1.0 / 60.0, arena)
	var idle: bool = is_equal_approx(econ.wrecks[w].pool.ferrite, 800.0)
	econ.wrecks[w].pos = mouth - s.global_basis.z * 12.0
	for f in 1800:
		Grinder.step(s, 1.0 / 60.0, arena)
	var meal: Dictionary = Grinder.meal(s, arena)
	var took: float = (800.0 - econ.wrecks[w].pool.ferrite) * EconDefs.MATERIALS.ferrite.value
	var due: float = EconDefs.MINING_VALUE_PER_S * econ.gather_mult() * Grinder.RATE * 30.0
	var got := EconDefs.value_of(Storage.current.store(s.ship_id)) - had
	_check(i >= 0 and idle and absf(took - minf(due, 800.0 * EconDefs.MATERIALS.ferrite.value)) < due * 0.1 and got > 0.0, "a grinder on a wreck takes %d value in 30 s (a mining laser %d), %d of it is in the hold" % [took, due / Grinder.RATE, got])
	_check(782.0 / (due / 30.0) > 60.0 and 782.0 / (due / 30.0) < 90.0, "a Ranger's wreck is gone in %d s" % roundi(782.0 / (due / 30.0)))
	_check(absf(float(meal.get("left", -1.0)) - econ.wrecks[w].pool.ferrite / 800.0) < 0.02 and absf(EconDefs.value_of(meal.get("hold", {})) - got) < maxf(1.0, got * 0.05), "its pilot can read what is left (%d %%, %d s) and what is in the hold (%d)" % [roundi(float(meal.get("left", 0.0)) * 100.0), roundi(float(meal.get("secs", 0.0))), roundi(EconDefs.value_of(meal.get("hold", {})))])
	econ.wrecks.erase(w)
	b.wreck = 40.0
	var b_at: Vector3 = b.global_position
	b.global_position = s.global_transform * Grinder.mouth(s, i) - s.global_basis.z * (b.radius + 5.0)
	_check(Grinder.meal(s, arena).get("hot", 0.0) == 40.0, "a wreck still hot says for how long")
	b.wreck = -1.0
	b.global_position = b_at
	arena.ships.erase(s.ship_id)
	s.queue_free()


## One rule for goods aboard (Economy.let_out), and the pirate nest's stash.
func _let_out_checks(s: Node) -> void:
	var before: Array = econ.drift.items.keys()
	var fresh := func() -> Dictionary:
		var sum := {}
		for d in econ.drift.items.keys():
			if not d in before:
				var it: Dictionary = econ.drift.items[d]
				sum[it.kind] = sum.get(it.kind, 0.0) + it.n
				sum["pieces"] = sum.get("pieces", 0) + 1
				sum["life"] = minf(sum.get("life", INF), it.born + EconDefs.PICKUP_LIFE - econ.time)
				econ.drift.remove(d)
		return sum
	econ.clear_materials(s)
	Storage.current.put(s, "exotics", 8.0)
	Storage.current.put(s, "ferrite", 55.0)
	var w: int = econ.on_ship_destroyed(s, false)
	var got: Dictionary = fresh.call()
	econ.wrecks.erase(w)
	_check(got.get("exotics", 0.0) == 8.0 and absf(got.get("ferrite", 0.0) - 55.0) < 0.01 and got.life > EconDefs.WRECK_LIFE - 1.0 and Storage.current.store(s.ship_id).is_empty(),
		"a ship dies: its rare matter and its Ferrite drift out whole, as long as the wreck lasts %s" % [got])
	var Pir: GDScript = load("res://scripts/match/pirates.gd")
	var pir: Node = Pir.new()
	pir.arena = arena
	var kinds := {}
	var full := true
	var value := Vector2(INF, 0)
	var nest = arena.ships[arena.spawn_ship_at(Pir.PIRATE_TEAM, Pir.NEST_NAME, Pir.nest_design(), s.global_position + Vector3(0, 900, 0), 0.0, econ.sys_of(s))]
	for k in 12:
		econ.clear_materials(nest)
		for kind in Items.RARE:
			Storage.current.take(nest, kind, 1e9)
		pir._fill(nest, 5, 1, Vector3(k * 1000.0, 0, 0))
		var hold: Dictionary = Storage.current.store(nest.ship_id)
		var v := 0.0
		for kind: String in hold:
			v += hold[kind] * float(Items.KINDS[kind].value)
			if kind != "volatiles":
				kinds[kind] = true
		value = Vector2(minf(value.x, v), maxf(value.y, v))
		full = full and hold.size() == 2 and Storage.current.squares_used(nest) == 8
	_check(full and kinds.size() == 3 and value == Vector2(560, 800), "a pirate nest: both storage rooms full, one of rare matter %s, worth %d to %d" % [kinds.keys(), value.x, value.y])
	var hold: Dictionary = Storage.current.store(nest.ship_id).duplicate()
	pir._info[nest.ship_id] = {"mode": "nest", "home": Vector3.ZERO, "dest": Vector3.ZERO, "system": 1}
	pir._info[s.ship_id] = {"mode": "guard", "home": Vector3.ZERO, "dest": Vector3.ZERO, "system": 1}
	var says: String = Pir.nest_words(pir.nests()[0])
	pir._info.erase(s.ship_id)
	var alone: String = Pir.nest_words(pir.nests()[0])
	var nest_wreck: int = econ.on_ship_destroyed(nest, false)
	var scrap: Dictionary = econ.wrecks[nest_wreck].pool
	_check(absf(scrap.get("ferrite", 0.0) - Pir.NEST_SCRAP.ferrite) < 1.0 and absf(scrap.get("volatiles", 0.0) - Pir.NEST_SCRAP.volatiles) < 1.0,
		"a nest's wreck is worth what it always was, dear guns or not %s" % scrap)
	econ.wrecks.erase(nest_wreck)
	got = fresh.call()
	var bare: String = Pir.nest_words(pir.nests()[0])
	nest.alive = false
	_check(says.begins_with("Holds 160 Volatiles, ") and says.ends_with(". One guard.") and alone.ends_with(". No guards.") and bare == "Heavy guns: three to the front, one behind. No guards." and pir.nests().is_empty(),
		"the map's line is true or absent: '%s' '%s' '%s'" % [says, alone, bare])
	_check(hold.keys().all(func(k2): return absf(got.get(k2, 0.0) - hold[k2]) < 0.01) and got.pieces <= 16, "the nest dies: all of it drifts out, in %d pieces" % got.pieces)
	arena.ships.erase(nest.ship_id)
	nest.queue_free()
	pir.free()


## In a fight at your own dock from one ship into the other, never faster than on
## foot through the Outpost, never with a boarder aboard, none away from the dock
## (vision, 29 Dec).
func _over_checks(base: Node) -> void:
	var out: Vector3 = base.global_basis.y * (base.radius + 30.0)
	var two := []
	for n in ["Tandem", "Ranger"]:
		two.append(arena.ships[arena.spawn_design(0, n, base.global_position + out + base.global_basis.x * 40.0 * two.size(), 0.0, 0, {}, int(base.system))])
	var fight := func(on: bool) -> void:
		for s in two:
			s.set_meta("foe_hit_t", Defs.game_time() if on else -100.0)
	var keep: Dictionary = arena.crew[1].duplicate(true)
	var past: float = arena._change_t
	var sit := func() -> void:
		arena._put_in_seat(1, two[0].ship_id, "helm")
		arena.crew[1]["hold"] = 0.0
		arena.crew[1].erase("over")
	var at := func() -> int: return maxi(int(arena.crew[1].ship), int(arena.crew[1].walk))
	var ask := func() -> void: arena.request_seat.rpc_id(1, two[1].ship_id, "helm")
	var wait := func(secs: float) -> void:
		for k in roundi(secs * 2.0):
			fight.call(true)
			Respawn._step_change(arena, 0.5)
	sit.call()
	fight.call(true)
	ask.call()
	_check(at.call() == base.ship_id and int(arena.crew[1].ship) == 0, "at the dock in a fight: out of the ship, on foot in the Outpost (%s)" % [arena.crew[1]])
	wait.call(Respawn.CHANGE_COOL - 1.0)
	_check(at.call() == base.ship_id, "a second before the time is up they are still in the Outpost")
	wait.call(1.5)
	_check(int(arena.crew[1].ship) == two[1].ship_id and arena.crew[1].seat == "helm" and not arena.crew[1].has("over"), "after %d s they fly the other ship (%s)" % [Respawn.CHANGE_COOL, arena.crew[1]])
	_check(two[0].alive and not arena.seat_taken(two[0].ship_id, "helm"), "the ship they left stays, empty")
	# A boarder aboard either one, before the press or while on the way.
	for k in 2:
		sit.call()
		arena.crew[991] = {"team": 1, "ship": 0, "seat": "", "walk": two[k].ship_id, "hp": 100.0, "dead": 0.0, "carry": 0}
		fight.call(true)
		ask.call()
		var o := Respawn.change(arena, 1, two[1])
		_check(at.call() == two[0].ship_id and o.st == ["boarder_here", "boarder_there"][k] and "Shoot them" in Respawn.change_line(o, two[1]), "a boarder aboard %s: refused, and told what works (%s)" % [["the ship they are in", "the other"][k], Respawn.change_line(o, two[1])])
		arena.crew.erase(991)
	sit.call()
	fight.call(true)
	ask.call()
	wait.call(3.0)
	arena.crew[991] = {"team": 1, "ship": 0, "seat": "", "walk": two[1].ship_id, "hp": 100.0, "dead": 0.0, "carry": 0}
	wait.call(8.0)
	_check(at.call() == base.ship_id and not arena.crew[1].has("over"), "a boarder on the way: they stay in the Outpost")
	arena.crew.erase(991)
	# Whoever takes a gun of the Outpost has thought better of it.
	sit.call()
	fight.call(true)
	ask.call()
	wait.call(2.0)
	var gun: Array = Array(base.seats()).filter(func(q: String) -> bool: return q.begins_with("gun"))
	if not gun.is_empty():
		arena._put_in_seat(1, base.ship_id, gun[0])
		wait.call(10.0)
		_check(int(arena.crew[1].ship) == base.ship_id, "at a gun of the Outpost they stay there")
	# So has whoever walks somewhere else; a step on the spot does not count.
	for far: float in [1.0, 5.0]:
		sit.call()
		fight.call(true)
		ask.call()
		wait.call(3.0)
		if arena.avatar_pos.has(1):
			arena.avatar_pos[1][1] += Vector3(far, 0, 0)
		wait.call(8.0)
		_check((int(arena.crew[1].ship) == two[1].ship_id) == (far < 3.0) and not arena.crew[1].has("over"), "%d m on foot while on the way: %s" % [far, "they still change" if far < 3.0 else "called off, they stay"])
	# The dock's arm: a part just shot down waits, one that is only hurt goes first.
	var s2: Node = two[1]
	var arm: Array = [0, 1]
	var was_hp := [s2.hp[0], s2.hp[1]]
	s2.set_module_hp(arm[1], s2.max_hp[arm[1]] * 0.5)
	s2.set_module_hp(arm[0], 0.0)
	var first := MatchRules.arm_part(s2)
	s2.broke_at[arm[0]] = Defs.game_time() - MatchRules.BROKEN_WAITS - 1.0
	_check(first == [arm[1]] and MatchRules.arm_part(s2) == [arm[0]], "the dock's arm leaves a part alone that was just shot down (%s), later it is first again (%s)" % [first, MatchRules.arm_part(s2)])
	for k in 2:
		s2.set_module_hp(arm[k], was_hp[k])
	# Put back by the arm and broken again at once: nobody in its room is hurt. Later it hurts as ever.
	var floor_at := Vector3i(-999, 0, 0)
	for t: Vector3i in ShipInterior.tiles(s2):
		if s2.cell_owner.has(t) and ShipInterior.walkable(s2, t) and s2.hp[s2.cell_owner[t]] > 0.0 and not ShipInterior.is_structure(s2.types[s2.cell_owner[t]]):
			floor_at = t
			break
	var room: int = s2.cell_owner.get(floor_at, -1)
	_check(room >= 0, "a part with a floor to stand on, for the arm's check")
	if room >= 0:
		var was: Dictionary = arena.crew[1].duplicate(true)
		var was_at: Variant = arena.avatar_pos.get(1)
		var full: float = s2.hp[room]
		var hurt := []
		for late in [false, true]:
			s2.set_module_hp(room, 0.0)
			s2.broke_at[room] = Defs.game_time() - MatchRules.BROKEN_WAITS - 1.0
			for k in 40:   # the arm takes the worst part first: until it is this one's turn
				if s2.hp[room] <= 0.0:
					MatchRules.arm_mends(s2, 10.0)
			var back: bool = s2.hp[room] > 0.0
			if late:
				s2.arm_raised[room] = Defs.game_time() - MatchRules.BROKEN_WAITS - 1.0
			arena.crew[1].merge({"walk": s2.ship_id, "hp": 100.0, "dead": 0.0}, true)
			arena.crew[1].erase("covered")
			arena.avatar_pos[1] = [s2.ship_id, ShipInterior.tile_center(floor_at), 0.0, ""]
			s2.set_module_hp(room, 0.0)
			arena.crew_impact(s2, room)
			hurt.append([back, 100.0 - float(arena.crew[1].hp)])
		_check(hurt == [[true, 0.0], [true, Defs.CREW_IMPACT_DAMAGE]], "a part the arm has just put back breaks again and hurts nobody, later it does: %s" % [hurt])
		s2.set_module_hp(room, full)
		s2.arm_raised.clear()
		arena.crew[1] = was
		if was_at == null:
			arena.avatar_pos.erase(1)
		else:
			arena.avatar_pos[1] = was_at
	# Away from the dock nothing changes.
	for k in 2:
		sit.call()
		var was: Vector3 = two[k].global_position
		two[k].global_position += out.normalized() * 3000.0
		fight.call(true)
		ask.call()
		var o := Respawn.change(arena, 1, two[1])
		_check(at.call() == two[0].ship_id and o.st == "you_fight" and "Dock" in Respawn.change_line(o, two[1]), "%s is not docked: refused, and told what works (%s)" % [["their ship", "the other"][k], Respawn.change_line(o, two[1])])
		two[k].global_position = was
	fight.call(false)
	arena.crew[1] = keep
	arena._change_t = past
	for s in two:
		arena.ships.erase(s.ship_id)
		s.queue_free()


## TAKE A SHIP at the yard: seven ships and four rows hid the one just paid for (QA, 28 Dec).
func _take_checks(base: Node) -> void:
	var made := []
	for kind in ["Mosquito", "Mosquito", "Dart", "Ranger", "Vanguard", "Vanguard"]:
		made.append(arena.spawn_design(0, kind, base.global_position + Vector3(0, 5000, 200.0 * made.size()), 0.0))
	Net.players[78] = "Mara"
	arena.crew[78] = {"team": 0, "ship": made[5], "seat": "helm", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0}
	var rows: Array = preload("res://scripts/economy/shipyard_panel.gd").take_rows(arena, 0, 0, [made[0], made[1]])
	var at := func(id: int) -> int:
		for k in rows.size():
			if id in rows[k].ids:
				return k
		return -1
	var spares: Dictionary = rows[at.call(made[0])]
	_check(at.call(made[5]) == 0 and rows[0].text.ends_with("with Mara") and rows[0].seat != "helm",
		"a seat beside somebody stands first at the yard")
	_check(at.call(made[4]) < at.call(made[3]) and at.call(made[3]) < at.call(made[2]) and at.call(made[2]) < at.call(made[0])
		and spares.ids.has(made[1]) and spares.parked and made.slice(0, 5).all(func(id): return at.call(id) >= 0),
		"every ship to take is listed, the dearest first, spares last and in one row (%s)" % [rows.map(func(q): return "%s x%d" % [q.text, q.ids.size()])])
	# Launched early, a ship can still leave the system.
	var stuck := []
	for n in DesignLib.names():
		var cells: Array = DesignLib.get_design(n).cells
		if DesignLib.is_preset(n) and cells.any(func(c): return str(c[0]).begins_with("jump")) \
				and not econ._bill_parts(DesignLib.get_design(n)).any(func(p): return p[0] >= 0 and p[2] and str(cells[p[0]][0]).begins_with("jump")):
			stuck.append(n)
	_check(stuck.is_empty(), "every preset launched early has its jump drive (%s)" % [stuck])
	# Two friends at one yard: the queue says whose ship is on the frame.
	var me := multiplayer.get_unique_id()
	var had: bool = Net.players.has(me)
	if not had:
		Net.players[me] = "Test"
	var two := {78: {"team": 0}, me: {"team": 0}}
	var panel := preload("res://scripts/economy/shipyard_panel.gd")
	_check(panel.ordered_by(two, 78, 0, me) == " for Mara" and panel.ordered_by(two, me, 0, me) == " for you"
		and panel.ordered_by({me: {"team": 0}}, me, 0, me) == "" and panel.ordered_by(two, -1, 0, me) == "",
		"the print queue names who ordered a ship once two people share the yard")
	if not had:
		Net.players.erase(me)
	# A finished order of mine stays in the queue until somebody sits at its helm.
	var mine_ready: Dictionary = {made[1]: me, made[0]: 78, -5: me}
	_check(panel.ready_ships(arena, mine_ready, me) == [made[1]] and panel.ready_words("Gleaner") == "GLEANER IS READY",
		"the queue keeps my finished ship, not a friend's and not a lost one")
	# The view travels in parts: all of it to begin with, then only what changed.
	var whole: Dictionary = econ._snapshot()
	econ._view_told.clear()
	econ._view_all = econ.time
	var first: Dictionary = econ.view_part(whole)
	var next: Dictionary = whole.duplicate()
	next["t"] = -1.0
	var second: Dictionary = econ.view_part(next)
	econ._view_all = econ.time - econ.VIEW_ALL
	_check(first.size() == whole.size() and second.keys() == ["t"] and econ.view_part(next).size() == whole.size(),
		"other players get what changed of the economy, and all of it again every %d s (%d, %s)" % [int(econ.VIEW_ALL), first.size(), second.keys()])
	arena.crew.erase(78)
	Net.players.erase(78)
	for id in made:
		var s = arena.ships[id]
		s.alive = false
		arena.ships.erase(id)
		s.queue_free()


func _crew_drone_checks() -> void:
	var b: Node = econ.team_bases(0)[0]
	var keep: Dictionary = Storage.current.store(b.ship_id).duplicate()
	var keep_crew: Dictionary = arena.crew.duplicate(true)
	var s = arena.ships[arena.spawn_design(0, "Vanguard", b.global_position + Vector3(0, b.radius + 40.0, 0), 0.0)]
	s.set_meta("crew_rule", true)
	s.set_meta("crew_start", 0)
	arena.crew[1] = {"team": 0, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	CrewDrones.step(arena, s, 0.05)
	econ.set_materials(b, {"ferrite": 1500, "volatiles": 750})
	var have := EconDefs.value_of(econ.team_refined(0))
	var at: Vector3 = s.global_position
	s.global_position += Vector3(0, 30000, 0)
	econ.request_crew_drone()
	var away: bool = s.crew_drones == 0 and econ.docked_base(s) == null
	s.global_position = at
	econ.request_crew_drone()
	var paid := have - EconDefs.value_of(econ.team_refined(0))
	_check(away and s.crew_drones == 1 and absf(paid - EconDefs.value_of(CrewDrones.cost())) < 0.1, "a crewmate is hired at the base only and costs %d value (%d aboard)" % [roundi(paid), s.crew_drones])
	for k in 12:
		econ.request_crew_drone()
	var full: bool = s.crew_drones == CrewDrones.room(s) and absf(have - EconDefs.value_of(econ.team_refined(0)) - s.crew_drones * EconDefs.value_of(CrewDrones.cost())) < 0.1
	_check(full, "no more than one a station (%d), and a refused one costs nothing" % s.crew_drones)
	s.crew_drones = 1
	econ.set_materials(b, {"ferrite": CrewDrones.cost().ferrite - 1, "volatiles": 600})
	econ.request_crew_drone()
	_check(s.crew_drones == 1, "without the material there is none")
	var w0: int = econ.on_ship_destroyed(s, false)
	var with_one: Dictionary = econ.wrecks[w0].pool.duplicate()
	s.crew_drones = 0
	var w1: int = econ.on_ship_destroyed(s, false)
	_check(with_one == econ.wrecks[w1].pool, "a crewmate is lost with the ship: nothing of the price lies in the wreck")
	_let_out_checks(s)
	Net.settings["crewmate_price"] = 0.5
	var half := EconDefs.value_of(CrewDrones.cost())
	Net.settings.erase("crewmate_price")
	_check(absf(EconDefs.value_of(CrewDrones.cost()) - 600.0) < 0.1 and absf(half - 300.0) < 0.1, "a crewmate costs a shuttle, 600; the knob halves it (%d)" % roundi(half))
	econ.wrecks.erase(w0)
	econ.wrecks.erase(w1)
	# An empty miner flies for nobody; what was paid for is there when somebody boards.
	var m = arena.ships[_ids.farmer]
	m.set_meta("crew_rule", true)
	arena.crew.clear()
	var said := []
	for n in [1, 3, 4]:
		for k in 4:
			arena.crew.erase(9950 + k)
			if k < n:
				arena.crew[9950 + k] = {"team": 0, "ship": s.ship_id, "seat": "", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
		CrewDrones.step(arena, m, 0.05)
		said.append(arena.bot_at(m, "helm"))
	arena.crew[9950].ship = m.ship_id
	CrewDrones.step(arena, m, 0.05)
	m.drones_lost = 1
	var aboard: bool = CrewDrones.on(m) and not arena.bot_at(m, "helm")
	arena.crew[9950].ship = s.ship_id
	CrewDrones.step(arena, m, 0.05)
	var left: bool = arena.bot_at(m, "helm")
	arena.crew[9950].ship = m.ship_id
	CrewDrones.step(arena, m, 0.05)
	_check(said == [false, false, false] and aboard and not left and m.drones_lost == 1, "an empty miner stays where it is %s; its bought crew is kept (%d lost)" % [said, m.drones_lost])
	m.remove_meta("crew_rule")
	CrewDrones.taken(m)
	m.remove_meta("crew_start")
	arena.crew = keep_crew
	arena.ships.erase(s.ship_id)
	s.queue_free()
	Storage.current.stores[b.ship_id] = keep


## Cosmoteer storage rules (G, 2026-12-09): one kind per square, crew
## carry one hand load. Runs on a fresh ship, then empties it again.
## The dock fills a hold with spare rounds, paid per round, and leaves the
## team its reserve; a miner's hold is left alone.
func _dock_load_checks(miner: Node) -> void:
	var b: Node = econ.team_bases(0)[0]
	var st := Storage.current
	var keep: Dictionary = st.store(b.ship_id).duplicate()
	var s = arena.ships[arena.spawn_design(0, "Vanguard", b.global_position + Vector3(0, 300, 0), 0.0)]
	st.store(s.ship_id).clear()
	var want: Dictionary = st.dock_targets(s)
	econ.set_materials(b, {"ferrite": 1500, "volatiles": 600})
	var before := EconDefs.value_of(econ.team_refined(0))
	for k in 60:
		econ._load_hold(s, 1.0)
	var got: Array = s.get_meta("dock_load")
	var paid := before - EconDefs.value_of(econ.team_refined(0))
	var worth := EconDefs.design_value(s.design)
	_check(st.count(s, "shell") == want.get("shell", 0.0) and st.count(s, "rocket") == want.get("rocket", 0.0) and absf(paid - EconDefs.value_of(got[2])) < 1.0 and paid > 0.0 and paid <= worth * EconDefs.SPARES_SHARE + 1.0,
		"the dock fills a Vanguard's hold: %s %d, ship %d" % [Economy.load_words(got)[0], int(paid), int(worth)])
	st.store(s.ship_id).clear()
	s.remove_meta("dock_load")
	econ.set_materials(b, {"ferrite": 420, "volatiles": 100})
	for k in 60:
		econ._load_hold(s, 1.0)
	var left := EconDefs.value_of(econ.team_refined(0))
	_check(left >= EconDefs.DOCK_RESERVE and left < EconDefs.DOCK_RESERVE + 30.0 and Economy.load_words(s.get_meta("dock_load"))[2], "a poor store keeps its reserve (%d left)" % int(left))
	econ._load_hold(miner, 5.0)
	_check(st.count(miner, "shell") == 0.0, "a miner's hold stays free for ore")
	# A plate pressed aboard one ship reaches the hull of another through the base.
	st.store(s.ship_id).clear()
	st.store(b.ship_id).clear()
	var forge = arena.ships[arena.spawn_design(0, "Fabricator test", b.global_position + Vector3(0, 600, 0), 0.0, 0, FabShots.design())]
	st.store(forge.ship_id).clear()
	st.put(forge, FabGear.PLATE, 6.0)
	FabGear.at_dock(forge, b, true)
	var stored: float = st.count(b, FabGear.PLATE)
	var none := FabGear.at_dock(s, b, false)
	none.merge(FabGear.at_dock(miner, b, true))
	var came := FabGear.at_dock(s, b, true)
	_check(stored == 6.0 and st.count(forge, FabGear.PLATE) == 0.0 and none.is_empty() and came == {FabGear.PLATE: FabGear.MAX_PLATES}
		and st.count(s, FabGear.PLATE) == 4.0 and st.count(b, FabGear.PLATE) == 2.0 and FabGear.at_dock(s, b, true).is_empty(),
		"plates go from the ship that made them through the base's store to one that can wear them, four and no more (%s, %d left)" % [FabGear.dock_words(came), int(st.count(b, FabGear.PLATE))])
	var said := FabGear.dock_words({"plate": 4}, {"dense_shell": 6}) + FabGear.dock_words({}, {"plate": 1}) + FabGear.dock_words({}, FabGear.waiting(s, b))
	_check(said == PackedStringArray(["4 Neutronium plates loaded from the base's store", "6 dense shells wait: no room in the hold", "1 Neutronium plate waits: no room in the hold"]),
		"the dock says what waits for want of room (%s)" % [said])
	st.take(s, FabGear.PLATE, 1.0)
	_check(FabGear.fit(s, Array(s.types).find("armor")) == 1 and FabGear.at_dock(s, b, true).is_empty(), "a plate bolted on counts as one of the four")
	st.store(b.ship_id).clear()
	forge.alive = false
	forge.destroyed.emit(forge)
	st.store(s.ship_id).clear()
	st.store(b.ship_id).clear()
	st.store(b.ship_id).merge(keep)
	arena.ships.erase(s.ship_id)
	s.queue_free()


## Every mineral a system card names can be mined, and every ore rock cut
## (found 23 Dec 2026: one ore rock in four refused the laser).
func _ore_checks() -> void:
	var dead := {}
	var named := {}
	var no_rare := []
	var home_rare := 0
	var kinds := {}
	var worth := Vector2(INF, 0.0)
	var finds := Vector2i(99, 0)
	var home_finds := 0
	var hurt := 0
	var n := 0
	for sd in range(1000, 1040):
		var g := GalaxyGen.generate(sd, {"teams": 2, "systems": 4}, 6)
		var nf := 0
		for s in g.systems:
			var here := {}
			for r in s.rocks:
				n += 1
				if Items.is_rare(str(r[2])):
					here[r[2]] = true
					home_rare += int(not s.homes.is_empty())
					var v: float = float(r[3]) * float(Items.KINDS[r[2]].value)
					if float(r[1]) > 10.0:
						worth = Vector2(minf(worth.x, v), maxf(worth.y, v))
					if r[3] != roundf(r[3]) or r[3] < 1.0:
						dead[r[2]] = 1
				elif str(r[2]) != "" and not EconDefs.MATERIALS.has(r[2]):
					dead[r[2]] = int(dead.get(r[2], 0)) + 1
			var card: Dictionary = s.info
			for m in card.common + card.uncommon + card.rare:
				if not EconDefs.MATERIALS.has(m):
					named[m] = true
			if card.rare_matter.size() != here.size():
				named["rare matter in " + s.name] = true
			for f in s.finds:
				nf += 1
				home_finds += int(not s.homes.is_empty())
				hurt += int(GalaxyGen.pocket_hurts(s, f.pos))
		finds = Vector2i(mini(finds.x, nf), maxi(finds.y, nf))
		var src := GalaxyGen.rare_sources(g)
		if src.is_empty():
			no_rare.append(sd)
		for x in src:
			kinds[x[1]] = int(kinds.get(x[1], 0)) + 1
	_check(n > 1000 and dead.is_empty() and named.is_empty(), "40 galaxies: every ore rock can be mined, the cards name what is there (%d rocks, dead %s, wrong %s)" % [n, dead, named.keys()])
	_check(no_rare.is_empty() and kinds.size() >= 3 and home_rare == 0, "each holds a really rare source, none at a home, not always the same (%s; without: %s)" % [kinds, no_rare])
	_check(worth.x >= 100.0 and worth.y <= EconDefs.RARE_ROCK_MAX + 41.0, "a rare rock past 10 m is worth %d to %d" % [int(worth.x), int(worth.y)])
	_check(finds.x >= 1 and finds.y <= GalaxyGen.FINDS[1] + 1 and home_finds == 0 and hurt == 0, "each has %d to %d finds, none at a home or where it hurts" % [finds.x, finds.y])
	var off := []
	for m in Items.RARE:
		var price := float(Items.KINDS[m].value) * Merchants.RARE_PREMIUM * Merchants.SELL_SHARE
		var said := int(str(SystemTypes.RARE_MATTER[m].line).get_slice("about ", 1))
		if absf(said - price) > price * 0.05:
			off.append("%s: %d, card %d" % [m, int(price), said])
	_check(off.is_empty(), "the rare matter lines name the real prices (%s)" % ", ".join(off))
	_rare_rock_check()


## A laser cuts a rare rock into whole pieces, all of them, as fast as Ferrite.
func _rare_rock_check() -> void:
	var a: Asteroids = econ.asteroids
	var keep: Dictionary = econ.rock_info[0].duplicate()
	var keep_rock: Array = arena.rocks[0].duplicate()
	var out := []
	for m in ["ferrite", "neutronium", "strange_matter", "pure"]:
		var pure: bool = m == "pure"   # between the homes: the same rock, its pieces come aboard refined
		if pure:
			m = "ferrite"
		arena.rocks[0][1] = 14.0
		var amount: float = GalaxyGen.rare_amount(14.0, m) if m != "ferrite" else GalaxyGen._amount(14.0, false, m, {})
		econ.rock_info[0].merge({"material": m, "amount": amount, "start": amount, "kind": "rock", "pure": pure}, true)
		a.models.erase(0)
		var mdl := a.model(0)
		var tough := 0.0
		for j in mdl.pts.size():
			if mdl.ore[j] == 1:
				tough += mdl.hp[j]
		var before: Array = econ.drift.items.keys()
		for j in mdl.pts.size():
			a._break(0, j)
		var got := 0.0
		var whole := true
		for id in econ.drift.items.keys():
			if not id in before:
				got += econ.drift.items[id].n
				whole = whole and (m == "ferrite" or econ.drift.items[id].n == roundf(econ.drift.items[id].n))
				whole = whole and econ.drift.items[id].kind == (m if m != "ferrite" or pure else "ferrite_ore")
				econ.drift.items.erase(id)
		out.append([m, amount, got, tough, whole])
	arena.rocks[0] = keep_rock
	econ.rock_info[0] = keep
	a.models.erase(0)
	var ok := true
	for o in out:
		ok = ok and o[4] and absf(o[2] - o[1]) <= o[1] * 0.15 + 0.01 and absf(o[3] / out[0][3] - 1.0) < 0.3
	_check(Items.per_square("ferrite") == 4 * Items.per_square("ferrite_ore") and Items.per_square("volatiles") == 4 * Items.per_square("volatiles_ore"),
		"four times as much of a pure rock fits, as its words say")
	_check(ok, "a rare or pure rock breaks into whole pieces and takes as long as a Ferrite one %s" % [out])


## A rough home's bigger bank must not lock the base: found 23 Dec, Ferrite took
## every storage, Volatiles had no room, and the team never printed a ship.
func _base_room_checks(b: Node) -> void:
	var st: Node = econ.store()
	var saved: Dictionary = st.store(b.ship_id).duplicate()
	econ.clear_materials(b)
	econ.bank_owed[b.team] = econ.start_bank() * 2.0
	econ._pay_bank(b)
	var first: float = EconDefs.value_of(econ.team_refined(b.team))
	_check(st.count(b, "volatiles") > 200.0 and st.count(b, "ferrite") > 600.0 and absf(first + econ.bank_owed.get(b.team, 0.0) - econ.start_bank() * 2.0) < 1.0,
		"a double starting bank brings both materials (%d now, %d owed)" % [int(first), int(econ.bank_owed.get(b.team, 0.0))])
	st.take(b, "ferrite", 500.0)
	st.take(b, "volatiles", 250.0)
	var before: float = EconDefs.value_of(econ.team_refined(b.team))
	econ._pay_bank(b)
	_check(EconDefs.value_of(econ.team_refined(b.team)) > before + 100.0, "the owed bank follows when storage frees up")
	econ.bank_owed.erase(b.team)
	econ.clear_materials(b)
	st.put(b, "ferrite", 99999.0)
	# Income that finds no room is lost, and the plate says so while it lasts.
	var said := []
	for left in [[0.0, 0.0], [0.0, 99999.0], [500.0, 0.0]]:   # Ferrite full, both full, spent
		st.take(b, "ferrite", left[0])
		st.put(b, "volatiles", left[1])
		if left[0] > 0.0:
			st.take(b, "volatiles", 250.0)
		econ._step_income(1.0)
		said.append(preload("res://scripts/economy/econ_hud.gd").waiting_words({"lost_income": econ.income_lost}, b.team))
	# The jumps the store plate promises are the jumps the drive gets fuel for.
	var flier: Node = arena.ships[arena.spawn_ship_at(0, "Wayfarer", DesignLib.get_design("Wayfarer"), b.global_position + Vector3(0, 4000, 0), 0.0)]
	var need := Galaxy.jump_volatiles(flier)
	var gone := []
	for free: int in [0, 2]:
		econ.clear_materials(flier)
		econ.jumps_left[flier.ship_id] = free
		st.put(flier, "volatiles", need * 2.5)
		var held: float = econ.refined(flier.ship_id, "volatiles")
		var told: int = free + 2   # the hold has Volatiles for two and a half
		var made := 0
		econ._fuel_from_hold(flier)
		while econ.has_fuel(flier) and made < 20:
			made += 1 if econ.take_fuel(flier, need) else 100
			econ._fuel_from_hold(flier)
		gone.append([told, made, held])
	flier.alive = false
	_check(gone.all(func(g): return g[0] == g[1] and g[0] > 0), "tank and hold give as many jumps as they have fuel for ([told, made, Volatiles]: %s)" % [gone])
	var words := preload("res://scripts/economy/econ_hud.gd")
	_check(words.fuel_words(2) == "JUMP FUEL: 2 jumps" and words.fuel_words(1) == "JUMP FUEL: 1 jump" and words.fuel_words(0).begins_with("JUMP TANK EMPTY"), "jump fuel in jumps")
	_check(words.unfilled_words(0, 3.2) == "JUMP TANK EMPTY: 4 Volatiles short" and words.unfilled_words(1, 2.0).begins_with("JUMP TANK HALF FULL"), "a dock whose store is too poor says what the tank lacks")
	_check(said == ["FERRITE FULL: its income is lost until you spend", "STORE FULL: income is lost until you spend", ""], "the store plate says that income is lost, only while it is (%s)" % [said])
	econ.clear_materials(b)
	st.put(b, "ferrite", 99999.0)
	_check(st.room_for(b, "volatiles") > 100.0, "a base stuffed with Ferrite still takes Volatiles (%d)" % int(st.room_for(b, "volatiles")))
	# Holds of ore into an ever fuller store: all of it is refined, nothing stands still (29 Dec 2026).
	var stuck := []
	var was_buf: Dictionary = b.get_meta("refine_buf", {})
	for full: float in [580.0, 880.0, 1180.0]:
		for mix: Array in [[260.0, 0.0], [0.0, 260.0], [130.0, 130.0]]:
			econ.clear_materials(b)
			b.set_meta("refine_buf", {})
			st.put(b, "ferrite", full, true)
			st.put(b, "volatiles", 152.0, true)
			for hold in 3:
				var left := {"ferrite_ore": mix[0], "volatiles_ore": mix[1]}
				for k in 1200:
					for o in left:
						left[o] -= st.put(b, o, minf(left[o], EconDefs.UNLOAD_RATE * 0.1))
					econ._refine(b, 0.1)
				st.put(b, "ferrite", 40.0)   # bought between two holds
			for k in 1200:
				econ._refine(b, 0.1)
			if st.count(b, "ferrite_ore") + st.count(b, "volatiles_ore") > 0.01:
				stuck.append([full, mix, st.store(b.ship_id).duplicate()])
	_check(stuck.is_empty(), "a store filling up with ore never stops its refinery (%s)" % [stuck])
	b.set_meta("refine_buf", was_buf)
	econ.clear_materials(b)
	for k in saved:
		st.store(b.ship_id)[k] = saved[k]


func _storage_checks(f: Node) -> void:
	var st: Storage = Storage.current
	var cells := 0
	for i in f.types.size():
		if Defs.family(f.types[i]) == "cargo":
			cells += f.cells_of(i).size()
	var total := st.squares_total(f)
	var zs: Array = st.zones(f)
	var odd := []
	for t in Defs.MODULES:
		if not EconDefs.RECIPES.has(t):
			odd.append(t + " has no recipe")
		elif DesignLib.part_value(t) != int(DesignLib.BIBLE.get(t, {}).get("value", -1)):
			odd.append("%s %d, bible %d" % [t, DesignLib.part_value(t), int(DesignLib.BIBLE.get(t, {}).get("value", -1))])
	_check(odd.is_empty(), "every part has its own price, the same in yard and builder (%s)" % ", ".join(odd))
	_check(EconDefs.value_of(EconDefs.part_cost("vault")) >= EconDefs.value_of(EconDefs.part_cost("yard")), "a lost vault costs a real price (%d value)" % int(EconDefs.value_of(EconDefs.part_cost("vault"))))
	_check(total == cells * Items.SQUARES_PER_CELL and zs.size() >= 1, "storage: %d cargo cells form %d storage(s), %d squares" % [cells, zs.size(), total])
	st.put(f, "ferrite", 2)
	_check(st.squares_used(f) == zs[0].squares, "storage: 2 Ferrite take a whole storage (one kind per storage)")
	_check(is_equal_approx(st.room_for(f, "ferrite"), total * Items.per_square("ferrite") - 2), "storage: Ferrite can still fill every storage")
	if zs.size() >= 2:
		st.put(f, "shell", 2)
		_check(st.squares_used(f) == zs[0].squares + zs[1].squares, "storage: shells open a second storage")
		var hud := preload("res://scripts/economy/econ_hud.gd")
		var rooms: Array = hud.hold_rooms(st.squares(f))
		_check(rooms.size() == zs.size() and rooms.filter(func(r): return r.kind != "").map(func(r): return r.n) == [2.0, 2.0] and hud.free_rooms_words(rooms) == ("no room free" if zs.size() == 2 else "%d room%s free" % [zs.size() - 2, "" if zs.size() == 3 else "s"]),
			"storage: the plate shows one box a room, what is in it, and how many are free (%s)" % hud.free_rooms_words(rooms))
	else:
		_check(st.room_for(f, "shell") == 0.0, "storage: one storage holding Ferrite has no room for shells")
	st.put(f, "ferrite", 1e6)
	_check(st.room_for(f, "volatiles") == 0.0, "storage: a full hold has no storage for a new kind")
	var peer := 9001
	arena.crew[peer] = {"team": 0, "ship": 0, "seat": "", "walk": f.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	var bay := -1
	for i in f.types.size():
		if Defs.family(f.types[i]) == "cargo" and "ferrite" in st.kinds_at(f, i):
			bay = i
	# "Your ship is ready": the one who ordered it, or a whole team with nothing else to fly.
	arena.crew[9002] = arena.crew[peer].duplicate()
	var own: int = f.team
	var home: Array = arena.ships.values().filter(func(o): return o != f and o.alive and o.design.get("base", false)).slice(0, 1)
	_check(not home.is_empty(), "there is a base to stand in for a second ship")
	var home_team: int = home[0].team if home else -1
	for t in [own, 77]:
		f.team = t
		if home:   # the first time round the team has something else to fly
			home[0].team = own
			home[0].design["base"] = t == 77
		for p in [peer, 9002]:
			arena.crew[p].team = t
		var alone: bool = t == 77
		var others: bool = arena.ships.values().any(func(o): return o != f and o.team == t and o.alive and not o.design.get("base", false))
		var ears: Array = arena.ready_ears(f.ship_id, peer)
		_check(peer in ears and (9002 in ears) == not others and others != alone, "a printed ship is heard by %s" % ("the whole team when it is their only ship" if alone else "whoever ordered it, and nobody else"))
	if home:
		home[0].team = home_team
	f.team = own
	arena.crew[peer].team = 0
	arena.crew.erase(9002)
	var before := st.count(f, "ferrite")
	_check(st.pick_up(peer, f, bay) and arena.crew[peer].item.get("n", 0.0) == Items.per_hand(arena.crew[peer].item.get("kind", "")), "storage: a crew member picks up one hand load (%s)" % str(arena.crew[peer].item))
	# Carry lots (G answer 9): more loads of the same kind up to
	# Defs.CARRY_LOADS, then the arms are full.
	for k in Defs.CARRY_LOADS - 1:
		st.pick_up(peer, f, bay)
	var k0: String = arena.crew[peer].item.get("kind", "")
	_check(is_equal_approx(float(arena.crew[peer].item.get("n", 0.0)), Items.per_hand(k0) * Defs.CARRY_LOADS), "storage: arms take %d hand loads (%s)" % [Defs.CARRY_LOADS, str(arena.crew[peer].item)])
	_check(not st.pick_up(peer, f, bay), "storage: full arms take no more")
	# The held key at the hold fills the arms and never puts back; it does after a step away.
	var Rooms := preload("res://scripts/interior/interior.gd")
	var beside := Rooms.tile_center(Rooms.nearest_walkable(f, f.cells[bay]))
	var hands: Dictionary = arena.crew[peer].item.duplicate()
	st.put_down(peer, f, bay)
	var foot := [arena.crew[peer].walk, arena.avatar_pos.get(peer)]
	arena.crew[peer].walk = f.ship_id
	arena.avatar_pos[peer] = [f.ship_id, beside, 0.0, ""]
	var did := []
	for k in Defs.CARRY_LOADS + 1:
		var what: Dictionary = Rooms.use_action(f, beside, arena.crew[peer], arena.crew, peer)
		did.append(what.get("do", ""))
		if what.get("do", "") == "econ_take":
			st.pick_up(peer, f, what.module)
		st.stepped_away()
	arena.avatar_pos[peer] = [f.ship_id, beside + Vector3(0, 900, 0), 0.0, ""]
	st.stepped_away()
	did.append(Rooms.use_action(f, beside, arena.crew[peer], arena.crew, peer).get("do", ""))
	var want := ["econ_take"]
	want.resize(Defs.CARRY_LOADS)
	want.fill("econ_take")
	_check(did == want + ["", "econ_put"] and arena.crew[peer].item == {"kind": hands.kind, "n": hands.n}, "storage: the key held at the hold does %s (%s)" % [did, arena.crew[peer].item])
	arena.crew[peer].walk = foot[0]
	arena.avatar_pos[peer] = foot[1]
	if foot[1] == null:
		arena.avatar_pos.erase(peer)
	var kind: String = arena.crew[peer].item.kind
	_check(st.put_down(peer, f, bay) and arena.crew[peer].item.is_empty() and is_equal_approx(st.count(f, kind) + (0.0 if kind != "ferrite" else 0.0), st.count(f, kind)), "storage: the load goes back into a square of its kind")
	_check(is_equal_approx(st.count(f, "ferrite"), before), "storage: nothing lost on the round trip")
	arena.crew[peer].item = {"kind": "extinguisher", "n": 1}
	_check(not st.can_put_down(peer, f, bay) and not st.put_down(peer, f, bay), "storage: an extinguisher never goes into storage")
	arena.crew.erase(peer)
	st.stores.erase(f.ship_id)


## Guard (vision 24 Dec): every peer can ask how long an armed strange seed has
## left. -1 again at once when it is called off, broken or spent.
func _seed_test(s: Node, i: int) -> void:
	var was: Node = arena.galaxy
	var there := SeedPlace.new()
	there.phenomena = there
	arena.galaxy = there
	arena.crew[901] = {"team": s.team, "ship": s.ship_id, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	var use := func(): Boarding.use(arena, 901, s, s.cells[i])
	var hp: float = s.hp[i]
	var full: float = Defs.MODULES.strange_seeder.seeder.arm
	var none: bool = Boarding.seed_left(s, i) == -1.0
	use.call()
	var armed: bool = Boarding.seed_left(s, i) == full and Boarding.seed_left(s, i + 1) == -1.0
	Boarding.step(arena, 5.0)
	var runs: bool = is_equal_approx(Boarding.seed_left(s, i), full - 5.0)
	use.call()
	var off: bool = Boarding.seed_left(s, i) == -1.0
	use.call()
	s.hp[i] = 0.0
	var broken: bool = Boarding.seed_left(s, i) == -1.0
	Boarding.step(arena, 0.1)
	s.hp[i] = hp
	broken = broken and Boarding.seed_left(s, i) == -1.0
	use.call()
	Boarding.step(arena, full - 0.1)
	var early: bool = there.seeded == -1
	Boarding.step(arena, 0.2)
	var spent: bool = there.seeded == 3 and Boarding.seed_left(s, i) == -1.0
	arena.galaxy = was
	there.free()
	var told := false
	for sync: MultiplayerSynchronizer in s.find_children("*", "MultiplayerSynchronizer", true, false):
		var cfg := sync.replication_config
		told = told or (cfg.has_property(NodePath(".:seed_part")) and cfg.has_property(NodePath(".:seed_t")))
	_check(none and armed and runs and off and broken and early and spent and told,
		"everybody knows how long an armed strange seed has left (%s)" % [[none, armed, runs, off, broken, early, spent, told]])


## A system to seed, for _seed_test.
class SeedPlace extends Node:
	var phenomena: Node
	var seeded := -1

	func ship_system(_s: Node) -> int:
		return 3

	func system(sys: int) -> Dictionary:
		return {"id": sys, "name": "Kera"}

	func away_from(_peer: int, _sys: int) -> bool:
		return false

	func seed_system(sys: int, _team := -1) -> void:
		seeded = sys


# --- Trade test (galaxy match: --galaxy --trade-test) ---------------------------

## A galaxy rock must not grow or change shape at the first cut, and with its
## last ore gone nothing may be left to bump into (QA R19, 23 Dec).
func _rock_cut_check() -> void:
	var seen := 0
	var bad := ""
	for i in econ.rock_info.size():
		var r: float = econ.arena.rocks[i][1]
		if seen >= 12 or r < 6.0 or r > 25.0 or not econ.asteroids.minable(i):
			continue
		seen += 1
		var m: Dictionary = econ.asteroids.model(i)
		var un: Basis = (econ.rock_info[i].skin as Basis).inverse()
		for p in m.pts:
			if p.length() > 0.01 and (un * p).length() > 1.0:
				bad = "a chunk stands outside the drawn rock"
		var amount: float = econ.rock_info[i].amount
		econ.asteroids._break(i, econ.asteroids.pick_chunk(i, econ.arena.rocks[i][0] + Vector3(0, 0, 99)))
		if econ.arena.rocks[i][1] > r + 0.01 or econ.arena.rocks[i][1] < r * 0.7:
			bad = "bump size %.1f m turned into %.1f m" % [r, econ.arena.rocks[i][1]]
		while m.ore_left > 0:
			econ.asteroids._break(i, econ.asteroids.pick_chunk(i, econ.arena.rocks[i][0] + Vector3(0, 0, 99)))
		if m.left > 0 or econ.arena.rocks[i][1] > 0.02 or econ.rock_info[i].amount > 0.0 or amount <= 0.0:
			bad = "an empty rock is still there"
		# A ship parked where it stood is not pushed about by a body it can't see.
		var at: Vector3 = econ.arena.rocks[i][0]
		for rk in econ.arena.rocks_near(at, int(econ.rock_info[i].system)):
			if is_same(rk, econ.arena.rocks[i]):
				bad = "an empty rock still pushes ships"
	_check(seen > 0 and bad == "", "%d galaxy rocks keep their size when cut and are gone when empty %s" % [seen, bad])


## One rule for what a base is, two yards, which base is home, base wrecks
## (specs/bases-plan.md, section 1). A second Outpost comes and goes.
func _base_checks() -> void:
	var rules = arena.match_rules
	var Panel = preload("res://scripts/economy/shipyard_panel.gd")
	var home: Node = econ.team_bases(0)[0]
	var ship = null
	for id in arena.ships:
		if ship == null and arena.ships[id].team == 0 and arena.ships[id].alive and not econ.is_base(arena.ships[id]):
			ship = arena.ships[id]
	var tests := [MatchRules.is_base, Respawn.is_base, Outpost.is_base, econ.is_base]
	_check(tests.all(func(f): return f.call(home) and not f.call(ship)), "every part of the game agrees what is a base")
	var drawn := {"name": "Drawn base", "cells": [["helm", 0, 0, 0], ["dock", 0, 0, 2]]}
	_check(Economy.base_design(drawn) and Economy.base_design(home.design) and not Economy.base_design(ship.design), "a drawn design with a dock and no thrusters is a base")
	_check(Panel.lacks(drawn) == [Panel.NO_SHIP] and not econ.order_print(0, "Outpost") and econ.prints.is_empty(), "the yard prints no bases")
	# One room changed puts it last in the drawing: the yard still builds the same way round.
	var van := DesignLib.get_design("Vanguard")
	var turned: Dictionary = van.duplicate(true)
	turned["doors"] = Doorways.to_list(Doorways.of_design(van))
	turned.cells.reverse()
	var turns := func(d: Dictionary) -> Array:
		return EconDefs.print_order(d)[0].map(func(i): return "door" if i < 0 else ("flies" if d.cells[i][0] in EconDefs.CRITICAL else d.cells[i][0]))
	var kinds: Array = turns.call(van)
	var gun_at := kinds.find_custom(func(k): return Defs.MODULES.get(k, {}).has("weapon"))
	_check(gun_at > 0 and gun_at < kinds.find("armor") and gun_at < kinds.find("cargo"), "the yard prints guns before plates and stores")
	_check(kinds.find("o2") >= 0 and kinds.find("o2") < gun_at and kinds.find("hull") < kinds.find("o2"), "and air before guns, once people can walk there")
	_check(kinds == turns.call(turned), "and in the same order however the ship was drawn")
	# The host saves a changed ship under the same name while the first is printing.
	var as_ordered := DesignLib._named(DesignLib.get_design("Ranger"), "Order Test")
	DesignLib.add_remote(as_ordered)
	econ.order_print(0, "Order Test", 1)
	econ._share_design(0, "Order Test", "Anna", 1)
	var sent: String = econ._shared[-1][4]
	DesignLib.add_remote(DesignLib._named(DesignLib.get_design("Dart"), "Order Test"))
	econ._share_design(0, "Order Test", "Anna", 1)
	econ._share_design(0, "Order Test", "Anna", 1)
	var mine: Array = econ._shared.filter(func(x): return x[1] == "Order Test")
	_check(econ._drawn(econ.prints[-1]).cells.size() == DesignLib.flying(as_ordered).cells.size(), "the yard builds the ship as it was ordered, not one saved under its name since")
	_check(mine.size() == 1 and mine[0][4] != sent, "a changed ship is sent to the team again, once")
	econ.prints.clear()
	econ._shared = econ._shared.filter(func(x): return x[1] != "Order Test")
	for k in econ.team_designs.keys():
		if k.begins_with("Order Test"):
			econ.team_designs.erase(k)
	for k in DesignLib._remote.keys():
		if k.begins_with("Order Test"):
			DesignLib._remote.erase(k)
	var frame := {"name": "Frame", "cells": [["helm", 0, 0, 0], ["core_s", 0, 0, 1]]}
	_check("NO THRUSTERS: can't move" in Panel.lacks(frame) and not "NO REACTOR: has no power" in Panel.lacks(frame), "the yard says a frame without thrusters can't move")
	_check(rules.home_base(0) == home, "the base with the Core is home")
	var sys: int = arena.galaxy.ship_system(home)
	var two = arena.ships[arena.spawn_design(0, "Outpost", home.global_position + Vector3(0, 0, 4000), 0.0, 0, home.design.duplicate(true), sys)]
	_check(econ.team_bases(0) == [home, two] and rules.home_base(0) == home, "a second base is a base, home stays home")
	var was: Dictionary = rules.cores[0].duplicate()
	rules.cores[0].base = two.ship_id
	var moved: bool = rules.home_base(0) == two
	rules.cores[0].state = "carried"
	var oldest: bool = rules.home_base(0) == home
	rules.cores[0] = was
	_check(moved and oldest, "home is where the Core lies, else the oldest base with a vault")
	# Two yards print side by side; a job moves when its yard is lost.
	econ.set_materials(home, {"ferrite": 400.0, "volatiles": 200.0})
	for k in 3:
		econ.order_print(0, "Dart")
	econ.prints[1].yard = two.ship_id
	econ._step_prints(1.0)
	var side: Array = econ.prints.map(func(j): return j.work + j.paid > 0.0)
	var yards := {}
	for k in two.types.size():
		if two.types[k] == "yard":
			yards[k] = two.hp[k]
			two.hp[k] = 0.0
	var to: Node = econ.yard_for(econ.prints[1])
	for k in yards:
		two.hp[k] = yards[k]
	econ.prints.clear()
	_check(side == [true, true, false] and to == home, "each yard prints one ship at a time, and a lost yard's job moves to the other")
	var w := {"team": 0, "base": true}
	_check(econ.wreck_rate(0, w, "ferrite") == EconDefs.SALVAGE_ENEMY and econ.wreck_rate(1, w, "ferrite") == EconDefs.SALVAGE_ENEMY, "a base's wreck pays its owner no more than anyone else")
	arena.ships.erase(two.ship_id)
	two.queue_free()


## What a team adds to its Outpost (specs/outpost-additions-plan.md).
func _roof_checks() -> void:
	var roof: Roof = econ.roof
	var b: Node = econ.team_bases(0)[0]
	var bare := Outpost.hull_left(b)
	var all := range(b.types.size()).filter(func(i): return b.design.roof[i] != "")
	_check(all.all(func(i): return b.ghost[i] == 1 and FieldPosts.planned(b, i) and Roof.hidden(b, i) and not econ.can_rebuild(b, i)) and roof.own(b).is_empty(),
		"nothing stands on the roof of a new Outpost and nobody can build it by hand")
	_check(Roof.PARTS.all(func(p): return Defs.family(p[1]) in ["cargo", "lookout"]), "no gun, shield or armour is sold for the roof")
	var taken := {}
	var clash := []
	for i in b.design.cells.size():
		var c: Array = b.design.cells[i]
		for p: Vector3i in DesignLib.covered(c):
			if taken.has(p) and b.design.roof[i] != "":   # (the Outpost's own rooms lie over its floor plates)
				clash.append([taken[p], c[0], p])
			taken[p] = c[0]
	_check(clash.is_empty(), "no addition lies on a part of the Outpost %s" % [clash])
	econ.set_materials(b, {"ferrite": 700.0, "volatiles": 400.0})
	var had := EconDefs.value_of(econ.team_refined(0))
	var room: float = float(Storage.current.squares_total(b))
	_check(roof.buy(b, "lookout") and roof.buy(b, "storage") and not roof.buy(b, "lookout") and b.count_alive("lookout") == 0, "each addition is bought once, and does nothing before it stands")
	for k in 30:
		roof.step(0.5)
	_check(b.count_alive("lookout") == 0, "after 15 s of a print's pace the Lookout is not done")
	for k in 60:
		roof.step(0.5)
	var paid: float = had - EconDefs.value_of(econ.team_refined(0))
	_check(b.count_alive("lookout") == 1 and absf(paid - 480.0) < 2.0, "the Lookout (350) and Storage (130) stand and cost %d" % roundi(paid))
	_check(float(Storage.current.squares_total(b)) > room, "two more rooms hold more: %d, before %d" % [roundi(float(Storage.current.squares_total(b))), roundi(room)])
	var spots := ShipInterior.stand_spots(b, ShipInterior.reachable(b, ShipInterior.seat_tile(b, "helm")))
	_check(Roof.parts_of(b, "storage").all(func(i): return spots.any(func(p): return ShipInterior.in_reach(b, p, i))), "people can walk to the new rooms")
	_check(absf(Outpost.hull_left(b) - bare) < 0.02, "the base's hull reads the same with a full roof")
	# The Lookout: once a raid, how many and through which gate; nothing about friends,
	# pirates, the cloaked or whoever was there before it stood.
	var g = arena.galaxy
	var home: int = g.ship_system(b)
	var to: int = g.system(home).links[0]
	var gate: Vector3 = g.jump_point(home, to)
	var said := []
	var clock: float = econ.time
	econ.dev_said = said
	var come := func(team: int, off: float) -> Node:
		return arena.ships[arena.spawn_design(team, "Dart", gate + Vector3(0, off, 0), 0.0, 0, {}, home)]
	var watch := func(secs: float) -> void:
		for k in int(secs * 2.0):
			econ.time += 0.5
			roof._look(0.5)
	var made := []
	roof._raids.clear()
	watch.call(61.0)
	made.append(come.call(0, 0.0))
	made.append(come.call(8, 100.0))
	var dark: Node = come.call(1, 200.0)
	made.append(dark)
	dark.cloak = Cloak.HIDDEN
	watch.call(5.0)
	var quiet := said.size()
	made.append(come.call(1, 300.0))
	watch.call(1.0)
	made.append(come.call(1, 400.0))
	watch.call(20.0)
	var want: String = "RAIDERS AT HOME: 2 ships at the %s gate" % g.system(to).name
	_check(quiet == 0 and said.size() == 1 and said[0] == [0, want], "the Lookout tells of a raid once, friends, pirates and cloaked ships never %s" % [said])
	made.append(come.call(1, 500.0))
	watch.call(5.0)
	_check(said.size() == 1, "a late third ship is the same raid")
	for e in made:
		e.alive = false
	watch.call(62.0)
	var gone: bool = said.size() == 2 and said[1] == [0, "-" + want]
	made.append(come.call(1, 0.0))
	watch.call(5.0)
	_check(gone and said.size() == 3 and str(said[-1][1]).contains(": 1 ship at"), "a minute after the last raider it tells of the next raid %s" % [said])
	b.set_meta("foe_hit_n", int(b.get_meta("foe_hit_n", 0)) + 1)
	watch.call(1.0)
	_check(said.size() == 4 and str(said[-1][1]).begins_with("-"), "the line goes when the first shot falls on the Outpost, or when they are gone")
	var calm := TopPlates.new()   # QA, 29 Dec: it came while ALONE ABOARD stood there
	calm.say("ALONE ABOARD: you fly. GUN 1 needs a second person", TopPlates.OWN, 10.0, false)
	var over: bool = calm.say(want, TopPlates.rank_of(want), 11.0, false)
	var fight := TopPlates.new()
	fight.say("GUN 1 BROKEN", TopPlates.LOSS, 9.5, true)
	fight.say(want, TopPlates.rank_of(want), 10.0, true)
	fight.step(45.0, true)
	fight.step(46.0, false)
	_check(over and calm.now.text == want and fight.now.get("text", "") == want, "RAIDERS AT HOME never waits for ALONE ABOARD, and a fight of your own only puts it off")
	made[-1].alive = false
	var mast: int = Roof.parts_of(b, "lookout")[0]
	var eyes: Vector3 = b.cell_pos(mast) + Vector3.UP * 2.86 * b.CELL
	var shot := func(at: Vector3) -> int: return b.raycast_module(b.global_transform * (at + Vector3(0, 0, -20)), b.global_transform * (at + Vector3(0, 0, 5)))
	_check(shot.call(eyes) == mast and shot.call(eyes + Vector3.RIGHT * b.CELL) == mast and shot.call(eyes + Vector3.UP * b.CELL) == -1, "a shot at the Lookout's eyes hits it, one over them flies on")
	b.damage_module(mast, 99999.0, 0.0, arena)
	_check(shot.call(eyes) != mast, "a Lookout shot off stops no shot")
	watch.call(62.0)
	made.append(come.call(1, 0.0))
	watch.call(5.0)
	_check(said.size() == 4 and not "lookout" in roof.own(b), "shot off it is silent, and its place is free again")
	made[-1].alive = false
	econ.dev_said = null
	econ.time = clock
	roof._raids.clear()
	# Short of money it waits.
	econ.set_materials(b, {})
	b.set_meta("roof", {"own": [], "todo": [], "work": 0.0, "costs": {}})
	var st: int = Roof.parts_of(b, "storage")[0]
	b.ghost[st] = 1
	b.hp[st] = 0.0
	roof.buy(b, "storage")
	for k in 40:
		roof.step(0.5)
	_check(st in b.get_meta("roof").todo and econ.team_refined(0).values().all(func(v): return v >= 0.0), "without materials the building waits")


## "Print anyway" (G: a warning never blocks): every ship with a STOP leaves
## the yard, and the match goes on with it.
func _anyway_checks() -> void:
	var takes := {"no cockpit": ["cockpit", "bridge", "command"], "no reactor": ["reactor"], "no thrusters": ["thruster"], "no medbay": ["medbay"], "no hatch": ["hatch"]}
	var bad := []
	for what in takes:
		var d: Dictionary = DesignLib.get_design("Vanguard").duplicate(true)
		d.name = "Anyway, " + what
		d.cells = d.cells.filter(func(c): return not takes[what].any(func(t): return Defs.family(c[0]).begins_with(t) or c[0].begins_with(t)))
		var stops: Array = DesignLib.check(d).issues.filter(func(it): return it.sev == DesignLib.STOP)
		var got: Array = DesignLib.from_code_checked(DesignLib.to_code(d), true)
		if stops.is_empty() or got[1] != "":
			bad.append("%s: %d stops, %s" % [what, stops.size(), got[1]])
			continue
		var before: Array = arena.ships.keys()
		var key := DesignLib.take_remote(got[0], "Anna")
		if TeamBot._try(econ, 0, key, false):
			bad.append(what + ": a bot team prints it")
		if not econ.order_print(0, key, 1):
			bad.append(what + ": not ordered")
			continue
		var j: Dictionary = econ.prints.back()
		econ.prints.erase(j)
		econ._finish(j)
		for id in arena.ships.keys():
			if not id in before:
				got = [arena.ships[id]]
		if got.size() != 1 or not got[0].alive:
			bad.append(what + ": never left the yard")
	_check(bad.is_empty(), "every ship with a STOP is printed when you say so %s" % [bad])


## FIELD POST (specs/field-post-plan.md): kit, where, unfolding, additions, loss.
func _post_checks() -> void:
	var posts: FieldPosts = econ.posts
	var g = arena.galaxy
	var rules = arena.match_rules
	var home: Node = econ.team_bases(0)[0]
	var sys: int = g.ship_system(home)
	econ.set_materials(home, {"ferrite": 650.0, "volatiles": 400.0})
	econ.order_kit(0)
	var had := EconDefs.value_of(econ.team_refined(0))
	for k in 55:
		econ._step_prints(1.0)
	_check(econ.prints.is_empty() and posts.kits.get(home.ship_id, 0) == 1 and absf(had - EconDefs.value_of(econ.team_refined(0)) - FieldPost.KIT_VALUE) < 1.0, "the yard prints a kit for %d" % int(FieldPost.KIT_VALUE))
	var s = arena.ships[arena.spawn_design(0, "Gleaner", home.global_position + home.global_basis.x * (home.radius + 30.0), 0.0, 0, {}, sys)]
	econ.clear_materials(s)
	Storage.current.put(s, "ferrite", 99999.0)
	var full: String = posts.load_refusal(s)
	econ.clear_materials(s)
	var offered: Array = posts.helm_lines().get(s.ship_id, ["", ""])
	_check(full.contains("empty storage room") and posts.load_kit(s) == "" and posts.carries(s) and posts.kits[home.ship_id] == 0 and posts.load_refusal(s) != "", "a docked ship loads it into one empty storage room")
	var said: Array = posts.helm_lines().get(s.ship_id, ["", ""])
	_check(offered[0] == "load" and said[0] == "no", "the helm is offered the kit, then told why it may not unfold here (%s)" % said[1])
	var near: String = posts.unfold_refusal(s)
	var gate: Vector3 = g.jump_point(sys, int(g.system(sys).links[0]))
	var no_gate: String = posts.refusal(0, gate + Vector3(0, 1900, 0), sys)
	var foe: Node = econ.team_bases(1)[0]
	var no_foe: String = posts.refusal(0, foe.global_position + Vector3(0, 4000, 0), g.ship_system(foe))
	print("[econ] post refusals: ", [near, no_gate, no_foe])
	_check(near.contains("your own base") and no_gate == "too near a gate, 1,900 m of 3,500 m" and no_foe.contains("an enemy base"), "not beside a gate, an enemy base or the own one, with numbers")
	# The nearest free spot, from home outwards.
	var at := Vector3.INF
	for k in 400:
		var tryp: Vector3 = home.global_position + Vector3.RIGHT.rotated(Vector3.UP, k * 2.4) * (2000.0 + 150.0 * k)
		if posts.refusal(0, tryp, sys) == "":
			at = tryp
			break
	g.place(s, sys, at)
	s.velocity = Vector3.FORWARD * 60.0
	var fast: String = posts.unfold_refusal(s)
	s.velocity = Vector3.ZERO
	var p: Node = posts.unfold(s)
	if p == null:
		_check(false, "a slow carrier unfolds the post (%s)" % posts.unfold_refusal(s))
		return
	_check(fast.contains("slow down") and not posts.carries(s) and econ.is_base(p) and p.count_alive("cargo") == 0 and p.count_alive("dock") == 1, "a slow carrier unfolds it: a frame with a dock")
	for k in 300:
		posts.step(0.1)
	var half: float = posts.snapshot()[p.ship_id].done
	g.place(s, sys, at + Vector3(0, 3000, 0))
	for k in 100:
		posts.step(0.1)
	var told: Array = posts.helm_lines().get(s.ship_id, ["", ""])
	var held: bool = told[0] == "stopped" and absf(posts.snapshot()[p.ship_id].done - half) < 0.01 and posts.snapshot()[p.ship_id].stopped
	g.place(s, sys, at)
	for k in 320:
		posts.step(0.1)
	_check(absf(half - 0.5) < 0.1 and held and not p.get_meta("post").kit and p.count_alive("cargo") == 16, "it stands after 60 s; the work waits while the carrier is away (%d %% at 30 s)" % int(half * 100))
	var bare: int = FieldPost.parts_of(p.design, "medbay")[0]
	p.heal_module(bare, 9999.0)
	econ._mend_medbay(p, 999.0)
	_check(p.ghost[bare] == 1 and FieldPosts.hidden(p, bare) and not econ.can_rebuild(p, bare), "a place nobody bought is not there and nobody can build it by hand")
	had = EconDefs.value_of(econ.team_refined(0))
	var ok: bool = posts.buy(p, "guns") and posts.buy(p, "guns") and not posts.buy(p, "guns")
	for what in ["shield", "shield", "medbay"]:
		ok = posts.buy(p, what) and ok
	ok = ok and not posts.buy(p, "storage")
	var paid := 0.0
	for k in 900:
		if k % 100 == 0:
			paid += had - EconDefs.value_of(econ.team_refined(0))
			econ.set_materials(home, {"ferrite": 600.0, "volatiles": 200.0})
			had = EconDefs.value_of(econ.team_refined(0))
		posts.step(0.1)
	paid += had - EconDefs.value_of(econ.team_refined(0))
	var want := 2.0 * FieldPost.price("guns") + 2.0 * FieldPost.price("shield") + FieldPost.price("medbay")
	_check(ok and absf(paid - want) < 1.0 and p.count_alive("medbay") == 1 and p.count_alive("laser") == 8 and p.count_alive("refinery") == 1, "five places, paid part by part (%d of %d)" % [int(paid), int(want)])
	p.lost.resize(p.types.size())
	for i in FieldPost.parts_of(p.design, "medbay"):
		p.hp[i] = 0.0
		p.ghost[i] = 1
		p.lost[i] = 1
	_check(posts.buy_refusal(p, "medbay") == "" and posts.used(p).size() == 4, "a lost addition can be bought again")
	econ.set_materials(home, {"ferrite": 100.0})
	Storage.current.put(p, "ferrite", 50.0)
	econ.team_pay(0, {"ferrite": 60.0})
	_check(Storage.current.count(p, "ferrite") == 0.0 and Storage.current.count(home, "ferrite") == 90.0, "the store of a post is spent first")
	# Beaten and hiding: everyone sees it.
	var gone := []
	for id in arena.ships:
		if arena.ships[id].team == 0 and arena.ships[id].alive and arena.ships[id] != p:
			gone.append(id)
			arena.ships[id].alive = false
	rules._step_reveals()
	var shown: Array = rules.reveal_pos.get(0, [])
	rules._step_dark(0)
	var clock: bool = rules.dark_ends.has(0)
	var survey: String = rules.survey.rule(1, 0) if rules.survey != null else "A"
	for id in gone:
		arena.ships[id].alive = true
	rules._step_dark(0)
	rules._step_reveals()
	_check(shown.size() == 1 and shown[0][0] == p.ship_id and not rules.reveal_pos.has(0) and survey == "A" and clock, "a team left with nothing but a post is on every map, can be surveyed and has its last five minutes")
	# The carrier dies: the kit floats.
	Storage.current.put(s, FieldPost.KIT, 1.0)
	var before: Array = econ.drift.items.keys()
	econ.on_ship_destroyed(s)
	var loose: Array = econ.drift.items.keys().filter(func(k): return not k in before and econ.drift.items[k].kind == FieldPost.KIT)
	_check(loose.size() == 1, "a carrier's kit floats free when it dies")
	_post_wreck_checks(p)
	_post_site_checks(s)
	for x in [s, p]:
		arena.ships.erase(x.ship_id)
		x.queue_free()


## The kit on a landing site (LandingSites): onto the ground, dock to the sky.
func _post_site_checks(s: Node) -> void:
	var posts: FieldPosts = econ.posts
	var g = arena.galaxy
	var sys := -1
	for x in g.data.systems:
		if x.homes.is_empty() and not x.has("tangle") and x.planets.any(func(q): return GalaxyGen.ST.PLANETS[q[3]].solid):
			sys = int(x.id)
	var sy: Dictionary = g.system(sys)
	var w: int = sy.planets.find_custom(func(q): return GalaxyGen.ST.PLANETS[q[3]].solid)
	var up := Vector3(0.6, 0.8, 0.0)
	var ground: Vector3 = sy.planets[w][0] + up * float(sy.planets[w][1])
	var above: Vector3 = sy.offset + ground + up * 200.0
	var had: Array = sy.get("sites", [])
	sy["sites"] = []
	var off: String = posts.refusal(0, above, sys)
	sy["sites"] = [{"pos": ground, "up": up, "world": w, "team": -1, "best": false}]
	econ.clear_materials(s)
	Storage.current.put(s, FieldPost.KIT, 1.0)
	g.place(s, sys, above)
	s.velocity = Vector3.ZERO
	var line: Array = posts.helm_lines().get(s.ship_id, ["", ""])
	var p: Node = posts.unfold(s)
	_check(off.begins_with("too near a world") and line[0] == "unfold" and line[1].contains("LANDING SITE") and p != null, "a kit unfolds on a landing site and nowhere else on a world (%s)" % line[1])
	if p == null:
		return
	posts.finish(p)
	var low := INF
	for i in p.types.size():
		low = minf(low, (p.global_transform * p.cell_pos(i) - sy.offset - ground).dot(up))
	_check((-p.global_basis.z).dot(up) > 0.999 and low > 2.0 and low < 14.0, "its dock looks up and its foot stands %d m over the ground" % int(low))
	var built := posts.buy(p, "guns") and posts.buy(p, "shield") and not posts.buy(p, "guns") and not posts.buy(p, "shield")
	built = built and posts.buy(p, "medbay") and posts.buy(p, "heavy") and not posts.buy(p, "storage")
	var far: int = range(p.types.size()).filter(func(i): return FieldPost.buried(p, i))[0]
	_check(built and p.ghost[far] == 1 and FieldPosts.hidden(p, far) and FieldPost.moved(p).size() == 2 and FieldPost.moved(p).all(func(i): return not p.ghost[i] and not FieldPosts.hidden(p, i)), "nothing is built towards the ground, the laser there stands at the side, and four places are left")
	g.place(s, sys, p.global_position + up * (p.radius + 25.0))
	s.velocity = Vector3.ZERO
	_check(FieldPosts.held(arena, s) and posts.refusal(0, above, sys).contains("landing site already"), "its dock holds a waiting ship; the site is taken")
	sy["sites"] = had
	arena.ships.erase(p.ship_id)
	p.queue_free()


## A post whose reactor died: a wreck to take, by power alone, or to shoot apart.
## Your gunners leave a silent post alone until you shoot at it, then they help,
## and stop again after your last shot.
func _post_gunners(p: Node) -> void:
	var s = arena.ships[arena.spawn_ship_at(0, "Vanguard", DesignLib.get_design("Vanguard"), p.global_position + Vector3(150, 40, 0), 0.0, p.system)]
	arena.crew[902] = {"team": 0, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	s.target_id = p.ship_id
	s.inputs = {"helm": {"volley": 4}}
	var gun := ""
	for seat in s.seats():
		if seat.begins_with("gun"):
			gun = seat
			break
	var before := BotBrain._shoots_apart(s, p, arena)
	s.inputs = {"helm": {"volley": 5}}
	var joins := BotBrain._shoots_apart(s, p, arena)
	var does: Dictionary = BotBrain.think(s, gun, arena)
	s.set_meta("apart_t", Defs.game_time() - BotBrain.APART_HELP - 0.1)
	_check(gun != "" and not before and joins and does.has("aim") and not BotBrain._shoots_apart(s, p, arena), "gunners help to shoot a silent post apart only while you do (%s %s %s)" % [before, joins, does])
	arena.crew.erase(902)
	s.alive = false
	s.destroyed.emit(s)


func _post_wreck_checks(p: Node) -> void:
	var r: int = p.types.find("reactor")
	_check(FieldPosts.own_here(arena, arena.ships.values().filter(func(q): return q.team == p.team and q.alive and q.system == p.system)[0])[0] == p, "the way to your own post is known to the HUD")
	_check(FieldPost.built_to(p) == FieldPost.MATCH, "a post with guns says what it takes (%s)" % FieldPost.built_to(p))
	p.set_module_hp(r, 0.0)
	p._check_destroyed(arena)
	_check(FieldPost.built_to(p) == "" and StationMark.line(arena, p, false) == "REBUILD ITS REACTOR to take it, or shoot it apart", "a silent one says how to take it (%s)" % StationMark.line(arena, p, false))
	_check(not p.alive and p.wreck == 0.0 and p.count_alive("laser") > 0 and not p in econ.team_bases(0), "a post without its reactor is a wreck with no clock, and nobody's base")
	var at: Vector3 = ShipInterior.tile_center(ShipInterior.seat_tile(p, "helm"))
	arena.crew[901] = {"team": 1, "ship": 0, "seat": "", "walk": p.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	arena.avatar_pos[901] = [p.ship_id, at, 0.0, ""]
	var line := Hulk.take_line(p, 1)
	arena._start_capture(901, p)
	var early: bool = arena._captures.has(901)
	p.ghost[r] = 0
	p.hp[r] = p.max_hp[r]
	_check(line.begins_with("TO TAKE IT: ") and line.contains("REACTOR") and not early and arena.nearest_free_seat(p, at) == "helm" and Hulk.take_line(p, 1).begins_with("READY TO TAKE: go to the REACTOR"), "its reactor has to work before anyone can take it (%s)" % line)
	arena._start_capture(901, p)
	for k in int(Defs.CAPTURE_HOLD * 10.0) + 5:
		arena._step_captures(0.1)
	_check(p.alive and p.wreck < 0.0 and p.team == 1 and arena.crew[901].walk == p.ship_id and p in econ.team_bases(1), "the usual hold at the reactor takes it, and you stay on your feet")
	p.hp[r] = 0.0
	p._check_destroyed(arena)
	# Every hit counts, on what is broken already too, and the number never falls.
	p.ghost[r] = 0
	FieldPost.count_hit(p, FieldPost.SHOT_APART - 150.0)
	p._hurt(r, 50.0, arena)
	var told: float = FieldPost.apart(p)
	p.ghost[r] = 1   # the dead reactor breaks off
	_check(is_equal_approx(told, 1.0 - 100.0 / FieldPost.SHOT_APART) and FieldPost.apart(p) >= told, "a hit on its broken reactor counts, and a part that breaks off takes nothing back (%.3f)" % told)
	_post_gunners(p)
	Hulk.step(arena, p, 0.1)
	_check(econ.posts.silent().get(p.ship_id, 0.0) >= 0.96 and StationMark.line(arena, p, false) == "REBUILD ITS REACTOR to take it  ·  %d %% shot apart" % roundi(100.0 * p.get_meta("apart")), "its line says how to take it and how far it is shot apart (%s)" % StationMark.line(arena, p, false))
	var stood: bool = p.wreck >= 0.0
	FieldPost.count_hit(p, 101.0)
	Hulk.step(arena, p, 0.1)
	_check(stood and p.wreck < 0.0 and not p.alive, "shot at after that it breaks up at %d damage" % int(FieldPost.SHOT_APART))
	arena.crew.erase(901)
	arena.avatar_pos.erase(901)


func _trade_test() -> void:
	var t: float = econ.time
	if t < 2.0:
		return
	var m: Merchants = econ.merchants
	if _phase == 0:
		_rock_cut_check()
		_base_checks()
		_anyway_checks()
		if econ.posts:
			_post_checks()
		if econ.roof != null:
			_roof_checks()
		_check(Supply.ammo_kind("strange_launcher") == "" and Supply.ammo_kind("rocket_l") == "rocket" and EconDefs.value_of(EconDefs.AMMO.strange_launcher.cost) == 730.0
			and EconDefs.AMMO.values().all(func(a): return a.cost.keys().all(func(k): return EconDefs.MATERIALS.has(k))),
			"a strange warhead is loaded at a dock for its own price, never from the hold as a rocket")
		_check(m != null and not m.stations.is_empty(), "galaxy has merchant stations (%d)" % (m.stations.size() if m else 0))
		if m == null or m.stations.is_empty():
			_finish()
			return
		var st: Dictionary = m.stations[0]
		var s = null
		for id in arena.ships:
			var sh = arena.ships[id]
			if sh.alive and sh.team == 0 and not econ.is_base(sh) and Storage.current.squares_total(sh) >= 4:
				s = sh
				break
		if s == null:
			_ids.ship = arena.spawn_design(0, "Gleaner", st.pos + Vector3(60, 0, 0), 0.0)
			s = arena.ships[_ids.ship]
		_ids.ship = s.ship_id
		arena.galaxy.place(s, int(st.sys), st.pos + Vector3(60, 0, 0))   # space-local: move with the system id
		s.velocity = Vector3.ZERO
		econ.clear_materials(s)
		Storage.current.put(s, "ferrite", 40)
		_check(m.docked(s) == 0, "a ship 60 m from the station is docked there")
		var want: String = st.want
		var price := m.sell_price(0, "ferrite")
		var pay := m.sell(s, "ferrite", 40)
		_check(pay > 0.0 and absf(pay - 40.0 * price) < 0.5 and Storage.current.count(s, "ferrite") == 0.0, "selling 40 Ferrite pays %d Scrip and empties the square" % int(pay))
		_check(m.sell_price(0, "ferrite") < price, "selling lowers the station's price (%.2f -> %.2f)" % [price, m.sell_price(0, "ferrite")])
		var other: String = st.cheap
		var bought := m.buy(s, other, 10)
		_check(bought > 0.0 and Storage.current.count(s, other) == bought, "buying %s puts %d into the ship's storage" % [other, int(bought)])
		var vw: float = EconDefs.MATERIALS[want].value
		var vo: float = EconDefs.MATERIALS[other].value
		_check(m.sell_price(0, want) / vw > m.sell_price(0, other) / vo, "the station pays more (per value) for the material it wants")
		# Money without flying: no contract may be met with what its own counter sells.
		var counter := []
		for k in m.stations.size():
			for n in 40:
				var offer: Dictionary = m._new_quest(k, econ.time)
				if offer.kind == "deliver" and m.buy_price(k, offer.item) > 0.0:
					counter.append(offer.text)
		var opening := 0
		for n in 20:
			st.erase("opened")
			var first: Dictionary = m._new_quest(0, econ.time)
			opening += int(first.kind == "deliver" and first.n == Merchants.DELIVERIES[0])
		_check(opening == 20, "an Exchange opens with a small delivery (%d of 20)" % opening)
		var board: Array = st.quests
		var loads := 0
		for n in 30:
			st.quests = [{"kind": "survey"}]
			loads += int(m._new_quest(0, econ.time).kind == "deliver")
		st.quests = board
		_check(loads == 30, "one of an Exchange's contracts is always a delivery (%d of 30)" % loads)
		m.add_scrip(0, 1000.0)
		_check(counter.is_empty() and m.buy(s, want, 10) == 0.0, "no Exchange sells what its own contracts ask for (%s)" % [counter])
		m.add_scrip(0, -1000.0)
		var before := m.team_scrip(0)
		m.add_scrip(0, -before)
		_check(m.buy(s, other, 10) == 0.0, "no Scrip, no purchase")
		Storage.current.take(s, other, 9999.0)   # one kind per room: empty it first
		Storage.current.put(s, "strange_matter", 1)
		var rp := m.sell_price(0, "strange_matter")
		var rpay := m.sell(s, "strange_matter", 1)
		_check(m.buy_price(0, "strange_matter") == 0.0 and rpay > 100.0 and absf(rpay - rp) < 0.5, "rare matter sells high (%d Scrip for 1 strange matter) and is never for sale" % int(rpay))
		# LOST label check: can_rebuild reads the hold without paying.
		var ai: int = s.types.find("armor")
		if ai < 0:
			ai = 0
		for k in Storage.current.store(s.ship_id).keys():
			Storage.current.take(s, k, 1e9)
		var acost := EconDefs.part_cost(s.types[ai])
		var no_parts: bool = not econ.can_rebuild(s, ai)
		var one: String = acost.keys()[0]
		if acost.size() == 1:
			Storage.current.put(s, one, float(acost[one]))
		var has_parts: bool = acost.size() > 1 or econ.can_rebuild(s, ai)
		_check(no_parts and has_parts and (acost.size() > 1 or Storage.current.count(s, one) == float(acost[one])), "can_rebuild: empty hold = not enough parts, recipe in hold = yes, nothing paid")
		if econ.home:
			_home_checks()
		# Contracts: force a delivery contract and fill it.
		st.quests.clear()
		var q := {"id": 999, "kind": "deliver", "item": want, "n": 20.0, "reward": 100.0, "until": econ.time + 300.0, "text": "test delivery"}
		st.quests.append(q)
		# One kind per storage room: empty the small test hold first.
		for k in Storage.current.store(s.ship_id).keys():
			Storage.current.take(s, k, 1e9)
		Storage.current.put(s, want, 20)
		m.auto_turn_in()
		_check(st.quests.is_empty() and m.team_scrip(0) >= 100.0 and Storage.current.count(s, want) == 0.0, "docking with the goods completes a delivery contract (+100 Scrip)")
		_board_checks(st, m)
		# Survey contract: a scanner ship sitting in the target system earns it.
		var g = arena.galaxy
		var scout = null
		for sid in arena.ships:
			var o = arena.ships[sid]
			if o.alive and o.team < 8 and not econ.is_base(o):
				scout = o
				break
		if scout != null:
			var lives: int = g.home_system(scout.team)
			var own := {"id": 997, "kind": "survey", "sys": lives, "n": Merchants.SURVEY_TIME, "done": {scout.team: Merchants.SURVEY_TIME}, "reward": 50.0, "until": econ.time + 300.0, "text": "test survey: x"}
			st.quests.append(own)
			var was: Array = [int(g.ship_system(scout)), scout.global_position]
			g.place(scout, lives, econ.team_bases(scout.team)[0].global_position + Vector3(0, 900, 0) if not econ.team_bases(scout.team).is_empty() else g.system(lives).offset + Vector3(9000, 0, 0))
			var purse: float = m.team_scrip(scout.team)
			m._step_surveys(1.0)
			_check(m.team_scrip(scout.team) == purse, "nobody is paid for surveying his own home")
			st.quests.erase(own)
			g.place(scout, int(st.sys) if was[0] == lives else was[0], st.pos + Vector3(0, 900, 0) if was[0] == lives else was[1])
		if scout == null:
			_check(false, "a survey contract pays a ship in the system (no team ship in this match)")
		else:
			var sq := {"id": 998, "kind": "survey", "sys": g.ship_system(scout), "n": Merchants.SURVEY_TIME, "done": {}, "reward": 50.0, "until": econ.time + 300.0, "text": "test survey: x"}
			st.quests.append(sq)
			var sc0 := m.team_scrip(scout.team)
			var need: float = Merchants.SURVEY_TIME / (1.0 if Merchants._has_scanner(scout) else Merchants.SURVEY_NO_SCANNER)
			m._step_surveys(need * 0.5)
			var half: bool = st.quests.has(sq)
			m._step_surveys(need * 0.5 + 0.1)
			_check(half and not st.quests.has(sq) and m.team_scrip(scout.team) >= sc0 + 50.0, "a survey contract pays a ship that stays %d s in the system" % int(need))
			st.quests.erase(sq)
		# Galaxy finds (vision 2026-12-10): derelict, cache, half ship.
		var fp: Vector3 = s.global_position + Vector3(0, 0, 900)
		_ids.derelict = econ.spawn_find({"kind": "derelict", "sys": arena.galaxy.ship_system(s), "pos": fp, "tier": 2, "seed": 7})
		_find_bodies(s, _ids.derelict)
		_ids.cache = econ.spawn_find({"kind": "cache", "sys": arena.galaxy.ship_system(s), "pos": fp + Vector3(300, 0, 0), "tier": 3, "seed": 7})
		_ids.half = econ.spawn_find({"kind": "half_ship", "sys": arena.galaxy.ship_system(s), "pos": fp + Vector3(-400, 0, 0), "tier": 1, "seed": 7})
		# A find with a piece of strange matter: listed as long as the piece is there, and it waits.
		econ.finds.open({"kind": "derelict", "pos": fp - arena.galaxy.system(arena.galaxy.ship_system(s)).offset, "tier": 1, "seed": 9, "strange": 1}, arena.galaxy.system(arena.galaxy.ship_system(s)), 0)
		var trail: Dictionary = econ.finds.placed[-1]
		econ.wrecks.erase(trail.id)
		var waits: bool = econ.drift.items.has(trail.piece) and econ.time + 9999.0 - float(econ.drift.items[trail.piece].born) < EconDefs.PICKUP_LIFE
		econ.finds.step()
		var listed: bool = econ.finds.placed.has(trail)
		econ.drift.remove(trail.piece)
		econ.finds.step()
		_check(waits and listed and not econ.finds.placed.has(trail), "a piece of strange matter beside a find waits for whoever comes, and leaves the map when taken")
		# The galaxy's own finds: out when a team scouts, listed until used up.
		var spot := -1
		for k in arena.galaxy.system_count():
			if not arena.galaxy.system(k).get("finds", []).is_empty():
				spot = k
		econ.finds.placed.clear()
		econ.finds._opened.clear()
		for team in arena.galaxy.known:
			arena.galaxy.known[team][spot] = 0
		econ.finds.step()
		var none: bool = econ.finds.snapshot().all(func(p): return p[2] != spot)
		arena.galaxy.known[0][spot] = 1
		econ.finds.step()
		var there: Array = econ.finds.snapshot().filter(func(p): return p[2] == spot)
		_check(spot >= 0 and none and there.size() == arena.galaxy.system(spot).finds.size(), "scouting a system brings out its finds (%s)" % [there.map(func(p): return p[0])])
		var marks: Array = [1, 2, 0].map(func(k):
			var kn: Array = arena.galaxy.known[0].duplicate()
			kn[spot] = k
			return load("res://scripts/galaxy/galaxy_hud.gd").finds_for(kn, spot, there).size())
		_check(marks == [there.size(), 0, 0], "the map marks them for a team that has been there, and for no other (%s)" % [marks])
		econ.finds.step()
		_check(econ.finds.snapshot().filter(func(p): return p[2] == spot).size() == there.size(), "and they stay on the list while they are there")
		# A derelict outlasts the wrecks of fights, and its mark goes with the last of it.
		econ.finds.open({"kind": "derelict", "pos": fp - arena.galaxy.system(arena.galaxy.ship_system(s)).offset, "tier": 1, "seed": 9}, arena.galaxy.system(arena.galaxy.ship_system(s)), 0)
		var hulk: Array = econ.finds.placed.filter(func(p): return p.kind == "derelict")
		var fought: int = econ.add_wreck(fp + Vector3(0, 900, 0), 5.0, {"ferrite": 50.0}, 1, null, false, [], Basis(), arena.galaxy.ship_system(s))
		var clock: float = econ.time
		econ.time += EconDefs.WRECK_LIFE + 60.0
		econ._step_wrecks()
		econ.finds.step()
		var stays: bool = not hulk.is_empty() and hulk.all(func(p): return econ.wrecks.has(p.id) and p in econ.finds.placed)
		var faded: bool = not econ.wrecks.has(fought)
		econ.time = clock
		for p in hulk:
			econ.drift.items.erase(p.get("piece", 0))
			econ.wrecks[p.id].pool = {"ferrite": 0.2}
		econ._step_wrecks()
		econ.finds.step()
		_check(stays and faded and not hulk.any(func(p): return p in econ.finds.placed), "a derelict stays past 20 minutes, a wreck of a fight does not, and its mark goes when it is used up")
		for p in econ.finds.placed:
			if p.kind == "half_ship":
				econ.finds.ships.erase(p.id)
			elif p.kind == "derelict":
				econ.wrecks.erase(p.id)
			else:
				for did in econ.drift.items.keys():   # this and any older cache at the same place
					if econ.drift.items[did].pos.distance_to(p.pos) < Finds.CACHE_NEAR:
						econ.drift.items.erase(did)
		econ.finds.step()
		_check(econ.finds.snapshot().is_empty(), "taken or salvaged, they leave it")
		var w: Dictionary = econ.wrecks.get(_ids.derelict, {})
		_check(not w.is_empty() and int(w.team) < 0 and econ.salvage_rate(0, -1) == EconDefs.SALVAGE_DERELICT and absf(EconDefs.value_of(w.pool) - Finds.DERELICT_VALUE[1]) < 5.0,
			"a derelict find is nobody's wreck worth %d, salvaged at %.1f" % [int(EconDefs.value_of(w.get("pool", {}))), EconDefs.SALVAGE_DERELICT])
		var rare_n := 0
		for did in econ.drift.items:
			if Items.is_rare(econ.drift.items[did].kind):
				rare_n += 1
		_check(_ids.cache > 0 and rare_n > 0, "a cache find scatters %d pickups incl. rare matter" % _ids.cache)
		_phase = 1
		_t0 = t
	elif _phase == 1:
		if t - _t0 > Merchants.QUEST_GAP + 5.0:
			_check(not m.stations[0].quests.is_empty(), "stations post new contracts over time")
			var h = arena.ships.get(_ids.half)
			var ghosts := 0
			var helm_ok := false
			if h:
				for i in h.types.size():
					ghosts += int(h.ghost[i] == 1)
					if h.types[i] == "helm" and h.ghost[i] != 1:
						helm_ok = true
			_check(h != null and h.team == Finds.TEAM and ghosts > 0 and helm_ok and h.display_name().begins_with("Abandoned") and ShipSystems.can_jump_size(h) == "",
				"a half ship find drifts abandoned with %d unbuilt parts, a built cockpit and a working jump drive" % ghosts)
			if h:
				econ.finds.claim(h, 0)
				_check(h.team == 0 and not econ.finds.ships.has(h.ship_id), "sitting in its cockpit claims it for the team")
			# Capture (route B economy side): a team-1 ship with cargo changes hands.
			var v = null
			for vid in arena.ships:
				var o = arena.ships[vid]
				if o.alive and o.team == 1 and not econ.is_base(o):
					v = o
					break
			if v == null:
				_check(false, "capture: no team-1 ship to take")
			else:
				for k in Storage.current.store(v.ship_id).keys():
					Storage.current.take(v, k, 1e9)
				Storage.current.put(v, "ferrite", 20)
				var lost1: float = econ.stats[1].get("lost", 0.0)
				var cap0: float = econ.stats[0].get("captured", 0.0)
				var dv: float = EconDefs.design_value(v.design)
				econ.capture(v, 0)
				_check(v.team == 0 and Storage.current.count(v, "ferrite") == 20.0
						and absf(econ.stats[1].get("lost", 0.0) - lost1 - dv) < 0.5
						and absf(econ.stats[0].get("captured", 0.0) - cap0 - dv) < 0.5
						and econ.stats[0].get("captured_cargo", 0.0) >= 20.0,
					"a captured ship flips team with its cargo; old team logs it lost once (%d), new team captured" % int(dv))
				econ.capture(v, 0)
				_check(absf(econ.stats[1].get("lost", 0.0) - lost1 - dv) < 0.5, "capturing again by the same team changes nothing")
				_wreck_checks(v)
			_finish()


# --- Loop test --------------------------------------------------------------------

## Route A: ship w (built by team 1, flown by team 0) dies with its reactor
## alive. Pay order, 1x for the builders and 1.5x for others, no material made.
func _wreck_checks(w: Node) -> void:
	var st: Node = econ.store()
	var i := 0   # a part of one material: small holds are one room, one kind
	while EconDefs.part_cost(w.types[i]).size() > 1:
		i += 1
	var cost := EconDefs.part_cost(w.types[i])
	var lost0: float = econ.stats[0].get("lost", 0.0)
	econ.ship_lost(w)
	w.alive = false
	w.wreck = 0.0
	w.ghost[i] = 1
	w.hp[i] = 0.0
	var worth := EconDefs.value_of(cost)
	_check(absf(EconDefs.value_of(econ.rebuild_cost(w, i, 1)) - worth) < 0.01 and absf(EconDefs.value_of(econ.rebuild_cost(w, i, 0)) - worth * EconDefs.CAPTURE_REBUILD_MULT) < 0.01,
		"wreck: its builders pay the recipe for a part (%s), others 1.5x" % w.types[i])
	# A helper ship of the takers alongside, and everything else out of range.
	var h: Node = arena.ships[arena.spawn_design(0, "Gleaner", w.global_position + Vector3(0, 0, w.radius + 60.0), 0.0, 0, {}, econ.sys_of(w))]
	for id in arena.ships:
		var o = arena.ships[id]
		if o != w and o != h:
			o.global_position += Vector3(0, 90000, 0)
	for o in [w, h]:
		for k in st.store(o.ship_id).keys():
			st.take(o, k, 1e9)
	var need: Dictionary = econ.rebuild_cost(w, i, 0)
	_check(not econ.can_rebuild(w, i, 0) and not econ.allow_rebuild(w, i, 0), "wreck: nothing in range, nothing rebuilt")
	var a: String = need.keys()[0]
	st.put(w, a, float(cost[a]))   # enough for the builders, not for the takers
	for m in need:
		st.put(h, m, need[m] * 2.0)
	var sum := func() -> float:
		var v := 0.0
		for m in need:
			v += (st.count(w, m) + st.count(h, m)) * EconDefs.MATERIALS[m].value
		return v
	var had: float = sum.call()
	_check(econ.can_rebuild(w, i, 0) and sum.call() == had, "wreck: asking pays nothing")
	var ok: bool = econ.allow_rebuild(w, i, 0)
	_check(ok and st.count(w, a) == 0.0 and absf(st.count(h, a) - (need[a] * 2.0 - (need[a] - float(cost[a])))) < 0.01
			and absf(had - sum.call() - EconDefs.value_of(need)) < 0.01, "wreck: its own hold pays first, the ship alongside the rest (%d value)" % int(EconDefs.value_of(need)))
	had = sum.call()
	_check(econ.allow_rebuild(w, i, 1) and sum.call() == had, "wreck: a paid part stays paid, for the other team too")
	_check(Vector2i(w.ship_id, i) in econ._snapshot().paid, "wreck: other players hear which parts are paid")
	w.ghost[i] = 0
	w.hp[i] = w.max_hp[i]
	w.alive = true
	w.wreck = -1.0
	_check(Economy.standing({0: 100.0, 1: 96.0}, 0) == "level" and Economy.standing({0: 100.0, 1: 90.0}, 0) == "ahead" and Economy.standing({0: 100.0, 1: 90.0, 2: 200.0}, 0) == "behind"
		and econ.team_worth(w).get(w.team, 0.0) <= econ.team_worth().get(w.team, 0.0) and econ.value_left(w) > 0.0, "a taken ship's log line knows who was ahead")
	econ.capture(w, 0, "wreck")
	_check(absf(econ.stats[0].get("lost", 0.0) - lost0 - EconDefs.design_value(w.design)) < 0.5 and econ.stats[0].get("reclaimed", 0.0) > 0.0 and not w.has_meta("lost_logged"),
		"wreck: owners taking it back log it lost once and reclaimed")
	econ.ship_lost(w)
	var lost1: float = econ.stats[0].get("lost", 0.0)
	econ.capture(w, 1, "wreck")
	_check(w.team == 1 and absf(econ.stats[0].get("lost", 0.0) - lost1) < 0.5, "wreck: another team taking it does not log the loss twice")


func _econ_test() -> void:
	var t: float = econ.time
	if t > LIMIT_TEST:
		_check(false, "test finished within %d simulated seconds (stuck in phase %d)" % [LIMIT_TEST, _phase])
		_finish()
		return
	match _phase:
		0:
			var bank: Dictionary = econ.team_refined(0)
			_check(econ.yard_of(0) != null, "team 0 has an Outpost with a shipyard")
			_check(absf(EconDefs.value_of(bank) - econ.start_bank()) < 1.0, "starting bank %d is in the Outpost's cargo bays" % int(econ.start_bank()))
			_ore_checks()
			_base_room_checks(econ.team_bases(0)[0])
			_ids.farmer = arena.spawn_design(0, "Gleaner", arena.TEAM_SPAWNS[0] + Vector3(0, 0, -40), arena.TEAM_YAW[0])
			_storage_checks(arena.ships[_ids.farmer])
			_dock_load_checks(arena.ships[_ids.farmer])
			_crew_drone_checks()
			_grinder_checks()
			_fabricator_checks()
			_fab_gear_checks()
			_warhead_checks()
			_strange_checks()
			_phase = 1
		1:
			var f = arena.ships.get(_ids.farmer)
			if f and (econ.used(f.ship_id) >= econ.capacity(f) * 0.9 or f.has_meta("hold_full")):
				_check(true, "the Gleaner mines until its hold is full (%.0fs, %d storage squares)" % [t, int(econ.capacity(f))])
				_ids.unloaded0 = _st("unloaded")
				_hud_before_the_books(f.ship_id)
				_phase = 2
		2:
			if _st("unloaded") > _ids.unloaded0 + 20.0:
				_check(true, "full hold flown home and unloaded at the dock (%.0fs)" % t)
				_phase = 3
		3:
			if _st("refined") > 30.0:
				_check(true, "the Outpost refines raw into refined (%.0f value so far)" % _st("refined"))
				_ids.before = _st("spent")
				var q: Dictionary = econ.quote(0, "Prospector")
				_check(q.full, "the starting bank pays a Prospector in full (%d value, %ds)" % [int(q.value), int(q.time)])
				econ.order_print(0, "Prospector")
				_ids.print_value = q.value
				_t0 = t
				_phase = 4
		4:
			var pid := _find("Prospector")
			if pid > 0:
				var spent: float = _st("spent") - _ids.before
				_check(t - _t0 >= EconDefs.print_time(_ids.print_value) - 0.5, "printing took %.0fs (1 s per 20 value)" % (t - _t0))
				_check(absf(spent - _ids.print_value) < 1.0, "the price came out of team storage (about %d, quote %d)" % [int(spent), int(_ids.print_value)])
				_ids.prospector = pid
				# Empty most of the storage, then order a Vanguard: ghost parts
				# (the bank covers helm, reactor, thrusters and the doors).
				econ.set_materials(econ.yard_of(0), {"ferrite": 580.0, "volatiles": 230.0})   # Vanguard core now has 8 thrusters and the jump drive
				var q: Dictionary = econ.quote(0, "Vanguard")
				_check(q.ok and q.ghosts > 0, "a short bank can pay a Vanguard's flying core but not %d parts" % q.ghosts)
				econ.order_print(0, "Vanguard")
				econ.launch_now(0, "Vanguard")
				_phase = 5
		5:
			var vid := _find("Vanguard")
			if vid > 0:
				var v = arena.ships[vid]
				var g := 0
				for i in v.types.size():
					if v.ghost[i] == 1:
						g += 1
				_check(g > 0 and v.alive and v.count_brains() > 0 and v.count_alive("reactor") > 0, "the Vanguard launched with %d ghost parts and a working helm and reactor" % g)
				_ids.vanguard = vid
				# Ammo: a cannon has a 3-shot magazine, then needs shells.
				var ci := -1
				for k in v.types.size():
					if Defs.family(v.types[k]) == "cannon":
						ci = k
						break
				var shots := 0
				while Supply.can_fire(v, ci) and shots < 10:
					Supply.use(v, ci)
					shots += 1
				_check(shots == roundi(Supply.capacity(v.types[ci])), "a cannon fires %d shells from its built-in magazine, then stops" % shots)
				_ids.cannon = ci
				_ids.ghosts0 = g
				econ.set_materials(econ.yard_of(0), {"ferrite": 1500.0, "volatiles": 600.0})
				_t0 = t
				_phase = 6
		6:
			# Hold the Vanguard at the dock: it rearms and its ghosts fill in.
			var v = arena.ships.get(_ids.vanguard)
			if v == null:
				_check(false, "the Vanguard survives at the dock")
				_finish()
				return
			var y: Node = econ.yard_of(0)
			v.position = y.global_position + Vector3(0, 25, 0)
			v.velocity = Vector3.ZERO
			var g := 0
			for i in v.types.size():
				if v.ghost[i] == 1:
					g += 1
			if Supply.shots_left(v, _ids.cannon).x >= roundi(Supply.capacity(v.types[_ids.cannon])) and g < _ids.ghosts0 and t - _t0 > 10.0:
				_check(true, "docked: magazine refilled from team storage, ghosts %d -> %d" % [_ids.ghosts0, g])
				_phase = 7
		7:
			# Kill the Vanguard: no free rebuild, a wreck instead.
			var v = arena.ships.get(_ids.vanguard)
			if v and v.alive:
				var ri: int = v.types.find("reactor")
				v.damage_module(ri, 10000.0, 0.0, arena)
				_ids.wrecks0 = econ.wrecks.size()
				_t0 = t
				_phase = 8
		8:
			if t - _t0 > 25.0:
				_check(_find("Vanguard") == 0, "a destroyed ship is not rebuilt for free")
				_check(econ.wrecks.size() > 0, "it left a wreck worth %d" % int(_wreck_value()))
				# Send the Prospector to the wreck: it salvages before rocks.
				var w: Dictionary = econ.wreck_list()[0]
				var p = arena.ships.get(_ids.prospector)
				if p:
					econ.clear_materials(p)
					p.position = w.pos + Vector3(0, 0, w.radius + 30.0)
					p.velocity = Vector3.ZERO
				_phase = 9
		9:
			if _st("salvaged") > 5.0:
				_check(true, "the Prospector's mining laser salvages the wreck (%.0f value)" % _st("salvaged"))
				_phase = 10
		10:
			# G's rule: no free fallback ships. Players start in a ship and the
			# base gets spares = 51% of the team's players, rounded.
			for peer in [77, 78, 79]:
				arena.crew[peer] = {"team": 0, "ship": 0, "seat": "", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0}
				econ.on_join(peer)
			_check(arena.crew[77].ship != 0 and arena.crew[79].ship != 0, "joining players get a starting ship each")
			_check(econ.spares_made[0] == 2, "3 players -> %d spare ships at base (51%%, rounded)" % econ.spares_made[0])
			_ids.spares = econ.parked.keys()
			var s = arena.ships[arena.crew[77].ship]
			for k in s.types.size():
				if Defs.family(s.types[k]) == "reactor":
					s.damage_module(k, 10000.0, 0.0, arena)
			_t0 = t
			_phase = 11
		12:
			_step_mend(t)
		11:
			var c: Dictionary = arena.crew[77]
			if c.dead <= 0.0 and (c.walk != 0 or c.ship != 0):
				var base = arena.ships.get(c.walk)
				_check(base != null and econ.is_base(base), "a player who lost their ship respawns inside the base")
				_take_checks(base)
				# They pick a spare (G: the player's choice, not automatic).
				var spare: int = econ.spare_for(0)
				arena._put_in_seat(77, spare, "helm")
				econ.step(0.0)
				_check(arena.crew[77].ship == spare and not econ.parked.has(spare), "they take a parked spare ship")
				# The host takes one through the yard panel's own path (rpc_id to
				# itself; QA r6: "RPC on yourself is not allowed").
				var spare2: int = econ.spare_for(0)
				var had: bool = arena.crew.has(1)
				var keep: Dictionary = arena.crew.get(1, {}).duplicate()
				arena.crew[1] = {"team": 0, "ship": 0, "seat": "", "walk": c.walk, "hp": 100.0, "dead": 0.0, "carry": 0}
				arena.request_seat.rpc_id(1, spare2, "helm")
				_check(spare2 != 0 and arena.crew[1].ship == spare2, "the host takes a spare from the yard panel too")
				_over_checks(base)
				# QA r8: with every spare taken the Y hint must not offer one.
				# A ship of the team with nobody aboard is one to take just the same (30 Dec).
				var left := func() -> Array: return arena.ships.values().filter(func(o: Node) -> bool: return o.alive and o.team == 0 and not econ.is_base(o) \
					and not arena.crew.values().any(func(q: Dictionary) -> bool: return o.ship_id in [int(q.get("ship", 0)), int(q.get("walk", 0))]))
				_check(econ.rejoin_hint(0).begins_with("take a spare") == (econ.spare_for(0) != 0 or not left.call().is_empty()), "the Y hint offers a ship only while one is free (%s, %d free)" % [econ.rejoin_hint(0), left.call().size()])
				var sat := []
				for o: Node in left.call():
					sat.append(9700 + sat.size())
					arena.crew[sat[-1]] = {"team": 0, "ship": o.ship_id, "seat": "helm", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0}
				_check(econ.spare_for(0) != 0 or not econ.rejoin_hint(0).begins_with("take a spare"), "with somebody aboard every ship the Y hint offers none (%s)" % econ.rejoin_hint(0))
				for q: int in sat:
					arena.crew.erase(q)
				var pick := load("res://scripts/economy/shipyard_panel.gd")
				var gl := DesignLib.get_design("Gleaner")
				var bad := []
				for cat in Designs.CATEGORIES:
					for n in Designs.CATEGORIES[cat]:
						if DesignLib.has(n) and pick.jump_note(DesignLib.get_design(n)) != "":
							bad.append(n)
				_check(bad.is_empty(), "every preset can jump once the yard fits its drive (%s)" % ", ".join(bad.map(func(n): return n + ": " + pick.jump_note(DesignLib.get_design(n)))))
				# A miner's lasers all hang on a person: its pilot, or a control room
				# (QA 28 Dec: the Forge's stood 4.6 cells from the cockpit and stayed dark).
				var dark := []
				for n in Designs.CATEGORIES["Farming"] + DesignLib.group("Farming"):
					if DesignLib.has(n) and not n in dark:
						var cells: Array = DesignLib.get_design(n).cells
						if cells.any(func(c): return Defs.family(c[0]) == "mining") and not cells.any(func(c): return Defs.family(c[0]) == "mining" and (CrewNeed._by_pilot(cells, c) or CrewNeed._linked(cells, c, "mining"))):
							dark.append(n)
				_check(dark.is_empty(), "somebody can run the lasers of every miner (%s)" % ", ".join(dark))
				_hand_cut_test()
				_check(not pick.lacks(gl).is_empty() and pick.lacks(DesignLib.get_design("Wayfarer")).is_empty(), "the yard warns the Gleaner can't fight (%s)" % " / ".join(pick.lacks(gl)))
				if had:
					arena.crew[1] = keep
				else:
					arena.crew.erase(1)
				# Scrap follows the builder: a taken ship is no 95% wreck.
				var taken = arena.ships[spare]
				_check(Economy.builder_team(taken) == 0, "a ship its own team built is scrapped at the own rate")
				econ._ship_team(spare, 1)
				_check(taken.team == 1 and econ.salvage_rate(1, Economy.builder_team(taken)) == EconDefs.SALVAGE_ENEMY and econ.salvage_rate(0, Economy.builder_team(taken)) == EconDefs.SALVAGE_OWN, "a taken ship scraps at the enemy rate for its taker, at the own rate for its builders")
				# Its hull pays by the builder, the rounds in its guns by whoever
				# flew it; what it carried drifts out whole for anybody.
				econ.clear_materials(taken)
				var ore: float = Storage.current.put(taken, "ferrite", 40.0)
				var hull := {}
				for k in taken.types.size():
					if taken.ghost[k] != 1:
						EconDefs.add_to(hull, EconDefs.part_cost(taken.types[k]))
				var ammo_f := 0.0
				for k in taken.types.size():
					if EconDefs.AMMO.has(taken.types[k]) and taken.ghost[k] != 1:
						ammo_f += float(EconDefs.AMMO[taken.types[k]].cost.get("ferrite", 0.0)) * Supply.shots_left(taken, k).x
				var known: Array = econ.wrecks.keys()
				var afloat: Array = econ.drift.items.keys()
				econ.on_ship_destroyed(taken)
				var out := 0.0
				for d in econ.drift.items.keys():
					if not d in afloat:
						out += econ.drift.items[d].n if econ.drift.items[d].kind == "ferrite" else 0.0
						econ.drift.remove(d)
				_check(ore > 0.0 and absf(out - ore) < 0.01 and Storage.current.count(taken, "ferrite") == 0.0, "the %d Ferrite in its hold drift out whole" % int(ore))
				var tw := {}
				for wk in econ.wrecks.keys():
					if not wk in known:
						tw = econ.wrecks[wk].duplicate(true)
						# In two pieces (Scrap): nothing lost, nothing made, paid alike.
						var id2: int = econ.split_wreck(wk, taken, HulkLook.groups(taken))
						var halves := [econ.wrecks[wk], econ.wrecks[id2]]
						var same := true
						for m in tw.pool:
							var got := 0.0
							var paid := 0.0
							for h in halves:
								got += h.pool.get(m, 0.0)
								paid += h.pool.get(m, 0.0) * econ.wreck_rate(1, h, m)
							same = same and absf(got - tw.pool[m]) < 0.01 and absf(paid - tw.pool[m] * econ.wreck_rate(1, tw, m)) < 0.01
						_check(same and EconDefs.value_of(halves[1].pool) > 1.0, "a wreck in two pieces holds and pays what the whole one did (%d + %d)" % [int(EconDefs.value_of(halves[0].pool)), int(EconDefs.value_of(halves[1].pool))])
						econ.wrecks.erase(id2)
						econ.wrecks.erase(wk)
				var fe: float = tw.pool.ferrite
				var taker_gets: float = fe * econ.wreck_rate(1, tw, "ferrite")
				var builder_gets: float = fe * econ.wreck_rate(0, tw, "ferrite")
				var own_f := ammo_f
				_check(absf(fe - own_f - hull.ferrite) < 0.1 and absf(taker_gets - (own_f * 0.95 + hull.ferrite * 0.35)) < 0.1 and absf(builder_gets - (own_f * 0.35 + hull.ferrite * 0.95)) < 0.1,
					"a taken ship's wreck: the taker's own %d Ferrite pays 95%%, the hull's %d pays 35%%" % [int(own_f), int(hull.ferrite)])
				econ._ship_team(spare, 2)
				econ._ship_team(spare, 0)
				_check(Economy.builder_team(taken) == 0, "the builder stays the same however often a ship changes hands")
				# Destroy every medbay of the base, in a fight.
				var yb = econ.yard_of(0)
				for k in yb.types.size():
					if yb.types[k] == "medbay":
						yb.damage_module(k, 1.0e5, 0.0, arena)
				yb.set_meta("foe_hit_t", Defs.game_time())
				_ids.base = yb.ship_id
				_t0 = t
				_phase = 12
			elif t - _t0 > 30.0:
				_check(false, "a player who lost their ship respawns inside the base")
				_finish()


func _step_mend(t: float) -> void:
	var b = arena.ships.get(_ids.base)
	if b == null or not b.alive:
		_check(false, "the base survives losing its medbay")
		_finish()
		return
	var works: bool = b.count_alive("medbay") > 0
	if t - _t0 < 25.0:
		b.set_meta("foe_hit_t", Defs.game_time())   # still under attack
		if works or econ.medbay_mend_left(b.ship_id) >= 0.0:
			_check(false, "no medbay mending while the base is in a fight")
			_finish()
	elif not works and ShipSystems.in_fight(b, arena):
		_ids["quiet"] = t   # the other base is in sight, so the lull still counts as the fight
		if econ.medbay_mend_left(b.ship_id) >= 0.0:
			_check(false, "no medbay mending in a lull with the foe in sight")
			_finish()
	elif works:
		var lull: float = float(_ids.get("quiet", _t0)) - _t0 - 25.0
		var took: float = t - float(_ids.get("quiet", _t0))
		_check(absf(lull - Defs.FIGHT_HOLD) < 2.0, "with the foe in sight the fight ends %.0f s after the last hit" % lull)
		_check(absf(took - EconDefs.MEDBAY_MEND_TIME) < 2.0, "base staff mend one medbay %.0f s after the fight, none during it" % took)
		_check(econ.medbay_mend_left(b.ship_id) < 0.0, "the mending countdown ends with the job")
		_finish()
	elif t - _t0 > 90.0:
		_check(false, "base staff mend a broken medbay out of a fight")
		_finish()


func _find(design: String) -> int:
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.design.name == design:
			return id
	return 0


func _wreck_value() -> float:
	var v := 0.0
	for id in econ.wrecks:
		v += EconDefs.value_of(econ.wrecks[id].pool)
	return v


# --- Greed test -------------------------------------------------------------------

func _greed_test() -> void:
	var t: float = econ.time
	if _phase == 0:
		for k in FARMERS:
			arena.spawn_design(0, "Gleaner", arena.TEAM_SPAWNS[0] + Vector3((k - 1.5) * 30.0, 0, -40), arena.TEAM_YAW[0])
		_phase = 1
		print("[econ] greed: 4 free Gleaner farm; upgrade to Prospectors when affordable; then save for a Lighthouse (%d value)" % int(EconDefs.design_value(DesignLib.get_design("Lighthouse"))))
	if t > LIMIT_GREED:
		_check(false, "the farming team launched a Behemoth within 60 minutes")
		_finish()
		return
	if t < _greed.next:
		return
	_greed.next = t + 2.0
	var pros := _count("Prospector")
	var busy: bool = not econ.prints.is_empty()
	if int(t) % 60 < 2 and _greed.order > 0.0 and not econ.prints.is_empty():
		var j: Dictionary = econ.prints[0]
		print("[econ] greed print %s part %d/%d next cost %s work %.0f" % [j.design, j.next, j.order.size(), str(j.costs[mini(j.next, j.costs.size() - 1)]), j.work])
	if int(t) % 60 < 2:
		var st: Dictionary = econ.team_refined(0)
		var mining := 0
		var lasers := 0
		for b in econ.beams:
			mining += 1
		for id in arena.ships:
			if arena.ships[id].team == 0:
				lasers += arena.ships[id].types.count("mining")
		for id in arena.ships:
			var sh = arena.ships[id]
			if sh.team == 0 and "mining" in sh.types:
				var rk: int = sh.get_meta("farm_rock", -1)
				print("[econ]   ship %d brains %d manned %s in %s state %s rock %d %s dist %.0f hold %d/%d speed %.1f pos %s thr %d acc %.2f" % [id, sh.count_brains(), str(sh.helm_manned), str(sh.inputs.get("helm", {})), sh.get_meta("farm_state", "?"), rk, econ.rock_info[rk].material if rk >= 0 else "-", arena.rocks[rk][0].distance_to(sh.global_position) - arena.rocks[rk][1] if rk >= 0 else -1.0, int(econ.used(id)), int(econ.capacity(sh)), sh.velocity.length(), str(sh.global_position.snapped(Vector3.ONE)), sh.count_alive("thruster"), sh.total_cells])
				print("[econ]     alive %s angv %s fuel %.0f online %s" % [str(sh.alive), str(sh.ang_velocity), sh.fuel, str(sh.online)])
		print("[econ] greed min %d: storage F%d V%d, prospectors %d, mined %d, lasers busy %d/%d, rocks left %d%%" % [int(t / 60.0), int(st.get("ferrite", 0)), int(st.get("volatiles", 0)), pros, int(_st("mined")), mining, lasers, int(_rocks_left() * 100)])
	if busy and _greed.order < 0.0:
		return
	if pros < FARMERS:
		if econ.quote(0, "Prospector").full:
			econ.order_print(0, "Prospector")
			_greed.prospectors.append(snappedf(t / 60.0, 0.1))
			_retire_gleaner.call_deferred()
		return
	if _greed.order < 0.0:
		var q: Dictionary = econ.quote(0, "Lighthouse")
		_greed.order = t
		econ.order_print(0, "Lighthouse")
		print("[econ] greed: four Prospectors farming; Lighthouse ordered at minute %.1f (paid part by part as income arrives)" % (t / 60.0))
		return
	# G (2026-12-08): no fixed target. "Behemoth" is a size/system-power
	# threshold. The small one comes in minute 25 to 38 (vision, 29 Dec: the
	# first Vanguard flies about minute 27 to 30). It is judged on the team's
	# income (bank + mined), whatever it spends it on; the farmers count too.
	var income0: float = econ.start_bank() + _st("mined")
	var farmers0: float = EconDefs.design_value(DesignLib.get_design("Prospector")) * FARMERS
	if _greed.small < 0.0 and income0 >= SMALL_BEHEMOTH + farmers0:
		_greed.small = t
		var sl := maxf(t / 60.0, _greed.order / 60.0 + EconDefs.print_time(SMALL_BEHEMOTH) / 60.0)
		print("[econ] greed: a small Behemoth (%d value) could launch about minute %.1f " % [SMALL_BEHEMOTH, sl])
		_check(sl > 25.0 and sl < 38.0, "greed timing: small Behemoth launches in minute 25-38 (%.1f)" % sl)
	if _greed.launch < 0.0 and _find("Lighthouse") > 0:
		_greed.launch = t
		print("[econ] greed: Prospectors printed at minutes %s" % str(_greed.prospectors))
		print("[econ] greed: preset Lighthouse (%d value) LAUNCHED at minute %.1f" % [int(EconDefs.design_value(DesignLib.get_design("Lighthouse"))), t / 60.0])
	# The bible prices a Behemoth at about 10,000. Keep farming and note when
	# the team's total income (bank + mined) has paid for four Prospectors and
	# a 10,000 Behemoth, plus its 8-minute print.
	if _greed.launch >= 0.0:
		# Stand-in for the big print absorbing refined stock as it arrives.
		for b in econ.team_bases(0):
			econ.set_materials(b, {}, econ.hold(b.ship_id).raw)
		var income: float = econ.start_bank() + _st("mined")
		var farmers: float = EconDefs.design_value(DesignLib.get_design("Prospector")) * FARMERS
		var need: float = BIBLE_BEHEMOTH + farmers
		if _greed.afford < 0.0 and income >= need:
			_greed.afford = t
			# Printing runs part by part alongside income, so it launches when the
			# last part is paid, or 8 minutes after ordering if that is later.
			var launch := maxf(t / 60.0, _greed.order / 60.0 + EconDefs.print_time(BIBLE_BEHEMOTH) / 60.0)
			print("[econ] greed: a 10,000-value Behemoth ordered at minute %.1f is fully paid and launches about minute %.1f (G: ~35 realistic). Income %.0f value/min from 4 Prospectors" % [_greed.order / 60.0, launch, _st("mined") / maxf(t / 60.0, 1.0)])
			_check(launch > 28.0 and launch < 45.0, "greed timing: 10,000 Behemoth launches in minute 28-45 (%.1f)" % launch)
			_finish()


func _count(design: String) -> int:
	var n := 0
	for id in arena.ships:
		if arena.ships[id].alive and arena.ships[id].design.name == design:
			n += 1
	return n


## When a Prospector is ordered, one Gleaner pilot will switch to it: the
## Gleaner flies home and is parked (removed) once its hold is empty.
func _retire_gleaner() -> void:
	for id in arena.ships:
		var s = arena.ships[id]
		if s.alive and s.design.name == "Gleaner" and not s.has_meta("retiring"):
			s.set_meta("retiring", true)
			econ.mining_off[id] = true
			_park(s)
			return


func _park(s: Node) -> void:
	while is_instance_valid(s) and (econ.used(s.ship_id) > 0.5 or econ.docked_base(s) == null):
		s.set_meta("farm_state", "home")
		econ.hold(s.ship_id)  # keep the hold alive
		await get_tree().physics_frame
		if econ.used(s.ship_id) <= 0.5 and econ.docked_base(s) != null:
			break
	if is_instance_valid(s):
		econ.store().stores.erase(s.ship_id)
		s.queue_free()


func _rocks_left() -> float:
	var a := 0.0
	var b := 0.0
	for r in econ.rock_info:
		a += r.amount
		b += r.start
	return a / maxf(b, 1.0)


class HudErrors extends Logger:
	var said: Array[String] = []
	func _log_error(_function: String, file: String, line: int, code: String, _rationale: String, _notify: bool, type: int, _back: Array[ScriptBacktrace]) -> void:
		if type == ERROR_TYPE_SCRIPT:
			said.append("%s:%d %s" % [file.get_file(), line, code])


## A friend's first seconds: the host sends single parts of its books before the
## first whole one. The display has to stand every order they come in: nothing
## yet, one part alone, one part missing.
var _hud_guard := ""   # "" = still drawing
func _hud_before_the_books(ship_id: int) -> void:
	var view := FakeView.new()
	view.econ = econ
	var whole: Dictionary = econ._snapshot()
	var layer := CanvasLayer.new()
	add_child(layer)
	var hud = preload("res://scripts/economy/econ_hud.gd").new()
	hud.view = view
	hud.set_process(false)
	hud.set_process_input(false)
	hud.set_process_unhandled_input(false)
	hud.set_process_unhandled_key_input(false)
	layer.add_child(hud)
	var cases := [{}, whole]
	for k in whole:
		cases.append({k: whole[k]})
		var less := whole.duplicate()
		less.erase(k)
		cases.append(less)
	var drawn := [0]
	hud.draw.connect(func(): drawn[0] += 1)
	var log := HudErrors.new()
	OS.add_logger(log)
	for c in cases:
		view.snap = c
		var had: Variant = arena.crew.get(1)
		arena.crew[1] = {"team": 0, "ship": ship_id, "seat": "helm", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
		hud.queue_redraw()
		await get_tree().process_frame
		await get_tree().process_frame
		if had == null:
			arena.crew.erase(1)
		else:
			arena.crew[1] = had
	OS.remove_logger(log)
	layer.queue_free()
	_hud_guard = "%d of %d pictures, errors: %s" % [drawn[0], cases.size(), log.said]
	_check(drawn[0] >= cases.size() and log.said.is_empty(), "the display stands a joined friend's first seconds, whatever part of the host's books is missing (%s)" % _hud_guard)


class FakeView extends Node:
	var snap := {}
	var econ: Node


## Vision, 29 Dec: what looks solid among the finds is solid, and a blow costs
## what the rule for hulls says, by speed and weight.
func _find_bodies(s: Node, wid: int) -> void:
	# Any ship of ours can be the one that broke, also one with a gun of no set side.
	var whole := 0
	for name: String in DesignLib.names():
		var h := BrokenHull.make(name, 5)
		whole += int(h.get_child_count() >= 2)
		h.free()
	_check(whole == DesignLib.names().size(), "every ship design can lie there broken (%d of %d)" % [whole, DesignLib.names().size()])
	var mine: Array = arena.find_bodies.filter(func(b): return b.wid == wid)
	_check(mine.size() == 2 and mine.all(func(b): return b.weight >= 6), "a broken ship is two solid halves (%s parts)" % [mine.map(func(b): return b.weight)])
	if mine.size() != 2:
		return
	var look: Array = econ.wrecks[wid].look
	var l := BrokenHull.layout(look[1], wid)
	var at := Transform3D(look[0], econ.wrecks[wid].pos)
	var bare := 0
	for p: Vector3i in l.owner:
		var w: Vector3 = at * ((l.poses[l.side[l.owner[p]]] as Transform3D) * ((Vector3(p) - l.middle) * 2.0))
		if not arena.rocks_near(w, int(s.system)).any(func(r): return w.distance_to(r[0]) <= r[1]):
			bare += 1
	l.plan.free()
	_check(bare == 0, "every square of it that is drawn is solid (%d are not)" % bare)
	var was: Array = [s.global_transform, s.velocity, s.hp.duplicate(), int(s.system), s.shield.duplicate() if "shield" in s and s.shield is Array else null]
	var fly := func(ball: Array, speed: float) -> Array:
		var way := Vector3(0.3, 1.0, 0.2).normalized()
		s.global_position = ball[0] + way * (ball[1] + s.radius + 14.0)
		s.velocity = -way * speed
		s.remove_meta("last_harm")
		var before := 0.0
		for h in s.hp:
			before += h
		for k in 600:
			s.global_position += s.velocity / 60.0
			arena._collide_rocks(s)
			if s.velocity.dot(way) >= 0.0:
				break
		var after := 0.0
		for h in s.hp:
			after += h
		return [s.velocity.dot(way) >= 0.0, before - after, str(s.get_meta("last_harm", ""))]
	var top: Array = mine[0].world[0]
	for b in mine[0].world:
		if (b[0] as Vector3).y > (top[0] as Vector3).y:
			top = b
	var soft: Array = fly.call(top, 7.0)
	var hard: Array = fly.call(top, 20.0)
	_check(soft[0] and soft[1] == 0.0 and hard[0] and hard[1] > 0.0 and hard[2] == "hit a broken ship at 20 m/s", "it stops a ship: 7 m/s only bumps, 20 m/s costs %.0f (%s)" % [hard[1], hard[2]])
	# The rack a cache hangs on: nearly nothing, so nearly no harm.
	var racks: Array = range(arena.rocks.size()).filter(func(i): return i < arena.rock_info.size() and arena.rock_info[i].get("rock_kind", "") == "rack")
	if not racks.is_empty():
		s.system = int(arena.rock_info[racks[0]].system)
		var bump: Array = fly.call(arena.rocks[racks[0]], 8.0)
		var crash: Array = fly.call(arena.rocks[racks[0]], 20.0)
		_check(bump[0] and bump[1] == 0.0 and crash[0] and crash[2].begins_with("hit a cargo rack at") and crash[1] < hard[1] * 0.4, "a cargo rack stops a ship too, and costs less: 8 m/s nothing, flown at 20 m/s %.0f (%s)" % [crash[1], crash[2]])
	_check(is_equal_approx(FindBody.harm(20.0, 10, 2), 36.0) and FindBody.harm(8.0, 10, 2) == 0.0, "the rule for hulls: a ship of 10 parts takes 36 from a rack at 20 m/s")
	s.global_transform = was[0]
	s.velocity = was[1]
	s.system = was[3]
	for i in s.hp.size():
		s.hp[i] = was[2][i]
