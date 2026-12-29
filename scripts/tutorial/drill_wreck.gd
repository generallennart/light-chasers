extends "res://scripts/tutorial/drill_take.gd"
## TRAINING: TAKE A WRECK (capture route A; plan specs/boarding-drills-plan.md,
## passed by vision 23 Dec). Break a pirate Ranger's cockpit and spare its
## reactor: the wreck stays, its reactor blows in 60 s. Cross over, shut the
## reactor down, rebuild what the game's one line asks for, take it.
## The 60 s are the match's own. Too late: it blows, you wake in your medbay,
## and a fresh wreck stands there with its clock at 60 s.

const FAR := 58.0          # m, ship to ship
const LEFT := 0.18         # rad; further round, the reactor before the cockpit is in the way

var _blown := 0
var _shut := false
var _ready_seen := false
var _hot_seen := false


func setup_host() -> void:
	_base_setup()
	_new_foe()


func _new_foe() -> Node:
	var s := my_ship()
	var f: Vector3 = -s.global_basis.z
	f.y = 0.0
	# A bit to your left, nose the other way round: you see its cockpit and its
	# hatch, and your own hatch is on that side too. If the shot leaves no hole,
	# the hatch must still be in reach within the 60 s.
	var p: Vector3 = s.global_position + f.normalized().rotated(Vector3.UP, LEFT) * FAR
	var t := spawn("them", FOE, SHIP, tut.world(Vector3.ZERO), s.rotation.y + PI, false)
	if t == null:
		return null
	place(t, p)
	t.velocity = Vector3.ZERO
	t.set_meta("tutorial_pirate", true)
	t.set_meta("lesson_target", true)   # no friend shoots it while you are aboard
	t.set_meta("drill_wreck", true)   # Hulk.stays lets this one stay
	for i in t.types.size():
		if Defs.MODULES[t.types[i]].has("weapon"):
			t.set_module_hp.rpc(i, 0.0)
		elif Defs.family(t.types[i]) == "helm":
			t.set_module_hp.rpc(i, t.max_hp[i] * 0.5)
	open_nose(t)
	if Economy.current:
		for m in GEAR:
			Economy.current.store().put(t, m, GEAR[m])
	return t


func seat_input(s: Node, seat: String) -> bool:
	# Your gunner helps while you fight from the cockpit, and stops for the wreck.
	if s == my_ship() and seated("helm") and them() != null and them().alive and not _taken:
		return false
	return super.seat_input(s, seat)


func before_simulate(s: Node) -> void:
	if s == them() and not _taken:
		s.velocity = Vector3.ZERO
		s.cruise = false
		return
	if s == ship_of("own") or (s == my_ship() and not _taken and not seated()):
		s.velocity = Vector3.ZERO
		s.inputs["helm"] = {}
		s.cruise_state = 0
		s.cruise = false


func tick(_delta: float) -> void:
	if tut.free_play or tut.lesson != self or _taken:
		return
	var t := them()
	if t != null and t.alive:
		t.fires = {}
		if tut.step().get("id", "") == "kill" and _locked_on("them") and my_ship().target_module < 0:
			_aim_at_part("them", "helm")   # as in Flight School: the part the step names
		for i in t.types.size():
			# The lesson is the wreck, not the aim: while the ship lives only its
			# cockpit takes harm. A shot corridor could cut the reactor off from
			# the way in (in a match you have to spare them yourself).
			if Defs.family(t.types[i]) != "helm" and not Defs.MODULES[t.types[i]].has("weapon") \
					and t.hp[i] > 0.0 and t.hp[i] < t.max_hp[i]:
				t.set_module_hp(i, t.max_hp[i])
		if t.team == int(me().get("team", -1)):
			_taken = true
			_order.append("taken")
			_from = t.global_position
			ids["own"] = ids["me"]
			ids["me"] = ids["them"]
		return
	if t != null and Hulk.is_wreck(t):
		if t.wreck > 0.0:
			_hot_seen = true
		elif not _shut:
			_shut = true
			_order.append("shut down")
		if _shut and not _ready_seen and Hulk.needs(t).is_empty():
			_ready_seen = true
			_order.append("rebuilt")
		return
	if _hot_seen and not _shut:
		# It blew. A fresh one, already a wreck.
		_blown += 1
		_hot_seen = false
		ids.erase("them")
		var n := _new_foe()
		if n:
			_break_cockpit(n)


## The Ranger wears armour before its cockpit, and tick() keeps every other part
## whole: no shot ever reached the cockpit. So its whole nose is gone before you
## come, three cells wide: your shot from the side goes in, and so do you. Its
## reactor stays (it stands beside the cockpit): the lesson is about it.
static func open_nose(t: Node) -> void:
	for i: int in before_cockpit(t):
		t._destroy_part.rpc(i)


## The parts that stand between a ship's cockpit and whoever is ahead of it, a
## bit to the side. The systems test asks what the lesson takes from its ship.
static func before_cockpit(t: Node) -> Array:
	var brain: Vector3i = t.cells[range(t.types.size()).filter(func(i): return Defs.family(t.types[i]) == "helm")[0]]
	return range(t.types.size()).filter(func(i): return not t.ghost[i] and Defs.family(t.types[i]) != "reactor" and t.cells_of(i).any(func(c): return absi(c.x - brain.x) <= 1 and c.y == brain.y and c.z < brain.z))


func _break_cockpit(t: Node) -> void:
	for i in t.types.size():
		if t.types[i] in Defs.BRAINS:
			t._hurt(i, 99999.0, arena)
	t._check_destroyed(arena)


## The burning wreck with its name and clock whole, the globe left out.
func _hot_box() -> Dictionary:
	var b := screen_box(them().global_position, 2.0, 2.0)
	b.box = [b.box[0] - 135, b.box[1] - 104, b.box[0] + 255, b.box[1] + 156]
	return b


## The target with its cockpit (p) ringed and its name whole.
func _ringed(p: Variant) -> Dictionary:
	var b := screen_box(p, 2.0, 2.0, 22.0)
	b.box = [b.ring[0] - 160, b.ring[1] - 140, b.ring[0] + 390, b.ring[1] + 170]
	return b


func _brain_world() -> Variant:
	var t := them()
	return part_world(t, Hulk.brain(t)) if t != null else null


func _wrecked() -> bool:
	return Hulk.is_wreck(them())


func _hot_text() -> float:
	var t := them()
	return 1.0 - t.wreck / Hulk.MELT if t != null and t.wreck > 0.0 else 1.0


func _need_part() -> int:
	var n := Hulk.needs(them(), my_local() if _aboard() else null)
	return int(n[1]) if n.size() > 1 else -1


func _reactor() -> int:
	return first_part(them(), "reactor")


## The nearest way in: the hole where the cockpit was, or the hatch.
func _their_hatch() -> Variant:
	var t := them()
	if t == null:
		return null
	var from: Vector3 = _suit_pos() if _suit_pos() != null else my_ship().global_position
	for w in Eva.entries(arena, int(me().get("team", 0)), from, 400.0, tut.home_sys):
		if w.ship == t:
			return w.pos
	return t.global_position


# --- Autoplay --------------------------------------------------------------------

func _solve_shoot() -> void:
	await _lock_solve("them")
	_aim_at_part("them", "helm")
	if tut.sheet_shots != "":
		await wait(4.0)   # the still is taken before the first shot
	await _hold_fire_until(_wrecked, 90.0)
	if tut.sheet_shots != "":
		await tut._sheet_shot(tut.act, tut.step_i, {"id": "hot", "sheet": 0.0, "sheet_out": func(): return [_hot_box()]})


func _solve_shut() -> void:
	for tries in 6:
		await _solve_aboard()
		await _die_once()
		if not _aboard():
			continue
		await walk_to(them(), _reactor(), 20.0)
		key(Keybinds.key("use"), true)
		if tut.sheet_shots != "":   # a second still in this step: hands on the reactor
			tut._sheet_shot(tut.act, tut.step_i, {"id": "down", "sheet": 2.0, "sheet_keep": ["keys"], "sheet_hide": ["clock"], "sheet_out": func(): return [_shot_box(_me_world(), 0.0)]})
		await until(func(): return _shut or not _aboard(), Hulk.SHUT + 3.0)
		key(Keybinds.key("use"), false)
		if _shut:
			return


func _solve_mend() -> void:
	for tries in 6:
		await _solve_aboard()
		if Hulk.needs(them()).is_empty():
			return
		var i := _need_part()
		if i < 0:
			i = _worst()
		await walk_to(them(), i, 25.0)
		await _lean_on(i)
		key(Keybinds.key("fix"), true)
		await until(func(): return _need_part() != i and not (_need_part() < 0 and not Hulk.needs(them()).is_empty()) or not _aboard(), 60.0)
		key(Keybinds.key("fix"), false)


## A cockpit shot away has no floor: it is mended from its doorway, so open
## the door and stand right in it.
func _lean_on(i: int) -> void:
	var t := them()
	if not _aboard() or Interior.in_reach(t, my_local(), i):
		return
	var d: Vector3 = Interior.tile_center(Vector3i(t.cells[i])) - (my_local() as Vector3)
	ctl()._walk_yaw = atan2(-d.x, -d.z)
	await hold(KEY_W, 0.6)
	var near: Array = Interior.nearest_door(t, my_local(), 1.6)
	if not near.is_empty() and t.doors.get(near[0], Interior.DOOR_OPEN) == Interior.DOOR_CLOSED:
		await tap(Keybinds.key("use"))
		await wait(0.4)
	key(KEY_W, true)
	await until(func(): return not _aboard() or Interior.in_reach(t, my_local(), i), 3.0)
	key(KEY_W, false)


func _worst() -> int:
	var t := them()
	var best := -1
	for i in t.types.size():
		if t.max_hp[i] > 0.0 and not t.ghost[i] and t.hp[i] < t.max_hp[i] and (best < 0 or t.hp[i] / t.max_hp[i] < t.hp[best] / t.max_hp[best]):
			best = i
	return best


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if no_paths > 0:
		out.append("end/%d times there was no way to walk to the part the step names" % no_paths)
	if ", ".join(_order) != "shut down, rebuilt, taken":
		out.append("end/order was: " + ", ".join(_order))
	var t := them()
	if t == null or not t.alive or t.team != int(me().get("team", -1)):
		out.append("end/the wreck is not a ship of yours")
	elif not seated("helm") or int(me().get("ship", 0)) != t.ship_id:
		out.append("end/you are not in its cockpit")
	print("[wreck] blew %d times" % _blown)
	return out


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "TAKE A WRECK",
			"text": "Break a ship's cockpit and it is dead. If its reactor still lives, the wreck can be rebuilt, by anyone. So: hit the cockpit, spare the reactor."},
		{"id": "kill", "sheet": 0.0, "sheet_pre": func(): await until(func(): return _locked_on("them"), 40.0); await wait(1.0), "sheet_out": func(): return [_ringed(_brain_world())],
			"text": "{RIGHT CLICK} locks on to that pirate. Its nose is shot away and its **cockpit** lies open, facing you: hold {CLICK}.",
			"check": func(): return _wrecked() or _shut,
			"skip": func(): _break_cockpit(them()),
			"marker": func(): return _brain_world(), "label": "COCKPIT",
			"hint": "To pick a part yourself: Alt frees the mouse, click the part in the target window. All guns aim there.",
			"solve": _solve_shoot, "limit": 60.0},
		{"id": "shut", "text": "Its reactor blows in 60 s. Get over there and hold {USE} at the **reactor** for 5 s.",
			"check": func(): return _shut,
			"skip": func(): Hulk.shut_down(arena, them(), multiplayer.get_unique_id()),
			"progress": _hot_text,
			"marker": func(): return _lead(part_world(them(), _reactor())), "label": func(): return _lead_word("REACTOR"),
			"hint": "Out by your hatch, straight across, in by the hole you shot or their hatch: the light shows it. Too late? The next one starts at 60 s again.",
			"solve": _solve_shut, "limit": 260.0},
		{"id": "mend", "sheet": 0.0, "sheet_keep": ["keys"], "sheet_pre": func(): await until(func(): return _need_part() >= 0 and them().hp[_need_part()] > them().max_hp[_need_part()] * 0.2, 90.0), "sheet_out": func(): return [_shot_box(_me_world(), -20.0).merged({"above": [505, 612, 775, 646]})],
			"text": "Safe. The line below names what it needs. Go right up to that **part** and hold {FIX}.",
			"check": func(): return _ready_seen or _taken,
			"skip": func():
				for i in them().types.size():
					if Defs.family(them().types[i]) in ["helm", "thruster"]:
						them().set_module_hp.rpc(i, them().max_hp[i]),
			"marker": func(): return _lead(part_world(them(), _need_part())), "label": func(): return _lead_word("REBUILD"),
			"hint": "A cockpit shot away has no floor: open its door and mend it from there. Watch your suit air.",
			"solve": _solve_mend, "limit": 120.0},
		{"id": "take", "text": "Stand in its **cockpit**, press {MAN} and stay 20 s.",
			"check": func(): return _taken,
			"skip": func(): arena._capture_ship(them(), multiplayer.get_unique_id()),
			"progress": _taking_frac,
			"marker": func(): return _lead(_brain_world()), "label": func(): return _lead_word("COCKPIT"),
			"solve": func():
				for tries in 3:
					if not _taken:
						await _solve_sit(func(): return _taken, Defs.CAPTURE_HOLD + 4.0),
			"limit": 60.0},
		{"id": "fly", "sheet": 1.5, "sheet_out": func(): return [_shot_box(my_ship().global_position, 0.0)],
			"text": "It flies again, for you. Hold {W} and take it away.",
			"check": func(): return my_ship().global_position.distance_to(_from) > FLY_OFF,
			"progress": func(): return my_ship().global_position.distance_to(_from) / FLY_OFF,
			"solve": func():
				key(KEY_W, true)
				await until(func(): return my_ship().global_position.distance_to(_from) > FLY_OFF, 40.0)
				key(KEY_W, false),
			"limit": 60.0},
		{"id": "end", "card": true, "title": "A WRECK TAKEN",
			"text": "Rebuilding costs material: from its own hold first, then from your ships and base within 100 m. A wreck without its reactor is scrap, gather that instead. And they can do the same with yours."},
	]
