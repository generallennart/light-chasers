extends "res://scripts/tutorial/drill_vault.gd"
## TRAINING: FIRST MATCH (specs/first-match-plan.md, vision 28 Dec 2026): a short
## whole match in the game's own rules, one goal after another. A card names a goal
## and why, never keys; F1 and Enter open the sheet that shows how ("glance").
## Only here: a real match gives nobody goals (G 9 Dec, Q37).
##
## Arranged, and the cards say so: their Outpost is SILENT, their other ships are
## away, and the Core has to be held for HOLD seconds only.

const HOLD := 30.0             # s their Core has to stay in your vault here
const GUARD_OUT := 1500.0      # m from their Outpost to the ship that guards it
const COMES := 1400.0          # m from its post: this near, it flies at you. Round the far side you get past
const BACK_FROM := 800.0       # m from your Outpost to the ship that wants the Core back
const FIGHTER := "Ranger"       # the ship the card names
const NEAR_BASE := 700.0       # m: you are at their Outpost
const Mine := preload("res://scripts/tutorial/act_mine.gd")
const Fight := preload("res://scripts/tutorial/act_fight.gd")

var _worth0 := 0.0             # what your team had built when goal 3 began
var _ship0 := 0                # the ship you flew then
var _silent := false
var _lost := 0                 # ships of yours lost on the way
var _mine_id := 0
var _price := {}               # what the fighter costs
var _paid_in := false          # your ore has reached your Outpost: the bank is your own from here


## Your ship is the one you are in: a printed one, or the next after a loss.
func my_ship() -> Node:
	var m := me()
	for k in ["ship", "walk"]:
		var s = arena.ships.get(int(m.get(k, 0)))
		if s != null and is_instance_valid(s) and s.team == int(m.get("team", 0)) and not s.design.get("base", false):
			ids["me"] = s.ship_id
	return super.my_ship()


## Ships and people die here as in any match.
func real_danger() -> bool:
	return tut.lesson == self and tut.step_i > 0


func setup_host() -> void:   # in the miner Flight School's acts set up, not the vault's Ranger
	var s := my_ship()
	if s == null:
		return
	s.remove_meta("tutorial_safe")
	place(s, tut.world(tut.ship_local))
	s.velocity = Vector3.ZERO
	_mine_id = s.ship_id
	_silence()
	for a in OS.get_cmdline_user_args():   # dev: opened at a later goal, by --tutorial-step
		var id: String = a.trim_prefix("--tutorial-step=")
		if id in ["gate", "guard", "core", "carry"]:
			s = arena.ships[arena.spawn_design(s.team, FIGHTER, s.global_position + Vector3(0, 0, 200), 0.0, 0, DesignLib.get_design(FIGHTER), tut.home_sys)]
			arena._put_in_seat(1, s.ship_id, "helm")
		if id == "gate" or id == "carry":
			arena.galaxy.place(s, tut.home_sys if id == "gate" else _their_sys(), _gate(id == "gate") + Vector3(0, 0, 3000))
		elif id == "guard":
			arena.galaxy.place(s, _their_sys(), them().global_position + (_guard_place() - them().global_position) * 6.0)
		elif id == "core":
			arena.galaxy.place(s, _their_sys(), _by_hole())
		if id == "carry":   # their Core aboard, half way home
			_core(RIVAL).merge({"state": "carried", "carrier": s.ship_id, "base": 0}, true)


## Half a hold is mined already (the card says so): a whole one is 4 minutes in
## front of one rock.
func _half_hold() -> void:
	var s := my_ship()
	if s == null:
		return
	Storage.current.store(s.ship_id).clear()
	Storage.current.put(s, Mine.ORE, Storage.current.room_for(s, Mine.ORE) * (0.9 if "--first-quick" in OS.get_cmdline_user_args() else 0.5))


# --- Their side -----------------------------------------------------------------

func _their_sys() -> int:
	return arena.galaxy.home_system(RIVAL)


## Their Outpost after a friend's raid: no gun, no shield, nobody aboard, a hole
## in its wall. Its vault, its rooms and its Core are the game's own.
func _silence() -> void:
	var b: Node = _rules().home_base(RIVAL)
	if b == null:
		return
	_silent = true
	ids["them"] = b.ship_id
	_before = {"ships": {}}
	b.drones_down = PackedStringArray(b.seats())
	for i in b.types.size():
		if Vector3i(b.cells[i]) == HOLE:
			b._destroy_part.rpc(i)
	_disarm()


func _guard_place() -> Vector3:
	var b := them()
	var gate: Vector3 = arena.galaxy.jump_point(_their_sys(), tut.home_sys)
	var d: Vector3 = gate - b.global_position
	d.y = 0.0
	return b.global_position + d.normalized() * GUARD_OUT


func _enemy(role: String, sys: int, at: Vector3, to: Vector3) -> Node:
	var d: Vector3 = to - at
	var plan: Dictionary = DesignLib.normalize(Fight.SCOUT)
	plan["name"] = "Scout"   # a ship of the other team, no pirate
	var id: int = arena.spawn_design(RIVAL, "Scout", at, atan2(-d.x, -d.z), 0, plan, sys)
	ids[role] = id
	var o: Node = arena.ships.get(id)
	o.set_meta("tutorial_pirate", true)   # as gentle as the scout of FLYING AND FIGHTING
	return o


func _send_guard() -> void:
	_enemy("guard", _their_sys(), _guard_place(), them().global_position)


func _send_back() -> void:
	var b := _own_base()
	var d: Vector3 = arena.galaxy.jump_point(tut.home_sys, _their_sys()) - b.global_position
	d.y = 0.0
	_enemy("last", tut.home_sys, b.global_position + d.normalized() * BACK_FROM, b.global_position)


## The two enemies of this match fly themselves, as in any match.
func lets_fly(s: Node) -> bool:
	return s.ship_id in [int(ids.get("guard", -1)), int(ids.get("last", -1))]


func _send_off() -> void:
	var b := them()
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team != RIVAL or o == b or not o.alive or o.stowed or lets_fly(o):
			continue
		o.velocity = Vector3.ZERO
		# Behind their Outpost and far out: a parked enemy near the way would
		# hold up your cruise.
		if o.global_position.distance_to(b.global_position) < 15000.0:
			arena.galaxy.place(o, _their_sys(), b.global_position - (_guard_place() - b.global_position).normalized() * (25000.0 + 400.0 * (int(id) % 10)))


func seat_input(_s: Node, _seat: String) -> bool:
	return false


func before_simulate(_s: Node) -> void:
	pass


func tick(delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	var s := my_ship()
	if s != null and s.ship_id != _mine_id:
		if arena.ships.get(_mine_id) == null or not arena.ships[_mine_id].alive:
			_lost += 1
			_pay_again()
		_mine_id = s.ship_id
		# Two jumps in its tanks, as in the ships a match begins with: a print
		# has none and would stand 60 s at each gate.
		arena.economy.jumps_left[s.ship_id] = maxi(int(arena.economy.jumps_left.get(s.ship_id, 0)), EconDefs.START_JUMPS)
	var r := _rules()
	var c := _core(RIVAL)
	if _silent and them() != null and r.winner == -2:
		_send_off()
		_disarm()
		if str(c.get("state", "")) != "captured":
			c["countdown"] = HOLD   # it starts to run in your vault
	for role in ["guard", "last"]:
		var o := ship_of(role)
		if o != null and o.alive:
			var at: Vector3 = _guard_place() if role == "guard" else _own_base().global_position
			if s != null and arena.galaxy.ship_system(s) == arena.galaxy.ship_system(o) and s.global_position.distance_to(at) < COMES:
				at = s.global_position   # it comes to meet you
			r._bot_state[o.ship_id] = {"goal": "guard", "dest": at, "sys": arena.galaxy.ship_system(o), "at": r.clock + 5.0}
	_short_bank()


## Until your load is in, your Outpost is short of just that load for the
## fighter: your ore buys it (QA, 29 Dec: the bank paid it from the first second).
func _short_bank() -> void:
	var b := _own_base()
	if _paid_in or b == null or tut.lesson != self:
		return
	if tut.step().get("id", "") not in ["intro", "ore", "home"] or _in_own_dock():
		_paid_in = true
		return
	if _price.is_empty():
		_price = EconDefs.design_cost(DesignLib.flying(DesignLib.get_design(FIGHTER)))
	var over: float = arena.economy.team_refined(b.team).get("ferrite", 0.0) - short_of(_price, _load())
	if over > 0.0:
		Storage.current.take(b, "ferrite", over)


## What the bank holds then: the price without nine tenths of a load.
static func short_of(cost: Dictionary, hold: float) -> float:
	return maxf(0.0, float(cost.get("ferrite", 0)) - 0.9 * hold)


## A full hold of the ship you mine with, in ore.
func _load() -> float:
	var s := my_ship()
	return 0.0 if s == null else Storage.current.count(s, Mine.ORE) + Storage.current.room_for(s, Mine.ORE)


func _in_own_dock() -> bool:
	return my_ship() != null and Economy.current.docked_base(my_ship()) == _own_base()


## A fighter lost on the way: the bank can pay the next one at once.
func _pay_again() -> void:
	var b := _own_base()
	var have: Dictionary = arena.economy.team_refined(b.team)
	var cost: Dictionary = EconDefs.design_cost(DesignLib.flying(DesignLib.get_design(FIGHTER)))
	for m in cost:
		Storage.current.put(b, m, maxf(0.0, float(cost[m]) - float(have.get(m, 0.0))))


# --- What the goals ask ------------------------------------------------------------

func _full() -> float:
	var s := my_ship()
	if s == null or Storage.current == null:
		return 0.0
	return 1.0 if arena.economy.hold_full(s) else clampf(Storage.current.fill(s) / maxf(1.0, Storage.current.squares_total(s)), 0.0, 0.99)


func _unloaded() -> bool:
	var s := my_ship()
	return s != null and Economy.current.docked_base(s) == _own_base() and _full() < 0.5


## What your team's ships and prints are worth, in Ferrite and Volatiles.
func _worth() -> float:
	var w := 0.0
	for s in arena.ships.values():
		if s.team == int(me().get("team", 0)) and s.alive and not s.design.get("base", false):
			for i in s.types.size():
				if not s.ghost[i]:
					w += EconDefs.value_of(EconDefs.part_cost(s.types[i]))
	for j in arena.economy.prints:
		if j.team == int(me().get("team", 0)):
			w += float(j.paid)
	return w


## Paid for, and you fly it. A yard only prints whole ships, it adds no
## gun to the one you have, and a lesson has no builder (MatchBuilder.refusal).
func _armed() -> bool:
	return _worth() > _worth0 + 1.0 and my_ship() != null and my_ship().ship_id != _ship0


func _in_their_sys() -> bool:
	return my_ship() != null and arena.galaxy.ship_system(my_ship()) == _their_sys()


func _gate(to_them: bool) -> Vector3:
	return arena.galaxy.jump_point(tut.home_sys, _their_sys()) if to_them else arena.galaxy.jump_point(_their_sys(), tut.home_sys)


func _guard_gone() -> bool:
	return ship_of("guard") == null or not ship_of("guard").alive


func _past_guard() -> bool:
	return _guard_gone() or (_in_their_sys() and my_ship().global_position.distance_to(them().global_position) < NEAR_BASE)


## Where goal 7 leads from here: the gate, then your Outpost.
func _way_home() -> Variant:
	if my_ship() == null:
		return null
	if not _aboard_own():
		# Beside the hole its own words lead you out; then your ship.
		return my_ship().global_position if ctl()._crew_overlay.space_said.is_empty() else null
	return _gate(false) if _in_their_sys() else _own_base().global_position


func _aboard_own() -> bool:
	return my_ship() != null and my_ship().ship_id in [int(me().get("ship", 0)), int(me().get("walk", 0))]


func _minutes() -> int:
	return int(_rules().CORE_COUNTDOWN / 60.0)


## The match's own end page, null before it stands.
func _end_page() -> Control:
	return _rules()._hud._end if _rules()._hud != null else null


func _page_closed() -> bool:
	return _end_page() != null and not _end_page().visible


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if _rules().winner != 0:
		out.append("end/the match was not won: %d" % _rules().winner)
	if "--tutorial-lose" in OS.get_cmdline_user_args() and _lost < 1:
		out.append("end/no ship was lost")
	return out


# --- Autoplay ---------------------------------------------------------------------

func _dist(p: Vector3) -> float:
	return my_ship().global_position.distance_to(p) if my_ship() != null else INF


## Cruise and fly to a point as a pilot would, and stop `near` m from it.
func _fly_to(p: Vector3, near: float, limit := 400.0) -> void:
	var cruise := Keybinds.key("cruise")
	var said := [0.0]
	var was := [false]
	await until(func():
		if my_ship() == null or not seated("helm"):
			return true
		var v: float = my_ship().velocity.length()
		if nose_off(p) > 2.4:   # straight behind, the stick has no side to turn to
			aim_step(my_ship().global_position + my_ship().global_basis.x * 200.0)
		else:
			aim_step(p)
		# Shift boosts near an enemy and cruises elsewhere; which of the two is
		# settled when it goes down, so let go once when that changes.
		var fight: bool = ShipSystems.shift_fight(my_ship(), arena)
		var far: float = near + 120.0 if fight else maxf(near + 150.0, v * (2.2 + 4.0 * get_process_delta_time()))   # at few pictures a second it let go too late and flew past, again and again
		key(cruise, fight == was[0] and nose_off(p) < 0.25 and _dist(p) > far)
		was[0] = fight
		key(KEY_W, nose_off(p) < 0.6 and _dist(p) > near + v * v / 60.0)
		key(KEY_S, _dist(p) < near + v * v / 60.0 and v > 6.0)
		said[0] += get_physics_process_delta_time()
		if said[0] > 15.0:
			said[0] = 0.0
			print("[first] %.0f m to go, %.0f m/s, nose %.2f, clock %.0f s" % [_dist(p), v, nose_off(p), _rules().clock])
		return _dist(p) < near and v < 12.0, limit)
	for k in [cruise, KEY_W, KEY_S]:
		key(k, false)


func _solve_mine() -> void:
	var m: Node = tut.lessons[1]
	await _fly_to(m.rock_pos(), float(arena.rocks[m._rock][1]) + 75.0, 120.0)
	await m._solve_laser()
	await until(func(): aim_step(m.rock_pos()); return _full() >= 1.0, 300.0)
	print("[first] hold %.2f %s, clock %.0f s" % [_full(), str(Storage.current.store(my_ship().ship_id)), _rules().clock])


func _solve_unload() -> void:
	var b := _own_base()
	await _fly_to(b.global_position, b.radius + my_ship().radius + 60.0, 200.0)
	await until(_unloaded, 60.0)


## Dev: --yard-guide=DIR saves the pictures of THE YARD's sheet (tools/guides/yard_shots.sh).
func _yard_shots() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--yard-guide="):
			return a.trim_prefix("--yard-guide=")
	return ""


func _snap_yard(what: String, wait: float) -> void:
	await get_tree().create_timer(wait).timeout
	tut.hud.visible = false
	for _k in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_yard_shots(), what])
	tut.hud.visible = true


func _solve_print() -> void:
	var yard: Control = arena.economy.view.hud._yard
	if _yard_shots() != "":
		await _snap_yard("dock", 0.6)
	await until(func(): return arena.economy.quote(int(me().team), FIGHTER).full, 90.0)   # your ore is refined first
	print("[first] the yard can print, clock %.0f s" % _rules().clock)
	if _yard_shots() != "":
		yard.category = "Allrounder"
		yard.selected = FIGHTER
		yard._user_picked = true
		yard.open()
		await _snap_yard("pick", 1.0)
	arena.economy.ask_print(FIGHTER)
	if _yard_shots() != "":
		await _snap_yard("wait", 9.0)
		yard.visible = false
		var rock: Vector3 = tut.lessons[1].rock_pos()   # off to the rocks meanwhile
		await until(func(): aim_step(rock); return nose_off(rock) < 0.05, 12.0)
		key(KEY_W, true)
		await _snap_yard("wait_fly", 3.0)
		key(KEY_W, false)
	var got := [null]
	await until(func():
		for s in arena.ships.values():
			if s.team == int(me().get("team", 0)) and s.alive and str(s.design.get("name", "")) == FIGHTER and arena.galaxy.ship_system(s) == tut.home_sys:
				got[0] = s
		return got[0] != null, 120.0)
	print("[first] %s printed, clock %.0f s" % [FIGHTER, _rules().clock])
	if _yard_shots() != "" and got[0] != null:
		await _snap_yard("parked", 2.0)
		yard.open()
		await _snap_yard("take", 1.0)
		yard.visible = false
	if got[0] != null:   # the yard's own button: "Take the parked spare"
		arena.request_seat(got[0].ship_id, "helm")
		if _yard_shots() != "":
			await _snap_yard("aboard", 4.0)


## Off from your Outpost before you cruise: through it is a crash.
func _clear_base() -> void:
	var b := _own_base()
	var d: Vector3 = my_ship().global_position - b.global_position
	if not _in_their_sys() and d.length() < b.radius + 350.0:
		await _fly_to(b.global_position + d.normalized() * (b.radius + 500.0), 80.0, 120.0)


func _solve_jump(to_them: bool) -> void:
	await _clear_base()
	await _fly_to(_gate(to_them), 450.0, 500.0)
	await tap(Keybinds.key("jump"))
	await until(func(): return _in_their_sys() == to_them, 90.0)


## Across from the hole in their wall.
func _by_hole() -> Vector3:
	var out: Vector3 = them().global_basis * Vector3(-1, 0, 0)
	out.y = 0.0
	return _hole_world() + out.normalized() * (ACROSS + my_ship().radius)


## Your ship is gone: the match wakes you at your Outpost, you take another
## ship from the yard (its button "Take the parked spare") and come back.
func _solve_again() -> void:
	await until(func(): return float(me().get("dead", 0.0)) <= 0.0 and (walking() or seated()), 120.0)
	if not seated("helm"):
		await _solve_print()   # another fighter, if the bank can pay for one
	if not seated("helm"):
		var best: Node = null
		for s in arena.ships.values():
			if s.team != int(me().get("team", 0)) or not s.alive or s.design.get("base", false) or arena.galaxy.ship_system(s) != tut.home_sys:
				continue
			if best == null or EconDefs.design_value(s.design) > EconDefs.design_value(best.design):
				best = s
		print("[first] ship lost, clock %.0f s: on in %s" % [_rules().clock, best.display_name() if best != null else "nothing"])
		if best != null:
			arena.request_seat(best.ship_id, "helm")
			await until(func(): return seated("helm"), 10.0)
	if not _in_their_sys():
		await _solve_jump(true)


func _solve_past() -> void:
	if "--tutorial-lose" in OS.get_cmdline_user_args() and _lost == 0:
		var s := my_ship()   # its power core goes: that is a ship's end
		for i in s.types.size():
			if Defs.family(s.types[i]) in ["reactor", "helm", "bridge", "command"]:
				s.damage_module(i, 9999.0, 0.0, arena)
		await wait(2.0)
		await _solve_again()
	if "--first-slip" in OS.get_cmdline_user_args():   # round, and in from the far side
		var b: Vector3 = them().global_position
		var out: Vector3 = (_guard_place() - b).normalized()
		var side: Vector3 = out.cross(Vector3.UP)
		if (my_ship().global_position - b).dot(side) < 0.0:
			side = -side
		await _fly_to(b + side * 4500.0, 500.0, 300.0)
		await _fly_to(b - out * 2500.0, 500.0, 200.0)
		await _fly_to(_by_hole(), 20.0, 400.0)
		return
	var g := ship_of("guard")
	await _fly_to(g.global_position, 1450.0, 200.0)
	await _beat("guard")
	await _fly_to(_by_hole(), 20.0, 400.0)


## Lock on, as FLYING AND FIGHTING teaches, and hold the trigger.
func _beat(role: String) -> void:
	var t0: float = _rules().clock
	var f: Node = Fight.new()
	f.arena = arena
	f.tut = tut
	add_child(f)
	for tries in 6:
		if f._dead(role) or not seated("helm"):
			break
		await until(func():
			if ship_of(role) == null or my_ship() == null or f._dead(role):
				return true
			aim_step(ship_of(role).global_position)
			key(KEY_W, true)
			return _dist(ship_of(role).global_position) < 420.0, 90.0)
		key(KEY_W, false)
		await f._lock_solve(role)
		await f._hold_fire_until(func(): return f._dead(role) or not seated("helm") or not f._locked_on(role), 120.0)
	print("[first] %s %s after %.0f s, your ship at %.0f %%" % [role, "beaten" if f._dead(role) else "not beaten", _rules().clock - t0, 100.0 * (my_ship().rest_fraction() if my_ship() != null else 0.0)])
	f.queue_free()


## Straight off from the ship first: the Gleaner's hatch sits in a notch.
func _round_own_hull(at: Vector3) -> Vector3:
	var p: Vector3 = _suit_pos()
	var off: Vector3 = p - my_ship().global_position
	if off.length() < my_ship().radius + 3.0:
		return p + off.normalized() * 10.0
	return super._round_own_hull(at)


func _solve_core() -> void:
	await _solve_theirs()
	await _solve_carry()


## Out by the hole, over to your own hatch, back to the cockpit.
func _solve_back() -> void:
	if walking() and _aboard():
		await _walk_tile(_outer())
		key(KEY_W, true)   # on through the hole
		await until(func():
			if my_local() == null:
				return true
			var d: Vector3 = Interior.tile_center(HOLE) - (my_local() as Vector3)
			ctl()._walk_yaw = atan2(-d.x, -d.z)
			return _outside(), 8.0)
		key(KEY_W, false)
	if _outside():
		key(KEY_W, true)
		await until(func():
			if _suit_pos() != null and _hatch_out() != null:
				_look_suit(_hatch_out())
			return ctl()._eva_entry().get("ship") == super.my_ship(), 60.0)
		key(KEY_W, false)
		await tap(Keybinds.key("use"))
		await until(func(): return walking() and not _outside(), 8.0)
	if walking():
		await walk_to(my_ship(), first_part(my_ship(), "helm"), 30.0)
		await tap(Keybinds.key("man"))
		await until(func(): return seated("helm"), 5.0)


func _solve_home() -> void:
	await _solve_back()
	if _in_their_sys():
		await _solve_jump(false)
	var b := _own_base()
	await _fly_to(b.global_position, b.radius + 200.0, 500.0)


func steps() -> Array:
	var mine_act: Node = tut.lessons[1]
	return [
		{"id": "intro", "card": true, "title": "FIRST MATCH",
			"text": "A whole match, only shorter, about 20 minutes: one goal after another. You win when their Core has been in your vault long enough. If you don't know how, press F1, then Enter: a page of pictures shows it."},
		{"id": "ore", "enter": _half_hold, "glance": "mining:stop,laser,collect", "text": "**#n  Fill your hold with ore.** Half of it is full already. Everything your team builds is paid with ore.",
			"check": func(): return _full() >= 1.0, "progress": _full,
			"marker": mine_act.rock_pos, "label": "ORE",
			"solve": _solve_mine, "limit": 60.0},
		{"id": "home", "glance": "yard:dock", "text": "**#n  Bring it home.** Ore in your Outpost belongs to the whole team.",
			"check": _unloaded,
			"marker": func(): return _own_base().global_position, "label": "YOUR OUTPOST",
			"solve": _solve_unload, "limit": 60.0},
		{"id": "print", "glance": "yard", "enter": func(): _worth0 = _worth(); _ship0 = my_ship().ship_id if my_ship() != null else 0,
			"text": "**#n  Spend it at your yard.** It prints ships: a %s takes %d s. Then fly it, alone is fine here." % [FIGHTER, int(EconDefs.print_time(EconDefs.design_value(DesignLib.get_design(FIGHTER))))],
			"check": _armed,
			"solve": _solve_print, "limit": 60.0},
		{"id": "gate", "glance": "travel:cruise,arrive,jump", "text": "**#n  Fly to their system.** Their Core is there.",
			"check": _in_their_sys,
			"marker": func(): return _gate(true) if not _in_their_sys() else null, "label": "JUMP GATE",
			"solve": func(): await _solve_jump(true), "limit": 60.0},
		{"id": "guard", "glance": "flying:lock,circle,fire", "enter": _send_guard, "text": "**#n  One ship guards it.** Break it, or get past it.",
			"check": _past_guard,
			"marker": func(): return them().global_position if _in_their_sys() else _gate(true), "label": func(): return "THEIR OUTPOST" if _in_their_sys() else "JUMP GATE",
			"solve": _solve_past, "limit": 60.0},
		{"id": "core", "glance": "vault:grab,carry", "text": "**#n  Take their Core.** This Outpost is SILENT: friends raided it. Alone you can't break one.",
			"check": func(): return _theirs() == "carried",
			"marker": func(): return part_world(them(), _vault(them())) if _in_their_sys() else _gate(true), "label": func(): return "THEIR VAULT" if _in_their_sys() else "JUMP GATE",
			"solve": _solve_core, "limit": 90.0},
		{"id": "carry", "glance": "match:loose,steal", "text": "**#n  Carry it home.** Your ship took it over at the hole: climb back aboard. It slows you, and everyone knows who has it.",
			"check": func(): return _theirs() == "captured",
			"marker": _way_home, "label": func(): return "YOUR SHIP" if not _aboard_own() else "JUMP GATE" if _in_their_sys() else "YOUR OUTPOST",
			"solve": _solve_home, "limit": 90.0},
		{"id": "hold", "glance": "match:steal,end", "enter": _send_back, "text": "**#n  Keep it for %d s.** In a real match it is %d minutes. A red ship comes to take it back." % [int(HOLD), _minutes()],
			"check": func(): return _rules().winner != -2,
			"solve": func(): await until(func(): return _rules().winner != -2, HOLD + 20.0), "limit": 60.0},
		{"id": "won", "over": true, "text": "**You won.** In a real match nobody gives you goals, and their Outpost shoots back.",
			"check": _page_closed,
			"solve": func(): await wait(3.0); _end_page().find_child("Leave", true, false).pressed.emit(), "limit": 40.0},
	]
