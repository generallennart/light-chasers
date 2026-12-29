extends "res://scripts/tutorial/drill_take.gd"
## TRAINING: THE VAULT (plan specs/vault-drill-plan.md, passed by vision
## 23 Dec). The two ways a player takes a Core out by hand, both the same 5 s
## hold: your own out of your own Outpost, then theirs out of theirs, carried
## on foot to an outer room and aboard your ship.
##
## Real: the holds, the walk with the Core, the hand-over, what the match is
## told, and the Core going back when its carrier falls. Arranged, and the card
## says so: their guns and shields are down, one hole is open, their ships are
## away. When the drill is over everything is put back.

const RIVAL := 1
const HOLE := Vector3i(-6, 0, 0)   # outer wall on the left, a room away from the vault
const ACROSS := 60.0               # m from your hatch to the hole
const DOCK_AT := 30.0              # m between your ship and your own Outpost
const AWAY := 6000.0               # m their ships are moved off

var _raiding := false
var _fell := 0              # times their Core went back because you fell
var _was := ""              # their Core's state a moment ago
var _offers := 0            # frames you were offered to break things, their Core in your arms
var _photo := false          # the picture of the fall is being taken
var _before := {}           # what the raid changed, to put back


func _rules() -> Node:
	return arena.match_rules


func _core(t: int) -> Dictionary:
	return _rules().cores.get(t, {})


func _own_base() -> Node:
	return _rules().home_base(int(me().get("team", 0)))


func _vault(b: Node) -> int:
	return _rules().vault_index(b) if b != null else -1


# --- Setting the stage ----------------------------------------------------------

func setup_host() -> void:
	_base_setup()
	_dock()


## Beside your own Outpost, close enough to walk in.
func _dock() -> void:
	var s := my_ship()
	var b := _own_base()
	if s == null or b == null:
		return
	var d: Vector3 = s.global_position - b.global_position
	d.y = 0.0
	place(s, b.global_position + d.normalized() * (b.radius + s.radius + DOCK_AT))
	s.velocity = Vector3.ZERO


## Over to their Outpost, as after a raid. Yours is a match's real rival base,
## so its vault, rooms and Core are the game's own.
func _raid() -> void:
	var s := my_ship()
	var b: Node = _rules().home_base(RIVAL)
	if _raiding or s == null or b == null:
		return
	_raiding = true
	var peer := multiplayer.get_unique_id()
	if _core(s.team).get("state", "") != "home":
		_rules()._core_home(s.team, _own_base())
	ids["them"] = b.ship_id
	_before = {"hp": b.hp.duplicate(), "drones": b.drones_down.duplicate(), "sys": tut.home_sys, "ships": {}}
	tut.home_sys = arena.galaxy.home_system(RIVAL)
	_send_off()
	b.set_module_hp.rpc(_vault(b), b.max_hp[_vault(b)])
	for i in b.types.size():
		if Vector3i(b.cells[i]) == HOLE:
			b._destroy_part.rpc(i)
	_disarm()
	# Drones at the two guns on the vault's deck; nobody on the roof.
	var down := PackedStringArray()
	for seat in b.seats():
		if Interior.seat_tile(b, seat).y != 0:
			down.append(seat)
	b.drones_down = down
	# Your ship across from the hole, its hatch on that side.
	if walking() or _outside():
		arena.evas.erase(peer)
		me().erase("eva")
	arena.request_seat(s.ship_id, "helm")
	var hole: Vector3 = _hole_world()
	var out: Vector3 = b.global_basis * Vector3(-1, 0, 0)
	out.y = 0.0
	out = out.normalized()
	var side: Vector3 = (_hatch_out() as Vector3) - s.global_position
	s.rotation.y += Vector3(side.x, 0, side.z).signed_angle_to(-out, Vector3.UP)
	# Then half way back round, so the Outpost is in the pilot's view too.
	var nose: Vector3 = -s.global_basis.z
	s.rotation.y += Vector3(nose.x, 0, nose.z).signed_angle_to(-out, Vector3.UP) * 0.5
	place(s, hole + out * ACROSS - ((_hatch_out() as Vector3) - s.global_position))
	ctl()._set_heading_from(s)   # else the stick turns the ship back to the old course
	s.velocity = Vector3.ZERO
	print("[vault] raid: ship %.0f m from their Outpost's centre, ways in %s" % [s.global_position.distance_to(b.global_position), str(Eva.hole_ways(b, Interior.severed_tiles(b)))])


## Their ships are away, also the ones their yard prints meanwhile: one flew
## into your parked ship in a test.
func _send_off() -> void:
	var b := them()
	for id in arena.ships:
		var o = arena.ships[id]
		if o.team != RIVAL or o == b or not o.alive or o.stowed:
			continue
		var off: Vector3 = o.global_position - b.global_position
		if off.length() > AWAY * 0.5:
			o.velocity = Vector3.ZERO
			continue
		if not _before.ships.has(id):
			_before.ships[id] = o.global_position
		off.y = 0.0
		place(o, b.global_position + (off.normalized() if off.length() > 1.0 else Vector3.BACK) * AWAY)


## Their guns and shield generators stay broken for the lesson.
func _disarm() -> void:
	var b := them()
	for i in b.types.size():
		if b.hp[i] > 0.0 and (Defs.MODULES[b.types[i]].has("weapon") or Defs.family(b.types[i]) in ["shield", "pd"]):
			b.set_module_hp.rpc(i, 0.0)
	b.fires = {}


## The match after the drill is a real one: both Cores in their vaults, their
## Outpost whole, their ships back, you beside your own.
func _put_back() -> void:
	if not _raiding:
		return
	_raiding = false
	var s := my_ship()
	var b := them()
	if b != null:
		if _core(RIVAL).get("state", "") != "home":
			_rules()._core_home(RIVAL, b)
		for i in b.types.size():
			if b.hp[i] != _before.hp[i]:
				b.set_module_hp.rpc(i, _before.hp[i])
		b.drones_down = _before.drones
	for id in _before.ships:
		var o = arena.ships.get(id)
		if o != null and is_instance_valid(o):
			place(o, _before.ships[id])
	tut.home_sys = _before.sys
	ids.erase("them")
	if s != null:
		arena.request_seat(s.ship_id, "helm")
		_dock()


# --- Keeping the stage ------------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	if tut.free_play or tut.lesson != self:
		return false
	s.inputs[seat] = {}   # nobody flies or shoots here, on either side
	return not (s == my_ship() and seated(seat))


func before_simulate(s: Node) -> void:
	if tut.free_play or s != my_ship():
		return
	s.velocity = Vector3.ZERO
	s.inputs["helm"] = {}
	s.cruise_state = 0
	s.cruise = false


func tick(_delta: float) -> void:
	if tut.free_play:
		_put_back()
		return
	if tut.lesson != self:
		return
	var mine: Dictionary = _core(int(me().get("team", 0)))
	if not _order.has("own out") and str(mine.get("state", "")) == "carried" and mine.get("from", 0) != 0:
		_order.append("own out")
	if not _raiding:
		return
	_send_off()
	_disarm()
	var st := str(_core(RIVAL).get("state", ""))
	if st == "on_foot" and walking() and str(ctl().walk_info.get("acts", "")).contains("break the "):
		_offers += 1
	if st != _was:
		if st == "on_foot" and not _order.has("in your hands"):
			_order.append("in your hands")
		elif st == "home" and _was == "on_foot":
			_fell += 1
		elif st == "carried" and not _order.has("aboard"):
			_order.append("aboard" if _was == "on_foot" else "aboard without a carrier")
		_was = st
	if st == "home" and tut.step().get("id", "") == "carry" and not _photo:
		_again()   # "you carry it" is no longer true: across once more


## You fell with it: the lesson goes back to the crossing.
func _again() -> void:
	for i in tut.steps.size():
		if tut.steps[i].id == "cross":
			tut.step_i = i - 1
			tut._next()
			return


# --- What the steps ask ----------------------------------------------------------

func _in_own() -> bool:
	return _own_base() != null and int(me().get("walk", 0)) == _own_base().ship_id


func _own_taken() -> bool:
	return str(_core(int(me().get("team", 0))).get("state", "")) == "carried"


func _theirs() -> String:
	return str(_core(RIVAL).get("state", ""))


func _hole_world() -> Vector3:
	var b := them()
	return b.global_transform * (b.interior.transform * Interior.tile_center(HOLE))


func _their_hatch() -> Variant:
	return _hole_world() if them() != null else null


## The floor behind the hole: an outer room.
func _outer() -> Vector3i:
	return Eva.hole_ways(them(), Interior.severed_tiles(them())).get(HOLE, HOLE + Vector3i(1, 0, 0))


func _outer_world() -> Vector3:
	var b := them()
	return b.global_transform * (b.interior.transform * (Interior.tile_center(_outer()) + Vector3(0, 0.9, 0)))


## 0..1 of the 5 s at a vault.
func _grab_frac() -> float:
	return clampf(float(_rules()._grab.get(multiplayer.get_unique_id(), 0.0)) / _rules().CORE_GRAB_TIME, 0.0, 1.0)


func _yard_panel() -> Control:
	var v = arena.economy.view if arena.economy else null
	return v.hud._yard if v and is_instance_valid(v) and v.hud else null


## The empty place under PRINT QUEUE: the card lies there while the yard is open.
func _yard_free() -> Rect2:
	var y := _yard_panel()
	return Rect2(y.get_global_rect().position + Vector2(420, 524), Vector2(608, 142)) if y and y.visible else Rect2()


func _yard_rect() -> Variant:
	var y := _yard_panel()
	return y.get_global_rect() if y and y.visible else null


# --- Autoplay --------------------------------------------------------------------

var _yard_stuck := false   # guard: the yard stayed open over the next step

## {Y}, then the button in the yard panel, with the mouse as a player would.
func _solve_walk_in() -> void:
	if not _yard_panel().visible:
		await tap(KEY_Y)
	await until(func(): return _yard_panel().visible, 5.0)
	await wait(0.5)
	await beat()
	var y := _yard_panel()
	for h in y._hits:
		if (h[0] as Rect2).position.y < 60.0 and (h[0] as Rect2).size.x > 250.0:
			var at: Vector2 = y.get_global_transform_with_canvas() * (h[0] as Rect2).get_center()
			for down in [true, false]:
				var e := InputEventMouseButton.new()
				e.button_index = MOUSE_BUTTON_LEFT
				e.pressed = down
				e.position = at
				e.global_position = at
				get_viewport().push_input(e, true)   # panel coordinates, whatever the window's size
				await frames(3)
			break
	await until(_in_own, 5.0)
	print("[vault] walked in: %s" % _in_own())
	await wait(0.3)
	if y.visible:
		_yard_stuck = true
		await tap(KEY_Y)


func _hold_at_vault(b: Node, done: Callable) -> void:
	if my_local() == null:
		return
	await walk_to(b, _vault(b), 25.0)
	key(Keybinds.key("use"), true)
	await until(func(): return done.call() or not walking(), _rules().CORE_GRAB_TIME + 4.0)
	key(Keybinds.key("use"), false)


func _solve_theirs() -> void:
	for tries in 5:
		await _solve_aboard()
		if _aboard():
			await _open_way(Vector3i(them().cells[_vault(them())]))
			await _hold_at_vault(them(), func(): return _theirs() == "on_foot")
		if _theirs() in ["on_foot", "carried"]:
			return


## Break what is shut on the way to a part (their doors are theirs).
func _open_way(cell: Vector3i) -> void:
	await _break_way(Interior.nearest_walkable(them(), cell) if not Interior.walkable(them(), cell) else cell)


## The sheet's picture of the Core going back, and the test's own guard:
## you fall once with it in your hands.
func _fall_once() -> void:
	if _died or not _aboard() or _theirs() != "on_foot" \
			or not ("--tutorial-die" in OS.get_cmdline_user_args() or tut.sheet_shots != ""):
		return
	_died = true
	arena._kill(multiplayer.get_unique_id(), "shot:%d" % OWNER)
	arena._sync_crew.rpc(arena.crew)
	if tut.sheet_shots != "":
		_photo = true
		await tut._sheet_shot(tut.act, tut.step_i, {"id": "back", "sheet": 0.0, "sheet_keep": ["notice"],
			"sheet_pre": func():
				await until(func(): return ctl().notice_now().contains("back in the vault"), 8.0)
				await wait(1.5),   # until the eye is out of the hull it died in
			"sheet_out": func(): return [_news_box()]})
		_photo = false
	await until(func(): return _theirs() == "home", 3.0)
	print("[vault] fell with their Core, it is now: %s" % _theirs())


func _solve_carry() -> void:
	await _open_way(_outer())
	if tut.sheet_shots != "" and _aboard():   # the picture: on the way, the hole ahead
		var path := tile_path(them(), Interior.tile_of(my_local()), _outer())
		await _walk_tile(path[maxi(path.size() - 3, 0)])
		await beat()
	await _fall_once()
	if _theirs() != "on_foot" or not _aboard():
		return   # fallen: the lesson is back at the crossing
	await _walk_tile(_outer())
	await until(func(): return _theirs() != "on_foot", 3.0)


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if no_paths > 0:
		out.append("end/%d times there was no way to walk to the part the step names" % no_paths)
	if _yard_stuck:
		out.append("end/the shipyard stayed open after you walked in")
	if ", ".join(_order) != "own out, in your hands, aboard":
		out.append("end/order was: " + ", ".join(_order))
	if _offers > 10:   # the row may lag a moment behind the grab
		out.append("end/offered to sabotage with the Core in your arms (%d frames)" % _offers)
	if "--tutorial-die" in OS.get_cmdline_user_args() and _fell != 1:
		out.append("end/their Core went back into the vault %d times, not once" % _fell)
	for t in [0, RIVAL]:
		if str(_core(t).get("state", "")) != "home":
			out.append("end/the Core of team %d was left %s" % [t, _core(t).get("state", "?")])
	if not seated("helm") or not _rules().can_walk_in(my_ship(), _own_base()):
		out.append("end/you are not back at your own Outpost")
	return out


func _stand(b: Node, t: Vector3i) -> void:
	arena.evas.erase(multiplayer.get_unique_id())
	me().erase("eva")
	arena._put_on_foot(multiplayer.get_unique_id(), b.ship_id, Interior.tile_center(t))
	arena._sync_crew.rpc(arena.crew)


func _skip_grab() -> void:
	if _theirs() == "home":
		if not _aboard():
			_stand(them(), _outer())
		_rules().boarder_work(multiplayer.get_unique_id(), them(), _vault(them()), 99.0)


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "THE VAULT",
			"text": "Every team's Core sits in a **vault**, in the middle of its Outpost. Whoever stands at it for 5 s can take the Core out: yours or theirs."},
		{"id": "walk", "sheet": 0.0, "sheet_keep": ["window"], "enter": beat_arm, "sheet_pre": beat_pre, "sheet_post": beat_post, "sheet_out": func(): return [_yard_box()],
			"text": "You are docked at your Outpost. Press {Y}, then **Walk into the Outpost** at the top.",
			"check": _in_own, "over": _yard_free,
			"skip": func(): arena.request_seat(_own_base().ship_id, "crew"),
			"hint": "It is the button at the top right of the yard.",
			"solve": _solve_walk_in, "limit": 40.0},
		{"id": "own", "sheet": 0.0, "sheet_keep": ["keys"], "sheet_pre": func(): await until(func(): return _grab_frac() > 0.5, 40.0), "sheet_out": func(): return [_shot_box(_me_at(_own_base()), 12.0)],
			"text": "Walk to **your vault** and hold {USE} for 5 s.",
			"check": _own_taken,
			"skip": func():
				if not _in_own():
					arena.request_seat(_own_base().ship_id, "crew")
				_rules()._take_out(int(me().team), multiplayer.get_unique_id(), _own_base(), 99.0),
			"progress": _grab_frac,
			"marker": func(): return part_world(_own_base(), _vault(_own_base())), "label": "YOUR VAULT",
			"solve": func(): await _hold_at_vault(_own_base(), _own_taken), "limit": 40.0},
		{"id": "why", "card": true, "title": "YOUR CORE IS ABOARD YOUR SHIP",
			"text": "Nobody else knows. You never have to do this: it is a choice. Hidden on a ship, the enemy can't tell where it is. But it slows the ship, and if the ship dies the Core drifts loose. Come home from a trip and it goes back in the vault."},
		{"id": "raid", "card": true, "enter": _raid, "title": "NOW THEIRS",
			"text": "Your Core is back home, and this is **their Outpost**. Its guns and shields are already down and its wall has a hole: in a match you must do that first."},
		{"id": "cross", "text": "Stand up ({MAN}), out by your **hatch** ({USE}), across to the **hole**, and {USE} again.",
			"check": _aboard, "skip": func(): _stand(them(), _outer()),
			"marker": func(): return _lead(null), "label": func(): return "HOLE" if _outside() else "YOUR HATCH",
			"hint": "The suit flies where you look. A hole lets you in at once; a hatch you would have to force for 10 s.",
			"solve": _solve_aboard, "limit": 90.0},
		{"id": "grab", "sheet": 0.0, "sheet_keep": ["keys"], "sheet_pre": func(): await until(func(): return _aboard() and _grab_frac() > 0.5, 60.0), "sheet_out": func(): return [_shot_box(_me_world(), 0.0), _shot_box(_me_world(), 0.0).merged({"to": "match/vault"})],
			"text": "To **their vault**: hold {USE} for 5 s. A shut door breaks with {FIX}.",
			"check": func(): return _theirs() in ["on_foot", "carried"], "skip": _skip_grab,
			"progress": _grab_frac,
			"marker": func(): return _lead(part_world(them(), _vault(them()))), "label": func(): return _lead_word("THEIR VAULT"),
			"hint": "Their crew sits at the guns and shoots: click to shoot back. If they get you, you wake in your own medbay; come across again.",
			"solve": _solve_theirs, "limit": 90.0},
		{"id": "carry", "sheet": 0.0, "enter": beat_arm, "sheet_pre": func():
				await beat_pre()
				arena.crew[multiplayer.get_unique_id()].hp = Defs.CREW_HP   # the still is about the Core, not a wound
				await wait(0.8), "sheet_post": beat_post, "sheet_out": func(): return [_carry_box(), _carry_box().merged({"to": "match/steal"})],
			"text": "You carry it, and everyone knows. Take it to the **outer room** by the hole: your ship is close, so it goes aboard.",
			"check": func(): return _theirs() == "carried",
			"skip": func():
				_skip_grab()
				_stand(them(), _outer()),
			"marker": func(): return _outer_world(), "label": "OUTER ROOM",
			"hint": "Your ship must be within 150 m. If you fall or leave without it near, the Core goes back into their vault.",
			"solve": _solve_carry, "limit": 150.0},
		{"id": "end", "card": true, "title": "THEIR CORE IS ABOARD",
			"text": "Now fly it to **your Outpost**. They get 5 minutes to take it back, or they are out. Guns do it too: break a vault and the Core drifts loose for anyone to grab."},
	]


func _me_at(b: Node) -> Variant:
	var l = my_local()
	return b.interior.global_transform * ((l as Vector3) + Vector3(0, 0.9, 0)) if l != null and b != null else null


## You with the line that names what you carry (the screen's top right) above.
func _carry_box() -> Dictionary:
	return _shot_box(_me_world(), 75.0, 520.0).merged({"above": [842, 24, 1242, 110]})


## The big notice and the ship you wake on, under it.
func _news_box() -> Dictionary:
	var y: float = ctl()._notice.get_global_rect().position.y
	print("[vault] news: '%s' at %.0f" % [ctl().notice_now(), y])
	return {"box": [290, int(maxf(y - 60.0, 0.0)), 990, int(maxf(y - 60.0, 0.0)) + 394]}


## The top right corner of the yard: the button and its place.
func _yard_box() -> Dictionary:
	var r: Rect2 = _yard_rect()
	# The right column alone, whole: no words cut in half (vision).
	return {"box": [int(r.end.x - 290), int(r.position.y + 2), int(r.end.x - 2), int(r.position.y + 259)]}
