extends Node
## Base for one Flight School chapter (scripts/tutorial/ch_*.gd).
## A chapter spawns its ships (setup_host), then hands the director a list of
## steps. A step is a Dictionary:
##   text      one short line; {W}, {CLICK}, {F} ... become key caps
##   check     Callable -> bool: the game noticed you did it
##   progress  Callable -> float 0..1 (optional): ring on the card
##   marker    Callable -> Variant: a world point (Vector3) to point at, or null
##   label     text under the marker ("DUMMY", "REACTOR")
##   enter     Callable run once when the step starts (set the scene up)
##   hint      second sentence shown when the player seems stuck
##   card      true: a "why" card, the player presses Continue (Enter)
##   solve     Callable (coroutine): how the autoplay test does the step,
##             with real key and mouse events where it can
##   limit     seconds the autoplay may need (default 40)

const Interior := preload("res://scripts/interior/interior.gd")
const CombatShip := preload("res://scripts/combat/combat_ship.gd")

var arena: Node
var tut: Node
var news: Array = []   # match news this lesson is about (tutorial.gd NEWS)
## The player's ship and the scenario's other ships, by role (shared by all acts).
var ids: Dictionary:
	get:
		return tut.ids


func title() -> String:
	return ""


func setup_host() -> void:
	pass


func steps() -> Array:
	return []


## Test runs that start at a later act (--tutorial-act=N) call this on every
## act before N, so the world looks as if you had played it.
func skip_to_here() -> void:
	pass


## Override to drive a seat nobody sits in. Return true when handled.
func seat_input(_s: Node, _seat: String) -> bool:
	return false


func before_simulate(_s: Node) -> void:
	pass


func tick(_delta: float) -> void:
	pass


# --- Spawning ------------------------------------------------------------------

## design: a preset name, or a design Dictionary (scripts/tutorial/drones.gd).
func spawn(role: String, team: int, design: Variant, pos: Vector3, yaw: float, safe := true) -> Node:
	var data: Dictionary = DesignLib.normalize(design) if design is Dictionary else {}
	# Every Flight School ship lives in the home system (space-local: pos is
	# in that system's frame).
	var id: int = arena.spawn_design(team, str(data.get("name", design)) if design is Dictionary else str(design), pos, yaw, 0, data, tut.home_sys)
	ids[role] = id
	var s = arena.ships.get(id)
	if s and safe:
		s.set_meta("tutorial_safe", true)
	return s


## Move a ship within the home system: the one path (Galaxy.place) that keeps
## its system id right once systems are stacked.
func place(s: Node, pos: Vector3) -> void:
	if arena.galaxy and arena.galaxy.has_method("place"):
		arena.galaxy.place(s, tut.home_sys, pos)
	else:
		s.global_position = pos


func ship_of(role: String) -> Node:
	var s = arena.ships.get(ids.get(role, -1))
	return s if s != null and is_instance_valid(s) else null


# --- The player ------------------------------------------------------------------

## A HUD panel's screen rect for a sheet focus (controller member name,
## e.g. "_volley_bar", "own_panel"), or null when it isn't showing.
func hud_rect(member: String) -> Variant:
	var c = ctl().get(member) if ctl() else null
	if c is Control and is_instance_valid(c) and (c as Control).is_visible_in_tree():
		return (c as Control).get_global_rect()
	return null


func ctl() -> Node:
	return arena.controller


func me() -> Dictionary:
	return arena.crew.get(multiplayer.get_unique_id(), {})


func my_ship() -> Node:
	return ship_of("me")


func seated(seat := "") -> bool:
	var m := me()
	return int(m.get("ship", 0)) != 0 and (seat == "" or m.get("seat", "") == seat)


func walking() -> bool:
	return int(me().get("walk", 0)) != 0


## Where the player stands (ship-local), or null.
func my_local() -> Variant:
	var a = arena.avatar_pos.get(multiplayer.get_unique_id())
	return a[1] if a != null else null


func my_tile() -> Variant:
	var l = my_local()
	return Interior.tile_of(l) if l != null else null


## World point of part i of ship s (its centre).
func part_world(s: Node, i: int) -> Variant:
	if s == null or i < 0:
		return null
	return s.to_global(s.cell_pos(i))


func first_part(s: Node, family: String) -> int:
	if s == null:
		return -1
	for i in s.types.size():
		if Defs.family(s.types[i]) == family:
			return i
	return -1


func parts(s: Node, family: String) -> Array:
	var out := []
	if s == null:
		return out
	for i in s.types.size():
		if Defs.family(s.types[i]) == family:
			out.append(i)
	return out


## Is the player standing in the room of part i (or next to it)?
func near_part(s: Node, i: int, reach := 1.6) -> bool:
	var l = my_local()
	if l == null or s == null or i < 0 or int(me().get("walk", 0)) != s.ship_id:
		return false
	for c in s.cells_of(i):
		if (Interior.tile_center(c) as Vector3).distance_to(l) <= reach * CombatShip.CELL:
			return true
	return false


# --- Autoplay input (as a person makes it; same as scripts/dev/playtest.gd) --------

func key(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = down
	Input.parse_input_event(e)


func tap(k: Key) -> void:
	key(k, true)
	await frames(3)
	key(k, false)


func hold(k: Key, seconds: float) -> void:
	key(k, true)
	await wait(seconds)
	key(k, false)


func button(b: MouseButton, down: bool) -> void:
	if down and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED   # as a player's click into the game would
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	e.position = get_viewport().get_visible_rect().size / 2.0
	Input.parse_input_event(e)


## A click in the target window: the pointer is free there (`button` catches it).
func free_button(b: MouseButton, down: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var e := InputEventMouseButton.new()
	e.button_index = b
	e.pressed = down
	e.position = get_viewport().get_mouse_position()
	e.global_position = e.position
	Input.parse_input_event(e)


func click(b: MouseButton) -> void:
	button(b, true)
	await frames(3)
	button(b, false)


func mouse(total: Vector2, seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	var sent := Vector2.ZERO
	while true:
		var k := clampf((Time.get_ticks_msec() - t0) / 1000.0 / seconds, 0.0, 1.0)
		var e := InputEventMouseMotion.new()
		e.relative = total * k - sent
		sent = total * k
		e.position = get_viewport().get_visible_rect().size / 2.0
		Input.parse_input_event(e)
		if k >= 1.0:
			break
		await get_tree().process_frame


func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


# --- Sheet stills: a beat (the autoplay stops at the moment the picture is
# about: at the ladder, at the hatch, before pressing the key) -------------
var _beat_here := false
var _beat_go := false
var ladder_beat := false   # walk_to stops at the next ladder for a beat


func beat_arm() -> void:
	_beat_here = false
	_beat_go = false


## In a solve: wait here while the sheet still is taken (only with --sheet-shots).
func beat() -> void:
	if tut.sheet_shots == "" or _beat_go:
		return
	_beat_here = true
	await until(func(): return _beat_go, 40.0)


func beat_pre() -> void:
	await until(func(): return _beat_here, 40.0)
	await wait(0.6)


func beat_post() -> void:
	_beat_go = true
	ladder_beat = false


## No arrow "TO THE COCKPIT: fly the ship" while the card sends you elsewhere.
func no_seat_arrow(all: Array) -> Array:
	for st: Dictionary in all:
		var quiet: Array = st.get("quiet", [])
		if not "job_seat" in quiet:
			st["quiet"] = quiet + ["job_seat"]
	return all


# --- Sheet stills: a close camera (vision: a hurt ship close up) ------------
var _sheet_pin: Node


## Puts the view camera `dist` metres from `at`, on the side `from` lies on
## and a bit above, until sheet_cam_off(); the HUD marks follow it. A node
## that runs after the controller and the split view re-pins the camera
## every frame (in lock view the main view is the split's first camera).
func sheet_cam(at: Vector3, from: Vector3, dist: float) -> void:
	sheet_cam_off()
	var d := from - at
	d.y = 0.0
	d = d.normalized() if d.length() > 0.1 else Vector3.BACK
	var pos := at + d * dist * 0.8 + Vector3.UP * dist * 0.6
	var pin := SheetPin.new()
	pin.xf = Transform3D(Basis.IDENTITY, pos).looking_at(at, Vector3.UP)
	pin.ctl = ctl()
	pin.process_priority = 100000
	get_tree().root.add_child(pin)
	_sheet_pin = pin
	await frames(4)


func sheet_cam_off() -> void:
	if _sheet_pin and is_instance_valid(_sheet_pin):
		_sheet_pin.queue_free()
	_sheet_pin = null


class SheetPin extends Node:
	var xf: Transform3D
	var ctl: Node

	func _process(_d: float) -> void:
		var cam: Camera3D = null
		if ctl and is_instance_valid(ctl) and ctl.has_method("_split_on") and ctl._split_on() and not ctl._split._cams.is_empty():
			cam = ctl._split._cams[0]
		else:
			cam = get_viewport().get_camera_3d()
		if cam:
			cam.global_transform = xf


## Waits (game time, so slow test machines don't time out) until cond is true.
func until(cond: Callable, limit: float) -> bool:
	var t := 0.0
	while t < limit:
		if cond.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return false


## Free flight: steer the nose toward a world point with the mouse, like a hand
## would (mouse deltas toward the wanted heading, capped per frame).
func steer_to(p: Vector3, seconds: float) -> void:
	# Game time, and until the nose is there: on a machine that draws less than
	# one picture a second, 1.5 real seconds were one push, and the ship set
	# off past its goal.
	var t := 0.0
	while t < seconds or (nose_off(p) > 0.15 and t < seconds + 8.0):
		if my_ship() == null:
			return
		aim_step(p)
		await get_tree().physics_frame
		t += get_physics_process_delta_time()


## Radians between the nose and a world point.
func nose_off(p: Vector3) -> float:
	var s := my_ship()
	return 0.0 if s == null else (-s.global_basis.z).angle_to(p - s.global_position)


## One frame's worth of mouse toward a world point (for use inside until()).
## Free flight is a stick (G v0.15): the drag sets how hard the ship turns
## and eases off by itself, so this is a closed loop: each frame it moves the
## mouse so the stick deflection matches the nose's error to the target
## (controls' stick_toward), the way a player keeps nudging the mouse.
func aim_step(p: Variant) -> void:
	var s := my_ship()
	if s == null or p == null:
		return
	var d: Vector3 = ((p as Vector3) - s.global_position).normalized()
	var want_yaw := atan2(-d.x, -d.z)
	var want_pitch := asin(clampf(d.y, -1.0, 1.0))
	var c := ctl()
	var e := InputEventMouseMotion.new()
	e.position = get_viewport().get_visible_rect().size / 2.0
	if not c.has_method("stick_toward"):   # before the stick: the mouse sets the heading
		var sens: float = c.AIM_SENS
		e.relative = Vector2(clampf(wrapf(c._head_yaw - want_yaw, -PI, PI) / sens, -40, 40), clampf((c._head_pitch - want_pitch) / sens, -40, 40))
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		return
	var rel: Vector2 = c.stick_toward(s, p as Vector3)
	if rel.length() < 0.5:
		return
	e.relative = rel.limit_length(120.0)
	Input.parse_input_event(e)
	# Hand it to the controller now: the game reads buffered motion once per
	# drawn frame, and at a low frame rate several physics steps' pushes would
	# pile up and swing the stick from full left to full right.
	Input.flush_buffered_events()


## Keep a family's batteries full (chapters before POWER teaches refuelling).
func top_up(s: Node, family: String) -> void:
	if s == null:
		return
	for i in s.types.size():
		if Defs.family(s.types[i]) == family and s.store_max[i] > 0.0:
			s.store[i] = s.store_max[i]


## Tile path through the ship (doors and open passages, same deck; a ladder
## step is a change of y), breadth first. [] if there is none.
func tile_path(s: Node, from: Vector3i, to: Vector3i) -> Array:
	var prev := {from: from}
	var q: Array = [from]
	while not q.is_empty():
		var t: Vector3i = q.pop_front()
		if t == to:
			break
		var ns: Array = []
		for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			if Interior.connected(s, t, t + d):
				ns.append(t + d)
		for dy in [1, -1]:
			if Interior.has_ladder(s, t, dy):
				ns.append(t + Vector3i(0, dy, 0))
		for n in ns:
			if not prev.has(n):
				prev[n] = t
				q.append(n)
	if not prev.has(to):
		return []
	var path: Array = [to]
	while path[0] != from:
		path.push_front(prev[path[0]])
	return path


var no_paths := 0   # test: a player could not have walked there


## Walk to part i of the ship you stand in, like a player: hold W and turn
## toward the next tile of the path (through doors; E/C on ladders). If it
## gets stuck it steps there and says so in the log.
func walk_to(s: Node, i: int, limit := 14.0) -> void:
	var t0 := Time.get_ticks_msec()
	var goal_tile: Vector3i = Vector3i(s.cells[i])
	if not Interior.walkable(s, goal_tile):
		goal_tile = Interior.nearest_walkable(s, goal_tile)
		if goal_tile.y != s.cells[i].y:   # the deck above is as near, but it is out of reach from there
			for d in Interior.FLAT:
				if Interior.walkable(s, Vector3i(s.cells[i]) + d):
					goal_tile = Vector3i(s.cells[i]) + d
					break
	var l0 = my_local()
	if l0 == null:
		return
	var path := tile_path(s, Interior.tile_of(l0), goal_tile)
	if path.is_empty():   # a part shot away: any side of it that can be walked to
		for d in Interior.FLAT:
			var side: Vector3i = Vector3i(s.cells[i]) + d
			var other := tile_path(s, Interior.tile_of(l0), side) if Interior.walkable(s, side) else []
			if not other.is_empty() and (path.is_empty() or other.size() < path.size()):
				path = other
				goal_tile = side
	if path.is_empty():
		no_paths += 1
		print("[tutorial] (no tile path from %s to %s)" % [str(Interior.tile_of(l0)), str(goal_tile)])
	var k := 1
	key(KEY_W, true)
	while k < path.size() and (Time.get_ticks_msec() - t0) / 1000.0 < limit:
		var l = my_local()
		if l == null:
			break
		var here: Vector3i = Interior.tile_of(l)
		if here.y == goal_tile.y and Interior.in_reach(s, l, i):
			break   # close enough to work it: don't push into its machinery
		var nxt: Vector3i = path[k]
		if nxt.y != here.y:
			if ladder_beat and tut.sheet_shots != "":   # the still: onto the ladder's middle, out of reach of the seat beside it
				var mid: Vector3 = Interior.tile_center(here)
				var t1 := Time.get_ticks_msec()
				while Time.get_ticks_msec() - t1 < 3000:
					var at = my_local()
					if at == null or Vector2(mid.x - at.x, mid.z - at.z).length() < 0.25:
						break
					ctl()._walk_yaw = atan2(at.x - mid.x, at.z - mid.z)
					await get_tree().physics_frame
			key(KEY_W, false)
			if ladder_beat:
				await wait(0.4)
				await beat()
			await tap(Keybinds.key("ladder_up") if nxt.y > here.y else Keybinds.key("ladder_down"))
			await wait(0.7)
			key(KEY_W, true)
			k += 1
			continue
		var target: Vector3 = Interior.tile_center(nxt)
		var d: Vector3 = target - (l as Vector3)
		d.y = 0.0
		if here == nxt and (k < path.size() - 1 or d.length() < 0.6):
			k += 1
			continue
		ctl()._walk_yaw = atan2(-d.x, -d.z)
		await get_tree().physics_frame
	key(KEY_W, false)
	var l2 = my_local()
	if l2 != null and Interior.in_reach(s, l2, i):
		return
	if l2 == null or Interior.tile_of(l2) != goal_tile:
		print("[tutorial] (autoplay could not walk to the %s, stepped there: at %s, goal %s, path %s)" % [s.types[i], str(Interior.tile_of(l2)) if l2 != null else "?", str(goal_tile), str(path)])
		ctl().teleport(Interior.tile_center(goal_tile))
		await wait(0.4)


## The ladder may end in the gun's own room, a step away from its seat.
func step_to_seat(seat: String) -> void:
	var there := func() -> bool: return my_local() == null or arena.nearest_free_seat(my_ship(), my_local()) == seat
	if there.call():
		return
	var d: Vector3 = Interior.tile_center(Interior.seat_tile(my_ship(), seat)) - (my_local() as Vector3)
	ctl()._walk_yaw = atan2(-d.x, -d.z)
	key(KEY_W, true)
	await until(there, 4.0)
	key(KEY_W, false)


## A sheet picture box of w x h screen px centred on p (a world point or a
## screen Vector2), kept on screen; ring_r > 0 adds a callout ring there.
## For "sheet_out" Callables: boxes that follow what moves.
func screen_box(p: Variant, w: float, h: float, ring_r := 0.0, to := "") -> Dictionary:
	var vs: Vector2 = tut.get_viewport().get_visible_rect().size
	var c := vs * 0.5
	if p is Vector3:
		var v = tut._screen_px([p, 1.0])
		if v != null:
			c = Vector2(v[0], v[1])
	elif p is Vector2:
		c = p
	var x0 := clampf(c.x - w * 0.5, 0.0, maxf(0.0, vs.x - w))
	var y0 := clampf(c.y - h * 0.5, 0.0, maxf(0.0, vs.y - h))
	var d := {"box": [int(x0), int(y0), int(x0 + w), int(y0 + h)]}
	if ring_r > 0.0:
		d["ring"] = [int(c.x), int(c.y), int(ring_r)]
	if to != "":
		d["to"] = to
	return d


# --- The maps ----------------------------------------------------------------------

var _hud: Node = null

## The galaxy HUD (maps): found by its script, it has no fixed name.
func _maps() -> int:
	if _hud == null or not is_instance_valid(_hud):
		for n in get_tree().root.find_children("*", "Control", true, false):
			var sc = n.get_script()
			if sc and str(sc.resource_path).ends_with("galaxy_hud.gd"):
				_hud = n
				break
	return int(_hud.get("map_mode")) if _hud else -1


## Beside the open map, under the notes on its star: at the top the card lay
## over the map's name and those notes.
func _beside_map() -> Rect2:
	if _maps() <= 0:
		return Rect2()
	var vs: Vector2 = _hud.get_viewport_rect().size
	var x: float = vs.x - _hud.map_left_edge(vs) + 12.0
	return Rect2(x, vs.y * 0.385, vs.x - 12.0 - x, vs.y * 0.4)
