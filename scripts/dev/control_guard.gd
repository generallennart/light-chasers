extends Node
## The big control room is a gun seat (vision 25 Dec): you look from over a linked
## gun, with its crosshair, one bar for each gun, and one click fires all that bear.
## Needs a display (xvfb):
##   --offline --scenario=1 --test-mode --no-loading --my-ship=Ranger --enemy-ship=Ranger --control-guard[=DIR]
## The ship is a Vanguard with a control_l on its roof: two guns up, two below.

var arena: Node
var dir := ""
var ctl: Node
var me: Node
var foe: Node
var _at := Vector3(0, 0, -200)
var _bad := ""
var _broken := -1
var _dry: Array = []


func _ready() -> void:
	await get_tree().create_timer(2.0).timeout
	ctl = arena.controller
	var pid := multiplayer.get_unique_id()
	var old: Node = arena.ships.get(int(arena.crew[pid].ship))
	foe = arena.ships.get(arena._nearest_enemy(old.team, old.global_position))
	# The Vanguard of v0.20: the numbers below are its guns', whatever the preset becomes.
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://scripts/dev/control_guard_ship.json"))
	for c: Array in d.cells:
		for k in [1, 2, 3, 6]:
			c[k] = int(c[k])
	d.name = "Vanguard with a control room"
	for c in d.cells.duplicate():
		if c[4] == "gun1":
			d.cells.append(["control_l", c[1], c[2], c[3] + 7, "", ""])
			break
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": old.team, "design": d.name, "design_data": d, "slot": 0, "pos": old.global_position + Vector3(0, 150, 0), "yaw": 0.0})
	me = arena.ships[id]
	for s in [me, foe]:
		s.set_meta("tutorial_safe", true)
	await _wait(0.3)
	arena._put_in_seat(pid, id, "control")
	# A pilot who does nothing, and hands enough for every system.
	for k in 8:
		arena.crew[9001 + k] = {"team": old.team, "ship": id, "seat": "helm" if k == 0 else "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	me.target_id = foe.ship_id
	get_window().size = Vector2i(1366, 768)
	await _wait(1.5)
	var guns: Array = ControlLinks.guns_at(me, "control")
	print("guns ", guns.map(func(i): return [ControlLinks.gun_name(me, i), me.types[i], me.cell_pos(i)]), " control_guns ", me.control_guns)
	_check(guns.size() == 4 and me.control_guns, "four guns are linked to the seat")
	var first: int = ctl.eye_gun(me, "control")
	_check(first >= 0 and me.cell_pos(first).y >= guns.map(func(i): return me.cell_pos(i).y).max(), "the view is from the highest gun")
	_check(ctl._camera.global_position.distance_to(me.global_transform * me.cell_pos(first)) < 8.0, "the eye sits over that gun")
	_check(ctl._volley_bar.tiles_now.size() == 4 and ctl.gun_sight.from_now.contains(ControlLinks.gun_name(me, first)), "a bar for each gun, and the view's gun is named: %s, '%s'" % [ctl._volley_bar.tiles_now, ctl.gun_sight.from_now])
	_bars(guns, first)
	await _snap("1_ahead")
	# One click: every gun that bears, together.
	arena.sim_fired.clear()
	var ok: int = guns.filter(func(i): return ctl._eye_bears(me, i)).size()
	for i in guns:
		me.cooldown[i] = 0.0
	await _wait(0.2)
	var cd0: Array = guns.map(func(i): return me.cooldown[i])
	ctl._volley += 1
	await _wait(0.15)
	var shot: int = guns.filter(func(i): return me.cooldown[i] > 0.0).size()
	_check(ok >= 2 and shot == ok, "one click fires the %d of 4 guns that bear (%d did, %s)" % [ok, shot, cd0])
	# Count and wait take only guns that can fire: one broken, one slow that looks away.
	_broken = guns[1]
	for i in guns:
		me.cooldown[i] = 0.0
	me.cooldown[guns[3]] = 4.0
	await _wait(0.3)
	_check(ctl._volley_bar.head_now.contains("1/3 GUNS CAN HIT IT"), "one broken, one looking away, the tractor is no gun: '%s'" % ctl._volley_bar.head_now)
	_check(ctl.seat_charge(me, "control") >= 1.0, "the volley does not wait for a gun that looks away (%.2f)" % ctl.seat_charge(me, "control"))
	_broken = -1
	# The target goes below: the eye follows to a belly gun, but not before 3 s.
	await _wait(3.2)
	var t0 := Defs.game_time()
	_at = Vector3(0, -70, 185)
	while ctl.eye_gun(me, "control") == first and Defs.game_time() - t0 < 6.0:
		await get_tree().process_frame
	var second: int = ctl.eye_gun(me, "control")
	_check(second != first and me.cell_pos(second).y < 0.0, "the target below: the view goes to a gun under the hull")
	var t1 := Defs.game_time()
	_at = Vector3(0, 0, -200)
	await _wait(0.6)
	await _snap("2_too_soon")
	while ctl.eye_gun(me, "control") == second and Defs.game_time() - t1 < 6.0:
		await get_tree().process_frame
	_check(Defs.game_time() - t1 > 2.7, "it moves again after %.1f s, not sooner than 3" % (Defs.game_time() - t1))
	_at = Vector3(0, -70, 185)
	await _wait(4.0)
	_check(ctl._camera.global_position.y < (me.global_transform * me.cell_pos(ctl.eye_gun(me, "control"))).y, "under the hull the eye sits below the gun, not in our rooms")
	_bars(guns, ctl.eye_gun(me, "control"))
	await _snap("3_below")
	await _one_gunner(guns)
	# The pilot leaves: the head says why nothing fires.
	for k in 8:
		arena.crew.erase(9001 + k)
	await _wait(14.0)
	_check(ctl._volley_bar.head_now.ends_with(" OFF: NO PILOT") and me.offline_note("control").contains("in the bridge"), "nobody flies: '%s'" % ctl._volley_bar.head_now)
	await _snap("4_off")
	print("CONTROL GUARD %s" % ("PASS" if _bad == "" else "FAIL: " + _bad))
	get_tree().quit(0 if _bad == "" else 1)


## One gunner with three guns on the roof and nothing loaded: each place fits beside
## its state, none is written twice, and a ready tractor makes no volley ready.
func _one_gunner(guns: Array) -> void:
	var seats: Array = guns.map(func(i): return me.seat_of[i])
	for i in guns:
		me.seat_of[i] = "gun2"
	_dry = guns.filter(func(i): return me.types[i] != "tractor")
	await _wait(1.0)
	await _snap("5_one_gunner")
	var at: Dictionary = ctl._volley_bar.places_now
	print("    ", at.values(), "  ", ctl._volley_bar.head_now)
	_check(guns.all(func(g): return at.has(g) and float(at[g][1]) <= float(at[g][2]) - 14.0), "each place fits beside its state: %s" % [at.values()])
	_check(not ctl._volley_bar.head_now.contains("READY"), "nothing loaded, a tractor alone is no volley: '%s'" % ctl._volley_bar.head_now)
	_dry = []
	for k in guns.size():
		me.seat_of[guns[k]] = seats[k]


## Every bar has its gun's number and its weapon, in the same order whatever happens,
## the eye stands on the view's one, and the target part's words cross no bracket.
var _order: Array = []
func _bars(guns: Array, eye: int) -> void:
	var t: Dictionary = ctl._volley_bar.tiles_now
	print("    ", t.values())
	var order: Array = t.keys()
	var same := order.duplicate()
	same.sort()
	var good: bool = same == guns and (_order.is_empty() or order == _order)
	_order = order
	for k in range(1, order.size()):   # a gunner's guns stand side by side, under one number
		var st: String = me.seat_of[order[k]]
		good = good and (st == me.seat_of[order[k - 1]] or not order.slice(0, k).any(func(i): return me.seat_of[i] == st))
	for g in guns:
		var want := "%s %s" % [ControlLinks.gun_num(me, g), Clarity.part_name(me.types[g]).to_upper()]
		good = good and str(t.get(g, "")).begins_with(want) and str(t.get(g, "")).contains("<view>") == (g == eye)
	_check(good, "each bar: number, weapon, the eye on the view's gun")
	var names := {}
	for g in guns:
		names[ControlLinks.gun_name(me, g)] = true
	_check(names.size() == guns.size() and names.keys().any(func(n): return n.contains(" LOW ")), "no two guns have one name: %s" % [names.keys()])
	var mk: Control = ctl._markers
	_check(not mk.on_corner(mk.part_rect, Clarity.bracket_now()), "TARGET PART lies on no corner of the bracket")


func _check(ok: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if ok else "BAD ", what])
	if not ok and _bad == "":
		_bad = what


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _snap(what: String) -> void:
	await _wait(0.4)
	if dir != "":
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, what])


func _physics_process(_d: float) -> void:
	if me == null or not is_instance_valid(foe):
		return
	foe.global_position = me.global_position + me.global_basis * _at
	for s in [me, foe]:
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
		s.fuel = maxf(s.fuel, 50.0)
		for i in s.types.size():
			s.hp[i] = s.max_hp[i] if s != me or i != _broken else 0.0
			s.store[i] = 0.0 if s == me and i in _dry else s.store_max[i]
	for i in foe.cooldown.size():
		foe.cooldown[i] = 9.0
	# The mouse stays on the target.
	if ctl.eye_gun(me, "control") >= 0:
		var to: Vector3 = (me.global_basis.inverse() * (foe.global_position - ctl._turret_pos(me, "control"))).normalized()
		ctl._aim_yaw = atan2(-to.x, -to.z)
		ctl._aim_pitch = clampf(asin(clampf(to.y, -1.0, 1.0)), -1.3, 1.3)
