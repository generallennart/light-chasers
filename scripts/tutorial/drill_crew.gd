extends "res://scripts/tutorial/act_fight.gd"
## TRAINING: CREW AND REPAIRS (G 2026-12-18, aspect list with vision).
## Aboard a Ranger (two decks; the Gleaner has one): stand up, mend a broken
## thruster, put out a fire, seal a hull breach, climb a ladder, peek at the
## deck below, man the cannon, leave it empty. Trouble starts one job at a time, so each
## job reads alone. About two minutes (reading pace).

const SHIP := "Ranger"

var _thr := -1
var _fire_tile := Vector3i.ZERO
var _breach_tile := Vector3i.ZERO


func setup_host() -> void:
	var old := my_ship()
	if old == null:
		return
	var p: Vector3 = old.global_position + Vector3(0, 0, -150).rotated(Vector3.UP, old.rotation.y)
	var s := spawn("me", old.team, SHIP, tut.world(Vector3.ZERO), old.rotation.y, true)
	if s == null:
		return
	place(s, p)
	s.velocity = Vector3.ZERO
	old.set_meta("slot", -1)   # the start ship is only parked: one ship is called YOUR SHIP
	arena.request_seat(s.ship_id, "helm")


func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if s == my_ship():
		s.velocity = s.velocity.move_toward(Vector3.ZERO, 2.0)   # nobody flies: hold still


func tick(_delta: float) -> void:
	# The fire waits for you: it never spreads and its room keeps some air.
	var me := my_ship()
	if me == null or tut.free_play or tut.lesson != self:
		return
	if not me.fires.is_empty():
		me.fire_clock = 0.0
		for t in me.fires.keys():
			if float(me.air.get(t, 100.0)) < 25.0:
				var a: Dictionary = me.air.duplicate()
				a[t] = 25.0
				me.air = a


func _part_tile(family: String, deck := 0) -> int:
	var me := my_ship()
	for i in parts(me, family):
		if int(Vector3i(me.cells[i]).y) == deck:
			return i
	return -1


func _break_thruster() -> void:
	var me := my_ship()
	_thr = _part_tile("thruster")
	if _thr >= 0:
		me.set_module_hp.rpc(_thr, 0.0)


func _thr_fixed() -> bool:
	var me := my_ship()
	return me != null and _thr >= 0 and me.hp[_thr] >= me.max_hp[_thr] * 0.99


func _light_fire() -> void:
	var me := my_ship()
	var i := _part_tile("cargo")
	_fire_tile = Vector3i(me.cells[i]) if i >= 0 else Vector3i.ZERO
	me.fires = {_fire_tile: 1.0}


func _fire_out() -> bool:
	var me := my_ship()
	return me != null and me.fires.is_empty()


## For the still: one step back from the flames, so that they show before you.
func _beside_fire() -> void:
	var left := func(v: float): return _fire_out() or float(my_ship().fires.values().min()) < v
	await until(left.bind(0.97), 60.0)
	for d: Vector3i in Interior.FLAT:
		var t: Vector3i = _fire_tile + d
		if not _fire_out() and Interior.walkable(my_ship(), t) and tile_path(my_ship(), t, _fire_tile).size() == 2:
			ctl().teleport(Interior.tile_center(_fire_tile) + Vector3(d) * (Interior.REACH - 0.3))   # as far as R still reaches
			ctl()._walk_yaw = atan2(float(d.x), float(d.z))
			break
	await until(left.bind(0.72), 20.0)


func _open_breach() -> void:
	var me := my_ship()
	var i := _part_tile("hull")
	_breach_tile = Vector3i(me.cells[i]) if i >= 0 else Vector3i.ZERO
	me.breaches = {_breach_tile: 0.0}
	# One job on screen (QA r16): rock knocks from the earlier steps left a
	# dented part beside you, and facing it the R row rightly named that
	# repair instead of the breach this step teaches. Mend the dents.
	for k in me.hp.size():
		if me.hp[k] > 0.0 and me.hp[k] < me.max_hp[k] and not me.ghost[k]:
			me.set_module_hp(k, me.max_hp[k])


func _sealed() -> bool:
	var me := my_ship()
	if me == null:
		return false
	for t in me.breaches:
		if float(me.breaches[t]) < 1.0:
			return false
	return true


func _tile_world(t: Vector3i) -> Vector3:
	return my_ship().to_global(Interior.tile_center(t))


func _deck() -> int:
	var t = my_tile()
	return int((t as Vector3i).y) if t != null else -1


func _hold_fix_at(i: int, done: Callable, limit: float) -> void:
	await walk_to(my_ship(), i)
	key(Keybinds.key("fix"), true)
	await until(done, limit)
	key(Keybinds.key("fix"), false)


func _tile_part(t: Vector3i) -> int:
	var col: Array = Interior.tiles(my_ship()).get(t, [])
	return int(col[0]) if not col.is_empty() else -1


func steps() -> Array:
	return no_seat_arrow(_steps_all())


func _steps_all() -> Array:
	return [
		{"id": "intro", "card": true, "title": "CREW AND REPAIRS",
			"text": "Ships break, burn and leak. The crew walks in and fixes them. One job at a time here; nothing can hurt you."},
		{"id": "stand", "text": "{MAN} stands you up from the cockpit.",
			"check": walking,
			"solve": func(): await tap(Keybinds.key("man")); await until(walking, 5.0)},
		{"id": "broken", "sheet": 1.0, "sheet_pre": func(): await until(func(): return my_ship().hp[_thr] > my_ship().max_hp[_thr] * 0.45, 80.0); Engine.time_scale = 0.05, "sheet_post": func(): Engine.time_scale = 1.0, "sheet_scale": 1.5, "sheet_focus": func(): return [[Clarity.head_rect, -1.0]], "text": "A thruster is **BROKEN**. Walk to it ({W}{A}{S}{D}) and hold {FIX}.",
			"enter": _break_thruster,
			"check": _thr_fixed,
			"progress": func(): return my_ship().hp[_thr] / my_ship().max_hp[_thr] if _thr >= 0 else 0.0,
			"marker": func(): return part_world(my_ship(), _thr) if _thr >= 0 else null, "label": "BROKEN",
			"hint": "Broken parts stop working but stay in place: hold {FIX} beside them until the bar is full.",
			"solve": func(): await _hold_fix_at(_thr, _thr_fixed, 30.0), "limit": 120.0},
		{"id": "fire", "sheet": 1.0, "sheet_pre": func(): await _beside_fire(); Engine.time_scale = 0.05, "sheet_post": func(): Engine.time_scale = 1.0, "sheet_scale": 1.5, "sheet_focus": func(): return [[Clarity.head_rect, -1.0]], "text": "**FIRE** in the storage room. Walk in and hold {FIX} to beat it out.",
			"enter": _light_fire,
			"check": _fire_out,
			"marker": func(): return _tile_world(_fire_tile) if not _fire_out() else null, "label": "FIRE",
			"hint": "Fire burns the parts in its room and whoever stands in it. An extinguisher ({USE} at its red cabinet) puts it out three times faster.",
			"solve": func(): await _hold_fix_at(_tile_part(_fire_tile), _fire_out, 30.0), "limit": 120.0},
		{"id": "breach", "sheet": 1.5, "sheet_out": [{"box": [295, 172, 835, 592]}], "text": "A **HULL BREACH**: air leaks out. Hold {FIX} at the hole to seal it.",
			"enter": _open_breach,
			"check": _sealed,
			"marker": func(): return _tile_world(_breach_tile) if not _sealed() else null, "label": "BREACH",
			"hint": "A room without air hurts the crew in it. Seal breaches first in a fight.",
			"solve": func(): await _hold_fix_at(_tile_part(_breach_tile), _sealed, 30.0), "limit": 60.0},
		{"id": "ladder", "sheet_out": [{"box": [360, 150, 900, 712]}], "sheet": 0.1, "sheet_keep": ["keys"], "sheet_pre": beat_pre, "sheet_post": beat_post,
			"enter": func(): beat_arm(); ladder_beat = true, "text": "The cannon is on the deck above. Walk to the ladder and press {UP} to climb.",
			"check": func(): return _deck() >= 1,
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "cannon")), "label": "CANNON",
			"hint": "{DOWN} climbs back down. The deck stack on the left shows where you are.",
			"solve": func(): await walk_to(my_ship(), first_part(my_ship(), "cannon"), 60.0), "limit": 80.0},
		{"id": "peek", "sheet": 0.8, "sheet_scale": 1.75, "sheet_focus": func(): return [[Rect2(16.0, 300.0, 436.0, 405.0), -1.0]], "text": "Hold {PEEK} to see the deck below without climbing down.",
			"check": func(): return Input.is_physical_key_pressed(Keybinds.key("peek_deck")),
			"hint": "Hold {PEEK_UP} for the deck above.",
			"solve": func(): key(Keybinds.key("peek_deck"), true); await wait(1.5); key(Keybinds.key("peek_deck"), false)},
		{"id": "man", "sheet_out": [{"box": [430, 250, 870, 705]}], "sheet": 0.1, "sheet_keep": ["keys"], "sheet_pre": beat_pre, "sheet_post": beat_post, "enter": beat_arm, "text": "Stand at the cannon and press {MAN} to man it.",
			"check": func(): return seated("gun1"),
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "cannon")), "label": "CANNON",
			"solve": func():
				await walk_to(my_ship(), first_part(my_ship(), "cannon"), 10.0)
				await _step_to_seat("gun1")
				await beat()
				await tap(Keybinds.key("man"))
				await until(func(): return seated("gun1"), 5.0)},
		# Its picture is WHO DOES WHAT on THE MATCH sheet: a friend flies, you sit at the gun.
		{"id": "empty", "enter": beat_arm, "sheet_out": func(): return [{"to": "match/who", "box": _bar_box()}], "sheet": 0.1, "sheet_pre": _two_aboard, "sheet_post": _friend_leaves,
			"text": "Press {MAN} again to stand up. **GUN 1** now says NO ONE: a gun fires only while somebody sits at it.",
			"check": func(): return not seated("gun1"),
			"hint": "In a match a friend sits here while you fly. One person can also change seats, but not do both at once.",
			"solve": func(): await beat(); await tap(Keybinds.key("man"))},
	]


const FRIEND := 9600


func _two_aboard() -> void:
	await beat_pre()
	var s := my_ship()
	Net.players[FRIEND] = "Anna"
	arena.crew[FRIEND] = {"team": s.team, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	await wait(1.0)


func _friend_leaves() -> void:
	arena.crew.erase(FRIEND)
	Net.players.erase(FRIEND)
	beat_post()


func _bar_box() -> Array:
	var r: Rect2 = hud_rect("ship_bar")
	return [r.position.x, r.position.y + 24.0, r.end.x, r.position.y + 210.0]   # who is aboard and the stations, no keys


## The ladder may end in the gun's own room, a step away from its seat.
func _step_to_seat(seat: String) -> void:
	var there := func() -> bool: return my_local() == null or arena.nearest_free_seat(my_ship(), my_local()) == seat
	if there.call():
		return
	var d: Vector3 = Interior.tile_center(Interior.seat_tile(my_ship(), seat)) - (my_local() as Vector3)
	ctl()._walk_yaw = atan2(-d.x, -d.z)
	key(KEY_W, true)
	await until(there, 4.0)
	key(KEY_W, false)
