extends "res://scripts/tutorial/drill_wreck.gd"
## TRAINING: FIELD POST (plan specs/v021-new-things-plan.md, passed by vision
## 28 Dec 2026). A kit is aboard your Ranger, a bit too near the Exchange: fly
## until the game's own line says UNFOLD, hold the key, stay close while it
## grows, see your ore run into it, add a storage. Then an enemy post that is
## silent already: rebuild its reactor and stay until it is yours.
## Shortened, and said so on the card: it unfolds in 15 s, a match takes 60.

const SHORT := 15.0        # s the kit takes here
const INSIDE := 140.0      # m you start inside the ring round the Exchange
const BEYOND := 90.0       # m past it the light stands
const ORE := "ferrite_ore"
const THEIRS := 300.0      # m from your post to theirs
const ASIDE := 1.0         # rad to the left of the way you came
const BESIDE := 25.0       # m, hull to hull: near enough to cross in a suit
const MEND := 15.0         # s of work left at its reactor
const RICH := {"ferrite": 900.0, "volatiles": 500.0}

var _spot := Vector3.ZERO  # where the line surely says UNFOLD


func _posts() -> FieldPosts:
	return Economy.current.posts


func mine() -> Node:
	return ship_of("post")


func setup_host() -> void:
	_base_setup()
	_posts().unfold_time = SHORT
	var s := my_ship()
	var store: Node = Economy.current.store()
	Economy.current.clear_materials(s)
	store.put(s, FieldPost.KIT, 1.0)
	store.put(s, ORE, 40.0)
	Economy.current.set_materials(Economy.current.yard_of(int(s.team)), RICH)
	# Along a line from the Exchange on which nothing else is in the way.
	var from: Vector3 = tut.lessons[2]._station_pos()
	for k in 72:
		var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 72.0)
		var goal: Vector3 = from + way * (FieldPosts.FROM_GATE + BEYOND)
		if _open(goal) and _open(goal + way * 200.0) and _open(goal + way * 400.0) and _open(goal + way * 700.0) \
				and _posts().refusal(s.team, goal - way * (BEYOND + INSIDE), tut.home_sys).contains("a trade station"):
			_spot = goal
			place(s, goal - way * (BEYOND + INSIDE + s.radius + 45.0))
			s.rotation = Vector3(0, atan2(-way.x, -way.z), 0)
			break
	s.velocity = Vector3.ZERO
	ctl()._set_heading_from(s)


## Room for a post there: the rules allow it and no rock is near.
func _open(p: Vector3) -> bool:
	return _posts().refusal(my_ship().team, p, tut.home_sys) == "" and arena.rocks.all(func(r): return (r[0] as Vector3).distance_to(p) > float(r[1]) + 110.0)


## The enemy post, silent: somebody was here before you.
func _put_theirs() -> void:
	var p := mine()
	var way: Vector3 = p.global_position - (tut.lessons[2]._station_pos() as Vector3)
	way.y = 0.0
	way = way.rotated(Vector3.UP, ASIDE)   # your own post does not stand in the way there
	var t := _posts().raise(1, p.global_position + way.normalized() * THEIRS, atan2(-way.x, -way.z) + PI * 0.5, tut.home_sys)
	ids["them"] = t.ship_id
	t.set_meta("lesson_target", true)   # no friend shoots it while you are aboard
	_posts().finish(t)
	t.set_module_hp.rpc(Hulk.brain(t), 0.0)
	t._check_destroyed(arena)
	t.battle_left = 0.0
	# Somebody has begun to rebuild it: from nothing one person needs a minute and a half.
	var i := Hulk.brain(t)
	t.set_module_hp.rpc(i, t.max_hp[i] * Hulk.WORKS - MEND * Defs.REPAIR_RATE * Hulk.MEND_OTHERS)


func _put_mine() -> void:
	var p: Node = _posts().unfold(my_ship())
	if p:
		ids["post"] = p.ship_id


# --- Keeping the stage --------------------------------------------------------

func seat_input(s: Node, seat: String) -> bool:
	if s == my_ship() and seated(seat):
		return false
	s.inputs[seat] = {}
	return true


func before_simulate(s: Node) -> void:
	if s == my_ship() and not seated():   # it waits where you left it
		s.velocity = Vector3.ZERO
		s.inputs["helm"] = {}
		s.cruise_state = 0
		s.cruise = false


func tick(_delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	if mine() == null:
		for p in _posts().posts_of(int(me().get("team", 0))):
			ids["post"] = p.ship_id
	var t := them()
	if t != null and not _taken and t.alive and t.team == int(me().get("team", -1)):
		_taken = true
		_order.append("taken")


func _growing() -> bool:
	return mine() != null and bool(mine().get_meta("post", {}).get("kit", false))


# --- What the steps ask -------------------------------------------------------

func _far_enough() -> bool:
	var s := my_ship()
	return mine() != null or _posts().refusal(s.team, _posts().spot(s), tut.home_sys) == ""


func _unloaded() -> bool:
	return Economy.current.store().count(my_ship(), ORE) < 1.0


func _added() -> bool:
	return mine() != null and "storage" in mine().get_meta("post").own


func _panel() -> Control:
	var h: Control = tut.lessons[2].econ_hud()
	return h._post if h else null


func _beside() -> bool:
	var s := my_ship()
	var t := them()
	return _aboard() or t != null and s.global_position.distance_to(t.global_position) < s.radius + t.radius + BESIDE and s.velocity.length() < 12.0


func _powered() -> bool:
	return _taken or them() != null and Hulk.is_wreck(them()) and Hulk.needs(them()).is_empty()


# --- Autoplay --------------------------------------------------------------------

func _solve_far() -> void:
	key(KEY_W, true)
	await until(func(): aim_step(_spot); return _far_enough(), 60.0)
	key(KEY_W, false)


func _solve_unfold() -> void:
	key(KEY_S, true)
	await until(func(): return my_ship().velocity.length() < 8.0, 12.0)
	key(KEY_S, false)
	key(Keybinds.key("kit"), true)
	await until(func(): return mine() != null, 8.0)
	key(Keybinds.key("kit"), false)


func _solve_add() -> void:
	await tap(KEY_Y)
	await wait(0.6)
	var top: Array = []   # the first ADD from above is the storage's
	for h: Array in _panel()._hits:
		var r: Rect2 = h[0]
		if r.position.y > 80.0 and (top.is_empty() or r.position.y < (top[0] as Rect2).position.y):
			top = h
	if not top.is_empty():
		top[1].call()


func _solve_beside() -> void:
	if _panel() and _panel().visible:
		await tap(KEY_Y)
	var s := my_ship()
	await until(func(): aim_step(them().global_position); return nose_off(them().global_position) < 0.15, 15.0)
	await until(func():
		var gap: float = s.global_position.distance_to(them().global_position) - s.radius - them().radius
		aim_step(them().global_position)
		var fast: bool = s.velocity.length() > maxf(4.0, (gap - BESIDE * 0.5) * 0.4)
		key(KEY_W, not fast)
		key(KEY_S, fast)
		return _beside(), 60.0)
	key(KEY_W, false)
	key(KEY_S, true)
	await until(func(): return s.velocity.length() < 1.0, 10.0)
	key(KEY_S, false)


func _solve_power() -> void:
	for tries in 4:
		await _solve_aboard()
		if _powered():
			return
		var i := Hulk.brain(them())
		await _break_way(Interior.nearest_walkable(them(), Vector3i(them().cells[i])))
		await walk_to(them(), i, 25.0)
		key(Keybinds.key("fix"), true)
		await until(func(): return _powered() or not _aboard(), 60.0)
		key(Keybinds.key("fix"), false)


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	if no_paths > 0:
		out.append("end/%d times there was no way to walk to the part the step names" % no_paths)
	if _posts().posts_of(int(me().get("team", 0))).size() != 2:
		out.append("end/you should have two posts")
	return out


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "FIELD POST",
			"text": "A small base your team builds itself: your forward base near a fight, or beside ore too far from home. The kit costs a lot of ore at your yard. One lies folded in your storage room now."},
		{"id": "far", "text": "Too near a trade station, says the line. Hold {W} until it says **UNFOLD**.",
			"check": _far_enough,
			"marker": func(): return _spot, "label": "",   # a name here lay across the line the card speaks of (QA, 30 Dec)
			"hint": "Gates, trade stations and enemy bases all keep a post away. The line names which one, and how far.",
			"solve": _solve_far, "limit": 70.0},
		{"id": "unfold", "text": "Slow down with {S}, then hold {KIT} for 1 s.",
			"check": func(): return mine() != null,
			"skip": _put_mine,
			"hint": "It unfolds right in front of you. A post never moves again, so look where you point.",
			"solve": _solve_unfold, "limit": 40.0},
		{"id": "grow", "text": "Stay **within %d m**. Here it takes %d s, in a match %d s, and until then it can't shoot back." % [int(FieldPost.UNFOLD_RANGE), int(SHORT), int(FieldPost.UNFOLD_TIME)],
			"check": func(): return mine() != null and not _growing(),
			"skip": func(): _posts().finish(mine()),
			"progress": func(): return FieldPosts._done(mine().get_meta("post")) if _growing() else 1.0,
			"marker": func(): return mine().global_position if mine() else null, "label": "YOUR POST",
			"solve": func(): await until(func(): return not _growing(), 40.0), "limit": 50.0},
		{"id": "dock", "enter": func(): _posts().unfold_time = FieldPost.UNFOLD_TIME, "text": "It stands. **Close to it you are docked**: your ore runs into its storage by itself.",
			"min_time": 5.0,
			"check": _unloaded,
			"skip": func(): Economy.current.store().take(my_ship(), ORE, 1e6),
			"marker": func(): return mine().global_position, "label": "YOUR POST",
			"hint": "Fly closer if nothing happens. It also rearms and mends your ship.",
			"solve": func(): await until(_unloaded, 60.0), "limit": 70.0},
		{"id": "add", "text": "Press {Y} and **ADD** a Storage.",
			"check": _added,
			"skip": func(): _posts().buy(mine(), "storage"),
			"hint": "Your team's bases pay for it. Guns, a shield or a medbay go the same way, %d places in all." % FieldPost.MAX_PLACES,
			"solve": _solve_add, "limit": 30.0},
		{"id": "theirs", "enter": _put_theirs, "text": "{Y} closes the plate. There is an enemy post, its reactor broken: **silent**. Stop beside it.",
			"check": _beside,
			"skip": func(): place(my_ship(), them().global_position - them().global_basis.x * (them().radius + my_ship().radius + 20.0)),
			"marker": func(): return them().global_position if them() else null, "label": "FIELD POST",   # steps back where the game names it (SILENT Field post 1)
			"hint": "Its guns are dead without the reactor. Breaking one that still shoots takes a frigate.",
			"solve": _solve_beside, "limit": 80.0},
		{"id": "power", "quiet": ["job_seat"], "text": "Cross over in your suit. At its **reactor**, hold {FIX}.",
			"check": _powered,
			"skip": func(): them().set_module_hp.rpc(Hulk.brain(them()), them().max_hp[Hulk.brain(them())]),
			"marker": func(): return _lead(part_world(them(), Hulk.brain(them()))), "label": func(): return _lead_word("REACTOR"),
			"hint": "{MAN} stands you up. Out by your hatch, across, in by theirs. Somebody began the work: from nothing it takes one person a minute and a half.",
			"solve": _solve_power, "limit": 200.0},
		{"id": "take", "quiet": ["job_seat"], "text": "Stay at the reactor, press {MAN} and wait %d s." % int(Defs.CAPTURE_HOLD),
			"check": func(): return _taken,
			"skip": func(): arena._capture_ship(them(), multiplayer.get_unique_id()),
			"progress": _taking_frac,
			"marker": func(): return _lead(part_world(them(), Hulk.brain(them()))), "label": func(): return _lead_word("REACTOR"),
			"solve": func():
				for tries in 3:
					if not _taken:
						await _solve_sit(func(): return _taken, Defs.CAPTURE_HOLD + 4.0),
			"limit": 60.0},
		{"id": "end", "card": true, "title": "TWO POSTS, BOTH YOURS",
			"text": "Two for each team is the most. They can do the same to you: guns and a shield win you the time to come and help. A lost post pays nothing back."},
	]
