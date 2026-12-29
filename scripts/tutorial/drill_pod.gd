extends "res://scripts/tutorial/drill_disrupt.gd"
## TRAINING: BOARDING POD (vision 28 Dec 2026, specs/pod-lesson-plan.md).
## From the pod room of a Wasp you look at a ship until the window says the pod
## lands, look past it once to see the shot that kills, and ride one over. The next
## ship has point defence: you go to the gun, shoot it off, walk back and fire.
## About three minutes. If the pod kills you, you stand in the pod room again.

const TARGET := {
	"name": "Practice ship", "category": "Training", "size": "S",
	"note": "Training: a scout corvette with nothing but a gun.",
	"layers": {0: [
		". TbLp^f# Tb. ",
		". + + H + + . ",
		"Trh h + m h Tl",
		"+ h + + QaQa+ ",
		"~ h + + QaQa# ",
		"# h R + i h # ",
		"T T + + J T T ",
		"+ + . . . + + ",
	]},
}
const OVER := 130.0         # m to the ship you board
const ANNA := 9600
const AGAIN := 2.5          # s you read what killed you

var _dead_t := 0.0
var _killed := 0
var _same := 0.0            # s the window has said the same


## The same ship with point defence at its bow, `on` or without: on the
## side the target window looks from, so nothing stands before it.
static func target(on: bool) -> Dictionary:
	var d := TARGET.duplicate(true)
	if on:
		d.layers[0][0] = str(d.layers[0][0]).replace("TbLp", "D Lp")
	return d


## The real Wasp without its grapple hook: the gunner's click would throw it too
## and pull the ship you want to board.
static func wasp() -> Dictionary:
	var d: Dictionary = load("res://scripts/combat/designs.gd").WASP.duplicate(true)
	d.layers[-1][1] = str(d.layers[-1][1]).replace("(1", "# ")
	return d


func setup_host() -> void:
	_take_ship(wasp(), "crew")   # on foot
	_friend()


## Anna flies: a few seconds after the pilot has left the helm the pod bay is off,
## so nobody boards by pod from a ship without one. She holds it still, no more.
func _friend() -> void:
	var s := my_ship()
	if s == null:
		return
	Net.players[ANNA] = "Anna"
	arena.crew[ANNA] = {"team": s.team, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	arena._sync_crew.rpc(arena.crew)


func _exit_tree() -> void:
	arena.crew.erase(ANNA)
	Net.players.erase(ANNA)


# --- Stage --------------------------------------------------------------------

func _pod() -> int:
	return Array(my_ship().types).find("pod") if my_ship() else -1


func _pd() -> int:
	return Array(ship_of("drone").types).find("pd") if ship_of("drone") else -1


func _put_target(guarded: bool) -> void:
	for role in ["drone", "foe"]:
		var old := ship_of(role)
		if old:
			place(old, old.global_position + Vector3(0, 0, AWAY).rotated(Vector3.UP, my_ship().rotation.y))
			old.set_meta("lesson_done", true)
	var p := _clear_spot(OVER, 0.0)
	var d := _spawn_pirate("drone", target(guarded), p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)
		d.set_meta("lesson_target", true)
		d.drones_down = PackedStringArray(d.seats())   # nobody aboard: fighting there is TAKE A SHIP


## You stand in the pod room, alive, with a loaded pod.
func _in_pod_room() -> void:
	var s := my_ship()
	var i := _pod()
	if s == null or i < 0:
		return
	var id := multiplayer.get_unique_id()
	var c: Dictionary = me()
	c.dead = 0.0
	c.hp = Defs.CREW_HP
	c.erase("pod")
	c.erase("cause")
	arena._pods.erase(id)
	var at: Vector3 = Interior.tile_center(_pod_tile())
	arena._put_on_foot(id, s.ship_id, at)
	ctl().teleport(at)
	arena._sync_crew.rpc(arena.crew)
	_load()


func _load() -> void:
	my_ship().remove_meta("pod_back")
	my_ship().load_pods()


func _pod_tile() -> Vector3i:
	var s := my_ship()
	for t: Vector3i in Interior.tiles(s):
		if _pod() in Interior.tiles(s)[t] and Interior.can_stand(s, Interior.tile_center(t)):
			return t
	return Interior.nearest_walkable(s, Vector3i(s.cells[_pod()]))


func _aboard_it() -> bool:
	var d := ship_of("drone")
	return d != null and int(me().get("walk", 0)) == d.ship_id


func _at_pod() -> bool:
	return walking() and ctl()._on_pod_bay()


## The window has said this for a moment.
func _says(end: String) -> bool:
	return PodSight.on and str(PodSight.course.get("end", "")) == end


func _said_for(end: String, secs: float) -> bool:
	_same = _same + get_physics_process_delta_time() if _says(end) else 0.0
	return _same >= secs


func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if tut.free_play or tut.lesson != self:
		return
	if s == ship_of("drone") and not s.has_meta("lesson_done"):
		s.velocity = Vector3.ZERO
		s.ang_velocity = Vector3.ZERO
	if s == my_ship():
		s.target_id = int(ids.get("drone", 0))   # your ship is locked on: the window shows it
		for i in mini(s.types.size(), s.store.size()):
			if s.store_max[i] > 0.0:
				s.store[i] = s.store_max[i]


func tick(delta: float) -> void:
	if tut.free_play or tut.lesson != self:
		return
	if float(me().get("dead", 0.0)) > 0.0:
		if _dead_t <= 0.0:
			_killed += 1
			print("[pod] killed: %s" % str(me().get("cause", "")))
		_dead_t += delta
		if _dead_t >= AGAIN:
			_dead_t = 0.0
			_in_pod_room()
		return
	_dead_t = 0.0
	# A pod you spent and came back from by yourself: there is always another.
	if _at_pod() and not my_ship().pod_ready(_pod()):
		_load()


func end_faults() -> PackedStringArray:
	var out := PackedStringArray()
	for k in {"over": 1, "past": 1, "named": 1, "again": 1}:
		if not _seen.has(k):
			out.append("end/the lesson never showed: " + k)
	return out


# --- Autoplay --------------------------------------------------------------------

func _look_over(off := 0.0) -> void:
	var s := my_ship()
	var d := ship_of("drone")
	if s == null or d == null:
		return
	for k in 2:
		var from: Vector3 = PodFlight.start(arena, s, _pod(), PodSight.aim(ctl(), s)).pos
		var to: Vector3 = s.global_basis.inverse() * (d.global_position - from).normalized()
		ctl()._walk_yaw = atan2(-to.x, -to.z) + off
		ctl()._look_pitch = asin(clampf(to.y, -1.0, 1.0))


func _look_until(done: Callable, off: float, limit: float) -> void:
	await until(func(): _look_over(off); return done.call(), limit)


func _to_pod() -> void:
	if seated():
		await tap(Keybinds.key("man"))
		await until(walking, 5.0)
	await walk_to(my_ship(), _pod(), 30.0)
	if not _at_pod():
		await _to_tile(_pod_tile())


func _to_tile(to: Vector3i) -> void:
	key(KEY_W, true)
	for next: Vector3i in tile_path(my_ship(), Interior.tile_of(my_local()), to):
		var from: Vector3i = Interior.tile_of(my_local())
		if next.y != from.y:
			key(KEY_W, false)
			await tap(Keybinds.key("ladder_up") if next.y > from.y else Keybinds.key("ladder_down"))
			await wait(0.7)
			key(KEY_W, true)
		await until(func():
			var l = my_local()
			if l == null:
				return true
			var d: Vector3 = Interior.tile_center(next) - (l as Vector3)
			ctl()._walk_yaw = atan2(-d.x, -d.z)
			return Vector2(d.x, d.z).length() < 0.5, 4.0)
	key(KEY_W, false)


func _ride() -> void:
	await _look_until(func(): return _says("hull"), 0.0, 10.0)
	await tap(Keybinds.key("use"))
	await until(_aboard_it, 12.0)


func _to_gun() -> void:
	await walk_to(my_ship(), _roof(), 30.0)
	await _to_tile(Interior.seat_tile(my_ship(), SEAT))
	await tap(Keybinds.key("man"))
	await until(func(): return seated(SEAT), 5.0)


func _gun_down() -> void:
	var split: Control = ctl()._split
	if Clarity.gun_pov:
		await tap(KEY_Z)
	await until(func(): return not Clarity.gun_pov and split.cursor_aims(SEAT), 5.0)
	var at := func():
		var p = split._project(1, part_world(ship_of("drone"), _pd()))
		if p != null:
			get_viewport().warp_mouse(p)
	await until(func(): at.call(); return false, 1.0)
	_free_button(MOUSE_BUTTON_RIGHT, true)
	await wait(0.2)
	_free_button(MOUSE_BUTTON_RIGHT, false)
	await until(func(): return my_ship().target_module == _pd(), 3.0)
	_free_button(MOUSE_BUTTON_LEFT, true)
	await until(func(): at.call(); return _pd_gone(), 60.0)
	_free_button(MOUSE_BUTTON_LEFT, false)


## A click in the target window: the pointer is free there (`button` catches it).
func _free_button(b: MouseButton, down: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	e.position = get_viewport().get_mouse_position()
	e.global_position = e.position
	Input.parse_input_event(e)


func _roof() -> int:
	var s := my_ship()
	for i in s.types.size():
		if s.seat_of[i] == SEAT and Defs.family(s.types[i]) == "laser":
			return i
	return -1


func _turret() -> Vector3:
	return part_world(my_ship(), _roof()) if _roof() >= 0 else Vector3.ZERO


func _pd_gone() -> bool:
	return _pd() >= 0 and ship_of("drone").hp[_pd()] <= 0.0


# --- Steps -----------------------------------------------------------------------

func _steps_all() -> Array:
	return no_seat_arrow([
		{"id": "intro", "enter": func(): _put_target(false), "card": true, "title": "BOARDING POD",
			"text": "A pod carries you into an enemy ship in seconds. But **a miss kills you**, so look first and fire then. If it goes wrong here, you start again in the pod room."},
		{"id": "room", "text": "Walk into the **pod room**.",
			"check": _at_pod,
			"marker": func(): return part_world(my_ship(), _pod()), "label": "POD ROOM",
			"solve": _to_pod, "limit": 60.0},
		{"id": "aim", "text": "Look at the **practice ship**. The window shows where the pod would go: turn until it says **LANDS ABOARD**.",
			"check": func(): return _said_for("hull", 0.6),
			"hint": "The pod leaves the way you look, also up and down. The arrow in the window points at the ship.",
			"solve": func(): await _look_until(func(): return tut.step().get("id", "") != "aim", 0.0, 15.0), "limit": 40.0},
		{"id": "past", "text": "Now look **past** it. The window says **MISSES**: this shot would kill you, so a tap does not fire it.",
			"check": func(): return _saw("past", _said_for("fuel", 1.0)),
			"solve": func(): await _look_until(func(): return _seen.has("past"), 0.9, 15.0), "limit": 40.0},
		{"id": "over", "text": "Look at the ship again and press {USE}. You ride in the pod: **steer with the mouse**, the line at the top says where you will hit.",
			"check": func(): return _saw("over", _aboard_it()),
			"hint": "Fire only while the window says LANDS ABOARD. The fuel lasts %d s." % int(Defs.POD_FUEL_TIME),
			"solve": _ride, "limit": 60.0},
		{"id": "guard", "enter": func(): _put_target(true); _in_pod_room(),
			"text": "You are aboard. Now the same again, from your own pod room, and this ship has **point defence**. Look at it and read the window.",
			"check": func(): return _saw("named", _said_for("shot", 1.5)),
			"solve": func(): await _look_until(func(): return _seen.has("named"), 0.0, 15.0), "limit": 40.0},
		{"id": "gun", "text": "Point defence shoots pods: **break it first**. Sit down at the gun: {MAN}.",
			"check": func(): return seated(SEAT) or _pd_gone(),
			"marker": func(): return part_world(my_ship(), _roof()), "label": "GUN",
			"solve": _to_gun, "limit": 60.0},
		{"id": "shoot", "text": "{Z} shows the ship up close. {RIGHT CLICK} on its **point defence** marks it, then hold {CLICK}.",
			"check": _pd_gone,
			"marker": func(): return part_world(ship_of("drone"), _pd()), "label": "POINT DEFENCE",
			"progress": func(): return 1.0 - ship_of("drone").hp[_pd()] / ship_of("drone").max_hp[_pd()] if _pd() >= 0 else 1.0,
			"hint": "No mark: a shot goes to the part you point at.",
			"solve": _gun_down, "limit": 90.0},
		{"id": "again", "text": "Back to the **pod room**, look at the ship until it says **LANDS ABOARD**, and press {USE}.",
			"check": func(): return _saw("again", _aboard_it()),
			"marker": func(): return part_world(my_ship(), _pod()) if not _at_pod() else null, "label": "POD ROOM",   # there the window's arrow leads
			"solve": func():
				await _to_pod()
				await _ride(), "limit": 90.0},
		{"id": "back", "card": true, "title": "NO WAY BACK",
			"text": "A pod takes you there, not back: take the ship, or leave by its hatch in your suit."},
		{"id": "end", "card": true, "title": "BOARDING POD",
			"text": "With a friend it is quicker: one shoots, one waits at the pod. Or launch the pod and fire missiles right after it: they draw its fire."},
	])
