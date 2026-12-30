extends "res://scripts/dev/playtest.gd"
## QA session: a long, mixed play session driven by real input, the way one
## person plays a whole round. It loops pilot fights, crew jobs on foot
## (walk to the reactor, take a battery, plug it in, put out fires, repair)
## and gunner turns until --qa-secs run out, and logs what a player meets.
## Run: godot --path . -- --offline --bots=0 --playtest=qa --qa-secs=600 --shots=/tmp/qa/s
## Prints "[qa] {...}" lines (samples, events, issues) and "QA DONE {...}".

const Interior := preload("res://scripts/interior/interior.gd")
const GalaxyG := preload("res://scripts/galaxy/galaxy_gen.gd")

var qa_secs := 600.0
var only := ""   # --qa-only=pilot|foot: stay in the pilot's seat, or do everything else
var shot_every := 20.0
var _t0 := 0
var _last_shot := -999.0
var _last_sample := -999.0
var _last_inc := -999.0
var stats := {"phases": {}, "deaths": 0, "kills": 0, "walk_stuck": 0, "unreachable": 0, "cells_delivered": 0,
	"cells_taken": 0, "fires_out": 0, "repairs": 0, "no_battery_source": 0, "no_sink": 0, "fps_min": 999, "fps_sum": 0, "fps_n": 0,
	"seat_fail": 0, "issues": []}


func _ready() -> void:
	key(KEY_F13, false)   # the hints name the letters of my keyboard from the start
	super._ready()
	# Software GL in xvfb draws ~4 fps; let physics catch up so game time
	# keeps pace with wall time (the default 8 steps a frame halves it).
	Engine.max_physics_steps_per_frame = 20
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-secs="):
			qa_secs = float(a.trim_prefix("--qa-secs="))
		if a == "--qa-travel-only":
			travel_only = true
		if a == "--qa-stay":
			stay = true
		if a == "--qa-dive":
			dive = true
		if a.begins_with("--qa-shot-every="):
			shot_every = float(a.trim_prefix("--qa-shot-every="))
		if a.begins_with("--mix-probe="):
			var probe: Node = load("res://scripts/dev/mix_probe.gd").new()
			probe.path = a.trim_prefix("--mix-probe=")
			add_child(probe)
		if a.begins_with("--qa-only="):
			only = a.trim_prefix("--qa-only=")


var _phys_frames := 0


func _physics_process(_d: float) -> void:
	_phys_frames += 1


## Seconds of game time (physics ticks); xvfb runs slower than real time.
func game_s() -> float:
	return _phys_frames / float(Engine.physics_ticks_per_second)


## All waits and limits run on game time, so a slow xvfb frame rate
## doesn't shorten in-game timers (jump charge, repairs, phases).
func now_s() -> float:
	return game_s()


func wall_s() -> float:
	return (Time.get_ticks_msec() - _t0) / 1000.0


func qa(kind: String, data: Dictionary) -> void:
	data["t"] = snappedf(wall_s(), 0.1)
	data["game_t"] = snappedf(game_s(), 0.1)
	data["kind"] = kind
	print("[qa] ", JSON.stringify(data))


func issue(text: String) -> void:
	if not text in stats.issues:
		stats.issues.append(text)
		qa("issue", {"text": text})


## Called often: periodic screenshots and samples.
func tick(tag: String) -> void:
	if _m_what != "" and _m_next > 0.0:   # the minute's line also on long ways
		_m_line()
	_m_look_home()
	var t := now_s()
	if t - _last_sample >= 2.0:
		_last_sample = t
		var fps := Engine.get_frames_per_second()
		stats.fps_min = mini(stats.fps_min, fps)
		stats.fps_sum += fps
		stats.fps_n += 1
		var s = ship()
		var c := me()
		qa("sample", {"phase": tag, "fps": fps, "seat": c.get("seat", ""), "walk": c.get("walk", 0), "carry": c.get("carry", 0),
			"hp": snappedf(s.health_fraction(), 0.01) if s else -1.0, "enemies": _enemies().size(), "fires": s.fires.size() if s else 0,
			"breaches": s.breaches.size() if s else 0, "o2": roundi(s.oxygen) if s else 0})
	if t - _last_shot >= shot_every:
		_last_shot = t
		await shot(tag)
	# INCOMING lives under a second: slow to one step a frame while it is up.
	if t - _last_inc > 6.0 and ctl()._fx.incoming_text() != "" and alive_on_ship():
		_last_inc = t
		var was := Engine.max_physics_steps_per_frame
		Engine.max_physics_steps_per_frame = 1
		qa("incoming", {"text": ctl()._fx.incoming_text()})
		await shot("incoming")
		Engine.max_physics_steps_per_frame = was


func _enemies() -> Array:
	var out := []
	var my_team: int = me().get("team", -1)
	for id in arena.ships:
		var s = arena.ships[id]
		if is_instance_valid(s) and s.alive and s.team != my_team:
			out.append(s)
	return out


func alive_on_ship() -> bool:
	var c := me()
	return c.get("dead", 0.0) <= 0.0 and (c.get("ship", 0) != 0 or c.get("walk", 0) != 0)


## Waits (sampling) until we have a ship again after a death.
func wait_respawn(limit: float) -> bool:
	var t := now_s()
	var tried_y := false
	var last_y := -999.0
	var printed := false
	while now_s() - t < limit:
		if me().get("ship", 0) != 0 and ship() != null:
			return true
		# Galaxy: back at base on foot. A player reads "Y: take a spare ship
		# or join a teammate's crew", opens the shipyard and clicks a ship.
		if (not tried_y or (printed and now_s() - last_y > 15.0)) and now_s() - t > 12.0 and arena.galaxy != null and me().get("walk", 0) != 0:
			tried_y = true
			last_y = now_s()
			if printed and _m_short(int(me().team)) != "":   # the yard waits for a material: buy that one
				qa("respawn_short", {"of": _m_short(int(me().team))})
				await _m_market(_m_short(int(me().team)))
			await tap(KEY_Y)
			await wait(1.0)
			await shot("shipyard")
			# The ship list fills in a moment after the panel opens: look for a while.
			var picked := ""
			for i in 6:
				picked = _click_button_starting(["Take the parked spare", "Take spare", "Join "])
				if picked != "":
					break
				picked = await _click_yard_take_row()
				if picked != "":
					break
				await wait(0.5)
			if picked == "" and not printed:
				qa("shipyard_buttons", {"seen": _button_texts()})
				# No spare and no seat: a player prints the selected design.
				var pr := await _click_yard_rect(38.0)
				if pr == "" and arena.economy != null:   # what stands there is too dear: a cheaper one, the dearest I can pay
					await tap(KEY_Y)
					await wait(0.6)
					for w in ["Ranger", "Gleaner", "Dart", "Mosquito"]:   # no ship at all: nobody waits for a frigate (match of 29 Dec: ten minutes)
						if _m_can(int(me().team), w):
							pr = w if await _m_yard(w) else ""
							qa("respawn_print", {"design": w, "pressed": pr != ""})
							break
					await tap(KEY_Y)
					await wait(0.6)
				printed = pr != ""
				qa("shipyard_print", {"clicked": pr})
				if not printed:
					issue("after death in galaxy: the shipyard (Y) offers no spare, no seat and no PRINT")
			qa("shipyard", {"picked": picked, "printed": printed})
			await wait(1.0)
			await tap(KEY_Y)
		await tick("respawn")
		await wait(0.25)
	return false


## The shipyard panel draws its "TAKE A SHIP" rows itself (26 px high rects in
## _hits): click the bottom one like a player would (parked spare is listed last).
func _click_yard_take_row() -> String:
	return await _click_yard_rect(26.0)


## Clicks the lowest drawn shipyard rect of a given height (26 = TAKE row,
## 38 = PRINT button) with a real mouse click.
func _click_yard_rect(h_px: float) -> String:
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control and n.is_visible_in_tree() and "_hits" in n and str(n.get_script().resource_path).ends_with("shipyard_panel.gd"):
			var best: Rect2 = Rect2()
			for h in n._hits:
				var rc: Rect2 = h[0]
				if is_equal_approx(rc.size.y, h_px) and rc.position.y > best.position.y:
					best = rc
			if best.size.y == 0.0:
				return ""
			var at: Vector2 = n.get_global_transform_with_canvas() * best.get_center()
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			Input.warp_mouse(at)
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.position = at
			e.global_position = at
			e.pressed = true
			Input.parse_input_event(e)
			await frames(2)
			var u := e.duplicate()
			u.pressed = false
			Input.parse_input_event(u)
			return "yard row at %s" % str(at.round())
		stack.append_array(n.get_children())
	return ""


func _button_texts() -> Array:
	var out := []
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and n.is_visible_in_tree():
			out.append(str(n.text).left(40) + (" (off)" if n.disabled else ""))
		stack.append_array(n.get_children())
	return out


func _click_button_starting(prefixes: Array) -> String:
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and n.is_visible_in_tree() and not n.disabled:
			for p in prefixes:
				if str(n.text).begins_with(p):
					n.emit_signal("pressed")
					return n.text
		stack.append_array(n.get_children())
	return ""


# --- Navigation on foot (a person walking with W and the mouse) -------------------

func walk_ship() -> Node:
	return arena.ships.get(me().get("walk", 0))


## Same spot as Interior._ladder_spot (offset from the tile's floor centre).
func ladder_offset(s: Node, lower: Vector3i) -> Vector3:
	var tile: float = Interior.TILE
	var near := tile / 2.0 - 0.14
	if s == null or not Interior.walkable(s, lower + Vector3i(1, 0, 0)):
		return Vector3(near, 0, tile * 0.32)
	if not Interior.walkable(s, lower + Vector3i(0, 0, 1)):
		return Vector3(tile * 0.32, 0, near)
	return Vector3(tile * 0.32, 0, tile * 0.32)


func my_tile() -> Vector3i:
	return Interior.tile_of(ctl()._walk_pos)


## Shortest tile path through joined tiles (doors, hatches, ladders).
func path_to(s: Node, from: Vector3i, to: Vector3i) -> Array:
	var prev := {from: from}
	var queue := [from]
	while not queue.is_empty():
		var t: Vector3i = queue.pop_front()
		if t == to:
			break
		for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, 1, 0), Vector3i(0, -1, 0)]:
			var n: Vector3i = t + d
			if prev.has(n) or not Interior.connected(s, t, n):
				continue
			prev[n] = t
			queue.append(n)
	if not prev.has(to):
		return []
	var out := [to]
	while out[0] != from:
		out.push_front(prev[out[0]])
	return out


## Walks to a tile like a player: face the next tile, hold W, E/C on ladders.
## Returns false when stuck or unreachable.
func walk_to(goal: Vector3i, limit := 25.0, tag := "walk") -> bool:
	var s := walk_ship()
	if s == null:
		return false
	var p := path_to(s, my_tile(), goal)
	if p.is_empty():
		stats.unreachable += 1
		qa("unreachable", {"from": str(my_tile()), "to": str(goal), "ship": s.display_name()})
		return false
	var t0 := now_s()
	var idx := 1
	var last_pos: Vector3 = ctl()._walk_pos
	var still := 0.0
	key(KEY_W, true)
	while idx < p.size():
		if walk_ship() == null or now_s() - t0 > limit:
			break
		var next: Vector3i = p[idx]
		var here := my_tile()
		if here == next:
			idx += 1
			continue
		# The ship changes under us (a tile becomes a hole, a door breaks):
		# plan again when the next step stops being walkable.
		var adj: bool = Vector3(next - here).length() < 1.01
		if not Interior.walkable(s, next) or (adj and not Interior.connected(s, here, next)):
			var np := path_to(s, here, goal)
			qa("replan", {"at": str(here), "next": str(next), "ok": not np.is_empty()})
			if np.is_empty():
				break
			p = np
			idx = 1
			continue
		if next.y != here.y:
			# Step onto the ladder spot first: at the tile centre F/C may pick the seat.
			var lower: Vector3i = here if next.y > here.y else next
			var spot: Vector3 = Interior.tile_center(here) + ladder_offset(walk_ship(), lower)
			# Many physics ticks run per drawn frame here, so a W release lands
			# late and the body overshoots the spot: tick once per frame on the way in.
			var steps_was := Engine.max_physics_steps_per_frame
			Engine.max_physics_steps_per_frame = 1
			var ts := now_s()
			while now_s() - ts < 3.0:
				var tv: Vector3 = spot - ctl()._walk_pos
				tv.y = 0.0
				if tv.length() < 0.15:
					break
				ctl()._walk_yaw = atan2(-tv.x, -tv.z)
				await get_tree().physics_frame
				await tick(tag)
			key(KEY_W, false)
			await frames(2)
			var spot_d: float = Vector2(spot.x - ctl()._walk_pos.x, spot.z - ctl()._walk_pos.z).length()
			await tap(Keybinds.key("ladder_up") if next.y > here.y else Keybinds.key("ladder_down"))
			await wait(0.3)
			Engine.max_physics_steps_per_frame = steps_was
			key(KEY_W, true)
			if my_tile().y != next.y:
				var lp: Vector3 = ctl()._walk_pos
				qa("ladder_fail", {"spot_dist_before": snappedf(spot_d, 0.01), "here": str(here), "next": str(next), "pos": str(lp.snapped(Vector3.ONE * 0.01)), "spot": str(spot.snapped(Vector3.ONE * 0.01)),
					"has_ladder": Interior.has_ladder(walk_ship(), here, next.y - here.y) if walk_ship() != null else false, "seat": me().get("seat", ""), "now": str(my_tile())})
				issue("ladder keys did not change deck at %s" % str(here))
				break
			continue
		var to: Vector3 = Interior.tile_center(next) - ctl()._walk_pos
		to.y = 0.0
		if to.length() > 0.05:
			ctl()._walk_yaw = atan2(-to.x, -to.z)
		await get_tree().physics_frame
		await tick(tag)
		var moved: float = ctl()._walk_pos.distance_to(last_pos)
		last_pos = ctl()._walk_pos
		still = still + get_physics_process_delta_time() if moved < 0.01 else 0.0
		if still > 2.0:
			stats.walk_stuck += 1
			qa("walk_stuck", {"at": str(my_tile()), "next": str(next), "pos": str(ctl()._walk_pos.snappedf(0.1)), "ship": s.display_name()})
			break
	key(KEY_W, false)
	# Settle onto the tile centre so reach checks work.
	var c: Vector3 = Interior.tile_center(goal) - ctl()._walk_pos
	c.y = 0
	if c.length() > 0.4 and my_tile() == goal:
		ctl()._walk_yaw = atan2(-c.x, -c.z)
		key(KEY_W, true)
		await wait(minf(c.length() / Defs.WALK_SPEED, 0.6))
		key(KEY_W, false)
	return my_tile() == goal


## Walkable tiles on the module's own deck from which it is in reach, nearest first.
func reach_tiles(s: Node, i: int) -> Array:
	var t: Vector3i = s.cells[i]
	var c := []
	for k in Interior.tiles(s):
		if k.y != t.y or not Interior.walkable(s, k):
			continue
		if Interior.in_reach(s, Interior.open_spot(s, k, Interior.tile_center(k)), i):
			c.append(k)
	c.sort_custom(func(a, b): return Vector3(a - t).length() < Vector3(b - t).length())
	return c


## Walks to the module and checks the game offers to plug there; tries the
## next tile in reach when it does not (a wall between, out of reach).
func walk_to_plug(s: Node, i: int) -> void:
	var cands := reach_tiles(s, i)
	if cands.is_empty():
		cands = [tile_of_module(s, i)]
	for k in cands.slice(0, 3):
		await walk_to(k, 15.0, "carry")
		var a: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
		if a.get("do", "") == "plug":
			return
		qa("plug_spot_retry", {"tile": str(k), "offer": a.get("text", "")})


func tile_of_module(s: Node, i: int) -> Vector3i:
	var t: Vector3i = s.cells[i]
	if Interior.walkable(s, t):
		return t
	# Reach is same-deck only: pick the nearest walkable tile on the module's
	# own deck from which the game says the module is in reach.
	var best := Vector3i(999, 999, 999)
	var best_d := INF
	for k in Interior.tiles(s):
		if k.y != t.y or not Interior.walkable(s, k):
			continue
		var spot := Interior.open_spot(s, k, Interior.tile_center(k))
		if not Interior.in_reach(s, spot, i):
			continue
		var d := Vector3(k - t).length()
		if d < best_d:
			best_d = d
			best = k
	if best_d < INF:
		return best
	return Interior.nearest_walkable(s, t)


func nearest_module(s: Node, cond: Callable) -> int:
	var best := -1
	var best_d := INF
	for i in s.cells.size():
		if cond.call(i):
			var d := Vector3(tile_of_module(s, i) - my_tile()).length()
			if d < best_d:
				best_d = d
				best = i
	return best


# --- Phases -----------------------------------------------------------------------

var _last_pilot_locked := true


## Flies at the nearest hole like a curious player, logging distance, speed,
## infall and how it ends.
var _past_pole := false


func phase_dive() -> void:
	var gx = arena.galaxy
	if me().get("seat", "") != "helm" and not await go_sit("helm"):
		return
	var sys: int = gx.system_of(ship().global_position)
	var hs: Array = gx.phenomena.holes(gx.system(sys))
	var best = null
	for h in hs:
		if not h.white and (best == null or h.pos.distance_to(ship().global_position) < best.pos.distance_to(ship().global_position)):
			best = h
	if best == null:
		qa("dive", {"note": "no hole in system %d" % sys})
		return
	qa("dive_start", {"dist": roundi(best.pos.distance_to(ship().global_position)), "horizon": roundi(best.horizon), "photon": roundi(best.ph_pro)})
	var t0 := now_s()
	var t_in := -1.0
	var last := -99.0
	var shots_at := [50000.0, 20000.0, 8000.0, 3000.0, 1500.0, 800.0, 400.0, 200.0]
	key(KEY_W, true)
	while now_s() - t0 < 600.0 and alive_on_ship() and ship() != null:
		var d: float = best.pos.distance_to(ship().global_position)
		# Come in over the pole (the hot disc lies in the equator), then drop.
		var pole: Vector3 = best.pos + best.axis.normalized() * maxf(4000.0, float(best.horizon) * 2.5)
		if not _past_pole and ship().global_position.distance_to(pole) < 800.0:
			_past_pole = true
			qa("dive_pole", {"dist": roundi(d)})
		var aim: Vector3 = best.pos if _past_pole else pole
		_cruising = ship().global_position.distance_to(aim) > 3000.0
		key(KEY_SPACE, _cruising)
		steer_to(aim)
		if not shots_at.is_empty() and d < shots_at[0]:
			shots_at.pop_front()
			await shot("dive_%dm" % int(d))
		if ship().has_meta("infall") and t_in < 0.0:
			t_in = now_s()
			key(KEY_SPACE, false)
			qa("horizon_crossed", {"dist": roundi(d), "speed": roundi(ship().velocity.length())})
			await shot("dive_horizon")
		if now_s() - last > 3.0:
			last = now_s()
			qa("dive_leg", {"dist": roundi(d), "speed": roundi(ship().velocity.length()), "note": ship().jump_note, "infall": ship().has_meta("infall"), "hull": snappedf(ship().health_fraction(), 0.01)})
		await get_tree().physics_frame
		await tick("dive")
	key(KEY_W, false)
	key(KEY_SPACE, false)
	await shot("dive_end")
	qa("dive_end", {"alive": alive_on_ship(), "secs": roundi(now_s() - t0), "inside_s": roundi(now_s() - t_in) if t_in >= 0.0 else -1})


func phase_pilot(secs: float) -> void:
	if me().get("seat", "") != "helm":
		if not await go_sit("helm"):
			return
	var t0 := now_s()
	var locked := false
	var volleys := 0
	_tab_done_phase = false
	key(KEY_D, true)
	while now_s() - t0 < secs and alive_on_ship():
		var s = ship()
		if s == null:
			break
		if not ctl().pilot_locked() and not _enemies().is_empty():
			await click(MOUSE_BUTTON_RIGHT)
			locked = ctl().pilot_locked()
			await wait(0.3)
		# Close in to ~200 m while orbiting (D held) to get round its front shield.
		var tg = target()
		locked = locked or ctl().pilot_locked()
		if ctl().pilot_locked() and tg != null:
			var far: bool = s.global_position.distance_to(tg.global_position) > 220.0
			if far != _closing:
				_closing = far
				key(KEY_W, far)
		if s.seat_full_charge("helm") >= 1.0 and target() != null and nose_error() < 15.0:
			await click(MOUSE_BUTTON_LEFT)
			volleys += 1
		# Mid-fight a person holds Tab and points at the worst room on the
		# ship bar to read it (vision R12: Tab pointing used in a fight).
		if not _tab_done_phase and now_s() - t0 > 12.0:
			_tab_done_phase = true
			await tab_point_worst()
		# A person wiggles W/S and Q/E now and then.
		if int(now_s()) % 9 == 0:
			key(KEY_Q, true)
			await wait(0.4)
			key(KEY_Q, false)
		await get_tree().physics_frame
		await tick("pilot")
	key(KEY_D, false)
	if _closing:
		_closing = false
		key(KEY_W, false)
	var info := {"name": "pilot", "secs": roundi(now_s() - t0), "locked": locked, "volleys": volleys}
	if not locked and ship() != null:
		var near := []
		for e in _enemies_near(1500.0):
			near.append([e.display_name(), roundi(e.global_position.distance_to(ship().global_position)), e.visible, e.team, e.is_visible_in_tree()])
		info["near_unlocked"] = near
	_last_pilot_locked = locked
	qa("phase", info)


func go_sit(seat: String) -> bool:
	var c := me()
	if c.get("seat", "") == seat:
		return true
	if c.get("seat", "") != "":
		await tap(Keybinds.key("man"))
		await wait(0.6)
	var s := walk_ship()
	if s == null:
		return false
	var tile: Vector3i = Interior.seat_tile(s, seat)
	await walk_to(tile, 25.0, "to_" + seat)
	await tap(Keybinds.key("man"))
	await wait(0.6)
	if me().get("seat", "") != seat:
		stats.seat_fail += 1
		var sc: Vector3 = Interior.tile_center(tile)
		qa("seat_fail", {"seat": seat, "at": str(my_tile()), "seat_tile": str(tile), "taken": arena.seat_taken(s.ship_id, seat),
			"dist": snappedf(Vector2(sc.x - ctl()._walk_pos.x, sc.z - ctl()._walk_pos.z).length(), 0.01), "now_seat": me().get("seat", ""), "walk": me().get("walk", 0)})
		return false
	return true


## Crew jobs: take a battery to whatever wants one, put out fires, repair.
var crew_urgent := false


func phase_crew(secs: float) -> void:
	if me().get("seat", "") != "":
		await tap(Keybinds.key("man"))
		await wait(0.8)
	if walk_ship() == null:
		issue("F at a seat did not put me on foot")
		return
	var t0 := now_s()
	await shot("crew_stood")
	while now_s() - t0 < secs and alive_on_ship() and walk_ship() != null:
		var s := walk_ship()
		if crew_urgent and _jobs(s).all(func(j): return j[1] < 2):
			break   # alone: back to the seat as soon as nothing urgent waits
		# 1 fires and breaches first.
		if not s.fires.is_empty() or not s.breaches.is_empty():
			var spot: Vector3i = (s.fires.keys() + s.breaches.keys())[0]
			await walk_to(spot, 15.0, "to_fire")
			if is_instance_valid(s) and walk_ship() != null and my_tile() != spot:
				qa("hazard_unreached", {"tile": str(spot), "me": str(my_tile())})
				await wait(2.0)
				continue
			var f0: float = float(s.fires.get(spot, s.breaches.get(spot, 0.0))) if is_instance_valid(s) else 0.0
			var hits0: int = s.hit_time.size() if is_instance_valid(s) and "hit_time" in s else 0
			var t1 := now_s()
			key(Keybinds.key("fix"), true)
			var trace: Array = []
			while now_s() - t1 < 12.0 and is_instance_valid(s) and alive_on_ship() and (s.fires.has(spot) or s.breaches.has(spot)):
				await get_tree().physics_frame
				await tick("fix_hazard")
				if is_instance_valid(s):
					var ap: Array = arena.avatar_pos.get(multiplayer.get_unique_id(), [])
					trace.append([snappedf(now_s() - t1, 0.01), Input.is_key_pressed(Keybinds.key("fix")),
						str(Interior.tile_of(ap[1])) if ap.size() > 1 else "none",
						snappedf(float(s.fires.get(spot, s.breaches.get(spot, 0.0))), 0.001)])
			key(Keybinds.key("fix"), false)
			qa("fix_trace", {"tile": str(spot), "ticks": trace.size(), "trace": trace})
			if not is_instance_valid(s):
				break
			if not alive_on_ship():
				qa("died_fixing", {"tile": str(spot), "before": snappedf(f0, 0.01), "fires": s.fires.size(), "o2": me().get("o2", -1)})
				break
			if s.fires.has(spot) or s.breaches.has(spot):
				qa("hazard_not_cleared", {"tile": str(spot), "me": str(my_tile()), "before": snappedf(f0, 0.01),
					"after": snappedf(float(s.fires.get(spot, s.breaches.get(spot, 0.0))), 0.01), "fires": s.fires.size(),
					"hits_during": (s.hit_time.size() - hits0) if "hit_time" in s else -1, "hull": snappedf(s.health_fraction(), 0.01)})
				issue("holding R for 12 s at a fire/breach did not clear it")
			else:
				stats.fires_out += 1
			continue
		# 2 broken parts.
		var broken := nearest_module(s, func(i): return s.hp[i] < s.max_hp[i] * 0.6 and Interior.walkable(s, s.cells[i]))
		if broken >= 0:
			await walk_to(tile_of_module(s, broken), 15.0, "to_repair")
			var t2 := now_s()
			key(Keybinds.key("fix"), true)
			while now_s() - t2 < 8.0 and is_instance_valid(s) and s.alive and s.hp[broken] < s.max_hp[broken] * 0.95:
				await get_tree().physics_frame
				await tick("repair")
			key(Keybinds.key("fix"), false)
			stats.repairs += 1
			continue
		# 3 a battery run.
		# The emptiest first: the nearest alone kept topping up the cockpit while every thruster was dry.
		var sink := _hungriest(s)
		if sink < 0:
			stats.no_sink += 1
			await wait(1.0)
			await tick("crew_idle")
			if now_s() - t0 > 8.0:
				break
			continue
		var src := nearest_module(s, func(i): return s.cell_source_ready(i))
		if src < 0:
			stats.no_battery_source += 1
			qa("no_battery_source", {"ship": s.display_name()})
			await wait(1.0)
			continue
		if me().get("carry", 0) > 0:
			var a0: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
			qa("carry_left", {"at": str(my_tile()), "carry": me().get("carry", 0), "offer": a0.get("text", ""), "do": a0.get("do", ""),
				"sink": s.types[sink] if sink >= 0 else "", "store": snappedf(float(s.store[sink]), 0.01) if sink >= 0 else -1.0,
				"store_max": snappedf(float(s.store_max[sink]), 0.01) if sink >= 0 else -1.0})
			issue("still carrying a battery after pressing use at the system that wanted it")
			await walk_to_plug(s, sink)
			await plug()
			if me().get("carry", 0) > 0:
				break
			continue
		await walk_to(tile_of_module(s, src), 15.0, "to_reactor")
		var t3 := now_s()
		var act: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
		if act.get("do", "") != "take_cell":
			issue("at the reactor tile, G does not offer to take a battery (offers '%s')" % act.get("do", "nothing"))
		key(Keybinds.key("use"), true)
		while now_s() - t3 < 6.0 and me().get("carry", 0) == 0:
			await get_tree().physics_frame
			await tick("take_battery")
		key(Keybinds.key("use"), false)
		if me().get("carry", 0) == 0:
			issue("holding G 6 s at the reactor gave no battery")
			continue
		stats.cells_taken += 1
		qa("battery", {"take_s": snappedf(now_s() - t3, 0.1)})
		await shot("carry_battery")
		sink = _hungriest(s)
		if sink < 0:
			issue("took a battery but nothing wants it any more")
			continue
		await walk_to_plug(s, sink)
		await plug()
		if me().get("carry", 0) == 0:
			stats.cells_delivered += 1
		else:
			var act2: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
			qa("plug_fail", {"sink": s.types[sink], "at": str(my_tile()), "sink_tile": str(tile_of_module(s, sink)), "offer": act2.get("text", ""), "do": act2.get("do", ""), "sink_i": sink, "store": snappedf(float(s.store[sink]), 0.01), "store_max": snappedf(float(s.store_max[sink]), 0.01), "wants": s.cell_sink_wants(sink), "hp": snappedf(float(s.hp[sink]), 0.1), "carry": me().get("carry", 0), "on_pod_bay": ctl()._on_pod_bay()})
			if ctl()._on_pod_bay():
				issue("G with a battery while standing IN the pod bay launches the (empty) pod instead of loading it: nothing happens, no message")
	qa("phase", {"name": "crew", "secs": roundi(now_s() - t0)})


## Steers in free flight like a hand on the mouse: pushes the aim toward a
## world point, holds W. Returns the distance left.
var _steer_frame := -1
var _closing := false
var stay := false          # --qa-stay: never leave the start system (fight where we are)
var dive := false          # --qa-dive: fly into the nearest black hole and log the fall
var travel_only := false   # --qa-travel-only: just fly the route (navigation checks)
var _last_hollow := -1


## A short press of the printed Y (the yard) stays short, also where a frame takes a second.
func tap(k: Key) -> void:
	key(k, true)
	if k != KEY_Y or _kb != "de":
		await frames(2)
	key(k, false)


## My hands sit on a German keyboard, as G's do (critic, 29 Dec): the letter the
## screen names lies on the other spot for Y and Z. --qa-keyboard=us is the old one.
static var _kb := ""
func key(k: Key, down: bool) -> void:
	if _kb == "":
		_kb = str(_qa_opt("keyboard", "de"))
		if _kb == "de" and "layout" in load("res://scripts/combat/keybinds.gd"):
			load("res://scripts/combat/keybinds.gd").layout = {KEY_Z: KEY_Y, KEY_Y: KEY_Z}
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	if _kb == "de" and k in [KEY_Y, KEY_Z]:
		e.physical_keycode = KEY_Z if k == KEY_Y else KEY_Y
	e.pressed = down
	Input.parse_input_event(e)


func steer_to(p: Vector3) -> float:
	var s = ship()
	if s == null:
		return INF
	# Mouse motion that turns the free-flight heading toward p (AIM_SENS
	# radians per pixel), at most 60 px a frame like a quick hand.
	# Input is flushed once per drawn frame but this runs every physics tick
	# (up to 20 per frame): send at most one motion per frame or they add up.
	if Engine.get_process_frames() == _steer_frame:
		return s.global_position.distance_to(p)
	_steer_frame = Engine.get_process_frames()
	# v0.16 free flight is a stick: a drag pulls the nose (closed loop,
	# the game's own helper for scripted drivers).
	var e := InputEventMouseMotion.new()
	if ctl().has_method("stick_toward") and not ctl().pilot_locked():
		# Closed loop like a hand, but under xvfb one drawn frame is many
		# physics ticks: scale the pull by the turn the ship makes in one
		# frame so it doesn't swing past the target every frame.
		var dt: float = clampf(now_s() - _steer_t, 0.016, 1.0)
		_steer_t = now_s()
		var lim: float = s.turn_limits(s.turn_thrusters(), float(s.types.size())).x
		var loc: Vector3 = s.global_basis.inverse() * (p - s.global_position).normalized()
		# Pitch by asin: with the point behind the ship an atan2 pitch reads
		# ~180 deg and tips the ship nose-up instead of turning it round.
		var err := Vector2(atan2(loc.x, -loc.z), -asin(clampf(loc.y, -1.0, 1.0)))
		# Nose steeply up or down: left and right of the ship flip with every
		# degree, a hand that follows them circles there for minutes (v0.24,
		# friend of a slow host). A person levels out: pull by the world.
		var nose: Vector3 = -s.global_basis.z
		if absf(nose.y) > 0.8:
			var to_w: Vector3 = (p - s.global_position).normalized()
			err = Vector2(-wrapf(atan2(-to_w.x, -to_w.z) - atan2(-nose.x, -nose.z), -PI, PI), -(asin(clampf(to_w.y, -1.0, 1.0)) - asin(clampf(nose.y, -1.0, 1.0))))
			if absf(err.y) > 0.4:
				err.x = 0.0
		var gain: float = maxf(0.6, lim * dt * 2.5)
		var want: Vector2 = (err / gain).limit_length(1.0) * ctl().STICK_PX
		e.relative = want - ctl()._stick_px
	elif ctl().pilot_locked() and is_instance_valid(arena.ships.get(s.target_id)):
		# Locked on, the mouse turns the pose against the line to the target.
		var los: Basis = s.los_basis(s.global_position, arena.ships[s.target_id].global_position, s.global_basis.y)
		var l: Vector3 = los.inverse() * (p - s.global_position).normalized()
		var d := Vector2(wrapf(atan2(-l.x, -l.z) - ctl()._face_raw.y, -PI, PI), asin(clampf(l.y, -1.0, 1.0)) - ctl()._face_raw.x)
		if d.length() < 0.05:
			return s.global_position.distance_to(p)
		e.relative = (-d / ctl().FACE_SENS).limit_length(200.0)
	else:
		var to: Vector3 = (p - s.global_position).normalized()
		var dyaw := wrapf(atan2(-to.x, -to.z) - ctl()._head_yaw, -PI, PI)
		var dpitch: float = asin(clampf(to.y, -1.0, 1.0)) - ctl()._head_pitch
		e.relative = (Vector2(-dyaw, -dpitch) / ctl().AIM_SENS).limit_length(60.0)
	Input.parse_input_event(e)
	return s.global_position.distance_to(p)


## Galaxy: fly lane by lane toward the enemy home system, jumping with Space.
var _visited := {}
var _tab_done_phase := false
var _no_clicks := "--qa-no-clicks" in OS.get_cmdline_user_args()


## Hold Tab, move the mouse onto the worst system chip of the ship bar, read
## it for 2 s (shots), let go. Logs what the bar showed.
func tab_point_worst() -> void:
	var bar = ctl().get("ship_bar")
	if bar == null or not bar.visible:
		qa("tab_point", {"note": "no ship bar"})
		return
	key(KEY_TAB, true)
	await wait(0.4)
	var best = null
	var best_state := -1
	for r in bar._rects:
		if r[1] == "sys" and int(r[2]) < bar._sys.size():
			var st: int = int(bar._sys[int(r[2])].get("state", 0))
			if st > best_state:
				best_state = st
				best = r
	if best == null:
		key(KEY_TAB, false)
		qa("tab_point", {"note": "no system chips"})
		return
	var at: Vector2 = bar.position + (best[0] as Rect2).get_center() * bar._scale
	get_viewport().warp_mouse(at)
	var ev := InputEventMouseMotion.new()
	ev.position = at
	ev.relative = Vector2(1, 0)
	Input.parse_input_event(ev)
	await wait(1.0)
	qa("tab_point", {"mouse_mode": Input.mouse_mode, "chip": str(bar._sys[int(best[2])].get("key", "")), "state": best_state, "hover": [bar._hover_kind, bar._hover_i]})
	await shot("tab_point")
	await wait(1.0)
	await shot("tab_point2")
	key(KEY_TAB, false)
	await wait(0.4)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
var _steer_t := 0.0

## Dust grit hurts above 40 m/s (Phenomena.GRIT_SPEED): a player who has
## died to it once slows down before a dust cloud. True while it holds the
## ship below grit speed (Shift and W released, S braking).
var _dust_slow := false


func _dust_at(p: Vector3) -> bool:
	var gx = arena.galaxy
	if gx == null or gx.phenomena == null:
		return false
	var sy: Dictionary = gx.system(gx.system_of(p))
	var local: Vector3 = p - sy.offset
	for f in sy.features:
		if str(f.get("kind", "")) == "dust" and f.has("pos"):
			if CloudShape.inside(f, local - GalaxyGen.feature_pos(f, gx.phenomena.clock())):
				return true
	return false


## Route round dust (a player looks at the map and flies round the cloud):
## a coarse grid A* over the system plane at the ship's height. Cells in
## dust (one cell of margin) or near the star are closed.
var _plan: Array = []
var _plan_key := ""
const NAV_N := 56


func _dust_dicts(sy: Dictionary) -> Array:
	return sy.features.filter(func(f): return str(f.get("kind", "")) == "dust" and f.has("pos"))


func _line_dusty(a: Vector3, b: Vector3) -> bool:
	for i in 48:
		if _dust_at(a.lerp(b, float(i) / 47.0)):
			return true
	return false


func plan_route(from: Vector3, to: Vector3) -> Array:
	var gx = arena.galaxy
	var sid: int = gx.system_of(from)
	var sy: Dictionary = gx.system(sid)
	var dust := _dust_dicts(sy)
	if _raw_dust or dust.is_empty() or not _line_dusty(from, to):
		return [to]
	var R: float = GalaxyGen.radius_of(sy) * 1.15
	var cell := 2.0 * R / NAV_N
	var y: float = (from - sy.offset).y
	var clk: float = gx.phenomena.clock()
	var closed := PackedByteArray()
	closed.resize(NAV_N * NAV_N)
	for f in dust:
		var fp: Vector3 = GalaxyGen.feature_pos(f, clk)
		var reach: float = float(f.get("radius", 0.0)) * 2.5 + cell
		for j in NAV_N:
			for i in NAV_N:
				var c := Vector3(-R + (i + 0.5) * cell, y, -R + (j + 0.5) * cell)
				if closed[j * NAV_N + i] == 1 or (reach > 0.0 and Vector2(c.x - fp.x, c.z - fp.z).length() > reach):
					continue
				for o in [Vector3.ZERO, Vector3(cell * 0.6, 0, 0), Vector3(-cell * 0.6, 0, 0), Vector3(0, 0, cell * 0.6), Vector3(0, 0, -cell * 0.6)]:
					if CloudShape.inside(f, c + o - fp):
						closed[j * NAV_N + i] = 1
						break
	for j in NAV_N:
		for i in NAV_N:
			var c := Vector2(-R + (i + 0.5) * cell, -R + (j + 0.5) * cell)
			if c.length() < 0.22 * R / 1.15:
				closed[j * NAV_N + i] = 1
	var lf: Vector3 = from - sy.offset
	var lt: Vector3 = to - sy.offset
	var si := Vector2i(clampi(int((lf.x + R) / cell), 0, NAV_N - 1), clampi(int((lf.z + R) / cell), 0, NAV_N - 1))
	var gi := Vector2i(clampi(int((lt.x + R) / cell), 0, NAV_N - 1), clampi(int((lt.z + R) / cell), 0, NAV_N - 1))
	closed[si.y * NAV_N + si.x] = 0
	closed[gi.y * NAV_N + gi.x] = 0
	# Dijkstra on 8 neighbours (small grid).
	var dist := {si: 0.0}
	var prev := {}
	var open := [si]
	while not open.is_empty():
		var bi := 0
		for k in open.size():
			if dist[open[k]] < dist[open[bi]]:
				bi = k
		var u: Vector2i = open[bi]
		open.remove_at(bi)
		if u == gi:
			break
		for dv in [Vector2i(1,0), Vector2i(-1,0), Vector2i(0,1), Vector2i(0,-1), Vector2i(1,1), Vector2i(1,-1), Vector2i(-1,1), Vector2i(-1,-1)]:
			var v: Vector2i = u + dv
			if v.x < 0 or v.y < 0 or v.x >= NAV_N or v.y >= NAV_N or closed[v.y * NAV_N + v.x] == 1:
				continue
			var nd: float = dist[u] + Vector2(dv).length()
			if nd < dist.get(v, INF):
				if not dist.has(v):
					open.append(v)
				dist[v] = nd
				prev[v] = u
	if not dist.has(gi):
		qa("nav", {"note": "no way round the dust", "sys": sid})
		return [to]
	var cells := [gi]
	while cells[0] != si:
		cells.push_front(prev[cells[0]])
	var pts := []
	var last_dir := Vector2i.ZERO
	for k in range(1, cells.size()):
		var dv: Vector2i = cells[k] - cells[k - 1]
		if dv != last_dir and k > 1:
			var c: Vector2i = cells[k - 1]
			pts.append(sy.offset + Vector3(-R + (c.x + 0.5) * cell, y, -R + (c.y + 0.5) * cell))
		last_dir = dv
	pts.append(to)
	var detour := 0.0
	var a := from
	for q in pts:
		detour += a.distance_to(q)
		a = q
	qa("nav", {"sys": sid, "waypoints": pts.size(), "straight_km": snappedf(from.distance_to(to) / 1000.0, 0.1), "route_km": snappedf(detour / 1000.0, 0.1)})
	return pts


## Next point to steer at on the way to p (round dust when needed).
func nav_to(p: Vector3) -> Vector3:
	var s = ship()
	if s == null:
		return p
	if "--qa-way" in OS.get_cmdline_user_args():   # only the game's own arrow, like a player
		return ClearWay.point if ClearWay.active else p
	var key_s := "%d:%d:%d" % [arena.galaxy.system_of(s.global_position), roundi(p.x / 500.0), roundi(p.z / 500.0)]
	if key_s != _plan_key:
		_plan_key = key_s
		_plan = plan_route(s.global_position, p)
	while _plan.size() > 1 and s.global_position.distance_to(_plan[0]) < maxf(2500.0, s.velocity.length() * 3.0):
		_plan.pop_front()
	return _plan[0] if not _plan.is_empty() else p


var _raw_dust := "--qa-raw-dust" in OS.get_cmdline_user_args()   # let the game's own cruise stop act


func dust_guard() -> bool:
	if _raw_dust:
		return false
	var s = ship()
	if s == null:
		return false
	var v: Vector3 = s.velocity
	var ahead: Vector3 = s.global_position + v * 4.0
	var risk: bool = _dust_at(s.global_position) or (v.length() > 30.0 and _dust_at(ahead))
	if risk != _dust_slow:
		_dust_slow = risk
		qa("dust_slow", {"on": risk, "speed": roundi(v.length())})
		if not risk:
			key(KEY_S, false)
			key(KEY_W, true)
	if not risk:
		return false
	if _cruising:
		_cruising = false
		key(KEY_SHIFT, false)
	var fast: bool = v.length() > 32.0
	key(KEY_W, not fast)
	key(KEY_S, fast)
	return true



func phase_travel(secs: float) -> void:
	var gx = arena.galaxy
	if gx == null:
		return
	# After crew/EVA we are on foot (ship() is null until we sit): sit first.
	if me().get("seat", "") != "helm" and not await go_sit("helm"):
		return
	if ship() == null:
		return
	var cant: String = ShipSystems.can_jump_size(ship())
	if cant != "":
		qa("travel", {"note": "ship cannot jump: " + cant})
		await wait(2.0)
		return
	if ctl().pilot_locked():
		await click(MOUSE_BUTTON_RIGHT)
	var t0 := now_s()
	var my_team: int = me().get("team", 0)
	var goal := goal_override
	var here0: int = gx.system_of(ship().global_position)
	_visited[here0] = true
	for t in (4 if goal < 0 else 0):
		if t != my_team and gx.has_method("home_system"):
			var h: int = gx.home_system(t)
			if h >= 0 and h != here0 and not _visited.has(h):
				goal = h
				break
	# Seen the enemy home already: tour systems we have not visited yet.
	if goal < 0 and goal_override < 0:
		for i in gx.system_count():
			if not _visited.has(i) and not gx.route(here0, i).is_empty():
				goal = i
				break
	if goal < 0 and goal_override < 0:
		_visited.clear()
		_visited[here0] = true
		for i in gx.system_count():
			if i != here0 and not gx.route(here0, i).is_empty():
				goal = i
				break
	var jumps := 0
	key(KEY_W, true)
	while now_s() - t0 < secs and alive_on_ship() and ship() != null:
		if _m_called() and not _m_homing:
			break
		if not travel_only and _last_pilot_locked and not _enemies_near(1500.0).is_empty():
			qa("contact", {"enemies": _enemies_near(1500.0).size(), "system": gx.system_of(ship().global_position)})
			break
		var here: int = gx.system_of(ship().global_position)
		var r: Array = gx.route(here, goal) if goal >= 0 else []
		if r.is_empty():
			qa("travel", {"note": "at goal or no route", "here": here, "goal": goal})
			break
		var jp: Vector3 = gx.jump_point(here, r[0])
		# Tangled space: follow the beacon for our next system (a throat or the gate).
		var at_gate := true
		if gx.has_method("tangle_beacons"):
			for b in gx.tangle_beacons(ship().global_position):
				if int(b[1]) == int(r[0]):
					jp = b[0]
					at_gate = bool(b[2])
					break
			var hol: int = gx.hollow_at(here, ship().global_position - gx.system(here).offset) if gx.system(here).has("tangle") else -1
			if hol != _last_hollow:
				if hol >= 0 or _last_hollow >= 0:
					qa("tangle_hollow", {"system": here, "hollow": hol, "to_gate": at_gate, "dist": roundi(ship().global_position.distance_to(jp))})
					stats["tangle_hops"] = stats.get("tangle_hops", 0) + 1
				_last_hollow = hol
		if _thrusters_empty(ship()):
			stats["thrust_stalls"] = stats.get("thrust_stalls", 0) + 1
			qa("thrust_stall", {"here": here, "dist": roundi(ship().global_position.distance_to(jp))})
			await shot("thrust_stall")
			key(KEY_W, false)
			if _cruising:
				_cruising = false
				key(KEY_SHIFT, false)
			await phase_crew(40.0)
			if not await go_sit("helm"):
				break
			key(KEY_W, true)
			continue
		var wp := nav_to(jp)
		var d := steer_to(wp)
		var d_jp: float = ship().global_position.distance_to(jp)
		if dust_guard():
			await get_tree().physics_frame
			await tick("travel_dust")
			continue
		# Hold Shift to cruise while far from the jump point (v0.15: Shift
		# cruises, Space only jumps).
		var want_cruise: bool = d_jp > maxf(900.0, ship().velocity.length() * 3.0) and absf(rad_to_deg((-ship().global_transform.basis.z).angle_to(wp - ship().global_position))) < (75.0 if _cruising else 30.0)
		if ship().jump_charge > 0.0 and not (at_gate and d_jp < gx.JUMP_RANGE):
			qa("unwanted_jump_charge", {"here": here, "to": r[0], "charge": snappedf(ship().jump_charge, 0.01)})
			await tap(KEY_SPACE)
		if want_cruise != _cruising:
			_cruising = want_cruise
			key(KEY_SHIFT, want_cruise)
		elif want_cruise and _m_far > 0.0 and not "--qa-hold-shift" in OS.get_cmdline_user_args() and ship().velocity.length() < 60.0 and now_s() - _again_t > 6.0:   # it only boosts: let go and press again
			_again_t = now_s()
			qa("shift_again", {"fight": ShipSystems.shift_fight(ship(), arena), "v": roundi(ship().velocity.length())})
			key(KEY_SHIFT, false)
			await wait(0.3)
			key(KEY_SHIFT, true)
		if now_s() - _last_travel_log > 10.0:
			_last_travel_log = now_s()
			qa("travel_leg", {"here": here, "to": r[0], "dist": roundi(d), "speed": roundi(ship().velocity.length()), "cruise": ship().get("cruise"), "thr_empty": _thrusters_empty(ship()),
				"vel_off_deg": roundi(rad_to_deg(ship().velocity.angle_to(jp - ship().global_position))) if ship().velocity.length() > 1.0 else -1,
				"nose_off_deg": roundi(rad_to_deg((-ship().global_transform.basis.z).angle_to(jp - ship().global_position))),
				"aim_off_deg": roundi(rad_to_deg(absf(wrapf(atan2(-(jp - ship().global_position).x, -(jp - ship().global_position).z) - ctl()._head_yaw, -PI, PI)))),
				"seat": me().get("seat", ""), "lock": ctl().pilot_locked(), "acro": ctl().acro, "note": ship().jump_note, "stick": [snappedf(ctl().stick.x, 0.01), snappedf(ctl().stick.y, 0.01)], "edge_block": ship().has_meta("edge_block"), "mouse": Input.mouse_mode})
		if at_gate and gx.jump_allowed(ship()) == "" and d_jp < gx.JUMP_RANGE:
			if _cruising:
				_cruising = false
				key(KEY_SHIFT, false)
				await wait(0.3)
			key(KEY_W, false)
			await tap(KEY_SPACE)
			var tj := now_s()
			while now_s() - tj < 90.0 and ship() != null and gx.system_of(ship().global_position) == here and alive_on_ship():
				await get_tree().physics_frame
				await tick("jump_charge")
			if ship() == null:
				return
			if gx.system_of(ship().global_position) != here:
				jumps += 1
				_last_pilot_locked = true
				_visited[gx.system_of(ship().global_position)] = true
				qa("jumped", {"from": here, "to": gx.system_of(ship().global_position), "charge_s": snappedf(now_s() - tj, 0.1)})
				await shot("arrived")
			else:
				qa("jump_stuck", {"here": here, "dist": roundi(ship().global_position.distance_to(jp)), "allowed": gx.jump_allowed(ship()),
					"charge": ship().jump_charge, "note": ship().jump_note, "speed": roundi(ship().velocity.length())})
				issue("Space at a jump point did not jump within 90 s (%s)" % gx.jump_allowed(ship()))
				break
			key(KEY_W, true)
		await get_tree().physics_frame
		await tick("travel")
	key(KEY_W, false)
	if _cruising:
		_cruising = false
		key(KEY_SHIFT, false)
	qa("phase", {"name": "travel", "secs": roundi(now_s() - t0), "jumps": jumps})


func _thrusters_empty(s: Node) -> bool:
	var any := false
	for i in s.types.size():
		if Defs.family(s.types[i]) == "thruster" and s.hp[i] > 0.0 and s.store_max[i] > 0.0:
			any = true
			if s.store[i] > 0.0:
				return false
	return any


var _cruising := false
var _last_travel_log := -99.0


func _enemies_near(r: float) -> Array:
	var out := []
	for e in _enemies():
		# Only ships the player can see (and lock): hidden ones are beyond sight.
		if ship() and e.visible and e.global_position.distance_to(ship().global_position) < r:
			out.append(e)
	return out

## Plugs the carried battery: hold G up to 4 s (the plug may be a hold).
func plug() -> void:
	var t0 := now_s()
	key(Keybinds.key("use"), true)
	while now_s() - t0 < 4.0 and me().get("carry", 0) > 0:
		await get_tree().physics_frame
		await tick("plug")
	key(Keybinds.key("use"), false)
	qa("plug", {"s": snappedf(now_s() - t0, 0.1), "ok": me().get("carry", 0) == 0})
	await wait(0.2)


## EVA: walk to one of our hatches, E to go out, drift a little, E to come back.
func phase_eva() -> void:
	var s := walk_ship()
	if s == null:
		return
	var hatch = null
	for k in s.doors:
		if Interior.is_hatch(k) and Interior.walkable(s, Vector3i(k.x, k.y, k.z)):
			hatch = k
			break
	if hatch == null:
		qa("eva", {"note": "no hatch on " + s.display_name()})
		return
	var ht := Vector3i(hatch.x, hatch.y, hatch.z)
	if not await walk_to(ht, 25.0, "to_hatch"):
		qa("eva_fail", {"why": "could not walk to hatch", "hatch": str(ht), "at": str(my_tile())})
		return
	var t0 := now_s()
	await shot("eva_hatch")
	await tap(Keybinds.key("use"))
	await wait(0.5)
	if not me().get("eva", false):
		var ap: Array = arena.avatar_pos.get(multiplayer.get_unique_id(), [])
		qa("eva_fail", {"why": "E on our hatch did not take me outside", "hatch": str(ht), "at": str(my_tile()),
			"hatch_here": str(Eva.hatch_here(s, ap[1])) if ap.size() > 1 else "no pos"})
		issue("E on our own hatch did not take me outside")
		return
	stats["eva_out"] = stats.get("eva_out", 0) + 1
	# Drift out and back like a careful newcomer.
	key(KEY_W, true)
	await wait(1.5)
	key(KEY_W, false)
	await shot("eva_outside")
	# Weak suit thrusters: brake and come back (S twice as long, then W again).
	key(KEY_S, true)
	await wait(3.0)
	key(KEY_S, false)
	key(KEY_W, true)
	await wait(1.5)
	key(KEY_W, false)
	await wait(0.5)
	var e0: Dictionary = arena.evas.get(multiplayer.get_unique_id(), {})
	qa("eva_back", {"dist_hatch": snappedf((e0.get("pos", Vector3.ZERO) - Eva.hatch_outside(s, hatch)).length(), 0.1) if is_instance_valid(s) else -1.0,
		"vel": snappedf((e0.get("vel", Vector3.ZERO) - (s.velocity if is_instance_valid(s) else Vector3.ZERO)).length(), 0.1)})
	var tin := now_s()
	while me().get("eva", false) and now_s() - tin < 15.0 and me().get("ship", 0) == 0:
		await tap(Keybinds.key("use"))
		await wait(1.0)
	if me().get("eva", false):
		var e: Dictionary = arena.evas.get(multiplayer.get_unique_id(), {})
		qa("eva_fail", {"why": "E near our hatch did not take me back in", "air": snappedf(float(e.get("air", -1.0)), 0.1),
			"dist_hatch": snappedf((e.get("pos", Vector3.ZERO) - Eva.hatch_outside(s, hatch)).length(), 0.1) if is_instance_valid(s) else -1.0})
		issue("could not get back in from outside within 15 s")
		# Keep trying while air lasts so the run goes on.
		while me().get("eva", false) and now_s() - tin < 80.0:
			await tap(Keybinds.key("use"))
			await wait(1.0)
	else:
		stats["eva_in"] = stats.get("eva_in", 0) + 1
	qa("phase", {"name": "eva", "secs": roundi(now_s() - t0), "back_in": not me().get("eva", false)})


func phase_gunner(secs: float) -> void:
	var s := walk_ship() if walk_ship() else ship()
	if s == null:
		return
	var gun_seat := ""
	for st in s.seats():
		if st != "helm" and not arena.seat_taken(s.ship_id, st):
			gun_seat = st
			break
	if gun_seat == "":
		qa("phase", {"name": "gunner", "skipped": "no free gunner seat"})
		return
	if not await go_sit(gun_seat):
		return
	var t0 := now_s()
	var volleys := 0
	while now_s() - t0 < secs and alive_on_ship():
		if target() == null and not _enemies().is_empty():
			await tap(KEY_T)
		if ship() and ship().seat_full_charge(gun_seat) >= 1.0:
			await click(MOUSE_BUTTON_LEFT)
			volleys += 1
		await get_tree().physics_frame
		await tick("gunner")
	qa("phase", {"name": "gunner", "seat": gun_seat, "secs": roundi(now_s() - t0), "volleys": volleys})


## Every AT A GLANCE sheet the way a player reaches it in a match: Esc, the
## sheet list, a real mouse click on each row, a still, Esc back to the list.
## --qa-core (vision R17): play a match to a Core capture attempt. Fly to
## the enemy home, attack its Outpost until the vault breaks and the Core
## drops loose, fly into the Core to take it aboard, then fly it home.
var goal_override := -1
var _core_last := ""


func _base_of(team: int) -> Node:
	for id in arena.ships:
		var b = arena.ships[id]
		if b.alive and b.team == team and MatchRules.is_base(b):
			return b
	return null


var _core_shot_t := -1.0   # game time of the first volley at the Outpost


func _hp_frac(s: Node) -> float:
	var a := 0.0
	var m := 0.0
	for i in s.hp.size():
		a += maxf(0.0, s.hp[i])
		m += s.max_hp[i]
	return snappedf(a / maxf(1.0, m), 0.001)


func phase_core(secs: float) -> void:
	var gx = arena.galaxy
	var mr = arena.get("match_rules")
	if gx == null or mr == null:
		return
	if me().get("seat", "") != "helm" and not await go_sit("helm"):
		return
	var my_team: int = me().get("team", 0)
	var et := -1
	for t in mr.cores:
		if int(t) != my_team and not mr.out.has(t):
			et = int(t)
			break
	if et < 0:
		qa("core", {"note": "no enemy core"})
		return
	var t0 := now_s()
	var fired := 0
	var last_log := -99.0
	travel_only = true
	while now_s() - t0 < secs and alive_on_ship() and ship() != null:
		if _m_called() and not _m_homing:
			break
		var c: Dictionary = mr.cores[et]
		var st := str(c.state)
		if st == "carried" and int(c.get("carrier", 0)) == ship().ship_id:
			st = "carried_by_me"
		if st != _core_last:
			_core_last = st
			# "dropped" = the vault broke, "carried_by_me" = the Core is taken
			# (vision R19: both timed from the first shot).
			qa("core_state", {"state": st, "carrier": arena.ships[c.carrier].display_name() if arena.ships.has(c.get("carrier", 0)) else "", "sys": c.get("sys", -1), "countdown": roundi(float(c.get("countdown", 0.0))),
				"since_first_shot": snappedf(now_s() - _core_shot_t, 0.1) if _core_shot_t >= 0.0 else -1.0})
			await shot("core_" + st)
			if st == "carried":
				await wait(2.0)
				await shot("core_carried_2s")
		var here: int = gx.system_of(ship().global_position)
		match st:
			"home", "captured":
				var b = arena.ships.get(c.base)
				if b == null:
					await wait(1.0)
					continue
				var bsys: int = gx.ship_system(b)
				if here != bsys:
					goal_override = bsys
					await phase_travel(minf(120.0, secs - (now_s() - t0)))
					goal_override = -1
					if not alive_on_ship() or ship() == null:
						return
					key(KEY_W, false)
					continue
				var d: float = ship().global_position.distance_to(b.global_position) - b.radius
				var aim: float = rad_to_deg((-ship().global_basis.z).angle_to(b.global_position - ship().global_position))
				if not ctl().pilot_locked() and aim < 8.0 and d < 900.0:
					await click(MOUSE_BUTTON_RIGHT)
					qa("core_lock", {"locked": ctl().pilot_locked(), "target": target().display_name() if target() else "", "d": roundi(d)})
				if d > 3000.0:
					if ctl().pilot_locked():
						await click(MOUSE_BUTTON_RIGHT)
					cruise_toward(b.global_position)
					if now_s() - last_log > 10.0:
						last_log = now_s()
						qa("core_approach", {"d": roundi(d), "speed": roundi(ship().velocity.length()), "cruise": _cruising})
					await get_tree().physics_frame
					await tick("core")
					continue
				cruise_off()
				if not ctl().pilot_locked():
					steer_to(b.global_position)
				key(KEY_W, d > 350.0)
				key(KEY_S, d < 150.0)
				if s_full() and aim < 12.0 and d < 700.0:
					await click(MOUSE_BUTTON_LEFT)
					fired += 1
					if _core_shot_t < 0.0:
						_core_shot_t = now_s()
						qa("core_first_shot", {"d": roundi(d)})
				if now_s() - last_log > 10.0:
					last_log = now_s()
					var v: int = mr.vault_index(b)
					qa("core_attack", {"d": roundi(d), "aim": roundi(aim), "fired": fired, "base_hp": _hp_frac(b),
						"vault_hp": snappedf(b.hp[v], 1.0) if v >= 0 else -1, "locked": ctl().pilot_locked(), "ship_hp": _hp_frac(ship())})
			"dropped":
				if ctl().pilot_locked():
					await click(MOUSE_BUTTON_RIGHT)
				var cs: int = int(c.get("sys", -1))
				if here != cs:
					goal_override = cs
					await phase_travel(minf(120.0, secs - (now_s() - t0)))
					goal_override = -1
					continue
				var d2: float = ship().global_position.distance_to(c.pos)
				if d2 > 3000.0:
					cruise_toward(c.pos)
					await get_tree().physics_frame
					await tick("core")
					continue
				cruise_off()
				d2 = steer_to(c.pos)
				key(KEY_W, d2 > 60.0)
				key(KEY_S, d2 < 40.0 and ship().velocity.length() > 20.0)
				if now_s() - last_log > 10.0:
					last_log = now_s()
					qa("core_chase", {"d": roundi(d2), "speed": roundi(ship().velocity.length())})
			"carried_by_me":
				key(KEY_S, false)
				var home: int = gx.home_system(my_team)
				if here != home:
					goal_override = home
					await phase_travel(minf(120.0, secs - (now_s() - t0)))
					goal_override = -1
					continue
				var ob = _base_of(my_team)
				if ob == null:
					break
				var d3 := cruise_toward(ob.global_position)
				if now_s() - last_log > 10.0:
					last_log = now_s()
					qa("core_home", {"d": roundi(d3 - ob.radius), "speed": roundi(ship().velocity.length())})
			_:
				await wait(1.0)
		await get_tree().physics_frame
		await tick("core")
	key(KEY_W, false)
	key(KEY_S, false)
	travel_only = false
	qa("phase", {"name": "core", "secs": roundi(now_s() - t0), "fired": fired, "state": _core_last})


## Far legs inside a system: steer by the route, cruise when lined up.
var _hold_to := Vector3.INF   # SHIFT stays down till this place, whatever I steer at


func cruise_toward(p: Vector3) -> float:
	var wp := nav_to(p)
	var d := steer_to(wp)
	if dust_guard():
		return d
	var want: bool = ship().global_position.distance_to(_hold_to if _hold_to != Vector3.INF else p) > maxf(320.0 if _m_far > 0.0 else 900.0, ship().velocity.length() * 3.0) \
		and absf(rad_to_deg((-ship().global_transform.basis.z).angle_to(wp - ship().global_position))) < (75.0 if _cruising else 30.0)
	if want != _cruising:
		_cruising = want
		key(KEY_SHIFT, want)
	key(KEY_S, false)
	key(KEY_W, true)
	return d


func cruise_off() -> void:
	if _cruising:
		_cruising = false
		key(KEY_SHIFT, false)


## Test-lab shortcut (the "rich" lab: bank and fast prints): print a real
## ship at the yard, then take its helm like the yard's "Join X as PILOT".
func core_ship(name: String) -> void:
	var eco = arena.economy
	if eco == null:
		return
	Net.settings.econ_bank = 1000000
	var my_team: int = me().get("team", 0)
	if "--qa-core-near" in OS.get_cmdline_user_args():
		# Straight to the Outpost fight: the ship appears 1 km out on the last
		# clear leg of the route from the gate (print and travel are timed in
		# other runs).
		var gx = arena.galaxy
		var eb = _base_of((my_team + 1) % 2)
		var es: int = eb.system
		var pts := plan_route(gx.jump_point(es, gx.system(es).links[0]), eb.global_position)
		var from: Vector3 = pts[pts.size() - 2] if pts.size() > 1 else gx.jump_point(es, gx.system(es).links[0])
		var out: Vector3 = (from - eb.global_position).normalized()
		var nid: int = arena.spawn_design(my_team, name, eb.global_position + out * (eb.radius + 1000.0), atan2(out.x, out.z), 0, DesignLib.get_design(name), es)
		await wait(1.0)
		stock_ship(arena.ships[nid])
		arena._put_in_seat(multiplayer.get_unique_id(), nid, "helm")
		arena._sync_crew.rpc(arena.crew)
		await wait(2.0)
		qa("core_ship", {"ship": name, "id": nid, "near": true, "sys": es, "me": me().get("seat", "")})
		await shot("core_ship")
		return
	var b = _base_of(my_team)
	# The design's whole bill, as a rich lab team would have it in its bays.
	var bill := {}
	for c in DesignLib.get_design(name).cells:
		EconDefs.add_to(bill, eco._part_cost_full(c[0]), 1)
	for m in bill:
		eco.team_store(my_team, m, float(bill[m]) * 1.1)
	qa("core_ship", {"bill": bill, "have": eco.team_refined(my_team)})
	eco.request_print(name)
	qa("core_ship", {"print": name})
	var t0 := now_s()
	var id := -1
	while now_s() - t0 < 400.0 and id < 0:
		await wait(1.0)
		if int(now_s() - t0) % 10 == 0:
			# Bays are small: top the bill up as the frame uses it.
			for m in bill:
				if float(eco.team_refined(my_team).get(m, 0.0)) < float(bill[m]) * 0.2:
					eco.team_store(my_team, m, float(bill[m]) * 0.5)
		if int(now_s() - t0) % 20 == 0:
			var js: Array = eco.prints.filter(func(j): return j.team == my_team)
			qa("core_ship_wait", {"prints": js.map(func(j): return [j.design, j.started, snappedf(j.left, 1.0), j.next]),
				"have": eco.team_refined(my_team), "next_cost": js[0].costs[js[0].next] if not js.is_empty() and js[0].next < js[0].costs.size() else {}})
		for k in arena.ships:
			var s = arena.ships[k]
			if s and s.alive and s.team == my_team and str(s.design.get("name", "")) == name:
				id = k
	if id < 0:
		qa("core_ship", {"note": "print never finished"})
		return
	await wait(3.0)
	var old_s = ship()
	if old_s != null and Array(OS.get_cmdline_user_args()).any(func(a): return str(a).begins_with("--lab-start=")):
		# Lab start: the printed ship joins the starter where the lab put it
		# (a rich team that brought its frigate along), so the run skips the home leg.
		var ns = arena.ships[id]
		ns.system = old_s.system
		ns.global_position = old_s.global_position + old_s.global_basis.x * 120.0
		ns.global_basis = old_s.global_basis
		ns.velocity = Vector3.ZERO
		qa("core_ship_moved", {"sys": ns.system})
	arena._put_in_seat(multiplayer.get_unique_id(), id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await wait(2.0)
	var bots := []
	for p in arena.crew:
		if arena.crew[p].get("ship", -1) == id:
			bots.append([p, arena.crew[p].get("seat", "")])
	qa("core_ship", {"ship": name, "id": id, "secs": roundi(now_s() - t0), "crew": bots, "me": me().get("seat", "")})
	await shot("core_ship")


func s_full() -> bool:
	return ship() != null and ship().seat_full_charge("helm") >= 1.0


func glance_all() -> void:
	await wait(3.0)
	tap(KEY_ESCAPE)
	await wait(1.0)
	var gm: Node = null
	for n in get_tree().root.find_children("GameMenu", "", true, false):
		gm = n
	if gm == null:
		issue("no GameMenu in the match")
		return
	await shot("esc_menu")
	gm._open_list()
	await wait(1.0)
	await shot("sheet_list")
	var rows: Array = []
	for b in gm._list.find_children("*", "Button", true, false):
		if b.name != "Back":
			rows.append(b)
	qa("glance_rows", {"n": rows.size(), "titles": rows.map(func(b): return b.text)})
	for b in rows:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var c: Vector2 = b.get_global_rect().get_center()
		Input.warp_mouse(c)
		var mv := InputEventMouseMotion.new()
		mv.position = c
		Input.parse_input_event(mv)
		Input.flush_buffered_events()
		await frames(2)
		await click_here(MOUSE_BUTTON_LEFT)
		Input.flush_buffered_events()
		await wait(1.5)
		var open := get_tree().get_nodes_in_group("glance_sheet").size()
		qa("glance_open", {"row": b.text, "open": open})
		await shot("sheet_" + str(b.text).to_lower().replace(" ", "_").left(24))
		tap(KEY_ESCAPE)
		await wait(1.0)
		if not gm._list.visible:
			gm._open_list()
			await wait(0.5)


# --- Scenes (--qa-scene=NAME): set the ship down where one thing happens, then play it ---

## A set-down ship never docked, so its hold would be empty: give it what its
## own base would load (Storage.dock_targets).
func stock_ship(s: Node) -> void:
	var st = Storage.current
	if st == null:
		return
	var want: Dictionary = st.dock_targets(s)
	for m in want:
		st.put(s, m, want[m])
	qa("stocked", {"ship": s.display_name(), "rounds": st.store(s.ship_id)})


## Seats me at the helm of a fresh ship at a spot (system-local).
func scene_ship(design: String, sys: int, local: Vector3, look: Vector3) -> Node:
	var gx = arena.galaxy
	var d := (look - local).normalized()
	var id: int = arena.spawn_design(me().get("team", 0), design, gx.to_world(sys, local), atan2(-d.x, -d.z), 0, DesignLib.get_design(design), sys)
	await wait(0.5)
	arena._put_in_seat(multiplayer.get_unique_id(), id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await wait(1.0)
	qa("scene_ship", {"ship": design, "sys": gx.system(sys).name, "type": gx.system(sys).type, "seat": me().get("seat", "")})
	return arena.ships.get(id)


## Through a wormhole (--wormholes=1 --wormhole-kind=permanent).
func scene_worm() -> void:
	var gx = arena.galaxy
	var w: Dictionary = gx.data.wormholes[0]
	var off := Vector3(1, 0, 0.3).normalized() * 900.0
	await scene_ship("Mosquito", w.a, w.pos_a + off, w.pos_a)
	key(KEY_W, true)
	var t0 := now_s()
	var out_t := -1.0
	var was := {}
	while now_s() - t0 < 150.0 and ship() != null and (out_t < 0.0 or now_s() - out_t < 12.0):
		var s = ship()
		var end: Vector3 = w.pos_b if out_t >= 0.0 else w.pos_a
		var d: float = (s.global_position - gx.to_world(s.system, end)).length()
		if out_t < 0.0:
			steer_to(gx.to_world(w.a, w.pos_a))
		var st := {"transit": s.has_meta("worm"), "sys": s.system}
		if st != was:
			was = st
			qa("worm", {"transit": st.transit, "sys": st.sys, "d": roundi(d), "speed": roundi(s.velocity.length()), "clip_s": snappedf(Engine.get_process_frames() / 30.0, 0.1)})
			await shot("worm_change")
			if not st.transit and now_s() - t0 > 2.0 and (s.system != w.a or d > 1.0e4):
				out_t = now_s()
		await get_tree().physics_frame
		await tick("worm")
	key(KEY_W, false)


## A standing belt between me and a gate: fly straight at the gate on cruise,
## then do what the CLEAR WAY arrow says.
func scene_belt() -> void:
	var gx = arena.galaxy
	var kind := "belt"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-belt="):
			kind = a.trim_prefix("--qa-belt=")
	for sy in gx.data.systems:
		if not kind in ClearWay.kinds_in(sy) or sy.links.is_empty():
			continue
		var R: float = GalaxyGen.radius_of(sy)
		var clk: float = gx.phenomena.clock()
		for to in sy.links:
			var gate: Vector3 = sy.jumps[to]
			for i in 48:
				# Inside the belt's inner edge, the belt between me and the gate.
				var dir := Vector3(cos(TAU * i / 48.0), 0, sin(TAU * i / 48.0))
				if dir.dot(gate.normalized()) < 0.75:
					continue
				var hit := -1.0
				for k in range(20, 100):
					if ClearWay.blocked(gx, kind, sy, int(sy.id), dir * R * k / 100.0, clk):
						hit = R * k / 100.0
						break
				if hit < 0.0 or hit > gate.length() * 0.9:
					continue
				var dusty := false
				for k in 30:
					dusty = dusty or ClearWay.blocked(gx, "dust", sy, int(sy.id), (dir * (hit - 5000.0)).lerp(gate, k / 60.0), clk)
				if dusty:
					continue
				var from: Vector3 = dir * (hit - 5000.0)
				await scene_ship("Ranger", sy.id, from, gate)
				qa("belt", {"kind": kind, "sys": sy.name, "belt_at_km": snappedf(hit / 1000.0, 0.1), "gate_km": snappedf(from.distance_to(gate) / 1000.0, 0.1)})
				await _fly_belt(kind, sy, gate)
				return
	qa("belt", {"note": "no %s in this galaxy" % kind})


func _fly_belt(kind: String, sy: Dictionary, gate: Vector3) -> void:
	var gx = arena.galaxy
	var t0 := now_s()
	var last := {}
	var last_log := -99.0
	var in_s := 0.0
	var arrow_t := -1.0
	var tick_t := now_s()
	key(KEY_W, true)
	while now_s() - t0 < qa_secs and ship() != null:
		var s = ship()
		var at: Vector3 = s.global_position - sy.offset
		var goal: Vector3 = ClearWay.point if ClearWay.active else sy.offset + gate
		var d := steer_to(goal)
		var ang: float = rad_to_deg((-s.global_basis.z).angle_to(goal - s.global_position))
		var want: bool = ang < (60.0 if _cruising else 25.0)
		if want != _cruising:
			_cruising = want
			key(KEY_SHIFT, want)
		var inside: bool = ClearWay.blocked(gx, kind, sy, int(sy.id), at, gx.phenomena.clock())
		if inside:
			in_s += now_s() - tick_t
		tick_t = now_s()
		var st := {"in": inside, "arrow": ClearWay.active, "plate": ClearWay.plate()}
		if st != last:
			last = st
			if ClearWay.active and arrow_t < 0.0:
				arrow_t = now_s() - t0
			qa("belt_change", {"in": inside, "plate": st.plate, "goal_kind": ClearWay.goal_kind, "speed": roundi(s.velocity.length()), "r_km": snappedf(at.length() / 1000.0, 0.1), "left_km": snappedf(at.distance_to(gate) / 1000.0, 0.1)})
			await shot("belt_change")
		if now_s() - last_log > 5.0:
			last_log = now_s()
			qa("belt_fly", {"speed": roundi(s.velocity.length()), "cruise": s.get("cruise"), "ang": roundi(ang), "to_point_km": snappedf(d / 1000.0, 0.1), "left_km": snappedf(at.distance_to(gate) / 1000.0, 0.1), "in": inside, "note": s.jump_note, "hp": snappedf(s.health_fraction(), 0.01)})
		if at.distance_to(gate) < 4000.0:
			break
		await get_tree().physics_frame
		await tick("belt")
	cruise_off()
	key(KEY_W, false)
	qa("belt_end", {"secs": roundi(now_s() - t0), "in_belt_s": roundi(in_s), "arrow_after_s": snappedf(arrow_t, 0.1), "left_km": snappedf((ship().global_position - sy.offset).distance_to(gate) / 1000.0, 0.1) if ship() else -1.0})
	await shot("belt_end")


## A microquasar's jet coming round: wait in its path, then leave by the mark
## (--qa-jet-ignore: stay and see what the death screen says).
func scene_jet() -> void:
	var gx = arena.galaxy
	for sy in gx.data.systems:
		if sy.type != "microquasar":
			continue
		var R: float = GalaxyGen.radius_of(sy)
		var best := Vector3.INF
		var best_e := INF
		var best_k := 0
		for ring in [0.35, 0.45, 0.55, 0.65]:
			for i in 6000:
				for h in [0.0]:
					var p := Vector3(cos(TAU * i / 6000.0), h, sin(TAU * i / 6000.0)) * R * float(ring)
					for k in 2:
						var j: Array = SweepWarn.jet_look(sy, k, p, gx.phenomena.clock(), 60.0)
						if absf(float(j[0])) < 40.0 and absf(float(j[1]) - 45.0) < best_e:
							best_e = absf(float(j[1]) - 45.0)
							best = p
							best_k = k
		if best == Vector3.INF:
			qa("jet", {"note": "no spot in the swept path"})
			return
		# --qa-jet-look: nose towards where the jet comes from.
		var look: Vector3 = best * 1.2
		if "--qa-jet-look" in OS.get_cmdline_user_args():
			look = PhenomenaArt.jet_dir_at(sy, gx.phenomena.clock() + 25.0, best.length() / R, best_k) * best.length()
		await scene_ship("Ranger", sy.id, best, look)
		var t0 := now_s()
		var last := {}
		var leave := not "--qa-jet-ignore" in OS.get_cmdline_user_args()
		while now_s() - t0 < 130.0:
			if ship() == null or not alive_on_ship():
				qa("jet_dead", {"t": roundi(now_s() - t0), "last_harm": str(me().get("last_harm", ""))})
				for i in 4:
					await shot("jet_dead")
					await wait(1.0)
				return
			var st := {"active": SweepWarn.active, "kind": SweepWarn.kind}
			if st != last:
				last = st
				qa("jet", {"active": st.active, "kind": st.kind, "eta": snappedf(SweepWarn.eta, 0.1) if SweepWarn.eta < 1e6 else -1.0, "t": roundi(now_s() - t0)})
				await shot("jet_change")
			if leave and SweepWarn.active:
				steer_to(SweepWarn.point)
				key(KEY_W, true)
				if not _cruising:
					_cruising = true
					key(KEY_SHIFT, true)
			elif _cruising:
				cruise_off()
				key(KEY_W, false)
			if not leave and "--qa-jet-look" in OS.get_cmdline_user_args():
				# A player who turns to look for it.
				var here_l: Vector3 = ship().global_position - gx.to_world(sy.id, Vector3.ZERO)
				var jp: Vector3 = PhenomenaArt.jet_dir_at(sy, gx.phenomena.clock(), here_l.length() / R, best_k) * here_l.length()
				steer_to(gx.to_world(sy.id, jp))
			await get_tree().physics_frame
			await tick("jet")
		qa("jet_end", {"alive": true, "hp": snappedf(ship().health_fraction(), 0.01)})
		return


## A fight inside a region cloud (--qa-in=shell): both ships start inside it.
func scene_fight() -> void:
	var gx = arena.galaxy
	for sy in gx.data.systems:
		for f in sy.features:
			if not f.get("shell", false):
				continue
			var p := Vector3.INF
			for i in 60:
				var q: Vector3 = f.pos + Vector3(cos(i * 2.4), 0, sin(i * 2.4)) * float(f.radius) * (i / 60.0) * 0.8
				if CloudShape.inside(f, q - f.pos) and CloudShape.inside(f, q + Vector3(320, 0, 0) - f.pos):
					p = q
					break
			if p == Vector3.INF:
				continue
			await scene_ship("Ranger", sy.id, p, p + Vector3(320, 0, 0))
			var eid: int = arena.spawn_design((int(me().get("team", 0)) + 1) % 2, "Ranger", gx.to_world(sy.id, p + Vector3(320, 0, 0)), PI * 0.5, 0, DesignLib.get_design("Ranger"), sy.id)
			qa("fight", {"in": f.kind, "type": sy.type, "enemy": eid})
			_last_pilot_locked = true
			var t0 := now_s()
			while now_s() - t0 < qa_secs and ship() != null and arena.ships.has(eid) and arena.ships[eid].alive:
				await phase_pilot(minf(60.0, qa_secs - (now_s() - t0)))
				await get_tree().physics_frame
			var e = arena.ships.get(eid)
			qa("fight_end", {"secs": roundi(now_s() - t0), "me_alive": ship() != null, "enemy_alive": e != null and e.alive,
				"dist": roundi(ship().global_position.distance_to(e.global_position)) if ship() and e else -1,
				"hp": _hp_frac(ship()) if ship() else 0.0, "ehp": _hp_frac(e) if e else 0.0})
			await shot("fight_end")
			return
	qa("fight", {"note": "no shell"})


## Enemy ships at growing distances in open space, straight ahead and lit.
func scene_range() -> void:
	var gx = arena.galaxy
	var sys: int = ship().system
	var at: Vector3 = ship().global_position - gx.system(sys).offset + Vector3(0, 900, 0)
	var ahead := at.normalized().cross(Vector3.UP).normalized()
	var side := ahead.cross(Vector3.UP)
	await scene_ship("Ranger", sys, at, at + ahead * 100.0)
	var k := 0
	for d in [150, 300, 600, 1000, 1500, 2500, 4000]:
		var a: float = (k - 3) * 0.13
		var p: Vector3 = at + (ahead * cos(a) + side * sin(a)) * float(d)
		var id: int = arena.spawn_design((int(me().get("team", 0)) + 1) % 2, ["Ranger", "Vanguard"][k % 2], gx.to_world(sys, p), atan2(-side.x, -side.z), 0, DesignLib.get_design(["Ranger", "Vanguard"][k % 2]), sys)
		arena.ships[id].set_meta("lab_crew", "empty")
		k += 1
	await wait(3.0)
	for i in 3:
		await shot("range")
		await wait(1.0)


## A bot-only frigate against the enemy Outpost while I sit at home.
func scene_botcore() -> void:
	var gx = arena.galaxy
	var mr = arena.match_rules
	var my_team: int = me().get("team", 0)
	var et := (my_team + 1) % 2
	var eb = _base_of(et)
	var es: int = eb.system
	var out: Vector3 = (gx.jump_point(es, gx.system(es).links[0]) - eb.global_position).normalized()
	# The raid orders of minute 12 on, with this ship alone as the raid fleet.
	Net.settings["bot_raid_minute"] = 0.0
	Net.settings["bot_raid_value"] = 1.0
	var far := 200.0 if "--qa-vault-low" in OS.get_cmdline_user_args() else 1000.0
	var id: int = arena.spawn_design(my_team, "Vanguard", eb.global_position + out * (eb.radius + far), atan2(out.x, out.z), 0, DesignLib.get_design("Vanguard"), es)
	await wait(1.0)
	stock_ship(arena.ships[id])
	var eb_ship = arena.ships[eb.ship_id]
	if "--qa-vault-low" in OS.get_cmdline_user_args():   # straight to the fetch
		eb_ship.hp[mr.vault_index(eb_ship)] = 1.0
	var t0 := now_s()
	var last := -99.0
	var st := ""
	while now_s() - t0 < qa_secs:
		var s = arena.ships.get(id)
		var b = arena.ships.get(eb.ship_id) if is_instance_valid(eb) else null
		var c: Dictionary = mr.cores[et]
		if "--qa-no-defenders" in OS.get_cmdline_user_args():
			for k in arena.ships.keys():
				var o = arena.ships[k]
				if k != id and o.team != my_team and o.system == es and not MatchRules.is_base(o):
					arena.ships.erase(k)
					o.queue_free()
		if str(c.state) != st or now_s() - last > 15.0:
			st = str(c.state)
			last = now_s()
			var v: int = mr.vault_index(b) if b else -1
			qa("botcore", {"core": st, "goal": str(mr._bot_state.get(id, {}).get("goal", "")), "carrier": arena.ships[c.carrier].display_name() if arena.ships.has(c.get("carrier", 0)) else "", "secs": roundi(now_s() - t0), "alive": s != null and s.alive, "hp": _hp_frac(s) if s else 0.0, "base": _hp_frac(b) if b else 0.0,
				"vault": roundi(b.hp[v]) if v >= 0 else -1, "d": roundi(s.global_position.distance_to(b.global_position)) if s and b else -1, "sys": s.system if s else -1})
		if s == null or not s.alive:
			break
		await wait(0.5)


## An Outpost shot to pieces with the Core still in its vault (vision, 23 Dec):
## the Core must float loose and be takeable, the match must go on, a team
## with a ship left is not out, and its crew respawns on that ship.
func wreck_base(b: Node) -> void:
	var v: int = arena.match_rules.vault_index(b)
	var all := 0.0
	for i in b.cells.size():
		if not b.ghost[i]:
			all += b.max_hp[i]
	qa("fall_vault", {"vault_hp": b.hp[v], "of_all": snappedf(b.max_hp[v] / all, 0.001), "falls_below": Outpost.WRECKED_BELOW})
	b.damage_module(v, b.hp[v] - b.max_hp[v] * 0.3, 0.0, arena)   # a whole vault alone keeps the Outpost standing
	for near in [3.0, 0.5]:   # the rooms round the vault last
		var n := 0
		for i in b.cells.size():
			if not is_instance_valid(b) or not b.alive:
				break
			if i == v or b.ghost[i] or b.hp[i] <= 0.0 or b.cell_gap(i, v) < near:
				continue
			b.damage_module(i, float(b.hp[i]) + 1.0, 0.0, arena)
			n += 1
			if n % 12 == 0:
				await get_tree().physics_frame
		var up: bool = is_instance_valid(b) and b.alive
		qa("fall_wreck", {"near": near, "hp": snappedf(b.health_fraction(), 0.001) if up else 0.0, "alive": up, "vault_hp": b.hp[v] if up else -1.0, "core": arena.match_rules.cores[b.team].state if up else ""})


func fall_note(kind: String, team: int, extra := {}) -> void:
	var mr = arena.match_rules
	var c: Dictionary = mr.cores[team]
	var car = arena.ships.get(c.get("carrier", 0))
	var on = arena.ships.get(int(me().get("ship", 0)))
	var walk = arena.ships.get(int(me().get("walk", 0)))
	var d := {"core": c.state, "carrier": car.display_name() if car else "", "d": roundi(ship().global_position.distance_to(c.pos)) if ship() else -1,
		"out": mr.out.keys(), "winner": mr.winner, "clock": snappedf(mr.clock, 0.1), "seat": me().get("seat", ""), "dead": snappedf(float(me().get("dead", 0.0)), 0.1),
		"on": on.display_name() if on else "", "walk": walk.display_name() if walk else ""}
	d.merge(extra)
	qa(kind, d)


## --qa-fall-own = the own Outpost, else the enemy's. The player sits in a
## Vanguard beside it.
func scene_fall() -> void:
	var mr = arena.match_rules
	var mt: int = me().get("team", 0)
	var team: int = mt if "--qa-fall-own" in OS.get_cmdline_user_args() else (mt + 1) % 2
	var b = _base_of(team)
	var es: int = b.system
	var off: Vector3 = arena.galaxy.system(es).offset
	var at: Vector3 = b.global_position + Vector3(0.3, 0, 1).normalized() * (b.radius + 250.0)
	await scene_ship("Vanguard", es, at - off, b.global_position - off)
	for k in arena.ships.keys():   # nobody else near: what the Core does by itself
		var o = arena.ships[k]
		if k != ship().ship_id and not MatchRules.is_base(o) and o.system == es:
			o.global_position += Vector3(0, 0, 60000.0)
	if "--qa-one-ship" in OS.get_cmdline_user_args():   # the team's last ship
		for k in arena.ships.keys():
			var o = arena.ships[k]
			if k != ship().ship_id and o.team == mt and not MatchRules.is_base(o):
				arena.ships.erase(k)
				o.queue_free()
	await wait(2.0)
	fall_note("fall_before", team, {"base": b.display_name(), "base_hp": snappedf(b.health_fraction(), 0.01)})
	await shot("fall_before")
	await wreck_base(b)
	fall_note("fall_gone", team, {"base_alive": is_instance_valid(b) and b.alive})
	await shot("fall_gone")
	for k in 5:
		await wait(1.0)
		fall_note("fall_after", team)
	await shot("fall_after")
	var t0 := now_s()
	key(KEY_W, true)   # fly to the Core and take it
	while now_s() - t0 < 90.0 and ship() != null and str(mr.cores[team].state) == "dropped":
		steer_to(mr.cores[team].pos)
		await get_tree().physics_frame
	key(KEY_W, false)
	fall_note("fall_taken", team, {"secs": roundi(now_s() - t0)})
	await wait(2.0)
	await shot("fall_taken")
	var mine: int = ship().ship_id if ship() else 0   # die aboard: where do you come back?
	arena._kill(multiplayer.get_unique_id(), "air")
	arena._sync_crew.rpc(arena.crew)
	await wait(1.0)
	fall_note("fall_dead", team)
	await shot("fall_dead")
	t0 = now_s()
	while now_s() - t0 < 60.0 and float(me().get("dead", 0.0)) > 0.0:
		await get_tree().physics_frame
	await wait(1.0)
	var back: int = int(me().get("ship", 0)) if int(me().get("ship", 0)) != 0 else int(me().get("walk", 0))
	fall_note("fall_back", team, {"secs": roundi(now_s() - t0), "same_ship": back == mine})
	await shot("fall_back")
	await wait(10.0)
	fall_note("fall_end", team)


## You fly a shielded ship against a Halberdier (--my-ship=Ranger
## --enemy-ship=Halberdier): stills of your own screen as its Halberd fills,
## at the cut and after it. --qa-turn: a person who watches for the charge and
## turns the best shield to it with A/D once it is this far (default 0.7).
func scene_aimed() -> void:
	var gun := -1
	var foe = null
	for id in arena.ships:
		var e = arena.ships[id]
		if e.team != me().get("team", 0) and e.types.has("halberd"):
			foe = e
			gun = e.types.find("halberd")
	if foe == null:
		qa("aimed", {"note": "no Halberd"})
		return
	var turn := "--qa-turn" in OS.get_cmdline_user_args()
	await click(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	var t0 := now_s()
	var was := 0.0
	var steps := [0.5, 0.8, 0.95, 1.0]
	var due := steps.duplicate()
	var cut_n := 0
	var full_t := -1.0
	var turning := false
	key(KEY_D, true)
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive and foe.hp[gun] > 0.0:
		var s = ship()
		if not ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		var c: float = foe.charges[gun] if gun < foe.charges.size() else 0.0
		var d: float = s.global_position.distance_to(foe.global_position)
		var arc: int = s.shield_arc_for(foe.global_position)
		var info := {"charge": snappedf(c, 0.01), "m": roundi(d), "arc": arc, "layers": snappedf(s.shield_arc_hp[arc] / Defs.SHIELD_LAYER, 0.01) if arc >= 0 else 0.0, "hp": snappedf(s.health_fraction(), 0.01), "ehp": snappedf(foe.health_fraction(), 0.01)}
		if not due.is_empty() and c >= due[0]:
			var at: float = due.pop_front()
			while not due.is_empty() and c >= due[0]:
				at = due.pop_front()
			if at >= 1.0:
				full_t = now_s()
			if cut_n < 4:
				qa("aim_charge", info)
				await shot("aim_%d_%02d" % [cut_n, roundi(at * 100.0)])
		if c < was - 0.3:   # it fired
			cut_n += 1
			info["held_full"] = snappedf(now_s() - full_t, 0.1) if full_t >= 0.0 else -1.0
			qa("aim_cut", info)
			if cut_n <= 4:
				await shot("aim_%d_cut" % (cut_n - 1))
				await wait(0.7)
				await shot("aim_%d_after" % (cut_n - 1))
			due = steps.duplicate()
			full_t = -1.0
			c = foe.charges[gun]
		was = c
		if turn:
			var want: bool = c >= 0.7 and arc < 0
			if want != turning:
				turning = want
				qa("aim_turn", {"on": want, "charge": snappedf(c, 0.01)})
				key(KEY_D, not want)
				key(KEY_A, want)
		if not "--qa-hold-fire" in OS.get_cmdline_user_args() and s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
			await click(MOUSE_BUTTON_LEFT)
		await get_tree().physics_frame
		await tick("aimed")
	key(KEY_D, false)
	key(KEY_A, false)
	qa("aimed_end", {"secs": roundi(now_s() - t0), "cuts": cut_n, "alive": ship() != null and alive_on_ship(), "foe_alive": is_instance_valid(foe) and foe.alive})
	await shot("aim_end")


## From rest, A held: how far round is the ship after 1..6 s (free flight)?
func scene_turn() -> void:
	await wait(1.0)
	var s = ship()
	var f0: Vector3 = -s.global_basis.z
	key(KEY_A, true)
	var t0 := now_s()
	var n := 1
	var sum := 0.0
	while n <= 8 and ship() != null:
		await get_tree().physics_frame
		var f: Vector3 = -s.global_basis.z
		sum += absf(rad_to_deg(f0.signed_angle_to(f, Vector3.UP)))
		f0 = f
		if now_s() - t0 >= n:
			qa("turned", {"ship": s.display_name(), "secs": n, "deg": roundi(sum)})
			n += 1
	key(KEY_A, false)


## A boarder aboard an enemy ship with charges (--qa-boat=Bomber) when its
## pilot holds K. The pilot is scripted input, 2 s of K like a hand; the
## boarder walks with the keys: sees the plate, takes --qa-react s (0.8),
## runs for the nearest tile out of the ring.
func scene_charges() -> void:
	var react := 0.8
	var boat := "Bomber"
	var gap := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-react="):
			react = float(a.trim_prefix("--qa-react="))
		elif a.begins_with("--qa-boat="):
			boat = a.trim_prefix("--qa-boat=")
		elif a.begins_with("--qa-from="):
			gap = int(a.trim_prefix("--qa-from="))
	var mine = ship()
	var id: int = arena.spawn_design((int(me().get("team", 0)) + 1) % 2, boat, mine.global_position + Vector3(0, 400, 0), 0.0, 0, DesignLib.get_design(boat), mine.system)
	await wait(1.0)
	var s = arena.ships[id]
	s.set_meta("test_helm", {"pilot": 1, "move": Vector3.ZERO, "volley": 0, "arming": 0.0, "detonate": 0})
	# Tiles by distance to the nearest charge: start on one inside the ring.
	var here = null
	var out = null
	var tiles: Array = Interior.tiles(s).keys().filter(func(t): return Interior.walkable(s, t))
	tiles.sort_custom(func(a, b): return ShipSystems.charge_near(s, Vector3(a) * s.CELL) < ShipSystems.charge_near(s, Vector3(b) * s.CELL))
	var ring: float = Defs.CHARGE_RADIUS * s.CELL
	here = tiles[mini(gap - 1, tiles.size() - 1)]
	arena._put_on_foot(multiplayer.get_unique_id(), id, Interior.tile_center(here))
	arena._sync_crew.rpc(arena.crew)
	await wait(1.5)
	var best := INF
	for t in tiles:
		if ShipSystems.charge_near(s, Vector3(t) * s.CELL) > ring:
			var p := path_to(s, my_tile(), t)
			if not p.is_empty() and p.size() < best:
				best = p.size()
				out = t
	qa("boarder", {"ship": s.display_name(), "at": str(my_tile()), "m_from_charge": snappedf(ShipSystems.charge_near(s, Vector3(my_tile()) * s.CELL), 0.1), "reach": ring, "steps_out": best - 1 if out != null else -1, "charges": s.count_alive("charge")})
	await shot("charge_before")
	var made := {}
	for t in tiles:   # 0.8 s to react, walk, 100 / SABOTAGE_RATE a locked door, then the defusing
		var best_t := INF
		for i in s.types.size():
			if s.types[i] == "charge":
				for k in reach_tiles(s, i):
					var p := path_to(s, t, k)
					if p.is_empty() and k != t:
						continue
					var sum: float = 0.8 + Defs.DEFUSE_TIME
					for q in maxi(p.size() - 1, 0):
						sum += s.CELL / Interior.walk_speed(s, Interior.tile_center(p[q]))
						if Interior.door_blocks(s, p[q], p[q + 1]):
							sum += Defs.DOOR_HP / Defs.SABOTAGE_RATE
					best_t = minf(best_t, sum)
		made[str(t)] = snappedf(best_t, 0.1)
	qa("defuse_reach", {"door_s": Defs.DOOR_HP / Defs.SABOTAGE_RATE, "secs": made, "in_time": made.values().filter(func(v): return v <= Defs.DETONATE_HOLD).size(), "of": made.size()})
	if "--qa-sabotage" in OS.get_cmdline_user_args():   # what the prompt offers: hold R at the charge
		var ts := now_s()
		key(KEY_R, true)
		while now_s() - ts < 30.0 and float(me().get("dead", 0.0)) <= 0.0 and s.count_alive("charge") > 2:
			await get_tree().physics_frame
			if int((now_s() - ts) * 10.0) == 20:
				await shot("sabotage")
		key(KEY_R, false)
		await wait(0.5)
		qa("sabotaged", {"secs": snappedf(now_s() - ts, 0.1), "charges": s.count_alive("charge") if is_instance_valid(s) and s.alive else -1, "ship_alive": is_instance_valid(s) and s.alive, "crew_hp": me().get("hp", -1.0), "dead": snappedf(float(me().get("dead", 0.0)), 0.1), "cause": me().get("cause", "")})
		await shot("sabotaged")
		return
	var t0 := now_s()
	var seen := -1.0
	var ran := false
	var n := 0
	while now_s() - t0 < Defs.DETONATE_HOLD + 0.05 and s.charges_off == 0:
		var h: float = minf(now_s() - t0, Defs.DETONATE_HOLD)
		s.set_meta("test_helm", {"pilot": 1, "move": Vector3.ZERO, "volley": 0, "arming": h, "detonate": 0})
		if seen < 0.0 and ctl().walk_hud.run_drawn.size.x > 0.0:
			seen = now_s() - t0
			await shot("charge_seen")
		if n < 3 and h > 0.6 * (n + 1):
			n += 1
			await shot("charge_%d" % n)
		if not ran and seen >= 0.0 and now_s() - t0 >= seen + react and out != null:
			ran = true
			if "--qa-defuse" in OS.get_cmdline_user_args():
				_go_defuse(s, t0)
			else:
				walk_to(out, 4.0, "run")
		await get_tree().physics_frame
	s.set_meta("test_helm", {"pilot": 1, "move": Vector3.ZERO, "volley": 0, "arming": 0.0, "detonate": int(s.charges_off == 0)})
	qa("charge_go", {"called_off": s.charges_off > 0, "secs": snappedf(now_s() - t0, 0.1), "seen_after": snappedf(seen, 0.01), "at": str(my_tile()), "m_from_charge": snappedf(ShipSystems.charge_near(s, Vector3(my_tile()) * s.CELL), 0.1), "crew_hp": me().get("hp", -1.0)})
	for k in 4:
		await wait(0.4)
		var up: bool = is_instance_valid(s) and s.alive
		qa("charge_done", {"ship_alive": up, "ship_hp": snappedf(s.health_fraction(), 0.01) if up else 0.0, "crew_hp": me().get("hp", -1.0), "dead": snappedf(float(me().get("dead", 0.0)), 0.1), "cause": me().get("cause", "")})
		if k in [0, 3]:
			await shot("charge_done")


## Boarder: to the charge with the shortest way, hold R at it.
func _go_defuse(s: Node, t0: float) -> void:
	var best := []
	for i in s.types.size():
		if s.types[i] != "charge" or s.hp[i] <= 0.0:
			continue
		for k in reach_tiles(s, i):
			var p := path_to(s, my_tile(), k)
			if (not p.is_empty() or k == my_tile()) and (best.is_empty() or p.size() < best[0]):
				best = [p.size(), k]
	if best.is_empty():
		qa("defuse", {"note": "no way to a charge"})
		return
	# As a player does it: up to the locked door, hold R until it gives, on.
	var way := path_to(s, my_tile(), best[1])
	var doors := []
	for q in maxi(way.size() - 1, 0):
		if not is_instance_valid(s) or not s.alive:
			return
		if Interior.door_blocks(s, way[q], way[q + 1]):
			var to: Vector3 = Interior.tile_center(way[q + 1]) - ctl()._walk_pos
			ctl()._walk_yaw = atan2(-to.x, -to.z)
			key(KEY_W, true)   # right up to it: R takes the nearest door, not the one you face
			var ta := now_s()
			while now_s() - ta < 1.0 and Interior.nearest_door(s, ctl()._walk_pos, 0.75).is_empty():
				await get_tree().physics_frame
			key(KEY_W, false)
			var td := now_s()
			qa("at_door", {"pos": str(ctl()._walk_pos.snapped(Vector3.ONE * 0.1)), "nearest": str(Interior.nearest_door(s, ctl()._walk_pos, 1.6)), "want": [str(way[q]), str(way[q + 1])]})
			key(KEY_R, true)
			while is_instance_valid(s) and s.alive and now_s() - td < 8.0 and Interior.door_blocks(s, way[q], way[q + 1]):
				await get_tree().physics_frame
				if doors.is_empty() and now_s() - td > 1.5:
					doors.append(0.0)
					await shot("door")
			key(KEY_R, false)
			doors.append(snappedf(now_s() - td, 0.1))
		await walk_to(way[q + 1], 3.0, "defuse")
	qa("defuse_doors", {"secs": doors})
	qa("defuse", {"steps": best[0], "there_after": snappedf(now_s() - t0, 0.1), "at_goal": my_tile() == best[1]})
	key(KEY_R, true)
	var tr := now_s()
	await wait(1.0)
	await shot("defusing")
	while now_s() - tr < 4.0 and is_instance_valid(s) and s.alive and s.charges_off == 0:
		await get_tree().physics_frame
	key(KEY_R, false)
	await shot("defused")


## Gunner of a beam array (--my-ship=Prism): beam on, look at the bar as the
## heat climbs, let it lock, read what the screen says, then walk to the
## array and hold R as told.
func scene_prism() -> void:
	var s = ship()
	var g: int = s.types.find("aperture")
	var seat: String = s.seat_of[g]
	var ok: bool = await go_sit(seat)
	qa("prism_seat", {"seat": me().get("seat", ""), "ok": ok, "gun": seat})
	if not ok:
		return
	await shot("prism_ready")
	var t0 := now_s()
	var due := [30.0, 60.0, 85.0]
	var on_t := -1.0
	while now_s() - t0 < qa_secs and alive_on_ship() and not ship().array_locked:
		s = ship()
		if target() == null and not _enemies().is_empty():
			await tap(KEY_T)
		if not s.array_on and target() != null and nose_error() < 180.0:
			await click(MOUSE_BUTTON_LEFT)
			await wait(0.5)
			if s.array_on and on_t < 0.0:
				on_t = now_s()
		if "--qa-blow" in OS.get_cmdline_user_args() and on_t > 0.0 and now_s() - on_t > 2.0:   # the script shoots the muzzle
			s._hurt(g, s.hp[g] + 1.0, arena)
			await wait(0.6)
			qa("array_blew", {"notice": ctl().notice_now()})
			await shot("array_blew")
			return
		while not due.is_empty() and s.array_heat >= due[0]:
			due.pop_front()
			qa("prism_heat", {"heat": roundi(s.array_heat), "left": snappedf(ShipSystems.array_secs(s, g), 0.1), "beam_secs": snappedf(now_s() - on_t, 0.1)})
			await shot("prism_heat")
		await get_tree().physics_frame
		await tick("prism")
	if ship() == null or not ship().array_locked:
		qa("prism_end", {"note": "never locked", "heat": ship().array_heat if ship() else -1.0, "beam_on": ship().array_on if ship() else false, "target": target() != null, "secs": roundi(now_s() - t0)})
		await shot("prism_end")
		return
	var tl := now_s()
	qa("prism_locked", {"beam_secs": snappedf(tl - on_t, 0.1), "heat": roundi(s.array_heat)})
	await wait(1.0)
	await shot("prism_locked")
	await tap(Keybinds.key("man"))
	await wait(0.8)
	await shot("prism_up")
	var w = walk_ship()
	if w == null:
		return
	var best = null
	var bn := INF
	for t in Interior.tiles(w).keys():
		if not Interior.walkable(w, t):
			continue
		for i in w.types.size():
			if w.types[i] in ["aperture", "emitter", "prism"] and w.hp[i] > 0.0 and Vector3(t).distance_to(Vector3(w.cells[i])) < 1.1:
				var p := path_to(w, my_tile(), t)
				if not p.is_empty() and p.size() < bn:
					bn = p.size()
					best = t
	if best == null:
		qa("prism_end", {"note": "no way to the array"})
		return
	await walk_to(best, 25.0, "to_array")
	await shot("prism_at_array")
	qa("prism_at", {"secs_after_lock": snappedf(now_s() - tl, 0.1), "heat": roundi(w.array_heat), "steps": bn})
	key(KEY_R, true)
	var th := now_s()
	await wait(0.5)
	await shot("prism_venting")
	while now_s() - th < 20.0 and w.array_locked:
		await get_tree().physics_frame
	key(KEY_R, false)
	qa("prism_end", {"vent_secs": snappedf(now_s() - th, 0.1), "secs_after_lock": snappedf(now_s() - tl, 0.1), "locked": w.array_locked, "heat": roundi(w.array_heat)})
	await shot("prism_cooled")


## Fight a bomb ship (--enemy-ship=Firestarter) from the helm. Logs every
## change of the air where you sit, your health and what the screen shows.
## --qa-fix: a person who gets up to mend when the seat's air runs low.
func scene_bombed() -> void:
	var fix := "--qa-fix" in OS.get_cmdline_user_args()
	var foe = null
	for id in arena.ships:
		if arena.ships[id].team != me().get("team", 0):
			foe = arena.ships[id]
	var t0 := now_s()
	var low := 100
	var min_hp := 100.0
	var holes := 0
	var first_hole := -1.0
	var no_air := -1.0
	var shots := 0
	var seen_bombs := {}
	var fire_only := "--qa-fire-only" in OS.get_cmdline_user_args()   # the breach launcher stays silent
	var obey := "--qa-obey" in OS.get_cmdline_user_args()   # leaves when the plate says you are dying
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-hp="):   # come to the fight hurt
			arena.crew[multiplayer.get_unique_id()].hp = a.trim_prefix("--qa-hp=").to_float()
	var burns := []   # fires on the seat's tile: [starts, ends, health at each]
	var most_fires := 0
	while now_s() - t0 < qa_secs and alive_on_ship() and is_instance_valid(foe) and foe.alive:
		var s = ship() if ship() != null else walk_ship()
		if s == null:
			break
		if fire_only:
			for i in foe.types.size():
				if foe.types[i] == "breachbomb":
					foe.cooldown[i] = 99.0
		most_fires = maxi(most_fires, s.fires.size())
		var hot: bool = s.fires.has(Interior.seat_tile(s, "helm"))
		if hot and (burns.is_empty() or burns[-1].size() == 4):
			burns.append([snappedf(now_s() - t0, 0.1), roundi(float(me().get("hp", 100.0)))])
			if burns.size() <= 3:
				await shot("fire")
		elif not hot and not burns.is_empty() and burns[-1].size() == 2:
			burns[-1].append_array([snappedf(now_s() - t0, 0.1), roundi(float(me().get("hp", 100.0)))])
		for pid in arena._projectiles:
			var pw: String = arena._projectiles[pid].weapon
			if pw in ["firebomb", "breachbomb", "probe", "probe2"] and not seen_bombs.has(pid):
				seen_bombs[pid] = pw
		var n: int = s.breaches.size()
		if n > holes:
			if first_hole < 0.0:
				first_hole = now_s() - t0
			holes = n
			if shots < 3:
				shots += 1
				await shot("hole")
		var air: int = _seat_air()
		if air < low - 15 or (air <= 5 and low > 5):
			low = air
			qa("bomb_air", {"secs": roundi(now_s() - t0), "air": air, "crew_hp": me().get("hp", -1.0), "holes": n, "seat": me().get("seat", ""), "ship_hp": snappedf(s.health_fraction(), 0.01)})
			await shot("air_%d" % air)
			if air <= 5 and no_air < 0.0:
				no_air = now_s() - t0
		min_hp = minf(min_hp, float(me().get("hp", 100.0)))
		if fix and hot:   # as the plate says: up, hold R until it is out, down again
			await wait(0.8)
			await tap(Keybinds.key("man"))
			await wait(0.3)
			key(Keybinds.key("fix"), true)
			var tf := now_s()
			while now_s() - tf < 12.0 and alive_on_ship() and s.fires.has(Interior.seat_tile(s, "helm")):
				await get_tree().physics_frame
				if burns.size() == 1 and int((now_s() - tf) * 10.0) == 15:
					await shot("putting_out")
			key(Keybinds.key("fix"), false)
			qa("fire_out", {"secs": snappedf(now_s() - tf, 0.1), "crew_hp": me().get("hp", -1.0)})
			await go_sit("helm")
		elif obey and me().get("seat", "") != "" and float(me().get("hp", 100.0)) < 26.0:
			await tap(Keybinds.key("man"))
			await wait(0.3)
			await _get_out(s)
			await go_sit("helm")
		elif fix and not s.fires.is_empty():   # "F: stand up and fix": to the nearest fire, out, back
			var up_at := now_s()
			var f_was: int = s.fires.size()
			var hp_was: float = float(me().get("hp", -1.0))
			await wait(0.8)
			await tap(Keybinds.key("man"))
			await wait(0.3)
			var left_alone := []
			while alive_on_ship() and is_instance_valid(s) and now_s() - up_at < 30.0:
				var todo: Array = s.fires.keys().filter(func(q): return not q in left_alone)
				if todo.is_empty():
					break
				# Hold R from where you stand if the row offers it, else walk nearer.
				var spot: Vector3i = todo[0]
				if spot != my_tile():
					var best = null
					for q in [spot, spot + Vector3i.RIGHT, spot + Vector3i.LEFT, spot + Vector3i.FORWARD, spot + Vector3i.BACK]:
						if Interior.walkable(s, q) and (q == my_tile() or not path_to(s, my_tile(), q).is_empty()):
							best = q
							break
					if best == null:
						left_alone.append(spot)
						continue
					if best != my_tile():
						await walk_to(best, 8.0, "to_fire")
				key(Keybinds.key("fix"), true)
				var tf2 := now_s()
				var snapped := false
				var burn_log := []
				var told := -1.0
				while now_s() - tf2 < 9.0 and alive_on_ship() and is_instance_valid(s) and s.fires.has(spot):
					await get_tree().physics_frame
					if told < 0.0 and ctl().walk_hud.dying_now():
						told = now_s()
						qa("told_dying", {"holding_s": snappedf(told - tf2, 0.1), "crew_hp": me().get("hp", -1.0), "plate": ctl().walk_hud.air_drawn[1], "rows": ctl().walk_hud.rows_drawn.map(func(x): return str(x[0]))})
						await shot("told")
					if obey and told >= 0.0 and now_s() - told > 0.7:
						break
					if burn_log.size() <= int((now_s() - tf2) * 2.0):
						burn_log.append([snappedf(float(s.fires.get(spot, 0.0)), 0.01), str(ctl()._crew_overlay_action().get("label", ""))])
					if not snapped and now_s() - tf2 > 1.0:
						snapped = true
						await shot("putting_out")
				key(Keybinds.key("fix"), false)
				qa("fire_hold", {"spot": str(spot), "from": str(my_tile()), "each_half_s": burn_log})
				if is_instance_valid(s) and s.fires.has(spot):
					left_alone.append(spot)
				if obey and told >= 0.0 and alive_on_ship():   # as the plate says: out, heal, then on
					await _get_out(s)
			qa("fire_trip", {"fires": [f_was, s.fires.size() if is_instance_valid(s) else -1], "not_reached": str(left_alone), "secs": snappedf(now_s() - up_at, 0.1), "crew_hp": [roundi(hp_was), roundi(float(me().get("hp", -1.0)))]})
			await go_sit("helm")
			qa("fire_back", {"secs": snappedf(now_s() - up_at, 0.1), "seat": me().get("seat", "")})
			if is_instance_valid(s) and not s.fires.is_empty():
				await wait(5.0)
		elif fix and (air < 40 or (me().get("seat", "") == "" and n > 0)):
			await phase_crew(12.0)
			await go_sit("helm")
		elif "--qa-still" in OS.get_cmdline_user_args():   # lock on, hold the range, shoot: no orbit
			if not ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
			if s.seat_full_charge("helm") >= 1.0 and not "--qa-hold-fire" in OS.get_cmdline_user_args():
				await click(MOUSE_BUTTON_LEFT)
			await get_tree().physics_frame
			await tick("bombed")
		else:
			await phase_pilot(1.5)
	var up: bool = alive_on_ship()
	qa("bomb_end", {"bombs": seen_bombs.values().count("breachbomb"), "firebombs": seen_bombs.values().count("firebomb"), "secs": roundi(now_s() - t0), "me_up": up, "dead": snappedf(float(me().get("dead", 0.0)), 0.1), "cause": me().get("cause", ""), "foe_up": is_instance_valid(foe) and foe.alive, "foe_hp": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0, "first_hole": roundi(first_hole), "no_air_at": roundi(no_air), "min_air": low, "min_crew_hp": roundi(min_hp), "burns_from_hp_to_hp": burns, "most_fires": most_fires, "my_guns_left": range(ship().types.size()).filter(func(i): return ship().types[i] == "laser" and ship().hp[i] > 0.0).size() if ship() != null else -1, "ship_hp": snappedf(ship().health_fraction(), 0.01) if ship() != null else -1.0})
	await shot("bomb_end")


## Out of the burning room, to the medbay if there is one, until fit again.
func _get_out(s: Node) -> void:
	var t0 := now_s()
	var to = null
	var steps := INF
	for q in Interior.tiles(s):
		if not Interior.walkable(s, q) or s.fires.has(q):
			continue
		var p := path_to(s, my_tile(), q)
		if p.is_empty() or p.any(func(x): return x != my_tile() and s.fires.has(x)):
			continue
		var bed: bool = Interior.tiles(s)[q].any(func(i): return str(s.types[i]).begins_with("medbay"))
		if p.size() + (0 if bed else 40) < steps:
			steps = p.size() + (0 if bed else 40)
			to = q
	var was: float = float(me().get("hp", -1.0))
	if to != null:
		await walk_to(to, 10.0, "out")
	var low: float = float(me().get("hp", -1.0))
	var there := now_s() - t0
	while alive_on_ship() and now_s() - t0 < 20.0 and float(me().get("hp", 0.0)) < 80.0:
		await get_tree().physics_frame
	qa("got_out", {"to": str(to), "bed": steps < 40, "walk_s": snappedf(there, 0.1), "secs": snappedf(now_s() - t0, 0.1), "crew_hp": [roundi(was), roundi(low), roundi(float(me().get("hp", -1.0)))], "alive": alive_on_ship()})


func _seat_air() -> int:
	var s = ship() if ship() != null else walk_ship()
	if s == null:
		return -1
	var t: Vector3i = Interior.seat_tile(s, str(me().get("seat", ""))) if str(me().get("seat", "")) != "" else my_tile()
	return roundi(float(s.air.get(t, 100.0)))


## Lost air alone, no enemy fire: a hole is opened BY HAND in the cockpit.
## You stay seated for --qa-sit=N s (default 30), then stand up and either
## seal it (--qa-fix) or do nothing until you die.
func scene_noair() -> void:
	var sit := 30.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-sit="):
			sit = a.trim_prefix("--qa-sit=").to_float()
	await go_sit("helm")
	var s = ship()
	var t: Vector3i = Interior.seat_tile(s, "helm")
	s.breaches = {t: 0.0}
	var t0 := now_s()
	var next := 0.0
	var log := []
	while now_s() - t0 < sit:
		if now_s() - t0 >= next:
			log.append([roundi(next), _seat_air(), roundi(float(me().get("hp", -1.0)))])
			if next == 10.0:
				await shot("seated_noair")
			next += 5.0
		await get_tree().physics_frame
	qa("noair_seated", {"secs_air_hp": log})
	await shot("seated_end")
	await tap(Keybinds.key("man"))
	var t1 := now_s()
	log = []
	next = 0.0
	var pics := 0
	var sealed := -1.0
	while now_s() - t1 < 45.0 and float(me().get("dead", 0.0)) <= 0.0:
		if now_s() - t1 >= next:
			log.append([roundi(next), roundi(float(s.air.get(t, 100.0))), roundi(float(me().get("hp", -1.0)))])
			next += 1.0
		if pics == 0 and now_s() - t1 > 2.0:
			pics = 1
			await shot("stood_2s")
		if pics == 1 and now_s() - t1 > 9.0:
			pics = 2
			await shot("stood_9s")
		if "--qa-fix" in OS.get_cmdline_user_args() and sealed < 0.0 and now_s() - t1 > 1.0:
			key(Keybinds.key("fix"), true)
			while s.breaches.has(t) and now_s() - t1 < 15.0:
				await get_tree().physics_frame
			key(Keybinds.key("fix"), false)
			sealed = now_s() - t1
		await get_tree().physics_frame
	qa("noair_stood", {"secs": snappedf(now_s() - t1, 0.1), "sealed_at": snappedf(sealed, 0.1), "dead": snappedf(float(me().get("dead", 0.0)), 0.1), "cause": me().get("cause", ""), "secs_air_hp": log})
	await wait(1.0)
	await shot("noair_end")


## A Hacker's probe on your ship, from the helm. You notice after --qa-react=S
## (default 2), stand up, follow the probe to its room, hold R, sit down again.
## --qa-ignore: stay seated. The enemy is kept whole. A probe that never lands by itself within 30 s is
## put on the reactor by the script ("by_script").
func scene_hacked() -> void:
	var react := 2.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-react="):
			react = a.trim_prefix("--qa-react=").to_float()
	await go_sit("helm")
	var s = ship()
	var foe = null
	for id in arena.ships:
		if arena.ships[id].team != me().get("team", 0):
			foe = arena.ships[id]
	arena.create_tween().set_loops().tween_callback(_prop.bind(foe)).set_delay(0.1)
	var t0 := now_s()
	var n := 0
	while now_s() - t0 < qa_secs and alive_on_ship() and is_instance_valid(s) and s.alive:
		var by_script := false
		var t1 := now_s()
		while s.alive and s.hacks.is_empty() and now_s() - t1 < 30.0 and now_s() - t0 < qa_secs:
			if not ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
			await get_tree().physics_frame
		if not s.alive or not is_instance_valid(foe) or not foe.alive:
			break
		if s.hacks.is_empty():
			by_script = true
			ShipSystems.hack(arena, s, s.types.find("reactor") if s.types.has("reactor") else 0, {"owner": foe.ship_id, "weapon": "probe", "team": foe.team, "seat": "helm"})
		n += 1
		var th := now_s()
		var k = s.hacks.keys()[0]
		var tile: Vector3i = s.hacks[k][0]
		await wait(0.3)
		await shot("probe_landed")
		await wait(react)
		await shot("probe_seated")
		if "--qa-ignore" in OS.get_cmdline_user_args():
			while s.alive and s.hacks.has(k) and now_s() - th < 40.0:
				await get_tree().physics_frame
			qa("probe_ignored", {"part": s.types[k], "secs": snappedf(now_s() - th, 0.1), "still_on": s.hacks.has(k), "off_secs": ShipSystems.off_secs(s, k)})
			await shot("probe_later")
			continue
		await tap(Keybinds.key("man"))
		await wait(0.6)
		await shot("probe_stood")
		var up := now_s() - th
		await walk_to(tile, 20.0, "to_probe")
		var there := now_s() - th
		await shot("probe_reached")
		key(Keybinds.key("fix"), true)
		var tr := now_s()
		var pic := false
		while s.alive and s.hacks.has(k) and now_s() - tr < 8.0:
			if not pic and now_s() - tr > 1.5:
				pic = true
				await shot("probe_tearing")
			await get_tree().physics_frame
		key(Keybinds.key("fix"), false)
		var gone: bool = is_instance_valid(s) and not s.hacks.has(k)
		await shot("probe_gone")
		qa("probe_fixed", {"n": n, "part": s.types[k], "tile": str(tile), "me": str(my_tile()), "by_script": by_script, "stood_at": snappedf(up, 0.1), "there_at": snappedf(there, 0.1), "off_at": snappedf(now_s() - th, 0.1), "gone": gone})
		await go_sit("helm")
		qa("probe_back", {"secs": snappedf(now_s() - th, 0.1), "ship_hp": snappedf(s.health_fraction(), 0.01)})
	qa("hacked_end", {"probes": n, "secs": roundi(now_s() - t0), "ship_alive": is_instance_valid(s) and s.alive, "foe_alive": is_instance_valid(foe) and foe.alive})
	await shot("hacked_end")


## Keeps a test enemy whole, so that its weapon can be judged from my side.
func _prop(foe) -> void:
	if is_instance_valid(foe) and foe.alive:
		for i in foe.hp.size():
			foe.max_hp[i] = 100000.0
			foe.hp[i] = 100000.0


## A Halberd winds up at you while you fly side-on, unlocked. After
## --qa-react=S (default 0.8) you do --qa-do=nothing|lock|boost|dive. The
## enemy is kept whole. Logs what the cut cost you.
func scene_wind() -> void:
	var react := 0.8
	var what := "nothing"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-react="):
			react = float(a.trim_prefix("--qa-react="))
		elif a.begins_with("--qa-do="):
			what = a.trim_prefix("--qa-do=")
	var foe = null
	for id in arena.ships:
		if arena.ships[id].types.has("halberd") and arena.ships[id].team != me().get("team", 0):
			foe = arena.ships[id]
	arena.create_tween().set_loops().tween_callback(_prop.bind(foe)).set_delay(0.1)
	var t0 := now_s()
	var n := 0
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null:
		var s = ship()
		# Side-on until the wind-up starts.
		while now_s() - t0 < qa_secs and ship() != null and (foe.wind.size() < 5 or int(foe.wind[4]) != s.ship_id):
			var e := _bearing(s, foe)
			key(KEY_A, e < 75.0)
			key(KEY_D, e > 105.0)
			await get_tree().physics_frame
		key(KEY_A, false)
		key(KEY_D, false)
		if ship() == null or now_s() - t0 >= qa_secs:
			break
		n += 1
		var tw := now_s()
		var hp0: float = s.health_fraction()
		var parts0: int = Array(s.hp).filter(func(h): return h > 0.0).size()
		var b0 := _bearing(s, foe)
		if n <= 2:
			await shot("wind_%d_start" % n)
		while now_s() - tw < react and not foe.wind.is_empty():
			await get_tree().physics_frame
		match what:
			"lock": await click(MOUSE_BUTTON_RIGHT)
			"boost": key(KEY_SHIFT, true)
			"dive": key(KEY_E, true)
		var pic := false
		var last := {}
		while not foe.wind.is_empty() and now_s() - tw < 6.0 and ship() != null:
			if n <= 2 and not pic and float(foe.wind[0]) < 0.8:
				pic = true
				await shot("wind_%d_late" % n)
			if foe.wind.size() > 5 and float(foe.wind[0]) < 0.35:   # which of the 15 rays of the cut would a shield stop now?
				var g: int = foe.wind[5]
				var mid: Vector3 = (foe.wind[2] + foe.wind[3]) * 0.5
				var pl: Dictionary = ShipSystems.halberd_plan(foe, g, (mid - foe.wind[1]).normalized(), arena)
				var hull: Array = pl.steps.filter(func(e): return e.part >= 0)
				last = {"left": foe.wind[0], "on_hull": hull.size(), "on_shield": hull.filter(func(e): return e.layers > 0).size(), "stopped": hull.filter(func(e): return e.layers >= 2).size(), "bearing": roundi(_bearing(s, foe)), "word": ShipSystems.halberd_word(pl.layers)}
			await get_tree().physics_frame
		if ship() == null:
			break
		var arc: int = s.shield_arc_for(foe.global_position)
		var info := {"n": n, "do": what, "secs": snappedf(now_s() - tw, 0.1), "m": roundi(s.global_position.distance_to(foe.global_position)), "bearing_before": roundi(b0), "bearing_cut": roundi(_bearing(s, foe)), "arc": arc, "layers": snappedf(s.shield_arc_hp[arc] / Defs.SHIELD_LAYER, 0.01) if arc >= 0 else 0.0, "ch": snappedf(foe.charges[foe.types.find("halberd")], 0.01)}
		info["last"] = last
		await wait(0.6)
		if ship() == null:
			break
		info["hull_lost_pct"] = snappedf(100.0 * (hp0 - s.health_fraction()), 0.1)
		info["parts_lost"] = parts0 - Array(s.hp).filter(func(h): return h > 0.0).size()
		qa("wind_cut", info)
		if n <= 2:
			await shot("wind_%d_after" % n)
		key(KEY_SHIFT, false)
		key(KEY_E, false)
		if ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
	qa("wind_end", {"cuts": n, "secs": roundi(now_s() - t0), "alive": ship() != null})
	await shot("wind_end")


## Degrees between a ship's nose and another ship.
func _bearing(s: Node, o: Node) -> float:
	return rad_to_deg((-s.global_basis.z).angle_to(o.global_position - s.global_position))


func scene_hazard() -> void:
	var kind := "air"
	var at := "helm"
	var what := "sit"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-kind="):
			kind = a.trim_prefix("--qa-kind=")
		elif a.begins_with("--qa-at="):
			at = a.trim_prefix("--qa-at=")
		elif a.begins_with("--qa-do="):
			what = a.trim_prefix("--qa-do=")
	var mine := "helm"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-me="):   # you sit here, a bot at the helm
			mine = a.trim_prefix("--qa-me=")
	await go_sit(mine)
	await wait(1.0)
	var s = ship()
	var out_was := {}
	var n_out := 0
	var t: Vector3i = Interior.seat_tile(s, at)
	if kind == "air":
		s.breaches = {t: 0.0}
	else:
		s.fires = {t: 1.0}
	var t0 := now_s()
	var next := 0.0
	var log := []
	var pics := [2.0, 10.5, 16.0, 36.0]
	var up := false
	var fixed := -1.0
	var back := -1.0
	while now_s() - t0 < qa_secs and is_instance_valid(s) and s.alive:
		var el := now_s() - t0
		var over: bool = (s.breaches if kind == "air" else s.fires).is_empty()
		if over and fixed < 0.0:
			fixed = el
			await shot("fixed")
		if el >= next:
			next += 1.0
			log.append([roundi(el), roundi(float(s.air.get(t, 100.0))), snappedf(float(s.fires.get(t, 0.0)), 0.1), roundi(float(me().get("hp", -1.0))), str(me().get("seat", ""))])
		if not pics.is_empty() and el >= pics[0]:
			await shot("at_%d" % roundi(pics.pop_front()))
		if float(me().get("dead", 0.0)) > 0.0:
			break
		var out := {}
		for seat in s.bot_out:
			out[seat] = s.bot_out[seat].job
		if out != out_was:
			out_was = out
			qa("bots_up", {"secs": snappedf(el, 0.1), "who": out, "air": roundi(float(s.air.get(t, 100.0)))})
			if n_out < 4:
				n_out += 1
				await shot("bots_up")
		if what == "fix" and at == "helm" and not up and el > 2.0:
			up = true
			await tap(Keybinds.key("man"))
			await wait(0.3)
			key(Keybinds.key("fix"), true)
		if up and over and back < 0.0:
			key(Keybinds.key("fix"), false)
			await go_sit("helm")
			back = now_s() - t0
		await get_tree().physics_frame
	key(Keybinds.key("fix"), false)
	qa("hazard_end", {"hazard": kind, "at": at, "do": what, "secs": snappedf(now_s() - t0, 0.1), "fixed_at": snappedf(fixed, 0.1), "back_in_seat": snappedf(back, 0.1), "dead": float(me().get("dead", 0.0)) > 0.0, "cause": me().get("cause", ""), "hp": roundi(float(me().get("hp", -1.0))), "fires": s.fires.size(), "holes": s.breaches.size(), "secs_air_fire_hp_seat": log})
	await wait(0.6)
	await shot("hazard_end")



## Boarder in rooms with two or more shut doors in reach: stands nearer to the
## wrong one, looks at the wanted one, reads the row, holds R. Which one gives?
func scene_facedoor() -> void:
	var boat := "Bomber"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-boat="):
			boat = a.trim_prefix("--qa-boat=")
	var id: int = arena.spawn_design((int(me().get("team", 0)) + 1) % 2, boat, ship().global_position + Vector3(0, 400, 0), 0.0, 0, DesignLib.get_design(boat), ship().system)
	await wait(1.0)
	var s = arena.ships[id]
	s.set_meta("test_helm", {"pilot": 1, "move": Vector3.ZERO, "volley": 0, "arming": 0.0, "detonate": 0})
	var was: Dictionary = s.doors.duplicate()
	var cases := []
	for tile in Interior.tiles(s).keys():
		if not Interior.walkable(s, tile):
			continue
		var c: Vector3 = Interior.tile_center(tile)
		var shut: Array = Interior.door_edges(s).filter(func(k): return k.y == tile.y and s.doors.get(k, 0) == Interior.DOOR_CLOSED and Vector2(Interior.door_mid(k).x - c.x, Interior.door_mid(k).z - c.z).length() < 1.2)
		for want in shut:
			for near in shut:
				if near != want:
					cases.append([tile, want, near])
	var twins := 0   # both doors go to rooms of the same name: the words alone cannot tell them apart
	for e in cases:
		twins += int(Interior.door_name(s, e[1], Interior.tile_center(e[0])) == Interior.door_name(s, e[2], Interior.tile_center(e[0])))
	qa("facedoor_twins", {"boat": boat, "same_name": twins, "of": cases.size()})
	if "--qa-count" in OS.get_cmdline_user_args():
		return
	cases.shuffle()
	var right := 0
	var said_right := 0
	var n := 0
	for e in cases:
		if n >= 10 or not alive_on_ship():
			break
		n += 1
		s.doors = was.duplicate()
		s.door_work = {}
		var c: Vector3 = Interior.tile_center(e[0])
		var to_near: Vector3 = Interior.door_mid(e[2]) - c
		var at: Vector3 = c + Vector3(to_near.x, 0, to_near.z) * 0.3
		arena._put_on_foot(multiplayer.get_unique_id(), id, at)
		arena._sync_crew.rpc(arena.crew)
		await wait(0.5)
		var look: Vector3 = Interior.door_mid(e[1]) - ctl()._walk_pos
		ctl()._walk_yaw = atan2(-look.x, -look.z)
		await wait(0.7)
		var row := ""
		for r in ctl().walk_hud.rows_drawn:
			if "BREAK" in str(r[0]) or "DEFUSE" in str(r[0]) or "SABOTAGE" in str(r[0]).to_upper():
				row = str(r[0])
		var name: String = Interior.door_name(s, e[1], ctl()._walk_pos, s.door_locked(e[1]))
		if n <= 3:
			await shot("face")
		var t0 := now_s()
		key(KEY_R, true)
		var broke = null
		while broke == null and now_s() - t0 < 8.0:
			await get_tree().physics_frame
			for k in was:
				if was[k] == Interior.DOOR_CLOSED and s.doors.get(k, 0) == Interior.DOOR_BROKEN:
					broke = k
		var over: String = str(ctl()._crew_overlay_action().get("label", ""))
		key(KEY_R, false)
		right += int(broke == e[1])
		said_right += int(name in row)
		qa("facedoor", {"tile": str(e[0]), "want": str(e[1]), "near": str(e[2]), "nearest_was": str(Interior.nearest_door(s, ctl()._walk_pos, 1.6)), "broke": str(broke), "ok": broke == e[1], "row": row, "should_name": name, "bar": over, "secs": snappedf(now_s() - t0, 0.1), "charge_in_reach": s.types.has("charge") and range(s.types.size()).any(func(i): return s.types[i] == "charge" and Interior.in_reach(s, ctl()._walk_pos, i))})
		await wait(0.3)
	qa("facedoor_end", {"cases": n, "of": cases.size(), "right_door": right, "row_names_it": said_right})


## Boarder against watch drones: spawned in an edge room of --qa-boat (Citadel),
## you make for its cockpit and take it. --qa-do=fight (stop, aim, click) | run
## (never shoot). --qa-only=watch|seat: only those drones are alive.
func _qa_opt(what: String, or_else: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-%s=" % what):
			return a.trim_prefix("--qa-%s=" % what)
	return or_else


## [bay, or -1 for a drone at a seat, world point, seat] of every live drone I could shoot now.
func _drones_in_sight(s: Node) -> Array:
	var out := []
	var here: Vector3 = ctl()._walk_pos
	for i in s.house_drones:
		if not OutDrones.is_out(s.house_drones[i].kind):
			var at: Vector3 = s.house_drones[i].at
			if at.distance_to(here) < Defs.PISTOL_RANGE and Interior.line_of_sight(s, here, at):
				out.append([i, s.interior.global_transform * at, ""])
	for m in s.interior._machines:
		if m != null and m.get("drone_live", false) and m.get("drone") != null and m.get("drone").visible:
			var at2: Vector3 = Interior.tile_center(Interior.seat_tile(s, str(m.get("seat", ""))))
			if at2.y == Interior.tile_center(my_tile()).y and at2.distance_to(here) < Defs.PISTOL_RANGE and Interior.line_of_sight(s, here, at2):
				out.append([-1, m.get("drone").global_position + Vector3(0, 0.8, 0), str(m.get("seat", ""))])
	out.sort_custom(func(a, b): return a[1].distance_to(s.interior.global_transform * here) < b[1].distance_to(s.interior.global_transform * here))
	return out


func scene_watchdrone() -> void:
	var boat := _qa_opt("boat", "Citadel")
	var how := _qa_opt("do", "fight")
	var only := _qa_opt("only", "")
	var id: int = arena.spawn_design((int(me().get("team", 0)) + 1) % 2, boat, ship().global_position + Vector3(0, 3000, 0), 0.0, 0, DesignLib.get_design(boat), ship().system)
	await wait(1.0)
	var s = arena.ships[id]
	if only == "watch":
		for q in s.seats():
			arena.drone_down(s, q, 1)
	elif only == "seat":
		for i in s.types.size():
			if s.types[i] == "drones_watch":
				s.hp[i] = 0.0
	var goal: Vector3i = Interior.seat_tile(s, "helm")
	# In at an edge: the walkable tiles by the length of the way to the cockpit.
	var ts: Array = Interior.tiles(s).keys().filter(func(q): return Interior.walkable(s, q) and q.y == goal.y and not path_to(s, q, goal).is_empty())
	ts.sort_custom(func(a, b): return path_to(s, a, goal).size() > path_to(s, b, goal).size())
	var here: Vector3i = ts[mini(int(_qa_opt("from", "0")), ts.size() - 1)]
	arena._put_on_foot(multiplayer.get_unique_id(), id, Interior.tile_center(here))
	arena._sync_crew.rpc(arena.crew)
	await wait(0.6)
	var t0 := now_s()
	qa("aboard", {"ship": s.display_name(), "at": str(here), "goal": str(goal), "steps": path_to(s, here, goal).size() - 1, "watch_bays": Array(s.types).count("drones_watch"), "bays_run": range(s.types.size()).filter(func(i): return s.types[i] == "drones_watch" and BayDrones.running(s, i)).size()})
	await shot("aboard")
	var hp := 100.0
	var hits := []        # [secs, health]
	var out_was := {}
	var spawned := 0
	var killed := 0
	var clicks := 0
	var next_click := 0.0
	var seen_at := -1.0
	var first_seen := -1.0
	var pics := 0
	var door_since := -1.0
	var team: int = s.team
	var at_goal := -1.0
	var log_at := 0.0
	while now_s() - t0 < qa_secs and is_instance_valid(s) and s.alive and s.team == team and float(me().get("dead", 0.0)) <= 0.0:
		await get_tree().physics_frame
		if walk_ship() != s:
			break
		var el := now_s() - t0
		for i in s.house_drones:
			if not out_was.has(i):
				spawned += 1
				qa("drone_out", {"secs": snappedf(el, 0.1), "bay": i, "left": BayDrones.bodies(s, i), "m_from_me": snappedf(s.house_drones[i].at.distance_to(ctl()._walk_pos), 0.1)})
		for i in out_was:
			if not s.house_drones.has(i):
				killed += 1
				qa("drone_gone", {"secs": snappedf(el, 0.1), "bay": i, "clicks": clicks, "crew_hp": roundi(float(me().get("hp", -1.0)))})
		out_was = s.house_drones.duplicate()
		var h: float = float(me().get("hp", 100.0))
		if h < hp - 0.5:
			hits.append([snappedf(el, 0.1), roundi(h)])
			if hits.size() in [1, 4]:
				await shot("hit_%d" % hits.size())
		hp = h
		var foes := _drones_in_sight(s) if how == "fight" else []
		if not foes.is_empty():
			key(KEY_W, false)
			key(KEY_R, false)
			key(Keybinds.key("man"), false)
			door_since = -1.0
			if seen_at < 0.0:
				seen_at = now_s()
				if first_seen < 0.0:
					first_seen = el
				if pics < 3:
					pics += 1
					await shot("seen")
			var cam: Camera3D = ctl()._camera
			var to: Vector3 = s.interior.global_basis.orthonormalized().inverse() * (foes[0][1] - cam.global_position)
			var now_f: Vector3 = s.interior.global_basis.orthonormalized().inverse() * -cam.global_basis.z
			ctl()._walk_yaw += clampf(angle_difference(atan2(-now_f.x, -now_f.z), atan2(-to.x, -to.z)), -0.5, 0.5)
			ctl()._look_pitch = clampf(ctl()._look_pitch + clampf(asin(to.normalized().y) - asin(now_f.normalized().y), -0.3, 0.3), -1.2, 1.0)
			if now_s() - seen_at > 0.6 and now_s() >= next_click:   # a hand clicks about 3 times a second
				next_click = now_s() + 0.36
				clicks += 1
				await click_here(MOUSE_BUTTON_LEFT)
			continue
		seen_at = -1.0
		var at := my_tile()
		if at == goal:
			key(KEY_W, false)
			key(KEY_R, false)
			if at_goal < 0.0:
				at_goal = el
				await shot("cockpit")
				await tap(Keybinds.key("man"))
			if el > log_at:
				log_at = el + 3.0
				qa("taking", {"secs": snappedf(el, 0.1), "block": str(arena.capture_block(s, int(me().get("team", -1)))), "drones": s.house_drones.size()})
				await tap(Keybinds.key("man"))
			continue
		var way := path_to(s, at, goal)
		if way.size() < 2:
			await wait(0.3)
			continue
		var nx: Vector3 = Interior.tile_center(way[1]) - ctl()._walk_pos
		ctl()._walk_yaw = atan2(-nx.x, -nx.z)
		if Interior.door_blocks(s, at, way[1]):   # up to it, then hold R
			if door_since < 0.0:
				door_since = now_s()
			key(KEY_W, now_s() - door_since < 0.4)
			key(KEY_R, now_s() - door_since > 0.5)
		else:
			door_since = -1.0
			key(KEY_R, false)
			key(KEY_W, true)
	for k in [KEY_W, KEY_R, Keybinds.key("man")]:
		key(k, false)
	qa("watch_end", {"do": how, "only": only, "secs": snappedf(now_s() - t0, 0.1), "taken": is_instance_valid(s) and s.team != team, "dead": float(me().get("dead", 0.0)) > 0.0, "cause": me().get("cause", ""), "hp": roundi(float(me().get("hp", -1.0))), "first_seen": snappedf(first_seen, 0.1), "at_cockpit": snappedf(at_goal, 0.1), "drones_out": spawned, "drones_shot": killed, "clicks": clicks, "hits": hits, "seats_down": Array(s.drones_down).size() if is_instance_valid(s) else -1, "bodies_left": range(s.types.size()).filter(func(i): return s.types[i] == "drones_watch").map(func(i): return BayDrones.bodies(s, i)) if is_instance_valid(s) else []})
	await shot("watch_end")


## An enemy bot boards my ship (--my-ship=Ranger --enemy-ship=Wasp --bots=1
## --scenario=1 --board-soon), I sit at the helm, locked on. --qa-do=fight (react
## --qa-react=S after the ALARM: get up, shoot it, sit down again) | ignore.
## --qa-alone: nobody at my other seats. The enemy ship is mended, so it comes again.
func scene_boarded() -> void:
	var how := _qa_opt("do", "fight")
	var react := float(_qa_opt("react", "1.0"))
	var alone := "--qa-alone" in OS.get_cmdline_user_args()
	var t0 := now_s()
	var foe = _foe_ship()
	var home = ship()
	var team: int = home.team
	var visit := {}
	var visits := []
	var up := false
	var seen_at := -1.0
	var next_click := 0.0
	var clicks := 0
	var pics := {}
	var door_since := -1.0
	var pod := false
	if "--qa-second" in OS.get_cmdline_user_args():   # a team's only new ship is left alone: a second one far off
		arena.spawn_design(team, "Mosquito", home.global_position + Vector3(0, 2600, 0), 0.0, 0, DesignLib.get_design("Mosquito"), home.system)
	while now_s() - t0 < qa_secs and is_instance_valid(home) and home.alive and home.team == team and float(me().get("dead", 0.0)) <= 0.0:
		var s = home
		if alone:
			var none: PackedStringArray = []
			for q in s.seats():
				if q != "helm":
					none.append(q)
			s.drones_down = none
		if is_instance_valid(foe) and foe.alive:
			for i in foe.types.size():
				if foe.hp[i] < foe.max_hp[i]:
					foe.set_module_hp(i, foe.max_hp[i])
		if "--qa-whole" in OS.get_cmdline_user_args():   # the duel must not be over before anybody boards: whole until it lands, then the cockpit only
			for i in s.types.size():
				if Defs.family(s.types[i]) == "thruster":   # slowed: only then anybody comes
					if s.hp[i] > 0.0 and "--qa-slow" in OS.get_cmdline_user_args() and range(s.types.size()).filter(func(j): return Defs.family(s.types[j]) == "thruster" and s.hp[j] > 0.0).size() > 1:
						s.set_module_hp(i, 0.0)
					continue
				if (visit.is_empty() or s.types[i] in ["helm", "cockpit", "bridge"]) and s.hp[i] < s.max_hp[i]:
					s.set_module_hp(i, s.max_hp[i])
			if visit.is_empty():
				s.fires = {}
				s.breaches = {}
		var ids: Array = arena.crew.keys().filter(func(p): return arena.crew[p].has("bot") and arena.crew[p].team != team and int(arena.crew[p].get("walk", 0)) == s.ship_id and float(arena.crew[p].get("dead", 0.0)) <= 0.0)
		var coming: bool = arena._pods.keys().any(func(p): return arena.crew.get(p, {}).has("bot"))
		if coming != pod:
			pod = coming
			qa("pod", {"flies": pod})
			if pod:
				await shot("pod")
		if visit.is_empty() and not ids.is_empty():
			visit = {"at": snappedf(now_s() - t0, 0.1), "from": now_s(), "hull": s.health_fraction(), "hp": float(me().get("hp", 100.0)), "tile": str(Interior.tile_of(arena.avatar_pos[ids[0]][1])) if arena.avatar_pos.has(ids[0]) else "?", "steps": path_to(s, Interior.seat_tile(s, "helm"), Interior.tile_of(arena.avatar_pos[ids[0]][1])).size() - 1 if arena.avatar_pos.has(ids[0]) else -1}
			clicks = 0
			pics = {}
			qa("landed", {"at": visit.at, "tile": visit.tile, "steps_from_helm": visit.steps, "big": str(ctl()._incoming.text), "bots": arena.drone_seats(s), "down": Array(s.drones_down)})
		if not visit.is_empty():
			visit.most = maxi(int(visit.get("most", 0)), ids.size())
			if arena.has_method("boarder_on_you") and arena.boarder_on_you() != "" and not pics.has("fire"):
				pics.fire = true
				qa("shot_at", {"after": snappedf(now_s() - visit.from, 0.1), "who": arena.boarder_on_you(), "hp": roundi(float(me().get("hp", 0.0))), "seated": me().get("walk", 0) == 0})
				await wait(0.3)
				await shot("shot_at")
			for m in [0.4, 2.0, 8.0, 20.0]:
				if now_s() - visit.from > m and not pics.has(m):
					pics[m] = true
					await shot("aboard_%s" % str(m).replace(".", "p"))
			if ids.is_empty():
				visit.long = snappedf(now_s() - visit.from, 0.1)
				visit.hull_lost = snappedf(visit.hull - s.health_fraction(), 0.01)
				visit.my_hp = [roundi(visit.hp), roundi(float(me().get("hp", 0.0)))]
				visit.clicks = clicks
				await shot("over")
				key(KEY_W, false)
				key(KEY_R, false)
				if me().get("seat", "") != "helm" and me().get("walk", 0) != 0:
					var tb := now_s()
					await go_sit("helm")
					visit.back_s = snappedf(now_s() - tb, 0.1)
				visit.away_s = snappedf(now_s() - visit.from, 0.1)
				visit.erase("from")
				visits.append(visit)
				qa("visit", visit)
				visit = {}
				up = false
				seen_at = -1.0
				if visits.size() >= int(_qa_opt("n", "99")):
					break
				continue
		if visit.is_empty() or how == "ignore" or now_s() - visit.from < react:   # my own work: locked on, shooting
			if me().get("seat", "") == "helm":
				if not ctl().pilot_locked():
					await click(MOUSE_BUTTON_RIGHT)
				elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0 and not "--qa-hold-fire" in OS.get_cmdline_user_args():
					await click(MOUSE_BUTTON_LEFT)
			await get_tree().physics_frame
			await tick("boarded")
			continue
		if not up:
			up = true
			await tap(Keybinds.key("man"))
			await wait(0.5)
			continue
		if walk_ship() != s:
			await get_tree().physics_frame
			continue
		var it: Vector3 = arena.avatar_pos[ids[0]][1] if arena.avatar_pos.has(ids[0]) else ctl()._walk_pos
		var here: Vector3 = ctl()._walk_pos
		if it.distance_to(here) < Defs.PISTOL_RANGE and Interior.line_of_sight(s, here, it):
			key(KEY_W, false)
			key(KEY_R, false)
			door_since = -1.0
			if seen_at < 0.0:
				seen_at = now_s()
				qa("face_to_face", {"after": snappedf(now_s() - visit.from, 0.1), "m": snappedf(it.distance_to(here), 0.1), "its_hp": roundi(float(arena.crew[ids[0]].hp))})
				await shot("seen")
			var cam: Camera3D = ctl()._camera
			var to: Vector3 = s.interior.global_basis.orthonormalized().inverse() * (s.interior.global_transform * (it + Vector3(0, 0.9, 0)) - cam.global_position)
			var now_f: Vector3 = s.interior.global_basis.orthonormalized().inverse() * -cam.global_basis.z
			ctl()._walk_yaw += clampf(angle_difference(atan2(-now_f.x, -now_f.z), atan2(-to.x, -to.z)), -0.5, 0.5)
			ctl()._look_pitch = clampf(ctl()._look_pitch + clampf(asin(to.normalized().y) - asin(now_f.normalized().y), -0.3, 0.3), -1.2, 1.0)
			if now_s() - seen_at > 0.6 and now_s() >= next_click:
				next_click = now_s() + 0.36
				clicks += 1
				await click_here(MOUSE_BUTTON_LEFT)
			await get_tree().physics_frame
			continue
		seen_at = -1.0
		var way := path_to(s, my_tile(), Interior.tile_of(it))
		if way.size() < 2:
			await wait(0.2)
			continue
		var nx: Vector3 = Interior.tile_center(way[1]) - ctl()._walk_pos
		if way[1].y != my_tile().y:   # a ladder on the way: the helper climbs it
			key(KEY_W, false)
			await walk_to(way[1], 6.0, "to_boarder")
			continue
		ctl()._walk_yaw = atan2(-nx.x, -nx.z)
		if Interior.door_blocks(s, my_tile(), way[1]):
			if door_since < 0.0:
				door_since = now_s()
			key(KEY_W, now_s() - door_since < 0.4)
			key(KEY_R, now_s() - door_since > 0.5)
		else:
			door_since = -1.0
			key(KEY_R, false)
			key(KEY_W, true)
		await get_tree().physics_frame
		await tick("boarded")
	for k in [KEY_W, KEY_R]:
		key(k, false)
	if not visit.is_empty():
		visit.long = snappedf(now_s() - visit.from, 0.1)
		visit.erase("from")
		visits.append(visit)
	qa("boarded_end", {"do": how, "alone": alone, "react": react, "secs": roundi(now_s() - t0), "visits": visits, "lost_ship": not is_instance_valid(home) or not home.alive, "taken": is_instance_valid(home) and home.team != team, "dead": float(me().get("dead", 0.0)) > 0.0, "cause": str(me().get("cause", "")), "hull": snappedf(home.health_fraction(), 0.01) if is_instance_valid(home) else 0.0})
	await shot("boarded_end")


## Your own Redoubt under fire (--my-ship=Redoubt --enemy-ship=Firestarter):
## --qa-do=drone (you fetch a battery, start the mending drone at the first
## trouble, sit down again) | none (nobody mends) | hand (you mend).
## Logs how long every hole and fire lived.
func scene_menddrone() -> void:
	var how := _qa_opt("do", "drone")
	var foe = null
	for id in arena.ships:
		if arena.ships[id].team != me().get("team", 0):
			foe = arena.ships[id]
	var s = ship()
	var bay: int = Array(s.types).find("drones")
	var t0 := now_s()
	var live := {}
	var gone := []
	var jobs := {}
	var started := false
	var lost := 0
	var was_out := false
	var pics := {}
	var silent := _qa_opt("silent", "")   # this weapon of theirs never fires
	var hole_at := _qa_opt("hole", "")    # a hole torn at this station at 5 s and again at 45 s
	var next_hole := 5.0
	while now_s() - t0 < qa_secs and alive_on_ship() and is_instance_valid(s) and s.alive and is_instance_valid(foe) and foe.alive:
		var el := now_s() - t0
		for i in foe.types.size():
			if foe.types[i] == silent:
				foe.cooldown[i] = 99.0
		if hole_at != "" and el >= next_hole:
			next_hole += 40.0
			var torn: Dictionary = s.breaches.duplicate()
			torn[Interior.seat_tile(s, hole_at)] = 0.0
			s.breaches = torn
			qa("torn", {"secs": snappedf(el, 0.1), "at": hole_at})
		for kind in ["hole", "fire"]:
			var now_set: Dictionary = s.breaches if kind == "hole" else s.fires
			for q in now_set:
				if (kind == "fire" or now_set[q] < 1.0) and not live.has([kind, q]):
					live[[kind, q]] = el
			for k in live.keys():
				if k[0] == kind and (not now_set.has(k[1]) or kind == "hole" and now_set[k[1]] >= 1.0):
					gone.append([kind, str(k[1]), snappedf(el - live[k], 0.1)])
					live.erase(k)
		var d: Dictionary = s.house_drones.get(bay, {})
		if not d.is_empty():
			jobs[d.job] = snappedf(jobs.get(d.job, 0.0) + get_physics_process_delta_time(), 0.01)
			if d.job != "" and not pics.has(d.job) and me().get("seat", "") != "":
				pics[d.job] = true
				qa("drone_job", {"secs": snappedf(el, 0.1), "job": d.job, "at": str(Interior.tile_of(d.at)), "hp": d.hp})
				await shot("job_" + str(d.job))
		if was_out and d.is_empty():
			lost += 1
			qa("drone_lost", {"secs": snappedf(el, 0.1), "bay_hp": s.hp[bay]})
		was_out = not d.is_empty()
		if how == "drone" and not started and not live.is_empty():
			started = true
			await _start_drone(s, bay)
			await go_sit("helm")
			qa("seated_again", {"secs": snappedf(now_s() - t0, 0.1), "after": snappedf(now_s() - t0 - el, 0.1)})
		elif how == "hand" and not live.is_empty():
			await phase_crew(12.0)
			await go_sit("helm")
		else:
			if not ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
			if "--qa-shoot" in OS.get_cmdline_user_args() and s.seat_full_charge("helm") >= 1.0:
				await click(MOUSE_BUTTON_LEFT)
			await get_tree().physics_frame
			await tick("mend")
	qa("mend_end", {"do": how, "secs": roundi(now_s() - t0), "alive": alive_on_ship(), "hp": roundi(float(me().get("hp", -1.0))), "ship_hp": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) else 0.0, "closed": gone, "still_open": live.keys().map(func(k): return [k[0], str(k[1]), snappedf(now_s() - t0 - live[k], 0.1)]), "drone_secs": jobs, "drones_lost": lost, "broken": range(s.types.size()).filter(func(i): return s.hp[i] <= 0.0).size() if is_instance_valid(s) else -1, "foe_up": is_instance_valid(foe) and foe.alive})
	await shot("mend_end")


func _start_drone(s: Node, bay: int) -> void:
	var t0 := now_s()
	await tap(Keybinds.key("man"))
	await wait(0.6)
	var src := nearest_module(s, func(i): return s.cell_source_ready(i))
	if src < 0:
		qa("start_drone", {"note": "no battery ready"})
		return
	await walk_to(tile_of_module(s, src), 20.0, "to_reactor")
	key(Keybinds.key("use"), true)
	var t1 := now_s()
	while now_s() - t1 < 6.0 and me().get("carry", 0) == 0:
		await get_tree().physics_frame
	key(Keybinds.key("use"), false)
	var got := now_s() - t0
	var a := {}
	for k in reach_tiles(s, bay).slice(0, 4):
		await walk_to(k, 15.0, "to_bay")
		a = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
		if a.get("do", "") == "drone_start":
			break
		qa("bay_offer", {"tile": str(k), "offer": a.get("text", ""), "carry": me().get("carry", 0)})
	await shot("bay_row")
	key(Keybinds.key("use"), true)
	var t2 := now_s()
	var pic := false
	while now_s() - t2 < 6.0 and not s.house_drones.has(bay):
		await get_tree().physics_frame
		if not pic and now_s() - t2 > 1.5:
			pic = true
			await shot("bay_start")
	key(Keybinds.key("use"), false)
	await wait(0.8)
	await shot("bay_started")
	qa("start_drone", {"ok": s.house_drones.has(bay), "offer": a.get("text", ""), "battery_s": snappedf(got, 0.1), "secs": snappedf(now_s() - t0, 0.1), "crew_hp": me().get("hp", -1.0)})


func _foe_ship() -> Node:
	for id in arena.ships:
		if arena.ships[id].team != me().get("team", 0) and arena.ships[id].alive:
			return arena.ships[id]
	return null


## At the helm of a ram ship (--my-ship=Bomber): fly the nose into the enemy,
## back off, again. --qa-blow: hold K once the hulls are near, as its card says.
func scene_ram() -> void:
	var blow := "--qa-blow" in OS.get_cmdline_user_args()
	var soft := "--qa-touch" in OS.get_cmdline_user_args()   # come alongside slowly, then hold K to the end: what do the charges alone take off?
	var t0 := now_s()
	var foe = _foe_ship()
	var runs := 0
	var hits := []
	var back_until := -1.0
	var top := 0.0
	var pics := {}
	var said := {}
	var hold := false
	var blew := -1.0
	var hp0: float = foe.health_fraction()
	var nearest := INF
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		var gap: float = s.global_position.distance_to(foe.global_position) - s.radius - foe.radius
		var closing: float = (s.velocity - foe.velocity).dot((foe.global_position - s.global_position).normalized())
		nearest = minf(nearest, gap)
		top = maxf(top, closing)
		var w: String = load("res://scripts/clarity/ram_bar.gd").words(ctl().ram_now)
		if w != "":
			var k := "SLOW" if "SLOW" in w else ("HITS" if "HITS" in w else "MISSES")
			said[k] = said.get(k, 0) + 1
			if not pics.has(k) and gap < 120.0:
				pics[k] = true
				await shot("ram_" + k)
		if hp0 - foe.health_fraction() > 0.0005 or (not soft and gap < 2.0 and closing < 2.0 and back_until < now_s()):
			if back_until < now_s():
				runs += 1
				hits.append({"secs": snappedf(now_s() - t0, 0.1), "top_speed": roundi(top), "foe_lost_pct": snappedf(100.0 * (hp0 - foe.health_fraction()), 0.1), "mine": snappedf(s.health_fraction(), 0.01), "spikes": range(s.types.size()).filter(func(i): return s.types[i] == "ram" and s.hp[i] > 0.0).size()})
				if runs <= 2:
					await shot("ram_hit")
				back_until = now_s() + 5.0
				top = 0.0
			hp0 = foe.health_fraction() if is_instance_valid(foe) else 0.0
		if (blow and gap < 1.0 and closing < 8.0 and range(s.types.size()).any(func(i): return Defs.family(s.types[i]) == "charge" and s.hp[i] > 0.0) or soft and gap < 3.0 and absf(closing) < 0.5 and now_s() - t0 > 5.0) and not hold:
			if soft:
				qa("touch", {"gap": snappedf(gap, 0.1), "foe_lost": range(foe.types.size()).filter(func(i): return foe.hp[i] <= 0.0).map(func(i): return foe.types[i]), "foe_hull": snappedf(foe.health_fraction(), 0.01)})
			hold = true
			blew = now_s() - t0
			key(KEY_K, true)
			await shot("ram_k")
		if hold and gap > (60.0 if soft else 6.0):   # let go when it slips away
			hold = false
			key(KEY_K, false)
		var loaded: bool = range(s.types.size()).any(func(i): return Defs.family(s.types[i]) == "charge" and s.hp[i] > 0.0)
		var back: bool = now_s() < back_until and not (blow and loaded)   # charges gone: back off and ram again
		key(KEY_S, back)
		if soft:
			back = closing > clampf(gap / 8.0, 2.0, 25.0) + 1.5
			key(KEY_S, back)
		key(KEY_W, not back and (not soft or closing < clampf(gap / 8.0, 2.0, 25.0)))
		key(KEY_SHIFT, not back and not soft)
		if not back:
			steer_to(foe.global_position + (foe.velocity - s.velocity) * clampf(gap / maxf(closing, 5.0), 0.0, 1.5) * 0.7)
		await get_tree().physics_frame
		await tick("ram")
	for k in [KEY_W, KEY_S, KEY_SHIFT, KEY_K]:
		key(k, false)
	if soft:
		await wait(2.0)
		if is_instance_valid(foe):
			qa("touch_end", {"foe_up": foe.alive, "foe_lost": range(foe.types.size()).filter(func(i): return foe.hp[i] <= 0.0).map(func(i): return foe.types[i]), "foe_hurt": range(foe.types.size()).filter(func(i): return foe.hp[i] > 0.0 and foe.hp[i] < foe.max_hp[i]).size(), "foe_hull": snappedf(foe.health_fraction(), 0.01)})
	qa("ram_end", {"secs": roundi(now_s() - t0), "blows": hits, "said_frames": said, "nearest_gap": roundi(nearest), "k_from": snappedf(blew, 0.1), "me_up": ship() != null and alive_on_ship(), "my_hull": snappedf(ship().health_fraction(), 0.01) if ship() != null else 0.0, "foe_up": is_instance_valid(foe) and foe.alive, "foe_hull": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0})
	await shot("ram_end")


## The other seat: a bot rams you (--enemy-ship=Bomber). --qa-do=sit (lock on,
## hold still) | dodge (0.6 s after INCOMING RAM: boost up and aside) | fight
## (lock on, shoot, dodge too).
func scene_rammed() -> void:
	var how := _qa_opt("do", "sit")
	var t0 := now_s()
	var foe = _foe_ship()
	var told := []       # [secs, seconds left when first shown]
	var warn_from := -1.0
	var hits := []
	var hp0: float = ship().health_fraction()
	var pics := 0
	var arm_seen := -1.0
	var react := float(_qa_opt("react", "0.6"))
	var mend := "--qa-mend" in OS.get_cmdline_user_args()   # whole again after every pass: ten passes in one fight
	var passes := []     # [warned with s left, "HIT" or "miss", nearest gap, my worst hull %]
	var run := {}
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		if mend:   # my own bots must not end the lesson
			for i in foe.types.size():
				if foe.hp[i] < foe.max_hp[i]:
					foe.set_module_hp(i, foe.max_hp[i])
				foe.hp[i] = 1e6
			foe.fires = {}
		var c: Array = ShipSystems.ram_coming(s, arena)
		var gap: float = s.global_position.distance_to(foe.global_position) - s.radius - foe.radius
		if foe.charge_hold > 0.0 and arm_seen < 0.0:
			arm_seen = now_s() - t0
			await shot("arming")
		if not c.is_empty() and warn_from < 0.0:
			warn_from = now_s()
			told.append([snappedf(now_s() - t0, 0.1), snappedf(c[0], 0.1), roundi(gap)])
			if pics < 3:
				pics += 1
				await shot("warned")
		elif c.is_empty() and warn_from >= 0.0 and now_s() - warn_from > 1.0:
			warn_from = -1.0
		if not run.is_empty():
			run.gap = minf(run.gap, gap)
			run.low = minf(run.low, s.health_fraction())
			run.rammed = run.rammed or hp0 - s.health_fraction() > 0.02 and gap < 8.0
			if now_s() - run.t > float(run.left) + 3.0:
				passes.append([run.left, "HIT" if run.rammed else "miss", roundi(run.gap), roundi(100.0 * run.low)])
				qa("ram_pass", {"n": passes.size(), "is": passes[-1]})
				run = {}
				if passes.size() >= int(_qa_opt("n", "99")):
					break
				if mend:
					for q in [s, foe]:
						for i in q.types.size():
							q.set_module_hp(i, q.max_hp[i])   # lost rooms too
						q.fires = {}
						q.breaches = {}
					hp0 = s.health_fraction()
		elif not c.is_empty():
			run = {"t": now_s(), "left": snappedf(c[0], 0.1), "gap": INF, "low": 1.0, "rammed": false}
		if hp0 - s.health_fraction() > 0.0005:
			hits.append([snappedf(now_s() - t0, 0.1), snappedf(100.0 * (hp0 - s.health_fraction()), 0.1), roundi(gap)])
			hp0 = s.health_fraction()
			if hits.size() <= 2:
				await shot("struck")
		var dodge: bool = how != "sit" and warn_from >= 0.0 and now_s() - warn_from > react
		key(KEY_E, dodge)
		key(KEY_D, dodge)
		key(KEY_SHIFT, dodge)
		if how == "away":   # never locked: nose across its path and full boost from the warning on
			key(KEY_E, false)
			key(KEY_D, false)
			key(KEY_W, dodge)
			var to: Vector3 = (s.global_position - foe.global_position).normalized()
			var side: Vector3 = to.cross(Vector3.UP).normalized()
			steer_to(s.global_position + (side if dodge else -to) * 500.0)
		elif not ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		if how == "fight" and s.seat_full_charge("helm") >= 1.0:
			await click(MOUSE_BUTTON_LEFT)
		await get_tree().physics_frame
		await tick("rammed")
	for k in [KEY_E, KEY_D, KEY_W, KEY_SHIFT]:
		key(k, false)
	if not run.is_empty() and (ship() == null or not alive_on_ship()):
		passes.append([run.left, "HIT, dead", 0, 0])
	qa("rammed_end", {"passes": passes, "hit": passes.filter(func(q): return "HIT" in q[1]).size(), "of": passes.size(), "react": react, "do": how, "secs": roundi(now_s() - t0), "warned": told, "hurt": hits, "arming_at": snappedf(arm_seen, 0.1), "me_up": ship() != null and alive_on_ship(), "my_hull": snappedf(ship().health_fraction(), 0.01) if ship() != null else 0.0, "foe_up": is_instance_valid(foe) and foe.alive, "foe_hull": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0})
	await shot("rammed_end")


## The target's seat against a bomb ship (--enemy-ship=Firestarter). --qa-do=
## still (locked, no keys) | cruise (locked, D held all the time) | dodge
## (locked; --qa-react s after INCOMING names a bomb: E or Q, A or D, boost) |
## away (the same, and S kept down before to stay far). Both ships are mended
## after every bomb so that the fight goes on. --qa-n bombs, then the end.
func scene_bombdodge() -> void:
	var how := _qa_opt("do", "still")
	var react := float(_qa_opt("react", "0.8"))
	var want := int(_qa_opt("n", "10"))
	var t0 := now_s()
	var foe = _foe_ship()
	var seen := {}       # pid: {born, m0, warn, warn_m, near, last}
	var done := []
	var warn_at := -1.0
	var pics := 0
	var side := 1
	var hacked_at := 0.0
	var probe_now := ""
	var push := {}   # best pull each way while dodging, m/s2 (a bomb turns with 6)
	while now_s() - t0 < qa_secs and done.size() < want and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		for q in [s, foe]:   # keep the fight going: whole again between volleys
			if not seen.is_empty() and q == s:
				continue
			for i in q.types.size():
				if q.hp[i] < q.max_hp[i] or q.ghost[i]:
					q.set_module_hp(i, q.max_hp[i])
				if q == foe and "--qa-tough" in OS.get_cmdline_user_args() and q.hp[i] > 0.0:
					q.hp[i] = 1e5   # my crew's guns would end the count
		if s.hacks.is_empty():
			hacked_at = now_s()
			if probe_now != "":
				probe_now = ""
				qa("probe_on_me", {"state": "gone"})
				await wait(0.3)
				await shot("on_me_gone")
		elif "--qa-leave-probe" in OS.get_cmdline_user_args():   # I never tear it off: rounds left, wearing out
			var st := str(s.hacks.values().map(func(h): return [s.types[h[3]], h[6] > 0.0, h.slice(7)]))
			if st != probe_now:
				probe_now = st
				qa("probe_on_me", {"state": st})
				await wait(0.5)
				await shot("on_me")
		elif now_s() - hacked_at > 3.0:   # the next probe only comes when none sits on me
			qa("probe_on_me", {"parts": s.hacks.values().map(func(h): return s.types[h[3]]), "off_s": s.hacks.values().map(func(h): return snappedf(h[6], 0.1))})
			s.hacks = {}
			s.set_meta("hack_rest", {})
		if seen.is_empty():
			s.fires = {}
			s.breaches = {}
		var text: String = arena.fx.incoming_text() if "fx" in arena and arena.fx != null else ctl()._fx.incoming_text()
		var named: bool = "bomb" in text.to_lower() or "probe" in text.to_lower()
		for pid in arena._projectiles:
			var p: Dictionary = arena._projectiles[pid]
			if not p.weapon in ["firebomb", "breachbomb", "probe", "probe2"] or p.team == s.team:
				continue
			if not seen.has(pid):
				seen[pid] = {"kind": p.weapon, "born": now_s(), "m0": s.global_position.distance_to(p.pos), "warn": -1.0, "warn_m": -1.0, "near": INF, "aim": int(p.get("target", 0)), "late": INF, "v0": s.velocity, "at0": s.global_position}
			var e: Dictionary = seen[pid]
			e["part"] = int(p.get("module", -1))
			e["gone"] = e.part >= 0 and (s.ghost[e.part] != 0 or s.hp[e.part] <= 0.0)
			var near := INF
			for i in s.types.size():
				if s.ghost[i]:
					continue
				near = minf(near, (s.global_transform * s.cell_pos(i)).distance_to(p.pos))
			e.near = minf(e.near, near)
			e.late = near
			if named and e.warn < 0.0:
				e.warn = now_s() - e.born
				e.warn_m = near
				e["text"] = text
				if warn_at < 0.0:
					warn_at = now_s()
				e.v0 = s.velocity
				e.at0 = s.global_position
				if pics < 3:
					pics += 1
					await shot("bomb_named")
		for pid in seen.keys():
			if not arena._projectiles.has(pid):
				var e: Dictionary = seen[pid]
				seen.erase(pid)
				var off: Vector3 = s.global_position - e.at0 - e.v0 * (now_s() - e.born - maxf(e.warn, 0.0))   # how far my keys moved me off the old course
				done.append([e.kind, "HIT" if e.late < 7.0 else ("shot down" if e.near > 30.0 else "miss"), roundi(e.m0), snappedf(e.warn, 0.1), roundi(e.warn_m), snappedf(e.near, 0.1), snappedf(off.length(), 0.1), snappedf((s.velocity - e.v0).length(), 0.1), snappedf(e.late, 0.1), s.types[e.part] if e.get("part", -1) >= 0 else "-", "PART GONE" if e.get("gone", false) else "part there"])
				if seen.is_empty():
					warn_at = -1.0
					side = -side
				qa("bomb", {"n": done.size(), "is": done[-1], "text": e.get("text", "")})
		if how == "burn":   # free flight, side on to it: the main engines do the dodge
			var line: Vector3 = (foe.global_position - s.global_position).normalized()
			steer_to(s.global_position + line.cross(Vector3.UP).normalized() * 1000.0)
		elif how != "sit" and not ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		var go: bool = how in ["dodge", "away", "swerve", "burn"] and warn_at >= 0.0 and now_s() - warn_at >= react
		if how == "early":   # as soon as the bombs leave the launcher
			var first := INF
			for pid in seen:
				first = minf(first, seen[pid].born)
			go = now_s() - first >= react
		if how == "swerve":   # always on the move round it, the other way at the warning
			key(KEY_D, not go)
			key(KEY_A, go)
			key(KEY_E, go)
			key(KEY_SHIFT, go)
		elif how == "cruise":
			key(KEY_D, true)
		elif how == "burn":
			key(KEY_W, go)
			key(KEY_SHIFT, go)
		else:
			key(KEY_D, go and side > 0)
			key(KEY_A, go and side < 0)
			key(KEY_E, go)
			key(KEY_SHIFT, go)
		if go:
			for d in s._acc_dir:
				push[d] = maxf(push.get(d, 0.0), snappedf(s._acc_dir[d], 0.1))
		if go and "--qa-jets" in OS.get_cmdline_user_args() and pics < 9 and Engine.get_process_frames() % 4 == 0:
			pics += 1
			await shot("jet")
		key(KEY_S, how == "away" and not go)
		await get_tree().physics_frame
		await tick("bombdodge")
	for k in [KEY_A, KEY_D, KEY_E, KEY_S, KEY_W, KEY_SHIFT]:
		key(k, false)
	qa("dodge_end", {"push": str(push), "do": how, "react": react, "ship": ship().display_name() if ship() != null else "", "secs": roundi(now_s() - t0), "bombs": done.size(), "hit": done.filter(func(d): return d[1] == "HIT").size(), "kind_result_from_m_warned_after_s_warned_at_m_nearest_m_moved_aside_m_by_mps_last_seen_m": done})
	await shot("dodge_end")


## The thrower's seat: I fly the bomb ship (--my-ship=Firestarter), lock, close
## to --qa-keep=M and click when the bombs are ready. --bots=0: the target does
## nothing; --bots=1: it fights and reacts. --qa-mend: the target is whole
## again after every volley (count hits), else fight it to the end.
func scene_bomber() -> void:
	var keep := float(_qa_opt("keep", "120"))
	var want := int(_qa_opt("n", "24"))
	var mend := "--qa-mend" in OS.get_cmdline_user_args()
	var foe = _foe_ship()
	var t0 := now_s()
	var seen := {}
	var done := []
	var pics := 0
	var next := 0.0
	var parts: PackedStringArray = _qa_opt("parts", "").split(",", false)   # declared one after the other, a probe each
	var told := -1
	var sat := ""
	var hacked_at := 0.0
	while now_s() - t0 < qa_secs and done.size() < want and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		var sit: String = str(foe.hacks.values().map(func(h): return [foe.types[h[3]], h[6] > 0.0]))
		if sit != sat:   # a probe lands, goes on and off, falls off
			qa("probe_state", {"was": sat, "now": sit, "m": roundi(s.global_position.distance_to(foe.global_position))})
			if sat != "" and sit == "[]" and pics < 14:
				pics += 1
				await wait(0.4)
				await shot("probe_off")
			sat = sit
		if not parts.is_empty():
			if foe.hacks.is_empty():
				hacked_at = now_s()
			elif now_s() - hacked_at > 12.0:
				foe.hacks = {}   # its crew tore it off: a click throws again
				foe.set_meta("hack_rest", {})
			var fam: String = parts[done.size() % parts.size()]
			if ctl().pilot_locked() and told != done.size() and seen.is_empty():
				told = done.size()
				for i in foe.types.size():
					if Defs.family(foe.types[i]) == fam and foe.hp[i] > 0.0:
						ctl().declare_tile(foe.ship_id, i)
						qa("declared", {"n": told + 1, "part": foe.types[i], "i": i})
						break
		if mend and seen.is_empty():
			for q in [s, foe]:
				for i in q.types.size():
					if q.hp[i] < q.max_hp[i]:
						q.set_module_hp(i, q.max_hp[i])
				q.fires = {}
				q.breaches = {}
		for pid in arena._projectiles:
			var p: Dictionary = arena._projectiles[pid]
			if not p.weapon in ["firebomb", "breachbomb", "probe", "probe2"] or p.owner != s.ship_id:
				continue
			if not seen.has(pid):
				seen[pid] = {"kind": p.weapon, "m0": s.global_position.distance_to(foe.global_position), "near": INF, "late": INF, "born": now_s()}
				if pics < 3:
					pics += 1
					await shot("thrown")
			var e: Dictionary = seen[pid]
			e["part"] = int(p.get("module", -1))
			e["gone"] = e.part >= 0 and e.part < foe.types.size() and (foe.ghost[e.part] != 0 or foe.hp[e.part] <= 0.0)
			var near := INF
			for i in foe.types.size():
				if not foe.ghost[i]:
					near = minf(near, (foe.global_transform * foe.cell_pos(i)).distance_to(p.pos))
			e.near = minf(e.near, near)
			e.late = near
		for pid in seen.keys():
			if not arena._projectiles.has(pid):
				var e: Dictionary = seen[pid]
				seen.erase(pid)
				done.append([e.kind, "HIT" if e.late < 7.0 else ("shot down" if e.near > 30.0 else "miss"), roundi(e.m0), snappedf(now_s() - e.born, 0.1), snappedf(e.near, 0.1), foe.types[e.part] if e.get("part", -1) >= 0 and e.part < foe.types.size() else "-", "PART GONE" if e.get("gone", false) else "part there"])
				qa("mybomb", {"n": done.size(), "is": done[-1], "noticed": Defs.game_time() - float(foe.get_meta("dodge_from", -99.0)) < now_s() - float(e.born) + 0.3, "hacked": foe.hacks.values().map(func(h): return foe.types[h[3]]), "hacks": str(foe.hacks) if "hacks" in foe else ""})
				if "probe" in str(e.kind) and pics < 9:
					pics += 1
					await wait(0.5)
					await shot("probe_on")
		if not ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		var d: float = s.global_position.distance_to(foe.global_position)
		key(KEY_W, d > keep + 15.0)
		key(KEY_S, d < keep - 15.0)
		if d < keep + 40.0 and s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
			await click(MOUSE_BUTTON_LEFT)
		if "--qa-feed" in OS.get_cmdline_user_args() and _hungry(s).any(func(i): return Defs.family(s.types[i]) != "shield"):
			for k in [KEY_W, KEY_S]:
				key(k, false)
			await _feed(s)
		if now_s() - t0 >= next:
			next += 10.0
			qa("bomber_at", {"s": roundi(now_s() - t0), "m": roundi(d), "hull": snappedf(_hp_frac(s), 0.01), "foe": snappedf(_hp_frac(foe), 0.01), "charge": snappedf(s.seat_full_charge("helm"), 0.01), "nose": roundi(nose_error()), "fires": foe.fires.size(), "holes": foe.breaches.size()})
		await get_tree().physics_frame
		await tick("bomber")
	for k in [KEY_W, KEY_S]:
		key(k, false)
	qa("bomber_end", {"secs": roundi(now_s() - t0), "bombs": done.size(), "hit": done.filter(func(d): return d[1] == "HIT").size(), "down": done.filter(func(d): return d[1] == "shot down").size(), "gone_part": done.filter(func(d): return d[1] == "miss" and d[6] == "PART GONE").size(), "me_up": alive_on_ship(), "my_hull": snappedf(_hp_frac(ship()), 0.01) if ship() != null else 0.0, "foe_up": is_instance_valid(foe) and foe.alive, "foe_hull": snappedf(_hp_frac(foe), 0.01) if is_instance_valid(foe) else 0.0, "all": done})
	await shot("bomber_end")


## Mines one ore rock on a galaxy map from the first cut to empty (vision,
## R19): do the drawn rock, its marks and what the ship bumps into agree?
func scene_mine() -> void:
	var gx = arena.galaxy
	var ec = arena.economy
	var sys: int = _base_of(me().get("team", 0)).system
	var pick := -1
	var best := INF
	for i in ec.rock_info.size():
		if not ec.asteroids.minable(i) or int(ec.rock_info[i].get("system", -1)) != sys:
			continue
		var r: float = arena.rocks[i][1]
		if ec.rock_info[i].material == "ferrite" and absf(r - 12.0) < best:
			best = absf(r - 12.0)
			pick = i
	if pick < 0:
		qa("mine", {"note": "no rock"})
		return
	var c: Vector3 = arena.rocks[pick][0]
	var r0: float = arena.rocks[pick][1]
	var dir: Vector3 = (gx.to_world(sys, Vector3.ZERO) - c).normalized()   # the sunny side
	var at: Vector3 = c + dir * (r0 + 45.0)
	await scene_ship("Gleaner", sys, at - gx.system(sys).offset, c - gx.system(sys).offset)
	var node = arena.rock_nodes[pick]
	qa("mine_rock", {"i": pick, "r": snappedf(r0, 0.1), "ore": roundi(ec.rock_info[pick].amount), "drawn": _drawn_r(pick, dir), "ship_r": ship().radius})
	await shot("mine_before")
	if ec.mining_off.has(ship().ship_id):
		await tap(KEY_N)
	# A second ship parked right behind the rock: is it held by a rock it no longer sees?
	var parked = null
	if "--qa-parked" in OS.get_cmdline_user_args():
		parked = arena.ships.get(arena.lab_spawn("Mosquito", "own", "none", c - dir * (r0 + 22.0), atan2(-dir.x, -dir.z)))
		qa("mine_parked", {"ok": parked != null, "r": parked.radius if parked else -1.0, "d": snappedf(parked.global_position.distance_to(c), 0.1) if parked else -1.0})
	var t0 := now_s()
	var last_left := -1
	var last_shot := -99.0
	while now_s() - t0 < qa_secs and ship() != null and float(ec.rock_info[pick].amount) > 0.0:
		steer_to(arena.rocks[pick][0])
		var m: Dictionary = ec.asteroids.model(pick)
		if m.left != last_left and (last_left < 0 or last_left - m.left >= 4):
			last_left = m.left
			qa("mine", {"left": m.left, "ore_left": m.ore_left, "secs": roundi(now_s() - t0), "bump_r": snappedf(arena.rocks[pick][1], 0.1), "drawn": _drawn_r(pick, dir), "hold": roundi(Storage.current.count(ship(), Items.ore("ferrite")))})
			if now_s() - last_shot > 6.0:
				last_shot = now_s()
				await shot("mine")
		if Storage.current.room_for(ship(), Items.ore("ferrite")) < 1.0:
			qa("mine_hold_full", {"secs": roundi(now_s() - t0)})
			await shot("mine_full")
			Storage.current.take(ship(), Items.ore("ferrite"), 9999.0)
		await get_tree().physics_frame
	qa("mine_empty", {"secs": roundi(now_s() - t0), "left": ec.asteroids.model(pick).left, "bump_r": snappedf(arena.rocks[pick][1], 0.1), "drawn": _drawn_r(pick, dir), "ore": ec.rock_info[pick].amount, "studs": node != null and node.visible})
	await shot("mine_empty")
	if parked != null and is_instance_valid(parked):
		var from: float = (parked.global_position - c).dot(dir)
		var t2 := now_s()
		var note := -1
		while now_s() - t2 < 12.0:
			parked.velocity = dir * 6.0   # straight through where the rock was
			if int(now_s() - t2) != note:
				note = int(now_s() - t2)
				qa("mine_through", {"secs": note, "along": snappedf((parked.global_position - c).dot(dir), 0.1), "off": snappedf(((parked.global_position - c) - dir * (parked.global_position - c).dot(dir)).length(), 0.1), "from": snappedf(from, 0.1), "hp": snappedf(parked.health_fraction(), 0.01)})
			await get_tree().physics_frame
		await shot("mine_through")
		return
	# Fly into what is left: where does the ship stop?
	key(KEY_W, true)
	var near := INF
	var t1 := now_s()
	while now_s() - t1 < 40.0 and ship() != null:
		steer_to(arena.rocks[pick][0])
		var d: float = ship().global_position.distance_to(arena.rocks[pick][0])
		if d < near - 0.05:
			near = d
		elif now_s() - t1 > 8.0 and d > near + 1.0:
			break
		await get_tree().physics_frame
	key(KEY_W, false)
	qa("mine_bump", {"closest": snappedf(near, 0.1), "bump_r": snappedf(arena.rocks[pick][1], 0.1), "ship_r": ship().radius if ship() else -1.0, "drawn": _drawn_r(pick, dir)})
	await shot("mine_bump")


## One leg of the frigate trip (--qa-trip=0 from the own Outpost, 1.. from
## the arrival gate of that system on the route), following the game's own
## arrow. Ends at the next system or, in the enemy home, 1 km from its Outpost.
func scene_trip() -> void:
	var gx = arena.galaxy
	var mt: int = me().get("team", 0)
	var eb = _base_of((mt + 1) % 2)
	var hb = _base_of(mt)
	var path: Array = [hb.system] + gx.route(hb.system, eb.system)
	var n := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-trip="):
			n = int(a.trim_prefix("--qa-trip="))
	var sys: int = path[n]
	var at: Vector3 = hb.global_position + Vector3(400, 0, 0)
	var o: Vector3 = gx.to_world(sys, Vector3.ZERO)
	if n > 0:
		at = gx.jump_point(sys, path[n - 1])
		at += (o - at).normalized() * gx.JUMP_ARRIVE_IN
	var goal: Vector3 = gx.jump_point(sys, path[n + 1]) if n + 1 < path.size() else eb.global_position
	var off: Vector3 = gx.system(sys).offset
	await scene_ship("Vanguard", sys, at - off, goal - off)
	var near: float = 600.0 if n + 1 < path.size() else eb.radius + 1000.0
	qa("trip_start", {"sys": gx.system(sys).name, "type": gx.system(sys).type, "leg": n, "of": path.size() - 1, "km": snappedf(at.distance_to(goal) / 1000.0, 0.1)})
	if "--qa-trip-scan" in OS.get_cmdline_user_args():   # what holds the cruise along the straight line
		var s0 = ship()
		for i in 41:
			s0.global_position = at.lerp(goal, i / 40.0)
			qa("scan", {"km": roundi(s0.global_position.distance_to(goal) / 1000.0), "shadow": gx.phenomena.shadow_why(s0.global_position, sys), "cloud": gx._in_cloud_region(s0),
				"burn": not Phenomena.burn_ring_at(gx.system(sys), s0.global_position - off).is_empty(), "band": gx.belts.in_band(sys, s0.global_position - off, 1500.0), "grit": Phenomena.grit_at(gx.system(sys), s0.global_position - off, gx.phenomena.clock()), "soot": gx.phenomena.soot_at(s0.global_position, sys) if gx.phenomena.has_method("soot_at") else null})
		return
	var t0 := now_s()
	var last := -99.0
	var plate := ""
	key(KEY_W, true)
	while now_s() - t0 < qa_secs and ship() != null and alive_on_ship():
		var s = ship()
		var d: float = s.global_position.distance_to(goal)
		if d < near:
			break
		var wp := nav_to(goal)
		steer_to(wp)
		var ang: float = rad_to_deg((-s.global_basis.z).angle_to(wp - s.global_position))
		var want: bool = d > maxf(900.0, s.velocity.length() * 3.0) and ang < (75.0 if _cruising else 30.0)
		if want != _cruising:
			_cruising = want
			key(KEY_SHIFT, want)
		if ClearWay.plate() != plate:
			plate = ClearWay.plate()
			qa("trip_way", {"plate": plate, "secs": roundi(now_s() - t0), "km": snappedf(d / 1000.0, 0.1)})
			await shot("trip_way")
		if now_s() - last > 10.0:
			last = now_s()
			qa("trip", {"secs": roundi(now_s() - t0), "km": snappedf(d / 1000.0, 0.1), "speed": roundi(s.velocity.length()), "note": s.jump_note, "plate": plate, "way_goal": ClearWay.goal_kind if ClearWay.active else "", "way_off_km": snappedf(ClearWay.goal.distance_to(goal) / 1000.0, 0.1) if ClearWay.active else 0.0, "obj": _hud_goal(), "hp": snappedf(s.health_fraction(), 0.01)})
		await get_tree().physics_frame
		await tick("trip")
	cruise_off()
	key(KEY_W, false)
	qa("trip_end", {"secs": roundi(now_s() - t0), "alive": ship() != null and alive_on_ship(), "km": snappedf(ship().global_position.distance_to(goal) / 1000.0, 0.1) if ship() else -1.0})
	await shot("trip_end")


## The live objective the HUD shows (what CLEAR WAY leads to first).
func _hud_goal() -> String:
	for h in arena.find_children("*", "", true, false):
		if "_goals" in h:
			return "" if h._goals.is_empty() else str(h._goals[0].get("text", "?")) + " pos=" + str(h._goals[0].get("pos")) + " sys=" + str(h._goals[0].get("sys"))
	return "none"


## How far the drawn rock reaches from its middle: [towards `dir`, furthest].
func _drawn_r(i: int, dir: Vector3) -> Array:
	var ast = arena.economy.asteroids
	if ast._views.has(i):
		var m: Dictionary = ast.model(i)
		var side := 0.0
		var far := 0.0
		for j in m.pts.size():
			if m.alive[j] == 1:
				var p: Vector3 = m.pts[j]
				far = maxf(far, p.length() + m.c * 0.6)
				var al := p.dot(dir)
				if al > 0.0 and (p - dir * al).length() < m.c:
					side = maxf(side, al + m.c * 0.6)
		return [snappedf(side, 0.1), snappedf(far, 0.1)]
	var node: Node3D = arena.rock_nodes[i]
	var best := 0.0
	var toward := 0.0
	for ch in node.find_children("*", "MeshInstance3D", true, false):
		if ch.has_meta("stud"):
			continue
		for v in ch.mesh.get_faces():
			var w: Vector3 = ch.global_transform * v - arena.rocks[i][0]
			best = maxf(best, w.length())
			var al := w.dot(dir)
			if al > 0.0 and (w - dir * al).length() < arena.rocks[i][1] * 0.25:
				toward = maxf(toward, al)
	return [snappedf(toward, 0.1), snappedf(best, 0.1)]


func _run() -> void:
	if _qa_opt("ticks", "") != "":   # half the physics steps: twice as fast on a small machine
		Engine.physics_ticks_per_second = int(_qa_opt("ticks", "60"))
	await wait(2.0)
	_t0 = Time.get_ticks_msec()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await wait(0.5)
	# The match runs under the loading cover: note what happened before it
	# lifted, and if we already died there, wait for the respawn.
	var cover_t := now_s()
	while LoadingScreen.active != null and is_instance_valid(LoadingScreen.active) and now_s() - cover_t < 90.0:
		await get_tree().physics_frame
	qa("cover_lifted", {"game_t": snappedf(now_s(), 0.1), "have_ship": ship() != null})
	var w0 := now_s()
	while ship() == null and now_s() - w0 < 40.0:
		await get_tree().physics_frame
	if ship() == null:
		print("QA FAIL: no ship")
		get_tree().quit(1)
		return
	var start_ship: String = ship().display_name()
	qa("start", {"ship": start_ship, "seat": me().get("seat", ""), "secs": qa_secs})
	if "--qa-dark" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = false
	if "--qa-glance" in OS.get_cmdline_user_args():
		await glance_all()
		print("QA DONE {\"glance\": true}")
		get_tree().quit(0)
		return
	if "--qa-idle" in OS.get_cmdline_user_args():
		# Sit at the helm, lock the enemy (right click only), never click to
		# fire or skip: the death, killcam and breakup run untouched.
		await click(MOUSE_BUTTON_RIGHT)
		while now_s() < qa_secs:
			await get_tree().physics_frame
		print("QA DONE {\"idle\": true}")
		get_tree().quit(0)
		return
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-scene="):
			await call("scene_" + a.trim_prefix("--qa-scene="))
			print("QA DONE {\"scene\": \"%s\"}" % a.trim_prefix("--qa-scene="))
			get_tree().quit(0)
			return
	if "--qa-core" in OS.get_cmdline_user_args():
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--qa-core-ship="):
				await core_ship(a.trim_prefix("--qa-core-ship="))
		while now_s() < qa_secs:
			if not alive_on_ship() or ship() == null:
				stats.deaths += 1
				qa("dead", {"core": _core_last})
				await shot("dead")
				if not await wait_respawn(150.0):
					break
				continue
			await phase_core(qa_secs - now_s())
			if _core_last == "captured":
				break
		print("QA DONE ", JSON.stringify({"core": _core_last, "deaths": stats.deaths, "secs": roundi(now_s())}))
		get_tree().quit(0)
		return
	var my_kills_before := 0
	var round_n := 0
	while now_s() < qa_secs:
		round_n += 1
		# Blown out through a hole (or left outside): get back in like a player.
		if me().get("eva", false) and me().get("dead", 0.0) <= 0.0:
			qa("outside", {"air": snappedf(float(arena.evas.get(multiplayer.get_unique_id(), {}).get("air", -1.0)), 0.1)})
			await shot("outside")
			var to := now_s()
			await _eva_home(60.0)
			qa("outside_end", {"back_in": not me().get("eva", false), "secs": roundi(now_s() - to)})
			continue
		if not alive_on_ship() or ship() == null and (walk_ship() == null or walk_ship().design.get("base", false)):
			stats.deaths += 1
			await wait(1.5)
			qa("dead", {"round": round_n, "says": str(ctl()._hud.text), "cause": str(me().get("cause", "")), "ended": "%s / %s" % [me().get("ended", ""), me().get("ended_part", "")]})
			await shot("dead")
			var lim := 150.0 if arena.galaxy != null else 40.0
			if not await wait_respawn(lim):
				issue("no respawn within %d s" % int(lim))
				break
			qa("respawned", {"ship": ship().display_name() if ship() else ""})
			continue
		var e0 := _enemies().size()
		if dive and arena.galaxy != null:
			await phase_dive()
			break
		if travel_only and arena.galaxy != null and (ship() == null or ShipSystems.can_jump_size(ship()) == ""):
			await phase_travel(qa_secs - now_s())
			continue
		# Travel on when nothing is near, or when what is "near" could not be
		# locked last time (hidden by the sight radius, a structure, ...).
		if arena.galaxy != null and not stay and (_enemies_near(1500.0).is_empty() or not _last_pilot_locked):
			await phase_travel(minf(150.0, qa_secs - now_s()))
		if only != "foot":
			await phase_pilot(minf(50.0, qa_secs - now_s()))
		if only == "pilot":
			if _enemies().is_empty():
				await tick("wait")
				await wait(1.0)
			continue
		if alive_on_ship() and now_s() < qa_secs:
			await phase_crew(minf(45.0, qa_secs - now_s()))
		if alive_on_ship() and now_s() < qa_secs and walk_ship() != null:
			await phase_eva()
		if alive_on_ship() and now_s() < qa_secs:
			await phase_gunner(minf(25.0, qa_secs - now_s()))
		var killed := e0 - _enemies().size()
		if killed > 0:
			stats.kills += killed
			qa("kills", {"n": killed})
		if _enemies().is_empty():
			qa("no_enemies", {"round": round_n})
			await shot("won")
			break
	stats["fps_avg"] = snappedf(float(stats.fps_sum) / maxf(stats.fps_n, 1), 0.1)
	stats.erase("fps_sum")
	stats["secs"] = roundi(now_s())
	stats["game_secs"] = roundi(game_s())
	stats["rounds"] = round_n
	print("QA DONE ", JSON.stringify(stats))
	get_tree().quit(0)


## A third of a ship shot away, mine and theirs: what does the hull number say?
func scene_hullnum() -> void:
	var foe = _foe_ship()
	await click(MOUSE_BUTTON_RIGHT)
	for s in [ship(), foe]:
		var all: float = 0.0
		for i in s.max_hp.size():
			all += s.max_hp[i]
		var order := range(s.types.size()).filter(func(i): return not Defs.family(s.types[i]) in ["reactor", "helm", "control", "bridge", "o2"] and not s.types[i] in Defs.BRAINS)
		order.sort_custom(func(a, b): return s.cells[a].z > s.cells[b].z)   # from the stern
		var gone := 0.0
		for i in order:
			if gone / all >= 0.33:
				break
			if s.hp[i] > 0.0:
				gone += s.max_hp[i]
				for n in 6:
					s._hurt(i, s.max_hp[i] * 1.5, arena)
		await wait(1.5)
		qa("hull_number", {"ship": s.display_name(), "shot_away_share": snappedf(gone / all, 0.01), "shown": roundi(s.health_fraction() * 100), "of_what_is_left": roundi(s.rest_fraction() * 100), "gone": Array(s.ghost).count(1), "alive": s.alive})
	await shot("hull_number")
	key(KEY_TAB, true)
	await wait(1.0)
	await shot("hull_number_tab")
	key(KEY_TAB, false)


## The layer's seat: run from a bot that chases and lay a mine (C) whenever the
## rack has one. What does each mine do to the chaser?
## The other seat (--bots=0): a mine in the way. --qa-do=straight | brake | round
## (reacting --qa-react seconds after MINE AHEAD) | look (hover, mine --qa-far=M
## away beside a rock, ten stills in a row).
func _obey_air(s: Node) -> void:
	var t: Vector3i = Interior.seat_tile(s, "helm")
	var hp0 := float(me().get("hp", 100.0))
	if me().get("seat", "") != "helm" or float(s.air.get(t, 100.0)) > 20.0:
		return
	for k in [KEY_A, KEY_D, KEY_W, KEY_S, KEY_SHIFT]:
		key(k, false)
	var t0 := now_s()
	await wait(0.8)   # reads the plate
	await tap(Keybinds.key("man"))
	await wait(0.3)
	var hole = null   # the nearest one I can walk to
	for q in s.breaches:
		if float(s.breaches[q]) < 1.0 and q.y == t.y and not path_to(s, my_tile(), q).is_empty() and (hole == null or path_to(s, my_tile(), q).size() < path_to(s, my_tile(), hole).size()):
			hole = q
	if hole != null and path_to(s, my_tile(), hole).size() <= 5:
		await walk_to(hole, 5.0, "to_hole")
		key(Keybinds.key("fix"), true)
		var w := now_s()
		while now_s() - w < 6.0 and alive_on_ship() and float(s.breaches.get(hole, 1.0)) < 1.0:
			await get_tree().physics_frame
		key(Keybinds.key("fix"), false)
	var low := float(me().get("hp", -1.0))
	if alive_on_ship() and float(s.air.get(t, 100.0)) < 25.0:   # out of the room until it has air again
		var to = null
		for q in Interior.tiles(s):
			if Interior.walkable(s, q) and float(s.air.get(q, 100.0)) > 40.0 and not path_to(s, my_tile(), q).is_empty() and (to == null or path_to(s, my_tile(), q).size() < path_to(s, my_tile(), to).size()):
				to = q
		if to != null:
			await walk_to(to, 10.0, "to_air")
		var w := now_s()
		while now_s() - w < 25.0 and alive_on_ship() and float(s.air.get(t, 100.0)) < 25.0:
			await get_tree().physics_frame
	if alive_on_ship():
		await go_sit("helm")
	qa("obey_air", {"secs": snappedf(now_s() - t0, 0.1), "hole": str(hole), "sealed": hole != null and float(s.breaches.get(hole, 1.0)) >= 1.0, "air": roundi(float(s.air.get(t, 100.0))), "hp": [roundi(hp0), roundi(low), roundi(float(me().get("hp", -1.0)))], "alive": alive_on_ship()})


func scene_hive() -> void:
	var how := _qa_opt("do", "drones")
	var keep := float(_qa_opt("keep", "400"))
	var s = ship()
	var foe = _foe_ship()
	var t0 := now_s()
	var bays := range(s.types.size()).filter(func(i): return s.types[i] in ["drones_fight", "drones_guard"] and not s.ghost[i])
	bays.sort_custom(func(a, b): return s.types[a] < s.types[b])   # fighting bays first
	bays = bays.slice(0, int(_qa_opt("n", "3")))
	qa("hive", {"ship": s.display_name(), "foe": foe.display_name(), "do": how, "bays": bays.map(func(i): return [s.types[i], BayDrones._off(s, i) if not BayDrones.running(s, i) else "runs"]), "m": roundi(s.global_position.distance_to(foe.global_position))})
	await click(MOUSE_BUTTON_RIGHT)
	await shot("hive_start")
	var started := []
	if how == "drones":
		for b in bays:
			if not alive_on_ship() or not is_instance_valid(foe) or not foe.alive:
				break
			await _start_drone(s, b)
			started.append([s.types[b], s.house_drones.has(b), snappedf(now_s() - t0, 0.1)])
		if alive_on_ship():
			await go_sit("helm")
	var seated := now_s() - t0
	await shot("hive_seated")
	var out := {}
	var lost := []
	var volleys := 0
	var next := 0.0
	var pics := 0
	while now_s() - t0 < qa_secs and alive_on_ship() and is_instance_valid(s) and s.alive and is_instance_valid(foe) and foe.alive:
		var el := now_s() - t0
		for i in s.house_drones:
			if not out.has(i):
				out[i] = el
		for i in out.keys():
			if not s.house_drones.has(i):
				lost.append([s.types[i], snappedf(el, 0.1)])
				out.erase(i)
				if "--qa-again" in OS.get_cmdline_user_args() and BayDrones.bodies(s, i) > 0 and BayDrones.running(s, i):
					for k in [KEY_S, KEY_W]:
						key(k, false)
					await _start_drone(s, i)
					started.append([s.types[i], s.house_drones.has(i), snappedf(now_s() - t0, 0.1)])
					await go_sit("helm")
		await _obey_air(s)
		if not alive_on_ship():
			continue
		if me().get("seat", "") == "helm":
			if not ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
			var d: float = s.global_position.distance_to(foe.global_position)
			key(KEY_S, d < keep)
			key(KEY_W, d > keep + 120.0)
			if s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
				await click(MOUSE_BUTTON_LEFT)
				volleys += 1
		if el >= next:
			next = el + 10.0
			qa("hive_at", {"s": roundi(el), "m": roundi(s.global_position.distance_to(foe.global_position)), "hull": snappedf(_hp_frac(s), 0.01), "foe": snappedf(_hp_frac(foe), 0.01), "out": s.house_drones.keys().map(func(i): return s.types[i] + " " + str(s.house_drones[i].job) + " " + str(roundi(s.house_drones[i].hp))), "volleys": volleys})
			if pics < 4 and not s.house_drones.is_empty():
				pics += 1
				await shot("hive_drones")
		await get_tree().physics_frame
		await tick("hive")
	for k in [KEY_S, KEY_W]:
		key(k, false)
	var won: bool = not is_instance_valid(foe) or not foe.alive
	qa("hive_end", {"do": how, "won": won, "me_alive": alive_on_ship(), "secs": snappedf(now_s() - t0, 0.1), "seated_at": snappedf(seated, 0.1), "started": started, "lost": lost, "hull": snappedf(_hp_frac(s), 0.01) if is_instance_valid(s) else 0.0, "foe_hull": snappedf(_hp_frac(foe), 0.01) if is_instance_valid(foe) else 0.0, "volleys": volleys})
	await shot("hive_end")




## My systems whose battery is empty, guns first.
func _hungry(s: Node) -> Array:
	var out := range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and not s.ghost[i] and Supply.kind(s.types[i]) == "energy" and Defs.family(s.types[i]) in ["laser", "probe", "helm", "shield"] and s.store_max[i] > 0.0 and s.store[i] < maxf(1.0, s.store_max[i] * 0.2))
	out.sort_custom(func(a, b): return ["laser", "probe", "shield", "helm"].find(Defs.family(s.types[a])) < ["laser", "probe", "shield", "helm"].find(Defs.family(s.types[b])))
	return out


## What a pilot alone does then: up, two batteries from the reactor, into the
## empty systems, back to the helm.
func _feed(s: Node) -> void:
	var t0 := now_s()
	await tap(Keybinds.key("man"))
	await wait(0.6)
	var src := nearest_module(s, func(i): return s.cell_source_ready(i))
	var fed := []
	if src >= 0:
		await walk_to(tile_of_module(s, src), 20.0, "to_reactor")
		key(Keybinds.key("use"), true)
		var t1 := now_s()
		while now_s() - t1 < 8.0 and int(me().get("carry", 0)) < 2:
			await get_tree().physics_frame
		key(Keybinds.key("use"), false)
		for i in _hungry(s).slice(0, 2):
			if int(me().get("carry", 0)) == 0:
				break
			for k in reach_tiles(s, i).slice(0, 4):
				await walk_to(k, 15.0, "to_sink")
				var a: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
				if a.get("do", "") == "plug":
					var had := int(me().get("carry", 0))
					key(Keybinds.key("use"), true)
					var t2 := now_s()
					while now_s() - t2 < 5.0 and int(me().get("carry", 0)) == had:
						await get_tree().physics_frame
					key(Keybinds.key("use"), false)
					fed.append(s.types[int(a.module)])
					break
	await go_sit("helm")
	qa("fed", {"what": fed, "secs": snappedf(now_s() - t0, 0.1), "left_empty": _hungry(s).map(func(i): return s.types[i]), "hull": snappedf(_hp_frac(s), 0.01)})


## The layer's seat: run from a bot that chases and lay a mine (C) whenever the
## rack has one. What does each mine do to the chaser?
func scene_minelayer() -> void:
	var arena := get_tree().current_scene
	var t0 := now_s()
	var foe = _foe_ship()
	var laid := 0
	var known := {}
	var ends := []
	var pressed := -9.0
	var foe_pd := 0
	var field := "--qa-field" in OS.get_cmdline_user_args()   # six lie between us before the fight, I hold behind them and shoot
	if field:
		var s0 = ship()
		var to: Vector3 = (foe.global_position - s0.global_position).normalized()
		var side: Vector3 = to.cross(Vector3.UP).normalized()
		for i in 6:
			arena.mine_add(800 + i, s0.global_position + to * (150.0 + 40.0 * float(i % 2)) + side * 40.0 * float(i / 2 - 1), Vector3.ZERO, int(s0.system), s0.team, s0.ship_id, 10.0)
		await click(MOUSE_BUTTON_RIGHT)
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		var a: Node = s.get_parent() if not "mines" in arena else arena
		var gap: float = s.global_position.distance_to(foe.global_position) - s.radius - foe.radius
		for id in a.mines:
			if not known.has(id):
				known[id] = {"t": snappedf(now_s() - t0, 0.1), "gap": roundi(gap), "near": INF, "speed0": foe.velocity.length(), "slow": 999.0, "hp": foe.health_fraction(), "sh": foe.shield_arc_hp.duplicate()}
				laid += 1
				if laid <= 2:
					await shot("mine_laid")
		for id in known.keys():
			var k: Dictionary = known[id]
			if a.mines.has(id):
				var d: float = Mines.gap(foe, Mines.at(a.mines[id], Defs.game_time()))
				if d == INF:
					d = foe.global_position.distance_to(Mines.at(a.mines[id], Defs.game_time())) - foe.radius
				k.near = minf(k.near, d)
				if d < 130.0:
					k.slow = minf(k.slow, foe.velocity.length())
			elif not k.has("gone"):
				k.gone = snappedf(now_s() - t0, 0.1)
				await wait(0.3)
				if is_instance_valid(foe):
					ends.append({"laid": k.t, "gap_then": k.gap, "gone": k.gone, "foe_nearest_m": roundi(k.near), "foe_speed_when_laid": roundi(k.speed0), "slowest_within_130": roundi(k.slow), "hull_lost": snappedf(k.hp - foe.health_fraction(), 0.01), "shield_before": k.sh, "shield_after": foe.shield_arc_hp.duplicate()})
					qa("mine_gone", ends[-1])
				await shot("mine_gone")
		var why: String = Mines.why_not(a, s)
		if field:
			if s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
				await click(MOUSE_BUTTON_LEFT)
			await get_tree().physics_frame
			await tick("layer")
			continue
		if why == "" and now_s() - pressed > 1.0 and now_s() - t0 > 3.0:
			pressed = now_s()
			key(KEY_C, true)
			await wait(0.1)
			key(KEY_C, false)
		if laid >= int(_qa_opt("turn", "99")):   # enough lie between us: turn round, lock on and fight from behind them
			for k in [KEY_W, KEY_SHIFT]:
				key(k, false)
			if not ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
			elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
				await click(MOUSE_BUTTON_LEFT)
			await get_tree().physics_frame
			await tick("layer")
			continue
		# Run, but let it keep up: off the throttle when it falls behind.
		key(KEY_W, gap < 260.0)
		key(KEY_SHIFT, gap < 90.0)
		steer_to(s.global_position + (s.global_position - foe.global_position).normalized() * 500.0)
		await get_tree().physics_frame
		await tick("layer")
	for k in [KEY_W, KEY_SHIFT, KEY_C]:
		key(k, false)
	qa("layer_end", {"secs": roundi(now_s() - t0), "laid": laid, "ends": ends.size(), "me_up": ship() != null and alive_on_ship(), "my_hull": snappedf(ship().health_fraction(), 0.01) if ship() != null else 0.0, "foe_up": is_instance_valid(foe) and foe.alive, "foe_hull": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0})
	await shot("layer_end")


## The other seat (--bots=0): a mine in the way. --qa-do=straight | brake | round
## (reacting --qa-react seconds after MINE AHEAD) | look (hover, mine --qa-far=M
## away beside a rock, ten stills in a row).
func scene_minefield() -> void:
	var how := _qa_opt("do", "straight")
	var react := float(_qa_opt("react", "0.8"))
	var far := float(_qa_opt("far", "420"))
	var s = ship()
	var a: Node = s.get_parent()
	while a != null and not "mines" in a:
		a = a.get_parent()
	await wait(2.0)
	var f: Vector3 = -s.global_basis.z
	if how == "look":
		var best = null
		for r in a.rocks_near(s.global_position, int(s.system)):
			var to: Vector3 = Vector3(r[0]) - s.global_position if r is Array else Vector3(r.pos) - s.global_position
			if to.length() > far - 70.0 and to.length() < far + 70.0 and (best == null or f.angle_to(to) < f.angle_to(best)):
				best = to
		if best == null:
			best = f * far
		var side: Vector3 = best.cross(Vector3.UP).normalized()
		var spot: Vector3 = s.global_position + best.normalized() * (best.length() - 30.0) + side * 22.0
		a.mine_add(900, spot, Vector3.ZERO, int(s.system), 1 - s.team, -1, 10.0)
		var t1 := now_s()
		while now_s() - t1 < 45.0 and (-ship().global_basis.z).angle_to(spot - ship().global_position) > 0.3:
			steer_to(s.global_position + best.rotated(Vector3.UP, 0.18) )
			await get_tree().physics_frame
		for i in 10:
			await wait(0.17)
			var cam := get_viewport().get_camera_3d()
			qa("look", {"i": i, "m": roundi(s.global_position.distance_to(spot)), "at": cam.unproject_position(spot), "size": get_viewport().get_visible_rect().size, "behind": cam.is_position_behind(spot)})
			await shot("look")
		return
	var c: Vector3 = s.global_position + f * (far + s.radius)
	a.mine_add(900, c, Vector3.ZERO, int(s.system), 1 - s.team, -1, 10.0)
	var hp0: float = s.health_fraction()
	var sh0 = s.shield_arc_hp.duplicate()
	var parts0: int = range(s.types.size()).filter(func(i): return s.hp[i] > 0.0).size()
	var t0 := now_s()
	var warned := -1.0
	var top := 0.0
	var pics := {}
	var near := INF
	while now_s() - t0 < qa_secs and alive_on_ship() and a.mines.has(900):
		s = ship()
		var d: float = s.global_position.distance_to(c) - s.radius
		near = minf(near, d)
		top = maxf(top, s.velocity.length())
		for at in [250, 100, 40]:
			if d < at and not pics.has(at):
				pics[at] = true
				await shot("mine_%d" % at)
		if warned < 0.0 and not Mines.ahead(a, s).is_empty():
			warned = now_s()
			qa("mine_ahead", {"d": roundi(d), "speed": roundi(s.velocity.length()), "text": ctl()._incoming.text})
		var acts: bool = warned > 0.0 and now_s() - warned > react and how != "straight"
		key(KEY_W, not (acts and how == "brake"))
		key(KEY_S, acts and how == "brake" and s.velocity.dot(c - s.global_position) > 0.0)
		key(KEY_SHIFT, "--qa-boost" in OS.get_cmdline_user_args() or (acts and how == "round"))
		if acts and how == "round":
			steer_to(s.global_position + (c - s.global_position).normalized().rotated(Vector3.UP, 1.4) * 300.0)
		else:
			steer_to(c)
		await get_tree().physics_frame
		await tick("field")
		if d < 60.0 and s.velocity.length() < 1.0 and acts or (pics.has(100) and s.velocity.dot(c - s.global_position) < 0.0 and d > 30.0):
			break
	for k in [KEY_W, KEY_S, KEY_SHIFT]:
		key(k, false)
	var set_off: bool = not a.mines.has(900)
	if set_off:
		await shot("mine_boom")
	await wait(1.5)
	s = ship()
	if s != null and set_off:
		await shot("mine_after")
	qa("field_end", {"do": how, "react": react, "set_off": set_off, "nearest_m": roundi(near), "top_speed": roundi(top), "warned": warned > 0.0, "hull": [snappedf(hp0, 0.001), snappedf(s.health_fraction(), 0.001) if s != null else 0.0], "shield": [sh0, s.shield_arc_hp.duplicate() if s != null else []], "parts_lost": parts0 - (range(s.types.size()).filter(func(i): return s.hp[i] > 0.0).size() if s != null else 0), "up": s != null and s.alive})


## A Minelayer runs from me (its flight and its mines by script: one every 20 s,
## guns quiet, --bots=0) and I chase it at the helm. --qa-do=straight | round (1 s after
## MINE AHEAD: round it with a boost). --qa-k=N another weave. Ends after three mines.
func scene_chase() -> void:
	var how := _qa_opt("do", "straight")
	var k := int(_qa_opt("k", "0"))
	var t0 := now_s()
	var foe = _foe_ship()
	var s = ship()
	var way: Vector3 = (foe.global_position - s.global_position).normalized()
	var side: Vector3 = way.cross(Vector3.UP).normalized()
	var next := now_s() + 4.0
	var laid := 0
	var known := {}
	var ends := []
	var warned := -1.0
	var pics := 0
	var top := 0.0
	var lost := func(q: Node) -> Array: return range(q.types.size()).filter(func(i): return q.hp[i] <= 0.0).map(func(i): return q.types[i])
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe):
		s = ship()
		var gap: float = s.global_position.distance_to(foe.global_position) - s.radius - foe.radius
		var t := now_s() - t0
		# The runner: always a little ahead, weaving like a pilot who is shot at.
		var pace: float = clampf(s.velocity.length() + (220.0 - gap) * 0.1, 8.0, 45.0)
		var dir: Vector3 = (way + side * 0.35 * sin(t * 0.33 + k * 1.3) + Vector3.UP * 0.2 * sin(t * 0.21 + k * 2.1)).normalized()
		foe.velocity = dir * pace
		foe.global_basis = foe.global_basis.slerp(Basis.looking_at(dir, Vector3.UP), 0.05).orthonormalized()
		if now_s() > next and laid < 3:
			next = now_s() + 20.0
			laid += 1
			var id: int = Mines.lay(foe, arena)
			known[id] = {"n": laid, "gap": roundi(gap), "near": INF, "lost": lost.call(s), "hp": s.health_fraction(), "warned": -1.0}
		top = maxf(top, s.velocity.length())
		for id in known:
			var m: Dictionary = known[id]
			if m.has("end"):
				continue
			if arena.mines.has(id):
				var at: Vector3 = Mines.at(arena.mines[id], Defs.game_time())
				var d: float = Mines.gap(s, at)
				if d == INF:
					d = s.global_position.distance_to(at) - s.radius
				m.near = minf(m.near, d)
				if d < 60.0:
					m.speed = roundi(s.velocity.length())
				if (at - s.global_position).dot(way) < -60.0:
					m.end = "passed"
			else:
				m.end = "gone"
				if pics < 3:
					pics += 1
					await shot("mine")
				await wait(1.5)
				if ship() == null:
					break
			if m.has("end"):
				var now_lost: Array = lost.call(s)
				for x in m.lost:
					now_lost.erase(x)
				ends.append({"n": m.n, "end": m.end, "nearest_m": roundi(m.near), "speed": m.get("speed", 0), "warned_at_m": roundi(m.warned), "lost": now_lost, "hull_lost": snappedf(m.hp - s.health_fraction(), 0.001)})
				qa("chase_mine", ends[-1])
		var a = Mines.ahead(arena, s)
		if not a.is_empty():
			if warned < 0.0:
				warned = now_s()
				qa("mine_ahead", {"text": ctl()._incoming.text, "speed": roundi(s.velocity.length())})
				if pics < 3:
					await shot("ahead")
			for id in known:
				if not known[id].has("end") and known[id].warned < 0.0:
					known[id].warned = known[id].near
					break
		elif warned > 0.0 and now_s() - warned > 4.0:
			warned = -1.0
		var dodge: bool = how == "round" and warned > 0.0 and now_s() - warned > 1.0 and now_s() - warned < 4.0
		key(KEY_W, true)
		key(KEY_SHIFT, gap > 300.0 or dodge)
		steer_to(s.global_position + way.rotated(Vector3.UP, 0.9) * 300.0 if dodge else foe.global_position)
		await get_tree().physics_frame
		await tick("chase")
		if ends.size() >= 3:
			break
	key(KEY_W, false)
	key(KEY_SHIFT, false)
	qa("chase_end", {"do": how, "secs": roundi(now_s() - t0), "laid": laid, "mines": ends, "top": roundi(top), "me_up": ship() != null and alive_on_ship(), "my_hull": snappedf(ship().health_fraction(), 0.01) if ship() != null else 0.0})
	await shot("chase_end")


## The Sawfish's helm (--my-ship=Sawfish): fly at it, click when the hook
## reaches, hold G to reel it in and saw.
func scene_sawfish() -> void:
	var t0 := now_s()
	var foe = _foe_ship()
	var saws: GDScript = load("res://scripts/combat/saws.gd")
	var hooks := []        # [from, long, how it ended in metres]
	var on := -1.0
	var cut := -1.0
	var cut_s := 0.0
	var said := {}
	var pics := {}
	var saw_dead := -1.0
	var gap0 := 0.0
	var told := -9.0
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		var gap: float = s.global_position.distance_to(foe.global_position) - s.radius - foe.radius
		var holds: bool = s.hook_on.begins_with("ship:%d:" % foe.ship_id)
		var w: Array = saws.words(s, arena)
		if w.is_empty() and saw_dead < 0.0:
			saw_dead = snappedf(now_s() - t0, 0.1)
			qa("saw_gone", {"at": saw_dead, "my_hull": snappedf(s.health_fraction(), 0.01), "foe_hull": snappedf(foe.health_fraction(), 0.01)})
		if not w.is_empty():
			var word: String = "sawing" if w[1].begins_with("sawing") else w[1]
			said[word] = said.get(word, 0) + 1
			if not pics.has(word) and word != "saw: touch them with the arm":
				pics[word] = true
				await shot("sf")
		var cutting: bool = s.saws.size() > 0
		if holds and on < 0.0:
			on = now_s()
			gap0 = gap
		elif not holds and on > 0.0:
			hooks.append({"at": snappedf(on - t0, 0.1), "held_s": snappedf(now_s() - on, 0.1), "from_m": roundi(gap0), "to_m": roundi(gap)})
			qa("hook_off", hooks[-1])
			on = -1.0
		if cutting and cut < 0.0:
			cut = now_s()
			qa("cutting", {"secs_after_hook": snappedf(now_s() - on, 0.1) if on > 0.0 else -1.0})
		elif not cutting and cut > 0.0 and now_s() - cut > 0.3:
			cut_s += now_s() - cut
			cut = -1.0
		if now_s() - told > 4.0:
			told = now_s()
			qa("sf", {"gap": roundi(gap), "v": roundi(s.velocity.length()), "holds": holds, "len": roundi(s.hook_len), "nose": roundi(rad_to_deg((-s.global_basis.z).angle_to(foe.global_position - s.global_position))), "charge": snappedf(s.seat_full_charge("helm"), 0.1), "foe_hull": snappedf(foe.health_fraction(), 0.01), "hull": snappedf(s.health_fraction(), 0.01)})
		key(KEY_G, holds or gap < 4.0)
		var closing: float = (s.velocity - foe.velocity).dot((foe.global_position - s.global_position).normalized())
		var pace: float = clampf((gap + 6.0) / 4.0, 2.0, 35.0)
		key(KEY_S, closing > pace + 2.0)
		key(KEY_W, closing < pace)
		key(KEY_SHIFT, gap > 70.0 and not holds)
		steer_to(foe.global_position + (foe.velocity - s.velocity) * 0.4)
		if not holds and s.seat_full_charge("helm") >= 1.0 and rad_to_deg((-s.global_basis.z).angle_to(foe.global_position - s.global_position)) < 6.0 and gap < 190.0:
			await click(MOUSE_BUTTON_LEFT)
		await get_tree().physics_frame
		await tick("sawfish")
	for q in [KEY_W, KEY_S, KEY_SHIFT, KEY_G]:
		key(q, false)
	if cut > 0.0:
		cut_s += now_s() - cut
	qa("sawfish_end", {"secs": roundi(now_s() - t0), "hooks": hooks, "sawed_s": snappedf(cut_s, 0.1), "saw_gone_at": saw_dead, "said_frames": said, "me_up": ship() != null and alive_on_ship(), "my_hull": snappedf(ship().health_fraction(), 0.01) if ship() != null else 0.0, "foe_up": is_instance_valid(foe) and foe.alive, "foe_hull": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0})
	await shot("sawfish_end")


## The saw arm (--my-ship="Ranger@laser>saw"): come alongside bow on, hold G as
## long as the disc is on a hull. How long do I hold on, what does it cost?
func scene_saw() -> void:
	var t0 := now_s()
	var foe = _foe_ship()
	var saw_s := 0.0
	var bouts := []
	var on := -1.0
	var said := {}
	var pics := 0
	var saws: GDScript = load("res://scripts/combat/saws.gd")
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		var w: Array = saws.words(s, arena)
		if w.is_empty():
			qa("saw_gone", {"t": roundi(now_s() - t0)})
			break
		said[w[1]] = said.get(w[1], 0) + 1
		var gap: float = s.global_position.distance_to(foe.global_position) - s.radius - foe.radius
		var touch: bool = w[0]
		key(KEY_G, touch or gap < 4.0)
		if touch and on < 0.0:
			on = now_s()
			if pics < 3:
				pics += 1
				await wait(0.5)
				await shot("sawing")
		elif not touch and on > 0.0 and now_s() - on > 0.3:
			bouts.append([snappedf(on - t0, 0.1), snappedf(now_s() - on, 0.1), snappedf(foe.health_fraction(), 0.01)])
			saw_s += now_s() - on
			on = -1.0
		var closing: float = (s.velocity - foe.velocity).dot((foe.global_position - s.global_position).normalized())
		var pace: float = clampf((gap + 6.0) / 5.0, 2.0, 30.0)
		key(KEY_S, closing > pace + 1.5)
		key(KEY_W, closing < pace)
		key(KEY_SHIFT, gap > 60.0)
		steer_to(foe.global_position + (foe.velocity - s.velocity) * 0.5)
		if s.seat_full_charge("helm") >= 1.0 and nose_error() < 12.0:
			await click(MOUSE_BUTTON_LEFT)
		await get_tree().physics_frame
		await tick("saw")
	for k in [KEY_W, KEY_S, KEY_SHIFT, KEY_G]:
		key(k, false)
	if on > 0.0:
		bouts.append([snappedf(on - t0, 0.1), snappedf(now_s() - on, 0.1), 0])
		saw_s += now_s() - on
	qa("saw_end", {"secs": roundi(now_s() - t0), "sawed_s": snappedf(saw_s, 0.1), "bouts_from_long_foehull": bouts, "said_frames": said, "me_up": ship() != null and alive_on_ship(), "my_hull": snappedf(ship().health_fraction(), 0.01) if ship() != null else 0.0, "foe_up": is_instance_valid(foe) and foe.alive, "foe_hull": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0, "foe_lost": range(foe.types.size()).filter(func(i): return foe.hp[i] <= 0.0).map(func(i): return foe.types[i]) if is_instance_valid(foe) else []})
	await shot("saw_end")


## The other seat (--enemy-ship="Ranger@laser>saw"): fight on; when a saw is on
## us, --qa-do=boost (0.8 s later: SHIFT and away) | sit.
func scene_sawed() -> void:
	var how := _qa_opt("do", "boost")
	var t0 := now_s()
	var foe = _foe_ship()
	var saws: GDScript = load("res://scripts/combat/saws.gd")
	var on := -1.0
	var bouts := []
	var hp0 := 1.0
	var off := -1.0
	var cut_n := -1
	var away := -1.0
	var nolock := "--qa-nolock" in OS.get_cmdline_user_args()
	var told := -9.0
	var reeled := false
	var reel_t := -1.0
	var reel_word := -1.0
	var latched := false
	var pushed := -9.0
	if not nolock:
		await click(MOUSE_BUTTON_RIGHT)
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		if now_s() - told > 5.0:
			told = now_s()
			var to: Vector3 = (foe.global_position - s.global_position)
			var arm: int = foe.types.find("saw")
			var tip := INF
			for k in s.types.size():
				if s.hp[k] > 0.0 and arm >= 0:
					tip = minf(tip, (foe.global_transform * saws.disc(foe, arm)).distance_to(s.global_transform * s.cell_pos(k)))
			qa("dance", {"gap": roundi(to.length()), "disc_to_part_m": snappedf(tip, 0.1), "i_back_off_mps": snappedf(-s.velocity.dot(to.normalized()), 0.1), "he_closes_mps": snappedf(-foe.velocity.dot(to.normalized()), 0.1), "lock": ctl().pilot_locked()})
		var it: bool = not saws.on_us(s, arena).is_empty()
		if "--qa-hooked" in OS.get_cmdline_user_args() and not latched and s.global_position.distance_to(foe.global_position) < 150.0:   # a bot never hooks on its way in: put the harpoon there
			latched = true
			var bite: int = range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and s.types[i] == "thruster").front()
			ShipSystems.hook_latch(foe, "helm", s, bite, arena)
			qa("latched", {"on": foe.hook_on})
		var line: bool = saws.reeled_by(s, arena) != null
		if line != reeled:
			reeled = line
			qa("reel", {"on": line, "gap": roundi(s.global_position.distance_to(foe.global_position) - s.radius - foe.radius)})
			if line:
				reel_t = now_s()
				reel_word = -1.0
		if line and reel_word < 0.0 and ctl()._incoming.visible and ctl()._incoming.text != "":
			reel_word = now_s() - reel_t
			qa("reel_words", {"after_s": snappedf(reel_word, 0.01), "text": ctl()._incoming.text})
			await shot("reeled")
		if line and "--qa-early" in OS.get_cmdline_user_args():
			it = true   # answer the pull, not the blade
		if "--qa-tough" in OS.get_cmdline_user_args() and on < 0.0 and bouts.is_empty():   # guns must not end it before the saw is there
			for q in [s, foe]:
				for i in q.types.size():
					if q.hp[i] < q.max_hp[i] or q.ghost[i]:
						q.set_module_hp(i, q.max_hp[i])
		if it:
			off = now_s()
			if on < 0.0:
				on = now_s()
				hp0 = s.health_fraction()
				await wait(0.2)
				await shot("sawed")
				qa("sawed", {"text": ctl()._incoming.text})
		elif on > 0.0 and now_s() - off > 1.0:
			bouts.append([snappedf(on - t0, 0.1), snappedf(off - on, 0.1), snappedf(hp0 - s.health_fraction(), 0.02)])
			on = -1.0
		var lost: int = s.types.size() - s.count_up() if s.has_method("count_up") else range(s.types.size()).filter(func(i): return s.hp[i] <= 0.0).size()
		if on > 0.0 and lost != cut_n:
			if cut_n >= 0 and lost > cut_n:
				qa("cut_open", {"secs_after_warning": snappedf(now_s() - on, 0.1), "parts_gone": lost})
			cut_n = lost
		elif on < 0.0:
			cut_n = lost
		if on > 0.0 and how in ["back", "side", "turn", "right", "obey"] and now_s() - on > float(_qa_opt("late", "0.8")):   # a boost needs a way: back off, sideways, or nose round first
			if ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
			away = now_s()
		if away > 0.0 and now_s() - away < 4.0:
			var off_him: Vector3 = (s.global_position - foe.global_position).normalized()
			if how == "turn":
				steer_to(s.global_position + off_him * 300.0)
				key(KEY_W, (-s.global_basis.z).dot(off_him) > 0.3)
				key(KEY_SHIFT, (-s.global_basis.z).dot(off_him) > 0.3)
			else:
				var astern: bool = saws.back_off(s, foe)
				if how == "obey":   # reads the plate and does what stands there, nothing else
					var said: String = ctl()._incoming.text if ctl()._incoming.visible else ""
					if said.contains("SAW IN YOUR"):
						astern = said.contains("[S]") or said.contains("[HOLD S]")
				if how in ["right", "obey"]:   # as the plate will say it: S or W with SHIFT, by where he pushes from
					key(KEY_S, astern)
					key(KEY_W, not astern)
				else:
					key(KEY_S if how == "back" else KEY_X, true)
				key(KEY_SHIFT, true)
				if now_s() - pushed > 1.0:
					pushed = now_s()
					qa("push", {"should_back": astern, "boosting": s.boosting, "me_back_mps": snappedf(s.velocity.dot(s.global_basis.z), 0.1), "he_fwd_mps": snappedf(-foe.velocity.dot(foe.global_basis.z), 0.1), "he_boosts": foe.boosting, "part": saws.on_us(s, arena), "energy": roundi(s.boost_left if "boost_left" in s else -1.0), "rel_mps": snappedf((s.velocity - foe.velocity).length(), 0.1), "gap": roundi(s.global_position.distance_to(foe.global_position)), "cut": not saws.on_us(s, arena).is_empty(), "line": foe.hook_on != ""})
			await get_tree().physics_frame
			await tick("sawed")
			continue
		elif away > 0.0:
			away = -1.0
			for k in [KEY_S, KEY_W, KEY_SHIFT, KEY_X]:
				key(k, false)
		var flee: bool = how == "boost" and on > 0.0 and now_s() - on > 0.8
		if flee and ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		key(KEY_W, flee)
		key(KEY_SHIFT, flee)
		if flee:
			steer_to(s.global_position - s.global_basis.z * 200.0)
		elif nolock:
			if "--qa-flee" in OS.get_cmdline_user_args():   # under way when he comes: the hook is for ships that leave
				key(KEY_W, true)
				steer_to(s.global_position + (s.global_position - foe.global_position).normalized() * 300.0)
		elif not ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0 and not "--qa-hold-fire" in OS.get_cmdline_user_args():
			await click(MOUSE_BUTTON_LEFT)
		await get_tree().physics_frame
		await tick("sawed")
	for k in [KEY_W, KEY_SHIFT, KEY_S, KEY_X]:
		key(k, false)
	qa("sawed_end", {"do": how, "secs": roundi(now_s() - t0), "bouts_from_long_lost": bouts, "still_on": on > 0.0, "me_up": ship() != null and alive_on_ship(), "my_hull": snappedf(ship().health_fraction(), 0.01) if ship() != null else 0.0, "foe_up": is_instance_valid(foe) and foe.alive, "foe_hull": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0})
	await shot("sawed_end")


func _cloak_hurt(s: Node, share: float) -> void:
	if share >= 0.999:
		return   # whole
	for i in s.types.size():
		if s.types[i] in ["armor", "laser", "hull"] and s.health_fraction() > 0.55:
			s._destroy_part(i)
	var k: float = share / s.health_fraction()
	for i in s.types.size():
		if s.hp[i] > 0.0:
			s.set_module_hp(i, s.hp[i] * k)


## The hunted seat of a cloak (--my-ship=Vanguard "--enemy-ship=Ranger@control>cloak"):
## the runner is hurt and flees. We lock and shoot; it fades. --qa-do=search (fly
## to LAST SEEN and on along its way) | wait | blind (shoot at the empty place).
func scene_cloaked() -> void:
	var how := _qa_opt("do", "search")
	var t0 := now_s()
	var foe = _foe_ship()
	_cloak_hurt(foe, float(_qa_opt("hull", "0.35")))
	foe.set_meta("bot_flee", true)
	var was: int = Cloak.OFF
	var since := now_s()
	var pics := {}
	var hides := 0
	var stopped := 0
	var found := []
	var told := -9.0
	var relock := -9.0
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		var gap: float = s.global_position.distance_to(foe.global_position)
		if foe.cloak != was:
			if was == Cloak.FADING and foe.cloak != Cloak.HIDDEN:
				stopped += 1
			hides += int(foe.cloak == Cloak.HIDDEN)
			qa("cloak_state", {"t": snappedf(now_s() - t0, 0.1), "state": foe.cloak, "gap": roundi(gap), "foe_hull": snappedf(foe.health_fraction(), 0.02), "locked": ctl().pilot_locked()})
			was = foe.cloak
			since = now_s()
			pics = {}
		var gone: bool = Cloak.hides(foe, s.team)
		var marks: Array = {Cloak.FADING: [0.4, 1.6, 2.7], Cloak.HIDDEN: [0.3, 1.2, 4.0, 9.0, 15.0], Cloak.RESTING: [0.3, 1.2, 4.0]}.get(foe.cloak, [])
		for m in marks:
			if now_s() - since >= m and not pics.has(m) and hides + stopped <= 2:
				pics[m] = true
				await shot("%s_%s_%s" % [["off", "fading", "hidden", "back"][foe.cloak], str(m).replace(".", "p"), "gone" if gone else "seen"])
		if foe.cloak == Cloak.HIDDEN and not gone and (found.is_empty() or now_s() - float(found[-1][3]) > 5.0):
			found.append([hides, snappedf(now_s() - since, 0.1), roundi(gap), now_s()])
			await shot("shimmer")
		if now_s() - told > 3.0:
			told = now_s()
			qa("hunt", {"state": foe.cloak, "gone": gone, "gap": roundi(gap), "locked": ctl().pilot_locked(), "last_seen": CloakWords.drawn.duplicate(), "window": CloakWords.window(foe), "foe_hull": snappedf(foe.health_fraction(), 0.02)})
		if gone:
			var l := Cloak.last_seen(foe, s.team)
			if ctl().pilot_locked() and now_s() - relock > 1.0:
				relock = now_s()
				await click(MOUSE_BUTTON_RIGHT)
			if how != "wait" and not l.is_empty():
				var at: Vector3 = l[0] + (l[1] as Vector3) * float(l[2])
				steer_to(at)
				key(KEY_W, how == "search")
				key(KEY_SHIFT, how == "search" and s.global_position.distance_to(at) > 300.0)
				if how == "blind" and s.seat_full_charge("helm") >= 1.0 and rad_to_deg((-s.global_basis.z).angle_to(at - s.global_position)) < 5.0:
					await click(MOUSE_BUTTON_LEFT)
			else:
				key(KEY_SHIFT, false)
		else:
			key(KEY_SHIFT, gap > 700.0 and not ctl().pilot_locked())
			key(KEY_W, gap > 350.0)
			if not ctl().pilot_locked():
				steer_to(foe.global_position)
				if now_s() - relock > 1.0:
					relock = now_s()
					await click(MOUSE_BUTTON_RIGHT)
			elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0 and (hides > 0 or not "--qa-letgo" in OS.get_cmdline_user_args()):
				await click(MOUSE_BUTTON_LEFT)
		await get_tree().physics_frame
		await tick("cloaked")
	for k in [KEY_W, KEY_SHIFT]:
		key(k, false)
	qa("cloaked_end", {"do": how, "secs": roundi(now_s() - t0), "hides": hides, "stopped": stopped, "found": found, "me_up": alive_on_ship(), "foe_up": is_instance_valid(foe) and foe.alive, "gap": roundi(ship().global_position.distance_to(foe.global_position)) if ship() != null and is_instance_valid(foe) else -1})


## The seat of the one who cloaks (--my-ship="Ranger@control>cloak"
## --enemy-ship=Vanguard): hurt, I flee, press I, turn off sideways, and hold
## SPACE for the jump. --qa-do=side | straight, --qa-jump, --qa-lull (press
## right after the hunter's volley).
func scene_cloaker() -> void:
	var how := _qa_opt("do", "side")
	var jump := "--qa-jump" in OS.get_cmdline_user_args()
	var lull := "--qa-lull" in OS.get_cmdline_user_args()
	var t0 := now_s()
	var foe = _foe_ship()
	var s = ship()
	_cloak_hurt(s, float(_qa_opt("hull", "0.35")))
	var was := 0
	var since := now_s()
	var pressed := -9.0
	var tries := 0
	var hides := 0
	var side := Vector3.ZERO
	var told := -9.0
	var seen_s := 0.0
	var pics := {}
	var at0: Vector3 = s.global_position
	var last := now_s()
	qa("aboard", {"ship": s.display_name(), "off": range(s.types.size()).filter(func(i): return s.online[i] == 0).map(func(i): return s.types[i])})
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		s = ship()
		var gap: float = s.global_position.distance_to(foe.global_position)
		var away: Vector3 = (s.global_position - foe.global_position).normalized()
		if s.global_position.distance_to(at0) > 600.0:
			qa("jumped", {"t": roundi(now_s() - t0), "gap": roundi(gap), "state": s.cloak})
		at0 = s.global_position
		if gap > 1800.0:
			qa("escaped", {"t": snappedf(now_s() - t0, 0.1), "gap": roundi(gap), "hull": snappedf(s.health_fraction(), 0.02), "hides": hides})
			await wait(1.0)
			await shot("escaped")
			break
		if s.cloak != was:
			hides += int(s.cloak == Cloak.HIDDEN)
			qa("my_cloak", {"t": snappedf(now_s() - t0, 0.1), "state": s.cloak, "after": snappedf(now_s() - since, 0.1), "gap": roundi(gap), "hull": snappedf(s.health_fraction(), 0.02), "foe_locks_me": foe.target_id == s.ship_id})
			if s.cloak == Cloak.HIDDEN:
				side = (away * 0.4 + away.cross(Vector3.UP).normalized()).normalized() if how == "side" else away
			was = s.cloak
			since = now_s()
			pics = {}
		var seen: String = CloakWords.seen_by(s, arena)
		if seen != "":
			seen_s += now_s() - last
		last = now_s()
		for m in [0.5, 2.0, 8.0]:
			if s.cloak != Cloak.OFF and now_s() - since >= m and not pics.has(m) and hides <= 1:
				pics[m] = true
				await shot("own_%s_%s" % [["off", "fading", "hidden", "rest"][s.cloak], str(m).replace(".", "p")])
		if now_s() - told > 3.0:
			told = now_s()
			qa("flee", {"state": s.cloak, "words": CloakWords.pilot(s, arena), "gap": roundi(gap), "hull": snappedf(s.health_fraction(), 0.02), "foe_locks_me": foe.target_id == s.ship_id, "v": roundi(s.velocity.length()), "jump": snappedf(s.jump_charge, 0.02)})
		if s.cloak == Cloak.OFF and now_s() - t0 > float(_qa_opt("press", "2.0")) and s.health_fraction() <= float(_qa_opt("late", "2.0")) and now_s() - pressed > 4.0 and (not lull or foe.seat_full_charge("helm") < 0.35):
			key(KEY_SHIFT, false)
			await wait(0.15)
			if Cloak.why_not(arena, s) == "":
				pressed = now_s()
				tries += 1
				key(KEY_I, true)
				await wait(0.1)
				key(KEY_I, false)
			else:
				qa("no_cloak", {"why": Cloak.why_not(arena, s)})
				pressed = now_s() - 3.0
		steer_to(s.global_position + (side if s.cloak == Cloak.HIDDEN else away) * 500.0)
		key(KEY_W, true)
		key(KEY_SHIFT, s.cloak == Cloak.RESTING and s.jump_charge <= 0.0 or s.cloak == Cloak.OFF and now_s() - t0 > 3.0 and float(_qa_opt("late", "2.0")) < 1.0 and s.health_fraction() > float(_qa_opt("late", "2.0")))
		if jump:
			key(KEY_SPACE, (s.cloak != Cloak.OFF or "--qa-nocloak" in OS.get_cmdline_user_args() and now_s() - t0 > 1.0) and s.jump_charge <= 0.0 and int(now_s() * 2.0) % 4 != 0)
		await get_tree().physics_frame
		await tick("cloaker")
	for k in [KEY_W, KEY_SHIFT, KEY_SPACE]:
		key(k, false)
	qa("cloaker_end", {"do": how, "jump": jump, "secs": roundi(now_s() - t0), "presses": tries, "hides": hides, "seen_s": snappedf(seen_s, 0.1), "me_up": ship() != null and alive_on_ship(), "my_hull": snappedf(ship().health_fraction(), 0.02) if ship() != null else 0.0, "gap": roundi(ship().global_position.distance_to(foe.global_position)) if ship() != null and is_instance_valid(foe) else -1})
	await shot("cloaker_end")


## The Thresher at work, real keys (--galaxy --economy): a wreck lies ahead, fly
## the grinder's mouth against it until nothing is left or the hold is full.
## --qa-design=X my ship; --qa-kill=reactor|cockpit how the wreck died;
## --qa-far=M; --qa-raid=Ranger: an enemy comes from --qa-gap=M once I eat;
## --qa-do=run (react --qa-react=S after the first hit or sight: away) | stay | fight.
func scene_thresh() -> void:
	var gx = arena.galaxy
	var econ = arena.economy
	var home: Node = null
	for id in arena.ships:
		if MatchRules.is_base(arena.ships[id]) and arena.ships[id].team == me().get("team", 0):
			home = arena.ships[id]
	var sys: int = gx.ship_system(home)
	var spot: Vector3 = gx.local_of(home.global_position)
	spot += Vector3(0, 3000, 0)
	var far := float(_qa_opt("far", "300"))
	var s = await scene_ship(_qa_opt("design", "Thresher"), sys, spot, spot + Vector3(0, 0, -1000))
	var foe_team := 1 - int(me().get("team", 0))
	var dead_id: int = arena.spawn_design(foe_team, _qa_opt("prey", "Ranger"), s.global_position + Vector3(0, 0, -far), 1.0, 0, DesignLib.get_design(_qa_opt("prey", "Ranger")), sys)
	await wait(1.0)
	var prey = arena.ships.get(dead_id)
	var kill := _qa_opt("kill", "reactor")
	for i in prey.types.size():   # cockpit = the reactor lives on (a hot wreck), reactor = that first
		if kill == "reactor" and str(prey.types[i]).contains("reactor"):
			prey.damage_module(i, 1.0e6, 0.0, arena)
	for i in prey.types.size():
		if prey.alive and (str(prey.types[i]).contains("cockpit") or str(prey.types[i]) in ["helm", "bridge"]):
			prey.damage_module(i, 1.0e6, 0.0, arena)
	if prey.alive:
		prey._check_destroyed(arena)
	await wait(1.5)
	qa("wreck", {"kill": kill, "prey_up": is_instance_valid(prey) and prey.alive, "hot": prey.wreck if is_instance_valid(prey) else -9.0, "wrecks": econ.wrecks.size(), "value": roundi(EconDefs.value_of(econ.wrecks.values()[-1].pool)) if not econ.wrecks.is_empty() else 0, "capacity": econ.capacity(s), "off": range(s.types.size()).filter(func(i): return s.online[i] == 0).map(func(i): return s.types[i])})
	await _pic("wreck")
	var store = Storage.current
	var had: float = EconDefs.value_of(econ._materials_of(store.store(s.ship_id)))
	var t0 := now_s()
	var first := -1.0
	var told := -9.0
	var wid := -1
	var full := -1.0
	var pics := 0
	var foe = null
	var hit_at := -1.0
	var fled := false
	var jump_at := -1.0
	var space := false
	var away0 := Vector3.ZERO
	var hp0: float = s.health_fraction()
	var saw_at := -1.0
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null:
		s = ship()
		var g: int = s.types.find("grinder")
		if g < 0 or s.hp[g] <= 0.0:
			qa("eat", {"note": "grinder gone"})
			if foe == null:
				break
			g = 0
		var mouth: Vector3 = s.global_transform * Grinder.mouth(s, g)
		var near := INF
		wid = -1
		for id in econ.wrecks:
			var d: float = Grinder._off_wreck(arena, int(id), econ.wrecks[id], mouth)
			if d < near:
				near = d
				wid = id
		var got: float = EconDefs.value_of(econ._materials_of(store.store(s.ship_id))) - had
		if first < 0.0 and got > 0.5:
			first = now_s() - t0
			qa("eat_begins", {"t": snappedf(first, 0.1)})
			await _pic("eating")
		if econ.hold_full(s) and full < 0.0:
			full = now_s() - t0
			qa("eat_full", {"t": snappedf(full, 0.1), "got": roundi(got)})
			await _pic("full")
		if now_s() - told > 4.0:
			told = now_s()
			qa("eat", {"t": roundi(now_s() - t0), "mouth_to_wreck_m": snappedf(near, 0.1) if near < INF else -1, "v": snappedf(s.velocity.length(), 0.1), "got": roundi(got), "left": roundi(EconDefs.value_of(econ.wrecks[wid].pool)) if wid >= 0 else 0, "store": str(store.store(s.ship_id)), "floating": econ.drift.items.size(), "squares": "%s/%s" % [store.squares_used(s), econ.capacity(s)], "hull": snappedf(s.health_fraction(), 0.01), "foe_m": roundi(s.global_position.distance_to(foe.global_position)) if foe != null and is_instance_valid(foe) else -1})
		if pics < 4 and first > 0.0 and now_s() - t0 - first > 6.0 * float(pics + 1):
			pics += 1
			await _pic("eat_%d" % pics)
		if foe == null and _qa_opt("raid", "") != "" and ("--qa-now" in OS.get_cmdline_user_args() or first > 0.0 and now_s() - t0 - first > 5.0):
			var side: Vector3 = s.global_basis.x.rotated(s.global_basis.y, float(_qa_opt("side", "0.6")))
			var fp: Vector3 = s.global_position + side * float(_qa_opt("gap", "1500"))
			var fid: int = arena.spawn_design(foe_team, _qa_opt("raid", ""), fp, atan2(side.x, side.z), int(_qa_opt("foebots", "3")), DesignLib.get_design(_qa_opt("raid", "")), sys)
			foe = arena.ships[fid]
			foe.set_meta("lab_crew", "hostile")   # free bots at every seat
			s.set_meta("dev_people", ["gun1"])   # and my friend at the gun
			saw_at = now_s()
			qa("eat_raider", {"t": roundi(now_s() - t0), "crew": arena.crew.values().filter(func(c): return c.get("ship", 0) == fid).size()})
			hp0 = s.health_fraction()
		if foe != null and is_instance_valid(foe) and foe.alive:
			foe.crew_drones = -1   # free bots at every seat: a full enemy crew
			econ.parked.erase(foe.ship_id)
			arena.match_rules._bot_state[foe.ship_id] = {"goal": "raid", "dest": s.global_position, "sys": sys, "at": 1e9}   # it comes for me
			if hit_at < 0.0 and s.health_fraction() < hp0 - 0.001:
				hit_at = now_s()
				qa("eat_first_hit", {"after_s": snappedf(hit_at - saw_at, 0.1), "gap": roundi(s.global_position.distance_to(foe.global_position))})
				await _pic("first_hit")
			var how := _qa_opt("do", "run")
			var see := 900.0 if how == "early" else 0.0   # early: as soon as it is nearer than this
			var go: bool = hit_at > 0.0 and now_s() - hit_at > float(_qa_opt("react", "1.0")) or s.global_position.distance_to(foe.global_position) < see
			if go and how in ["run", "early"]:
				if not fled:
					fled = true
					qa("eat_run", {"t": roundi(now_s() - t0), "gap": roundi(s.global_position.distance_to(foe.global_position)), "hull": snappedf(s.health_fraction(), 0.01)})
				away0 = (s.global_position - foe.global_position).normalized()
				steer_to(s.global_position + away0 * 600.0)
				key(KEY_S, false)
				key(KEY_W, true)
				key(KEY_SHIFT, true)
				if "--qa-jump" in OS.get_cmdline_user_args():
					var press: bool = s.jump_charge <= 0.0 and int(now_s()) % 9 != 0
					if press != space:   # one press, held till it charges
						space = press
						key(KEY_SPACE, press)
					if s.jump_charge > 0.0 and jump_at < 0.0:
						jump_at = now_s()
						qa("eat_jump", {"charge": snappedf(s.jump_charge, 0.01), "gap": roundi(s.global_position.distance_to(foe.global_position))})
						await _pic("jumping")
				if s.global_position.distance_to(foe.global_position) > 3000.0 or gx.ship_system(s) != sys:
					qa("eat_away", {"t": roundi(now_s() - t0), "run_s": snappedf(now_s() - hit_at, 0.1), "hull": snappedf(s.health_fraction(), 0.01)})
					await _pic("away")
					break
				await get_tree().physics_frame
				await tick("thresh")
				continue
			if go and how == "fight":
				for k in [KEY_W, KEY_S, KEY_SHIFT]:
					key(k, false)
				if not ctl().pilot_locked():
					await click(MOUSE_BUTTON_RIGHT)
				elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
					await click(MOUSE_BUTTON_LEFT)
				await get_tree().physics_frame
				await tick("thresh")
				continue
		elif foe != null:
			break
		var hot: bool = wid < 0 and is_instance_valid(prey) and prey.wreck >= 0.0
		if hot and now_s() - told < 0.05:
			qa("eat_hot", {"left_s": roundi(prey.wreck), "gap": roundi(mouth.distance_to(prey.global_position) - prey.radius), "status": str(ctl().get("status_text"))})
		if wid < 0 and not hot:
			qa("eat", {"note": "nothing left", "t": snappedf(now_s() - t0, 0.1)})
			break
		if full > 0.0 and now_s() - t0 - full > 6.0 and foe == null:
			break
		var to: Vector3 = prey.global_position if hot else econ.wrecks[wid].pos
		if hot:
			near = 999.0
			for i in prey.types.size():
				if prey.hp[i] > 0.0:
					near = minf(near, mouth.distance_to(prey.global_transform * prey.cell_pos(i)) - 2.0)
		if "--qa-put" in OS.get_cmdline_user_args():   # headless: hold the mouth at the wreck, no keys: only the eating counts
			if near > 3.0:
				s.global_position += (to - mouth).normalized() * minf(near - 1.5, 20.0)
			s.velocity = Vector3.ZERO
			await get_tree().physics_frame
			await tick("thresh")
			continue
		steer_to(to)
		var closing: float = s.velocity.dot((to - mouth).normalized())
		var pace: float = 0.0 if near < 2.5 else clampf(near / 5.0, 1.0, 40.0)
		key(KEY_W, closing < pace - 0.3 and nose_ok(to))
		key(KEY_S, closing > pace + 0.7)
		await get_tree().physics_frame
		await tick("thresh")
	for k in [KEY_W, KEY_S, KEY_SHIFT]:
		key(k, false)
	var sh = ship()
	qa("thresh_end", {"secs": roundi(now_s() - t0), "eat_from": snappedf(first, 0.1), "got": roundi(EconDefs.value_of(econ._materials_of(store.store(sh.ship_id))) - had) if sh != null else 0, "full_at": snappedf(full, 0.1), "left": roundi(EconDefs.value_of(econ.wrecks[wid].pool)) if econ.wrecks.has(wid) else 0, "me_up": sh != null and alive_on_ship(), "hull": snappedf(sh.health_fraction(), 0.01) if sh != null else 0.0, "foe_up": foe != null and is_instance_valid(foe) and foe.alive, "foe_hull": snappedf(foe.health_fraction(), 0.01) if foe != null and is_instance_valid(foe) else 0.0})
	await _pic("thresh_end")


func nose_ok(p: Vector3) -> bool:
	var s = ship()
	return s != null and (-s.global_basis.z).dot((p - s.global_position).normalized()) > 0.9


func _pic(tag: String) -> void:   # headless there is no picture to wait for
	if DisplayServer.get_name() != "headless":
		await shot(tag)


func _war_in_air() -> Array:
	return Warhead.flying(arena)


func _war_mine(team: int) -> int:
	var n := 0
	for i in ship().types.size():
		if Warhead.loaded(ship(), i):
			n += 1
	return n


## At the gun with an antimatter warhead (--my-ship=Watchtower --enemy-ship=Redoubt
## --warhead-play --warhead-gunner): wait for the note, J, aim, hold fire, watch.
## --qa-do=j | noj (never touch J: what does a click do?)
func scene_wargun() -> void:
	var how := _qa_opt("do", "j")
	var t0 := now_s()
	var foe = _foe_ship()
	var n := 0
	var state := "wait"
	var since := now_s()
	var flew := false
	var pics := {}
	var hull0 := 1.0
	var down := false
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		var seat := str(me().get("seat", ""))
		var part := -1
		for i in s.types.size():
			if Warhead.loaded(s, i):
				part = i
		var local: Vector3 = s.global_basis.inverse() * (foe.global_position - s.global_position).normalized()
		if seat not in ["", "helm"]:
			var e := InputEventMouseMotion.new()
			e.relative = (Vector2(-wrapf(atan2(-local.x, -local.z) - ctl()._aim_yaw, -PI, PI), -(asin(clampf(local.y, -1.0, 1.0)) - ctl()._aim_pitch)) / ctl().AIM_SENS).limit_length(80.0)
			Input.parse_input_event(e)
			if s.target_id != foe.ship_id and Engine.get_physics_frames() % 60 == 0:
				await tap(KEY_T)
		var air := _war_in_air().filter(func(w): return w.owner == s.ship_id)
		match state:
			"wait":
				if part >= 0 and seat == s.seat_of[part]:
					state = "told"
					since = now_s()
					pics = {}
					await wait(0.6)
					await shot("w%d_told" % n)
			"told":
				if now_s() - since > 3.0:
					if how == "j":
						await tap(Keybinds.key("shells"))
						await wait(0.5)
					qa("war_on", {"armed": part >= 0 and Warhead.armed(s, part), "word": Warhead.tile_word(s, part) if part >= 0 else ""})
					await shot("w%d_on" % n)
					state = "fire"
					since = now_s()
			"fire":
				if s.doors_part >= 0:
					state = "doors"
					qa("war_doors", {"after": snappedf(now_s() - since, 0.1), "gap": roundi(s.global_position.distance_to(foe.global_position))})
					since = now_s()
					hull0 = foe.health_fraction()
				elif part < 0:
					state = "wait"
				else:
					var e2 := InputEventMouseButton.new()
					e2.button_index = MOUSE_BUTTON_LEFT
					e2.pressed = true
					e2.position = get_viewport().get_visible_rect().size / 2.0
					Input.parse_input_event(e2)
					down = true
					if now_s() - since > 6.0 and not pics.has("no"):
						pics["no"] = true
						await shot("w%d_nothing" % n)
			"doors":
				for m in [1.0, 4.0, 8.0]:
					if now_s() - since > m and not pics.has(m):
						pics[m] = true
						await shot("w%d_doors_%d" % [n, int(m)])
				if not air.is_empty():
					state = "air"
					qa("war_away", {"after": snappedf(now_s() - since, 0.1), "gap": roundi(s.global_position.distance_to(foe.global_position))})
					since = now_s()
				elif s.doors_part < 0:
					qa("war_shut", {"after": snappedf(now_s() - since, 0.1), "part_alive": part >= 0})
					state = "wait"
			"air":
				for m in [0.7, 3.0, 6.0]:
					if now_s() - since > m and not air.is_empty() and not pics.has(m + 100.0):
						pics[m + 100.0] = true
						await shot("w%d_air_%d" % [n, int(m)])
				if air.is_empty():
					qa("war_over", {"flew_s": snappedf(now_s() - since, 0.1), "end": Warhead.last_end, "foe_hull": [snappedf(hull0, 0.01), snappedf(foe.health_fraction(), 0.01)], "foe_up": foe.alive})
					await shot("w%d_over" % n)
					await wait(1.0)
					await shot("w%d_after" % n)
					n += 1
					state = "wait"
		if down and state != "fire":
			down = false
			var e3 := InputEventMouseButton.new()
			e3.button_index = MOUSE_BUTTON_LEFT
			e3.position = get_viewport().get_visible_rect().size / 2.0
			Input.parse_input_event(e3)
		await get_tree().physics_frame
		await tick("wargun")
	qa("wargun_end", {"flown": n, "secs": roundi(now_s() - t0), "me_up": alive_on_ship(), "foe_up": is_instance_valid(foe) and foe.alive, "state": state})
	await shot("wargun_end")


## The other end (--my-ship=Redoubt --enemy-ship=Watchtower --warhead-play), at
## the helm. --qa-do=order (do what the plate says --qa-react=S after it) | ignore.
func scene_wartarget() -> void:
	var how := _qa_opt("do", "order")
	var react := float(_qa_opt("react", "0.8"))
	var t0 := now_s()
	var foe = _foe_ship()
	var up := false
	var born := 0.0
	var told := -1.0
	var said := ""
	var hull0 := 1.0
	var pics := {}
	var n := 0
	var doors := false
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe):
		var s = ship()
		if foe.alive and (foe.doors_part >= 0) != doors:
			doors = foe.doors_part >= 0
			qa("his_doors", {"open": doors, "gap": roundi(s.global_position.distance_to(foe.global_position))})
			if doors:
				await wait(1.0)
				await shot("t%d_his_doors" % n)
				if "--qa-front-off" in OS.get_cmdline_user_args():   # its front shield is shot away: another side has to take it
					for k in s.shield_mods.size():
						if s.shield_arc_for(s.global_position - s.global_basis.z * 200.0) == k:
							s.set_module_hp(s.shield_mods[k], 0.0)
							qa("front_off", {"arc": k, "shield": Array(s.shield_arc_hp).map(func(v): return roundi(v))})
							break
		var air := _war_in_air().filter(func(w): return w.target == s.ship_id)
		if not air.is_empty() and not up:
			up = true
			born = now_s()
			told = -1.0
			said = ""
			pics = {}
			hull0 = s.health_fraction()
			qa("comes", {"gap": roundi(s.global_position.distance_to(air[0].at)), "shield": Array(s.shield_arc_hp).map(func(v): return roundi(v))})
		if up:
			var words := str(ctl()._incoming.text) if ctl()._incoming.visible else ""
			var key_words := words.replace("\n", " / ")
			if key_words.contains("ANTIMATTER") and told < 0.0:
				told = now_s()
			if key_words.contains("ANTIMATTER") and key_words.get_slice(" / ", 1) != said:
				said = key_words.get_slice(" / ", 1)
				qa("order", {"after": snappedf(now_s() - born, 0.1), "text": key_words})
			for m in [0.6, 2.5, 5.0, 8.0]:
				if now_s() - born > m and not air.is_empty() and not pics.has(m):
					pics[m] = true
					await shot("t%d_%s" % [n, str(m).replace(".", "p")])
			if air.is_empty():
				up = false
				qa("arrived", {"flew_s": snappedf(now_s() - born, 0.1), "told_after": snappedf(told - born, 0.1) if told >= 0.0 else -1.0, "end": Warhead.last_end, "hull": [snappedf(hull0, 0.01), snappedf(s.health_fraction(), 0.01)], "shield": Array(s.shield_arc_hp).map(func(v): return roundi(v))})
				await shot("t%d_arrived" % n)
				await wait(1.0)
				await shot("t%d_after" % n)
				n += 1
				if n >= int(_qa_opt("n", "2")):
					break
				continue
		if how == "jump" and (doors or up) and not pics.has("jump"):   # SPACE as the key row says: clear of the fight
			pics["jump"] = true
			key(KEY_SPACE, true)
			await wait(1.0)
			key(KEY_SPACE, false)
			qa("jump", {"charge": snappedf(s.jump_charge, 0.1), "gap": roundi(s.global_position.distance_to(foe.global_position))})
			await wait(1.0)
			await shot("t%d_jump" % n)
		if (how == "close" and (doors or up) or how == "near") and foe.alive:   # in under its reach while the doors stand open
			if ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
			steer_to(foe.global_position)
			var gap: float = s.global_position.distance_to(foe.global_position)
			key(KEY_W, gap > 110.0)
			key(KEY_SHIFT, gap > 200.0)
			if now_s() - float(pics.get("say", -9.0)) > 1.0:
				pics["say"] = now_s()
				qa("in", {"gap": roundi(gap), "his": Warhead.tile_word(foe, foe.types.find(Warhead.LAUNCHER)), "plate": str(ctl()._incoming.text).replace("\n", " / ") if ctl()._incoming.visible else ""})
			if gap < 150.0 and not pics.has("in"):
				pics["in"] = true
				await shot("close_in")
		elif up and told >= 0.0 and now_s() - told > react and how == "order":
			if ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
			key(KEY_W, false)
			if not air.is_empty():
				if "--qa-front-off" in OS.get_cmdline_user_args():   # show it the side: a quarter turn from it
					var way: Vector3 = air[0].at - s.global_position
					var right_works: bool = s.shield_arc_for(s.global_position + s.global_basis.x * 200.0) >= 0
					steer_to(s.global_position + (s.global_basis.y.cross(way) if right_works else way.cross(s.global_basis.y)))
				else:
					steer_to(air[0].at)
				if said.contains("shoot") and s.seat_full_charge("helm") >= 1.0:
					await click(MOUSE_BUTTON_LEFT)
		else:   # my own fight
			if not ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
			elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0 and not "--qa-hold-fire" in OS.get_cmdline_user_args():
				await click(MOUSE_BUTTON_LEFT)
		await get_tree().physics_frame
		await tick("wartarget")
	qa("wartarget_end", {"do": how, "came": n, "secs": roundi(now_s() - t0), "me_up": alive_on_ship(), "foe_up": is_instance_valid(foe) and foe.alive})
	await shot("wartarget_end")


## Buying one at the dock with J (--galaxy --seed=3 --fabricator --warhead): too
## poor, buy, stop, buy, a minute, switch to it.
func scene_wardock() -> void:
	var e = arena.economy
	var mine: int = multiplayer.get_unique_id()
	var first = ship()
	var b: Node = e.team_bases(first.team)[0]
	var at: Vector3 = b.global_position + (first.global_position - b.global_position).normalized() * (b.radius + 60.0)
	first.global_position += Vector3(0, 900, 0)
	var s: Node = arena.ships[arena.spawn_design(first.team, "Watchtower", at, 0.0, 0, {}, e.sys_of(b))]
	var gun: int = s.types.find(Warhead.LAUNCHER)
	arena._put_in_seat(mine, s.ship_id, s.seat_of[gun])
	arena._sync_crew(arena.crew)
	var says := func(what: String):
		qa(what, {"lines": WarheadDock.lines(s, s.seat_of[gun], e.war.snapshot(), e.team_refined(s.team)), "store": e.team_refined(s.team), "order": e.war.orders.duplicate(true), "loaded": Warhead.loaded(s, gun), "armed": Warhead.armed(s, gun)})
		await shot(what)
	e.set_materials(b, {"ferrite": 60, "volatiles": 20})
	await wait(3.0)
	await says.call("d1_poor")
	await tap(Keybinds.key("shells"))
	await wait(1.5)
	await says.call("d2_poor_j")
	e.set_materials(b, {"ferrite": 1500, "volatiles": 400})
	await wait(2.0)
	await says.call("d3_offer")
	await tap(Keybinds.key("shells"))
	await wait(2.0)
	await says.call("d4_bought")
	await tap(Keybinds.key("shells"))
	await wait(2.0)
	await says.call("d5_stopped")
	await tap(Keybinds.key("shells"))
	var t0 := now_s()
	while now_s() - t0 < 80.0 and not Warhead.loaded(s, gun):
		if e.war.orders.is_empty() and not Warhead.loaded(s, gun):
			qa("order_gone", {"secs": snappedf(now_s() - t0, 0.1), "docked": e.docked_base(s) != null, "yards": b.count_alive("yard"), "fits": Warhead.fits(s, gun), "gap": roundi(s.global_position.distance_to(b.global_position)), "reach": roundi(b.radius), "v": snappedf(s.velocity.length(), 0.1), "hull": s.health_fraction(), "note": str(ctl()._notice.text) if "_notice" in ctl() else ""})
			await shot("order_gone")
			break
		await get_tree().physics_frame
		await tick("wardock")
	qa("d_wait", {"secs": snappedf(now_s() - t0, 0.1)})
	await wait(1.0)
	await says.call("d6_loaded")
	await tap(Keybinds.key("shells"))
	await wait(1.0)
	await says.call("d7_switched")
	await tap(Keybinds.key("shells"))
	await wait(1.0)
	await says.call("d8_switched_back")


## At the gun (--warhead-gunner): the target slips in under 150 m while the
## doors stand open, stays 4 s, goes out again; the second time J closes the doors.
func scene_warclose() -> void:
	var foe = _foe_ship()
	var s = ship()
	var part: int = s.types.find(Warhead.LAUNCHER)
	while not Warhead.loaded(s, part) or me().get("seat", "") != s.seat_of[part]:
		await wait(0.2)
	for turn in 2:
		if not Warhead.armed(s, part):
			await tap(Keybinds.key("shells"))
		var t0 := now_s()
		while s.doors_part < 0 and now_s() - t0 < 60.0:
			if s.target_id != foe.ship_id:
				await tap(KEY_T)
			var local: Vector3 = s.global_basis.inverse() * (foe.global_position - s.global_position).normalized()
			ctl()._aim_yaw = atan2(-local.x, -local.z)
			ctl()._aim_pitch = asin(clampf(local.y, -1.0, 1.0))
			await click_here(MOUSE_BUTTON_LEFT)
			await wait(0.2)
		qa("doors", {"word": Warhead.tile_word(s, part), "open": s.doors_part >= 0})
		await wait(1.5)
		var dir: Vector3 = (foe.global_position - s.global_position).normalized()
		for k in 5:
			foe.global_position = s.global_position + dir * 125.0
			foe.velocity = s.velocity
			await wait(0.8)
			qa("near", {"word": Warhead.tile_word(s, part), "gap": roundi(foe.global_position.distance_to(s.global_position)), "open": s.doors_part >= 0})
			if k == 2:
				await shot("near%d" % turn)
		if turn == 0:
			await tap(Keybinds.key("shells"))
			await wait(1.0)
			qa("j_closes", {"word": Warhead.tile_word(s, part), "open": s.doors_part >= 0, "loaded": Warhead.loaded(s, part)})
			await shot("j_closes")
		foe.global_position = s.global_position + dir * 420.0
		if turn == 1:
			for k in 8:
				await wait(0.7)
				qa("far", {"word": Warhead.tile_word(s, part), "open": s.doors_part >= 0, "loaded": Warhead.loaded(s, part)})
			await shot("far")
		await wait(3.0)


## The warhead's target, five ways (vision's test, 24 Dec): shields up, I do what
## the plate says, --qa-react=S after it says it, and nothing else. --qa-do= how I
## fly when it comes: at (free, W held at him), flank (locked on, my side to him),
## away (free, W held, my stern to him), fight (locked on, D held round him),
## still (free, side on, nothing held).
func scene_warplate() -> void:
	var how := _qa_opt("do", "at")
	var react := float(_qa_opt("react", "0.8"))
	var t0 := now_s()
	var foe = _foe_ship()
	var said := ""
	var said_at := 0.0
	var began := -1.0
	var hull0 := 1.0
	var sh0 := []
	var flown := false
	var orders := []
	var did := {}
	var pics := {}
	var trace := []
	var trace_f := -1
	# Drawn shots move by at most 0.25 s a frame (combat_arena._process): slower
	# than 4 pictures a second they fall behind the real ones, and so does the plate.
	Engine.max_physics_steps_per_frame = 9
	var turns := {"[HOLD A]": KEY_A, "[HOLD D]": KEY_D}
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and is_instance_valid(foe) and foe.alive:
		var s = ship()
		var way: Vector3 = foe.global_position - s.global_position
		var side: Vector3 = way.cross(s.global_basis.y)
		if side.dot(-s.global_basis.z) < 0.0:
			side = -side
		var air := _war_in_air().filter(func(w): return w.target == s.ship_id)
		var words: String = str(ctl()._incoming.text) if ctl()._incoming.visible else ""
		var line := words.get_slice("\n", 1) if words.contains("ANTIMATTER") else ""
		if line != "" and began < 0.0:
			began = now_s()
			hull0 = s.health_fraction()
			sh0 = Array(s.shield_arc_hp).map(func(v): return roundi(v))
			qa("plate_up", {"doors": air.is_empty(), "gap": roundi(way.length()), "nose_off": roundi(nose_to_deg(way)), "shield": sh0, "hull": snappedf(hull0, 0.01), "text": words.replace("\n", " / ")})
		if line != said:
			if line != "" and line.contains("the mark") and said.contains("the mark"):
				said_at -= 9.0   # the hand is on the mark already: no new thought
			else:
				said_at = now_s()
			if line != "":
				orders.append([snappedf(now_s() - began, 0.1), line, words.get_slice("\n", 0).trim_prefix("ANTIMATTER WARHEAD").strip_edges()])
				if pics.size() < 9:
					pics[pics.size()] = true
					await shot("w%d" % pics.size())
			said = line
			for k in turns.values():
				key(k, false)
		var obey := line != "" and now_s() - said_at > react
		if not air.is_empty():
			flown = true
			if words != "" and WarheadWarn.active and trace_f != Engine.get_process_frames():   # the count, the moment it was worked out
				trace_f = Engine.get_process_frames()
				trace.append([snappedf(now_s(), 0.1), snappedf(WarheadWarn.secs, 0.1), words.get_slice("\n", 0).get_slice("   ", 1), roundi(float((air[0].at as Vector3).distance_to(s.global_position))), Array(s.shield_arc_hp).map(func(v): return roundi(v)), roundi(nose_to_deg(air[0].at - s.global_position)),
					roundi(nose_to_deg(WarheadWarn.plan.nose)) if WarheadWarn.plan.has("nose") else -1, roundi(rad_to_deg((WarheadWarn.plan.nose as Vector3).signed_angle_to(foe.global_position - s.global_position, s.global_basis.y))) if WarheadWarn.plan.has("nose") else -1])
		if obey:
			var pressed := false
			for w: String in turns:
				if line.begins_with(w):
					pressed = true
					did[w] = true
					key(turns[w], true)
			if (line.contains("nose to the mark") or line.contains("nose on the mark")) and WarheadWarn.plan.has("nose"):
				pressed = true
				did["mouse"] = true
				steer_to(s.global_position + (WarheadWarn.plan.nose as Vector3) * 2000.0)
			elif line.begins_with("[P]") and not did.has(line):
				did[line] = true
				for q in maxi(1, line.trim_prefix("[P]").strip_edges().to_int()):
					await tap(KEY_P)
					await wait(0.25)
			elif line.contains("shoot it down") and not air.is_empty():
				pressed = true
				did["shoot"] = true
				steer_to(air[0].at)
				if s.seat_full_charge("helm") >= 1.0:
					await click(MOUSE_BUTTON_LEFT)
			if (not pressed or "--qa-hand-off" in OS.get_cmdline_user_args()) and ctl().get("_stick_px") != null and not ctl().pilot_locked():
				steer_to(s.global_position - s.global_basis.z * 2000.0)   # hand off the mouse: the nose stays
		elif line == "" or not obey:   # my own flight until the hand answers
			match how:
				"at":
					steer_to(foe.global_position)
				"away":
					steer_to(s.global_position - way if now_s() - t0 > 20.0 else foe.global_position)
				"still":
					steer_to(s.global_position + side)
				"flank":
					if not ctl().pilot_locked():
						steer_to(foe.global_position)
						if nose_to_deg(way) < 6.0:
							await click(MOUSE_BUTTON_RIGHT)
							await wait(0.3)
					else:
						steer_to(s.global_position + side)
				"fight":
					if not ctl().pilot_locked():
						steer_to(foe.global_position)
						if nose_to_deg(way) < 6.0:
							await click(MOUSE_BUTTON_RIGHT)
							await wait(0.3)
			if line == "":
				key(KEY_D, how == "fight")
		key(KEY_W, how in ["at", "away"] and way.length() > 250.0)
		if flown and air.is_empty():
			var late := s.health_fraction() as float
			var sh1 := Array(s.shield_arc_hp).map(func(v): return roundi(v))
			await wait(0.6)
			qa("struck", {"do": how, "ship": s.display_name(), "end": Warhead.last_end, "plate_s": snappedf(now_s() - began - 0.6, 0.1), "hull": [snappedf(hull0, 0.01), snappedf(late, 0.01), snappedf(ship().health_fraction(), 0.01) if ship() != null else 0.0],
				"shield": [sh0, sh1], "orders": orders, "did": did.keys(), "alive": alive_on_ship(), "gap": roundi(way.length()), "struck_at": snappedf(now_s() - 0.6, 0.1), "count": trace})
			await shot("struck")
			break
		await get_tree().physics_frame
		await tick("warplate")
	qa("warplate_end", {"do": how, "alive": alive_on_ship(), "foe": is_instance_valid(foe) and foe.alive, "flown": flown, "orders": orders})
	await shot("end")


func nose_to_deg(way: Vector3) -> float:
	return rad_to_deg((-ship().global_basis.z).angle_to(way))


## A real match from the seat of the one attacked (--galaxy --bot-teams
## --bots-buy-boarders=first): a warship of mine waits --qa-out=M (3500) metres
## outside the enemy's Outpost, where its new warships come out, locks on, shoots,
## and answers a boarder as a person would. Nothing is mended and nothing staged but the place
## I start from; a lost ship is replaced by the same one, 30 s later.
func scene_realboard() -> void:
	var react := float(_qa_opt("react", "1.5"))
	var out_m := float(_qa_opt("out", "3500"))
	var team: int = me().get("team", 0)
	var eb = _base_of((team + 1) % 2)
	var es: int = eb.system
	var gx = arena.galaxy
	var side: Vector3 = (gx.jump_point(es, gx.system(es).links[0]) - eb.global_position).normalized()
	var post: Vector3 = eb.global_position + side * (eb.radius + out_m)
	var t0 := now_s()
	var ships_lost := 0
	var near := [false]
	if "--qa-fast" in OS.get_cmdline_user_args():   # almost nothing drawn while nobody is near
		get_tree().process_frame.connect(func(): RenderingServer.render_loop_enabled = near[0] or Engine.get_process_frames() % 30 == 0)
	var visits := []
	var fights := {}
	var level := -1
	var told := -99.0
	var gifts := Array(_qa_opt("give", "").split(",", false))   # --qa-give=Wasp,Ranger,Wasp: what their yard would have built by then; one every 200 s
	var gift_at := now_s() + 25.0
	var airless := 0
	if gifts:
		BotBoard.FIRST = 0.0   # as if the match were ten minutes old
		Net.settings["bot_patrol_minute"] = 0.0
	while now_s() - t0 < qa_secs:
		if ship() == null or not ship().alive or float(me().get("dead", 0.0)) > 0.0 or ship().system != es:
			await wait(3.0 if ships_lost == 0 and visits.is_empty() and fights.is_empty() else 30.0)
			while float(me().get("dead", 0.0)) > 0.0:
				await wait(1.0)
			var nid: int = arena.spawn_design(team, _qa_opt("ship", "Ranger"), post, atan2(side.x, side.z) + PI, 0, DesignLib.get_design(_qa_opt("ship", "Ranger")), es)
			await wait(1.0)
			stock_ship(arena.ships[nid])
			arena._put_in_seat(multiplayer.get_unique_id(), nid, "helm")
			arena._sync_crew.rpc(arena.crew)
			await wait(1.0)
			qa("my_ship", {"clock": roundi(arena.match_rules.clock), "seat": me().get("seat", "")})
		var s = ship()
		var visit := {}
		var ids := []
		var up := false
		while is_instance_valid(s) and s.alive and float(me().get("dead", 0.0)) <= 0.0 and now_s() - t0 < qa_secs:
			if gifts and now_s() > gift_at:
				gift_at = now_s() + 200.0
				var g: String = gifts.pop_front()
				var gid: int = arena.spawn_design(eb.team, g, eb.global_position + side * (eb.radius + 250.0), atan2(side.x, side.z) + PI, 0, DesignLib.get_design(g), es)
				arena.ships[gid].set_meta("lab_crew", "hostile")
				arena.economy.parked.erase(gid)
				stock_ship(arena.ships[gid])
				qa("their_yard", {"ship": g, "clock": roundi(arena.match_rules.clock)})
			var foe = null
			for o in arena.ships.values():
				if o.alive and o.team != team and o.system == es and not o.design.get("base", false) and o.global_position.distance_to(s.global_position) < 5000.0 \
						and (foe == null or o.global_position.distance_to(s.global_position) < foe.global_position.distance_to(s.global_position)):
					foe = o
			near[0] = not visit.is_empty() or foe != null and foe.global_position.distance_to(s.global_position) < 1200.0
			var now_level: int = Skill.level(me(), "station")
			if now_level != level:
				level = now_level
				qa("station", {"level": level, "points": me().get("skill", {}).get("station", []), "clock": roundi(arena.match_rules.clock)})
			if now_s() - told > 20.0:
				told = now_s()
				qa("watch", {"clock": roundi(arena.match_rules.clock), "hull": snappedf(s.health_fraction(), 0.01), "foe": foe.display_name() if foe else "", "m": roundi(foe.global_position.distance_to(s.global_position)) if foe else -1, "locked": ctl().pilot_locked(),
					"theirs": arena.ships.values().filter(func(o): return o.alive and o.team != team and not o.design.get("base", false)).map(func(o): return o.display_name())})
			if foe != null and not fights.has(foe.ship_id) and foe.global_position.distance_to(s.global_position) < 700.0:
				fights[foe.ship_id] = foe.display_name()
				qa("fight", {"with": foe.display_name(), "clock": roundi(arena.match_rules.clock)})
			ids = arena.crew.keys().filter(func(p): return arena.crew[p].has("bot") and arena.crew[p].team != team and int(arena.crew[p].get("walk", 0)) == s.ship_id and float(arena.crew[p].get("dead", 0.0)) <= 0.0)
			if visit.is_empty() and not ids.is_empty():
				visit = {"clock": roundi(arena.match_rules.clock), "from": now_s(), "hull": snappedf(s.health_fraction(), 0.01), "hp": roundi(float(me().get("hp", 100.0))), "big": str(ctl()._incoming.text), "clicks": 0}
				qa("landed", visit.duplicate())
				await shot("real_landed")
			if not visit.is_empty() and ids.is_empty():
				key(KEY_W, false)
				key(KEY_R, false)
				if up:
					await go_sit("helm")
				visit.gone_after = snappedf(now_s() - visit.from, 0.1)
				visit.hull_after = snappedf(s.health_fraction(), 0.01)
				visit.hp_after = roundi(float(me().get("hp", 0.0)))
				visit.up = up
				visits.append(visit)
				qa("visit", visit)
				await shot("real_over")
				visit = {}
				up = false
				continue
			if visit.is_empty() or now_s() - visit.from < react:   # my own work
				if me().get("seat", "") == "helm" and Interior.room_air(s, s.types.find("helm")) < 25.0:   # THIS ROOM: NO AIR, F: does as told, seals and puts out for a while
					airless += 1
					qa("no_air", {"clock": roundi(arena.match_rules.clock), "hp": roundi(float(me().get("hp", 0.0)))})
					await phase_crew(20.0)
				elif me().get("seat", "") != "helm":
					await go_sit("helm")
				elif foe == null or foe.global_position.distance_to(s.global_position) > 1000.0:
					if ctl().pilot_locked():
						await click(MOUSE_BUTTON_RIGHT)
					elif foe != null and foe.global_position.distance_to(eb.global_position) > eb.radius + 2200.0:   # out of its Outpost's guns: go for it
						steer_to(foe.global_position)
						key(KEY_W, nose_to(foe) < 30.0)
				else:
					key(KEY_W, false)
					if not ctl().pilot_locked():
						steer_to(foe.global_position)
						if nose_to(foe) < 12.0:
							await click(MOUSE_BUTTON_RIGHT)
					elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
						await click(MOUSE_BUTTON_LEFT)
				await get_tree().physics_frame
				await tick("realboard")
				continue
			if not up:
				up = true
				key(KEY_W, false)
				await tap(Keybinds.key("man"))
				await wait(0.5)
				continue
			if walk_ship() != s or not arena.avatar_pos.has(ids[0]):
				await get_tree().physics_frame
				continue
			await _hunt_step(s, ids[0], visit)
			await tick("realboard")
		key(KEY_W, false)
		key(KEY_R, false)
		if not is_instance_valid(s) or not s.alive or float(me().get("dead", 0.0)) > 0.0:
			ships_lost += 1
			var why := {"clock": roundi(arena.match_rules.clock), "boarder_aboard": not visit.is_empty(), "i_died_first": is_instance_valid(s) and s.alive}
			if not visit.is_empty():
				why.after_landing = snappedf(now_s() - visit.from, 0.1)
				visit.lost = true
				visits.append(visit)
			qa("lost", why)
			await shot("real_lost")
	qa("realboard_end", {"clock": roundi(arena.match_rules.clock), "fights": fights.values(), "visits": visits, "ships_lost": ships_lost, "airless": airless, "level": level})
	await shot("real_end")


func nose_to(o: Node3D) -> float:
	return rad_to_deg((-ship().global_basis.z).angle_to(o.global_position - ship().global_position))


## One step of going for boarder `id` aboard s: walk towards it, or aim and click.
func _hunt_step(s: Node, id: int, visit: Dictionary) -> void:
	var it: Vector3 = arena.avatar_pos[id][1]
	var here: Vector3 = ctl()._walk_pos
	if it.distance_to(here) < Defs.PISTOL_RANGE and Interior.line_of_sight(s, here, it):
		key(KEY_W, false)
		key(KEY_R, false)
		if not visit.has("faced"):
			visit.faced = snappedf(now_s() - visit.from, 0.1)
			await shot("real_faced")
		var cam: Camera3D = ctl()._camera
		var inv: Basis = s.interior.global_basis.orthonormalized().inverse()
		var to: Vector3 = inv * (s.interior.global_transform * (it + Vector3(0, 0.9, 0)) - cam.global_position)
		var now_f: Vector3 = inv * -cam.global_basis.z
		ctl()._walk_yaw += clampf(angle_difference(atan2(-now_f.x, -now_f.z), atan2(-to.x, -to.z)), -0.5, 0.5)
		ctl()._look_pitch = clampf(ctl()._look_pitch + clampf(asin(to.normalized().y) - asin(now_f.normalized().y), -0.3, 0.3), -1.2, 1.0)
		if now_s() - visit.from > visit.faced + 0.6 and now_s() >= float(visit.get("click_at", 0.0)):
			visit.click_at = now_s() + 0.36
			visit.clicks += 1
			await click_here(MOUSE_BUTTON_LEFT)
		await get_tree().physics_frame
		return
	var way := path_to(s, my_tile(), Interior.tile_of(it))
	if way.size() < 2:
		await wait(0.2)
		return
	var nx: Vector3 = Interior.tile_center(way[1]) - here
	if way[1].y != my_tile().y:
		key(KEY_W, false)
		await walk_to(way[1], 6.0, "to_boarder")
		return
	ctl()._walk_yaw = atan2(-nx.x, -nx.z)
	var shut: bool = Interior.door_blocks(s, my_tile(), way[1])
	key(KEY_W, not shut or it.distance_to(here) > 0.0 and fmod(now_s(), 3.0) < 0.4)
	key(KEY_R, shut and fmod(now_s(), 3.0) >= 0.5)
	await get_tree().physics_frame


## On foot from room to room with the keys (--qa-rooms=clone_cockpit,medbay@off,...;
## states as in room_tour.gd): a look from its door, one from the middle, then E once.
func scene_roomwalk() -> void:
	var tour = load("res://scripts/dev/room_tour.gd").new()
	tour.arena = arena
	var s = ship()
	qa("types", {"ship": s.display_name(), "types": Array(s.types).reduce(func(a, t): return a if t in a else a + [t], [])})
	await tap(Keybinds.key("man"))
	await wait(1.0)
	for r in _qa_opt("rooms", "").split(",", false):
		var type := r.get_slice("@", 0)
		var state := r.get_slice("@", 1) if "@" in r else ""
		var i: int = s.types.find(type)
		if i < 0:
			qa("no_room", {"type": type})
			continue
		var undo := Callable()
		if state in ["battery"]:
			me()["carry"] = 1
		elif state.begins_with("forming"):   # a crewmate died and comes back here, in a fight (the line's own clock runs)
			var c: Dictionary = me().duplicate(true)
			c.merge({"name": "Tom", "ship": 0, "seat": "", "walk": 0, "dead": 60.0, "cool": 1.0, "pick": s.ship_id, "last_ship": s.ship_id, "carry": 0, "item": {}}, true)
			arena.crew[99] = c
			var fight := func(): s.set_meta("foe_hit_t", Defs.game_time())
			get_tree().physics_frame.connect(fight)
			undo = func():
				get_tree().physics_frame.disconnect(fight)
				arena.crew.erase(99)
			await wait(float(state.trim_prefix("forming")))
			qa("forming", Respawn.station_state(arena, s))
		else:
			undo = tour._set_state(s, i, state)
		var goal: Vector3i = Interior.tile_of(tour.spot(s, i))
		var p := path_to(s, my_tile(), goal)
		var tag := r.replace("@", "_").replace(":", "_")
		var cells: Array = s.cells_of(i)
		for k in range(1, p.size()):   # the first step inside, looking in
			if p[k] in cells:
				await walk_to(p[k], 25.0, "door")
				break
		await wait(1.2)
		await shot("%s_door" % tag)
		var ok := await walk_to(goal, 25.0, "room")
		await wait(1.2)
		await shot("%s_in" % tag)
		var had := str([me().get("item", {}), me().get("carry", 0)])
		await tap(Keybinds.key("use"))
		await wait(1.0)
		var got := str([me().get("item", {}), me().get("carry", 0)])
		qa("room", {"room": r, "steps": p.size(), "reached": ok, "e_changed": had != got, "hands": got})
		await shot("%s_after_e" % tag)
		if had != got:
			await tap(Keybinds.key("use"))
			await wait(0.6)
			me()["item"] = {}
		if undo.is_valid():
			undo.call()
	qa("roomwalk_end", {})
	tour.free()


## A cruise by hand through the thickest rocks of a system (--galaxy --lab-start=
## protoplanetary|binary_bh), 8 km in and 8 km out: the nose goes to the far side,
## and when the row says ROCK AHEAD I steer to the freest side I can see, after
## 0.7 s. --qa-blind: I never answer. --qa-ship=Ranger, --qa-n=K sides.
func scene_handcruise() -> void:
	var blind := "--qa-blind" in OS.get_cmdline_user_args()
	var s = ship()
	var sys: int = arena.galaxy.ship_system(s)
	var kind := _qa_opt("ship", "")
	if kind != "":
		var nid: int = arena.spawn_design(s.team, kind, s.global_position + Vector3(0, 300, 0), 0.0, 0, DesignLib.get_design(kind), sys)
		await wait(1.0)
		stock_ship(arena.ships[nid])
		arena._put_in_seat(multiplayer.get_unique_id(), nid, "helm")
		arena._sync_crew.rpc(arena.crew)
		await wait(1.0)
	s = ship()
	var bf = arena.galaxy.belts
	var mid: Vector3 = arena.galaxy.system(sys).offset
	var best := Vector3.ZERO
	var f := {}
	for q in arena.galaxy.system(sys).features:
		if str(q.kind) == "belt" and (f.is_empty() or q.get("disc_ring", false)):
			f = q
	qa("ring", {"system": arena.galaxy.system(sys).get("type", ""), "wide_km": snappedf((float(f.get("radius", 0.0)) - float(f.get("inner", 0.0))) / 1000.0, 0.1), "disc_ring": f.get("disc_ring", false)})
	if f.is_empty():
		return
	var turn := 0.7
	for k in int(_qa_opt("n", "3")):
		s = ship()
		if s == null or not alive_on_ship():
			break
		var from := Vector3.ZERO
		while turn < 30.0:   # a place in the middle of the band, away from its openings
			turn += 0.37
			from = Vector3.FORWARD.rotated(Vector3.UP, turn)
			if range(-7, 8).all(func(d): return bf.in_band(sys, from * (float(f.mid) + d * 1000.0))):
				break
		best = mid + from * float(f.mid)
		from = from.rotated(Vector3.UP, 0.5 * k)
		s.global_position = best + from * 8000.0
		s.velocity = Vector3.ZERO
		s.look_at(best)
		await wait(1.5)
		var goal: Vector3 = best - from * 9000.0
		if "--qa-aim" in OS.get_cmdline_user_args():   # carelessly at a boulder, from --qa-gap metres
			var big: Array = []
			for b in bf.near(sys, best - mid, 1500.0):
				if big.is_empty() or float(b[1]) > float(big[1]):
					big = b
			var at: Vector3 = mid + big[0]
			s.global_position = at + from * (float(big[1]) + s.radius + float(_qa_opt("gap", "1500")))
			s.velocity = Vector3.ZERO
			s.look_at(at)
			goal = at - from * 9000.0
			qa("boulder", {"r": roundi(big[1])})
			await wait(1.0)
		var t0 := now_s()
		var hp0: float = s.health_fraction()
		var notes := []
		var on := -1.0
		var off := 0.0
		var way := Vector3.ZERO
		var slip := []
		var pics := 0
		var slow := 0.0
		var last := now_s()
		while now_s() - t0 < 100.0 and alive_on_ship() and ship() == s and (s.global_position - best).dot(from) > -7500.0:
			var note: bool = s.jump_note == ShipSystems.ROCK_NOTE and s.cruise
			var spd: float = s.velocity.length()
			var nose: Vector3 = -s.global_basis.z
			if note and on < 0.0:
				on = now_s()
				var ahead := INF
				for q in arena.rocks_near(s.global_position, sys):
					var rel: Vector3 = q[0] - s.global_position
					if rel.dot(nose) > 0.0 and (rel - nose * rel.dot(nose)).length() < float(q[1]) + s.radius + 6.0:
						ahead = minf(ahead, rel.length() - float(q[1]) - s.radius)
				notes.append({"at": snappedf(on - t0, 0.1), "mps": roundi(spd), "rock_m": roundi(ahead) if ahead < INF else -1, "km_flown": snappedf(s.global_position.distance_to(best + from * 8000.0) / 1000.0, 0.1)})
				if pics < 3:
					pics += 1
					await shot("note_%d_%d" % [k, pics])
			elif not note and on >= 0.0:
				notes[-1]["held"] = snappedf(now_s() - on, 0.1)
				on = -1.0
				off = now_s()
			if on >= 0.0 and now_s() - on > 0.7 and way == Vector3.ZERO and not blind:   # the freest side in sight
				var top := -1.0
				for a in 8:
					var u: Vector3 = nose.rotated(s.global_basis.z.cross(Vector3.UP).normalized().rotated(nose, TAU * a / 8.0), 0.6)
					var free := 600.0
					for q in arena.rocks_near(s.global_position, sys):
						var rel: Vector3 = q[0] - s.global_position
						if rel.dot(u) > 0.0 and (rel - u * rel.dot(u)).length() < float(q[1]) + s.radius + 10.0:
							free = minf(free, rel.dot(u))
					if free > top:
						top = free
						way = u
			if on < 0.0 and now_s() - off > 1.0:
				way = Vector3.ZERO
			steer_to(goal if way == Vector3.ZERO else s.global_position + way * 2000.0)
			key(KEY_W, true)
			key(KEY_SHIFT, true)
			if spd > 30.0 and way == Vector3.ZERO:
				slip.append(rad_to_deg(nose.angle_to(s.velocity)))
			if spd < 40.0 and now_s() - t0 > 6.0:
				slow += now_s() - last
			last = now_s()
			if now_s() - float(s.get_meta("qa_tr", -9.0)) > 1.0:
				s.set_meta("qa_tr", now_s())
				print("TR %d %.1f v %d off_nose %d to_goal %d km %.1f note '%s'" % [k, now_s() - t0, spd, rad_to_deg(nose.angle_to(s.velocity)) if spd > 1.0 else 0, rad_to_deg(nose.angle_to(goal - s.global_position)), (s.global_position - best).dot(from) / 1000.0, s.jump_note])
			await get_tree().physics_frame
		key(KEY_SHIFT, false)
		key(KEY_W, false)
		slip.sort()
		qa("cruise", {"n": k, "secs": snappedf(now_s() - t0, 0.1), "through": is_instance_valid(s) and s.alive and (s.global_position - best).dot(from) <= -7500.0, "hull_lost": snappedf(hp0 - s.health_fraction(), 0.01) if is_instance_valid(s) else 1.0,
			"slow_secs": snappedf(slow, 0.1), "slip_median": snappedf(slip[slip.size() / 2], 0.1) if slip else -1, "slip_worst_tenth": snappedf(slip[slip.size() * 9 / 10], 0.1) if slip else -1, "notes": notes})
		await shot("cruise_%d" % k)


## A first-timer on foot while bots fly (--qa-do=): they know nothing of the
## ship and do only what the screen says: a key row for the thing the arrow
## named, else the one arrow. Every arrow is an episode: where it led, what it
## cost, what came of it. "nothing" = seconds without arrow or key to press.
func scene_newcomer() -> void:
	var react := float(_qa_opt("react", "0.6"))
	var sit := float(_qa_opt("sit", "20"))
	var ov: Control = ctl()._crew_overlay
	var wh: Control = ctl().walk_hud
	var fix := Keybinds.label("fix").to_upper()
	var use := Keybinds.label("use").to_upper()
	var man := Keybinds.label("man").to_upper()
	await tap(Keybinds.key("man"))
	await wait(0.8)
	var t0 := now_s()
	var said := ""        # the arrow followed now
	var ep := {}
	var eps := []
	var idle := 0.0
	var idle_from := -1.0
	var pics := {}
	var led := {}         # words -> times
	var close := func(end: String) -> void:
		if ep.is_empty():
			return
		ep.secs = snappedf(now_s() - ep.from, 0.1)
		ep.end = end
		ep.erase("from")
		eps.append(ep.duplicate())
		qa("arrow", ep)
		ep.clear()
	while now_s() - t0 < qa_secs:
		await get_tree().process_frame
		await tick("newcomer")
		var c := me()
		if float(c.get("dead", 0.0)) > 0.0 or c.get("eva", false) or (walk_ship() == null and c.get("seat", "") == ""):
			close.call("dead" if float(c.get("dead", 0.0)) > 0.0 else "outside")
			qa("newcomer_out", {"dead": c.get("dead", 0.0), "eva": c.get("eva", false), "cause": str(c.get("cause", ""))})
			await shot("out")
			break
		if walk_ship() == null:   # in a seat the arrow led to: stay a while, as a newcomer does
			var ts := now_s()
			await shot("seat_" + str(c.get("seat", "")))
			while now_s() - ts < sit and me().get("walk", 0) == 0 and float(me().get("dead", 0.0)) <= 0.0 and wh.air_drawn.is_empty():
				await get_tree().physics_frame
				await tick("newcomer_seat")
			await tap(Keybinds.key("man"))
			await wait(0.8)
			continue
		var s := walk_ship()
		var words: String = ov.job_said
		# The keys on screen, the top one first.
		var rows: Array = wh.rows_drawn.filter(func(r): return r.size() > 2 and r[2] != "").map(func(r): return [str(r[2]).to_upper(), str(r[0])])
		var fresh: bool = not ov.arrow_goal.is_empty() and Engine.get_process_frames() - int(ov.arrow_goal[0]) <= 8
		if words != said:
			if not ep.is_empty():
				close.call("words now: " + words)
			said = words
			if words != "" and fresh:
				led[words] = int(led.get(words, 0)) + 1
				var g: Array = ov.arrow_goal
				ep.assign({"words": words, "from": now_s(), "part": s.types[g[1]] if g[1] >= 0 else "person", "hp": snappedf(s.hp[g[1]] / maxf(s.max_hp[g[1]], 0.1), 0.01) if g[1] >= 0 else -1.0,
					"steps": path_to(s, my_tile(), _goal_tile(s, g)).size() - 1, "did": "", "fight": ShipSystems.in_fight(s, arena), "at": roundi(now_s() - t0)})
				if not pics.has(words) and pics.size() < 24:
					pics[words] = true
					await shot("a%02d" % pics.size())
				await wait(react)
				continue
		# 1. A key that does the arrow's job (or any job, with no arrow).
		var row := []
		for r in rows:
			if (r[0] == "HOLD " + fix or r[0] == "HOLD " + use or r[0] == use or r[0] == man or r[0] == fix) and row.is_empty() \
					and not "this door" in r[1] and not "hatch" in r[1] \
					and not (r[0] == man and (words == "" and led.has(r[1]) or words != "" and not words.begins_with("TO "))) and not ("spray a fire" in r[1] and words != "" and not "hold" in words):   # a door is a way, not a job; no seat twice
				row = r
		var g2: Array = ov.arrow_goal
		var there: bool = words == "" or fresh and ( my_tile() == _goal_tile(s, g2) or (g2[2] == null and g2[1] >= 0 and g2[3] == null and Interior.in_reach(s, ctl()._walk_pos, g2[1])) \
			or "hold" in words or "press" in words)
		if there and not row.is_empty() and (words == "" or g2[2] == null):
			if idle_from >= 0.0:
				idle += now_s() - idle_from
				idle_from = -1.0
			var k: Key = Keybinds.key("fix") if row[0].ends_with(fix) else Keybinds.key("use") if row[0].ends_with(use) else Keybinds.key("man")
			if not ep.is_empty():
				ep.did += ("" if ep.did == "" else " | ") + row[0] + " " + row[1].left(60) if not row[1].left(60) in ep.did else ""
			elif not led.has(row[1]):
				led[row[1]] = 1
				qa("row", {"key": row[0], "words": row[1], "at": roundi(now_s() - t0)})
			if row[0].begins_with("HOLD"):
				var tk := now_s()
				key(k, true)
				while now_s() - tk < 9.0 and walk_ship() == s and ov.job_said == words and (now_s() - tk < 0.5 or wh.rows_drawn.any(func(r): return str(r[0]) == row[1])):
					await get_tree().physics_frame
					await tick("newcomer_hold")
				key(k, false)
				if now_s() - tk >= 8.9:
					qa("held_long", {"row": row, "words": words})
					await shot("heldlong")
			else:
				await tap(k)
			await wait(0.3)
			continue
		# 2. The arrow.
		if words != "" and fresh:
			if idle_from >= 0.0:
				idle += now_s() - idle_from
				idle_from = -1.0
			if there:   # arrived and no key: what now?
				if not ep.is_empty() and not ep.has("no_key"):
					ep.no_key = rows
					await shot("nokey%d" % eps.size())
				if g2[2] != null:
					var up: bool = (g2[3].y if g2[3] is Vector3i else s.cells[maxi(g2[1], 0)].y) > my_tile().y
					await walk_to(g2[2] + Vector3i(0, 1 if up else -1, 0), 6.0, "newcomer")
				await wait(0.4)
				if not ep.is_empty() and now_s() - ep.from > 25.0:
					close.call("stood there, nothing to press")
					said = "?"
					await wait(3.0)
				continue
			if not await _step_to(s, _goal_tile(s, g2), words):
				if not ep.is_empty():
					ep.no_way = true
				await wait(0.5)
			continue
		# 3. Nothing says anything.
		if idle_from < 0.0:
			idle_from = now_s()
		elif now_s() - idle_from > 4.0 and not pics.has("idle%d" % eps.size()):
			pics["idle%d" % eps.size()] = true
			qa("nothing_to_do", {"at": roundi(now_s() - t0), "rows": rows, "fight": ShipSystems.in_fight(s, arena), "fires": s.fires.size(), "breaches": s.breaches.size(), "holding": c.get("item", {}).get("kind", ""), "carry": c.get("carry", 0),
				"broken": range(s.types.size()).filter(func(i): return s.hp[i] <= 0.0 and not s.ghost[i] and not s.part_gone(i)).map(func(i): return s.types[i])})
			await shot("idle")
	close.call("end")
	if idle_from >= 0.0:
		idle += now_s() - idle_from
	key(KEY_W, false)
	var alive_s = walk_ship() if walk_ship() != null else ship()
	qa("newcomer_end", {"secs": roundi(now_s() - t0), "nothing": roundi(idle), "arrows": eps.size(), "words": led, "hull": snappedf(alive_s.health_fraction(), 0.01) if alive_s != null else 0.0,
		"foes": _enemies().size(), "hp": roundi(float(me().get("hp", 0.0)))})
	await shot("newcomer_end")


## The tile an arrow sends you to: the ladder on your deck, the place, or a
## tile beside the part it stands on.
func _goal_tile(s: Node, g: Array) -> Vector3i:
	if g[2] != null:
		return g[2]
	if g[3] is Vector3i:
		return g[3]
	if g[3] is Vector3:
		return Interior.tile_of(g[3])
	var ts: Array = reach_tiles(s, g[1])
	return ts[0] if not ts.is_empty() else tile_of_module(s, g[1])


## Walks towards a tile while the arrow says the same; one tile at a time, so
## a new arrow is seen on the way.
func _step_to(s: Node, goal: Vector3i, words: String) -> bool:
	var p := path_to(s, my_tile(), goal)
	if p.size() < 2:
		qa("no_way", {"words": words, "from": str(my_tile()), "to": str(goal)})
		return false
	var next: Vector3i = p[1]
	if next.y != my_tile().y:
		return await walk_to(next, 6.0, "newcomer")
	var t := now_s()
	key(KEY_W, true)
	while now_s() - t < 3.0 and walk_ship() == s and my_tile() != next and ctl()._crew_overlay.job_said == words:
		var to: Vector3 = Interior.tile_center(next) - ctl()._walk_pos
		ctl()._walk_yaw = atan2(-to.x, -to.z)
		await get_tree().physics_frame
		await tick("newcomer")
	if p.size() == 2 or ctl()._crew_overlay.job_said != words:
		key(KEY_W, false)
	if now_s() - t >= 3.0:
		key(KEY_W, false)
		qa("stuck_door", {"words": words, "at": str(my_tile()), "next": str(next)})
		return false
	return true


## Slung by a wandering black hole in a galaxy match: I cruise past it by hand,
## --qa-k= its kill radii beside it, W and SHIFT held.
func scene_slung() -> void:
	var gx = arena.galaxy
	var hole := {}
	var sys := -1
	for i in gx.data.systems.size():
		for f in gx.system(i).get("features", []):
			if str(f.kind) == "wandering_bh" and hole.is_empty():
				hole = f
				sys = i
	if hole.is_empty():
		qa("no_hole", {})
		return
	var k := float(_qa_opt("k", "3.0"))
	var kill := float(hole.kill)
	var at := func() -> Vector3: return gx.to_world(sys, GalaxyG.feature_pos(hole, gx.phenomena.clock() if gx.get("phenomena") != null else 0.0))
	var local: Vector3 = GalaxyG.feature_pos(hole, 0.0)
	var s = await scene_ship(_qa_opt("ship", "Ranger"), sys, local + Vector3(1, 0, 0) * kill * 9.0 + Vector3(0, 0, 1) * kill * k, local)
	stock_ship(s)
	s.global_position = at.call() + Vector3(kill * 9.0, 0, kill * k)
	s.look_at(at.call() + Vector3(0, 0, kill * k))
	await wait(1.0)
	qa("hole", {"kill": roundi(kill), "sys": gx.system(sys).get("type", ""), "from_m": roundi(s.global_position.distance_to(at.call()))})
	var t0 := now_s()
	var was: Array = [1.0, 0.0]
	var slung := -1.0
	key(KEY_W, true)
	key(KEY_SHIFT, true)
	var pics := 0
	while now_s() - t0 < qa_secs and alive_on_ship() and ship() != null and (slung < 0.0 or now_s() - slung < 12.0):
		s = ship()
		var h: Vector3 = at.call()
		var rel: Vector3 = s.global_position - h
		var side: Vector3 = Vector3(-1, 0, 0) if rel.x < 0.0 and rel.length() > kill * 3.0 else rel.cross(Vector3.UP).normalized() * signf(rel.cross(Vector3.UP).dot(s.velocity) + 0.001)
		steer_to(s.global_position + side * 3000.0 + rel.normalized() * (kill * k - rel.length()) * 1.5 if rel.length() < kill * 5.0 else h + Vector3(0, 0, kill * k))
		var now: Array = gx.phenomena.sling(s) if gx.get("phenomena") != null else [1.0, 0.0]
		if float(now[1]) > 0.0 and float(was[1]) <= 0.0:
			slung = now_s()
			qa("slung", {"gain": now[0], "speed": roundi(s.velocity.length()), "k": snappedf(rel.length() / kill, 0.1), "movie_t": snappedf(Engine.get_process_frames() / 20.0, 0.1), "note": str(s.jump_note)})
			await shot("slung")
		was = now
		if int((now_s() - t0) / 6.0) > pics:
			pics += 1
			qa("pass", {"k": snappedf(rel.length() / kill, 0.1), "speed": roundi(s.velocity.length()), "row": str(s.jump_note)})
			await shot("pass")
		await get_tree().physics_frame
		await tick("slung")
	qa("slung_end", {"slung": slung >= 0.0, "alive": alive_on_ship(), "speed": roundi(ship().velocity.length()) if ship() != null else 0})
	await shot("slung_end")


## A throat between two ships that hold each other (--galaxy --system-pick=tangle):
## --qa-do=see (the target goes through before my eyes), far (its mouth lies behind the
## fog), me (I go through), hook (my hook on it), missile (my gunners' missiles in the air).
func scene_throat() -> void:
	var how := _qa_opt("do", "see")
	var gx = arena.galaxy
	var sys := -1
	for sy in gx.data.systems:
		if sy.has("tangle"):
			sys = int(sy.id)
	var ths: Array = gx.system(sys).tangle.throats
	var via := -1
	for i in ths.size():
		if int(ths[i].to) >= 0 and not ths[i].get("exit_only", false) and int(ths[int(ths[i].to)].h) != int(ths[i].h) and via < 0:
			via = i
	var hollow: Dictionary = gx.system(sys).tangle.hollows[int(ths[via].h)]
	var inward: Vector3 = (hollow.pos - ths[via].pos).normalized()
	var mouth: Vector3 = gx.to_world(sys, ths[via].pos)
	var r := float(ths[via].r)
	var back := {"far": 700.0, "me": 330.0}.get(how, 260.0) as float
	var s = await scene_ship(_qa_opt("ship", "Ranger"), sys, ths[via].pos + inward * (r + back), ths[via].pos)
	stock_ship(s)
	var side: Vector3 = inward.cross(Vector3.UP).normalized()
	var foe = arena.ships[arena.spawn_design(1, "Prospector", mouth + inward * (r + (back - (500.0 if how == "far" else 160.0) if how != "me" else 90.0)) + side * 25.0, 0.0, 0, {}, sys)]
	foe.set_meta("no_bots", true)
	await wait(1.0)
	steer_to(foe.global_position)
	await wait(0.5)
	for i in 8:
		if ctl().pilot_locked():
			break
		steer_to(foe.global_position)
		await wait(0.3)
		if i % 2 == 1:
			await click(MOUSE_BUTTON_RIGHT)
			await wait(0.3)
	qa("locked", {"on": ctl().pilot_locked(), "gap": roundi(s.global_position.distance_to(foe.global_position)), "mouth": roundi(s.global_position.distance_to(mouth))})
	if how == "hook":
		ShipSystems.hook_latch(s, "helm", foe, 0, arena)
		await wait(1.0)
		qa("hook", {"on": s.hook_on})
	await shot("locked")
	var t0 := now_s()
	var fly := {}
	var stay: Vector3 = s.global_position
	if how == "missile":
		while now_s() - t0 < 40.0 and fly.is_empty():
			for p in arena._projectiles.values():
				if Defs.WEAPONS.get(p.weapon, {}).has("homing") and int(p.get("target", 0)) == foe.ship_id and float(p.get("age", 0.0)) > 0.6:
					fly = p
			await get_tree().physics_frame
		qa("missile", {"up": not fly.is_empty(), "weapon": fly.get("weapon", "")})
		foe.global_position = mouth + inward * 40.0   # through it while the missile is still on its way
	var from: int = gx._hollow_near(sys, foe.global_position if how != "me" else s.global_position)
	var gone := -1.0
	var notes := {}
	var pics := 0
	t0 = now_s()
	while now_s() - t0 < 60.0 and is_instance_valid(s) and is_instance_valid(foe) and (gone < 0.0 or now_s() - gone < 6.0):
		var who = s if how == "me" else foe
		if how == "far":   # I stay where I am: the lock would follow it to the mouth
			s.global_position = stay
			s.velocity = Vector3.ZERO
		if gone < 0.0:
			who.velocity = (mouth - who.global_position).normalized() * 70.0
			if gx._hollow_near(sys, who.global_position) != from:
				gone = now_s()
				who.velocity = Vector3.ZERO
		var said: String = str(ctl()._notice.text) if ctl()._notice.visible else ""
		if said != "" and not notes.has(said):
			notes[said] = snappedf(now_s() - gone, 0.1) if gone >= 0.0 else -1.0
			qa("notice", {"text": said, "after": notes[said], "locked": ctl().pilot_locked(), "hook": s.hook_on})
			await shot("notice")
		if gone >= 0.0 and int((now_s() - gone) / 1.2) >= pics:
			pics += 1
			qa("after", {"s": snappedf(now_s() - gone, 0.1), "locked": ctl().pilot_locked(), "target": s.target_id, "hook": s.hook_on, "missile": [int(fly.get("target", -1)), str((fly.vel as Vector3).normalized().snappedf(0.01)), roundi((fly.pos as Vector3).distance_to(mouth)), fly in arena._projectiles.values(), snappedf(float(fly.get("age", 0.0)), 0.1)] if not fly.is_empty() else []})
			await shot("after")
		await get_tree().physics_frame
	qa("throat_end", {"do": how, "gone": gone >= 0.0, "notes": notes, "locked": ctl().pilot_locked(), "hook": s.hook_on if is_instance_valid(s) else "?"})


## Nobody in sight in tangled space, a right click, then somebody comes in while the line
## stands: before my nose (first) and behind me (second).
func scene_nolock() -> void:
	var gx = arena.galaxy
	var sys := -1
	for sy in gx.data.systems:
		if sy.has("tangle"):
			sys = int(sy.id)
	var h: Dictionary = gx.system(sys).tangle.hollows[int(_qa_opt("hollow", "0"))]
	qa("hollow", {"r": roundi(float(h.r)), "fog": roundi(Clarity.fog_limit)})
	var side := Vector3(1, 0, 0)
	var s = await scene_ship(_qa_opt("ship", "Ranger"), sys, h.pos - side * 450.0, h.pos)
	stock_ship(s)
	var at: Vector3 = s.global_position
	for turn in ["ahead", "behind"]:
		var ahead: Vector3 = -s.global_basis.z
		var way: Vector3 = ahead if turn == "ahead" else -ahead
		var far: Vector3 = at + ahead * 820.0
		var foe = arena.ships[arena.spawn_design(1, "Dart", far, 0.0, 0, {}, sys)]
		foe.set_meta("no_bots", true)
		var t0 := now_s()
		var clicks := 0
		var step := ""
		var gone := -1.0
		while now_s() - t0 < 14.0:
			var t := now_s() - t0
			s.global_position = at
			s.velocity = Vector3.ZERO
			foe.velocity = Vector3.ZERO
			var d := 820.0 if t < 3.2 else maxf(lerpf(820.0, 135.0, (t - 3.2) / 0.8), 135.0)
			foe.global_position = at + (ahead if d > 700.0 else way) * d
			var said: String = str(ctl()._notice.text) if ctl()._notice.visible and ctl()._notice.modulate.a > 0.05 else ""
			var now := "%s | lock %s" % [said, ctl().pilot_locked()]
			if now != step:
				step = now
				if gone < 0.0 and clicks == 1 and not said.begins_with("No enemy") and t > 3.2:
					gone = t
				qa("nolock", {"turn": turn, "at": snappedf(t, 0.1), "foe": roundi(d), "line": said, "locked": ctl().pilot_locked(), "clicks": clicks})
				await shot("nolock")
			if clicks == 0 and t > 2.0 or clicks == 1 and gone >= 0.0 and t > gone + 1.0:
				clicks += 1
				click(MOUSE_BUTTON_RIGHT)
			await get_tree().physics_frame
		qa("nolock_end", {"turn": turn, "gone": snappedf(gone, 0.1), "locked": ctl().pilot_locked()})
		if ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
		foe.queue_free()
		arena.ships.erase(foe.ship_id)
		await wait(6.0)


## A mining trip as the gunner (crew-line): a bot flies the Prospector from rock to rock, I sit
## at the gun and cut, with the real mouse, holding the button only when the screen offers it.
func scene_cut() -> void:
	var econ = arena.economy
	var base: Node = econ.team_bases(me().get("team", 0))[0]
	var near := Vector3.ZERO
	var least := INF
	for i in econ.rock_info.size():
		if econ.asteroids.minable(i) and econ.same_sys(econ.rock_sys(i), int(base.system)):
			var d: float = arena.rocks[i][0].distance_to(base.global_position)
			if d < least:
				least = d
				near = arena.rocks[i][0]
	var id: int = arena.spawn_ship_at(me().get("team", 0), "Prospector", DesignLib.get_design("Prospector"), near + Vector3(0, 0, 200), 0.0, int(base.system))
	arena.crew[901] = {"team": me().get("team", 0), "ship": 0, "seat": "", "walk": base.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	await wait(0.5)
	arena._put_in_seat(multiplayer.get_unique_id(), id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	await wait(1.0)
	var s = arena.ships[id]
	qa("cut", {"seat": me().get("seat", ""), "at": 0})
	await shot("cut_start")
	var t0 := now_s()
	var last := now_s()
	var sums := {"offered": 0.0, "work": 0.0, "clicks": 0, "turned_deg": 0.0, "rocks": 0, "gaps": 0}
	var rock := -1
	var down := false
	var told := 0.0
	var seen := -1
	var shut := {}
	var aimed := now_s()
	var words := ""
	var bright := _qa_opt("aim", "middle") == "bright"   # hunt the bright pieces, one after the other
	var piece := -1
	var piece_at := 0.0
	var dud := {}   # pieces the sight called blocked: leave them, take another in view
	while now_s() - t0 < qa_secs and is_instance_valid(s) and s.alive and me().get("seat", "") == "gun1":
		var dt := now_s() - last
		last = now_s()
		# A person takes a rock they can see from the gun: above the own deck first.
		var k := -1
		var best := INF
		for i in mini(econ.rock_info.size(), arena.rocks.size()):
			var way: Vector3 = arena.rocks[i][0] - s.global_position
			var gap: float = way.length() - arena.rocks[i][1]
			if gap < EconDefs.MINING_RANGE and econ.rock_info[i].amount > 0.01 and econ.asteroids.minable(i) and econ.same_sys(econ.sys_of(s), econ.rock_sys(i)):
				if now_s() - float(shut.get(i, -99.0)) < 12.0:   # the sight said: blocked, or out of arc
					gap += 1000.0
				if i == rock:
					gap -= 15.0
				if gap < best:
					best = gap
					k = i
		var cue: String = str(ctl()._volley_bar.get("tool_now"))
		var on := cue.contains("cut ore") and _qa_opt("do", "cut") != "idle"
		if on:
			sums.offered += dt
		if bright and piece >= 0 and now_s() - piece_at > 1.5 and not Clarity.gun_bears:
			dud[Vector2i(k, piece)] = now_s()
			piece = -1
			piece_at = now_s()
			sums["duds"] = int(sums.get("duds", 0)) + 1
		if bright and (piece >= 0 or k != rock):
			sums["seen_at"] = now_s()
		if (not bright or now_s() - float(sums.get("seen_at", 0.0)) > 3.0) and k == rock and k >= 0 and now_s() - aimed > 2.5 and not Clarity.gun_bears:
			shut[k] = now_s()
			sums["shut"] = int(sums.get("shut", 0)) + 1
		if Clarity.gun_bears and k >= 0:
			sums["bears"] = float(sums.get("bears", 0.0)) + dt
			sums["bears_cue"] = float(sums.get("bears_cue", 0.0)) + (dt if cue.contains("cut ore") else 0.0)
		if k != rock:
			rock = k
			aimed = now_s()
			sums.rocks += int(k >= 0)
			sums.gaps += int(k < 0)
		var pic := Engine.get_process_frames()   # one move of the hand per picture, else it overshoots
		if k >= 0 and pic != seen:
			seen = pic
			var goal: Vector3 = arena.rocks[k][0]
			if bright:
				var m: Dictionary = econ.asteroids.model(k)
				var from: Vector3 = ctl()._turret_pos(s, "gun1")
				if piece < 0 or piece >= m.pts.size() or m.alive[piece] != 1 or now_s() - piece_at > 12.0 or econ.asteroids.struck(k, from, (econ.asteroids.world_of(k, piece) - from).normalized()) != piece:
					if now_s() - piece_at > 0.5:   # eyes need a moment for the next one
						var had := piece
						piece = -1
						var turn := INF
						var looks: Vector3 = ctl()._aim_dir(s)
						for j in m.pts.size():
							var at: Vector3 = econ.asteroids.world_of(k, j)
							if j != had and now_s() - float(dud.get(Vector2i(k, j), -99.0)) > 8.0 and m.alive[j] == 1 and m.ore[j] == 1 and looks.angle_to(at - from) < turn and econ.asteroids.struck(k, from, (at - from).normalized()) == j:
								turn = looks.angle_to(at - from)
								piece = j
						if piece >= 0:
							sums["pieces"] = int(sums.get("pieces", 0)) + 1
							sums["piece_turn"] = float(sums.get("piece_turn", 0.0)) + rad_to_deg(turn)
						else:
							sums["none_seen"] = int(sums.get("none_seen", 0)) + 1
						piece_at = now_s()
				if piece >= 0:
					goal = econ.asteroids.world_of(k, piece)
			var local: Vector3 = s.global_basis.inverse() * (goal - ctl()._turret_pos(s, "gun1")).normalized()
			var e := InputEventMouseMotion.new()
			var need := Vector2(-wrapf(atan2(-local.x, -local.z) - ctl()._aim_yaw, -PI, PI), -(asin(clampf(local.y, -1.0, 1.0)) - ctl()._aim_pitch))
			if need.length() > (0.012 if bright else 0.12):   # a hand turns only when the rock has left the ring
				e.relative = (need / ctl().AIM_SENS).limit_length(80.0)
				Input.parse_input_event(e)
				sums.turned_deg += roundi(rad_to_deg(minf(need.length(), 80.0 * ctl().AIM_SENS)))
		if on != down:
			down = on
			sums.clicks += int(on)
			var b := InputEventMouseButton.new()
			b.button_index = MOUSE_BUTTON_LEFT
			b.pressed = on
			b.position = get_viewport().get_visible_rect().size / 2.0
			Input.parse_input_event(b)
		if down:
			sums.work += dt
		var line: String = str(ctl().crew_line().text)
		if line.left(14) + str(on) != words:
			words = line.left(14) + str(on)
			qa("cut_line", {"at": roundi(now_s() - t0), "line": line, "cue": cue, "rock": k})
			await shot("cut_line")
		if now_s() - told > 20.0:
			told = now_s()
			var st: Dictionary = econ.stats[me().get("team", 0)]
			qa("cut_sum", {"at": roundi(now_s() - t0), "mined": roundi(float(st.get("mined", 0))), "aboard": roundi(float(st.get("collected", 0))), "sums": sums.duplicate(), "state": s.get_meta("farm_state", "-")})
			await shot("cut")
		await get_tree().physics_frame
	qa("cut_end", {"secs": roundi(now_s() - t0), "sums": sums, "seat": me().get("seat", "")})


## I drift outside when my ship is lost, and it is rebuilt far away (--scenario=1): am I back
## aboard the new one, and what do I read meanwhile?
func scene_rebuilt() -> void:
	var foe = _foe_ship()
	if foe != null:
		foe.set_meta("no_bots", true)
	await tap(Keybinds.key("man"))   # stand up
	await wait(1.0)
	var s := walk_ship()
	var hatch = null
	for k in s.doors:
		if Interior.is_hatch(k) and Interior.walkable(s, Vector3i(k.x, k.y, k.z)):
			hatch = k
			break
	if hatch == null or not await walk_to(Vector3i(hatch.x, hatch.y, hatch.z), 25.0, "to_hatch"):
		qa("rebuilt_end", {"why": "no way to the hatch"})
		return
	await tap(Keybinds.key("use"))
	await wait(1.0)
	key(KEY_W, true)
	await wait(9.0)
	key(KEY_W, false)
	var old: int = s.ship_id
	qa("rebuilt", {"eva": me().get("eva", false), "was": old})
	await shot("out")
	while is_instance_valid(s) and s.alive:
		for i in s.types.size():
			if s.types[i] in Defs.BRAINS and s.hp[i] > 0.0:
				s.damage_module(i, 200.0, 0.0, arena)
		s._check_destroyed(arena)
		await get_tree().physics_frame
	var t0 := now_s()
	var was := ""
	while now_s() - t0 < 60.0:
		var c := me()
		var st := "eva %s dead %s ship %d walk %d seat %s hp %d" % [c.get("eva", false), float(c.get("dead", 0.0)) > 0.0, int(c.get("ship", 0)), int(c.get("walk", 0)), c.get("seat", ""), roundi(float(c.get("hp", 0)) / 25.0)]
		if st != was:
			was = st
			qa("rebuilt", {"s": snappedf(now_s() - t0, 0.1), "st": st})
			await wait(0.6)
			await shot("rebuilt")
		await get_tree().physics_frame
	qa("rebuilt_end", {"st": was})
	await shot("rebuilt_end")


## The enemy's ion pulser or EMP (--enemy-ship=Ionizer | "Stun Ranger"; --all-parts): is
## being switched off or stunned a fight or waiting? --qa-seat=helm|gun1, --qa-do=stay
## (keep to the seat) | work (get up when the seat has nothing to do and something is
## broken) | give (I am the one who shoots them: --my-ship=Ionizer, seat gun1 or helm).
func scene_switched() -> void:
	var seat := _qa_opt("seat", "helm")
	var how := _qa_opt("do", "stay")
	if str(me().get("seat", "")) != seat:
		await go_sit(seat)
	var foe = _foe_ship()
	var t0 := now_s()
	var last := t0
	var idle := 0.0
	var longest := 0.0
	var run := 0.0
	var stun := 0.0
	var off_all := {}
	var was := ""
	var outs := 0
	var stuns := 0
	var shots := 0
	var given := 0
	var pic_at := {}
	var began := 0.0
	var down := false
	var foe_was := ""
	var air := {}
	var fired := {}
	if _qa_opt("aim", "") != "":
		foe.set_meta("dev_aim", _qa_opt("aim", ""))
	if "--qa-tough" in OS.get_cmdline_user_args():   # neither ship is lost: long enough to feel it
		arena.create_tween().set_loops().tween_callback(_prop.bind(foe)).set_delay(0.1)
		var mine = ship()
		arena.create_tween().set_loops().tween_callback(func():
			if is_instance_valid(mine) and mine.alive:
				for i in mine.types.size():
					if mine.types[i] in Defs.BRAINS or Defs.family(mine.types[i]) in ["reactor", "helm"] or mine.seat_of[i] == seat:
						mine.set_module_hp(i, mine.max_hp[i])).set_delay(0.1)
	while now_s() - t0 < qa_secs and alive_on_ship() and is_instance_valid(foe) and foe.alive:
		var s = ship() if ship() != null else walk_ship()
		if s == null or not s.alive:
			break
		var now := now_s()
		var dt := now - last
		last = now
		var guns := range(s.types.size()).filter(func(i): return s.seat_of[i] == seat and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon"))
		var off := range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and ShipSystems.off_secs(s, i) > 0)
		var dazed: bool = float(s.stun.get(seat, 0.0)) > 0.0
		var guns_off: bool = not guns.is_empty() and guns.all(func(i): return i in off)
		var helm_off: bool = seat == "helm" and ShipSystems.brains_working(s) == 0
		var nothing: bool = dazed or (guns_off if seat != "helm" else helm_off)   # a pilot without guns still flies
		for i in off:
			var f := str(Defs.family(s.types[i]))
			off_all[f] = float(off_all.get(f, 0.0)) + dt
		stun += dt if dazed else 0.0
		if nothing:
			idle += dt
			run += dt
			longest = maxf(longest, run)
		else:
			run = 0.0
		var word := "%s%s%s" % ["stunned " if dazed else "", "guns off " if guns_off else "", "helm off" if helm_off else ""]
		if word == "" and not off.is_empty():
			word = "off: " + ", ".join(off.map(func(i): return s.types[i]).slice(0, 4))
		if word != was:
			if word != "" and was == "":
				outs += 1
				pic_at = {}
				began = now
			if dazed and not was.begins_with("stunned"):
				stuns += 1
			was = word
			qa("switched", {"at": snappedf(now - t0, 0.1), "what": word, "secs": off.map(func(i): return ShipSystems.off_secs(s, i)).slice(0, 4), "notice": str(ctl()._notice.text) if ctl()._notice.visible else "", "hull": snappedf(s.health_fraction(), 0.01), "foe": snappedf(foe.health_fraction(), 0.01)})
		if word != "":
			for m in [0.4, 2.5]:
				if now - began >= m and not pic_at.has(m) and outs <= 6:
					pic_at[m] = true
					await shot("off%d_%d" % [outs, int(m * 10)])
		# A person's hands.
		if str(me().get("seat", "")) == "" and me().get("walk", 0) != 0:
			await go_sit(seat)
			continue
		if how == "work" and not dazed and (nothing and run > 0.8 or guns.is_empty()):
			await tap(Keybinds.key("man"))
			await wait(0.4)
			await shot("up")
			var up := now_s()
			var i := nearest_module(s, func(k): return s.hp[k] < s.max_hp[k] * 0.9 and not s.ghost[k])
			if i >= 0:
				await walk_to(tile_of_module(s, i), 6.0, "to_work")
				key(Keybinds.key("fix"), true)
				await wait(2.0)
				await shot("working")
				key(Keybinds.key("fix"), false)
			qa("worked", {"part": s.types[i] if i >= 0 else "-", "secs": snappedf(now_s() - up, 0.1), "gun_back": not guns.all(func(k): return ShipSystems.off_secs(s, k) > 0) if not guns.is_empty() else true})
			await go_sit(seat)
			last = now_s()
			run = 0.0
			continue
		if seat == "helm":
			var gap: float = s.global_position.distance_to(foe.global_position)
			if not ctl().pilot_locked():
				if Engine.get_physics_frames() % 60 == 0:
					await click(MOUSE_BUTTON_RIGHT)
			key(KEY_W, gap > 260.0)
			key(KEY_S, gap < 140.0)
			key(KEY_D, int((now - t0) / 9.0) % 2 == 0)
			key(KEY_A, int((now - t0) / 9.0) % 2 == 1)
			if s.seat_full_charge("helm") >= 1.0 and nose_error() < 12.0 and Engine.get_physics_frames() % 20 == 0:
				await click(MOUSE_BUTTON_LEFT)
				shots += 1
		else:
			if s.target_id != foe.ship_id and Engine.get_physics_frames() % 60 == 0:
				await tap(KEY_T)
			if Engine.get_process_frames() != _steer_frame:
				_steer_frame = Engine.get_process_frames()
				var speed := 400.0
				for i in guns:
					if ShipSystems.off_secs(s, i) == 0:
						speed = float(Defs.WEAPONS[Defs.MODULES[s.types[i]].weapon].get("speed", 400.0))
						break
				var led: Vector3 = foe.global_position + (foe.velocity - s.velocity) * (foe.global_position.distance_to(s.global_position) / maxf(speed, 50.0))   # the ring on the screen
				var local: Vector3 = s.global_basis.inverse() * (led - s.global_position).normalized()
				var e := InputEventMouseMotion.new()
				e.relative = (Vector2(-wrapf(atan2(-local.x, -local.z) - ctl()._aim_yaw, -PI, PI), -(asin(clampf(local.y, -1.0, 1.0)) - ctl()._aim_pitch)) / ctl().AIM_SENS).limit_length(80.0)
				Input.parse_input_event(e)
			if not down:
				down = true
				var b := InputEventMouseButton.new()
				b.button_index = MOUSE_BUTTON_LEFT
				b.pressed = true
				b.position = get_viewport().get_visible_rect().size / 2.0
				Input.parse_input_event(b)
		for id in arena._proj_nodes:
			var q: Node3D = arena._proj_nodes[id]
			if str(q.get_meta("weapon", "")) in ["ion", "emp", "stunner"] and not air.has(id):
				air[id] = true
				var side := ("me " if int(q.get_meta("owner", 0)) == s.ship_id else "foe ") + str(q.get_meta("weapon"))
				fired[side] = int(fired.get(side, 0)) + 1
		var foe_word := "" if foe.stun.is_empty() else "stunned %s " % str(foe.stun.keys())
		var foe_off := range(foe.types.size()).filter(func(i): return foe.hp[i] > 0.0 and ShipSystems.off_secs(foe, i) > 0)
		foe_word += ", ".join(foe_off.map(func(i): return foe.types[i]).slice(0, 5))
		if foe_word != foe_was:
			var fresh := foe_was == ""
			foe_was = foe_word
			qa("foe_off", {"at": snappedf(now - t0, 0.1), "what": foe_word, "fired": fired})
			if fresh and how == "give" and given < 6:
				given += 1
				await shot("foe_off")
		if how == "give":
			var gone := range(foe.types.size()).filter(func(i): return foe.hp[i] > 0.0 and ShipSystems.off_secs(foe, i) > 0)
			if gone.size() > 0 and given == 0 or Engine.get_physics_frames() % 900 == 0:
				given += 1
				qa("gave", {"at": snappedf(now - t0, 0.1), "off": gone.map(func(i): return foe.types[i]).slice(0, 5), "stunned": foe.stun.keys(), "foe": snappedf(foe.health_fraction(), 0.01), "me": snappedf(s.health_fraction(), 0.01)})
				await shot("gave")
		await get_tree().physics_frame
		await tick("switched")
	for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
		key(k, false)
	var secs := now_s() - t0
	for f in off_all:
		off_all[f] = snappedf(off_all[f], 0.1)
	qa("switched_end", {"seat": seat, "do": how, "secs": snappedf(secs, 0.1), "idle": snappedf(idle, 0.1), "idle_share": snappedf(idle / maxf(secs, 0.1), 0.01), "longest": snappedf(longest, 0.1), "stunned_secs": snappedf(stun, 0.1), "stuns": stuns, "outages": outs, "fired": fired, "off_part_secs": off_all, "me_up": alive_on_ship() and ship() != null, "foe_up": is_instance_valid(foe) and foe.alive, "foe": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0})
	await shot("switched_end")


## I fly the Hacker by hand (--my-ship=Hacker --enemy-ship=Ranger --all-parts): lock, choose
## the part to hack with the mouse in the target's plan, throw, switch it on, shoot, and
## fetch batteries when the guns are empty. --qa-parts=cannon,helm,laser in this order.
func scene_hacker() -> void:
	var foe = _foe_ship()
	var want: Array = Array(_qa_opt("parts", "cannon,helm,laser,thruster").split(","))
	var t0 := now_s()
	var last := t0
	var probes := 0
	var dark := 0.0
	var was := ""
	var pics := {}
	var chosen := -1
	var words := ""
	var trips := 0
	var clicks := 0
	while now_s() - t0 < qa_secs and alive_on_ship() and is_instance_valid(foe) and foe.alive:
		if ship() == null:
			if walk_ship() == null:
				break
			await go_sit("helm")
			continue
		var s = ship()
		var dt := now_s() - last
		last = now_s()
		var gap: float = s.global_position.distance_to(foe.global_position)
		if not ctl().pilot_locked():
			if Engine.get_physics_frames() % 60 == 0:
				await click(MOUSE_BUTTON_RIGHT)
			await get_tree().physics_frame
			continue
		# Which part: the next on my list that still works, picked with the mouse.
		if s.target_module < 0 or s.target_module >= foe.hp.size() or foe.hp[s.target_module] <= 0.0:
			chosen = -1
			for w in want:
				for i in foe.types.size():
					if chosen < 0 and foe.hp[i] > 0.0 and Defs.family(foe.types[i]) == w:
						chosen = i
			if chosen >= 0:
				for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
					key(k, false)
				await _pick_part(foe, chosen)
				qa("hk_pick", {"at": snappedf(now_s() - t0, 0.1), "want": foe.types[chosen], "got": foe.types[s.target_module] if s.target_module >= 0 else "none"})
				await shot("pick")
				if s.target_module < 0:   # it did not take: not again for a while
					want.pop_front()
		# What the probe does.
		var state := ""
		var hit_parts := []
		for k in foe.hacks:
			var h: Array = foe.hacks[k]
			hit_parts = h[5].map(func(j): return foe.types[j])
			state = "%s %s" % ["OFF" if h[6] > 0.0 else "on", ",".join(hit_parts)]
			if h[6] > 0.0:
				dark += dt
		if state != was:
			if was == "" and state != "":
				probes += 1
			was = state
			qa("hk_state", {"at": snappedf(now_s() - t0, 0.1), "state": state, "gap": roundi(gap), "foe": snappedf(foe.health_fraction(), 0.01), "me": snappedf(s.health_fraction(), 0.01)})
			if int(pics.get(state.left(3), 0)) < 3:
				pics[state.left(3)] = int(pics.get(state.left(3), 0)) + 1
				await wait(0.3)
				await shot("st_" + ("none" if state == "" else state.left(3).strip_edges()))
		var line := ""
		for g in s.types.size():
			if str(Defs.MODULES[s.types[g]].get("weapon", "")).begins_with("probe"):
				line = "launcher %s charge %.1f" % ["up" if s.hp[g] > 0.0 else "BROKEN", s.charges[g]]
				if s.hp[g] <= 0.0 and not pics.has("broken"):
					pics["broken"] = true
					qa("hk_launcher_lost", {"at": snappedf(now_s() - t0, 0.1), "probes": probes})
					await shot("launcher_lost")
		if line.left(11) != words:
			words = line.left(11)
		# Empty guns: fetch, as the card says.
		var guns := range(s.types.size()).filter(func(i): return s.seat_of[i] == "helm" and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon"))
		var empty: bool = not guns.is_empty() and guns.filter(func(i): return Defs.family(s.types[i]) == "laser").all(func(i): return not Supply.can_fire(s, i))
		if empty and trips < 8:
			trips += 1
			for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
				key(k, false)
			qa("hk_fetch", {"at": snappedf(now_s() - t0, 0.1), "foe": snappedf(foe.health_fraction(), 0.01)})
			await shot("empty")
			await phase_crew(14.0)
			await go_sit("helm")
			last = now_s()
			continue
		key(KEY_W, gap > 150.0)
		key(KEY_S, gap < 90.0)
		key(KEY_D, int((now_s() - t0) / 8.0) % 3 == 0)
		var lasers := guns.filter(func(i): return Defs.family(s.types[i]) == "laser" and Supply.can_fire(s, i))
		var full: bool = not lasers.is_empty() and lasers.all(func(i): return s.charges[i] >= 1.0)   # whoever waits for the launcher shoots every 20 s
		if (full or s.seat_full_charge("helm") >= 1.0) and nose_error() < 10.0 and Engine.get_physics_frames() % 20 == 0:
			clicks += 1
			await click(MOUSE_BUTTON_LEFT)
		await get_tree().physics_frame
		await tick("hacker")
	for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
		key(k, false)
	qa("hacker_end", {"secs": snappedf(now_s() - t0, 0.1), "won": not is_instance_valid(foe) or not foe.alive, "me_up": alive_on_ship(), "me": snappedf(ship().health_fraction(), 0.01) if ship() != null else -1.0, "foe": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0, "probes_landed": probes, "part_off_secs": snappedf(dark, 0.1), "battery_trips": trips, "clicks": clicks})
	await shot("hacker_end")


## ALT, a click on that part in the target's plan, ALT.
func _pick_part(foe: Node, i: int) -> void:
	if "--qa-j" in OS.get_cmdline_user_args():   # the key steps through the systems
		for n in 7:
			if ship() != null and ship().target_module == i:
				return
			await tap(KEY_J)
			await wait(0.5)
			await shot("j")
		return
	if "--qa-chase" in OS.get_cmdline_user_args():   # the plan can only be clicked in this view
		for n in 3:   # AUTO, BATTLE, DUEL, CHASE
			await tap(KEY_F2)
		await wait(0.4)
	await tap(KEY_ALT)
	await wait(0.4)
	var pan: Control = ctl()._tgt_panel
	if pan.visible and pan.modulate.a > 0.1 and pan._ship == foe:
		var at: Vector2 = pan.get_global_transform() * (pan._part_rect(i).get_center() * pan._scale)
		await shot("plan")
		for down in [true, false]:
			var b := InputEventMouseButton.new()
			b.button_index = MOUSE_BUTTON_LEFT
			b.pressed = down
			b.position = get_viewport().get_final_transform() * at
			b.global_position = b.position
			Input.parse_input_event(b)
			await wait(0.2)
	else:
		qa("hk_no_plan", {"visible": pan.visible, "alpha": pan.modulate.a})
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		await tap(KEY_ALT)
	if "--qa-chase" in OS.get_cmdline_user_args():
		for n in 2:
			await tap(KEY_F2)
	await wait(0.3)


## I fly a Bomber up to the enemy and hold K: the charges go off, seen from the helm.
func scene_blow() -> void:
	var foe = _foe_ship()
	var s = ship()
	var t0 := now_s()
	await click(MOUSE_BUTTON_RIGHT)
	while now_s() - t0 < 40.0 and alive_on_ship() and s.global_position.distance_to(foe.global_position) > 45.0:
		key(KEY_W, true)
		await get_tree().physics_frame
	key(KEY_W, false)
	qa("near", {"m": roundi(s.global_position.distance_to(foe.global_position)), "charges": s.count_alive("charge"), "foe": foe.health_fraction()})
	key(KEY_K, true)
	var t1 := now_s()
	await wait(Defs.DETONATE_HOLD * 0.6)
	await shot("held")
	while now_s() - t1 < Defs.DETONATE_HOLD + 3.0 and is_instance_valid(s) and s.count_alive("charge") > 0:
		await get_tree().process_frame
	qa("bang", {"after_s": snappedf(now_s() - t1, 0.01), "frame": Engine.get_frames_drawn()})
	for i in 8:
		await wait(0.12)
		await shot("bang")
	key(KEY_K, false)
	await wait(2.0)
	await shot("after")
	qa("blow_end", {"me_up": alive_on_ship(), "foe": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) else 0.0, "foe_up": is_instance_valid(foe) and foe.alive})


## What waits for a pair of hands aboard: [what, how urgent 2 = now, 1 = soon].
func _jobs(s: Node) -> Array:
	var out := []
	for t in s.fires:
		out.append(["fire", 2])
	for t in s.breaches:
		out.append(["breach", 2])
	var helm_guns := range(s.types.size()).filter(func(i): return s.seat_of[i] == "helm" and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon"))
	if not helm_guns.is_empty() and helm_guns.all(func(i): return not Supply.can_fire(s, i)):
		out.append(["guns empty", 2])
	for i in s.types.size():
		if s.ghost[i] or s.part_gone(i):
			continue
		var fam: String = Defs.family(s.types[i])
		if s.hp[i] <= 0.0 and Interior.walkable(s, s.cells[i]):
			out.append(["broken " + fam, 2 if fam in ["reactor", "core", "helm"] else 1])
		elif s.hp[i] > 0.0 and s.store_max[i] > 0.0 and fam in ["helm", "thruster", "shield"] and s.store[i] <= 0.01:
			out.append(["dry " + fam, 2 if fam == "helm" else 1])
	return out


## One person, every other seat empty (--bots=2: only the enemy has a crew).
## Flies and shoots; gets up when something at hand is worth more than the seat.
## Counts where the time goes and how many jobs wait at once.
func scene_alone() -> void:
	crew_urgent = true
	var duo := _qa_opt("way", "helm") == "duo"
	var galaxy_foes := not _first_foes.is_empty()
	var mate := _m_mate   # a whole match: the friend sits at my gun already
	duo = duo or mate != 0
	if duo and mate == 0:   # host: a friend joins and takes the gun of my ship
		var w0 := wall_s()
		while mate == 0 and wall_s() - w0 < 120.0:
			for q in arena.crew:
				if q != multiplayer.get_unique_id() and BotBoard.person(arena.crew[q]):
					mate = q
			await get_tree().physics_frame
		if mate != 0:
			await wait(1.0)
			arena.crew[mate].team = me().team
			arena._put_in_seat(mate, me().ship, "gun1")
			arena._sync_crew.rpc(arena.crew)
			for sh in [] if galaxy_foes else arena.ships.values():   # what happened while we waited does not count
				for i in sh.types.size():
					if sh.hp[i] < sh.max_hp[i] or sh.ghost[i]:
						sh.set_module_hp(i, sh.max_hp[i])
				if sh.team == me().team:
					sh.global_position = Vector3(0, 0, 350)
				else:
					sh.global_position = Vector3(0, 0, -350)
				sh.velocity = Vector3.ZERO
		qa("al_mate", {"peer": mate, "crew": arena.crew.get(mate, {}).get("seat", "none")})
	var foe = _foe_ship()
	if not _first_foes.is_empty():
		foe = _near_foe(null)
	else:
		_first_foes = arena.ships.values().filter(func(e): return e.team != me().get("team", 0)).map(func(e): return e.ship_id)
	var npc := {"busy_s": 0.0, "pauses": 0, "last": {}, "rockets": 0, "rocket_hits": 0}
	if "--qa-npc" in OS.get_cmdline_user_args():
		for e in arena.ships.values():
			if e.team != me().get("team", 0):
				e.set_meta("npc_hands", true)
	var s = ship()
	var t0 := now_s()
	var spent := {}
	var waiting := {"none": 0.0, "one": 0.0, "two_or_more": 0.0}
	var ups := []
	var clicks := 0
	var named: String = s.display_name() if s != null else ""
	var said := {}
	var hurt_at := {}
	qa("alone", {"ship": named, "foe": foe.display_name() if foe else "none", "crew": arena.crew.size(), "bots_at": range(1).map(func(_i): return arena.drone_seats(s)) if s else []})
	if "--qa-hire" in OS.get_cmdline_user_args():   # one paid crewmate at the big gun
		s.crew_drones = 1
		await wait(0.2)
		qa("al_hired", {"why_not": CrewDrones.give(arena, s, 0, "gun1"), "jobs": s.crew_jobs})
	var mine = s
	if "--qa-dark" in OS.get_cmdline_user_args():   # no pictures: many times faster with --fixed-fps
		RenderingServer.render_loop_enabled = false
	while now_s() - t0 < qa_secs and is_instance_valid(mine) and mine.alive and _near_foe(null) != null and (alive_on_ship() or bool(me().get("eva", false))):
		if is_instance_valid(foe) and foe.alive and foe.team == 8 and foe.types.has("cargo") and MatchRules.is_base(foe) \
				and range(foe.types.size()).all(func(i): return not foe.types[i] in ["cargo", "laser"] or foe.hp[i] <= 0.0):
			qa("al_nest_empty", {"at": snappedf(now_s() - t0, 0.1), "foe": snappedf(foe.health_fraction(), 0.01)})   # its goods float, its guns are gone: nobody shoots on
			break
		if not is_instance_valid(foe) or not foe.alive:
			foe = _near_foe(foe)
			qa("al_next_foe", {"at": snappedf(now_s() - t0, 0.1), "foe": foe.display_name() if foe else "none"})
			continue
		s = ship()
		if s == null:
			if me().get("eva", false):   # thrown out through a hole: back in by the nearest way
				var e0 := now_s()
				qa("al_thrown_out", {"at": snappedf(now_s() - t0, 0.1)})
				await _eva_home(60.0)
				spent["outside"] = float(spent.get("outside", 0.0)) + now_s() - e0
				continue
			if walk_ship() == null:
				break
			await go_sit("helm")
			if ship() == null and walk_ship() != null:   # the seat was not to be had: do what is left to do
				var g0 := now_s()
				await phase_crew(8.0)
				spent["seat refused"] = float(spent.get("seat refused", 0.0)) + now_s() - g0
			continue
		var before := now_s()
		await get_tree().physics_frame
		await tick("alone")
		var dt := now_s() - before
		if not is_instance_valid(s) or not s.alive:
			break
		if not is_instance_valid(foe) or not foe.alive:
			continue
		for e in arena.ships.values():   # the pirate's one person carries: how long do they give me, how often?
			if e.ship_id in _first_foes and e.alive and NpcHands.busy(e) and e.global_position.distance_to(s.global_position) < 700.0:
				npc["busy_s"] += dt
				if int(npc["last"].get(e.ship_id, 0)) != int(e.get_meta("npc_busy")):
					npc["last"][e.ship_id] = int(e.get_meta("npc_busy"))
					npc["pauses"] += 1
					if shots != "" and "--qa-dark" not in OS.get_cmdline_user_args() and npc["pauses"] <= 3:
						qa("al_busy", {"who": e.display_name(), "gap": roundi(e.global_position.distance_to(s.global_position)), "speed": roundi(e.velocity.length())})
						await shot("busy_%d" % npc["pauses"])
						for f in 9:   # three of them after it is back at work
							await wait(1.0)
							if is_instance_valid(e):
								qa("al_busy_t", {"f": f, "busy": NpcHands.busy(e), "speed": roundi(e.velocity.length()), "gap": roundi(e.global_position.distance_to(s.global_position)) if is_instance_valid(s) else -1})
							await shot("busy_%d_%d" % [npc["pauses"], f])
		var gap: float = s.global_position.distance_to(foe.global_position)
		var jobs := _jobs(s)
		waiting["none" if jobs.is_empty() else ("one" if jobs.size() == 1 else "two_or_more")] += dt
		if float(me().get("hp", 100.0)) < 65.0 and (_seat_air() < 40 or s.fires.has(Interior.seat_tile(s, "helm"))):   # the plate says: stand up, you die here
			for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
				key(k, false)
			var o0 := now_s()
			qa("al_no_air", {"air": _seat_air(), "fire": s.fires.has(Interior.seat_tile(s, "helm")), "at": snappedf(now_s() - t0, 0.1), "hp": roundi(float(me().get("hp", 0.0))), "breaches": s.breaches.size()})
			await tap(Keybinds.key("man"))
			await wait(0.8)
			if walk_ship() != null:
				if not s.breaches.is_empty():
					crew_urgent = true
					await phase_crew(8.0)
				if walk_ship() != null and float(me().get("hp", 0.0)) < 80.0:
					await _get_out(s)
				if walk_ship() != null:
					await go_sit("helm")
			spent["out of bad air"] = float(spent.get("out of bad air", 0.0)) + now_s() - o0
			continue
		var now2 := jobs.filter(func(j): return j[1] == 2)
		if duo and arena.crew.has(mate) and float(arena.crew[mate].get("dead", 0.0)) <= 0.0:   # my friend does the rest
			now2 = now2.filter(func(j): return j[0] in ["guns empty", "dry helm", "broken helm"] and arena.crew[mate].get("walk", 0) == 0)
			jobs = now2
		var guns := range(s.types.size()).filter(func(i): return s.seat_of[i] == "helm" and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon"))
		if guns.is_empty() and not said.has("noguns"):
			said["noguns"] = true
			qa("al_no_pilot_gun", {"at": snappedf(now_s() - t0, 0.1)})
			await shot("no_pilot_gun")
		# Up: something urgent, or three things that can wait, but not twice in 6 s.
		if (not now2.is_empty() or jobs.size() >= 3) and now_s() - float(hurt_at.get("up", -99.0)) > 6.0:
			for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
				key(k, false)
			var u := {"at": snappedf(now_s() - t0, 0.1), "why": (now2 if not now2.is_empty() else jobs).map(func(j): return j[0]).slice(0, 4), "gap": roundi(gap), "me": snappedf(s.health_fraction(), 0.01), "foe": snappedf(foe.health_fraction(), 0.01)}
			if ups.size() < 4:
				await shot("up_%d" % ups.size())
			var a0 := now_s()
			if jobs.any(func(j): return j[0] == "guns empty"):
				await _shells(s)
			crew_urgent = not now2.is_empty()
			await phase_crew(16.0)
			if alive_on_ship() and walk_ship() != null:
				await go_sit("helm")
			u["away_s"] = snappedf(now_s() - a0, 0.1)
			if is_instance_valid(s) and is_instance_valid(foe):
				u["gap_after"] = roundi(s.global_position.distance_to(foe.global_position))
				u["me_after"] = snappedf(s.health_fraction(), 0.01) if s.alive else 0.0
				u["left"] = _jobs(s).map(func(j): return j[0]).slice(0, 5) if s.alive else []
			spent["on foot"] = float(spent.get("on foot", 0.0)) + now_s() - a0
			ups.append(u)
			qa("al_up", u)
			hurt_at["up"] = now_s()
			continue
		if _qa_opt("way", "helm") == "gun" and not said.has("gunlost") and ctl().pilot_locked() and gap < s.weapon_reach() * 0.7 and s.seats().has("gun1"):
			for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
				key(k, false)
			var g0 := now_s()
			if await go_sit("gun1"):
				var r := await _gun_alone(foe)
				clicks += int(r.volleys)
				spent["at the gun"] = float(spent.get("at the gun", 0.0)) + now_s() - g0
				r["at"] = snappedf(g0 - t0, 0.1)
				qa("al_gun", r)
				if r.why == "gun lost":
					said["gunlost"] = true
				if alive_on_ship() and is_instance_valid(mine) and mine.alive and is_instance_valid(foe) and foe.alive:
					if r.why == "job":
						await _shells(mine)
						await phase_crew(14.0)
					await go_sit("helm")
			hurt_at["up"] = now_s()
			continue
		if galaxy_foes:   # the hard one of the group: where is it when I first could read its name?
			for e in arena.ships.values():
				if e.ship_id in _first_foes and e.display_name().contains("Mallet"):
					for r in [1500, 1000, 800, 650, 520]:
						if e.global_position.distance_to(s.global_position) < r and not said.has("mal%d" % r):
							said["mal%d" % r] = true
							qa("al_mallet", {"r": r, "s": snappedf(now_s() - t0, 0.1), "gaps": _first_foes.map(func(q): return roundi(arena.ships[q].global_position.distance_to(s.global_position)) if arena.ships.has(q) else -1), "me": snappedf(s.health_fraction(), 0.01)})
							await shot("mallet_%d" % r)
							if r == 1500 and "--qa-sting" in OS.get_cmdline_user_args():   # one hit from far on a waiting shuttle: do they all come?
								arena.ships[_first_foes[1]].damage_module(0, 5.0, 0.0, arena)
								for f in 8:
									await wait(3.0)
									qa("al_stung", {"s": f * 3 + 3, "gaps": _first_foes.map(func(q): return roundi(arena.ships[q].global_position.distance_to(s.global_position)) if arena.ships.has(q) else -1)})
							break
		for r in [2000, 1500, 1200, 1000, 800, 650, 520]:   # what is written over them, and from where on?
			if galaxy_foes and gap < r and not said.has("gap%d" % r):
				said["gap%d" % r] = true
				qa("al_near", {"r": r, "s": snappedf(now_s() - t0, 0.1), "foe": foe.display_name(), "fight": s.last_hit_t if "last_hit_t" in s else -1.0})
				await shot("near_%d" % r)
				break
		if Engine.get_physics_frames() % 900 == 0:
			qa("al_now", {"s": roundi(now_s() - t0), "gap": roundi(gap), "foe": "%s %.2f" % [foe.display_name(), foe.health_fraction()], "lock": arena.ships[s.target_id].display_name() if arena.ships.has(s.target_id) else "none", "me": snappedf(s.health_fraction(), 0.01), "clicks": clicks, "th": range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "thruster").map(func(i): return snappedf(s.store[i] / maxf(s.store_max[i], 0.01), 0.1))})
		if galaxy_foes and ctl().pilot_locked() and s.target_id != foe.ship_id and not s.target_id in _first_foes:   # locked on somebody else (a trader): let go
			await click(MOUSE_BUTTON_RIGHT)
			await wait(0.3)
			continue
		if not ctl().pilot_locked() and not said.has("flee"):
			if galaxy_foes:   # nose to it and closer, till it can be locked
				steer_to(foe.global_position)
				key(KEY_W, gap > 400.0)
			if Engine.get_physics_frames() % 60 == 0 and (not galaxy_foes or gap < 1050.0 and nose_error_to(foe.global_position) < 12.0):
				await click(MOUSE_BUTTON_RIGHT)
			continue
		var reach: float = s.weapon_reach()
		if "--qa-still" in OS.get_cmdline_user_args() and gap < reach:   # the same pilot, but never steers in reach
			for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
				key(k, false)
			if s.seat_full_charge("helm") >= 1.0 and nose_error() < 12.0 and gap < reach * 0.75 and Engine.get_physics_frames() % 20 == 0:
				clicks += 1
				await click(MOUSE_BUTTON_LEFT)
			spent["seat, still"] = float(spent.get("seat, still", 0.0)) + dt
			continue
		key(KEY_W, gap > reach * 0.5)
		key(KEY_S, gap < reach * 0.25)
		var left := int((now_s() - t0) / 9.0) % 2 == 1   # round it, the other way after a while
		# --qa-careful: what INCOMING ... rocket asks for. Boost across its way, the
		# other side at half its flight; between rockets fight on.
		var rk := _rocket_at(s)
		if not rk.is_empty() and not npc["last"].has(rk.id):
			npc["last"][rk.id] = 1
			npc["rockets"] += 1
		if not rk.is_empty() and Engine.get_physics_frames() % 15 == 0:
			qa("al_rk", {"s": snappedf(now_s() - t0, 0.1), "eta": snappedf(rk.eta, 0.1), "d": roundi(rk.d), "v": roundi(rk.v), "mine": roundi(s.velocity.length()), "gap": roundi(gap), "boost": s.shift_boost})
		if "--qa-away" in OS.get_cmdline_user_args():   # nose away and boost for as long as the rocket flies
			key(KEY_SHIFT, not rk.is_empty())
			if not rk.is_empty():
				key(KEY_W, false)
				key(KEY_S, true)
				key(KEY_A, false)
				key(KEY_D, false)
				spent["dodging"] = float(spent.get("dodging", 0.0)) + dt
				continue
		if "--qa-last" in OS.get_cmdline_user_args():   # across at full boost, thrust round once its motor is out
			key(KEY_SHIFT, not rk.is_empty())
			if not rk.is_empty():
				var turn := float(rk.eta) < 1.2
				key(KEY_W, false)
				key(KEY_S, false)
				key(KEY_D, not turn)
				key(KEY_A, turn)
				spent["dodging"] = float(spent.get("dodging", 0.0)) + dt
				continue
		if "--qa-side" in OS.get_cmdline_user_args():   # one way, across, boost, never back
			key(KEY_SHIFT, not rk.is_empty())
			if not rk.is_empty():
				key(KEY_W, false)
				key(KEY_S, false)
				key(KEY_A, false)
				key(KEY_D, true)
				spent["dodging"] = float(spent.get("dodging", 0.0)) + dt
				continue
		if "--qa-careful" in OS.get_cmdline_user_args():
			key(KEY_SHIFT, not rk.is_empty())
			if not rk.is_empty():
				key(KEY_W, true)
				key(KEY_S, false)
				key(KEY_D, float(rk.eta) > 1.5)
				key(KEY_A, float(rk.eta) <= 1.5)
				spent["dodging"] = float(spent.get("dodging", 0.0)) + dt
				continue
		if "--qa-flee" in OS.get_cmdline_user_args() and (said.has("flee") or s.health_fraction() < 0.9 or gap < float(_qa_opt("flee-at", "0")) or said.has("mal%s" % _qa_opt("flee-mallet", "x"))):
			if not said.has("flee"):
				said["flee"] = now_s()
				qa("al_flee", {"at": snappedf(now_s() - t0, 0.1), "gap": roundi(gap), "me": snappedf(s.health_fraction(), 0.01)})
				key(KEY_W, false)
				if not galaxy_foes:
					await tap(KEY_SPACE)
				await wait(0.3)
			if int((now_s() - float(said["flee"])) / 5.0) != int(said.get("flee_n", -1)):
				said["flee_n"] = int((now_s() - float(said["flee"])) / 5.0)
				qa("al_fleeing", {"s": roundi(now_s() - float(said["flee"])), "gap": roundi(gap), "me": snappedf(s.health_fraction(), 0.01), "jump": snappedf(s.jump_charge, 0.01), "note": s.jump_note, "gaps": _first_foes.map(func(q): return roundi(arena.ships[q].global_position.distance_to(s.global_position)) if arena.ships.has(q) else -1), "locked": ctl().pilot_locked(), "speed": roundi(s.velocity.length())})
			if galaxy_foes:   # no quick jump without jump fuel: turn about and run
				if ctl().pilot_locked():
					await click(MOUSE_BUTTON_RIGHT)
					await wait(0.3)
				var big: Node = foe   # away from the one I fear, not from the nearest
				for e in arena.ships.values():
					if e.ship_id in _first_foes and e.display_name().contains("Mallet"):
						big = e
				var off: float = rad_to_deg((-s.global_basis.z).angle_to(big.global_position - s.global_position))
				key(KEY_D, off < 150.0)
				key(KEY_W, true)
				key(KEY_SHIFT, off > 120.0)
				if not said.has("fled") and off > 150.0:
					said["fled"] = true
					await shot("fled")
				foe = _near_foe(null) if Engine.get_physics_frames() % 30 == 0 else foe
				if arena.ships.values().any(func(e): return e.ship_id in _first_foes and e.global_position.distance_to(s.global_position) < 1500.0):
					continue
			if gap > 1500.0:
				qa("al_away", {"s": roundi(now_s() - float(said["flee"])), "me": snappedf(s.health_fraction(), 0.01)})
				break
			continue
		key(KEY_D, not left and gap < reach)
		key(KEY_A, left and gap < reach)
		var state := "seat, out of reach" if gap > reach else ("seat, no gun left" if guns.is_empty() else "seat, shooting")
		spent[state] = float(spent.get(state, 0.0)) + dt
		if s.seat_full_charge("helm") >= 1.0 and nose_error() < 12.0 and gap < reach * 0.75 and Engine.get_physics_frames() % 20 == 0:
			clicks += 1
			await click(MOUSE_BUTTON_LEFT)
	for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
		key(k, false)
	for k in spent:
		spent[k] = roundi(spent[k])
	for k in waiting:
		waiting[k] = roundi(waiting[k])
	var won: bool = _near_foe(null) == null
	qa("alone_end", {"ship": named, "secs": roundi(now_s() - t0), "won": won, "ship_up": is_instance_valid(mine) and mine.alive, "alive": me().get("dead", 0.0) <= 0.0, "me": snappedf(mine.health_fraction(), 0.01) if is_instance_valid(mine) and mine.alive else 0.0, "last_harm": str(mine.get_meta("last_harm", "")) if is_instance_valid(mine) else "",
		"foe": snappedf(foe.health_fraction(), 0.01) if not won and is_instance_valid(foe) and foe.alive else 0.0, "npc": npc, "clicks": clicks, "ups": ups.size(), "spent": spent, "jobs_waiting_while_seated": waiting, "my_id": mine.ship_id if is_instance_valid(mine) else -1, "fired": _afired(), "dealt": _adealt()})
	if shots != "":
		await shot("alone_end")


## Shells and missiles by hand: from the storage room into the empty pilot guns.
func _shells(s: Node) -> void:
	var guns := range(s.types.size()).filter(func(i): return s.seat_of[i] == "helm" and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon") and Supply.kind(s.types[i]) != "energy" and not Supply.can_fire(s, i))
	if guns.is_empty():
		return
	if me().get("seat", "") != "":
		await tap(Keybinds.key("man"))
		await wait(0.8)
	var t0 := now_s()
	var got := false
	var words := []
	if me().get("carry", 0) == 0 and guns.all(func(g): return Supply.ammo_kind(s.types[g]) == "rocket"):
		guns.reverse()
	for c in s.types.size():
		if Defs.family(s.types[c]) != "cargo" or s.hp[c] <= 0.0 or got:
			continue
		for tile in reach_tiles(s, c).slice(0, 3):
			if not await walk_to(tile, 15.0, "to_shells") or not is_instance_valid(s) or walk_ship() == null:
				return
			var a: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
			words.append(str(a.get("text", "nothing")).left(50))
			if a.get("do", "") == "econ_take":
				key(Keybinds.key("use"), true)
				await wait(4.0)
				key(Keybinds.key("use"), false)
				got = true
				break
	if got:
		for g in guns:
			for tile in reach_tiles(s, g).slice(0, 3):
				if not await walk_to(tile, 15.0, "to_gun") or not is_instance_valid(s) or walk_ship() == null:
					return
				var a: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
				words.append("%s store %.2f of %.1f hp %d reach %s: %s" % [s.types[g], s.store[g], s.store_max[g], s.hp[g], Interior.in_reach(s, ctl()._walk_pos, g), str(a.get("text", "nothing"))])
				if a.get("do", "") == "econ_put":
					key(Keybinds.key("use"), true)
					await wait(4.0)
					key(Keybinds.key("use"), false)
					break
	qa("al_shells", {"secs": snappedf(now_s() - t0, 0.1), "got": got, "words": words})


## At the big gun with nobody at the helm: aims with the mouse, leads, fires.
## Ends when the gun is out, dry, out of reach for long, or a job is urgent.
func _gun_alone(foe: Node, seat := "gun1") -> Dictionary:
	var s = ship()
	var t0 := now_s()
	var n := 0
	var foe0: float = foe.health_fraction()
	var away := 0.0
	var shot_at := -9.0
	var why := "over"
	var gap0: float = s.global_position.distance_to(foe.global_position)
	var drawn := -1
	var ticks := 0
	while now_s() - t0 < (90.0 if seat == "gun1" else 15.0):
		await get_tree().physics_frame
		await tick("gun_alone")
		if ship() == null or not s.alive or not is_instance_valid(foe) or not foe.alive:
			break
		var mine := range(s.types.size()).filter(func(i): return ControlLinks.gun_seat(s, i, s.control_guns) == seat and s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("weapon"))
		if mine.is_empty() or mine.all(func(i): return not Supply.can_fire(s, i)):
			why = "gun lost" if mine.is_empty() else "job"
			break
		if seat == "gun1" and now_s() - t0 > 6.0 and _jobs(s).any(func(j): return j[1] == 2 and j[0] != "guns empty"):
			why = "job"
			break
		var turret: Vector3 = ctl()._turret_pos(s, seat)
		var speed: float = Clarity.speed(Defs.WEAPONS[Defs.MODULES[s.types[mine[0]]].weapon])
		var m: int = foe.types.find("helm")
		if m < 0 or foe.hp[m] <= 0.0:
			m = Array(foe.hp).find(Array(foe.hp).max())
		var p: Vector3 = foe.global_transform * foe.cell_pos(m)
		var gap: float = turret.distance_to(p)
		away = away + get_physics_process_delta_time() if gap > s.weapon_reach() else 0.0
		if away > 5.0:
			why = "out of reach"
			break
		if speed > 0.0:
			p += (foe.velocity - s.velocity) * (gap / speed)
		var ld: Vector3 = (s.global_basis.inverse() * (p - turret)).normalized()
		var dy := wrapf(atan2(-ld.x, -ld.z) - ctl()._aim_yaw, -PI, PI)
		var dp: float = asin(clampf(ld.y, -1.0, 1.0)) - ctl()._aim_pitch
		ticks += 1
		if Engine.get_process_frames() != drawn:   # once a picture: what is sent between two pictures arrives in one go
			drawn = Engine.get_process_frames()
			var e := InputEventMouseMotion.new()
			e.relative = Vector2(-dy / ctl().AIM_SENS, -dp / ctl().AIM_SENS).limit_length(8.0 * ticks)
			Input.parse_input_event(e)
			ticks = 0
		if s.seat_full_charge(seat) >= 1.0 and absf(dy) + absf(dp) < 0.03 and now_s() - shot_at > 0.25 and gap < s.weapon_reach():
			n += 1
			shot_at = now_s()
			await click(MOUSE_BUTTON_LEFT)
	return {"why": why, "secs": snappedf(now_s() - t0, 0.1), "volleys": n, "gap": [roundi(gap0), roundi(s.global_position.distance_to(foe.global_position)) if is_instance_valid(s) and is_instance_valid(foe) else -1],
		"foe": [snappedf(foe0, 0.01), snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) and foe.alive else 0.0], "me": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) and s.alive else 0.0}


## The friend at the big gun (joins with --join=127.0.0.1): shoots while
## nothing burns, gets up for what is urgent, comes back.
func scene_mate() -> void:
	crew_urgent = true
	var w0 := wall_s()
	if "--qa-dark" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = false
	while wall_s() - w0 < 120.0 and me().get("seat", "") != "gun1":
		await get_tree().physics_frame
	var t0 := now_s()
	var spent := {"gun": 0.0, "on foot": 0.0}
	var volleys := 0
	var foe = _foe_ship()
	if arena.galaxy != null:   # a sortie: they come to us
		await wait(3.0)
		_first_foes = arena.ships.values().filter(func(e): return e.team == 8 and mine_now() != null and e.global_position.distance_to(mine_now().global_position) < 4000.0).map(func(e): return e.ship_id)
		foe = _near_foe(null)
	else:
		_first_foes = arena.ships.values().filter(func(e): return e.team != me().get("team", 0)).map(func(e): return e.ship_id)
	var mine = ship()
	qa("al_mate_in", {"ship": mine.display_name() if mine else "none", "foe": foe.display_name() if foe else "none"})
	while now_s() - t0 < qa_secs and is_instance_valid(mine) and mine.alive and _near_foe(null) != null and (alive_on_ship() or bool(me().get("eva", false))):
		if not is_instance_valid(foe) or not foe.alive:
			foe = _near_foe(foe)
		var a0 := now_s()
		if me().get("eva", false):
			await _eva_home(60.0)
			continue
		if me().get("seat", "") == "gun1":
			var r := await _gun_alone(foe)
			volleys += int(r.volleys)
			spent.gun += now_s() - a0
			r["at"] = snappedf(a0 - t0, 0.1)
			qa("al_gun", r)
			if r.why == "over":
				continue
			if r.why == "out of reach":
				await wait(1.0)
				continue
			a0 = now_s()
			await _shells(mine)
			await phase_crew(14.0)
			spent["on foot"] += now_s() - a0
		elif walk_ship() != null:
			if _jobs(mine).any(func(j): return j[1] == 2):
				await phase_crew(14.0)
			if walk_ship() != null and not await go_sit("gun1"):
				await phase_crew(6.0)
				await wait(0.5)
			spent["on foot"] += now_s() - a0
		else:
			await wait(0.2)
	if arena.galaxy != null and alive_on_ship():   # the fight is over: help to mend
		await phase_crew(40.0)
	qa("al_mate_end", {"secs": roundi(now_s() - t0), "volleys": volleys, "spent": spent, "up": alive_on_ship()})


## Sits still for 60 s in a fight, then stands still beside the helm for
## --qa-stand=N s: what does the ship do by itself, and when does it stop?
func scene_idle() -> void:
	var s = ship()
	var foe = _foe_ship()
	if "--qa-dark" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = false
	if not ctl().pilot_locked():
		await click(MOUSE_BUTTON_RIGHT)
	var sit := float(_qa_opt("sit", "60"))
	var stand := float(_qa_opt("stand", "90"))
	var t0 := now_s()
	var last := ""
	var next := 0.0
	var up := false
	while now_s() - t0 < sit + stand and is_instance_valid(s) and s.alive and float(me().get("dead", 0.0)) <= 0.0:
		await get_tree().physics_frame
		await tick("idle")
		if "--qa-tough" in OS.get_cmdline_user_args() and Engine.get_physics_frames() % 30 == 0:
			for i in s.types.size():
				if s.hp[i] > 0.0:
					s.hp[i] = s.max_hp[i]
		if not up and now_s() - t0 >= sit:
			up = true
			await tap(Keybinds.key("man"))
			await wait(0.5)
			await shot("stood")
		var off := range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and not s.is_online(i)).map(func(i): return s.types[i])
		var now := JSON.stringify({"off": off, "crew": arena.crew.size(), "seat": me().get("seat", "")})
		if now != last or now_s() - t0 >= next:
			if now != last and next > 0.0:
				await shot("change")
			last = now
			next = now_s() - t0 + 10.0
			var stores := {}
			for i in s.types.size():
				if s.store_max[i] > 0.0:
					stores["%d %s" % [i, s.types[i]]] = snappedf(s.store[i] / s.store_max[i], 0.01)
			var fired := {}
			for k in _afired():
				if str(k).begins_with("%d " % s.ship_id):
					fired[k] = _afired()[k]
			qa("idle", {"at": snappedf(now_s() - t0, 0.1), "state": last, "fired": fired, "stores": stores, "speed": snappedf(s.velocity.length(), 0.1), "gap": roundi(s.global_position.distance_to(foe.global_position)) if is_instance_valid(foe) else -1, "me": snappedf(s.health_fraction(), 0.01), "bar": _all_plates()})
	qa("idle_end", {"at": snappedf(now_s() - t0, 0.1), "ship_up": is_instance_valid(s) and s.alive, "me_up": float(me().get("dead", 0.0)) <= 0.0})


## Every line of text on the screen that names the autopilot, a seat or a bot.
func _all_plates() -> Array:
	var out := []
	for l in get_tree().root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and str(l.text).strip_edges() != "":
			for w in ["AUTOPILOT", "OFF", "BOT", "NO ONE", "EMPTY", "nobody", "back to the helm"]:
				if w in str(l.text) and not out.has(l.text):
					out.append(l.text)
	return out.slice(0, 12)


## Floating outside: flies to the nearest way in with the suit's keys (W A S D,
## up, down), brakes in time, presses USE at the hatch or hole.
func _eva_home(limit: float, only: Node = null) -> void:
	var t0 := now_s()
	var keys := [KEY_W, KEY_S, KEY_A, KEY_D, Keybinds.key("ladder_up"), Keybinds.key("ladder_down")]
	var last := INF
	while me().get("eva", false) and me().get("dead", 0.0) <= 0.0 and now_s() - t0 < limit:
		await get_tree().physics_frame
		var p = ctl()._eva_pos()
		if p == null:
			continue
		var ways: Array = Eva.entries(arena, me().get("team", -1), p, 400.0, arena.my_outside_system())
		if only != null:
			ways = ways.filter(func(w): return w.ship == only)
		if ways.is_empty():
			continue
		var to: Vector3 = ways[0].pos - p
		last = to.length()
		if last < Eva.ENTER_DIST * 0.9:
			for k in keys:
				key(k, false)
			if only != null and only.team != me().get("team", -1):   # somebody else's hatch takes a while
				var f0 := now_s()
				qa("take", {"at_its_hatch_after": snappedf(now_s() - t0, 0.1), "words": _screen_words()})
				await shot("t_its_hatch")
				key(Keybinds.key("use"), true)
				while now_s() - f0 < 16.0 and me().get("eva", false):
					await get_tree().physics_frame
				key(Keybinds.key("use"), false)
				qa("take", {"forcing_s": snappedf(now_s() - f0, 0.1), "in": not me().get("eva", false)})
				continue
			await tap(Keybinds.key("use"))
			await wait(0.4)
			continue
		if only != null:   # round the ship I came out of, not into it
			for o in arena.ships.values():
				if o == only or not o.alive or o.global_position.distance_to(p) > o.radius + 30.0:
					continue
				var way: Vector3 = ways[0].pos - p
				var c: Vector3 = o.global_position - p
				var along := clampf(c.dot(way.normalized()), 0.0, way.length())
				if (way.normalized() * along - c).length() < o.radius * 0.8 and along > 1.0:
					var off := (-c).slide(way.normalized())
					if off.length() < 1.0:
						off = o.global_basis.y
					to = c + off.normalized() * (o.radius + 8.0) if off.length() < o.radius * 0.8 else to
					last = to.length()
		var ev: Dictionary = arena.evas.get(multiplayer.get_unique_id(), {})
		var rel: Vector3 = (ev.get("vel", ways[0].ship.velocity) as Vector3) - ways[0].ship.velocity
		var push: Vector3 = to.normalized() * minf(sqrt(2.0 * Eva.ACCEL * 0.7 * last), 12.0) - rel
		var fs: Node = Eva.frame_ship(arena, p, arena.my_outside_system())
		var frame: Basis = fs.global_basis.orthonormalized() if fs != null else Basis.IDENTITY
		var l: Vector3 = (frame * Basis.from_euler(Vector3(ctl()._look_pitch, ctl()._walk_yaw, 0.0))).inverse() * push
		for x in [[KEY_W, -l.z], [KEY_S, l.z], [KEY_D, l.x], [KEY_A, -l.x], [Keybinds.key("ladder_up"), l.y], [Keybinds.key("ladder_down"), -l.y]]:
			key(x[0], x[1] > 0.5)
	for k in keys:
		key(k, false)
	qa("al_eva_home", {"secs": snappedf(now_s() - t0, 0.1), "in": not me().get("eva", false), "alive": me().get("dead", 0.0) <= 0.0, "last_m": snappedf(last, 0.1)})


## Docked at the own base with materials in the store: the hands come from
## OUTSIDE (xdotool). Prints what the crewmates are told and do.
func scene_crewmate() -> void:
	var e = arena.economy
	var mine: int = multiplayer.get_unique_id()
	var first = ship()
	var b: Node = e.team_bases(first.team)[0]
	var at: Vector3 = b.global_position + (first.global_position - b.global_position).normalized() * (b.radius + 60.0)
	first.global_position += Vector3(0, 900, 0)
	var s: Node = arena.ships[arena.spawn_design(first.team, _qa_opt("ship", "Ranger"), at, 0.0, 0, {}, e.sys_of(b))]
	arena._put_in_seat(mine, s.ship_id, "helm")
	arena._sync_crew(arena.crew)
	e.set_materials(b, {"ferrite": float(_qa_opt("ferrite", "1500")), "volatiles": float(_qa_opt("volatiles", "400"))})
	var last := ""
	while now_s() < qa_secs:
		await get_tree().physics_frame
		await tick("crewmate")
		if not is_instance_valid(s):
			break
		var st := JSON.stringify({"jobs": s.crew_jobs, "hands": s.hand_seats, "walk": s.house_drones.keys().map(func(k): return [k, s.house_drones[k].get("job", "")]), "seat": me().get("seat", ""), "docked": e.docked_base(s) != null, "why": CrewDrones.refusal(s), "store": e.team_refined(s.team), "cost": CrewDrones.cost()})
		if st != last:
			last = st
			qa("mate", {"now": st})


## Dark runs (--qa-dark) draw only for a still.
func shot(tag: String) -> void:
	var dark := shots != "" and not RenderingServer.render_loop_enabled
	if dark:
		RenderingServer.render_loop_enabled = true
		for k in 3:
			await RenderingServer.frame_post_draw
	await super.shot(tag)
	if dark:
		RenderingServer.render_loop_enabled = false


## One person in the big control room of a ship with several guns and nobody
## else aboard: do the linked guns fire, and what does the screen say?
## --qa-design=FILE.json (text layers), else the ship as it is.
func scene_control() -> void:
	var s = ship()
	var foe = _foe_ship()
	var path := _qa_opt("design", "")
	if path != "":
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var layers := {}
		for y in d.layers:
			layers[int(y)] = d.layers[y]
		d.layers = layers
		var at: Vector3 = foe.global_position + Vector3(0, 0, 260)
		s = arena.ships[arena.spawn_design(s.team, d.name, at, 0.0, 0, DesignLib.normalize(d))]
		arena._put_in_seat(multiplayer.get_unique_id(), s.ship_id, "helm")
		arena._sync_crew(arena.crew)
	await wait(1.5)
	await shot("helm")
	qa("control", {"ship": s.display_name(), "seats": s.seats(), "guns": range(s.types.size()).filter(func(i): return Defs.MODULES[s.types[i]].has("weapon")).map(func(i): return [s.types[i], s.seat_of[i]]), "off": range(s.types.size()).filter(func(i): return not s.is_online(i)).map(func(i): return s.types[i])})
	var seat := _qa_opt("seat", "control")
	if not await go_sit(seat):
		return
	if "--qa-pilot" in OS.get_cmdline_user_args():   # somebody at the helm who does nothing
		var pal: Dictionary = me().duplicate(true)
		pal.seat = "helm"
		pal.name = "Friend"
		arena.crew[9999] = pal
		arena._sync_crew(arena.crew)
	await wait(1.5)
	qa("control_seat", {"cp": [s.cp_used, s.cp_supply()], "off": range(s.types.size()).filter(func(i): return not s.is_online(i)).map(func(i): return s.types[i])})
	await shot("seated")
	if "--qa-break" in OS.get_cmdline_user_args():   # one of the big guns is broken
		for i in s.types.size():
			if Defs.MODULES[s.types[i]].has("weapon") and Defs.family(s.types[i]) == "cannon":
				s.damage_module(i, 99999.0, 0.0, arena)
				break
	var clicks := 0
	var t0 := now_s()
	var shots := 0
	while now_s() - t0 < qa_secs and is_instance_valid(s) and s.alive and is_instance_valid(foe) and foe.alive and me().get("seat", "") == seat:
		if target() == null:
			await tap(KEY_T)
		for i in s.types.size():
			if s.hp[i] > 0.0 and "--qa-tough" in OS.get_cmdline_user_args():
				s.hp[i] = s.max_hp[i]
		var r: Dictionary = await _gun_alone(foe, seat)
		clicks += int(r.volleys)
		if shots < 6:
			shots += 1
			await shot("aimed")
		qa("control_fire", {"at": snappedf(now_s() - t0, 0.1), "round": r, "cp": [s.cp_used, s.cp_supply()], "fired": _afired(), "dealt": _adealt()})
		await wait(0.5)
	qa("control_end", {"at": snappedf(now_s() - t0, 0.1), "clicks": clicks, "fired": _afired(), "seat": me().get("seat", ""), "me_up": is_instance_valid(s) and s.alive, "foe_up": is_instance_valid(foe) and foe.alive})


## You mend a side thruster while the room between it and the cockpit is shot
## off. What does the screen say, and can you get back?
func scene_cutoff() -> void:
	var s = ship()
	var foe = _foe_ship()
	if is_instance_valid(foe):
		foe.global_position += Vector3(0, 0, -6000)
	await tap(Keybinds.key("man"))
	await wait(0.8)
	var from := Vector3i(3, 0, -1)
	await walk_to(from, 25.0, "to_thruster")
	var room: int = s.types.find("control")
	var gate := from
	for d in Interior.FLAT:
		if Interior.tiles(s).get(from + d, []).has(room):
			gate = from + d
	s._ruin(room, 9999.0, arena)
	await wait(2.0)
	await shot("cut_2s")
	var here := my_tile()
	qa("cutoff", {"at": str(here), "door_to": str(gate), "reach": Interior.reachable(s, here).size(), "tiles": Interior.tiles(s).size(), "to_helm": path_to(s, here, Interior.seat_tile(s, "helm")).size(), "air": roundi(float(s.air.get(here, 100.0)))})
	await wait(6.0)
	await shot("cut_8s")
	var to := Vector3(gate - here)
	ctl()._walk_yaw = atan2(-to.x, -to.z)
	await wait(0.3)
	var act: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
	qa("cutoff_offer", {"act": str(act).left(300)})
	key(Keybinds.key("use"), true)   # a tap under 0.35 s, however slow the pictures come
	for q in 6:
		await get_tree().physics_frame
	key(Keybinds.key("use"), false)
	var seen := []
	for k in 60:
		await get_tree().physics_frame
		var st := str(s.doors.get(Interior.door_key(here, gate), "none"))
		if seen.is_empty() or seen[-1] != st:
			seen.append(st)
	qa("cutoff_states", {"door": seen})
	await wait(0.5)
	await shot("cut_used")
	qa("cutoff_door", {"doors": str(s.doors.get(Interior.door_key(here, gate), "none")), "eva": me().get("eva", false), "walk": me().get("walk", 0), "air": roundi(float(s.air.get(here, 100.0))), "hp": me().get("hp", 0)})
	key(KEY_W, true)
	await wait(2.5)
	key(KEY_W, false)
	await shot("cut_walked")
	qa("cutoff_out", {"eva": me().get("eva", false), "walk": me().get("walk", 0), "hp": me().get("hp", 0), "at": str(my_tile()) if walk_ship() != null else "out"})
	if me().get("eva", false):
		var t0 := now_s()
		await _eva_home(60.0)
		qa("cutoff_home", {"secs": snappedf(now_s() - t0, 0.1), "walk": me().get("walk", 0), "seat": me().get("seat", ""), "dead": me().get("dead", 0.0)})
		if walk_ship() != null:
			qa("cutoff_helm", {"ok": await go_sit("helm")})
			await shot("cut_helm")


## One shot into empty space at your own dock: does it still count as a fight?
func scene_dockshot() -> void:
	var e = arena.economy
	var first = ship()
	var b: Node = e.team_bases(first.team)[0]
	var at: Vector3 = b.global_position + (first.global_position - b.global_position).normalized() * (b.radius + 60.0)
	first.global_position += Vector3(0, 900, 0)
	var s: Node = arena.ships[arena.spawn_design(first.team, _qa_opt("ship", "Ranger"), at, 0.0, 0, {}, e.sys_of(b))]
	arena._put_in_seat(multiplayer.get_unique_id(), s.ship_id, "helm")
	arena._sync_crew(arena.crew)
	await wait(4.0)
	await shot("dock_before")
	qa("dockshot", {"docked": e.docked_base(s) != null, "words": _key_words()})
	await click(MOUSE_BUTTON_LEFT)
	await wait(1.5)
	await shot("dock_shot")
	qa("dockshot", {"fired": _afired(), "words": _key_words()})
	await wait(3.0)
	key(KEY_SHIFT, true)
	key(KEY_W, true)
	await wait(5.0)
	await shot("dock_shift")
	qa("dockshot", {"speed": roundi(s.velocity.length()), "words": _key_words()})
	key(KEY_SHIFT, false)
	key(KEY_W, false)


## Every visible line that speaks of cruise, boost or the emergency jump.
func _key_words() -> Array:
	var out := []
	for l in get_tree().root.find_children("*", "Label", true, false):
		var t := str(l.text)
		if l.is_visible_in_tree() and ["cruise", "boost", "jump"].any(func(w): return w in t.to_lower()):
			out.append(t.left(80))
	return out


## A paid crewmate at GUN 1: its room burns, then it is killed, then the
## fight is over. When does it leave, come back, and does the medbay bring it?
func scene_hired() -> void:
	var s = ship()
	var foe = _foe_ship()
	s.crew_drones = 1
	await wait(0.2)
	qa("hired", {"why_not": CrewDrones.give(arena, s, 0, "gun1"), "jobs": s.crew_jobs})
	if not ctl().pilot_locked():
		await click(MOUSE_BUTTON_RIGHT)
	var t0 := now_s()
	var last := ""
	var step := 0
	var seat: Vector3i = Interior.seat_tile(s, "gun1")
	while now_s() - t0 < qa_secs and is_instance_valid(s) and s.alive and float(me().get("dead", 0.0)) <= 0.0:
		await get_tree().physics_frame
		var at := now_s() - t0
		for i in s.types.size():   # the ship itself stays whole
			if s.hp[i] > 0.0:
				s.hp[i] = s.max_hp[i]
		if step == 0 and at > 25.0:
			step = 1
			s.fires = {seat: 1.0}
			qa("hired_step", {"at": roundi(at), "what": "fire at its seat"})
		elif step == 1 and at > 30.0:
			step = 2
			await shot("hired_fire")
		elif step == 2 and at > 50.0:
			step = 3
			s.fires = {}
			qa("hired_step", {"at": roundi(at), "what": "fire out"})
		elif step == 3 and at > 75.0:
			step = 4
			if s.hand_seats.is_empty():
				qa("hired_step", {"at": roundi(at), "what": "not back at its gun"})
			CrewDrones.died(s, "gun1")
			qa("hired_step", {"at": roundi(at), "what": "killed at its gun"})
		elif step == 4 and at > 78.0:
			step = 5
			await shot("hired_dead")
			if is_instance_valid(foe):
				foe.global_position += Vector3(0, 0, -20000)
			qa("hired_step", {"at": roundi(at), "what": "enemy gone"})
		var now := JSON.stringify({"jobs": s.crew_jobs, "at_gun": s.hand_seats, "hp": s.crew_hp, "back_in": s.crew_back, "walks": s.house_drones.keys().filter(func(i): return i < 0).size()})
		if now != last and (at > 0.0):
			if last == "" or JSON.parse_string(last).at_gun != JSON.parse_string(now).at_gun or JSON.parse_string(last).jobs != JSON.parse_string(now).jobs or JSON.parse_string(last).walks != JSON.parse_string(now).walks:
				qa("hired_now", {"at": snappedf(at, 0.1), "now": now, "fired": _afired().get("%d gun1 cannon" % s.ship_id, 0)})
			last = now
	qa("hired_end", {"now": last, "fired": _afired(), "dealt": _adealt()})


## A cloaked enemy you never saw comes near while you fly in peace: does
## anything on your screen give it away? Then it shows itself.
func scene_stalked() -> void:
	var s = ship()
	var e = arena.economy
	var b: Node = e.team_bases(s.team)[0]
	s.global_position = b.global_position + (s.global_position - b.global_position).normalized() * 9000.0
	await wait(8.0)
	await shot("alone")
	var foe: Node = arena.ships[arena.spawn_design(1 if s.team == 0 else 0, "Shade", s.global_position + Vector3(0, 0, -3000), 0.0, 0, {}, e.sys_of(b))]
	for step: Array in [["3000", 3000.0, true], ["900", 900.0, true], ["320", 320.0, true], ["seen_900", 900.0, false]]:
		var t0 := now_s()
		while now_s() - t0 < 4.0:
			await get_tree().physics_frame
			foe.global_position = s.global_position - s.global_basis.z * float(step[1])
			foe.velocity = s.velocity
			foe.cloak = Cloak.HIDDEN if step[2] else Cloak.OFF
			foe.cloak_t = 15.0
			if step[2]:
				foe.cloak_seen = 0
		await shot("foe_" + str(step[0]))
		qa("stalked", {"foe": step[0], "in_fight": ShipSystems.in_fight(s, arena), "hides": Cloak.hides(foe, s.team), "gap": roundi(s.global_position.distance_to(foe.global_position)), "me": snappedf(s.health_fraction(), 0.01)})


## A fight at the edge of a cloud on Low or Medium: from the seat, from the
## window on foot, then the ship is lost. Do the clouds look the same in every
## picture (rims, jumps, old pictures)?
func scene_cloudfight() -> void:
	var s = ship()
	var e = arena.economy
	var b: Node = e.team_bases(s.team)[0]
	await wait(3.0)
	var best: Node3D = null
	for c in get_tree().get_nodes_in_group("cloud_volumes"):
		if best == null or c.global_position.distance_to(s.global_position) < best.global_position.distance_to(s.global_position):
			best = c
	if best == null:
		qa("cloudfight", {"none": true})
		return
	var r: float = best.global_basis.x.length()
	var out: Vector3 = (s.global_position - best.global_position).normalized()
	s.global_position = best.global_position + out * (r * float(_qa_opt("edge", "0.55")) + 100.0)
	qa("cloudfight", {"r": roundi(r), "from": roundi(s.global_position.distance_to(best.global_position)), "layers": best.layers})
	await wait(1.0)
	var foe: Node = arena.ships[arena.spawn_design(1 if s.team == 0 else 0, "Ranger", s.global_position - out * 260.0, 0.0, 0, {}, e.sys_of(b))]
	s.look_at(foe.global_position, Vector3.UP)
	await click(MOUSE_BUTTON_RIGHT)
	for k in 4:
		await wait(1.5)
		await shot("seat")
	if not "--qa-stay" in OS.get_cmdline_user_args():
		await tap(Keybinds.key("man"))
	await wait(1.0)
	for k in 0 if "--qa-stay" in OS.get_cmdline_user_args() else 5:
		await wait(1.0)
		await shot("window")
	qa("cloudfight", {"hull": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) else 0.0, "up": is_instance_valid(s) and s.alive})
	if is_instance_valid(s) and s.alive:
		s.damage_module(s.types.find("helm") if s.types.has("helm") else s.types.find("cockpit_clone"), 99999.0, 0.0, arena)
	if is_instance_valid(s) and s.alive:
		for i in s.types.size():
			if s.types[i] in Defs.BRAINS:
				s.damage_module(i, 99999.0, 0.0, arena)
	var slots := {}
	for id in arena.ships:
		slots["%d %s" % [id, arena.ships[id].display_name()]] = [arena.ships[id].team, arena.ships[id].get_meta("slot", -2), arena.ships[id].alive]
	qa("cloudfight", {"home": me().get("home", -9), "last_ship": me().get("last_ship", -9), "ships": slots, "kept": ctl()._kc_frames.size(), "knob": Clarity.knob_killcam, "fighting": Clarity.fighting})
	for k in 14:
		await wait(0.12 if k < 6 else 0.5)
		await shot("end%s" % ("_replay" if ctl()._kc_at >= 0.0 else ""))
	qa("cloudfight", {"up": is_instance_valid(s) and s.alive, "dead": me().get("dead", 0.0)})


var _first_foes := []

func _near_foe(not_this) -> Node:
	var best: Node = null
	for e in arena.ships.values():
		if e.ship_id in _first_foes and e.team != me().get("team", 0) and e.alive and e != not_this and (best == null or ship() != null and e.global_position.distance_to(ship().global_position) < best.global_position.distance_to(ship().global_position)):
			best = e
	return best


## The nearest enemy rocket that flies at this ship: {id, eta} or {}.
func _rocket_at(s: Node) -> Dictionary:
	var best := {}
	for id in arena._projectiles:
		var p: Dictionary = arena._projectiles[id]
		if p.team == s.team or not str(p.weapon).begins_with("rocket") or int(p.get("target", 0)) != s.ship_id and int(p.get("aim_ship", 0)) != s.ship_id:
			continue
		var to: Vector3 = s.global_position - p.pos
		var closing: float = (p.vel - s.velocity).dot(to.normalized())
		if closing < 5.0:
			continue
		var eta := to.length() / closing
		if best.is_empty() or eta < float(best.eta):
			best = {"id": "r%d" % id, "eta": eta, "d": to.length(), "v": p.vel.length()}
	return best


## A roaming pirate group of a real match (--galaxy --economy) finds me in the
## open: --my-ship, --qa-n=3 ships, --qa-led with the Mallet, --qa-far=2200 m.
## Then scene alone goes on with its ways (--qa-flee --qa-flee-at=N ...).
func scene_pirates() -> void:
	var gx = arena.galaxy
	var home: Node = null
	for id in arena.ships:
		if MatchRules.is_base(arena.ships[id]) and arena.ships[id].team == me().get("team", 0):
			home = arena.ships[id]
	var sys: int = gx.ship_system(home)
	var spot: Vector3 = gx.local_of(home.global_position) + Vector3(0, float(_qa_opt("up", "4000")), 0)
	var s = await scene_ship(_qa_opt("ship", "Sparrow"), sys, spot, spot + Vector3(0, 0, -1000))
	var pir = arena.get_node("Pirates")
	pir._led_in = ["--qa-led" in OS.get_cmdline_user_args()]
	var ids: Array = pir._spawn_group(sys, "roam", s.global_position + Vector3(0, 0, -float(_qa_opt("far", "2200"))), int(_qa_opt("n", "3")))
	await wait(0.5)
	_first_foes = ids
	qa("pirates", {"ships": ids.map(func(q): return arena.ships[q].display_name()), "far": ids.map(func(q): return roundi(arena.ships[q].global_position.distance_to(s.global_position))), "hands": ids.map(func(q): return NpcHands.on(arena.ships[q]))})
	await scene_alone()


## Raid on a pirate nest (--galaxy --economy): --ship=mine, --qa-second=Ranger
## (a second ship of my team, flown by whom --bots says), then load what floats
## and look what is aboard. --qa-way=duo: a friend joins at my gun.
## What the target window says of the nest's guns on the way in, and what it costs.
func _nest_watch(nest: Node, mine: Node) -> void:
	var said := ""
	var t0 := now_s()
	var steps := [1300.0, 1000.0, 850.0, 700.0, 640.0, 500.0, 350.0]
	var lost := 0
	while is_instance_valid(nest) and nest.alive and is_instance_valid(mine) and mine.alive:
		await get_tree().physics_frame
		var gap: float = mine.global_position.distance_to(nest.global_position)
		var sv = ctl().get("_split")
		var words := str(sv.facing_said) if sv != null and "facing_said" in sv else "?"
		if words != said:
			said = words
			qa("nest_says", {"at": roundi(now_s() - t0), "gap": roundi(gap), "words": words, "locked": ctl().pilot_locked()})
		while not steps.is_empty() and gap < steps[0]:
			qa("nest_gap", {"at": roundi(now_s() - t0), "gap": roundi(steps[0]), "hull": snappedf(mine.health_fraction(), 0.01), "words": words})
			await shot("nest_%d" % int(steps.pop_front()))
		var broken: Array = range(mine.types.size()).filter(func(i): return (mine.hp[i] <= 0.0 or mine.ghost[i]) and not Defs.family(mine.types[i]) in ["hull", "corridor", "armor"])
		if broken.size() > lost:
			lost = broken.size()
			qa("nest_lost", {"at": roundi(now_s() - t0), "gap": roundi(gap), "hull": snappedf(mine.health_fraction(), 0.01), "parts": broken.map(func(i): return mine.types[i]), "words": words})
	qa("nest_watch_end", {"at": roundi(now_s() - t0), "nest": is_instance_valid(nest) and nest.alive, "me": is_instance_valid(mine) and mine.alive})


func scene_nest() -> void:
	var gx = arena.galaxy
	var pir = arena.get_node("Pirates")
	var home: Node = null
	for id in arena.ships:
		if MatchRules.is_base(arena.ships[id]) and arena.ships[id].team == me().get("team", 0):
			home = arena.ships[id]
	var nest = null
	for id in pir._info:   # the nest of the system nearest by lanes is what a team would raid: the first will do
		if pir._info[id].mode == "nest" and nest == null:
			nest = arena.ships[id]
	if nest == null:
		qa("nest", {"none": true})
		return
	var sys: int = int(nest.system)
	var at: Vector3 = gx.local_of(nest.global_position)
	var out: Vector3 = Vector3(at.x, 0, at.z).normalized() if Vector3(at.x, 0, at.z).length() > 1.0 else Vector3.RIGHT
	match _qa_opt("side", ""):   # its bow looks along -Z; it never turns
		"bow": out = (-nest.global_basis.z).normalized()
		"back": out = nest.global_basis.z.normalized()
		"side": out = nest.global_basis.x.normalized()
	var from := at + out * float(_qa_opt("far", "1500"))
	var s = await scene_ship(_qa_opt("ship", "Ranger"), sys, from, at)
	if s == null:
		qa("nest", {"no_ship": true})
		return
	var second = null
	if _qa_opt("second", "") != "":
		var d := (at - from).normalized()
		var side := d.cross(Vector3.UP) * 90.0
		var sid: int = arena.spawn_design(me().get("team", 0), _qa_opt("second", ""), gx.to_world(sys, from + side), atan2(-d.x, -d.z), 0, DesignLib.get_design(_qa_opt("second", "")), sys)
		second = arena.ships[sid]
		second.set_meta("dev_people", Array(second.seats()))   # bots with full hands stand in for people
	if "--qa-mates" in OS.get_cmdline_user_args():
		s.set_meta("dev_people", Array(s.seats()).filter(func(q): return q != "helm"))
	await wait(0.5)
	_first_foes = [nest.ship_id]
	for id in pir._info:
		if pir._info[id].mode == "guard" and pir._info[id].home == pir._info[nest.ship_id].home:
			_first_foes.append(id)
	while _qa_opt("guards", "") != "" and _first_foes.size() - 1 > int(_qa_opt("guards", "")):
		var g: int = _first_foes.pop_back()
		arena.ships[g].damage_module(0, 0.0, 0.0, arena)
		arena.ships[g].global_position += Vector3(0, 90000, 0)
	qa("nest", {"system": gx.system(sys).name, "type": gx.system(sys).type, "lanes_home": gx.system(sys).get("ring", -1), "holds": arena.economy.store().store(nest.ship_id), "words": pir.nest_words([sys, at, arena.economy.store().store(nest.ship_id), _first_foes.size() - 1]), "foes": _first_foes.map(func(q): return arena.ships[q].display_name()), "room": {"volatiles": arena.economy.store().room_for(s, "volatiles")}, "seats_mine": s.seats()})
	await shot("nest_before")
	_nest_watch(nest, s)
	if "--qa-open" in OS.get_cmdline_user_args():   # only the loading is the question
		for i in nest.types.size():
			if nest.types[i] in ["cargo", "laser"]:
				nest.damage_module(i, 99999.0, 0.0, arena)
	var had: Dictionary = arena.economy.store().store(s.ship_id).duplicate()
	await scene_alone()
	RenderingServer.render_loop_enabled = true
	qa("nest_over", {"nest_up": is_instance_valid(nest) and nest.alive, "second": snappedf(second.health_fraction(), 0.01) if second != null and is_instance_valid(second) and second.alive else 0.0, "floating": arena.economy.drift.items.size()})
	await shot("nest_after")
	RenderingServer.render_loop_enabled = not "--qa-dark" in OS.get_cmdline_user_args()
	if ship() == null and walk_ship() != null:
		await go_sit("helm")
	if ship() == null:
		return
	s = ship()
	var t0 := now_s()
	if ctl().pilot_locked():
		await click(MOUSE_BUTTON_RIGHT)
	# Flown with the real keys: to the nearest piece, slower than the hull may
	# touch it (EconDefs.SCOOP_SPEED), one after the other.
	var said := 0.0
	var n0: int = arena.economy.drift.items.size()
	var far: Array = arena.economy.drift.items.values().map(func(it): return roundi(it.pos.distance_to(nest.global_position) if is_instance_valid(nest) else -1.0))
	far.sort()
	qa("nest_load", {"pieces": n0, "from_nest": [far[0], far[far.size() / 2], far[-1]] if n0 > 0 else [], "radius": roundi(s.radius)})
	while now_s() - t0 < 240.0 and ship() != null and not arena.economy.drift.items.is_empty():
		var best := Vector3.INF
		for it in arena.economy.drift.items.values():
			if arena.economy.store().room_for(s, it.kind) > 0.0 and s.global_position.distance_to(it.pos) < s.global_position.distance_to(best):
				best = it.pos
		if best == Vector3.INF or s.global_position.distance_to(best) > 3000.0:   # nothing of the nest's is loose
			break
		var gap := steer_to(best)
		var ahead: float = (-s.global_basis.z).dot((best - s.global_position).normalized())
		var v: float = s.velocity.length()
		var top := 12.0 if gap < 60.0 else 40.0
		key(KEY_W, ahead > 0.9 and v < top)
		key(KEY_S, v > top + 3.0)
		if now_s() - said > 15.0:
			said = now_s()
			qa("nest_load", {"s": roundi(now_s() - t0), "left": arena.economy.drift.items.size(), "gap": roundi(gap), "ahead": snappedf(ahead, 0.01), "v": roundi(v), "aboard": arena.economy.store().store(s.ship_id)})
		await get_tree().physics_frame
	key(KEY_W, false)
	key(KEY_S, false)
	var aboard: Dictionary = arena.economy.store().store(s.ship_id)
	qa("nest_loaded", {"secs": roundi(now_s() - t0), "had": had, "aboard": aboard, "left": arena.economy.drift.items.values().map(func(it): return "%s %.0f" % [it.kind, it.n]), "wrecks": arena.economy.wrecks.values().map(func(w): return roundi(EconDefs.value_of(w.pool)))})
	await shot("nest_loaded")
	var way: Array = gx.route(sys, gx.ship_system(home)) if gx.has_method("route") else []
	qa("nest_home", {"route": way, "cruise": s.normal_top})


## From the dock to a fight and home (--galaxy --economy), alone or --qa-way=duo:
## out with cruise, two pirates come, fight, mend what is broken, fly home, dock.
func scene_sortie() -> void:
	var e = arena.economy
	var b: Node = e.team_bases(int(me().get("team", 0)))[0]
	var first = ship()
	var up := Vector3(0, 1, 0)
	var at: Vector3 = b.global_position + up * (b.radius + 60.0)
	first.global_position += Vector3(0, 0, 900)
	var s: Node = arena.ships[arena.spawn_design(first.team, _qa_opt("ship", "Ranger"), at, 0.0, 0, {}, e.sys_of(b))]
	arena._put_in_seat(multiplayer.get_unique_id(), s.ship_id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await wait(2.0)
	if "--qa-dark" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = false
	var t0 := now_s()
	if _qa_opt("way", "helm") == "duo":
		var w0 := wall_s()
		while wall_s() - w0 < 240.0 and arena.crew.keys().filter(func(q): return q != multiplayer.get_unique_id() and BotBoard.person(arena.crew[q])).is_empty():
			await get_tree().physics_frame
		await wait(2.0)
		s.damage_module(0, 0.0, 0.0, arena)
	qa("sortie", {"what": "at the dock", "docked": e.docked_base(s) != null, "off": range(s.types.size()).filter(func(i): return s.online[i] == 0).map(func(i): return s.types[i])})
	await shot("so_dock")
	key(KEY_W, true)
	key(KEY_SHIFT, true)
	await wait(15.0)
	key(KEY_SHIFT, false)
	await wait(3.0)
	key(KEY_W, false)
	qa("sortie", {"what": "out", "from_base": roundi(s.global_position.distance_to(b.global_position)), "speed": roundi(s.velocity.length()), "s": roundi(now_s() - t0)})
	var pir = arena.get_node("Pirates")
	pir._led_in = [false]
	_first_foes = pir._spawn_group(int(s.system), "roam", s.global_position - s.global_basis.z * 1600.0, 2)
	await wait(0.3)
	await scene_alone()
	if not is_instance_valid(s) or not s.alive:
		qa("sortie", {"what": "ship lost", "s": roundi(now_s() - t0)})
		return
	var broken := func(): return range(s.types.size()).filter(func(i): return not s.ghost[i] and s.hp[i] < s.max_hp[i] * 0.5).map(func(i): return s.types[i])
	qa("sortie", {"what": "fight over", "s": roundi(now_s() - t0), "hull": snappedf(s.health_fraction(), 0.01), "broken": broken.call(), "lost": range(s.types.size()).filter(func(i): return s.ghost[i]).map(func(i): return s.types[i]), "jobs": _jobs(s).map(func(j): return j[0])})
	await phase_crew(60.0)
	qa("sortie", {"what": "mended aboard", "s": roundi(now_s() - t0), "hull": snappedf(s.health_fraction(), 0.01), "broken": broken.call(), "jobs": _jobs(s).map(func(j): return j[0])})
	if walk_ship() != null:
		await go_sit("helm")
	if ctl().pilot_locked():
		await click(MOUSE_BUTTON_RIGHT)
	var h0 := now_s()
	while now_s() - h0 < 240.0 and is_instance_valid(s) and s.alive and e.docked_base(s) == null:
		await get_tree().physics_frame
		await tick("home")
		var to: Vector3 = s.global_basis.inverse() * (b.global_position - s.global_position)
		var gap := to.length()
		var yaw := rad_to_deg(atan2(-to.x, -to.z))
		var pitch := rad_to_deg(asin(clampf(to.y / gap, -1.0, 1.0)))
		steer_to(b.global_position)
		if Engine.get_physics_frames() % 600 == 0:
			qa("sortie_way", {"gap": roundi(gap), "yaw": roundi(yaw), "pitch": roundi(pitch), "speed": roundi(s.velocity.length())})
		var there := absf(yaw) + absf(pitch) < 15.0
		key(KEY_W, there and gap > b.radius + 200.0)
		key(KEY_SHIFT, there and gap > 1500.0)
		key(KEY_S, gap < 700.0 and s.velocity.length() > 25.0)
	for k in [KEY_W, KEY_S, KEY_SHIFT]:
		key(k, false)
	qa("sortie", {"what": "home", "took": roundi(now_s() - h0), "docked": e.docked_base(s) != null, "from_base": roundi(s.global_position.distance_to(b.global_position))})
	await wait(20.0)
	qa("sortie", {"what": "after 20 s at the dock", "s": roundi(now_s() - t0), "hull": snappedf(s.health_fraction(), 0.01), "broken": broken.call(), "words": _key_words()})
	RenderingServer.render_loop_enabled = true
	await shot("so_home")


## The door from the cockpit to a pilot gun's room stands open (--qa-do=broken:
## broken) as that room is shot off. You sit on: when do you learn it, and does
## shutting the door (or sealing the hole, R) help?
func scene_opendoor() -> void:
	var s = ship()
	var foe = _foe_ship()
	if is_instance_valid(foe):
		foe.global_position += Vector3(0, 0, -6000)
	var helm := Interior.seat_tile(s, "helm")
	var tries := 0
	var gun := -1
	var door := Vector4i.ZERO
	var to := Vector3.ZERO
	for d: Vector3i in Interior.FLAT + Interior.FLAT:   # first a gun, second time any room that is no reactor
		var col: Array = Interior.tiles(s).get(helm + d, [])
		tries += 1
		if gun < 0 and not col.is_empty() and (Defs.family(s.types[col[0]]) == "laser" or tries > 4 and not s.types[col[0]].begins_with("reactor")) and s.doors.has(Interior.door_key(helm, helm + d)):
			gun = col[0]
			door = Interior.door_key(helm, helm + d)
			to = Vector3(d)
	if gun < 0:
		qa("opendoor", {"none": true})
		return
	var broken := _qa_opt("do", "open") == "broken"
	arena._set_door(s, door, Interior.DOOR_BROKEN if broken else Interior.DOOR_OPEN)
	await wait(2.0)
	s._ruin(gun, 9999.0, arena)
	var t0 := now_s()
	for at in [2.0, 8.0, 16.0]:
		while now_s() - t0 < at:
			await get_tree().physics_frame
		await shot("open_%d" % int(at))
		qa("opendoor", {"at": at, "seat_air": _seat_air(), "ship_air": roundi(s.oxygen), "hp": roundi(float(me().get("hp", 0.0)))})
	await tap(Keybinds.key("man"))
	await wait(1.0)
	ctl()._walk_yaw = atan2(-to.x, -to.z) + deg_to_rad(float(_qa_opt("yaw", "0")))
	await wait(0.5)
	await shot("stood")
	key(Keybinds.key("fix" if broken else "use"), true)
	if broken:
		await wait(9.0)
	else:
		for q in 6:   # a tap, not a hold (that locks)
			await get_tree().physics_frame
	key(Keybinds.key("fix" if broken else "use"), false)
	await wait(1.0)
	await shot("shut")
	await wait(15.0)
	await shot("after")
	qa("opendoor", {"door": s.doors.get(door, "none"), "tile_air": roundi(float(s.air.get(helm, 100.0))), "ship_air": roundi(s.oxygen), "hp": roundi(float(me().get("hp", 0.0))), "breaches": s.breaches.size()})


func mine_now() -> Node:
	return ship() if ship() != null else walk_ship()


## Far from home after a fight: every thruster is empty, nobody near. What does
## the screen say at the helm, how fast is W, does cruise go, and how long does
## one person carry until she flies again?
func scene_dryhome() -> void:
	var gx = arena.galaxy
	var b: Node = arena.economy.team_bases(int(me().get("team", 0)))[0]
	var sys: int = gx.ship_system(b)
	var home: Vector3 = gx.local_of(b.global_position)
	var spot := home + Vector3(0, 4000, 20000)
	var s = await scene_ship(_qa_opt("ship", "Ranger"), sys, spot, home)
	var th := func(): return range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "thruster").map(func(i): return snappedf(s.store[i] / maxf(s.store_max[i], 0.01), 0.01))
	for i in s.types.size():
		if Defs.family(s.types[i]) == "thruster":
			s.store[i] = 0.0
	var log_it := func(what: String):
		qa("dryhome", {"what": what, "s": roundi(now_s()), "speed": roundi(s.velocity.length()), "thrusters": th.call(), "helm": snappedf(s.store[s.types.find("helm")], 0.1), "cruise": s.cruise, "words": _key_words()})
	key(KEY_W, true)
	key(KEY_SHIFT, true)
	for k in 3:
		await wait(5.0)
		log_it.call("dry, W and Shift")
	await shot("dry")
	key(KEY_W, false)
	key(KEY_SHIFT, false)
	var t0 := now_s()
	crew_urgent = false
	while now_s() - t0 < 120.0 and th.call().any(func(v): return v < 0.15):
		await phase_crew(20.0)
		log_it.call("carried %d s" % roundi(now_s() - t0))
	if walk_ship() != null:
		await go_sit("helm")
	log_it.call("back at the helm after %d s" % roundi(now_s() - t0))
	key(KEY_W, true)
	key(KEY_SHIFT, true)
	for k in 6:
		await wait(5.0)
		log_it.call("again, W and Shift")
	await shot("again")
	key(KEY_W, false)
	key(KEY_SHIFT, false)


func nose_error_to(p: Vector3) -> float:
	var s = ship()
	return 180.0 if s == null else rad_to_deg((-s.global_basis.z).angle_to(p - s.global_position))


func _hungriest(s: Node) -> int:
	var low := 2.0
	for i in s.types.size():
		if s.hp[i] > 0.0 and s.cell_sink_wants(i):
			low = minf(low, s.store[i] / maxf(s.store_max[i], 0.01))
	return nearest_module(s, func(i): return s.cell_sink_wants(i) and s.store[i] / maxf(s.store_max[i], 0.01) <= low + 0.1)


## I die at the helm while my ship lives (a duel): what do the screen and the
## target window say until I am back?
func scene_dead() -> void:
	await wait(1.0)
	if ctl().pilot_locked():
		await click(MOUSE_BUTTON_RIGHT)
	ship().target_id = 0
	await wait(0.5)
	arena._kill(multiplayer.get_unique_id(), "a boarder")
	for k in 6:
		await wait(0.4 if k < 2 else 1.5)
		qa("dead", {"dead": me().get("dead", 0.0), "ship": me().get("ship", 0), "empty_words": ctl()._target_view.is_visible_in_tree() and ctl()._target_view._empty.visible})
		await shot("dead")


# --- A whole match by hand (--qa-scene=match --galaxy --economy --qa-secs=5400) ----
# One person against a bot team, every key pressed, nobody else aboard: mine,
# bring it home, print a warship, raid, defend. A line a minute (match_min) says
# what the time went into. --qa-want=Ranger,Ranger,Vanguard: what to print, in order.

var _m_mate := 0   # leader: who sits at my gun
var _m_spent := {}
var _m_what := ""
var _m_since := 0.0
var _m_next := 0.0
var _m_first := {}
var _m_bought := -99.0
var _m_buy_x := {"ferrite": 256.0, "volatiles": 594.0}   # where the page draws its two BUY buttons


func _m_do(what: String) -> void:
	var t := now_s()
	if _m_what != "":
		_m_spent[_m_what] = float(_m_spent.get(_m_what, 0.0)) + t - _m_since
	_m_what = what
	_m_since = t


func _m_once(what: String, more := {}) -> void:
	if _m_first.has(what):
		return
	_m_first[what] = roundi(now_s())
	qa("match_first", {"what": what, "min": snappedf(now_s() / 60.0, 0.1), "more": more})


func _m_line() -> void:
	if now_s() < _m_next:
		return
	_m_next = now_s() + 60.0
	var ec = arena.economy
	var mr = arena.match_rules
	var fleets := {}
	for id in arena.ships:
		var o = arena.ships[id]
		if is_instance_valid(o) and o.alive and o.team < 8:
			var k := "t%d" % o.team
			if not fleets.has(k):
				fleets[k] = []
			fleets[k].append("%s%s %.2f" % ["*" if o == mine_now() else "", o.display_name(), o.health_fraction()])
	var bank := {}
	for t in arena.team_count():
		bank["t%d" % t] = EconDefs.value_of(ec.team_refined(t))
	_m_do(_m_what)
	qa("match_cost", {"process_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.1), "physics_ms": snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.1), "wall": roundi(wall_s())})
	var sp := {}
	for k in _m_spent:
		sp[k] = roundi(_m_spent[k])
	var h := mine_now()
	qa("match_min", {"min": roundi(now_s() / 60.0), "doing": _m_what, "ship": h.display_name() if h != null else "none", "sys": arena.galaxy.ship_system(h) if h != null else -1, "hp": roundi(float(me().get("hp", 0.0))),
		"bank": bank, "econ": ec.stats[int(me().get("team", 0))] if int(me().get("team", 0)) < ec.stats.size() else {}, "scrip": roundi(ec.merchants.team_scrip(int(me().get("team", 0)))) if ec.merchants != null else -1, "home": ec.home.at_home(int(me().get("team", 0))).size() if ec.get("home") != null else -1, "fleets": fleets, "cores": mr.cores.keys().map(func(t): return mr.cores[t].state), "spent": sp, "deaths": stats.deaths, "cells": stats.cells_delivered, "repairs": stats.repairs})


## --qa-defend: the base is being shot at (its hull falls, as the ship bar and the
## news tell everybody), and I fly home for it.
var _m_hull := []        # [clock, hull] of my base, the last 12 s
var _m_call_at := -999.0
var _m_homing := false
var _m_no_ship := -99.0
var _m_sum := 0.0
var _m_first_hit := -1.0
var _m_in_range := false

func ec_base(o: Node) -> bool:
	return arena.economy != null and arena.economy.is_base(o)

var _m_body := 0
var _m_body_hp := 1.0


func _m_look_home() -> void:
	if not "--qa-defend" in OS.get_cmdline_user_args():
		return
	var b = _base_of(int(me().get("team", 0)))
	if b == null or not b.alive:
		return
	var t := now_s()
	if not _m_hull.is_empty() and t - float(_m_hull[-1][0]) < 1.0:
		return
	var sum := 0.0
	for h in b.hp:
		sum += h
	if _m_sum > 0.0 and sum < _m_sum - 1.0 and _m_first_hit < 0.0:   # the first hit: that is when the game calls
		_m_first_hit = t
	_m_sum = sum
	var body := mine_now()
	if _qa_opt("role", "") == "home" and body != null and not ec_base(body):   # the game says it too: YOUR SHIP UNDER FIRE: at the dock
		if body.ship_id == _m_body and body.health_fraction() < _m_body_hp - 0.005 and not _m_threats(1500.0).is_empty():
			if t - _m_call_at > 60.0:
				qa("defend_call_ship", {"min": snappedf(t / 60.0, 0.1), "in": body.display_name(), "hp": snappedf(body.health_fraction(), 0.01)})
			_m_call_at = t
		_m_body = body.ship_id
		_m_body_hp = body.health_fraction()
	if _qa_opt("role", "") == "home" and t - _m_call_at < 40.0 and arena.ships.values().any(func(o): return is_instance_valid(o) and o.alive and o.team != b.team and o.team != 9 and arena.same_space(b, o) and o.global_position.distance_to(b.global_position) < 900.0):
		_m_call_at = t   # they are still here: whoever sits at the gun goes on shooting
	if _m_first_hit >= 0.0 and not _m_in_range and body != null and not ec_base(body) and _m_threats(450.0).size() > 0 and _m_armed(body):
		_m_in_range = true
		qa("defend_range", {"after_call": roundi(t - _m_first_hit), "in": body.display_name(), "base": snappedf(b.health_fraction(), 0.01)})
	_m_hull.append([t, b.health_fraction()])
	while t - float(_m_hull[0][0]) > 12.0:
		_m_hull.pop_front()
	if t - _m_first_hit < 3.0 and _m_first_hit >= 0.0 or float(_m_hull[0][1]) - b.health_fraction() > 0.0015:
		if t - _m_call_at > 60.0:
			var h := mine_now()
			qa("defend_call", {"min": snappedf(t / 60.0, 0.1), "hull": snappedf(b.health_fraction(), 0.01), "in": h.display_name() if h != null else "none", "far": roundi(h.global_position.distance_to(b.global_position)) if h != null and arena.galaxy.ship_system(h) == b.system else -1})
		_m_call_at = t


func _m_called() -> bool:
	return now_s() - _m_call_at < 30.0


## --qa-raid-at=S --qa-raiders=Ranger,Ranger,Shell,Mosquito,Dart --qa-docked=Ranger,Ranger:
## STAGED, so that a call need not be waited for 40 minutes: ships of mine at the
## dock, and at S a bot fleet 2.5 km from my base with the order to take it.
func _m_stage_raid(at: float, team: int) -> void:
	var b = _base_of(team)
	for g in _qa_opt("docked", "Ranger,Ranger").split(",", false):
		var id: int = arena.spawn_design(team, g, b.global_position + Vector3(0, 0, b.radius + 90.0).rotated(Vector3.UP, randf() * TAU), 0.0, 0, DesignLib.get_design(g), b.system)
		stock_ship(arena.ships[id])
	while now_s() < at:
		await get_tree().physics_frame
	var way := Vector3(1, 0.1, 0.3).normalized()
	var k := 0
	for g in _qa_opt("raiders", "Ranger,Ranger,Shell,Mosquito,Dart").split(",", false):
		var p: Vector3 = b.global_position + way * 2500.0 + Vector3(0, 0, 160.0 * k)
		var id: int = arena.spawn_design(1 - team, g, p, atan2(way.x, way.z), 0, DesignLib.get_design(g), b.system)
		stock_ship(arena.ships[id])
		arena.match_rules._bot_state[id] = {"goal": "raid", "dest": b.global_position, "base": b.ship_id, "sys": b.system, "at": 1e9}
		k += 1
	var t0 := now_s()
	qa("staged_raid", {"at": roundi(t0), "raiders": k})
	if "--qa-hostmend" in OS.get_cmdline_user_args():   # STAGED: I am at home already, on foot beside the medbay
		_mend_on = true
		var bed: Array = range(b.types.size()).filter(func(i): return b.types[i] == "medbay")
		arena._put_on_foot(multiplayer.get_unique_id(), b.ship_id, Interior.tile_center(tile_of_module(b, bed[0])))
		arena._sync_crew.rpc(arena.crew)
	while is_instance_valid(b) and b.alive and now_s() - t0 < 900.0 and int(arena.match_rules.winner) == -2:
		var foes: Array = arena.ships.values().filter(func(o): return is_instance_valid(o) and o.alive and o.team == 1 - team and o.global_position.distance_to(b.global_position) < 4000.0)
		var ours: Array = arena.ships.values().filter(func(o): return is_instance_valid(o) and o.alive and o.team == team and o != b)
		var vault := 0.0
		for i in b.types.size():
			if str(b.types[i]) == "vault":
				vault = maxf(vault, b.hp[i] / Defs.MODULES[b.types[i]].hp)
		qa("raid_line", {"s": roundi(now_s() - t0), "base": snappedf(b.health_fraction(), 0.01), "vault": snappedf(vault, 0.01), "core": arena.match_rules.cores[team].state,
			"foes": foes.map(func(o): return "%s %.2f" % [o.display_name(), o.health_fraction()]), "ours": ours.map(func(o): return "%s%s %.2f" % ["*" if arena.seat_taken(o.ship_id, "helm") else "", o.display_name(), o.health_fraction()])})
		await wait(10.0)


## Home, into the best warship at the dock, and at them. True = I did something.
func _m_defend(team: int) -> bool:
	if _mend_on and alive_on_ship():
		return await _m_mend_base(_base_of(team))
	if not _m_called() or not alive_on_ship():
		return false
	var b = _base_of(team)
	var ec = arena.economy
	if b == null or ec == null:
		return false
	_m_homing = true
	_m_far = 150.0   # SHIFT to the end: a person lets the game say when the cruise is over, then it boosts
	_m_do("defending")
	await _m_tick()
	var s = ship()
	if s != null and ec.is_base(s):   # I sit at an Outpost gun: that is no ship
		s = null
	var dear := func(o): return EconDefs.design_value(o.design) if o != null else 0.0
	var parked: Array = arena.ships.values().filter(func(o): return is_instance_valid(o) and o.alive and o.team == team and not ec.is_base(o) and _m_armed(o) and o.health_fraction() > 0.5 \
		and not arena.seat_taken(o.ship_id, "helm") and o.global_position.distance_to(b.global_position) < b.radius + 300.0)
	parked.sort_custom(func(x, y): return dear.call(x) > dear.call(y))
	if s == null:   # on foot in a ship that flies: only its pilot can bring me home
		var w = arena.ships.get(int(me().get("walk", 0)))
		if w != null and not ec.is_base(w) and ec.docked_base(w) == null:
			await wait(2.0)
			_m_homing = false
			return true
	var at_home: bool = s == null or ec.docked_base(s) != null
	if at_home and _qa_opt("gun", "") != "" and _qa_opt("role", "") == "home" and await _m_base_gun(b):   # that person means to sit at that gun
		_m_homing = false
		return true
	if at_home and not parked.is_empty() and (s == null or not _m_armed(s) or dear.call(parked[0]) > dear.call(s)):
		var ok := await _m_take(parked[0].ship_id)
		qa("defend_take", {"ship": parked[0].display_name(), "ok": ok, "after_call": roundi(now_s() - _m_call_at)})
	elif s != null and not at_home and (_m_threats(1500.0).is_empty() or not _m_armed(s)):   # an unarmed miner runs home whatever is near
		await _m_dock()
	elif s != null and _m_armed(s) and not _m_threats(1800.0).is_empty():
		qa("defend_fight", {"ship": s.display_name(), "foes": _m_threats(1800.0).map(func(e): return "%s %.2f" % [e.display_name(), e.health_fraction()]), "base": snappedf(b.health_fraction(), 0.01)})
		await _m_fight(90.0)
	elif s != null and _m_armed(s):
		await _m_go(b.global_position + Vector3(0, 0, b.radius + 500.0), 150.0, 30.0)
	elif at_home and await _m_base_gun(b):
		pass
	else:
		if now_s() - _m_no_ship > 20.0:
			_m_no_ship = now_s()
			qa("defend_no_ship", {"mine": s.display_name() if s != null else "none", "at_home": at_home, "there": arena.ships.values().filter(func(o): return is_instance_valid(o) and o.alive and o.team == team and not ec.is_base(o)).map(func(o): return "%s armed %s taken %s %d m hull %.2f" % [o.display_name(), _m_armed(o), arena.seat_taken(o.ship_id, "helm"), roundi(o.global_position.distance_to(b.global_position)), o.health_fraction()])})
		_m_homing = false
		return false
	_m_homing = false
	return true


## No ship to fight with: through the shipyard into the Outpost, to the gun that
## the game's arrow would name, and shoot (ahead of the target) for half a minute.
func _m_base_gun(b: Node) -> bool:
	var good: Array = _reaching(b)
	var mine_gun: bool = _qa_opt("gun", "") != "" and _qa_opt("role", "") == "home"   # that seat and no other, whoever is in reach just now
	if mine_gun:
		good = [_qa_opt("gun", "")]
	elif _qa_opt("gun", "") in good:
		good.push_front(_qa_opt("gun", ""))
	if good.is_empty() and str(me().get("seat", "")).begins_with("gun") == false:
		return false
	if int(me().get("walk", 0)) != b.ship_id and not (int(me().get("ship", 0)) == b.ship_id and str(me().get("seat", "")).begins_with("gun")):
		await tap(KEY_Y)
		await wait(1.0)
		var y := _yard_panel()
		if y != null:
			for h in y._hits:
				if (h[0] as Rect2).position.y < 60.0 and (h[0] as Rect2).size.x > 250.0:
					await _click_at(y, h[0])
					break
		await wait(1.0)
		if y != null and y.visible:
			await tap(KEY_Y)
			await wait(0.5)
		qa("defend_in", {"walk": int(me().get("walk", 0)) == b.ship_id, "after_call": roundi(now_s() - _m_call_at)})
		return true
	var seat := str(me().get("seat", ""))
	if not seat in good:
		if good.is_empty():
			await wait(1.0)
			return true
		if seat != "":
			await tap(Keybinds.key("man"))
			await wait(0.6)
		if not await go_sit(str(good[0])):
			return true
		seat = str(good[0])
		qa("defend_gun", {"seat": seat, "after_call": roundi(now_s() - _m_call_at), "base": snappedf(b.health_fraction(), 0.01)})
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await frames(2)
	var t0 := now_s()
	var v0: int = ctl()._volley
	var drawn := -1
	var off := 9.0
	var ticks := 0
	key_mouse(true)
	while now_s() - t0 < 25.0 and str(me().get("seat", "")) == seat and (mine_gun or seat in _reaching(b)):
		await get_tree().physics_frame
		await _m_tick()
		var foes: Array = arena.ships.values().filter(func(o): return is_instance_valid(o) and o.alive and o.team != b.team and arena.same_space(b, o) \
			and range(b.types.size()).any(func(i): return b.seat_of[i] == seat and b.hp[i] > 0.0 and Defs.MODULES[b.types[i]].has("weapon") and IdleGun.why(b, i, o) == ""))
		if foes.is_empty():
			continue
		foes.sort_custom(func(x, z): return x.health_fraction() < z.health_fraction())
		var turret: Vector3 = ctl()._turret_pos(b, seat)
		var foe = foes[0]
		var p: Vector3 = foe.global_position + foe.velocity * (turret.distance_to(foe.global_position) / 480.0)
		var ld: Vector3 = (b.global_basis.inverse() * (p - turret)).normalized()
		var dy := wrapf(atan2(-ld.x, -ld.z) - ctl()._aim_yaw, -PI, PI)
		var dp: float = asin(clampf(ld.y, -1.0, 1.0)) - ctl()._aim_pitch
		off = absf(dy) + absf(dp)
		ticks += 1
		if Engine.get_process_frames() != drawn:
			drawn = Engine.get_process_frames()
			var e := InputEventMouseMotion.new()
			e.relative = Vector2(-dy / ctl().AIM_SENS, -dp / ctl().AIM_SENS).limit_length(8.0 * ticks)
			Input.parse_input_event(e)
			ticks = 0
	key_mouse(false)
	qa("defend_gun_shot", {"shells": b.get_meta("battle", {}).get("shells", {}).values().map(func(x): return snappedf(x, 0.1)), "words": _screen_words().filter(func(w): return "SHELL" in w.to_upper() or "SMALL SHIP" in w or "REACH" in w or "RANGE" in w), "off": snappedf(off, 0.01), "charge": snappedf(b.seat_full_charge(seat), 0.01), "seat": seat, "secs": snappedf(now_s() - t0, 0.1), "volleys": ctl()._volley - v0, "base": snappedf(b.health_fraction(), 0.01)})
	return true


## One physics frame of the match: the minute's line, the running sums.
func _m_tick() -> void:
	await get_tree().physics_frame
	_m_look_home()
	await tick("match")
	_m_line()


## Enemies that can hurt me here and are near: the ones a person sees on the scopes.
func _m_threats(r: float) -> Array:
	var h := mine_now()
	if h == null:
		return []
	return arena.ships.values().filter(func(e): return is_instance_valid(e) and e.alive and e.team != me().get("team", 0) and e.team != 9 and not MatchRules.is_base(e) \
		and e.global_position.distance_to(h.global_position) < r and arena.galaxy.ship_system(e) == arena.galaxy.ship_system(h) \
		and range(e.types.size()).any(func(i): return e.hp[i] > 0.0 and Defs.MODULES[e.types[i]].has("weapon")))


func _m_armed(s: Node) -> bool:
	return s != null and range(s.types.size()).any(func(i): return s.hp[i] > 0.0 and s.seat_of[i] == "helm" and Defs.MODULES[s.types[i]].has("weapon"))


## To a place in this system with the real keys, and stand still there.
var _again_t := 0.0
var _m_far := 0.0    # m: from here on I cruise (0 = the match pilot's own numbers)
var _m_rock := -1    # this rock and no other


func _m_go(p: Vector3, stop: float, secs: float) -> bool:
	var t0 := now_s()
	var wedge_t := now_s()
	var wedge_n := 999.0
	while now_s() - t0 < secs and ship() != null and alive_on_ship():
		await _m_tick()
		var s = ship()
		if s == null:
			break
		if _m_called() and not _m_homing:
			break
		if ctl().pilot_locked():
			await click(MOUSE_BUTTON_RIGHT)
			await wait(0.3)
			continue
		var d: float = s.global_position.distance_to(p)
		if d < stop:
			break
		if _thrusters_empty(s):
			cruise_off()
			key(KEY_W, false)
			key(KEY_S, false)
			_m_once("thrusters empty on the way")
			await phase_crew(30.0)
			await go_sit("helm")
			continue
		if not _m_threats(1400.0).is_empty() and _m_armed(s):
			break
		if now_s() - _last_travel_log > 20.0:
			_last_travel_log = now_s()
			qa("match_leg", {"gap_m": roundi(d), "v": roundi(s.velocity.length()), "cruising": _cruising, "nose": roundi(nose_error_to(p)), "nose_wp": roundi(nose_error_to(nav_to(p))), "wp_m": roundi(s.global_position.distance_to(nav_to(p))), "stop": roundi(stop)})
		if d > stop + (_m_far if _m_far > 0.0 else 2500.0 if _m_kind == "" else 950.0):
			cruise_toward(p)
			continue
		cruise_off()
		# wedged against its rock (the nose stands still, turned away): back off as a person would
		var ne := nose_error_to(p)
		if s.velocity.length() > 1.5 or ne < 40.0 or absf(ne - wedge_n) > 25.0:
			wedge_t = now_s()
			wedge_n = ne
		elif now_s() - wedge_t > 4.0:
			_m_once("backing off a rock")
			key(KEY_W, false)
			key(KEY_S, true)
			await wait(3.0)
			key(KEY_S, false)
			wedge_t = now_s()
			continue
		steer_to(p)
		var v: float = s.velocity.length()
		var top := clampf((d - stop) * 0.25, 8.0, 120.0)
		key(KEY_W, v < top and nose_error_to(p) < 40.0)
		key(KEY_S, v > top * 1.3)
	if ship() != null and now_s() - t0 >= secs:
		qa("match_go", {"not_there_after": roundi(secs), "gap_m": roundi(ship().global_position.distance_to(p)), "v": roundi(ship().velocity.length()), "cruising": _cruising, "nose": roundi(nose_error_to(p)), "wp_m": roundi(ship().global_position.distance_to(nav_to(p))), "note": str(ship().jump_note), "words": _key_words()})
	cruise_off()
	key(KEY_W, false)
	key(KEY_S, false)
	return ship() != null and ship().global_position.distance_to(p) < stop * 1.3


func _m_goods(s: Node) -> float:
	var st: Dictionary = arena.economy.store().store(s.ship_id)
	var n := 0.0
	for k in st:
		if Items.is_ore(k) or str(k) in ["ferrite", "volatiles"]:
			n += float(st[k])
	return n


## Out to a rock, cut till the hold is full or the rock is gone.
var _m_kind := ""   # only rocks of this kind

var _m_drop := false   # hands off the rock

func _m_mine(secs: float) -> void:
	if ship() != null and not ship().types.has("mining"):   # I sit in the warship after all
		qa("match_mine", {"no_laser": ship().display_name()})
		return
	var ec = arena.economy
	var s = ship()
	if s == null:
		return
	var sys: int = arena.galaxy.ship_system(s)
	var home = _base_of(me().get("team", 0))
	var pick := -1
	var best := INF
	for i in ec.rock_info.size():
		if not ec.asteroids.minable(i) or int(ec.rock_info[i].get("system", -1)) != sys or float(ec.rock_info[i].amount) < (60.0 if _m_kind == "" else 1.0) \
				or _m_kind != "" and str(ec.rock_info[i].material) != _m_kind:
			continue
		var c: Vector3 = arena.rocks[i][0]
		var d: float = s.global_position.distance_to(c) + (home.global_position.distance_to(c) if _m_kind == "" else 0.0)
		if d < best:
			best = d
			pick = i
	if _m_rock >= 0:
		pick = _m_rock
	if pick < 0:
		qa("match_mine", {"none": true})
		await wait(5.0)
		return
	_m_do("way to the rock")
	var rp: Vector3 = arena.rocks[pick][0]
	var r0: float = arena.rocks[pick][1]
	var there := await _m_go(rp, r0 + 45.0 + s.radius, 240.0)
	if not there or ship() == null:
		return
	_m_do("cutting")
	if _m_laser_off(s):
		await tap(KEY_N)
	var t0 := now_s()
	var goods0 := _m_goods(s)
	var last_gain := now_s()
	var last := goods0
	while now_s() - t0 < secs and ship() == s and s.alive and float(ec.rock_info[pick].amount) > 0.0:
		await _m_tick()
		if ship() == null:
			break
		if _m_drop or not _m_threats(1400.0).is_empty() or _m_called():
			break
		var g := _m_goods(s)
		if g > last + 0.5:
			last = g
			last_gain = now_s()
		if _m_kind == "ferrite" and Storage.current.count(s, "ferrite_ore") >= 50.0:
			break
		if ec.store().room_for(s, Items.ore(str(ec.rock_info[pick].material))) < 1.0:
			_m_once("hold full")
			break
		if _jobs(s).any(func(j): return j[1] == 2) or _jobs(s).size() >= 3 or now_s() - last_gain > 25.0 and s.types.has("mining") and _m_dry(s):
			_m_do("carrying")
			crew_urgent = false
			await phase_crew(30.0)
			await go_sit("helm")
			_m_do("cutting")
			last_gain = now_s()
			continue
		if now_s() - last_gain > 60.0:
			qa("match_mine", {"stuck": true, "gap": roundi(s.global_position.distance_to(rp) - arena.rocks[pick][1]), "nose": roundi(nose_error_to(rp)), "off": _m_laser_off(s), "words": _key_words()})
			issue("mining: no ore for 60 s in front of a rock")
			for mi in s.types.size():
				if s.types[mi] == "mining":
					qa("mining_why", {"i": mi, "hp": s.hp[mi], "online": s.is_online(mi), "power": s.has_power(), "manned": ControlLinks.mining_manned(s, mi, arena), "store": snappedf(s.store[mi], 0.1), "target": str(ec._mine_target(s.global_transform * s.cell_pos(mi), s)), "minable": ec.asteroids.minable(pick), "to_rock": roundi((s.global_transform * s.cell_pos(mi)).distance_to(rp) - arena.rocks[pick][1]), "drift": ec.drift.items.size()})
			break
		# keep the nose on it and creep up to what is left of it and to the chunks
		var goal := rp
		var near := 90.0
		for it in ec.drift.items.values():
			var gap: float = it.pos.distance_to(s.global_position)
			if gap < near and ec.store().room_for(s, it.kind) > 0.0:
				near = gap
				goal = it.pos
		steer_to(goal)
		var d: float = s.global_position.distance_to(goal)
		var v: float = s.velocity.length()
		var want := 9.0 if goal != rp else (8.0 if d > arena.rocks[pick][1] + 45.0 + s.radius else 0.0)
		key(KEY_W, v < want and nose_error_to(goal) < 30.0)
		key(KEY_S, v > want + 4.0)
	key(KEY_W, false)
	key(KEY_S, false)
	if is_instance_valid(s) and s.alive:
		qa("match_mine", {"secs": roundi(now_s() - t0), "got": roundi(_m_goods(s) - goods0), "aboard": roundi(_m_goods(s)), "rock_left": roundi(ec.rock_info[pick].amount), "from_home": roundi(home.global_position.distance_to(rp))})


## What a friend's PC only knows from the host's snapshot.
func _m_laser_off(s: Node) -> bool:
	if multiplayer.is_server():
		return arena.economy.mining_off.has(s.ship_id)
	return bool(arena.economy.view.snap.get("ships", {}).get(s.ship_id, [0, 0, 0, 0, 0, 0, 0, false])[7])


func _m_printing(team: int) -> bool:
	if multiplayer.is_server():
		return arena.economy.prints.any(func(j): return j.team == team)
	return arena.economy.view.snap.get("jobs", []).any(func(j): return j[0] == team)


## The host is the leader; the friends fly their own miner till the leader's
## warship stands at the dock, then they sit at its guns.
func _m_leader_ship() -> Node:
	if multiplayer.is_server():
		return null
	var c: Dictionary = arena.crew.get(1, {})
	var id: int = int(c.get("ship", 0)) if int(c.get("ship", 0)) != 0 else int(c.get("walk", 0))
	var o = arena.ships.get(id)
	return o if o != null and is_instance_valid(o) and o.alive and not MatchRules.is_base(o) and EconDefs.design_value(o.design) >= float(_qa_opt("war", "900")) and _m_armed(o) else null


## At a gun of the leader's ship: shoot what is near, mend, carry.
func _m_gunner(s: Node) -> void:
	crew_urgent = false
	var foes := _m_threats(1500.0)
	var c: Dictionary = arena.crew.get(1, {})
	var aim = arena.ships.get(s.target_id)
	if aim != null and is_instance_valid(aim) and aim.alive and aim.team != s.team and aim.global_position.distance_to(s.global_position) < 1200.0:
		foes = [aim]
	if not foes.is_empty() and not _jobs(s).any(func(j): return j[1] == 2):
		_m_do("gunner: at the gun")
		if me().get("seat", "") in ["", "helm"]:
			if not await _m_any_gun(s):
				await phase_crew(6.0)
				return
		var r := await _gun_alone(foes[0], str(me().get("seat", "gun1")))
		qa("match_gun", {"foe": foes[0].display_name() if is_instance_valid(foes[0]) else "gone", "r": r})
		if r.why == "out of reach":
			await wait(1.0)
		elif r.why == "job" and walk_ship() == null:
			await _shells(s)
		return
	if not _jobs(s).is_empty():
		_m_do("gunner: carrying and mending")
		crew_urgent = _jobs(s).any(func(j): return j[1] == 2)
		await phase_crew(20.0)
		return
	_m_do("gunner: nothing to do")
	if me().get("seat", "") == "":
		await _m_any_gun(s)
	for k in 30:
		await _m_tick()


func _m_any_gun(s: Node) -> bool:
	for seat in s.seats():
		if str(seat).begins_with("gun") and not arena.seat_taken(s.ship_id, seat) and await go_sit(seat):
			return true
	return false


func _m_dry(s: Node) -> bool:
	return range(s.types.size()).any(func(i): return s.types[i] == "mining" and s.store_max[i] > 0.0 and s.store[i] <= 0.01) or not s.has_power()


## Home, and wait till the dock has done its work.
func _m_dock() -> void:
	var home = _base_of(me().get("team", 0))
	var s = ship()
	if s == null or home == null:
		return
	_m_do("way home")
	if arena.galaxy.ship_system(s) != home.system:
		goal_override = home.system
		travel_only = true
		await phase_travel(400.0)
		travel_only = false
		goal_override = -1
		return
	await _m_go(home.global_position, home.radius + 80.0, 300.0)
	if ship() == null or arena.economy.docked_base(ship()) == null:
		return
	_m_do("at the dock")
	var t0 := now_s()
	while now_s() - t0 < 60.0 and ship() == s and (_m_goods(s) > 1.0 or s.health_fraction() < 0.97 and now_s() - t0 < 45.0):
		await _m_tick()
	_m_once("first load home", {"bank": EconDefs.value_of(arena.economy.team_refined(me().team))})
	if ship() != null and _jobs(ship()).size() > 0:
		crew_urgent = false
		await phase_crew(30.0)
		await go_sit("helm")


## Whether it is worth a look at the yard: the store pays this ship, or the money buys a part of what lacks.
func _m_can(team: int, design: String) -> bool:
	var ec = arena.economy
	var q: Dictionary = ec.quote(team, design)
	if q.ok or ec.get("home") == null or q.get("cost", {}).is_empty():
		return q.ok
	var rest: Dictionary = ec.home.rest_of(ec.team_refined(team), q.cost)
	return rest.value > 0.0 and ec.merchants.team_scrip(team) >= 150.0   # a part of it now is better than money lying about


## The one who stays at home (--qa-role=home): looks at the yard every half
## minute, buys what the store lacks, prints the next ship.
func _m_home(want: Array) -> void:
	var n := 0
	var team: int = me().team
	while now_s() < qa_secs and not arena.match_rules.out.has(team) and int(arena.match_rules.winner) == -2:
		_m_do("at home")
		var t := now_s()
		while now_s() - t < 30.0 and not _m_called():
			await _m_tick()
		if not alive_on_ship():   # dead during a call: the loop above does not wait then
			await _m_tick()
			continue
		if await _m_defend(team):
			await _m_tick()
			continue
		if _m_short(team) != "":
			await _m_market(_m_short(team))
		elif not _m_printing(team):   # a client reads the yard itself, so it just looks
			if await _m_yard(want[mini(n, want.size() - 1)]):
				n += 1
		elif int(now_s() / 30.0) % 4 == 0:
			await tap(KEY_Y)
			await wait(1.0)
			qa("home_reads", {"yard": _key_words() if _yard_panel() == null else "open"})
			if _yard_panel() != null:
				await tap(KEY_Y)
	_m_do("")
	qa("match_end", {"min": snappedf(now_s() / 60.0, 0.1), "role": "home", "printed": n, "spent": _m_spent})


## At the dock: Y, the card, PRINT. Then take the ship once it is done.
func _m_yard(design: String) -> bool:
	_m_do("shipyard")
	await tap(KEY_Y)
	await wait(1.0)
	var p := _yard_panel()
	if p == null:
		issue("Y at the dock opens no shipyard")
		return false
	for cat in p.CATEGORY_ORDER:
		if design in p._designs(cat):
			p.category = cat
			p.selected = design
			p._user_picked = true
	await wait(0.5)
	await shot("match_yard")
	if not arena.economy.quote(me().team, design).ok and p.has_method("_home") and not p._home(me().team).is_empty():   # the money by itself pays what the store lacks
		var was := EconDefs.value_of(arena.economy.team_refined(me().team))
		var rows: Array = p._hits.filter(func(h): return is_equal_approx(h[0].size.y, 32.0))
		rows.sort_custom(func(a, b): return a[0].position.y < b[0].position.y)
		if not rows.is_empty():
			await _click_at(p, rows[0][0])
			await wait(1.0)
		qa("match_buy", {"design": design, "rows": rows.size(), "store_was": roundi(was), "store": roundi(EconDefs.value_of(arena.economy.team_refined(me().team))), "scrip": roundi(p._scrip(me().team))})
	var fa := Time.get_ticks_msec()
	await frames(10)
	qa("yard_cost", {"ms_a_picture": (Time.get_ticks_msec() - fa) / 10.0})
	var c := await _click_yard_rect(38.0)
	qa("match_print", {"design": design, "clicked": c, "quote": arena.economy.quote(me().team, design).value, "bank": arena.economy.team_refined(me().team)})
	await wait(0.6)
	await tap(KEY_Y)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	return c != ""


func _yard_panel() -> Node:
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Control and n.is_visible_in_tree() and "_hits" in n and str(n.get_script().resource_path).ends_with("shipyard_panel.gd"):
			return n
		stack.append_array(n.get_children())
	return null


## Y and the TAKE row of one ship; the wheel when it stands further down.
func _m_take(id: int) -> bool:
	await tap(KEY_Y)
	await wait(1.0)
	var p := _yard_panel()
	var ok := false
	var said := "no yard"
	var dock: Array = [] if p == null else p._hits.filter(func(h): return h[1] is Callable and is_equal_approx(h[0].size.y, 34.0) and id in (h[1] as Callable).get_bound_arguments())
	if not dock.is_empty():   # v0.23: a ship at my dock in a fight has its own row on top, 10 s on foot
		said = "dock row, %s" % str(p.fly_said.get(id, ""))
		await _click_at(p, dock[0][0])
		var tk := now_s()
		while now_s() - tk < 14.0 and int(me().get("ship", 0)) != id and (now_s() - tk < 1.5 or not me().get("over", []).is_empty()):
			await _m_tick()
		ok = int(me().get("ship", 0)) == id
	elif p != null:
		var all: Array = p.take_rows(arena, int(me().team), int(me().get("ship", 0)), arena.economy.view.snap.get("parked", []))
		var k: int = all.find_custom(func(w): return id in w.ids)
		said = "%d of %d" % [k + 1, all.size()]
		for turn in 8:
			var rows: Array = p._hits.filter(func(h): return is_equal_approx(h[0].size.y, 26.0))
			rows.sort_custom(func(a, b): return a[0].position.y < b[0].position.y)
			rows = rows.slice(-mini(rows.size(), all.size() - int(p._take_scroll)))
			var at: int = k - int(p._take_scroll)
			if k < 0 or rows.is_empty():
				break
			if at >= 0 and at < rows.size():
				await _click_at(p, rows[at][0])
				await wait(0.8)
				ok = int(me().get("ship", 0)) == id
				break
			await _wheel_at(p, p._take_area, MOUSE_BUTTON_WHEEL_DOWN if at > 0 else MOUSE_BUTTON_WHEEL_UP)
			await wait(0.3)
	qa("match_take", {"id": id, "row": said, "ok": ok, "seat": me().get("seat", "")})
	if _yard_panel() != null:
		await tap(KEY_Y)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	return ok


func _wheel_at(n: Control, rc: Rect2, button: MouseButton) -> void:
	var at: Vector2 = n.get_global_transform_with_canvas() * rc.get_center()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.warp_mouse(at)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.position = at
		e.global_position = at
		e.pressed = down
		Input.parse_input_event(e)
		await frames(2)


## A frame of ours stands still for want of a material ("" = none does).
func _m_short(team: int) -> String:
	if multiplayer.is_server():
		for j in arena.economy.prints:
			if j.team == team and str(j.get("short", "")) != "":
				return str(j.short)
		return ""
	for j in arena.economy.view.snap.get("jobs", []):
		if j[0] == team and j.size() > 10 and str(j[10]) != "":
			return str(j[10])
	return ""


## The yard's row says what the ship waits for: that is what I cut, next door if
## there is none here. "" = whatever lies near.
func _m_wanted(team: int, s: Node) -> String:
	var kind := _m_short(team)
	var ec = arena.economy
	var gx = arena.galaxy
	if kind == "":
		return ""
	var there := {}
	for k in ec.rock_info.size():
		if str(ec.rock_info[k].material) == kind and ec.asteroids.minable(k) and float(ec.rock_info[k].amount) >= 20.0:
			there[int(ec.rock_info[k].system)] = true
	var here: int = gx.ship_system(s)
	if there.has(here):
		return kind
	var near: Array = there.keys().filter(func(y): return gx.route(here, y).size() == 1)
	qa("match_wanted", {"kind": kind, "here": here, "in": there.keys(), "goes_to": near.slice(0, 1)})
	if near.is_empty():
		return ""
	goal_override = near[0]
	travel_only = true
	await phase_travel(300.0)
	travel_only = false
	goal_override = -1
	return kind if ship() == s and gx.ship_system(s) == near[0] else ""


## Buys what the frame waits for with the money that came by itself, 50 at a time.
func _m_market(kind: String) -> void:
	if not kind in ["ferrite", "volatiles"]:
		return
	_m_do("shipyard")
	await tap(KEY_Y)
	await wait(1.0)
	var p := _yard_panel()
	var n := 0
	var before: float = p._scrip(me().team) if p != null else 0.0
	while p != null and n < 6:
		var bs: Array = p._hits.filter(func(h): return is_equal_approx(h[0].size.x, 146.0) and is_equal_approx(h[0].size.y, 24.0))
		var hit: Array = bs.filter(func(h): return _m_buy_x.has(kind) and absf(h[0].position.x - _m_buy_x[kind]) < 5.0)
		if hit.is_empty():   # dim: sold out, or not enough money
			break
		await _click_at(p, hit[0][0])
		await wait(0.6)
		n += 1
	qa("match_market", {"for": kind, "clicks": n, "scrip_before": roundi(before), "after": roundi(p._scrip(me().team)) if p != null else -1})
	if _yard_panel() != null:
		await tap(KEY_Y)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _click_at(n: Control, rc: Rect2) -> void:
	var at: Vector2 = n.get_global_transform_with_canvas() * rc.get_center()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Input.warp_mouse(at)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = at
	e.global_position = at
	e.pressed = true
	Input.parse_input_event(e)
	await frames(2)
	var u := e.duplicate()
	u.pressed = false
	Input.parse_input_event(u)


func _m_fight(secs: float) -> void:
	_m_do("fight")
	var foes := _m_threats(1800.0)
	if foes.is_empty():
		return
	_first_foes = foes.map(func(e): return e.ship_id)
	var had := qa_secs
	qa_secs = secs
	await scene_alone()
	qa_secs = had
	_first_foes = []
	crew_urgent = false


func scene_match() -> void:
	if DisplayServer.get_name().begins_with("head"):
		get_window().size = Vector2i(1280, 720)
		await frames(3)
	qa("window", {"win": str(get_window().size), "view": str(get_viewport().get_visible_rect().size)})
	var gx = arena.galaxy
	var ec = arena.economy
	var mr = arena.match_rules
	var team: int = me().team
	var friends := int(_qa_opt("friends", "0"))
	if multiplayer.is_server() and friends > 0:   # they join over LAN; then they are put on my team, each in a ship of ours
		var w0 := wall_s()
		var there := func(): return arena.crew.keys().filter(func(q): return q != 1 and BotBoard.person(arena.crew[q]))
		while there.call().size() < friends and wall_s() - w0 < 240.0:
			await get_tree().physics_frame
		await wait(1.0)
		for q in there.call():
			arena.crew[q].team = team
			var free := 0
			for id in arena.ships:
				var o = arena.ships[id]
				if free == 0 and o.alive and o.team == team and not MatchRules.is_base(o) and not arena.seat_taken(id, "helm"):
					free = id
			if free == 0:   # they joined the other team first: a shuttle of ours at our base, as the start gives everybody
				var hb = _base_of(team)
				free = arena.spawn_design(team, "Mosquito", hb.global_position + Vector3(0, hb.radius + 60.0, 0), 0.0, 0, DesignLib.get_design("Mosquito"), hb.system)
			ec.parked.erase(free)
			arena._put_in_seat(q, free, "helm")
		arena._sync_crew.rpc(arena.crew)
		qa("match_friends", {"n": there.call().size(), "waited_wall": roundi(wall_s() - w0), "crew": arena.crew.keys().map(func(q): return "%d t%d %s" % [q, arena.crew[q].team, arena.crew[q].seat])})
	elif not multiplayer.is_server():
		Net.session_failed.connect(func(why): print("[qa] {\"kind\":\"match_cut_off\",\"why\":\"%s\",\"t\":%d}" % [why, Time.get_ticks_msec() / 1000]))
		await wait(6.0)
		team = me().team
	var want := Array(_qa_opt("want", "Ranger,Ranger,Vanguard").split(","))
	if _qa_opt("role", "") == "home":
		await _m_home(want)
		return
	if _qa_opt("raid-at", "") != "" and multiplayer.is_server():
		_m_stage_raid(float(_qa_opt("raid-at", "0")), team)
		while "--qa-hostmend" in OS.get_cmdline_user_args() and now_s() < qa_secs:   # I am the one who mends, nothing else
			await _m_tick()
			if _mend_on:
				if alive_on_ship():
					await _m_defend(team)
				else:
					await wait(0.5)
	var n := 0
	var raids := 0
	qa("match", {"team": team, "ship": ship().display_name(), "home": _base_of(team).system, "teams": arena.team_count(), "bank": ec.team_refined(team), "my_ships": arena.ships.values().filter(func(o): return o.team == team).map(func(o): return "%s%s" % [o.display_name(), " parked" if ec.is_parked(o.ship_id) else ""]),
		"foes": arena.ships.values().filter(func(o): return o.team != team and o.team < 8).map(func(o): return "%d %s" % [o.team, o.display_name()]), "race": str(me().get("race", ""))})
	while now_s() < qa_secs and not mr.out.has(team) and int(mr.winner) == -2:
		await _m_tick()
		if await _m_defend(team):
			continue
		if me().get("eva", false) and float(me().get("dead", 0.0)) <= 0.0:
			_m_do("outside")
			await _eva_home(60.0)
			continue
		var lead = _m_leader_ship()
		var aboard = mine_now()
		if lead != null and aboard == lead and alive_on_ship():
			await _m_gunner(lead)
			continue
		var on_base: bool = walk_ship() != null and walk_ship().design.get("base", false)
		if not alive_on_ship() or on_base or ship() == null and walk_ship() == null:
			_m_do("dead or without a ship")
			if not alive_on_ship():
				stats.deaths += 1
				qa("match_dead", {"min": snappedf(now_s() / 60.0, 0.1), "cause": str(me().get("cause", "")), "by": "%s / %s" % [me().get("ended", ""), me().get("ended_part", "")]})
				await shot("dead")
				var d0 := now_s()
				while not alive_on_ship() and now_s() - d0 < 180.0 and not mr.out.has(team):
					await _m_tick()
				qa("match_back", {"after": roundi(now_s() - d0), "on": walk_ship().display_name() if walk_ship() != null else (ship().display_name() if ship() != null else "nothing")})
				continue
			if not await wait_respawn(200.0):
				issue("match: no ship within 200 s after a death")
			else:
				qa("match_ship", {"min": snappedf(now_s() / 60.0, 0.1), "ship": ship().display_name()})
			continue
		if ship() == null or me().get("seat", "") != "helm":
			if not await go_sit("helm"):
				await phase_crew(8.0)
			continue
		var s = ship()
		var near := _m_threats(1500.0)
		if _m_mate != 0 and not (arena.crew.has(_m_mate) and s.ship_id in [int(arena.crew[_m_mate].get("ship", 0)), int(arena.crew[_m_mate].get("walk", 0))]):
			_m_mate = 0
		if not near.is_empty() and _m_armed(s):
			qa("match_fight", {"min": snappedf(now_s() / 60.0, 0.1), "me": s.display_name(), "foes": near.map(func(e): return "%d %s" % [e.team, e.display_name()])})
			_m_once("first fight", {"foes": near.size()})
			await _m_fight(200.0)
			qa("match_fight_end", {"min": snappedf(now_s() / 60.0, 0.1), "up": is_instance_valid(s) and s.alive, "me": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) else 0.0})
			if is_instance_valid(s) and s.alive and walk_ship() == null and ship() != null and _jobs(s).size() > 0:
				_m_do("carrying")
				await phase_crew(45.0)
			continue
		if not near.is_empty():
			_m_once("chased while mining", {"foes": near.map(func(e): return e.display_name())})
		if _jobs(s).size() >= 3 or _jobs(s).any(func(j): return j[1] == 2):
			_m_do("carrying")
			crew_urgent = false
			await phase_crew(40.0)
			await go_sit("helm")
			continue
		var miner: bool = s.types.has("mining")
		var docked: bool = ec.docked_base(s) != null
		var mine_ships: Array = arena.ships.values().filter(func(o): return is_instance_valid(o) and o.alive and o.team == team and not ec.is_base(o) and o != s and not arena.seat_taken(o.ship_id, "helm"))
		var warship := func(o): return _m_armed(o) and EconDefs.design_value(o.design) >= 900.0
		var war: Array = mine_ships.filter(func(o): return warship.call(o) and o.health_fraction() > 0.6)
		var miners: Array = mine_ships.filter(func(o): return o.types.has("mining"))
		var busy: bool = _m_printing(team)
		if lead != null and docked and _m_goods(s) < 5.0 and lead.global_position.distance_to(s.global_position) < 2500.0 and lead.seats().any(func(st): return not arena.seat_taken(lead.ship_id, st)):
			_m_do("shipyard")
			if await _m_take(lead.ship_id):
				_m_once("friend aboard the warship", {"ship": lead.display_name(), "seat": me().get("seat", "")})
			else:
				await wait(3.0)
			continue
		if not miner and not warship.call(s) or not miner and s.health_fraction() < 0.6:   # home, to get something better
			if not docked:
				await _m_dock()
				if ship() == s and ec.docked_base(s) == null and s.health_fraction() < 0.6:
					await wait(1.0)
				continue
			if not war.is_empty() and multiplayer.is_server():
				_m_do("shipyard")
				await _m_take(war[0].ship_id)
				continue
			if not miners.is_empty():
				_m_do("shipyard")
				if await _m_take(miners[0].ship_id):
					_m_once("first miner", {"ship": miners[0].display_name()})
				continue
			if not busy:
				if not await _m_yard(_qa_opt("miner", "Gleaner")):
					await wait(5.0)
				continue
			_m_do("waiting for a print")
			await wait(1.0)
			_m_line()
			continue
		if docked and _m_short(team) != "" and ec.home != null and ec.merchants.team_scrip(team) > 150.0 and now_s() - _m_bought > 45.0:
			_m_bought = now_s()
			await _m_market(_m_short(team))
		if miner:
			if docked and _m_goods(s) < 5.0:
				if not war.is_empty() and multiplayer.is_server():
					war.sort_custom(func(a, b): return EconDefs.design_value(a.design) > EconDefs.design_value(b.design))
					_m_do("shipyard")
					if await _m_take(war[0].ship_id):
						_m_once("first warship", {"ship": war[0].display_name()})
						await wait(2.0)
						await phase_crew(20.0)
						await go_sit("helm")
						continue
				if not busy and multiplayer.is_server() and _m_can(team, want[mini(n, want.size() - 1)]):
					var w: String = want[mini(n, want.size() - 1)]
					if await _m_yard(w):
						_m_once("first print", {"what": w})
						n += 1
			if _m_goods(s) > 5.0 and (ec.store().room_for(s, Items.ore("ferrite")) < 20.0 or not near.is_empty() or s.health_fraction() < 0.7):
				await _m_dock()
				continue
			var had := _m_goods(s)
			_m_kind = await _m_wanted(team, s)
			await _m_mine(420.0)
			_m_kind = ""
			if ship() == s and _m_goods(s) > 5.0:
				await _m_dock()
			elif ship() == s and _m_goods(s) <= had:
				await wait(1.0)
			continue
		# In a warship: mend and fill up at the dock, then raid.
		if docked and s.health_fraction() < 0.9 and now_s() - float(s.get_meta("qa_mend", now_s())) < 60.0:
			_m_do("at the dock")
			if not s.has_meta("qa_mend"):
				s.set_meta("qa_mend", now_s())
			await wait(3.0)
			_m_line()
			continue
		s.remove_meta("qa_mend")
		var pals: Array = arena.crew.keys().filter(func(q): return q != 1 and BotBoard.person(arena.crew[q]) and arena.crew[q].team == team).slice(int(_qa_opt("stay", "0")))
		var with_me := func(): return pals.filter(func(q): return arena.crew.has(q) and s.ship_id in [int(arena.crew[q].get("ship", 0)), int(arena.crew[q].get("walk", 0))])
		if docked and with_me.call().size() < mini(pals.size(), s.seats().size() - 1):   # all aboard?
			_m_do("waiting for my friends")
			var p0 := now_s()
			while now_s() - p0 < 240.0 and ship() == s and with_me.call().size() < mini(pals.size(), s.seats().size() - 1) and _m_threats(1500.0).is_empty():
				await _m_tick()
			qa("match_aboard", {"friends": with_me.call().size(), "of": pals.size(), "waited": roundi(now_s() - p0)})
		_m_mate = with_me.call()[0] if not with_me.call().is_empty() else 0
		raids += 1
		_m_do("raid")
		_m_once("first raid leaves", {"ship": s.display_name()})
		qa("match_raid", {"n": raids, "min": snappedf(now_s() / 60.0, 0.1), "ship": s.display_name()})
		await phase_core(minf(600.0, qa_secs - now_s()))
		_m_line()
	_m_do("")
	qa("match_end", {"min": snappedf(now_s() / 60.0, 0.1), "out": str(mr.out), "mine_out": mr.out.has(team), "first": _m_first, "raids": raids, "deaths": stats.deaths, "spent": _m_spent, "words": _key_words()})
	RenderingServer.render_loop_enabled = true
	await shot("match_end")


## My team is out: ten minutes as a watcher (--galaxy --economy --teams=4).
## --qa-out-at=600: the match runs that long first, my ship parked at home.
## Q and E like a person: on when nothing has happened for a while. A line every
## 5 s (what the watched ship does), a still every 30 s and at everything new.
## --qa-do=jump|capture|map|end|free stages one thing at once.
func scene_watch() -> void:
	var rules = arena.match_rules
	var team: int = me().team
	var do := _qa_opt("do", "")
	var out_at := float(_qa_opt("out-at", "30"))
	qa("watch", {"team": team, "teams": arena.team_count()})
	if "--qa-rich" in OS.get_cmdline_user_args():   # as if it were minute 20: warships, and nobody waits with patrols
		Net.settings["bot_patrol_minute"] = 0.0
		BotBoard.FIRST = 0.0
		for tm in arena.team_count():
			var hb = _base_of(tm)
			for g in ["Ranger", "Ranger", "Vanguard"]:
				var gid: int = arena.spawn_design(tm, g, hb.global_position + Vector3(0, 0, hb.radius + 300.0).rotated(Vector3.UP, randf() * TAU), 0.0, 0, DesignLib.get_design(g), hb.system)
				arena.economy.parked.erase(gid)
				stock_ship(arena.ships[gid])
	while now_s() < out_at and rules.winner == -2:
		await wait(5.0)
	if ship() != null:
		var f: Node = ship()
		if "--qa-near" in OS.get_cmdline_user_args():   # out in space, not at the dock
			f.global_position += Vector3(0, 900, 0)
	await wait(1.0)
	var by: int = (team + 1) % arena.team_count()
	var bodies: Array = arena.ships.values().filter(func(o): return o.alive and o.team == team).map(func(o): return o.ship_id)
	rules._eliminate(team, "CORE broke in %s's vault" % Clarity.TEAM_NAMES[by])
	var w = ctl().watching
	var t0 := now_s()
	await wait(0.6)
	await shot("w_out_0")
	await wait(3.0)
	await shot("w_out_3")
	qa("watch_out", {"on": w.on(), "seat": me().get("seat", ""), "ship": me().get("ship", 0), "walk": me().get("walk", 0)})
	while ctl().watched() == null and now_s() - t0 < 20.0:
		await get_tree().physics_frame
	qa("watch_first", {"after": snappedf(now_s() - t0, 0.1), "said": w.said, "ship": ctl().watched().display_name() if ctl().watched() != null else "none"})
	await wait(1.0)
	await shot("w_first")
	if do != "":
		await call("_watch_" + do, w)
		return
	if "--qa-two-out" in OS.get_cmdline_user_args():
		_watch_second(rules, team)
	var last_line := -9.0
	var last_shot := now_s()
	var win_on := false
	var win_t := now_s()
	var blinks := []
	var last_new := now_s()
	var last_id := 0
	var hist := {"fight": 0.0, "moving": 0.0, "still": 0.0, "dark": 0.0}
	var dull := 0.0
	var worst_dull := 0.0
	var words := {}
	while now_s() - t0 < 600.0 and rules.winner == -2:
		var b0 := now_s()
		await get_tree().physics_frame
		var dt := now_s() - b0
		var s = ctl().watched()
		var kind := "dark"
		if s != null:
			kind = "fight" if ShipSystems.in_fight(s, arena) else ("moving" if s.velocity.length() > 8.0 else "still")
		hist[kind] += dt
		dull = dull + dt if kind in ["still", "dark"] else 0.0
		worst_dull = maxf(worst_dull, dull)
		var tv: bool = ctl()._target_view != null and ctl()._target_view.is_visible_in_tree()
		if tv != win_on:
			win_on = tv
			blinks.append(snappedf(now_s() - win_t, 0.1))
			win_t = now_s()
		if s != null and s.ship_id != last_id:
			last_id = s.ship_id
			last_new = now_s()
			qa("watch_ship", {"at": roundi(now_s() - t0), "said": w.said, "kind": kind, "eyes": arena.eyes(multiplayer.get_unique_id())})
		if now_s() - last_line > 5.0:
			last_line = now_s()
			var tx: Array = _screen_words()
			for q in tx:
				if not words.has(q):
					words[q] = roundi(now_s() - t0)
			qa("watch_5s", {"at": roundi(now_s() - t0), "said": w.said, "kind": kind, "speed": roundi(s.velocity.length()) if s != null else -1, "hull": snappedf(s.health_fraction(), 0.01) if s != null else -1.0,
				"foes": arena.ships.values().filter(func(e): return s != null and e.alive and e.team != s.team and e.team != 9 and e.global_position.distance_to(s.global_position) < 2000.0).size()})
		if now_s() - last_shot > 30.0 or kind == "fight" and now_s() - last_shot > 12.0:
			last_shot = now_s()
			await shot("w_%d_%s" % [roundi(now_s() - t0), kind])
		if kind != "fight" and now_s() - last_new > 20.0:   # a person looks on
			last_new = now_s()
			await tap(KEY_E if randf() < 0.75 else KEY_Q)
			await wait(0.8)
	qa("watch_end", {"secs": roundi(now_s() - t0), "time": hist, "longest_dull": roundi(worst_dull), "window_changes": blinks.size(), "window_shorter_than_2s": blinks.filter(func(q): return q < 2.0).size(), "window_spells": blinks.slice(0, 80), "words": words.keys(), "winner": rules.winner,
		"mine_left": bodies.filter(func(i): return arena.ships.has(i) and arena.ships[i].alive and arena.ships[i].team == team).size(), "mine": bodies.size()})
	await shot("w_end")


## Every label text on the screen (what is drawn by hand is not in it).
func _screen_words() -> Array:
	var out := []
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label and n.is_visible_in_tree() and n.modulate.a > 0.1 and str(n.text) != "":
			out.append(str(n.text).replace("\n", " / ").left(110))
		stack.append_array(n.get_children())
	return out


## E till the watched ship is a ship (no base) that a test can use.
func _watch_a_ship() -> Node:
	for k in 12:
		var s = ctl().watched()
		if s != null and not MatchRules.is_base(s):
			return s
		await tap(KEY_E)
		await wait(1.5)
	return ctl().watched()


func _watch_map(_w) -> void:
	await _watch_a_ship()
	await tap(KEY_M)
	await wait(1.0)
	await shot("map")
	key(KEY_CTRL, true)
	await wait(1.0)
	await shot("map_ctrl")
	key(KEY_CTRL, false)
	await tap(KEY_E)
	await wait(1.5)
	await shot("map_after_e")
	await tap(KEY_M)
	await wait(1.0)
	await shot("map_closed")
	for k in [KEY_T, KEY_Y, KEY_F, KEY_G, KEY_R, KEY_J, KEY_K, KEY_B, KEY_N, KEY_H, KEY_V, KEY_X, KEY_C, KEY_P, KEY_L, KEY_U, KEY_I, KEY_O, KEY_SPACE]:   # keys of the game do nothing here
		var before := _screen_words()
		await tap(k)
		await wait(0.5)
		var after := _screen_words()
		var fresh: Array = after.filter(func(q): return not q in before)
		qa("watch_key", {"key": OS.get_keycode_string(k), "new_words": fresh.slice(0, 4), "body": [me().get("ship", 0), me().get("walk", 0)], "yard": _yard_panel() != null})
		if _yard_panel() != null or not fresh.is_empty():
			await shot("key_%s" % OS.get_keycode_string(k))
			await tap(k)
			await wait(0.4)
	await tap(KEY_TAB)
	await wait(0.4)
	await click(MOUSE_BUTTON_LEFT)
	await click(MOUSE_BUTTON_RIGHT)
	await wait(0.5)
	await shot("after_keys")


func _watch_jump(w) -> void:
	var s = await _watch_a_ship()
	var gx = arena.galaxy
	var here: int = gx.ship_system(s)
	var to: int = gx.system(here).links[0]
	s.global_position = gx.jump_point(here, to) + Vector3(0, 0, 200)
	s.velocity = Vector3.ZERO
	await wait(1.0)
	await shot("jump_before")
	var t0 := now_s()
	var said := {}
	while now_s() - t0 < 60.0 and is_instance_valid(s) and s.alive:
		if gx.ship_system(s) == here:
			s.global_position = gx.jump_point(here, to) + Vector3(0, 0, 120)
			s.velocity = Vector3.ZERO
			if s.jump_charge > 0.0 or gx.jumping.has(s.ship_id):
				await wait(0.5)
				continue
			var no: String = gx.begin_jump(s, to)
			if no == "use the hyperdrive":
				arena.request_jump_for_test(s, to) if arena.has_method("request_jump_for_test") else gx.on_jump(s, to)
			if no != "":
				said["jump: " + no] = snappedf(now_s() - t0, 0.1)
		await wait(0.5)
		said[w.said] = snappedf(now_s() - t0, 0.1)
		if gx.ship_system(s) != here:
			break
	qa("watch_jump", {"jumped": is_instance_valid(s) and gx.ship_system(s) != here, "secs": snappedf(now_s() - t0, 0.1), "said": said})
	for k in 5:
		await shot("jump_%d" % k)
		await wait(0.7)
	qa("watch_jump", {"now": w.said, "watched": ctl().watched() == s, "cam_from_ship": roundi(ctl()._camera.global_position.distance_to(s.global_position)) if is_instance_valid(s) else -1})


func _watch_capture(w) -> void:
	var s = await _watch_a_ship()
	var other: int = [0, 1, 2, 3].filter(func(t): return t != s.team and t != int(me().team) and t < arena.team_count())[0]
	qa("watch_capture", {"before": w.said, "to": other})
	await shot("cap_before")
	arena.economy.capture(s, other)
	for k in 8:
		await wait(0.9)
		qa("watch_capture", {"at": snappedf(k * 0.9 + 0.9, 0.1), "said": w.said, "ship_team": s.team})
		await shot("cap_%d" % k)
	# and one that dies while I look at it
	var d = await _watch_a_ship()
	qa("watch_die", {"before": w.said})
	d.damage_module(d.types.find("helm"), 99999.0, 0.0, arena)
	for i in d.types.size():
		if is_instance_valid(d) and d.alive:
			d.damage_module(i, 99999.0, 0.0, arena)
	for k in 8:
		await wait(0.9)
		qa("watch_die", {"at": snappedf(k * 0.9 + 0.9, 0.1), "said": w.said})
		await shot("die_%d" % k)


func _watch_end(w) -> void:
	await _watch_a_ship()
	var rules = arena.match_rules
	var left: Array = range(arena.team_count()).filter(func(t): return not rules.out.has(t))
	while left.size() > 1:
		var t: int = left.pop_back()
		rules._eliminate(t, "CORE broke in %s's vault" % Clarity.TEAM_NAMES[left[0]])
		await wait(1.5)
		await shot("end_%s_out" % Clarity.TEAM_NAMES[t])
		await wait(5.0)
		await shot("end_%s_out_later" % Clarity.TEAM_NAMES[t])
		qa("watch_endstep", {"out": t, "said": w.said, "winner": rules.winner, "words": _screen_words()})
	for k in 5:
		await wait(2.0)
		await shot("end_page_%d" % k)
	qa("watch_endstep", {"said": w.said, "winner": rules.winner, "words": _screen_words()})


## The ships of a team that is out, for one still in: what do they look like?
func _watch_free(w) -> void:
	await wait(8.0)
	var mine: Array = arena.ships.values().filter(func(o): return o.alive and o.team == int(me().team) and not MatchRules.is_base(o))
	var s = await _watch_a_ship()
	qa("watch_free", {"left": mine.map(func(o): return "%s v %d seats %s" % [o.display_name(), roundi(o.velocity.length()), str(arena.drone_seats(o))])})
	if mine.is_empty():
		return
	s.global_position = mine[0].global_position + Vector3(0, 0, 350)
	s.velocity = Vector3.ZERO
	s.look_at(mine[0].global_position)
	await wait(2.0)
	await shot("free_far")
	s.global_position = mine[0].global_position + Vector3(0, 0, 120)
	await wait(2.0)
	await shot("free_near")


## Can a watcher still use the yard (Y): take a ship, print, open the builder?
func _watch_yard(w) -> void:
	await _watch_a_ship()
	await tap(KEY_Y)
	await wait(0.6)
	qa("watch_yard", {"open": _yard_panel() != null})
	if _yard_panel() == null:
		return
	var n0: int = arena.economy.prints.size()
	var c := await _click_yard_rect(38.0)
	await wait(1.0)
	qa("watch_yard", {"print_click": c, "prints_before": n0, "prints_after": arena.economy.prints.size()})
	await shot("yard_print")
	if _yard_panel() == null:
		await tap(KEY_Y)
		await wait(0.6)
	c = await _click_yard_rect(26.0)
	await wait(1.5)
	qa("watch_yard", {"take_click": c, "ship": me().get("ship", 0), "seat": me().get("seat", ""), "said": w.said, "on": w.on()})
	await shot("yard_take")
	if _yard_panel() != null:
		await tap(KEY_Y)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	key(KEY_W, true)
	await wait(6.0)
	key(KEY_W, false)
	qa("watch_yard", {"flies": roundi(ship().velocity.length()) if ship() != null else -1})
	await shot("yard_flies")


## I am still in, RED is out (--teams=4): fly to one of its ships, board it by
## hand and take it. --qa-gap=400: how far off I start. What does the screen say?
func scene_takefree() -> void:
	var team: int = me().team
	var rules = arena.match_rules
	var red: int = (team + 1) % arena.team_count()
	await wait(20.0)
	rules._eliminate(red, "CORE broke in %s's vault" % Clarity.TEAM_NAMES[team])
	await wait(1.0)
	await shot("t_news")
	await wait(5.5)
	await shot("t_free_news")
	var prize: Node = null
	for o in arena.ships.values():
		if o.alive and o.team == red and not MatchRules.is_base(o) and o.get("stowed") != true and (prize == null or o.health_fraction() > prize.health_fraction()):
			prize = o
	if prize == null:
		qa("take", {"none": true})
		return
	var gap := float(_qa_opt("gap", "300"))
	var sys: int = arena.galaxy.ship_system(prize)
	var dir := Vector3(0, 0.2, 1).normalized()
	var id: int = arena.spawn_design(team, _qa_opt("ship", "Ranger"), prize.global_position + dir * gap, 0.0, 0, DesignLib.get_design(_qa_opt("ship", "Ranger")), sys)
	await wait(0.5)
	arena._put_in_seat(multiplayer.get_unique_id(), id, "helm")
	arena._sync_crew.rpc(arena.crew)
	await wait(1.5)
	var s = ship()
	var t0 := now_s()
	qa("take", {"prize": prize.display_name(), "drifts": roundi(prize.velocity.length()), "seats": arena.drone_seats(prize), "gap": roundi(gap), "base_near": arena.ships.values().filter(func(b): return MatchRules.is_base(b) and b.team == red).map(func(b): return roundi(b.global_position.distance_to(prize.global_position)))})
	await shot("t_far")
	# The game's own way: lock it, hold W till the ship stands beside it.
	var told := 0.0
	while now_s() - t0 < 150.0 and ship() == s and s.global_position.distance_to(prize.global_position) > s.radius + prize.radius + 22.0:
		await get_tree().physics_frame
		await tick("take")
		if now_s() - told > 8.0:
			told = now_s()
			qa("take_way", {"s": roundi(now_s() - t0), "gap": roundi(s.global_position.distance_to(prize.global_position)), "v": roundi(s.velocity.length()), "its_v": roundi(prize.velocity.length()), "locked": ctl().pilot_locked()})
		if not ctl().pilot_locked():
			steer_to(prize.global_position)
			if nose_error_to(prize.global_position) < 10.0 and Engine.get_physics_frames() % 40 == 0:
				await click(MOUSE_BUTTON_RIGHT)
			continue
		key(KEY_W, true)
	key(KEY_W, false)
	await wait(3.0)
	qa("take", {"beside": roundi(s.global_position.distance_to(prize.global_position)), "secs": roundi(now_s() - t0)})
	await shot("t_beside")
	await tap(Keybinds.key("man"))
	await wait(1.0)
	var hatch = null
	for k in s.doors:
		if Interior.is_hatch(k) and Interior.walkable(s, Vector3i(k.x, k.y, k.z)):
			hatch = k
	if hatch == null or not await walk_to(Vector3i(hatch.x, hatch.y, hatch.z), 30.0, "to_hatch"):
		qa("take", {"why": "no way to my hatch"})
		return
	await tap(Keybinds.key("use"))
	await wait(0.6)
	qa("take", {"outside": me().get("eva", false), "secs": roundi(now_s() - t0)})
	await shot("t_outside")
	await _eva_home(80.0, prize)
	await wait(0.5)
	qa("take", {"aboard": walk_ship().display_name() if walk_ship() != null else "nowhere", "secs": roundi(now_s() - t0), "words": _screen_words()})
	await shot("t_aboard")
	if walk_ship() != prize:
		return
	var helm := Interior.seat_tile(prize, "helm")
	for k in 6:   # the owners' doors stay shut: break one, walk on
		if await walk_to(helm, 60.0, "to_cockpit") or walk_ship() != prize:
			break
		var said := _screen_words()
		key(KEY_R, true)
		await wait(4.5)
		key(KEY_R, false)
		qa("take", {"door": k, "at": str(my_tile()), "hp": snappedf(float(me().get("hp", -1.0)), 0.01), "words": said.slice(0, 5)})
	await wait(0.4)
	qa("take", {"in_cockpit": my_tile() == helm, "secs": roundi(now_s() - t0), "hp": snappedf(float(me().get("hp", -1.0)), 0.01)})
	await shot("t_cockpit")
	await tap(Keybinds.key("man"))
	await wait(1.0)
	await shot("t_taking")
	var t1 := now_s()
	while now_s() - t1 < 40.0 and prize.team != team:
		await get_tree().physics_frame
	qa("take", {"mine": prize.team == team, "hold": snappedf(now_s() - t1, 0.1), "secs": roundi(now_s() - t0), "name": prize.display_name(), "me": [me().get("ship", 0), me().get("walk", 0), me().get("seat", "")]})
	await wait(1.0)
	await shot("t_mine")
	if ship() == null:
		await go_sit("helm")
	key(KEY_W, true)
	await wait(5.0)
	key(KEY_W, false)
	qa("take", {"flies": roundi(ship().velocity.length()) if ship() != null else -1, "ship": ship().display_name() if ship() != null else "none", "value": EconDefs.design_value(prize.design)})
	await shot("t_flies")


## The team I watch goes out too, two minutes later: its last ship under my eyes.
func _watch_second(rules: Node, team: int) -> void:
	await wait(120.0)
	var s = ctl().watched()
	if s == null or rules.winner != -2:
		return
	var t: int = s.team
	qa("watch_second", {"goes_out": Clarity.TEAM_NAMES[t], "said": ctl().watching.said})
	for id in arena.ships.keys():   # nothing left: ships, then the Outpost, the one I look at last
		var o = arena.ships.get(id)
		if o != null and is_instance_valid(o) and o.alive and o.team == t and o != s:
			o.damage_module(maxi(o.types.find("helm"), 0), 99999.0, 0.0, arena)
			for i in o.types.size():
				if is_instance_valid(o) and o.alive:
					o.damage_module(i, 99999.0, 0.0, arena)
	await wait(4.0)
	await shot("w_second_last")
	for i in s.types.size():
		if is_instance_valid(s) and s.alive:
			s.damage_module(i, 99999.0, 0.0, arena)
	for k in 8:
		await wait(1.2)
		qa("watch_second", {"at": k, "said": ctl().watching.said, "out": rules.out.keys(), "eyes": arena.eyes(multiplayer.get_unique_id())})
		await shot("w_second_%d" % k)


## The way out of the match for a watcher: Esc, its page, back again.
func _watch_esc(w) -> void:
	await _watch_a_ship()
	await tap(KEY_ESCAPE)
	await wait(0.8)
	qa("watch_esc", {"buttons": _button_texts(), "said": w.said})
	await shot("esc")
	await tap(KEY_ESCAPE)
	await wait(0.8)
	qa("watch_esc", {"closed": _button_texts().is_empty(), "said": w.said})
	await tap(KEY_E)
	await wait(1.0)
	await shot("esc_after_e")
	await tap(KEY_ESCAPE)
	await wait(0.8)
	var out := _click_button_starting(["Leave match"])
	await wait(1.5)
	qa("watch_esc", {"clicked": out, "scene": str(get_tree().current_scene.name) if get_tree().current_scene != null else "none", "buttons": _button_texts().slice(0, 8)})
	await shot("left")


## Who gives itself away in a dark nebula? (--galaxy --home-type=rogue): a ship
## of the other team stands there at four distances, with power and without.
func scene_fogsign() -> void:
	var gx = arena.galaxy
	var at := Vector3.INF
	var sys := -1
	for k in gx.system_count():
		for f in gx.system(k).features:
			if f.kind == "nebula_dark" and sys < 0:
				at = gx.phenomena.Gen.feature_pos(f, gx.phenomena.clock())
				sys = k
	qa("fogsign", {"systems": range(gx.system_count()).map(func(k): return [gx.system(k).type, gx.system(k).features.map(func(f): return f.kind)]), "in": sys})
	if sys < 0:
		qa("fogsign", {"none": true})
		return
	var s = await scene_ship(_qa_opt("ship", "Ranger"), sys, at, at + Vector3(0, 0, -100))
	var foe_team: int = (me().team + 1) % arena.team_count()
	var foe_id: int = arena.spawn_design(foe_team, _qa_opt("foe", "Dart"), gx.to_world(sys, at + Vector3(0, 0, -280)), 0.9, 0, DesignLib.get_design(_qa_opt("foe", "Dart")), sys)
	await wait(2.0)
	var foe = arena.ships[foe_id]
	var side := [Vector3(60, 22, 0), Vector3(-45, -14, 0), Vector3(35, -20, 0), Vector3(-25, 12, 0)]
	for power in [true, false]:
		if not power:
			for i in foe.types.size():
				if foe.types[i].begins_with("reactor"):
					foe.damage_module(i, 99999.0, 0.0, arena)
		for k in 4:
			var d: float = [280.0, 220.0, 160.0, 100.0][k]
			s.velocity = Vector3.ZERO
			s.global_position = gx.to_world(sys, at)
			s.look_at(s.global_position + Vector3(0, 0, -100), Vector3.UP)
			var w0 := now_s()
			while now_s() - w0 < 2.5 and is_instance_valid(foe) and foe.alive:   # held there: only the eye is asked
				foe.global_position = s.global_position + Vector3(0, 0, -d) + side[k] * d / 280.0
				foe.global_basis = Basis(Vector3.UP, 1.2)
				foe.velocity = Vector3.ZERO
				s.velocity = Vector3.ZERO
				await get_tree().physics_frame
			if not is_instance_valid(foe) or not foe.alive:
				qa("fogsign", {"foe": "gone"})
				return
			var on: Vector2 = get_viewport().get_camera_3d().unproject_position(foe.global_position)
			qa("fogsign", {"d": roundi(d), "power": foe.has_power(), "alive": foe.alive, "fog": Clarity.fog_kind, "limit": roundi(Clarity.fog_limit), "at": [roundi(on.x), roundi(on.y)], "seen": arena.seen_by(foe, me().team) if arena.has_method("seen_by") else "?"})
			await shot("fog_%d_%s" % [int(d), "on" if power else "off"])


## Does the gunner's view turn with the mouse far out (--qa-out=METRES)?
func scene_fargun() -> void:
	var sys: int = arena.galaxy.ship_system(ship())
	var d := float(_qa_opt("out", "200000"))
	var s = await scene_ship("Ranger", sys, Vector3(d, 0, d * 0.6), Vector3(d, 0, d * 0.6 - 100.0))
	arena._put_in_seat(multiplayer.get_unique_id(), s.ship_id, "gun1")
	arena._sync_crew.rpc(arena.crew)
	await wait(1.5)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var worst := 0.0
	for k in 12:
		for f in 10:
			var e := InputEventMouseMotion.new()
			e.relative = Vector2(60, 0)
			Input.parse_input_event(e)
			await get_tree().process_frame
		await wait(0.2)
		var aim: Vector3 = ctl()._aim_dir(s)
		var see: Vector3 = -get_viewport().get_camera_3d().global_basis.z
		worst = maxf(worst, rad_to_deg(aim.angle_to(see)))
		qa("fargun", {"aim": str(aim.snappedf(0.01)), "view": str(see.snappedf(0.01)), "apart_deg": roundi(rad_to_deg(aim.angle_to(see)))})
	qa("fargun_end", {"seat": me().get("seat", ""), "out": roundi(s.global_position.length()), "worst_deg": roundi(worst)})


## One ship looked at as its crew sees it (--galaxy --economy --qa-ship=Lancer):
## its card at the yard, each seat, and a walk through every room.
func scene_shiplook() -> void:
	var d := _qa_opt("ship", "Lancer")
	if ship() != null:
		await tap(KEY_Y)
		await wait(1.0)
		var p := _yard_panel()
		if p != null:
			for cat in p.CATEGORY_ORDER:
				if d in p._designs(cat):
					p.category = cat
					p.selected = d
					p._user_picked = true
			await wait(0.6)
			await shot("card")
			await tap(KEY_Y)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var hb = _base_of(me().team)
	var at: Vector3 = arena.galaxy.local_of(hb.global_position) + Vector3(0, 60, hb.radius + 260.0)
	var s = await scene_ship(d, int(hb.system), at, at + Vector3(100, 0, 0))
	await wait(1.0)
	await shot("helm")
	for seat in s.seats():
		if seat == "helm":
			continue
		arena._put_in_seat(multiplayer.get_unique_id(), s.ship_id, seat)
		arena._sync_crew.rpc(arena.crew)
		await wait(1.5)
		await shot("seat_%s" % seat)
	await tap(Keybinds.key("man"))
	await wait(1.0)
	var done := {}
	var missed := []
	for i in s.types.size():
		var ty: String = s.types[i]
		if done.has(ty) or ty in ["hull", "armor", "corridor"]:
			continue
		done[ty] = true
		var spots := reach_tiles(s, i)
		if spots.is_empty():
			missed.append(ty)
			continue
		if not await walk_to(spots[0], 40.0, "look"):
			missed.append(ty)
			continue
		await wait(0.6)
		await shot("room_%s" % ty)
	qa("shiplook", {"rooms": done.keys(), "no_way": missed, "seats": s.seats()})


# --- A field post raided by people (28 Dec) -------------------------------------
# --qa-scene=postraid --qa-ship=Ranger --qa-crew=N --qa-carry=N|-1
# --qa-wing=Ranger:2 --qa-adds=guns,shield [--qa-away=SECS]: I fly with real
# keys and mouse, bots play the other people of my team one seat each (helpers
# from the controls thread's Outpost raid), a seat without a person stays empty.
var _raid := {}

func _raid_people(s: Node, helm_by_bot: bool, crew: int, carry: float) -> void:
	s.set_meta("crew_rule", true)
	s.set_meta("crew_start", 0)
	var who: Array = CrewDrones.guns(s).slice(0, crew)
	if helm_by_bot:
		who = ["helm"] + who
	s.set_meta("dev_people", who)
	s._ctl_key = []
	if carry < 0.0:   # nobody to spare: the last gunner stands up and fetches when a gun runs low
		s.set_meta("haul_time", 5.0 * s.seats().size())
		_raid.fetch.append([s, who.duplicate(), false])
	elif carry > 0.0:
		s.set_meta("haul_time", 5.0 * s.seats().size() / carry)
		_raid.haul.append(s)


func _raid_haul() -> void:   # physics tick
	for f in _raid.fetch:
		var fs = f[0]
		if not is_instance_valid(fs) or not fs.alive or f[1].is_empty():
			continue
		var low := 1.0
		for k in fs.types.size():
			if fs.hp[k] > 0.0 and fs.store_max[k] > 0.0 and Defs.MODULES[fs.types[k]].has("weapon"):
				low = minf(low, fs.store[k] / fs.store_max[k])
		if not f[2] and low < 0.2 or f[2] and low > 0.8:
			f[2] = not f[2]
			fs.set_meta("dev_people", f[1].slice(0, -1) if f[2] else f[1].duplicate())
			fs._ctl_key = []
			_raid.away = int(_raid.get("away", 0)) + (1 if f[2] else 0)
		if f[2]:
			Supply._bot_haul(fs, get_physics_process_delta_time())
	for s in _raid.haul:
		if is_instance_valid(s) and s.alive:
			Supply._bot_haul(s, get_physics_process_delta_time())


func _raid_note() -> Dictionary:
	var out := []
	for s in _raid.ships:
		if not is_instance_valid(s) or not s.alive:
			out.append("lost")
			continue
		var guns := []
		var gone := {}
		for k in s.types.size():
			if Defs.MODULES[s.types[k]].has("weapon"):
				guns.append("%.0f/%.0f%s" % [s.store[k], s.store_max[k], "" if s.hp[k] > 0.0 else "X"])
			if s.hp[k] <= 0.0 and not s.ghost[k]:
				var f: String = Defs.family(s.types[k])
				if f in ["laser", "cannon", "rocket", "thruster", "shield", "reactor", "helm", "bridge", "command", "tractor", "battery", "missile"]:
					gone[f] = gone.get(f, 0) + 1
		out.append({"n": s.display_name(), "hp": _hp_frac(s), "guns": " ".join(guns), "gone": gone, "pow": snappedf(s.reactor_store, 0.1)})
	return {"ships": out}


func scene_postraid() -> void:
	var gx = arena.galaxy
	var mr = arena.match_rules
	_raid = {"haul": [], "ships": [], "fetch": []}
	var team: int = me().team
	var sys: Dictionary = (gx.data.systems.filter(func(x): return x.homes.is_empty() and x.type in ["common", "binary", "red_dwarf"]) + gx.data.systems.filter(func(x): return x.homes.is_empty()))[0]
	var at: Vector3 = gx.to_world(sys.id, Vector3(0, 5000, 0))
	for k in 60:   # open space, no world and no gate near
		at = gx.to_world(sys.id, Vector3(cos(k * 1.7), 0.15 * (k % 5), sin(k * 1.7)) * (5000.0 + 350.0 * k))
		if arena.economy.posts.refusal(1 - team, at, int(sys.id)) == "":
			break
	var p = arena.economy.posts.raise(1 - team, at, 0.0, int(sys.id))
	arena.economy.posts.finish(p)
	Net.settings.econ_bank = 1000000
	for what in Array(_qa_opt("adds", "").split(",", false)):
		if arena.economy.posts.buy(p, what):
			arena.economy.posts.finish(p)
	Storage.current.stock_default(p)
	var n := _qa_opt("ship", "Ranger")
	var out: Vector3 = {"side": Vector3(1, 0.1, 0.3), "front": Vector3(0.2, 0.1, -1), "back": Vector3(0.2, 0.1, 1), "left": Vector3(-1, 0.1, 0.3), "below": Vector3(0.5, -0.8, 0.3)}[_qa_opt("side", "side")].normalized()
	var id: int = arena.spawn_design(team, n, at + out * float(_qa_opt("from", "1100")), atan2(out.x, out.z), 0, DesignLib.get_design(n), int(sys.id))
	await wait(1.0)
	var s = arena.ships[id]
	stock_ship(s)
	arena._put_in_seat(multiplayer.get_unique_id(), id, "helm")
	arena._sync_crew.rpc(arena.crew)
	_raid.ships.append(s)
	_raid_people(s, false, int(_qa_opt("crew", "9")), float(_qa_opt("carry", "0")))
	var wing := _qa_opt("wing", "")
	for k in int(wing.get_slice(":", 1)) if wing != "" else 0:
		var wn := wing.get_slice(":", 0)
		var wid: int = arena.spawn_design(team, wn, s.global_position + s.global_basis.x * 90.0 * (k + 1), s.global_rotation.y, 0, DesignLib.get_design(wn), int(sys.id))
		await wait(0.3)
		var w = arena.ships[wid]
		stock_ship(w)
		_raid_people(w, true, 9, float(_qa_opt("carry", "0")))
		mr._bot_state[wid] = {"goal": "raid", "dest": at, "base": p.ship_id, "sys": int(sys.id), "at": 1e9}
		_raid.ships.append(w)
	get_tree().physics_frame.connect(_raid_haul)
	await wait(1.0)
	qa("postraid", {"ship": n, "people": s.get_meta("dev_people"), "wing": wing, "adds": _qa_opt("adds", ""), "parts": p.types.size(), "sys": sys.type, "m": roundi(s.global_position.distance_to(at))})
	_postraid_watch(p, s)
	_first_foes = [p.ship_id]
	await scene_alone()
	await wait(3.0)
	if _pr.silent > 0.0:
		await wait(12.0)
	qa("postraid_end", _postraid_note(p))


var _pr := {"t0": -1.0, "silent": -1.0}

func _postraid_note(p) -> Dictionary:
	var note := _raid_note()
	note["t"] = roundi(now_s() - _pr.t0) if _pr.t0 >= 0.0 else -1
	note["silent_at"] = _pr.silent
	note["shields"] = _raid.ships.map(func(w): return roundi(Array(w.shield_arc_hp).reduce(func(a, b): return a + b, 0.0)) if is_instance_valid(w) and w.alive else -1)
	note["shots"] = arena.sim_fired.duplicate()
	note["landed"] = arena.sim_landed.duplicate()
	note["me"] = "dead" if not alive_on_ship() else str(me().get("seat", ""))
	if is_instance_valid(p) and p.alive:
		note["post"] = snappedf(p.health_fraction(), 0.01)
		note["reactor"] = snappedf(p.hp[p.types.find("reactor")] / p.max_hp[p.types.find("reactor")], 0.01)
		note["post_guns"] = range(p.types.size()).filter(func(i): return Defs.MODULES[p.types[i]].has("weapon") and p.hp[i] > 0.0 and not p.ghost[i]).size()
		note["m"] = roundi(ship().global_position.distance_to(p.global_position)) if ship() != null else -1
	else:
		note["post"] = "gone"
	return note


func _postraid_watch(p, mine) -> void:
	var n := 0
	while true:
		await wait(0.5)
		if not is_instance_valid(p) or not p.alive:
			qa("postraid_gone", {"after": roundi(now_s() - _pr.t0), "valid": is_instance_valid(p)})
			break
		n += 1
		if _pr.t0 < 0.0 and p.health_fraction() < 0.999:
			_pr.t0 = now_s()
			qa("postraid_first_hit", _postraid_note(p))
		if _pr.silent < 0.0 and Hulk.is_wreck(p):
			_pr.silent = roundi(now_s() - _pr.t0)
			qa("postraid_silent", _postraid_note(p))
			await shot("silent")
			await wait(12.0)
			await shot("silent_12")
			qa_secs = 0.0   # scene_alone stops here
			return
		if n % 30 == 0:
			qa("pr", _postraid_note(p))



# --- A match through the fabricator (28 Dec) -------------------------------------
# --qa-scene=fabmatch: print a Forge at the yard, find the nearest rare rocks,
# cut them, feed the machine by hand, carry what it makes to where it belongs,
# go home, then play the match on (--qa-want).

func _fab_say(what: String, more := {}) -> void:
	more["what"] = what
	more["min"] = snappedf(now_s() / 60.0, 0.1)
	qa("fab", more)


## E held at a storage room until this kind is in my arms. True when it is.
func _fab_take(s: Node, kind: String) -> bool:
	for c in s.types.size():
		if s.hp[c] <= 0.0 or Defs.family(s.types[c]) != "cargo":
			continue
		for tile in reach_tiles(s, c).slice(0, 2):
			if not await walk_to(tile, 20.0, "fab_take") or walk_ship() != s:
				break
			var a: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
			_fab_words[str(a.get("text", "nothing"))] = true
			if a.get("do", "") == "econ_take" and Items.label(kind) in str(a.text):
				key(Keybinds.key("use"), true)
				await wait(4.0)
				key(Keybinds.key("use"), false)
				await wait(0.2)
				if me().get("item", {}).get("kind", "") == kind:
					return true
	return false


## What I carry goes into part i.
func _fab_put(s: Node, i: int) -> bool:
	for tile in reach_tiles(s, i).slice(0, 3):
		if not await walk_to(tile, 25.0, "fab_put") or walk_ship() != s:
			continue
		var a: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
		_fab_words[str(a.get("text", "nothing"))] = true
		if a.get("do", "") == "econ_put":
			key(Keybinds.key("use"), true)
			await wait(3.0)
			key(Keybinds.key("use"), false)
			await wait(0.2)
			return true
	return false


var _fab_words := {}

func _fab_work(s: Node, kind: String, secs: float) -> int:
	var fab: int = s.types.find(Fabricator.PART)
	var made := 0
	var t0 := now_s()
	await tap(Keybinds.key("man"))
	await wait(0.8)
	while now_s() - t0 < secs and walk_ship() == s and s.alive and alive_on_ship():
		await _m_tick()
		if not _m_threats(1400.0).is_empty():
			_fab_say("danger: back to the seat")
			break
		var hold: String = me().get("item", {}).get("kind", "")
		var out := Fabricator.ready(s, fab)
		if hold == FabGear.PLATE:
			var ok := false
			for i in s.types.size():
				if FabGear.takes(s, i, FabGear.PLATE) and not reach_tiles(s, i).is_empty() and await _fab_put(s, i):
					ok = true
					break
			_fab_say("plate bolted on" if ok else "no armour takes the plate", {"plates": _fab_plates(s)})
			await shot("fab_plate_%d" % made)
			if not ok:
				break
		elif hold != "" and hold != kind:   # shells: into the hold
			for i in s.types.size():
				if Defs.family(s.types[i]) == "cargo" and await _fab_put(s, i):
					break
			_fab_say("laid down %s" % hold, {"still": me().get("item", {}).get("kind", "")})
			if me().get("item", {}).get("kind", "") == hold:
				break
		elif hold == kind:
			var ok2 := await _fab_put(s, fab)
			_fab_say("fed" if ok2 else "the machine takes none", {"line": Fabricator.line(s, fab)})
			await shot("fab_fed")
			if not ok2:
				break
		elif out != "":
			var tiles := reach_tiles(s, fab)
			if not tiles.is_empty() and await walk_to(tiles[0], 25.0, "fab_out"):
				key(Keybinds.key("use"), true)
				await wait(3.0)
				key(Keybinds.key("use"), false)
				await wait(0.2)
			if me().get("item", {}).get("kind", "") == out:
				made += 1
				if made == 1:
					_fab_say("FIRST %s in my hands" % out)
			else:
				var a: Dictionary = Interior.use_action(s, ctl()._walk_pos, me(), arena.crew, multiplayer.get_unique_id())
				_fab_say("could not take what is ready", {"out": out, "offer": str(a.get("text", ""))})
				await wait(3.0)
		elif Storage.current.count(s, kind) >= 1.0 and Fabricator.room(s, fab, kind) > 0:
			if not await _fab_take(s, kind):
				_fab_say("found no room that gives %s" % kind, {"words": _fab_words.keys()})
				break
		elif float(Fabricator.state(s, fab).get("left", 0.0)) > 0.0 or int(Fabricator.state(s, fab).get("rare", 0)) >= int(Fabricator.recipe(kind).rare):
			if now_s() - _last_travel_log > 15.0:
				_last_travel_log = now_s()
				_fab_say("waiting", {"line": Fabricator.line(s, fab), "store": Storage.current.store(s.ship_id)})
				if "waits" in Fabricator.line(s, fab).to_lower() or "needs" in Fabricator.line(s, fab).to_lower():
					break
		else:
			break
	_fab_say("left the machine", {"made": made, "secs": roundi(now_s() - t0), "line": Fabricator.line(s, fab) if is_instance_valid(s) and s.alive else "", "store": Storage.current.store(s.ship_id) if is_instance_valid(s) else {}, "words": _fab_words.keys()})
	await go_sit("helm")
	return made


func scene_fabmatch() -> void:
	get_window().size = Vector2i(1280, 720)
	await frames(3)
	var gx = arena.galaxy
	var ec = arena.economy
	var team: int = me().team
	var home: int = _base_of(team).system
	if "--qa-there" in OS.get_cmdline_user_args():   # the Forge stands at the gate of the system next door
		var nx: int = gx.route(home, 1 if home != 1 else 0)[0]
		await scene_ship("Forge", nx, gx.system(nx).jumps.values()[0] * 0.97, Vector3.ZERO)
		stock_ship(ship())
		await wait(1.0)
		for mi in ship().types.size():
			if ship().types[mi] == "mining":
				qa("mining_why", {"i": mi, "cell": str(ship().cells[mi]), "online": ship().is_online(mi), "manned": ControlLinks.mining_manned(ship(), mi, arena), "brains": range(ship().types.size()).filter(func(h): return ship().types[h] in Defs.BRAINS).map(func(h): return "%s %.2f cells" % [ship().types[h], (ship().cell_pos(mi) - ship().cell_pos(h)).length() / ship().CELL])})
	# 1. the ship
	while now_s() < 900.0:
		var mine: Array = arena.ships.values().filter(func(o): return o.alive and o.team == team and o.types.has(Fabricator.PART) and not MatchRules.is_base(o))
		if ship() != null and ship().types.has(Fabricator.PART):
			break
		if not mine.is_empty():
			if await _m_take(mine[0].ship_id):
				break
		elif not _m_printing(team) and _m_can(team, "Forge"):
			await _m_yard("Forge")
			_fab_say("Forge ordered", {"value": EconDefs.design_value(DesignLib.get_design("Forge"))})
		for k in 40:
			await _m_tick()
	var s = ship()
	if s == null or not s.types.has(Fabricator.PART):
		_fab_say("no Forge after 15 min")
		return
	_fab_say("I sit in the Forge", {"store": Storage.current.store(s.ship_id)})
	# 2. where: the nearest system with matter the machine takes
	var best := 99
	var to := -1
	for sy in gx.data.systems:
		for kind in ["neutronium", "heavy_metals"]:
			var n := 0.0
			for k in ec.rock_info.size():
				if int(ec.rock_info[k].system) == int(sy.id) and ec.rock_info[k].material == kind and ec.asteroids.minable(k):
					n += float(ec.rock_info[k].amount)
			var way: Array = gx.route(home, int(sy.id))
			if n >= 2.0 and (way.size() < best or way.size() == best and kind == _qa_opt("rare", "neutronium")):
				best = way.size()
				to = int(sy.id)
				_m_kind = kind
	if to < 0:
		_fab_say("no rare rocks in this galaxy")
		return
	var rare := _m_kind
	_fab_say("rare rocks", {"kind": rare, "sys": to, "type": gx.system(to).type, "jumps": best})
	var made := 0
	var tries := 0
	while made < 4 and tries < 12 and ship() == s and s.alive and now_s() < 2700.0:
		tries += 1
		if gx.ship_system(s) != to:
			goal_override = to
			travel_only = true
			await phase_travel(500.0)
			travel_only = false
			goal_override = -1
			if ship() == null and alive_on_ship():
				await go_sit("helm")
			continue
		if tries <= 4:
			_fab_say("there")
		if not _m_threats(1500.0).is_empty():
			_fab_say("fight", {"foes": _m_threats(1500.0).map(func(e): return e.display_name())})
			await _m_fight(200.0)
			continue
		var fab: int = s.types.find(Fabricator.PART)
		var need: Dictionary = Fabricator.recipe(rare)
		if Storage.current.count(s, "ferrite_ore") + Storage.current.count(s, "ferrite") < float(need.ferrite) * 2.0:
			_m_kind = "ferrite"
			await _m_mine(90.0)
		_m_kind = rare
		if Storage.current.count(s, rare) < float(need.rare) * 4.0:
			await _m_mine(120.0)
			if ship() == s and Storage.current.count(s, rare) < 1.0:
				_fab_say("no rare matter aboard", {"room_for": Storage.current.room_for(s, rare), "store": Storage.current.store(s.ship_id), "threats": _m_threats(1500.0).size(), "words": _key_words()})
		_m_kind = ""
		if ship() == s and Storage.current.count(s, rare) >= 1.0:
			_fab_say("to the machine", {"store": Storage.current.store(s.ship_id), "line": Fabricator.line(s, fab)})
			made += await _fab_work(s, rare, 260.0)
	_m_kind = ""
	_fab_say("done abroad", {"made": made, "plates": _fab_plates(s) if is_instance_valid(s) and s.alive else -1, "ship": is_instance_valid(s) and s.alive, "deaths": stats.deaths})
	if "--qa-stop" not in OS.get_cmdline_user_args():
		await scene_match()


func _fab_plates(s: Node) -> int:
	return s.get_meta("plates", {}).size()


# --- A fight in the shattered belt's gap, and the red dwarf's chain (28 Dec) -----

func _feature_sys(kind: String, has := "") -> Dictionary:
	for sy in arena.galaxy.data.systems:
		for f in sy.features:
			if str(f.kind) == kind and (has == "" or f.has(has)):
				return {"sys": sy, "f": f}
	return {}


func _shots_every(secs: float, tag: String, most: int) -> void:
	for k in most:
		await wait(secs)
		await shot("%s_%02d" % [tag, k])


## --systems=3 --system-types=common,shattered,common [--qa-ship=Ranger]: a RED
## Ranger between me and the broken face, both inside the gap.
func scene_gorgefight() -> void:
	var gx = arena.galaxy
	var g := _feature_sys("belt", "split")
	if g.is_empty():
		qa("gorge", {"none": true})
		return
	var sp: Dictionary = g.f.split
	var open := float((load("res://scripts/galaxy/galaxy_gen.gd") as Script).get_script_constant_map().get("SPLIT_OPEN", 4000.0))
	var on: Vector3 = sp.at + (sp.side as Vector3) * (open * float(_qa_opt("near", "0.55")))
	var s = await scene_ship(_qa_opt("ship", "Ranger"), int(g.sys.id), on, on + sp.side * 500.0)
	stock_ship(s)
	var fp: Vector3 = gx.to_world(int(g.sys.id), on + sp.side * 420.0)
	var foe = arena.ships[arena.spawn_design(1 - int(me().team), "Ranger", fp, atan2(sp.side.x, sp.side.z), 2, DesignLib.get_design("Ranger"), int(g.sys.id))]
	stock_ship(foe)
	_foe_people(foe, s)
	qa("gorge", {"half_open_m": roundi(open), "to_face": roundi(open - on.distance_to(sp.at))})
	await wait(1.0)
	await shot("gorge_start")
	_first_foes = [foe.ship_id]
	_shots_every(4.0, "gorge", 26)
	await scene_alone()
	qa("gorge_end", {"me": alive_on_ship(), "foe": is_instance_valid(foe) and foe.alive})


## --system-types=common,red_dwarf,common: from gate to gate, the tails by hand.
## --qa-straight: without looking for the tails. --qa-fight: a fight inside one.
func scene_tails() -> void:
	var gx = arena.galaxy
	var sy: Dictionary = gx.data.systems.filter(func(x): return x.has("chain"))[0] if gx.data.systems.any(func(x): return x.has("chain")) else {}
	if sy.is_empty():
		qa("tails", {"none": true})
		return
	var tails: Array = sy.features.filter(func(f): return f.kind == "world_tail")
	var gates: Array = sy.jumps.values()
	var clock: float = gx.phenomena.clock()
	var first: Vector3 = GalaxyGen.feature_pos(tails[0], clock)
	gates.sort_custom(func(a, b): return a.distance_to(first) < b.distance_to(first))
	var a: Vector3 = gates[0]
	var b: Vector3 = gates[-1]
	if "--qa-fight" in OS.get_cmdline_user_args():
		var f: Dictionary = tails[tails.size() / 2]
		var fp := GalaxyGen.feature_pos(f, clock)
		var back := GalaxyGen.comet_back(f, fp)
		var at: Vector3 = fp + back * float(f.tail) * 0.35
		var s0 = await scene_ship("Ranger", int(sy.id), at, at + back * 400.0)
		stock_ship(s0)
		var foe = arena.ships[arena.spawn_design(1 - int(me().team), "Ranger", gx.to_world(int(sy.id), at + back * 450.0), 0.0, 2, DesignLib.get_design("Ranger"), int(sy.id))]
		stock_ship(foe)
		_foe_people(foe, s0)
		_first_foes = [foe.ship_id]
		_shots_every(5.0, "tailfight", 24)
		await scene_alone()
		qa("tails_fight", {"me": alive_on_ship(), "foe": is_instance_valid(foe) and foe.alive})
		return
	var s = await scene_ship(_qa_opt("ship", "Ranger"), int(sy.id), a * 0.985, b)
	stock_ship(s)
	var hunter = null
	if _qa_opt("chased", "") != "":   # RED comes through the same gate and is after me
		var hn := _qa_opt("chased", "")
		var out := (a - b).normalized()
		hunter = arena.ships[arena.spawn_design(1 - int(me().team), hn, gx.to_world(int(sy.id), a * 0.985 + out * float(_qa_opt("back", "900"))), atan2(out.x, out.z), 2, DesignLib.get_design(hn), int(sy.id))]
		stock_ship(hunter)
		if float(_qa_opt("back", "900")) < 2000.0:   # from farther off the game's own pilot has to fly it
			_foe_people(hunter, s)
		_hunt_log(hunter, s, sy)
	var t0 := now_s()
	var left := tails.duplicate()
	var top := 0.0
	var best := 0
	var run := 0
	var next_shot := 0.0
	var dry := 0
	while now_s() - t0 < 900.0 and ship() == s and s.alive:
		await get_tree().physics_frame
		await tick("tails")
		var here: Vector3 = s.global_position - sy.offset
		if here.distance_to(b) < 1500.0:
			break
		if _thrusters_empty(s):
			dry += 1
			cruise_off()
			await phase_crew(30.0)
			await go_sit("helm")
			continue
		var goal := b
		var been: Array = (s.get_meta("chain_run", {}) as Dictionary).get("been", [])
		while not left.is_empty() and "--qa-straight" not in OS.get_cmdline_user_args():
			var wp := GalaxyGen.feature_pos(left[0], gx.phenomena.clock())
			var m: Vector3 = wp + GalaxyGen.comet_back(left[0], wp) * float(left[0].tail) * 0.4
			if int(left[0].link) in been or (m - here).dot(b - here) < 0.0:
				qa("tail", {"link": int(left[0].link), "slung": int(left[0].link) in been, "t": roundi(now_s() - t0), "v": roundi(s.velocity.length()), "off_m": roundi(m.distance_to(here))})
				left.pop_front()
				continue
			goal = m
			break
		_hold_to = gx.to_world(int(sy.id), b)
		cruise_toward(gx.to_world(int(sy.id), goal))
		top = maxf(top, s.velocity.length())
		var n: int = gx.phenomena.chain_run(s)
		best = maxi(best, n)
		if n != run:
			run = n
			qa("slung", {"n": n, "t": roundi(now_s() - t0), "v": roundi(s.velocity.length())})
			if n > 0:
				await shot("slung_%d" % n)
				next_shot = now_s() + 2.0
		if now_s() > next_shot:
			next_shot = now_s() + 12.0
			await shot("tails")
	cruise_off()
	qa("tails_end", {"there": s.alive and (s.global_position - sy.offset).distance_to(b) < 1600.0, "secs": roundi(now_s() - t0), "km": roundi(a.distance_to(b) / 1000.0), "slung": best, "top": roundi(top), "dry": dry, "hull": snappedf(s.health_fraction(), 0.01)})


## A person in every seat of an enemy (bots play them), and it comes for me.
func _foe_people(foe: Node, me_ship: Node) -> void:
	_raid = {"haul": [], "ships": [], "fetch": []}
	_raid_people(foe, true, 9, 1.0)
	arena.match_rules._bot_state[foe.ship_id] = {"goal": "raid", "dest": me_ship.global_position, "base": me_ship.ship_id, "sys": me_ship.system, "at": 1e9}
	get_tree().physics_frame.connect(_raid_haul)


## What the yard page costs: ms a picture closed and open, and how often it is drawn.
func scene_yardcost() -> void:
	await wait(3.0)
	var one := func(tag: String) -> void:
		var f0 := Time.get_ticks_usec()
		var pr := 0.0
		for k in 40:
			await get_tree().process_frame
			pr += Performance.get_monitor(Performance.TIME_PROCESS)
		qa("yardcost", {"what": tag, "ms_a_picture": snappedf((Time.get_ticks_usec() - f0) / 40000.0, 0.1), "process_ms": snappedf(pr * 25.0, 0.1), "draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)})
	await one.call("closed")
	await tap(KEY_Y)
	await wait(1.5)
	var p := _yard_panel()
	if p == null:
		qa("yardcost", {"none": true})
		return
	await one.call("open")
	var n := [0]
	p.draw.connect(func(): n[0] += 1)
	for k in 40:
		await get_tree().process_frame
	qa("yardcost", {"drawn_in_40_frames": n[0]})
	for cat in p.CATEGORY_ORDER:
		p.category = cat
		await wait(0.4)
		await one.call("page %s (%d cards)" % [cat, p._designs(cat).size()])
	p.set_process(false)
	await one.call("open, its _process stopped")
	await shot("yard")


## --qa-scene=minerock --qa-ship=Reclaimer: I sit in its cockpit and mine one
## ferrite rock with real keys; says for every laser whether my seat reaches it.
func scene_minerock() -> void:
	get_window().size = Vector2i(1280, 720)
	await frames(3)
	var n := _qa_opt("ship", "Forge")
	var gx = arena.galaxy
	var home: int = _base_of(int(me().team)).system
	var nx: int = gx.route(home, 1 if home != 1 else 0)[0]
	await scene_ship(n, nx, gx.system(nx).jumps.values()[0] * 0.97, Vector3.ZERO)
	stock_ship(ship())
	await wait(1.0)
	var s = ship()
	for mi in s.types.size():
		if s.types[mi] == "mining":
			qa("mining_why", {"i": mi, "cell": str(s.cells[mi]), "online": s.is_online(mi), "manned": ControlLinks.mining_manned(s, mi, arena), "brains": range(s.types.size()).filter(func(h): return s.types[h] in Defs.BRAINS).map(func(h): return "%s %.2f cells" % [s.types[h], (s.cell_pos(mi) - s.cell_pos(h)).length() / s.CELL])})
	_m_kind = "ferrite"
	for k in 3:
		if ship() != s:
			break
		await _m_mine(120.0)
		qa("minerock", {"ship": n, "store": Storage.current.store(s.ship_id), "words": _key_words()})
		if Storage.current.count(s, "ferrite_ore") >= 40.0:
			break


## --qa-scene=madeload: the Forge has made plates and dense shells and stands
## before my base; I dock, take the frigate at the yard, dock it, and carry a
## plate to its armour and dense shells to a cannon with real keys.
func scene_madeload() -> void:
	get_window().size = Vector2i(1280, 720)
	await frames(3)
	var team: int = me().team
	var home = _base_of(team)
	var sys: Dictionary = arena.galaxy.system(home.system)
	var at: Vector3 = home.global_position - sys.offset
	var out: Vector3 = (Vector3.ZERO - at).normalized() * (home.radius + 500.0) if at.length() > 2000.0 else Vector3(0, 0, home.radius + 500.0)
	var forge = await scene_ship("Forge", home.system, at + out, at)
	stock_ship(forge)
	Storage.current.put(forge, FabGear.PLATE, 4.0)
	Storage.current.put(forge, "dense_shell", 10.0)
	var v = arena.ships[arena.spawn_design(team, _qa_opt("ship", "Vanguard"), home.global_position + out.rotated(Vector3.UP, 0.7), 0.0, 0, DesignLib.get_design(_qa_opt("ship", "Vanguard")), home.system)]
	stock_ship(v)
	await wait(2.0)
	_fab_say("forge", {"store": Storage.current.store(forge.ship_id)})
	await _m_go(home.global_position, home.radius + 80.0, 200.0)
	await wait(8.0)
	_fab_say("forge docked", {"docked": arena.economy.docked_base(ship()) != null, "forge": Storage.current.store(forge.ship_id), "base_plates": Storage.current.count(home, FabGear.PLATE), "base_dense": Storage.current.count(home, "dense_shell")})
	await shot("made_forge")
	if not await _m_take(v.ship_id):
		_fab_say("could not take the frigate")
		return
	await wait(1.0)
	await _m_go(home.global_position, home.radius + 80.0, 200.0)
	await wait(6.0)
	_fab_say("frigate docked", {"room_dense": Storage.current.room_for(v, "dense_shell"), "wants_dense": (load("res://scripts/economy/fab_gear.gd") as GDScript).call("wants", v, "dense_shell"), "all_store": Storage.current.store(v.ship_id), "docked": arena.economy.docked_base(ship()) != null, "made": v.get_meta("dock_made", {}), "store": Storage.current.store(v.ship_id), "base_plates": Storage.current.count(home, FabGear.PLATE), "base_dense": Storage.current.count(home, "dense_shell")})
	await shot("made_frigate")
	var t0 := now_s()
	await tap(Keybinds.key("man"))
	await wait(0.8)
	for n in 5:
		if me().get("item", {}).get("kind", "") != FabGear.PLATE and not await _fab_take(v, FabGear.PLATE):
			_fab_say("no plate to take", {"words": _fab_words.keys(), "secs": roundi(now_s() - t0)})
			break
		qa("fab_hand", {"item": me().get("item", {}), "says": Storage.current.item_label(multiplayer.get_unique_id())})
		for i in v.types.size():
			if FabGear.takes(v, i, FabGear.PLATE) and not reach_tiles(v, i).is_empty() and await _fab_put(v, i):
				break
		_fab_say("plate", {"plates": _fab_plates(v), "hand": me().get("item", {}).get("kind", ""), "secs": roundi(now_s() - t0)})
	if await _fab_take(v, "dense_shell"):
		for i in v.types.size():
			if FabGear.takes(v, i, "dense_shell") and await _fab_put(v, i):
				break
	_fab_say("dense shells", {"in_guns": v.get_meta("dense", {}), "hand": me().get("item", {}).get("kind", ""), "secs": roundi(now_s() - t0), "words": _fab_words.keys(), "left": Storage.current.store(v.ship_id)})
	await go_sit("helm")


## --qa-scene=dense [--qa-normal] [--qa-ship=Vanguard] [--qa-foe=Vanguard]: I sit
## at the cannon's seat and fire at the bridge of an enemy that shows me its
## nose, 350 m off, both standing. Dense shells are in the rack, my key switches.
func scene_dense() -> void:
	get_window().size = Vector2i(1280, 720)
	await frames(3)
	var team: int = me().team
	var home = _base_of(team)
	var sys: Dictionary = arena.galaxy.system(home.system)
	var at: Vector3 = arena.galaxy.system(home.system).jumps.values()[0] * 0.9
	var ahead: Vector3 = (Vector3.ZERO - at).normalized()
	var s = await scene_ship(_qa_opt("ship", "Vanguard"), home.system, at, at + ahead)
	stock_ship(s)
	var foe = arena.ships[arena.spawn_design(1 - team, _qa_opt("foe", "Vanguard"), sys.offset + at + ahead * float(_qa_opt("gap", "350")), atan2(ahead.x, ahead.z), 0, DesignLib.get_design(_qa_opt("foe", "Vanguard")), home.system)]
	await wait(2.0)
	var guns: Array = range(s.types.size()).filter(func(i): return Supply.ammo_kind(s.types[i]) == "shell")
	var normal: bool = "--qa-normal" in OS.get_cmdline_user_args()
	if not normal:
		var d := {}
		for i in guns:
			d[i] = int(Supply.capacity(s.types[i]))
		s.set_meta("dense", d)
	var seat: String = ControlLinks.gun_seat(s, guns[0], s.control_guns)
	await go_sit(seat)
	await wait(1.0)
	if not normal:
		await tap(Keybinds.key("shells"))
		await wait(0.5)
	qa("dense", {"seat": me().get("seat", ""), "guns": guns.map(func(i): return s.types[i]), "dense": s.get_meta("dense", {}), "on": s.get_meta("dense_on", {}), "foe_bridge": Array(foe.types).filter(func(t): return t in Defs.BRAINS)})
	var before: Array = Array(foe.hp).duplicate()
	var most: Array = Array(foe.max_hp)
	for k in 4:
		var r := await _gun_alone(foe, seat)
		var hurt := {}
		for i in foe.types.size() if is_instance_valid(foe) else 0:
			if foe.hp[i] < before[i] - 1.0:
				hurt["%d %s" % [i, foe.types[i]]] = "%d of %d" % [roundi(foe.hp[i]), roundi(most[i])]
		qa("dense_round", {"r": r, "hurt": hurt, "left": s.get_meta("dense", {}), "foe_up": is_instance_valid(foe) and foe.alive})
		if not is_instance_valid(foe) or not foe.alive or r.why != "over":
			break


## --qa-scene=platedfight [--qa-plates=4] [--qa-ship=Vanguard]: two equal
## frigates, a person in every seat on both sides, this many neutronium plates
## each, on the armour nearest the bow. Is it over within four minutes?
func scene_platedfight() -> void:
	var gx = arena.galaxy
	var team: int = me().team
	var n := _qa_opt("ship", "Vanguard")
	var home: int = _base_of(team).system
	var nx: int = gx.route(home, 1 if home != 1 else 0)[0]
	var at: Vector3 = gx.system(nx).jumps.values()[0] * 0.9
	var ahead: Vector3 = (Vector3.ZERO - at).normalized()
	_raid = {"haul": [], "ships": [], "fetch": []}
	var s = await scene_ship(n, nx, at, at + ahead)
	stock_ship(s)
	var foe = arena.ships[arena.spawn_design(1 - team, n, gx.to_world(nx, at + ahead * 900.0), atan2(ahead.x, ahead.z), 0, DesignLib.get_design(n), nx)]
	stock_ship(foe)
	await wait(0.5)
	for w in [s, foe]:
		_raid.ships.append(w)
		_raid_people(w, w == foe, 9, -1.0)
		var arm: Array = range(w.types.size()).filter(func(i): return FabGear.takes(w, i, "plate"))
		arm.sort_custom(func(a, b): return w.cells[a].z < w.cells[b].z)
		for i in arm.slice(0, int(_qa_opt("plates", "4"))):
			FabGear.fit(w, i)
	arena.match_rules._bot_state[foe.ship_id] = {"goal": "raid", "dest": s.global_position, "base": s.ship_id, "sys": nx, "at": 1e9}
	get_tree().physics_frame.connect(_raid_haul)
	_first_foes = [foe.ship_id]
	var t0 := now_s()
	qa("plated", {"ship": n, "plates": [s, foe].map(func(o): return (load("res://scripts/economy/fab_gear.gd") as GDScript).call("plates", o)), "people": s.get_meta("dev_people")})
	await scene_alone()
	qa("plated_end", {"secs": roundi(now_s() - t0), "me_up": is_instance_valid(s) and s.alive, "foe_up": is_instance_valid(foe) and foe.alive, "me": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) and s.alive else 0.0, "foe": snappedf(foe.health_fraction(), 0.01) if is_instance_valid(foe) and foe.alive else 0.0})


## --qa-scene=tickcost: nobody touches a key; every 20 game seconds, how many
## milliseconds of the computer one physics tick took. Run with --headless and
## a fixed frame rate equal to the tick rate, on an idle machine.
func scene_tickcost() -> void:
	var tn := Engine.get_physics_frames()
	var t1 := Time.get_ticks_usec()
	while now_s() < qa_secs:
		await get_tree().create_timer(20.0).timeout
		var n := Engine.get_physics_frames() - tn
		var up: Array = arena.ships.values().filter(func(o): return is_instance_valid(o) and o.alive)
		qa("tickcost", {"ms_a_tick": snappedf((Time.get_ticks_usec() - t1) / 1000.0 / maxf(n, 1.0), 0.1), "ticks": n, "ships": up.size(), "parts": up.reduce(func(a, o): return a + o.types.size(), 0), "phys": snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.1), "proc": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.1), "nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))})
		tn = Engine.get_physics_frames()
		t1 = Time.get_ticks_usec()


## --qa-scene=tickwho: which kind of node costs how much of a tick: each script's
## _physics_process and _process switched off for 40 ticks, the rest running.
func scene_tickwho() -> void:
	await wait(3.0)
	var by := {}
	var todo: Array = [get_tree().root]
	while not todo.is_empty():
		var nd: Node = todo.pop_back()
		todo.append_array(nd.get_children())
		if nd.get_script() != null and nd != self:
			var nm: String = str(nd.get_script().resource_path).get_file()
			for w in ["phys", "proc"]:
				if nd.is_physics_processing() if w == "phys" else nd.is_processing():
					by.get_or_add(w + " " + nm, []).append(nd)
	var cost := func(n: int) -> float:
		var a := Time.get_ticks_usec()
		for k in n:
			await get_tree().physics_frame
		return (Time.get_ticks_usec() - a) / 1000.0 / n
	var out := []
	var base: float = await cost.call(60)
	qa("tickwho", {"base_ms": snappedf(base, 0.1), "kinds": by.size()})
	for k in by:
		var ns: Array = by[k].filter(func(x): return is_instance_valid(x))
		for x in ns:
			x.call("set_physics_process" if k.begins_with("phys") else "set_process", false)
		var c: float = await cost.call(24)
		for x in ns:
			if is_instance_valid(x):
				x.call("set_physics_process" if k.begins_with("phys") else "set_process", true)
		out.append([snappedf(base - c, 0.1), k, ns.size()])
	out.sort_custom(func(a, b): return a[0] > b[0])
	qa("tickwho", {"saves": out.slice(0, 18), "base_again": snappedf(await cost.call(60), 0.1)})
	qa_secs = 0.0


func _hunt_log(foe, s, sy: Dictionary) -> void:
	while is_instance_valid(foe) and foe.alive and is_instance_valid(s) and s.alive:
		Net.settings["galaxy_bots"] = true   # else nobody flies a ship of a team without people
		arena.match_rules._bot_state[foe.ship_id] = {"goal": "hunt", "dest": s.global_position, "sys": int(sy.id), "at": 1e9}
		qa("hunter", {"gap_km": snappedf(foe.global_position.distance_to(s.global_position) / 1000.0, 0.1), "v": roundi(foe.velocity.length()), "mine": roundi(s.velocity.length()),
			"slung": (foe.get_meta("chain_run", {}) as Dictionary).get("been", []).size(), "me_hp": snappedf(s.health_fraction(), 0.01)})
		await wait(5.0)
	qa("hunter_end", {"foe": is_instance_valid(foe) and foe.alive, "me": is_instance_valid(s) and s.alive})


## --system-types=common,colliding_wind,common (a wide binary): a RED Ranger and
## me in the opening between the two suns. --qa-gas: he starts inside the gas.
func scene_twinfight() -> void:
	var gx = arena.galaxy
	var two: Array = gx.data.systems.filter(func(x): return x.has("twin"))
	if two.is_empty():
		qa("twin", {"none": true, "types": gx.data.systems.map(func(x): return x.type)})
		return
	var sy: Dictionary = two[0]
	var c: Vector3 = sy.twin
	var k := (load("res://scripts/galaxy/wind_arm.gd") as Script).get_script_constant_map()
	var rad: float = GalaxyGen.radius_of(sy)
	var on: Vector3 = c.normalized() * rad * (float(k.TWIN_OUT) + float(k.TWIN_AT) - float(k.TWIN_2[1])) * 0.5
	var along := c.normalized().cross(Vector3.UP).normalized()
	var s = await scene_ship(_qa_opt("ship", "Ranger"), int(sy.id), on, on + along * 500.0)
	stock_ship(s)
	var fp: Vector3 = on + along * float(_qa_opt("far", "700"))
	if "--qa-gas" in OS.get_cmdline_user_args():
		fp = c.normalized() * rad * float(k.TWIN_OUT) * 0.97
	var foe = arena.ships[arena.spawn_design(1 - int(me().team), "Ranger", gx.to_world(int(sy.id), fp), atan2(along.x, along.z), 2, DesignLib.get_design("Ranger"), int(sy.id))]
	stock_ship(foe)
	_foe_people(foe, s)
	qa("twin", {"wide_m": roundi(rad * (float(k.TWIN_AT) - float(k.TWIN_2[1]) - float(k.TWIN_OUT))), "gap": roundi(s.global_position.distance_to(foe.global_position))})
	await wait(1.0)
	await shot("twin_start")
	_first_foes = [foe.ship_id]
	_shots_every(5.0, "twin", 26)
	await scene_alone()
	qa("twin_end", {"me": alive_on_ship(), "foe": is_instance_valid(foe) and foe.alive})


## FIRST MATCH (course 14) with a clock, by keys and mouse, as somebody who knows
## only what the cards and the sheets say: reads each card and its sheet (F1,
## Enter) at 2.5 words a second, --qa-no-sheets leaves the sheets out.
var _fm_note := ""


func scene_firstmatch() -> void:
	var tut: Node = arena.tutorial
	while tut.lesson == null or tut.step_i < 0 or not (tut.step().get("card", false) or Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--tutorial-step="))):
		await get_tree().physics_frame
	var les: Node = tut.lesson
	var sheets: bool = not "--qa-no-sheets" in OS.get_cmdline_user_args()
	if DisplayServer.get_name().begins_with("head"):
		get_window().size = Vector2i(1280, 720)
	var t0 := now_s()
	_fm_watch(tut)
	_m_far = 250.0
	var last := -1
	var seen := []
	var table := []
	while now_s() - t0 < 3600.0 and tut.step_i < tut.steps.size() and not tut.free_play:
		if tut.step_i < 0 or tut.step_i == last:
			await get_tree().physics_frame
			continue
		last = tut.step_i
		var st: Dictionary = tut.step()
		var id: String = str(st.id)
		var g0 := now_s()
		cruise_off()
		for k in [KEY_W, KEY_S, KEY_A, KEY_D]:
			key(k, false)
		_fm_note = "reading the card"
		await wait(maxf(3.0, (str(st.get("title", "")) + " " + str(st.text)).split(" ", false).size() / 2.5))
		await shot("fm_%d_%s_card" % [last, id])
		var read := now_s() - g0
		if st.get("card", false):
			await tap(KEY_ENTER)
		elif sheets and st.has("glance"):
			_fm_note = "reading the sheet"
			var before := _screen_words()
			await tap(KEY_F1)
			await wait(1.5)
			await shot("fm_%d_%s_f1" % [last, id])
			await tap(KEY_ENTER)
			await wait(1.0)
			var got := _screen_words().filter(func(w): return not w in before)
			var n := 0
			for r in get_tree().root.find_children("*", "RichTextLabel", true, false):
				if r.is_visible_in_tree() and not str(st.text).left(20) in str(r.text):
					n += r.get_parsed_text().split(" ", false).size()
			for w in got:
				n += w.split(" ", false).size()
			await shot("fm_%d_%s_sheet" % [last, id])
			qa("fm_sheet", {"goal": id, "words": n, "head": got.slice(0, 3)})
			await wait(8.0 if st.glance in seen else minf(75.0, n / 2.5))   # a sheet read before: a look
			seen.append(st.glance)
			await tap(KEY_ESCAPE)
			await wait(0.5)
			read = now_s() - g0
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		var a0 := now_s()
		var tries := 0
		while tut.step_i == last and tut._done_t < 0.0 and now_s() - a0 < 600.0:
			tries += 1
			if tries > 1 and not st.get("card", false):
				qa("fm_again", {"goal": id, "try": tries, "seat": me().get("seat", ""), "eva": me().get("eva", false), "dead": me().get("dead", 0.0)})
			await _fm_play(id, les)
			await wait(0.5)
		table.append([id, roundi(now_s() - g0), roundi(read)])
		qa("fm_goal", {"goal": id, "secs": roundi(now_s() - g0), "read": roundi(read), "total_min": snappedf((now_s() - t0) / 60.0, 0.1), "ok": tut._done_t >= 0.0 or tut.step_i != last,
			"hull": snappedf(ship().health_fraction(), 0.01) if ship() != null else -1.0})
		await shot("fm_%d_%s_done" % [last, id])
		if tut.step_i == last and tut._done_t < 0.0:
			issue("FIRST MATCH: goal %s not reached in 10 minutes" % id)
			break
		if id == "won":
			break
	qa("fm_end", {"min": snappedf((now_s() - t0) / 60.0, 0.1), "goals_secs_read": table, "winner": arena.match_rules.winner, "lost": les._lost})
	await wait(3.0)
	await shot("fm_end")


func tut_rock(les: Node) -> int:
	return int(les.tut.lessons[1]._rock)


func _fm_play(id: String, les: Node) -> void:
	if float(me().get("dead", 0.0)) > 0.0 or not alive_on_ship() and not me().get("eva", false):
		_fm_note = "dead"
		await wait_respawn(200.0)
		return
	if id in ["ore", "home", "gate", "guard"] and me().get("seat", "") != "helm":
		_fm_note = "to the cockpit"
		await go_sit("helm")
	match id:
		"ore":
			_fm_note = "mining"
			_m_rock = tut_rock(les)
			await _m_mine(420.0)
			if _jobs(ship()).size() > 0 and les._full() < 1.0:
				await phase_crew(20.0)
				await go_sit("helm")
		"home":
			_fm_note = "way home"
			await _m_dock()
		"print":
			_fm_note = "yard"
			var there: Array = arena.ships.values().filter(func(o): return o.alive and o.team == me().team and str(o.design.get("name", "")) == "Ranger" and not arena.seat_taken(o.ship_id, "helm"))
			if ship() != null and arena.economy.docked_base(ship()) == null:
				await _m_dock()
				return
			if not there.is_empty():
				await _m_take(there[0].ship_id)
				return
			if not _m_printing(me().team):
				if not await _m_yard("Ranger"):
					await wait(4.0)
				return
			_fm_note = "waiting for the print"
			await wait(1.0)
		"gate":
			_fm_note = "way to the gate"
			goal_override = les._their_sys()
			travel_only = true
			await phase_travel(300.0)
			travel_only = false
			goal_override = -1
		"guard":
			var g = les.ship_of("guard")
			if g != null and g.alive and ship() != null and ship().global_position.distance_to(g.global_position) > 1300.0:
				_fm_note = "way to their Outpost"
				await _m_go(les.them().global_position, les.them().radius + 400.0, 300.0)
			elif g != null and g.alive:
				_fm_note = "fight"
				await _m_fight(200.0)
			else:
				await _m_go(les._by_hole(), 40.0, 300.0)
		"core":
			if me().get("seat", "") == "helm" and ship().global_position.distance_to(les._by_hole()) > 70.0:
				_fm_note = "beside the hole"
				await _m_go(les._by_hole(), 40.0, 300.0)
				return
			_fm_note = "their vault on foot"
			await les._solve_theirs()
			qa("fm_core", {"state": les._theirs()})
			_fm_note = "back out with the Core"
			await les._solve_carry()
		"carry":
			_fm_note = "back to my cockpit"
			if me().get("seat", "") != "helm":
				await les._solve_back()
			if me().get("seat", "") != "helm":
				return
			_fm_note = "way home with the Core"
			if arena.galaxy.ship_system(ship()) != les.tut.home_sys:
				goal_override = les.tut.home_sys
				travel_only = true
				await phase_travel(300.0)
				travel_only = false
				goal_override = -1
			else:
				var b = les._own_base()
				await _m_go(b.global_position, b.radius + 60.0, 300.0)
		"hold", "won":
			var o = les.ship_of("last")
			if o != null and o.alive and ship() != null and _m_armed(ship()) and ship().global_position.distance_to(o.global_position) < 1500.0:
				_fm_note = "fight at home"
				await _m_fight(30.0)
			else:
				_fm_note = "holding"
				await wait(1.0)
		_:
			await wait(1.0)


func _fm_watch(tut: Node) -> void:
	var said := {}
	while is_instance_valid(tut):
		await wait(5.0)
		var s = ship()
		var st: Dictionary = tut.step() if tut.step_i < tut.steps.size() and tut.step_i >= 0 else {}
		var mk = st.marker.call() if st.has("marker") else null
		var fresh := []
		for w in _screen_words():
			if not said.has(w) and w.length() > 8:
				said[w] = true
				fresh.append(w.left(70))
		qa("fm_5s", {"goal": st.get("id", ""), "do": _fm_note, "seat": me().get("seat", ""), "eva": me().get("eva", false), "v": roundi(s.velocity.length()) if s != null else -1,
			"to_mark": roundi((s.global_position if s != null else ctl().global_position).distance_to(mk)) if mk is Vector3 and s != null else -1,
			"hold": snappedf(tut.lesson._full(), 0.01), "hull": snappedf(s.health_fraction(), 0.01) if s != null else -1.0, "new_words": fresh.slice(0, 6)})


## A RED boarder aboard my Ranger climbs out again by the hole it came in by: what
## the defender sees, --qa-from=helm (in the cockpit) or room (on foot near it).
func scene_climbout() -> void:
	get_window().size = Vector2i(1280, 720)
	var hb = _base_of(me().team)
	var at: Vector3 = arena.galaxy.local_of(hb.global_position) + Vector3(0, 500, hb.radius + 1500.0)
	var s = await scene_ship("Ranger", int(hb.system), at, at + Vector3(100, 0, 0))
	stock_ship(s)
	var hole := Vector3i(999, 0, 0)
	var stand := Vector3i.ZERO
	for i in s.types.size():   # the first lost room that a person can climb through
		if s.ghost[i] or Defs.family(s.types[i]) in ["helm", "cockpit", "bridge", "reactor", "hull", "control", "corridor"]:
			continue
		var was: float = s.hp[i]
		s._destroy_part(i)
		await wait(0.5)
		var ways := Eva.hole_ways(s, Interior.severed_tiles(s))
		if not ways.is_empty():
			hole = ways.keys()[0]
			stand = ways[hole]
			qa("hole", {"part": s.types[i], "tile": str(hole), "stand": str(stand), "was_hp": was})
			break
	if hole.x == 999:
		issue("no hole to climb by")
		return
	var id := -77
	arena.crew[id] = arena.crew[1].duplicate(true)
	arena.crew[id].merge({"team": 1 - int(me().team), "bot": [0, ""], "name": "Red", "who": "Red", "ship": 0, "seat": "", "walk": 0, "carry": 0, "hp": 100.0, "dead": 0.0}, true)
	if _qa_opt("from", "helm") == "room":
		var far: Array = Interior.reachable(s, stand).keys().filter(func(t): return t.y == stand.y and Vector3(t - stand).length() in [2.0, 3.0] and Interior.walkable(s, t))
		far.sort_custom(func(a, b): return Vector3(a - stand).length() < Vector3(b - stand).length())
		await tap(Keybinds.key("man"))
		await wait(0.6)
		if not far.is_empty():
			await walk_to(far[0], 20.0, "to_room")
		var d: Vector3 = Interior.tile_center(hole) - ctl()._walk_pos
		ctl()._walk_yaw = atan2(-d.x, -d.z)
	await wait(1.0)
	var said := {}
	for w in _screen_words():
		said[w] = true
	arena.evas[id] = {"pos": s.global_transform * (s.interior.transform * Interior.tile_center(hole)), "vel": s.velocity, "want": Vector3.ZERO, "air": 60.0, "team": 1 - int(me().team), "sys": s.system, "from": 0}
	arena.crew[id]["eva"] = true
	arena._sync_crew.rpc(arena.crew)
	await wait(1.0)
	await shot("outside_first")
	arena.eva_enter_as(id)
	var t0 := now_s()
	qa("climb", {"in": int(arena.crew[id].get("walk", 0)) == s.ship_id})
	var out := false
	var n := 0
	while now_s() - t0 < 26.0:
		await wait(0.5)
		n += 1
		var fresh := _screen_words().filter(func(w): return not said.has(w))
		for w in fresh:
			said[w] = true
		if not fresh.is_empty():
			qa("climb_words", {"at": snappedf(now_s() - t0, 0.1), "out": out, "new": fresh.slice(0, 8), "big": str(ctl()._incoming.text)})
		if not out and now_s() - t0 > 8.0:   # what eva_step_out does for a person
			out = true
			var p: Vector3 = Interior.tile_center(hole) + Vector3(0, Interior.BODY_Y, 0)
			arena.board_heard.rpc("step_out", s.ship_id, arena.avatar_pos[id][1], id, 0.0)
			arena.eva_start(id, s.global_transform * (s.interior.transform * p), s.velocity, s)
			qa("climb", {"out_at": snappedf(now_s() - t0, 0.1)})
		if out and arena.evas.has(id):
			arena.evas[id].want = ((s.global_transform * (s.interior.transform * Interior.tile_center(hole))) - (s.global_transform * (s.interior.transform * Interior.tile_center(stand)))).normalized()
		if n % 4 == 0 or out and now_s() - t0 < 11.0:
			await shot("climb_%s_%02d" % ["out" if out else "in", roundi(now_s() - t0)])
	qa("climb_end", {"eva": arena.evas.has(id), "m": roundi(arena.evas[id].pos.distance_to(s.global_position)) if arena.evas.has(id) else -1})


## The new Ranger from inside, alone, under fire: how long from the cockpit to
## every station and back; then its control room breaks while I sit and fly:
## what I see and when.
func scene_rangerwalk() -> void:
	get_window().size = Vector2i(1280, 720)
	var hb = _base_of(me().team)
	var at: Vector3 = arena.galaxy.local_of(hb.global_position) + Vector3(0, 900, hb.radius + 2500.0)
	var s = await scene_ship(_qa_opt("ship", "Ranger"), int(hb.system), at, at + Vector3(500, 0, 0))
	stock_ship(s)
	await shot("rw_seat")
	var calm := "--qa-calm" in OS.get_cmdline_user_args()   # no enemy, no walk: only the control room breaks
	var foe = arena.ships[arena.spawn_design(1 - int(me().team), "Ranger", s.global_position + Vector3(9000 if calm else 420, 0, 0), 0.0, 2, DesignLib.get_design("Ranger"), s.system)]
	stock_ship(foe)
	if not calm:
		_foe_people(foe, s)
	await wait(1.0)
	await click(MOUSE_BUTTON_RIGHT)
	await wait(1.0)
	await shot("rw_fight")
	var seen := {}
	for i in s.types.size():
		var fam: String = Defs.family(s.types[i])
		if calm or s.ghost[i] or fam in ["hull", "corridor", "thruster", "helm", "cockpit"] or seen.has(s.types[i]) or not is_instance_valid(s) or not s.alive:
			continue
		seen[s.types[i]] = true
		var tiles: Array = reach_tiles(s, i)
		tiles = tiles.filter(func(t): return not path_to(s, Interior.seat_tile(s, "helm"), t).is_empty())
		if tiles.is_empty():
			qa("rw", {"to": s.types[i], "no_way": true})
			continue
		if me().get("seat", "") != "":
			await tap(Keybinds.key("man"))
			await wait(0.5)
		var t0 := now_s()
		var n: int = path_to(s, my_tile(), tiles[0]).size()
		var ok := await walk_to(tiles[0], 25.0, "rw")
		var there := now_s() - t0
		await shot("rw_%s" % s.types[i])
		var ok2 := await go_sit("helm")
		qa("rw", {"to": s.types[i], "tiles": n, "there_s": snappedf(there, 0.1), "round_s": snappedf(now_s() - t0, 0.1), "ok": ok and ok2, "hull": snappedf(s.health_fraction(), 0.01)})
	if me().get("seat", "") != "helm":
		await go_sit("helm")
	var c := range(s.types.size()).filter(func(i): return "control" in s.types[i])
	qa("rw_control", {"offline": s.offline_parts("control").map(func(q): return s.types[q]), "parts": c.map(func(i): return s.types[i]), "alive": s.alive})
	if c.is_empty():
		return
	var said := {}
	for w in _screen_words():
		said[w] = true
	await shot("rw_before_control")
	for i in c:
		s.damage_module(i, 9999.0, 0.0, arena)
	var t1 := now_s()
	var pics := [0.3, 1.0, 3.0, 8.0]
	while now_s() - t1 < 14.0 and s.alive:
		await wait(0.2)
		var fresh := _screen_words().filter(func(w): return not said.has(w))
		for w in fresh:
			said[w] = true
		if not fresh.is_empty():
			qa("rw_words", {"after": snappedf(now_s() - t1, 0.1), "new": fresh.slice(0, 8)})
		if not pics.is_empty() and now_s() - t1 >= pics[0]:
			await shot("rw_control_%s" % str(pics.pop_front()).replace(".", "p"))
	qa("rw_end", {"alive": s.alive, "offline": s.offline_parts("control").map(func(q): return s.types[q])})


## RED's three Rangers come through the gate for my Outpost while I am one system
## away in a Ranger. --qa-warned: I turn home at RAIDERS AT HOME (the lookout),
## else when the Outpost is hit. 3 s to react, then by hand home and into them.
func scene_lookout() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var mr = arena.match_rules
	var team: int = me().team
	var warned := "--qa-warned" in OS.get_cmdline_user_args()
	var hb = _base_of(team)
	var home: int = hb.system
	var next: int = -1
	var enemy: int = gx.home_system(1 - team)
	for i in gx.system_count():
		if i != home and gx.route(home, i).size() == 1 and (next < 0 or i != enemy):
			next = i
	var g: Vector3 = gx.jump_point(next, home)
	var out: Vector3 = (gx.to_world(next, Vector3.ZERO) - g).normalized()
	var short := _qa_opt("delay", "") != ""   # only the fight: the raiders stand at 900 m at once, I am put 1000 m off when the long flight would have brought me
	var s = await scene_ship("Ranger", next, gx.local_of(g) + out * 40000.0, gx.local_of(g) + out * 80000.0)
	stock_ship(s)
	await wait(8.0)
	arena.economy.jumps_left[s.ship_id] = 2   # as in the ships a match begins with
	_raid = {"haul": [], "ships": [], "fetch": []}
	if _qa_opt("crew", "") != "":   # friends at my guns
		_raid_people(s, false, int(_qa_opt("crew", "2")), 1.0)
	get_tree().physics_frame.connect(_raid_haul)
	var from: Vector3 = gx.jump_point(home, enemy if gx.route(enemy, home).size() == 1 else next)
	var foes := []
	for k in int(_qa_opt("raiders", "3")):
		var d: Vector3 = (hb.global_position - from).normalized()
		var id: int = arena.spawn_design(1 - team, "Ranger", from + d * 300.0 + d.cross(Vector3.UP).normalized() * (k - 1) * 150.0, atan2(-d.x, -d.z), 2, DesignLib.get_design("Ranger"), home)
		foes.append(arena.ships[id])
		stock_ship(arena.ships[id])
		mr._bot_state[id] = {"goal": "raid", "dest": hb.global_position, "base": hb.ship_id, "sys": home, "at": 1e9}
		if short:
			var n: Node = arena.ships[id]
			n.global_position = hb.global_position - d * (900.0 + hb.radius) + d.cross(Vector3.UP).normalized() * 120.0 * (k - 1)
			_raid_people(n, true, 9, 1.0)
	var t0 := now_s()
	var at := {}
	_lookout_log(foes, hb, t0, at)
	qa("lookout", {"home": gx.system(home).name, "me_in": gx.system(next).name, "gate_km": roundi(from.distance_to(hb.global_position) / 1000.0), "raiders": foes.size(), "warned": warned, "roof": str(hb.get_meta("roof_own", []))})
	while now_s() - t0 < 600.0 and not at.has("warn" if warned and not short else "hit"):
		await get_tree().physics_frame
	await wait(3.0)
	while "--qa-stay" in OS.get_cmdline_user_args() and now_s() - t0 < 900.0 and not at.has("core"):   # nobody comes home
		await get_tree().physics_frame
	if short:
		await wait(maxf(0.0, float(_qa_opt("delay", "0")) - (now_s() - t0) if _qa_opt("after", "") == "" else float(_qa_opt("after", "0")) - 3.0))   # after=: s after the first shot
		var side: Vector3 = (hb.global_position - from).normalized().cross(Vector3.UP).normalized()
		s.system = home
		s.global_position = hb.global_position + side * 1000.0
		s.global_transform.basis = Basis.looking_at(-side)
		s.velocity = Vector3.ZERO
		if "--qa-mate" in OS.get_cmdline_user_args():   # a second crewed Ranger of ours comes with me: people's hands on every seat, played by bots
			var mid: int = arena.spawn_design(team, "Ranger", s.global_position + Vector3(0, 60, 0) + side * 150.0, atan2(side.x, side.z), 2, DesignLib.get_design("Ranger"), home)
			var mt: Node = arena.ships[mid]
			stock_ship(mt)
			_raid_people(mt, true, 9, 1.0)
			_lookout_mate(mt, foes)
	at.leave = roundi(now_s() - t0)
	qa("lookout_leave", at)
	while now_s() - t0 < 900.0 and is_instance_valid(s) and s.alive and not at.has("core") and foes.any(func(f): return is_instance_valid(f) and f.alive):
		if me().get("seat", "") != "helm" and not await go_sit("helm"):
			await wait(1.0)
			continue
		if gx.ship_system(s) != home:
			goal_override = home
			travel_only = true
			await phase_travel(200.0)
			travel_only = false
			goal_override = -1
			if gx.ship_system(s) == home:
				at.home_system = roundi(now_s() - t0)
			continue
		if _m_threats(1500.0).is_empty():
			_m_far = 250.0
			await _m_go(hb.global_position, hb.radius + 250.0, 200.0)
			await wait(0.5)
			continue
		if not at.has("there"):
			at.there = roundi(now_s() - t0)
			qa("lookout_there", at.duplicate())
		if not at.has("turned"):   # staged: the raider nearest to me turns on me, the others stay at the vault, as people would share it
			at.turned = roundi(now_s() - t0)
			var near: Array = foes.filter(func(f): return is_instance_valid(f) and f.alive)
			near.sort_custom(func(p, q): return p.global_position.distance_to(ship().global_position) < q.global_position.distance_to(ship().global_position))
			for k in mini(int(_qa_opt("turn", "0")), near.size()):   # people aboard pick their own target, the bot rule leaves it alone
				near[k].target_id = ship().ship_id
				near[k].target_module = -1
				mr._bot_state[near[k].ship_id] = {"goal": "raid", "dest": ship().global_position, "base": ship().ship_id, "sys": home, "at": 1e9}
		await _close_in(_m_threats(1500.0)[0], 350.0, 60.0)
		await _m_fight(120.0)
	if not is_instance_valid(s) or not s.alive:
		at.me_lost = roundi(now_s() - t0)
		qa("lookout_me_lost", {"at_s": at.me_lost, "raiders": foes.filter(func(f): return is_instance_valid(f) and f.alive).size()})
	while "--qa-mate" in OS.get_cmdline_user_args() and now_s() - t0 < 700.0 and not at.has("core") and foes.any(func(f): return is_instance_valid(f) and f.alive):   # how it ends without me
		await get_tree().physics_frame
	qa("lookout_end", {"at": at, "me": is_instance_valid(s) and s.alive, "hull": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) else 0.0, "raiders_left": foes.filter(func(f): return is_instance_valid(f) and f.alive).size(), "outpost": snappedf(hb.health_fraction(), 0.01)})


## Nose at a foe, W and SHIFT, no lock: the way a person closes the last kilometre.
func _close_in(foe: Node, gap: float, secs: float) -> void:
	var t0 := now_s()
	key(KEY_W, true)
	key(KEY_SHIFT, true)
	while now_s() - t0 < secs and is_instance_valid(foe) and foe.alive and ship() != null and alive_on_ship() and foe.global_position.distance_to(ship().global_position) - foe.radius > gap:
		steer_to(foe.global_position)
		await get_tree().physics_frame
	key(KEY_SHIFT, false)
	key(KEY_W, false)
	if ship() != null and is_instance_valid(foe):
		qa("close_in", {"secs": snappedf(now_s() - t0, 0.1), "gap": roundi(foe.global_position.distance_to(ship().global_position)), "v": roundi(ship().velocity.length())})


## My friend's ship: goes for the raider nearest to it.
func _lookout_mate(mt: Node, foes: Array) -> void:
	while is_instance_valid(mt) and mt.alive:
		await get_tree().physics_frame
		var left: Array = foes.filter(func(f): return is_instance_valid(f) and f.alive)
		if left.is_empty():
			return
		if not left.any(func(f): return f.ship_id == mt.target_id):
			left.sort_custom(func(p, q): return p.global_position.distance_to(mt.global_position) < q.global_position.distance_to(mt.global_position))
			mt.target_id = left[0].ship_id
			mt.target_module = -1
		arena.match_rules._bot_state[mt.ship_id] = {"goal": "hunt", "dest": left[0].global_position, "sys": left[0].system, "at": 1e9}
		if Engine.get_physics_frames() % 600 == 0:
			qa("lookout_mate", {"hull": snappedf(mt.health_fraction(), 0.01), "gap": roundi(mt.global_position.distance_to(left[0].global_position)), "guns": range(mt.types.size()).filter(func(i): return Defs.MODULES[mt.types[i]].has("weapon") and mt.hp[i] > 0.0).size()})
	qa("lookout_mate", {"lost": true})


func _lookout_log(foes: Array, hb: Node, t0: float, at: Dictionary) -> void:
	var line := 0.0
	var mr = arena.match_rules
	var team: int = hb.team
	while is_instance_valid(hb) and not at.has("core"):
		await get_tree().physics_frame
		var t := roundi(now_s() - t0)
		for f in foes:   # with a person at the helm the game's own choice of a raider's target is off (an armed ship in reach first, then the vault): called here
			if is_instance_valid(f) and f.alive and f.has_meta("dev_people"):
				mr._raid_aim(f, mr._bot_state.get(f.ship_id, {"goal": "raid"}))
		for f in foes:   # the crew sits down at the guns once the base is near (seated from the start the bot does not cruise)
			if not is_instance_valid(f) or not f.alive or f.has_meta("dev_people") or f.global_position.distance_to(hb.global_position) > 3000.0:
				continue
			if not f.has_meta("qa_near"):
				f.set_meta("qa_near", now_s())
			elif now_s() - float(f.get_meta("qa_near")) > 20.0:   # staged: bots crawl the last 2 km for two minutes, people boost them in 20 s
				var way: Vector3 = (f.global_position - hb.global_position).normalized()
				f.global_position = hb.global_position + way * (900.0 + hb.radius) + way.cross(Vector3.UP).normalized() * 120.0 * (foes.find(f) - 1)
				_raid_people(f, true, 9, 1.0)
				qa("lookout_raider_near", {"at_s": t, "n": foes.find(f)})
		if not at.has("warn") and (Engine.get_physics_frames() % 40 == 0 and _screen_words().any(func(w): return "RAIDERS AT HOME" in w) or "RAIDERS AT HOME" in str(ctl()._notice.text) or arena.economy.roof != null and arena.economy.roof._raids.get(hb.ship_id, {}).get("told", false)):
			at.warn = t
			qa("lookout_warned", {"at_s": t, "text": str(ctl()._notice.text)})
			await shot("warned")
		if not at.has("hit") and Defs.game_time() - float(hb.get_meta("foe_hit_t", -100.0)) < 1.0:
			at.hit = t
			qa("lookout_hit", {"at_s": t})
			await shot("hit")
		if not at.has("vault") and mr.vault_index(hb) < 0:
			at.vault = t
		if str(mr.cores[team].state) != "home":
			at.core = t
			qa("lookout_core", {"at_s": t, "state": mr.cores[team].state})
		if now_s() > line:
			line = now_s() + 10.0
			var v: int = mr.vault_index(hb)
			qa("lookout_10s", {"s": t, "km": foes.map(func(f): return snappedf(f.global_position.distance_to(hb.global_position) / 1000.0, 0.1) if is_instance_valid(f) and f.alive else -1), "foes": foes.map(func(f): return snappedf(f.health_fraction(), 0.01) if is_instance_valid(f) and f.alive else 0),
				"outpost": snappedf(hb.health_fraction(), 0.01), "vault": roundi(hb.hp[v]) if v >= 0 else -1, "me": snappedf(ship().health_fraction(), 0.01) if ship() != null else -1,
				"aim": foes.map(func(f): return ("me" if ship() != null and f.target_id == ship().ship_id else "base" if f.target_id == hb.ship_id else str(f.target_id)) + (" m%d" % f.target_module) if is_instance_valid(f) and f.alive else "-"),
				"why": foes.map(func(f): return [ship().ship_id in arena.galaxy.contacts.get(f.team, []), mr._fights(ship()), arena.same_space(ship(), f), arena._has_human(f.ship_id), str(mr._bot_state.get(f.ship_id, {}).get("goal", "")), int(mr._bot_state.get(f.ship_id, {}).get("base", 0)), FarmBot.wants(ship(), arena.economy)] if is_instance_valid(f) and f.alive and ship() != null else []),
				"guns": foes.map(func(f): return range(f.types.size()).filter(func(i): return Defs.MODULES[f.types[i]].has("weapon")).map(func(i): return "%s%d%s" % [Defs.family(f.types[i]).left(3), roundi(f.store[i]), "" if f.hp[i] > 0.0 else "X"]) if is_instance_valid(f) and f.alive else [])})


## --qa-scene=cluster --qa-part=mine|outside|hunt [--qa-ship=Gleaner]: the orange
## dwarf's ore clusters. mine: from a gate into the richest rock of a cluster, cut
## with real keys, then stand still for 100 s. outside: the same time at the plain
## rock nearest to the gate. hunt: a bot miner cuts in there, I look for it in a
## Ranger with nothing but the map marks and what my team sees; then once more,
## while it is silent.
func scene_cluster() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var ec = arena.economy
	var team: int = me().team
	var part := _qa_opt("part", "mine")
	var sys: Dictionary = gx.data.systems.filter(func(s): return s.get("features", []).any(func(f): return f.has("trio")))[0]
	var sid: int = int(sys.id)
	var bf = load("res://scripts/galaxy/belt_field.gd")
	var vs = load("res://scripts/galaxy/void_sight.gd")
	var gate: Vector3 = sys.jumps.values()[0]
	var ins := []
	var outs := []
	for i in ec.rock_info.size():
		if int(ec.rock_info[i].get("system", -1)) == sid and ec.asteroids.minable(i):
			(ins if bf.call("in_ore", sys, arena.rocks[i][0] - gx.system(sid).offset) else outs).append(i)
	var worth := func(i): return float(ec.rock_info[i].amount)
	var off := func(i): return (arena.rocks[i][0] - gx.system(sid).offset).distance_to(gate)
	qa("cluster", {"part": part, "sys": sys.name, "gates": sys.jumps.size(), "rocks_in": ins.size(), "rocks_out": outs.size(), "ore_in": roundi(ins.reduce(func(a, i): return a + worth.call(i), 0.0)), "ore_out": roundi(outs.reduce(func(a, i): return a + worth.call(i), 0.0)),
		"most_in": roundi(ins.map(worth).max()), "most_out": roundi(outs.map(worth).max()) if not outs.is_empty() else 0, "near_in_km": roundi(ins.map(off).min() / 1000.0), "near_out_km": roundi(outs.map(off).min() / 1000.0) if not outs.is_empty() else -1,
		"kinds_in": str(ins.map(func(i): return ec.rock_info[i].material).reduce(func(a, k): a[k] = a.get(k, 0) + 1; return a, {})), "kinds_out": str(outs.map(func(i): return ec.rock_info[i].material).reduce(func(a, k): a[k] = a.get(k, 0) + 1; return a, {}))})
	var pool: Array = outs if part == "outside" else ins
	if pool.is_empty():
		return
	pool.sort_custom(func(a, b): return off.call(a) < off.call(b))
	var mean: float = pool.map(worth).reduce(func(a, b): return a + b, 0.0) / pool.size()
	var pick: int = pool.filter(func(i): return worth.call(i) >= mean)[0]   # the nearest one better than most
	if part == "hunt":
		if _qa_opt("where", "") != "":   # 0..1: how deep in the list from the gate he hides, so that I do not start beside him
			pick = pool[int(float(_qa_opt("where", "0")) * (pool.size() - 1))]
		await _cluster_hunt(sys, gate, pool, pick)
		return
	if part == "prey":
		await _cluster_prey(sys, pool)
		return
	var s = await scene_ship(_qa_opt("ship", "Gleaner"), sid, gate * 0.985, arena.rocks[pick][0] - gx.system(sid).offset)
	stock_ship(s)
	_cluster_log(s, vs)
	var t0 := now_s()
	_m_far = 400.0
	_m_rock = pick
	qa("cluster_go", {"rock": pick, "amount": roundi(worth.call(pick)), "km": roundi(s.global_position.distance_to(arena.rocks[pick][0]) / 1000.0), "kind": ec.rock_info[pick].material})
	await _m_go(arena.rocks[pick][0], arena.rocks[pick][1] + 45.0 + s.radius, 400.0)
	var t1 := now_s()
	var g0 := _m_goods(s)
	await _m_mine(float(_qa_opt("cut", "240")))
	var t2 := now_s()
	qa("cluster_cut", {"way_s": roundi(t1 - t0), "cut_s": roundi(t2 - t1), "got": roundi(_m_goods(s) - g0), "a_minute": roundi((_m_goods(s) - g0) * 60.0 / maxf(t2 - t1, 1.0)), "hull": snappedf(s.health_fraction(), 0.001), "line": vs.call("line", gx, arena.match_rules, s)})
	if part == "mine":
		for k in [KEY_W, KEY_S, KEY_SHIFT]:
			key(k, false)
		var p0: Vector3 = s.global_position
		var most := 0.0
		var ts := now_s()
		while now_s() - ts < 100.0 and s.alive:
			await get_tree().physics_frame
			most = maxf(most, s.velocity.length())
			if roundi((now_s() - ts) * 60.0) % 600 == 0:
				qa("cluster_still", {"s": roundi(now_s() - ts), "moved": roundi(s.global_position.distance_to(p0)), "v": snappedf(s.velocity.length(), 0.1), "most_v": snappedf(most, 0.1), "hull": snappedf(s.health_fraction(), 0.001), "line": vs.call("line", gx, arena.match_rules, s)})
		t0 = now_s()
		await _m_go(gx.to_world(sid, gate), 400.0, 400.0)
		qa("cluster_out", {"secs": roundi(now_s() - t0), "hull": snappedf(s.health_fraction(), 0.001)})


## --qa-part=prey [--qa-hunter=Ranger] [--qa-react=2.5]: I cut in the Gleaner,
## a hunter cruises from 9 km at what his team sees of me. Every second time I go on
## cutting; else I press W away from him REACT s after the line on the screen.
## Caught = 5 s within his guns' reach (640 m), as in the ore guard.
func _cluster_prey(sys: Dictionary, pool: Array) -> void:
	var gx = arena.galaxy
	var sid: int = int(sys.id)
	var foe: int = 1 - int(me().team)
	var hunter := _qa_opt("hunter", "Ranger")
	var rich: Array = pool.filter(func(i): return float(arena.economy.rock_info[i].amount) > 60.0)
	for r in int(_qa_opt("rounds", "6")):
		var leaves := r % 2 == 0 or "--qa-leave" in OS.get_cmdline_user_args()
		var pick: int = rich[(r / 2 * 7 + 3) % rich.size()]
		var rp: Vector3 = arena.rocks[pick][0]
		var s = await scene_ship("Gleaner", sid, gx.system(sid).offset * 0.0 + gx.local_of(rp) + Vector3(0, 0, 1) * (arena.rocks[pick][1] + 75.0), gx.local_of(rp))
		stock_ship(s)
		_m_rock = pick
		var state := {"stop": false}
		var cut := func() -> void:
			while not state.stop and s.alive:
				if _m_laser_off(s):
					await tap(KEY_N)
				steer_to(rp)
				await get_tree().physics_frame
		cut.call()
		await wait(8.0)
		var g0 := _m_goods(s)
		var ang := r * 2.1
		var id: int = arena.spawn_design(foe, hunter, rp + Vector3(cos(ang), 0.05, sin(ang)) * 9000.0, 0.0, 0, DesignLib.get_design(hunter), sid)
		var a: Node = arena.ships[id]
		stock_ship(a)
		a.set_meta("lab_crew", "hostile")   # else nobody is aboard and its engines go off
		var know: Vector3 = s.global_position
		var t0 := now_s()
		var told := -1.0
		var words := ""
		var at := 0.0
		var under := 0.0
		var off := -1.0
		var least := INF
		var hidden := -1.0     # s after the line until his team no longer sees me
		var shift_ok := false
		while now_s() - t0 < 100.0 and under < 5.0 and s.alive and a.alive:
			var d: float = a.global_position.distance_to(s.global_position)
			least = minf(least, d)
			under += 1.0 / 60.0 if d < 640.0 else 0.0
			var seen: bool = s.ship_id in gx.contacts.get(foe, [])
			if seen:
				know = s.global_position + s.velocity * 0.5
			elif gx.void_marks.has(s.ship_id):
				know = gx.void_marks[s.ship_id][0]
			var to: Vector3 = know - a.global_position
			# as a person: SHIFT until the cruise breaks off near me, then let go and press again = boost
			if a.cruise_state == 2:
				off = now_s() + 1.0
			var shift: bool = to.length() > 300.0 and (a.cruise_state == 2 or now_s() > off + 0.4 or off < 0.0)
			a.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": to.normalized(), "move": Vector3(0, 0, -1) if to.length() > 300.0 else Vector3.ZERO, "volley": 0, "cruise": shift})
			if told < 0.0 and Engine.get_physics_frames() % 6 == 0:
				var c = ctl().get("closing")
				var l: String = str(c.line) if c != null else ""
				if l != "":
					told = now_s() - t0
					words = l
					at = d
			if leaves and told >= 0.0 and now_s() - t0 > told + float(_qa_opt("react", "2.5")):
				state.stop = true
				key(KEY_W, true)
				if id in gx.contacts.get(int(s.team), []):
					steer_to(s.global_position + (s.global_position - a.global_position).normalized() * 3000.0)
				else:
					steer_to(s.global_position - s.global_basis.z * 3000.0)
				key(KEY_SHIFT, true)
				shift_ok = shift_ok or int(s.cruise_state) == 2
				if not seen and hidden < 0.0:
					hidden = now_s() - t0 - told
			if Engine.get_physics_frames() % 300 == 0:
				qa("prey_5s", {"s": roundi(now_s() - t0), "gap": roundi(d), "he_v": roundi(a.velocity.length()), "me_v": roundi(s.velocity.length()), "he_power": [snappedf(a.velocity.dot(-a.global_basis.z), 0.1), a.cruise_state, a.get("boosting"), s.get("boosting")], "he_nose": roundi(rad_to_deg((-a.global_basis.z).angle_to(to))), "he_sees": seen, "i_see": id in gx.contacts.get(int(s.team), []), "goods": roundi(_m_goods(s) - g0)})
			if now_s() - t0 > 30.0 and d > 7000.0:
				break
			await get_tree().physics_frame
		state.stop = true
		key(KEY_W, false)
		key(KEY_SHIFT, false)
		qa("prey", {"round": r, "hunter": hunter, "leaves": leaves, "told_s": snappedf(told, 0.1), "told_m": roundi(at), "words": words, "nearest": roundi(least), "caught": under >= 5.0 or not s.alive, "hidden_after_line": snappedf(hidden, 0.1), "cruised": shift_ok, "secs": roundi(now_s() - t0), "hull": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) else 0.0})
		a.queue_free()
		await wait(26.0)   # with the next start it is more than 30 s: a new meeting for the CLOSING line


## The plate about being seen: every change with its time.
func _cluster_log(s: Node, vs) -> void:
	var was := "?"
	while is_instance_valid(s) and s.alive:
		await get_tree().physics_frame
		var w: String = vs.call("line", arena.galaxy, arena.match_rules, s)
		var head := w.split(",")[0]
		if head != was:
			was = head
			qa("cluster_seen", {"line": w, "drawn": str(ctl().get("_void_line")) if ctl().get("_void_line") != null else "", "contacts_foe": s.ship_id in arena.galaxy.contacts.get(1 - int(s.team), []), "marks": arena.galaxy.void_marks.size()})


func _cluster_hunt(sys: Dictionary, gate: Vector3, pool: Array, pick: int) -> void:
	var gx = arena.galaxy
	var sid: int = int(sys.id)
	var foe: int = 1 - int(me().team)
	for silent in ([true] if "--qa-silent" in OS.get_cmdline_user_args() else [false, true]):
		var at: Vector3 = arena.rocks[pick][0] - gx.system(sid).offset
		var id: int = arena.spawn_design(foe, "Gleaner", gx.to_world(sid, at + Vector3(0, 0, 1).rotated(Vector3.UP, 1.0) * (arena.rocks[pick][1] + 60.0)), 0.0, 0, DesignLib.get_design("Gleaner"), sid)
		var m: Node = arena.ships[id]
		stock_ship(m)
		m.set_meta("farm_rock", pick)
		if silent:
			m.set_meta("coast", true)
			for mi in m.types.size():
				if m.types[mi] == "mining":
					m.hp[mi] = 0.0
		var s = await scene_ship("Ranger", sid, gate * 0.985, Vector3.ZERO)
		stock_ship(s)
		var t0 := now_s()
		var seen := -1.0
		var marks := 0
		var last_mark := -9.0
		var goal := Vector3.INF
		var tour := pool.duplicate()   # nothing on the map: from rich rock to rich rock, nearest first
		var visited := []
		qa("hunt", {"silent": silent, "km": roundi(s.global_position.distance_to(m.global_position) / 1000.0)})
		while now_s() - t0 < 420.0 and s.alive and m.alive and seen < 0.0:
			if id in gx.contacts.get(int(s.team), []):
				seen = now_s() - t0
				break
			var mk = gx.void_marks.get(id, null)
			if mk != null:
				if float(mk[2]) > last_mark:
					last_mark = float(mk[2])
					marks += 1
				goal = mk[0]
			elif goal == Vector3.INF or s.global_position.distance_to(goal) < 1200.0:
				tour = tour.filter(func(i): return visited.all(func(v): return v.distance_to(arena.rocks[i][0]) > 2500.0))
				if tour.is_empty():
					break
				tour.sort_custom(func(a, b): return arena.rocks[a][0].distance_to(s.global_position) < arena.rocks[b][0].distance_to(s.global_position))
				goal = arena.rocks[tour[0]][0]
				visited.append(goal)
			_m_far = 400.0
			await _m_go(goal, 1000.0, 30.0 if s.global_position.distance_to(goal) > 6000.0 else 10.0)   # (each new leg lets SHIFT go once)
		qa("hunt_seen", {"silent": silent, "seen_s": roundi(seen), "marks": marks, "looked_at": visited.size(), "gap": roundi(s.global_position.distance_to(m.global_position)), "mine_seen_by_him": s.ship_id in gx.contacts.get(foe, []), "v": roundi(s.velocity.length())})
		if seen >= 0.0:
			var ts := now_s()
			await _close_in(m, 350.0, 90.0)
			qa("hunt_reach", {"silent": silent, "secs": roundi(now_s() - ts), "gap": roundi(s.global_position.distance_to(m.global_position)), "him_v": roundi(m.velocity.length())})
		for o in [m, s]:   # both out of the way before the next hunt: nobody of my team may stand beside him
			if is_instance_valid(o):
				o.set_meta("coast", true)
				o.global_position = gx.to_world(sid, -gate) + Vector3(0, 3000, 0)
				for mi in o.types.size():
					if o.types[mi] == "mining":
						o.hp[mi] = 0.0
		await wait(15.0)


## --qa-scene=jumpin [--qa-to=NAME]: from my home's gate into the next system,
## 60 s there (29 Dec: a host stood still for good on such an arrival).
func scene_jumpin() -> void:
	var gx = arena.galaxy
	var home: int = _base_of(int(me().team)).system
	var to := -1
	for i in gx.system_count():
		if gx.system(i).name == _qa_opt("to", "Nymor"):
			to = i
	var from: int = home
	for i in gx.system_count():
		if i != to and gx.route(i, to).size() == 1:
			from = i
	var g: Vector3 = gx.local_of(gx.jump_point(from, to))
	var s = await scene_ship(_qa_opt("ship", "Ranger"), from, g * 0.99, g)
	stock_ship(s)
	arena.economy.jumps_left[s.ship_id] = 2
	goal_override = to
	travel_only = true
	await phase_travel(120.0)
	qa("jumpin", {"in": gx.system(gx.ship_system(ship())).name})
	await wait(60.0)
	qa("jumpin_end", {})


## Who fired and hit how much; heads without the counters give an empty list.
func _afired() -> Dictionary:
	return arena.get("qa_fired") if arena.get("qa_fired") != null else {}


func _adealt() -> Dictionary:
	return arena.get("qa_dealt") if arena.get("qa_dealt") != null else {}


## --qa-scene=wayto --qa-to=NAME [--qa-straight]: from the gate of that system to
## the enemy Outpost there, along CLEAR WAY or straight, and what holds the cruise.
## --qa-to=home --qa-out [--qa-up=9]: the other way, from so many km over home to the gate.
func scene_wayto() -> void:
	if "--qa-dark" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = false
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var to := -1
	for i in gx.system_count():
		if gx.system(i).name == _qa_opt("to", "Niulpe"):
			to = i
	var goal: Node = null
	for id in arena.ships:
		if MatchRules.is_base(arena.ships[id]) and int(arena.ships[id].system) == to:
			goal = arena.ships[id]
	if _qa_opt("to", "") == "home":
		goal = _base_of(int(me().team))
		to = goal.system
	var g: Vector3 = gx.system(to).jumps.values()[int(_qa_opt("gate", "0"))]
	var end: Vector3 = goal.global_position
	var from: Vector3 = g * 0.99
	if "--qa-out" in OS.get_cmdline_user_args():   # from beside home, --qa-up=KM over it, to the gate
		from = gx.local_of(goal.global_position) + Vector3(0, float(_qa_opt("up", "0")) * 1000.0 + goal.radius + 300.0, 0)
		end = gx.to_world(to, g)
	var s = await scene_ship(_qa_opt("ship", "Ranger"), to, from, gx.local_of(end))
	stock_ship(s)
	var sd: Dictionary = gx.system(to)
	qa("wayto_sys", {"name": sd.name, "type": sd.type, "radius_km": roundi(GalaxyGen.radius_of(sd) / 1000.0), "features": sd.features.map(func(f): return str(f.keys()).left(120)).slice(0, 12), "clouds": str(sd.get("clouds", sd.get("nebulae", []))).left(600)})
	var t0 := now_s()
	var last := -99.0
	var held := {}
	var slow := 0.0
	var fan := []
	var plates := []
	var fog := 0.0
	var was := ""
	key(KEY_W, true)
	while now_s() - t0 < 500.0 and is_instance_valid(s) and s.alive and s.global_position.distance_to(end) > 3000.0:
		if "--qa-fine" in OS.get_cmdline_user_args() and Engine.get_process_frames() % 60 == 0 and s.cruise:
			var lo: Vector3 = s.global_position - sd.offset
			qa("wayto_fine", {"fog": GalaxyGen.cloud_at(sd, lo), "wind": Phenomena.in_shell_wind(sd, lo), "fight": ShipSystems.in_fight(s, arena), "crawl_t": snappedf(ClearWay._crawl_t, 0.1), "k": ClearWay.kind, "no": ClearWay.no_way, "line": ClearWay.crawl_line(), "act": ClearWay.active, "paper": ClearWay._paper.size(), "v": roundi(s.velocity.length())})
		if GalaxyGen.cloud_at(sd, s.global_position - sd.offset) and "--qa-pics" in OS.get_cmdline_user_args():
			fog += get_physics_process_delta_time()
			if fog > 8.0 and fog < 900.0:
				fog = 1000.0
				await shot("way_fog")
				qa("wayto_fog", {"v": roundi(s.velocity.length()), "line": ClearWay.crawl_line(), "no_way": ClearWay.no_way, "words": _screen_words()})
		if ClearWay.active and not ClearWay.plate() in plates and plates.size() < 5 and "--qa-pics" in OS.get_cmdline_user_args():
			plates.append(ClearWay.plate())
			await wait(1.0)
			await shot("way_%d" % plates.size())
			qa("wayto_plate", {"plate": ClearWay.plate(), "words": _screen_words()})
		cruise_toward(end if "--qa-straight" in OS.get_cmdline_user_args() else nav_to(end))
		await get_tree().physics_frame
		var l: Vector3 = s.global_position - sd.offset
		var why: String = str(gx.phenomena.shadow_why(s.global_position, to))
		if gx.belts.crawl_at(to, l) != 1.0:
			why += " crawl"
		if gx.belts.in_band(to, l, 1500.0):
			why += " band"
		if gx.call("_cloud_at", sd, l):
			why += " cloud"
		var da: int = ShipSystems.dust_ahead(gx, s, gx.phenomena.clock())
		if da > 0:
			why += " IN DUST" if da == 2 else " dust ahead"
		if ClearWay.active and ClearWay.kind == "dust" and s.velocity.length() < 40.0:
			slow += get_physics_process_delta_time()
			if slow > 8.0 and slow < 900.0 and "--qa-letgo" in OS.get_cmdline_user_args():
				slow = 1000.0
				var say := func(tag: String) -> void:
					qa("letgo", {"what": tag, "mps": snappedf(s.velocity.length(), 0.1), "off_nose": roundi(rad_to_deg(s.velocity.angle_to(-s.global_basis.z))), "thrust_top": snappedf(s.normal_top, 0.1), "own_top": snappedf(s.own_top, 0.1), "state": s.cruise_state, "v": s.velocity.snapped(Vector3.ONE * 0.1), "nose": (-s.global_basis.z).snapped(Vector3.ONE * 0.01), "force": str(gx.phenomena.get("force_on")).left(80)})
				for k in 3:
					say.call("SHIFT and W")
					await wait(3.0)
				key(KEY_SHIFT, false)
				for k in 5:
					await wait(3.0)
					say.call("only W")
				key(KEY_W, false)
				for k in 4:
					await wait(4.0)
					say.call("nothing")
				return
			if slow > float(fan.size()) * 20.0 + 3.0 and fan.size() < 4:   # stuck beside the arrow: which directions would the cruise take?
				var wp: Vector3 = ClearWay.point - s.global_position
				var row := []
				for a in [-60, -40, -25, -15, -10, -5, -2, 0, 2, 5, 10, 15, 25, 40, 60]:
					var dir: Vector3 = wp.normalized().rotated(Vector3.UP, deg_to_rad(a))
					var hit := -1
					for m in range(100, 6000, 50):
						if Phenomena.grit_at(sd, l + dir * m, gx.phenomena.clock()):
							hit = m
							break
					row.append("%d:%d" % [a, hit])
				fan.append(row)
				qa("wayto_fan", {"slow_s": roundi(slow), "wp_m": roundi(wp.length()), "nose_off": roundi(nose_error_to(ClearWay.point)), "drift_off_nose": roundi(rad_to_deg(s.velocity.angle_to(-s.global_basis.z))), "v": snappedf(s.velocity.length(), 0.1), "inside": Phenomena.grit_at(sd, l, gx.phenomena.clock()), "first_grit_m": row, "points": ClearWay.path.size(), "seg_clear": ClearWay._seg_clear(gx, to, sd, l, ClearWay.point - sd.offset, gx.phenomena.clock(), false), "turn": roundi(rad_to_deg(wp.angle_to(ClearWay.goal - s.global_position)))})
		if s.velocity.length() < 1500.0 and now_s() - t0 > 10.0:
			held[why] = held.get(why, 0.0) + get_physics_process_delta_time()
		if now_s() - last > 10.0 or why != was:
			last = now_s()
			was = why
			qa("wayto", {"cw": [ClearWay.kind, ClearWay.active, ClearWay.no_way, ClearWay.crawl_line(), ClearWay.why(gx, s), Engine.get_process_frames()], "s": roundi(now_s() - t0), "km": roundi(s.global_position.distance_to(end) / 1000.0), "v": roundi(s.velocity.length()), "why": why, "wp_m": roundi(s.global_position.distance_to(nav_to(end))), "note": s.jump_note, "state": s.cruise_state, "arrow": ClearWay.active, "arrow_km": roundi(ClearWay.point.distance_to(s.global_position) / 1000.0) if ClearWay.active else -1, "kind_of": str(ClearWay.kind), "screen": _screen_words().filter(func(w): return "CLOUD" in w.to_upper() or "WAY" in w or "CRUISE" in w.to_upper() or "SLOW" in w.to_upper())})
	qa("wayto_end", {"secs": roundi(now_s() - t0), "km_left": roundi(s.global_position.distance_to(end) / 1000.0), "slow_s": held, "type": sd.type})


## --qa-scene=cloudmap --qa-to=NAME: how much of each way gate to gate and gate to
## Outpost lies in cloud, straight. No flight.
func scene_cloudmap() -> void:
	var gx = arena.galaxy
	for i in gx.system_count():
		var sd: Dictionary = gx.system(i)
		var spots := {}
		for k in sd.jumps:
			spots["gate " + str(gx.system(int(k)).name)] = sd.jumps[k]
		for id in arena.ships:
			if MatchRules.is_base(arena.ships[id]) and int(arena.ships[id].system) == i:
				spots["Outpost"] = arena.ships[id].global_position - sd.offset
		var ks := spots.keys()
		for a in ks.size():
			for b in range(a + 1, ks.size()):
				var n := 0
				for q in 400:
					n += int(GalaxyGen.cloud_at(sd, (spots[ks[a]] as Vector3).lerp(spots[ks[b]], (q + 0.5) / 400.0)))
				var km: float = (spots[ks[a]] as Vector3).distance_to(spots[ks[b]]) / 1000.0
				qa("cloudmap", {"sys": sd.name, "type": sd.type, "from": ks[a], "to": ks[b], "km": roundi(km), "in_cloud_km": roundi(km * n / 400.0)})


## --qa-scene=wrecks [--qa-rounds=12]: enemies in a clump before my nose, the
## first one locked with a right click; all lose parts, the locked one becomes a
## wreck and I keep pointing at it, then the others. 29 Dec: does the game freeze?
func scene_wrecks() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = gx.system(home).jumps.values()[0] * 0.9
	var kinds: Array = _qa_opt("foes", "Ranger,Dart,Ranger,Mosquito").split(",")
	var own := "--qa-own" in OS.get_cmdline_user_args()   # my own ship loses parts too and is the last wreck of the round
	var s = await scene_ship(_qa_opt("ship", "Ranger"), home, at, at * 0.5)
	stock_ship(s)
	var dice := RandomNumberGenerator.new()
	dice.seed = int(_qa_opt("dice", "1"))
	var wrecks := 0
	for r in int(_qa_opt("rounds", "12")):
		var f: Vector3 = -s.global_basis.z
		var side: Vector3 = f.cross(Vector3.UP).normalized()
		var foes := []
		for k in 4:
			var team: int = int(me().team) if k == 3 else 1 - int(me().team)   # one of mine beside them
			var id: int = arena.spawn_design(team, kinds[k], s.global_position + f * 260.0 + side * (k - 1) * 75.0, 0.0, 0, DesignLib.get_design(kinds[k]), home)
			foes.append(arena.ships[id])
			foes[-1].set_meta("coast", true)
		await wait(1.0)
		var t0 := now_s()
		while now_s() - t0 < 6.0 and not (ctl().pilot_locked() and target() == foes[0]):
			steer_to(foes[0].global_position)
			await get_tree().physics_frame
			if nose_error_to(foes[0].global_position) < 4.0 and Engine.get_physics_frames() % 40 == 0:
				await click(MOUSE_BUTTON_RIGHT)
		var locked: bool = target() == foes[0]
		var most := 0
		for q in int(_qa_opt("shell", "30")):   # parts go, on every one of them
			for o in foes + ([s] if own else []):
				if is_instance_valid(o) and o.alive:
					var live: Array = range(o.types.size()).filter(func(i): return o.hp[i] > 0.0 and not Defs.family(o.types[i]) in ["helm", "reactor", "core", "bridge"])
					if live.size() > 4 and (q < 30 or q % 6 == 0):   # after that slowly, so fires and sparks come and go
						o.damage_module(live[dice.randi() % live.size()], 400.0, 0.0, arena)
			await wait(0.25)
			if is_instance_valid(foes[0]) and foes[0].alive and ship() != null and target() != foes[0]:   # it stays my target through all of it
				steer_to(foes[0].global_position)
				if q % 4 == 0 and nose_error_to(foes[0].global_position) < 6.0:
					await click(MOUSE_BUTTON_RIGHT)
			if ctl().get("lone") != null:
				most = maxi(most, ctl().lone.moved.size())
		for o in ([foes[1], foes[2], foes[3], s, foes[0]] if own else foes):   # the locked one first, my nose stays on it (own: I die while it is still in my window)
			if not is_instance_valid(o) or not o.alive:
				continue
			for i in o.types.size():
				if Defs.family(o.types[i]) in ["helm", "bridge"]:
					o.damage_module(i, 9999.0, 0.0, arena)
			wrecks += int(not o.alive)
			var t1 := now_s()
			while now_s() - t1 < (6.0 if o == foes[0] else 2.0):
				if is_instance_valid(foes[0]) and ship() != null:
					steer_to(foes[0].global_position)
				await get_tree().physics_frame
		var seen_wrecks := 0   # every wreck locked by a right click and looked at in the window, while it loses more parts
		for o in ([] if own else foes):
			if not is_instance_valid(o) or o.alive:
				continue
			var t2 := now_s()
			var in_window := false
			while now_s() - t2 < 9.0 and is_instance_valid(o):
				steer_to(o.global_position)
				await get_tree().physics_frame
				var tv = ctl()._target_view
				in_window = in_window or ctl()._split_on() and o in ctl()._split.cards or tv != null and tv.is_visible_in_tree() and is_instance_valid(tv._shown) and tv._shown == o
				if target() != o and nose_error_to(o.global_position) < 4.0 and Engine.get_physics_frames() % 40 == 0:
					await click(MOUSE_BUTTON_RIGHT)
				if Engine.get_physics_frames() % 20 == 0:
					for w in foes:
						if is_instance_valid(w):
							var left: Array = range(w.types.size()).filter(func(i): return w.hp[i] > 0.0)
							if left.size() > 6:
								w.damage_module(left[dice.randi() % left.size()], 400.0, 0.0, arena)
			seen_wrecks += int(in_window)
		var lone = ctl().get("lone")
		qa("wrecks", {"round": r, "locked": locked, "wrecks": wrecks, "still_locked": ctl().pilot_locked(), "window": str(ctl()._target_view._shown.display_name()) if ctl()._target_view != null and is_instance_valid(ctl()._target_view._shown) else "", "moved": lone.moved.size() if lone != null else -1, "moved_most": most, "wrecks_in_window": seen_wrecks, "split": ctl()._split_on()})
		if own:
			s = await scene_ship(_qa_opt("ship", "Ranger"), home, at + Vector3(0, 0, 3000.0 * (r + 1)), at * 0.5)
			stock_ship(s)
		else:
			s.global_position += side * 3000.0   # on to a clean place, away from all of them at once
		await wait(1.0)
	qa("wrecks_end", {"wrecks": wrecks})


## --qa-scene=turnline: a system's star turns to strange matter. The host sits in the
## middle system and seeds it, a friend (same scene, joined) stays at home. Both log
## when the words STRANGE MATTER stand on their screen.
func scene_turnline() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var ph = gx.phenomena
	var sys := 0
	for i in gx.system_count():
		if gx.system(i).jumps.size() > gx.system(sys).jumps.size():
			sys = i
	var host: bool = multiplayer.is_server()
	if host:
		var g: Vector3 = gx.system(sys).jumps.values()[0]
		var s = await scene_ship("Ranger", sys, g * 0.9, Vector3.ZERO)
		stock_ship(s)
		await wait(float(_qa_opt("before", "5")))
	var t0 := now_s()
	var step := 0
	var was := {}
	var counts := {}
	while now_s() - t0 < float(_qa_opt("watch", "100")):
		await get_tree().process_frame
		if host and step == 0:
			step = 1
			ph.seed_system(sys, -1)
			qa("turnline", {"does": "seeded", "sys": gx.system(sys).name, "me_in": gx.system(gx.ship_system(ship())).name if ship() != null else ""})
		elif host and step == 1 and now_s() - t0 > 12.0:
			step = 2
			var d: float = ph.seeds[sys].dur
			ph._sync_seed.rpc(sys, ph.clock() - d * 0.6 + 20.0, d, -1)
			qa("turnline", {"does": "star turns in 20 s"})
		var now := {}
		for w in _screen_words():
			if "STRANGE MATTER" in str(w).to_upper():
				now[str(w)] = true
		for w in now:
			if not was.has(w):
				counts[w] = int(counts.get(w, 0)) + 1
				qa("turnline", {"on": w, "at": snappedf(now_s() - t0, 0.1), "nth": counts[w]})
				if str(OS.get_cmdline_user_args()).contains("--shots="):
					await shot("turnline-%d" % counts.size())
		for w in was:
			if not now.has(w):
				qa("turnline", {"off": w.left(60), "at": snappedf(now_s() - t0, 0.1)})
		was = now
	qa("turnline_end", {"lines": counts, "me_in": gx.system(gx.ship_system(ship())).name if ship() != null else "", "hull": snappedf(ship().health_fraction(), 0.01) if ship() != null else -1})


## --qa-scene=cloakhits [--qa-rounds=15] [--qa-forced]: an enemy Shade with a cloak
## before my Ranger. I shoot it with real clicks, it goes (its cloak is started for
## it), stays hidden under my nose while marks on its hull fade and smoke changes,
## then my next shots hit it and it shows itself again. Every round a new time.
## 29 Dec: did the game stand still when it came back? Drawn only.
func scene_cloakhits() -> void:
	var gx = arena.galaxy
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = gx.system(home).jumps.values()[0] * 0.9
	var s = await scene_ship("Ranger", home, at, at * 0.5)
	stock_ship(s)
	var f: Vector3 = -s.global_basis.z
	var id: int = arena.spawn_design(1 - int(me().team), "Shade", s.global_position + f * float(_qa_opt("gap", "170")), 0.0, 0, DesignLib.get_design("Shade"), home)
	var foe: Node = arena.ships[id]
	foe.set_meta("coast", true)
	foe.set_meta("lab_crew", "hostile")   # else its power goes off with nobody aboard
	stock_ship(foe)
	await wait(1.0)
	var forced := "--qa-forced" in OS.get_cmdline_user_args()
	var fx = arena.find_children("*", "", true, false).filter(func(n): return n.has_method("_pin") and n.has_method("_update_lights"))
	var own := "--qa-mine" in OS.get_cmdline_user_args()   # I sit in the Shade and press I myself, twice a round
	if own:
		foe.set_meta("coast", true)
		s = await scene_ship("Shade", home, at + Vector3(0, 900, 0), at * 0.5)
		stock_ship(s)
		foe = s
	var backs := 0
	var most := 0
	var hits := 0
	for r in int(_qa_opt("rounds", "15")):
		if not is_instance_valid(foe) or not foe.alive:
			break
		for i in foe.hp.size():
			if not foe.part_gone(i):
				foe.hp[i] = Defs.MODULES[foe.types[i]].hp
		foe.cloak = Cloak.OFF
		foe.velocity = Vector3.ZERO
		s.velocity = Vector3.ZERO
		if own:
			foe.cloak_t = 0.0
			await tap(KEY_I)
			await wait(0.3)
		elif not ctl().pilot_locked():
			steer_to(foe.global_position)
			await wait(0.4)
			await click(MOUSE_BUTTON_RIGHT)
		var h0: float = foe.health_fraction()
		var t := now_s()
		while not own and now_s() - t < 3.0:
			steer_to(foe.global_position)
			await click(MOUSE_BUTTON_LEFT)
			await get_tree().physics_frame
		if not own:
			await wait(1.2)   # my last shots land
		if not own and foe.cloak == Cloak.OFF:
			Cloak.start(foe, arena)
		t = now_s()
		var hidden := false
		while now_s() - t < 16.0 and Cloak.on(foe):
			if not own:
				steer_to(foe.global_position)
			hidden = hidden or foe.cloak == Cloak.HIDDEN
			if foe._cloak_look != null:
				most = maxi(most, foe._cloak_look._put_out.size())
			if not "--qa-plain" in OS.get_cmdline_user_args() and Engine.get_physics_frames() % 10 == 0 and (hidden or now_s() - t > 1.6):   # smoke and fire on its parts come and go
				var i: int = randi() % foe.hp.size()
				if not Defs.family(foe.types[i]) in ["cloak", "reactor", "helm", "battery", "power", "heart"] and not foe.part_gone(i):
					foe.hp[i] = Defs.MODULES[foe.types[i]].hp * [1.0, 0.5, 0.2][randi() % 3]
				if forced and not fx.is_empty():
					fx[0]._pin(foe, foe.cell_pos(randi() % foe.hp.size()), Color.ORANGE, false)
			await get_tree().physics_frame
			if hidden and now_s() - t > 10.0:   # now I shoot at the place where it is
				if own:
					await tap(KEY_I)
				else:
					await click(MOUSE_BUTTON_LEFT)
		backs += int(hidden and not Cloak.on(foe))
		hits += int(h0 > foe.health_fraction())
		await wait(2.5)
		qa("cloakhits", {"round": r, "hidden": hidden, "ended": not Cloak.on(foe), "back": backs, "put_out_most": most, "put_out_now": foe._cloak_look._put_out.size() if foe._cloak_look != null else -1, "hull": snappedf(foe.health_fraction(), 0.01), "locked": ctl().pilot_locked()})
		if r == 0:
			await shot("cloak_back")
	qa("cloakhits_end", {"backs": backs, "hit_rounds": hits, "most": most})


## --qa-scene=fireat: two enemies with full crews shoot at my Vanguard, one ahead,
## one to the side. I sit at the helm, at a gun and in the control room, and look
## whether FIRING AT YOU stands at the one that fires, and when it goes.
func scene_fireat() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var mr = arena.match_rules
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = gx.system(home).jumps.values()[0] * 0.9
	var s = await scene_ship("Vanguard", home, at, at * 0.5)
	stock_ship(s)
	var full: Array = Array(s.hp)
	var f: Vector3 = -s.global_basis.z
	var side: Vector3 = s.global_basis.x
	_raid = {"haul": [], "ships": [], "fetch": []}
	var foes := []
	for q in [["Vanguard", f * 330.0], ["Ranger", side * 300.0 - f * 60.0]]:
		var way: Vector3 = -q[1].normalized()
		var id: int = arena.spawn_design(1 - int(me().team), q[0], s.global_position + q[1], atan2(-way.x, -way.z), 0, DesignLib.get_design(q[0]), home)
		var o: Node = arena.ships[id]
		stock_ship(o)
		_raid_people(o, true, 9, 1.0)
		mr._bot_state[id] = {"goal": "raid", "dest": s.global_position, "base": s.ship_id, "sys": home, "at": 1e9}
		foes.append(o)
	var args := OS.get_cmdline_user_args()
	if "--qa-beam" in args:   # a third that burns me with a beam array and sends no shots
		var pid: int = arena.spawn_design(1 - int(me().team), "Prism", s.global_position - side * 260.0, atan2(-side.x, -side.z), 0, DesignLib.get_design("Prism"), home)
		var pr: Node = arena.ships[pid]
		stock_ship(pr)
		_raid_people(pr, true, 9, 1.0)
		mr._bot_state[pid] = {"goal": "raid", "dest": s.global_position, "base": s.ship_id, "sys": home, "at": 1e9}
		foes.append(pr)
	get_tree().physics_frame.connect(_raid_haul)
	var aim := func() -> void:
		for o in foes:
			if is_instance_valid(o) and o.alive and mr._bot_state.has(o.ship_id):
				mr._raid_aim(o, mr._bot_state[o.ship_id])
				if "--qa-hold" in args and o == foes[0] and o.types.has("tractor"):
					o.tractor_on = "ship:%d" % s.ship_id
					o.tractor_mod = o.types.find("tractor")
					o.tractor_time = 5.0
				if o.types.has("aperture") and o.get_meta("dev_people", []).size() > 1:
					o.array_mod = o.types.find("aperture")
					o.array_on = true
					o.array_heat = 0.0
					o.array_locked = false
	get_tree().physics_frame.connect(aim)
	var m = ctl()._markers
	var free_gun: Array = s.seats().filter(func(x): return str(x).begins_with("gun"))
	var sp = ctl()._split   # the pilot's words are drawn by the split view, the others' by the markers
	var said_now := func() -> Array:
		var out: Array = m.fire_said.duplicate()
		if me().get("seat", "") == "helm":
			for r in sp.fire_words_at:
				out.append([" + ".join(sp.fire_marked.keys().map(func(id): return arena.ships[id].display_name() if arena.ships.has(id) else "?")), r])
		return out
	var only := OS.get_cmdline_user_args()
	for seat in (["helm"] if "--qa-helm" in only else [free_gun[0]] if "--qa-gun" in only else ["control"] if "--qa-control" in only else ["helm", free_gun[0], "control"]):
		for i in s.hp.size():   # I live through all of it
			if not s.part_gone(i):
				s.hp[i] = full[i]
		if seat != "helm":
			arena._put_in_seat(multiplayer.get_unique_id(), s.ship_id, seat)
			arena._sync_crew.rpc(arena.crew)
		await wait(1.5)
		var t0 := now_s()
		var last := {}      # foe id -> its last shot on the way to me
		var fires := 0.0
		var said := 0.0
		var wrong := {}
		var words := {}
		var over := {}
		var shot_at := [2.0, 9.0]
		var launched := {}      # foe id -> its last shot, from the host's own list of shots: not what the words read
		var known := {}
		var astray := {}
		var unsaid := {}
		var fx = ctl()._fx
		var one_rule: bool = "fires_most" in fx
		var most := 0
		var turns := []      # [s, who the words name now]
		var gaps := 0
		var more := {}       # what the words count -> frames
		while now_s() - t0 < (30.0 if "--qa-long" in args else 16.0) and s.alive:
			if one_rule:
				if fx.fires_most != most:
					if most != 0 and fx.fires_most == 0:
						gaps += 1
					most = fx.fires_most
					turns.append([snappedf(now_s() - t0, 0.1), arena.ships[most].display_name() if arena.ships.has(most) else "-"])
				var c := "%d firing%s" % [fx.firing.size(), fx.fire_more()]
				more[c] = int(more.get(c, 0)) + 1
			for i in s.hp.size():   # I live through all of it, whatever they shoot
				if not s.part_gone(i):
					s.hp[i] = full[i]
			for pid in arena._projectiles:
				if not known.has(pid):
					known[pid] = true
					launched[int(arena._projectiles[pid].get("owner", 0))] = now_s()
			var b := now_s()
			await RenderingServer.frame_post_draw
			var dt := now_s() - b
			for id in ctl()._fx.shooters:
				last[id] = now_s()
			var firing: Array = last.keys().filter(func(id): return now_s() - last[id] <= 2.3)
			fires += dt if not firing.is_empty() else 0.0
			var all_said := " ".join(said_now.call().map(func(q): return str(q[0])))
			if not ctl()._fx.shooters.is_empty() and all_said == "":
				if not "silent" in over:
					over["silent"] = {"who": arena.ships[fx.fires_most].display_name() if one_rule and arena.ships.has(fx.fires_most) else "?", "packs": m.edge_pack.packs.size(), "arrows": m.edge_arrows.duplicate(), "words": m.edge_words.duplicate()}
					await shot("fire_%s_silent" % seat)
				unsaid["shots on the way, nothing said"] = snappedf(float(unsaid.get("shots on the way, nothing said", 0.0)) + dt, 0.01)
			for o in foes.filter(func(q): return is_instance_valid(q)):
				for i in o.hp.size():
					o.hp[i] = Defs.MODULES[o.types[i]].hp if not o.part_gone(i) else o.hp[i]
				var nm := str(o.display_name()).get_slice(" ", 1)
				var ago: float = now_s() - float(launched.get(o.ship_id, -100.0))
				if nm in all_said and ago > 5.0:
					astray[nm] = snappedf(float(astray.get(nm, 0.0)) + dt, 0.1)
				if not nm in all_said and ago < 0.7:
					unsaid[nm] = snappedf(float(unsaid.get(nm, 0.0)) + dt, 0.1)
			said += dt if not said_now.call().is_empty() else 0.0
			for q in said_now.call():
				var txt := str(q[0])
				words[txt.get_slice("·", 0)] = int(words.get(txt.get_slice("·", 0), 0)) + 1
				var named: bool = firing.any(func(id): return arena.ships.has(id) and str(arena.ships[id].display_name()).get_slice(" ", 1) in txt)
				if not named:
					wrong[txt] = int(wrong.get(txt, 0)) + 1
				var r: Rect2 = q[1]
				if ctl()._incoming_rect.has_area() and ctl()._incoming_rect.intersects(r):
					over["incoming"] = int(over.get("incoming", 0)) + 1
				var tv = ctl()._target_view
				if tv != null and tv.is_visible_in_tree() and tv.get_global_rect().intersects(r):
					over["window"] = int(over.get("window", 0)) + 1
				if m._own.has_area() and m._own.grow(-4.0).intersects(r):
					over["own ship"] = int(over.get("own ship", 0)) + 1
				if not Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(r):
					over["edge"] = int(over.get("edge", 0)) + 1
			if said_now.call().size() > 1:
				over["two at once"] = int(over.get("two at once", 0)) + 1
			if not shot_at.is_empty() and now_s() - t0 > shot_at[0] and not said_now.call().is_empty():
				await shot("fire_%s_%d" % [seat, shot_at[0]])
				shot_at.pop_front()
		foes = foes.filter(func(q): return is_instance_valid(q))
		for o in foes:   # they stop: how long do the words stand?
			o.set_meta("dev_people", ["helm"])
			o._ctl_key = []
		var t1 := now_s()
		var lastfire := now_s()
		var gone := -1.0
		while now_s() - t1 < 12.0:
			await RenderingServer.frame_post_draw
			if not ctl()._fx.shooters.is_empty():
				lastfire = now_s()
				gone = -1.0
			elif gone < 0.0 and said_now.call().is_empty():
				gone = now_s() - lastfire
		await shot("fire_%s_after" % seat)
		qa("fireat", {"names": turns, "gaps": gaps, "count": more, "burnt": foes.filter(func(q): return q.types.has("aperture")).map(func(q): return [q.array_on, fx.burns(q, s) if one_rule else false]), "astray_s": astray, "shoots_unsaid_s": unsaid, "alive": s.alive, "seat": seat, "real": me().get("seat", ""), "fires_s": roundi(fires), "said_s": roundi(said), "words": words, "wrong": wrong, "over": over, "gone_after": snappedf(gone, 0.1), "hull": snappedf(s.health_fraction(), 0.01)})
		for o in foes:
			o.set_meta("dev_people", ["helm"] + CrewDrones.guns(o).slice(0, 9))
			o._ctl_key = []
	qa("fireat_end", {})


## --qa-scene=leftalone, two joined games: I at a gun, my friend at the helm, no
## enemy near. After 10 s the friend stands up (F). What is heard at the gun after?
## (Sfx.alert and power_off print themselves in a local patch.)
func scene_leftalone() -> void:
	get_window().size = Vector2i(1280, 720)
	if multiplayer.is_server():
		var there := func(): return arena.crew.keys().filter(func(q): return q != 1 and BotBoard.person(arena.crew[q]))
		var w0 := wall_s()
		while there.call().is_empty() and wall_s() - w0 < 200.0:
			await get_tree().physics_frame
		await wait(3.0)
		var gx = arena.galaxy
		var home: int = _base_of(int(me().team)).system
		var at: Vector3 = gx.system(home).jumps.values()[0] * 0.6
		var s = await scene_ship("Vanguard", home, at, Vector3.ZERO)
		stock_ship(s)
		var q: int = there.call()[0]
		arena.crew[q].team = me().team
		arena._put_in_seat(1, s.ship_id, s.seats().filter(func(x): return str(x).begins_with("gun"))[0])
		arena._put_in_seat(q, s.ship_id, "helm")
		arena._sync_crew.rpc(arena.crew)
		var t0 := now_s()
		var left := -1.0
		var line := 0.0
		while now_s() - t0 < 60.0:
			await get_tree().physics_frame
			if left < 0.0 and now_s() - t0 > 3.0 and not arena.seat_taken(s.ship_id, "helm"):
				left = now_s()
				qa("leftalone", {"helm": "empty", "at": snappedf(now_s() - t0, 0.1)})
			if now_s() > line:
				line = now_s() + 4.0
				qa("leftalone", {"since": snappedf(now_s() - left, 0.1) if left > 0.0 else -1.0, "seat": me().get("seat", ""), "power": s.has_power(), "online": range(s.types.size()).filter(func(i): return s.is_online(i)).size(), "of": s.types.size()})
	else:
		while me().get("seat", "") != "helm" or ship() == null or not "Vanguard" in ship().display_name():
			await get_tree().physics_frame
		await wait(10.0)
		await tap(KEY_F)
		qa("leftalone", {"friend": "stood up", "seat": me().get("seat", "")})
		await wait(60.0)


## --qa-scene=crawl: alone in a loaded Wayfarer, W and SHIFT held, a pirate Mosquito
## 950 m away all the time (it goes far away after --qa-far=S). Pictures: is the pilot
## told why fast travel is off, that the thrusters run dry, and what to do?
func scene_crawl() -> void:
	get_window().size = Vector2i(1280, 720)
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = arena.galaxy.system(home).jumps.values()[0] * 0.9
	var s = await scene_ship("Wayfarer", home, at, at * 0.5)
	Storage.current.put(s, "volatiles", 90)
	var foe: int = arena.spawn_design(1 - int(me().team), "Mosquito", s.global_position + Vector3(900, 300, 0), 0.0, 0, DesignLib.get_design("Mosquito"), home)
	var far := float(_qa_opt("far", "200"))
	var shots := [3.0, 25.0, 60.0, 100.0, 130.0, 145.0, 160.0, 185.0, far + 6.0, far + 20.0, far + 60.0]
	var t0 := now_s()
	var line := 0.0
	key(KEY_W, true)
	if "--qa-late" in OS.get_cmdline_user_args():   # the enemy is already seen when SHIFT goes down
		await wait(4.0)
	key(KEY_SHIFT, true)
	while now_s() - t0 < far + 70.0 and s.alive:
		await get_tree().physics_frame
		var t := now_s() - t0
		var e = arena.ships.get(foe)
		if e != null and e.alive:
			e.global_position = s.global_position + (Vector3(900, 300, 0) if t < far else Vector3(9000, 3000, 0))
		if t > line:
			line = t + 5.0
			qa("crawl", {"at": roundi(t), "mps": roundi(s.velocity.length()), "cruise": s.cruise_state, "boost": s.shift_boost, "top": roundi(s.own_top), "why": str(ShipSystems._fight_why(s, arena)), "aboard": Storage.current.store(s.ship_id)})
		if not shots.is_empty() and t > shots[0]:
			await shot("crawl_%d" % shots[0])
			shots.pop_front()
	key(KEY_W, false)
	key(KEY_SHIFT, false)


## --qa-scene=endpage [--qa-lose] [--qa-teams-left]: some seconds at the helm, then a Core
## breaks (STAGED) and the match is over. What does the end say, can it be read and left?
func scene_endpage() -> void:
	get_window().size = Vector2i(1280, 720)
	var rules = arena.match_rules
	var team: int = me().team
	var lost := "--qa-lose" in OS.get_cmdline_user_args()
	await wait(20.0)
	for t in range(arena.team_count() - 1, -1, -1):
		if (t == team) == lost and rules.winner == -2:
			rules._eliminate(t, "CORE broke in %s's vault" % Clarity.TEAM_NAMES[team if not lost else 1 - team])
			await wait(0.5)
	var t0 := now_s()
	var words := {}
	for at in [0.5, 2.0, 4.0, 8.0, 15.0]:
		while now_s() - t0 < at:
			await get_tree().physics_frame
		for q in _screen_words():
			if not words.has(q):
				words[q] = at
		await shot("end_%s_%d" % ["lose" if lost else "win", roundi(at * 10)])
	qa("endpage", {"winner": rules.winner, "me": team, "words": words, "buttons": _button_texts(), "mouse": Input.mouse_mode})
	for k in [KEY_ESCAPE, KEY_M, KEY_TAB]:   # does a key take it away, and does it come back?
		await tap(k)
		await wait(0.7)
		await shot("end_key_%s" % OS.get_keycode_string(k))
		qa("endpage_key", {"key": OS.get_keycode_string(k), "buttons": _button_texts()})


## --qa-scene=syncfull, two joined games: my Outpost gets more and more holes and
## fires (STAGED, three of each every 4 s), as in a raid. Host and friend print what each
## sees of it: where the two part, the state no longer arrives.
func scene_syncfull() -> void:
	if multiplayer.is_server():
		while arena.crew.keys().filter(func(q): return q != 1 and BotBoard.person(arena.crew[q])).is_empty():
			await get_tree().physics_frame
	await wait(6.0)
	var b = _base_of(0)
	var t0 := now_s()
	var k := 0
	while now_s() - t0 < (48.0 if multiplayer.is_server() else 400.0):
		if multiplayer.is_server():
			for n in (12 if now_s() - t0 < 26.0 else 0):
				k = (k + 37) % b.types.size()
				if b.types[k] != "vault" and not "reactor" in b.types[k]:
					b.set_module_hp.rpc(k, 0.0)
					b.fires[b.cells[k]] = 1.0
		await wait(4.0)
		var big := []
		for c in b.get_children():
			if c is MultiplayerSynchronizer:
				for q in c.replication_config.get_properties():
					big.append([var_to_bytes(b.get(str(q).trim_prefix(".:"))).size(), str(q).trim_prefix(".:")])
		big.sort_custom(func(x, y): return x[0] > y[0])
		qa("syncfull", {"big": big.slice(0, 7), "sum": big.reduce(func(m, x): return m + x[0], 0), "broken": Array(b.hp).filter(func(h): return h <= 0.0).size(),"host": multiplayer.is_server(), "s": roundi(now_s()), "parts": b.types.size(), "room": (multiplayer as SceneMultiplayer).max_sync_packet_size, "fires": b.fires.size(), "holes": b.breaches.size(), "oxygen": str(b.oxygen).left(6)})


## --qa-scene=shutters: a frigate comes near the enemy Outpost, its vault is shut (battle
## stations). What does the pilot see or read of it? Pictures before, just after, later.
func scene_shutters() -> void:
	get_window().size = Vector2i(1280, 720)
	var b := _base_of(1 - int(me().team))
	var sd: Dictionary = arena.galaxy.system(b.system)
	var out: Vector3 = b.global_basis * Vector3(0.6, 0.25, 0.8).normalized()
	var at: Vector3 = b.global_position + out * 800.0 - sd.offset
	var s = await scene_ship("Vanguard", b.system, at, b.global_position - sd.offset)
	stock_ship(s)
	var v: int = b.types.find("vault")
	if not "--qa-nolock" in OS.get_cmdline_user_args():
		key(KEY_T, true)
		await wait(0.1)
		key(KEY_T, false)
	var full: Array = s.hp.duplicate()
	var t0 := now_s()
	var line := 0.0
	var was := false
	var shots := [2.0]
	key(KEY_W, true)
	while now_s() - t0 < 32.0 and s.alive:
		await get_tree().physics_frame
		for i in s.hp.size():
			if not s.part_gone(i):
				s.hp[i] = full[i]
		if s.global_position.distance_to(b.global_position) < 380.0:
			key(KEY_W, false)
		var t := now_s() - t0
		var on: bool = load("res://scripts/galaxy/battle_stations.gd").on(b, arena)
		if on and not was:
			was = true
			shots.append_array([t + 0.7, t + 4.0, t + 14.0])
			qa("shutters_shut", {"at": snappedf(t, 0.1), "m": roundi(s.global_position.distance_to(b.global_position))})
		if t > line:
			line = t + 4.0
			qa("shutters", {"at": roundi(t), "on": on, "m": roundi(s.global_position.distance_to(b.global_position)), "vault_hp": roundi(b.hp[v]) if v >= 0 else -1, "mps": snappedf(s.velocity.length(), 0.1), "top": snappedf(s.own_top, 0.1), "why": str(ShipSystems._fight_why(s, arena)), "dust": Phenomena.grit_at(sd, s.global_position - sd.offset, arena.galaxy.phenomena.clock()), "cloud": GalaxyGen.cloud_at(sd, s.global_position - sd.offset), "note": s.jump_note})
		if not shots.is_empty() and t > shots[0]:
			await shot("shut_%d" % roundi(t))
			shots.pop_front()
	key(KEY_W, false)
	qa("shutters_end", {})


## --qa-scene=staff [--qa-aboard]: five raiders at my Outpost; I am in my ship far off, or
## walk about inside the base. Do its people go on carrying energy to guns and shields?
func scene_staff() -> void:
	get_window().size = Vector2i(1280, 720)
	var team: int = me().team
	var b := _base_of(team)
	if "--qa-aboard" in OS.get_cmdline_user_args():
		var here = b.cells[b.types.find("medbay")] if b.types.has("medbay") else b.cells[0]
		arena._put_on_foot(multiplayer.get_unique_id(), b.ship_id, Interior.tile_center(here))
		arena._sync_crew.rpc(arena.crew)
	else:
		ship().global_position += Vector3(0, 6000, 0)
	await wait(1.0)
	_m_stage_raid(0.0, team)
	await wait(1.0)
	for o in arena.ships.values():   # nearer: the way in is not what I want to see
		if o.team != team and not MatchRules.is_base(o) and o.global_position.distance_to(b.global_position) < 4000.0:
			var off: Vector3 = o.global_position - b.global_position
			o.global_position = b.global_position + off.normalized() * (off.length() - 1700.0)
	var t0 := now_s()
	var shots := {}
	var line := 0.0
	var mine := 0
	while now_s() - t0 < 90.0 and b.alive:
		await get_tree().physics_frame
		for pid in arena._projectiles:
			if not shots.has(pid) and int(arena._projectiles[pid].get("owner", 0)) == b.ship_id:
				shots[pid] = true
				mine += 1
		if now_s() - t0 > line:
			line += 10.0
			var sum := {}
			for i in b.types.size():
				if Supply.kind(b.types[i]) == "energy" and not b.part_gone(i):
					var k := "gun" if Defs.MODULES[b.types[i]].has("weapon") else "shield" if "shield" in b.types[i] else "other"
					sum[k] = sum.get(k, 0.0) + b.store[i]
			for k in sum:
				sum[k] = snappedf(sum[k], 0.1)
			qa("staff", {"s": roundi(now_s() - t0), "aboard": arena._has_human(b.ship_id), "stored": sum, "base_shots": mine, "base": snappedf(b.health_fraction(), 0.01), "human_walks": me().get("walk", 0) == b.ship_id, "process_ms": snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.1), "physics_ms": snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.1), "foe_m": arena.ships.values().filter(func(o): return o.team != team and not MatchRules.is_base(o) and o.alive).map(func(o): return "%s %d %d" % [o.display_name(), roundi(o.global_position.distance_to(b.global_position)), roundi(o.velocity.length())])})
	qa("staff_end", {"shots": mine})


## --qa-scene=camwalk: through every way to look at a room: on foot in the base, at the
## helm, stood up, in a gun's outside view, dead, awake again. (With --cam-check in a
## patched tree: the main camera asked in two ways.)
func scene_camwalk() -> void:
	get_window().size = Vector2i(1280, 720)
	var b := _base_of(int(me().team))
	arena._put_on_foot(1, b.ship_id, Interior.tile_center(b.cells[b.types.find("medbay")] if b.types.has("medbay") else b.cells[0]))
	arena._sync_crew.rpc(arena.crew)
	key(KEY_W, true)
	await wait(4.0)
	key(KEY_W, false)
	qa("camwalk", {"at": "base on foot", "walk": me().get("walk", 0)})
	var s = await scene_ship("Vanguard", b.system, arena.galaxy.local_of(b.global_position) + Vector3(0, 900, 0), Vector3.ZERO)
	stock_ship(s)
	await wait(3.0)
	qa("camwalk", {"at": "helm", "seat": me().get("seat", "")})
	await tap(KEY_F)
	await wait(4.0)
	qa("camwalk", {"at": "stood up", "seat": me().get("seat", ""), "walk": me().get("walk", 0)})
	arena._put_in_seat(1, s.ship_id, s.seats().filter(func(x): return str(x).begins_with("gun"))[0])
	arena._sync_crew.rpc(arena.crew)
	await wait(2.0)
	await tap(KEY_Z)
	await wait(2.0)
	await tap(KEY_Z)
	await wait(1.0)
	await tap(KEY_F)
	await wait(2.0)
	arena.hurt_crew(1, 500.0, "test") if arena.has_method("hurt_crew") else null
	for i in s.hp.size():
		s.set_module_hp.rpc(i, 0.0)
	await wait(12.0)
	qa("camwalk", {"at": "after the ship is lost", "crew": str(me()).left(200)})



# --- Two people draw one ship (--draw-along, two linked games) ----------------------

var _duo_dir := "/tmp/duo"
var _duo_me := ""


## Both are here (files, since the two games share a disk). False = the other never came.
func _duo_meet(what: String, secs := 90.0) -> bool:
	FileAccess.open("%s/%s_%s" % [_duo_dir, _duo_me, what], FileAccess.WRITE).store_string("x")
	var w0 := wall_s()
	while not FileAccess.file_exists("%s/%s_%s" % [_duo_dir, "guest" if _duo_me == "owner" else "owner", what]):
		if wall_s() - w0 > secs:
			qa("duo", {"alone_at": what})
			return false
		await get_tree().process_frame
	return true


func _wall(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _duo_mouse(at: Vector2, button := MOUSE_BUTTON_NONE) -> void:
	Input.warp_mouse(at)
	var m := InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	Input.parse_input_event(m)
	await _wall(0.35)
	if button == MOUSE_BUTTON_NONE:
		return
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = button
		e.position = at
		e.global_position = at
		e.pressed = down
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if down and button == MOUSE_BUTTON_LEFT else 0
		Input.parse_input_event(e)
		await frames(3)


## A button by the start of its words, with the mouse.
func _duo_button(words: String) -> bool:
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and n.is_visible_in_tree() and not n.disabled and str(n.text).strip_edges().begins_with(words):
			await _duo_mouse(n.get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
			await _wall(0.6)
			return true
		stack.append_array(n.get_children())
	qa("duo", {"no_button": words, "there": _button_texts().slice(0, 60)})
	return false


func _duo_cell(b: Node, c: Array) -> Vector2:
	return b._ed.get_global_transform_with_canvas() * b._cell_rect(Vector3i(c[0], b.layer, c[1])).get_center()


## The part from its tab into the hand.
func _duo_take(b: Node, part: String) -> bool:
	if not (b._part_buttons.has(part) and b._part_buttons[part].is_visible_in_tree()):
		for k in b._categories().size():
			if part in b._cat_parts(k):
				await _duo_mouse(b._cat_tabs.get_meta("b%d" % k).get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
				await _wall(0.4)
				break
	if not b._part_buttons.has(part):
		qa("duo", {"no_part": part})
		return false
	await _duo_mouse(b._part_buttons[part].get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
	await _wall(0.3)
	return true


func _duo_put(b: Node, part: String, spots: Array) -> void:
	if not await _duo_take(b, part):
		return
	for c in spots:
		var was: int = b.cells.size()
		await _duo_mouse(_duo_cell(b, c), MOUSE_BUTTON_LEFT)
		await _wall(0.5)
		if not (b._owner.has(Vector3i(c[0], b.layer, c[1])) and b.cells[b._owner[Vector3i(c[0], b.layer, c[1])]][0] == part):
			qa("duo", {"not_placed": part, "at": c, "says": b._status.text, "parts_was": was, "parts": b.cells.size()})


func _duo_note(b: Node, what: String) -> void:
	var own: Array = b.cells.keys().filter(func(a): return not b.cells[a][4]).map(func(a): return "%s %d,%d,%d" % [b.cells[a][0], a.x, a.y, a.z])
	own.sort()
	qa("duo_ship", {"at": what, "n": own.size(), "hash": hash(str(own)), "says": b._status.text, "name": b.design_name, "row": b.draw_along._who.get_parsed_text() if b.draw_along.row != null and b.draw_along.row.visible else "", "parts": own})


func _duo_key(k: Key, ctrl := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.ctrl_pressed = ctrl
		e.pressed = down
		Input.parse_input_event(e)
		await frames(2)
	await _wall(0.6)


## --qa-scene=drawduo --draw-along [--qa-role=owner|guest], two linked games: a shuttle from
## nothing, together, with the mistakes two people make, and one print. Every step waits
## for the other person only where two friends would talk ("ready?").
func scene_drawduo() -> void:
	_duo_me = _qa_opt("duo", "owner")
	get_window().size = Vector2i(1280, 720)
	var w0 := wall_s()
	while arena.crew.size() < 2 and wall_s() - w0 < 120.0:
		await get_tree().process_frame
	await _wall(4.0)
	qa("duo", {"me": _duo_me, "crew": arena.crew.keys().map(func(q): return "%d t%d" % [q, arena.crew[q].team])})
	await _duo_meet("here", 200.0)
	var own := _duo_me == "owner"
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not own:
		await _duo_meet("drawing", 120.0)
		await _wall(3.0)
	await tap(KEY_Y)
	await _wall(1.5)
	var p := _yard_panel()
	if p == null:
		qa("duo", {"no_yard": true})
		return
	await shot("duo_%s_yard" % _duo_me)
	var w: float = p.W
	await _duo_mouse(p.get_global_transform_with_canvas() * (Rect2(w - 282, 12, 186, 28) if own else Rect2(w - 404 - (162.0 if ResourceLoader.exists("res://scripts/builder/refit_bar.gd") and ship() != null and arena.economy.docked_base(ship()) != null else 0.0), 14, 112, 24)).get_center(), MOUSE_BUTTON_LEFT)
	await _wall(2.5)
	var mb = arena.get_node_or_null("MatchBuilder")
	if mb == null or mb.builder == null:
		qa("duo", {"no_builder": true, "why": MatchBuilder.of(arena).refusal()})
		return
	var b: Node = mb.builder
	if own:
		await _duo_button("New")
		await _duo_button("Start")   # when it asks about the old drawing
		_duo_note(b, "empty")
		await _duo_meet("drawing", 120.0)
	else:
		await _duo_button("Draw")   # when it asks about my own
	await _wall(4.0)
	await _duo_meet("together")
	_duo_note(b, "together")
	if b.mirror:
		await _duo_key(KEY_M)   # one by one, so that each click is one part
	await shot("duo_%s_begin" % _duo_me)
	# "New" is a pod: hatch 0,-2, cockpit 0,-1, core 0,0, thruster 0,1. A shuttle from it, each
	# at a side of it at once, nobody waits.
	if own:
		await _duo_put(b, "laser_lite", [[0, -3]])
		await _duo_put(b, "cargo", [[-1, 0], [-1, 1]])
		await _duo_put(b, "nose", [[-1, -2], [1, -2]])
		await _duo_put(b, "medbay_s", [[-1, -1]])
	else:
		await _duo_put(b, "cargo", [[1, 0], [1, 1]])
		await _duo_put(b, "jump", [[1, -1]])
		await _duo_put(b, "thruster_s", [[-1, 2], [1, 2]])
	await shot("duo_%s_half" % _duo_me)
	await _duo_meet("halves")
	await _wall(1.5)
	_duo_note(b, "both halves")
	# Both want the same cell in the same second.
	await _duo_take(b, "cargo" if own else "medbay_s")
	await _duo_mouse(_duo_cell(b, [2, 0]))
	await _duo_meet("same cell")
	await _wall(1.0)
	await shot("duo_%s_hands" % _duo_me)
	await _duo_meet("now")
	await _duo_mouse(_duo_cell(b, [2, 0]), MOUSE_BUTTON_LEFT)
	await _wall(0.5)
	await shot("duo_%s_clash" % _duo_me)
	await _wall(1.5)
	_duo_note(b, "after the same cell")
	await _duo_meet("clash done")
	# The guest takes out the owner's medbay by mistake; the owner brings it back.
	if not own:
		await _duo_mouse(_duo_cell(b, [-1, -1]), MOUSE_BUTTON_RIGHT)
	await _duo_meet("taken")
	await _wall(1.5)
	await shot("duo_%s_taken" % _duo_me)
	_duo_note(b, "the medbay is out")
	if own:
		await _duo_key(KEY_Z, true)
	await _duo_meet("back")
	await _wall(1.5)
	_duo_note(b, "owner pressed Ctrl+Z")
	# Both take back two of their own at once and do them again.
	for k in 2:
		await _duo_key(KEY_Z, true)
	await _duo_meet("undone")
	await _wall(1.5)
	_duo_note(b, "both undid two")
	for k in 2:
		await _duo_key(KEY_Y, true)
	await _duo_meet("redone")
	await _wall(1.5)
	_duo_note(b, "both redid two")
	# The owner closes F10 for a moment, the guest builds on.
	if own:
		await _duo_key(KEY_F10)
		await _wall(1.0)
		qa("duo", {"open_after_f10": mb.is_open})
	await _duo_meet("closed")
	if not own:
		await _duo_put(b, "cargo_ext" if b._part_buttons.has("cargo_ext") else "hull", [[2, 1]])
		await shot("duo_guest_owner_away")
	await _duo_meet("built on")
	if own:
		if not mb.is_open:
			await tap(KEY_Y)
			await _wall(1.0)
			var p2 := _yard_panel()
			if p2 != null:
				await shot("duo_owner_yard2")
				await _duo_mouse(p2.get_global_transform_with_canvas() * Rect2(w - 282, 12, 186, 28).get_center(), MOUSE_BUTTON_LEFT)
			await _wall(2.0)
	await _duo_meet("again")
	await _wall(1.5)
	_duo_note(b, "the owner is back")
	# New by either: does it ask, and does Stay keep everything?
	await _duo_button("New")
	await shot("duo_%s_new" % _duo_me)
	await _duo_button("Go on building" if own else "Stay")
	await _duo_meet("new asked")
	await _wall(1.0)
	_duo_note(b, "after New and staying")
	if own:
		b._name_edit.grab_focus()
		b._name_edit.select_all()
		for c in "Zweier":
			var e := InputEventKey.new()
			e.unicode = c.unicode_at(0)
			e.keycode = c.to_upper().unicode_at(0) as Key
			e.pressed = true
			Input.parse_input_event(e)
			await frames(2)
		await _duo_key(KEY_ENTER)
	await _duo_meet("named")
	await _wall(2.0)
	_duo_note(b, "named by the owner")
	if not own:
		await _duo_button("Save copy")
		_duo_note(b, "copy saved")
		await shot("duo_guest_copy")
		await _duo_button("PRINT")
		await _wall(2.0)
		await shot("duo_guest_print")
		qa("duo", {"buttons": _button_texts().slice(0, 50)})
		await _duo_button("Print")
		await _wall(2.0)
	await _duo_meet("printed")
	await _wall(1.0)
	_duo_note(b, "ordered")
	await shot("duo_%s_ordered" % _duo_me)
	if not own:
		await _duo_button("Alone")
		_duo_note(b, "alone")
		await _duo_put(b, "hull", [[-2, 0]])
		await shot("duo_guest_alone")
	await _duo_meet("alone")
	await _wall(2.0)
	_duo_note(b, "the end")
	await shot("duo_%s_end" % _duo_me)
	qa("duo_saved", {"mine": DesignLib.names().filter(func(n): return not DesignLib.is_preset(n))})
	await _duo_meet("end")


## --qa-scene=slip [--qa-ships=Dart,Ranger]: open space, no enemy. I turn to a point far
## off, hold W, and fly straight. Where does the ship go, against where its nose points?
func scene_slip() -> void:
	get_window().size = Vector2i(1280, 720)
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = arena.galaxy.system(home).jumps.values()[0] * 0.8 + Vector3(0, 9000, 0)
	for n in _qa_opt("ships", "Dart,Wayfarer,Ranger,Vanguard").split(","):
		var s = await scene_ship(n, home, at, at + Vector3(1000, 0, 0))
		stock_ship(s)
		var far: Vector3 = s.global_position + Vector3(200000, 30000, 120000)
		key(KEY_W, true)
		var t0 := now_s()
		var line := 6.0
		while now_s() - t0 < 26.0:
			steer_to(far)
			await get_tree().physics_frame
			if now_s() - t0 > line:
				line += 6.0
				var v: Vector3 = s.global_basis.inverse() * s.velocity
				qa("slip", {"ship": n, "s": roundi(now_s() - t0), "mps": snappedf(s.velocity.length(), 0.1), "forward": snappedf(-v.z, 0.1), "side": snappedf(v.x, 0.1), "up": snappedf(v.y, 0.1), "off_nose_deg": roundi(rad_to_deg(s.velocity.angle_to(-s.global_basis.z))), "nose_off_aim_deg": snappedf(rad_to_deg((-s.global_basis.z).angle_to(far - s.global_position)), 0.01)})
		key(KEY_W, false)
		at += Vector3(0, 1500, 0)


## --qa-scene=homealone: I walk in my own Outpost, a Ranger stands at the dock, five
## raiders come. What does the screen send me to, and does it lead there?
func scene_homealone() -> void:
	get_window().size = Vector2i(1280, 720)
	var team: int = me().team
	var b := _base_of(team)
	arena._put_on_foot(1, b.ship_id, Interior.tile_center(b.cells[b.types.find("medbay")] if b.types.has("medbay") else b.cells[0]))
	arena._sync_crew.rpc(arena.crew)
	await wait(1.0)
	_m_stage_raid(0.0, team)
	await wait(1.0)
	for o in arena.ships.values():
		if o.team != team and not MatchRules.is_base(o) and o.global_position.distance_to(b.global_position) < 4000.0:
			var off: Vector3 = o.global_position - b.global_position
			o.global_position = b.global_position + off.normalized() * (off.length() - 1950.0)
	var t0 := now_s()
	var was := []
	var pics := 0
	while now_s() - t0 < 60.0 and b.alive:
		await wait(1.0)
		if pics < 6 and now_s() - t0 > [2.0, 10.0, 18.0, 28.0, 40.0, 55.0][pics]:
			pics += 1
			await shot("home_%d" % roundi(now_s() - t0))
		var w: Array = _screen_words()
		if w != was:
			was = w
			qa("homealone", {"s": roundi(now_s() - t0), "words": w})


## --qa-scene=whylost [--qa-what=reactor|cockpit]: my Ranger loses its reactor (or its
## cockpit) first. What do the words after it name?
func scene_whylost() -> void:
	get_window().size = Vector2i(1280, 720)
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = arena.galaxy.system(home).jumps.values()[0] * 0.8
	for what in ["reactor", "cockpit"]:
		var s = await scene_ship("Ranger", home, at, Vector3.ZERO)
		stock_ship(s)
		await wait(3.0)
		var full: Array = Array(s.hp)
		var foe: int = arena.spawn_design(1 - int(me().team), "Ranger", s.global_position + s.global_basis.x * 300.0, atan2(s.global_basis.x.x, s.global_basis.x.z), 0, DesignLib.get_design("Ranger"), home)
		var o: Node = arena.ships[foe]
		stock_ship(o)
		_raid = {"haul": [], "ships": [], "fetch": []}
		_raid_people(o, true, 9, 1.0)
		arena.match_rules._bot_state[foe] = {"goal": "raid", "dest": s.global_position, "base": s.ship_id, "sys": home, "at": 1e9}
		var g0 := now_s()   # its real shots hit me before the part goes: the harm on record is theirs
		while now_s() - g0 < 40.0 and not " from " in str(s.get_meta("last_harm", "")):
			arena.match_rules._raid_aim(o, arena.match_rules._bot_state[foe])
			for i in s.hp.size():
				if not s.part_gone(i):
					s.hp[i] = full[i]
			await get_tree().physics_frame
		var hit: Array = range(s.types.size()).filter(func(i): return ("core" in s.types[i] or "reactor" in s.types[i]) if what == "reactor" else s.types[i] in ["helm", "bridge"])
		qa("whylost", {"take": what, "harm": str(s.get_meta("last_harm", "")), "parts": hit.map(func(i): return s.types[i])})
		for i in hit:
			s.damage_module(i, 9999.0, 0.0, arena)
		var t0 := now_s()
		var was := []
		while now_s() - t0 < 14.0:
			await wait(0.5)
			var w: Array = _screen_words()
			if w != was:
				was = w
				qa("whylost", {"take": what, "s": snappedf(now_s() - t0, 0.1), "words": w})
			if roundi((now_s() - t0) * 2.0) in [6, 16]:
				await shot("lost_%s" % what)
		if arena.ships.has(foe):
			arena.ships[foe].queue_free()
			arena.ships.erase(foe)
		while float(me().get("dead", 0.0)) > 0.0 and now_s() - t0 < 60.0:
			await wait(1.0)
		at *= 0.98


## --qa-scene=minerjump [--qa-foe=Dart] [--qa-gap=4500] [--qa-wait=0]: alone in a
## Gleaner I cut a rock (real keys). An enemy comes from far off. As soon as CLOSING
## stands (plus --qa-wait s) I let go of the laser and hold SPACE. Do I get away?
func scene_minerjump() -> void:
	get_window().size = Vector2i(1280, 720)
	await frames(3)
	var gx = arena.galaxy
	var home: int = _base_of(int(me().team)).system
	var nx: int = gx.route(home, 1 if home != 1 else 0)[0]
	var s = await scene_ship(_qa_opt("ship", "Gleaner"), nx, gx.system(nx).jumps.values()[0] * 0.97, Vector3.ZERO)
	stock_ship(s)
	await wait(1.0)
	_m_kind = "ferrite"
	_m_mine(400.0)   # goes on by itself
	var w0 := now_s()
	while _m_what != "cutting" and now_s() - w0 < 400.0:
		await wait(0.5)
	await wait(8.0)
	var full := 0.0
	for h in s.hp:
		full += h
	var from: Vector3 = s.global_position
	var out: Vector3 = (from - gx.to_world(nx, Vector3.ZERO)).normalized().rotated(Vector3.UP, 0.8)
	var n := _qa_opt("foe", "Dart")
	var gap := float(_qa_opt("gap", "4500"))
	var foe: Node = arena.ships[arena.spawn_design(1 - int(me().team), n, from + out * gap, atan2(out.x, out.z), 2, DesignLib.get_design(n), nx)]
	stock_ship(foe)
	_foe_people(foe, s)
	qa("minerjump", {"doing": _m_what, "me": s.display_name(), "foe": foe.display_name(), "gap": roundi(gap), "jump_words": str(ctl().get("_ejump_why"))})
	arena.economy.jumps_left[s.ship_id] = 2   # it left the dock with a full tank
	var far := [true]
	var fly := func() -> void:   # it cruises in as a raider does, until cruise is refused near a ship it sees
		if not is_instance_valid(foe) or not foe.alive or not is_instance_valid(s) or not s.alive or gx.ship_system(s) != nx:
			return
		arena.match_rules._bot_state[foe.ship_id] = {"goal": "raid", "dest": s.global_position, "base": s.ship_id, "sys": nx, "at": 1e9}
		foe.target_id = s.ship_id
		if far[0]:
			var to: Vector3 = s.global_position - foe.global_position
			foe.global_basis = Basis.looking_at(to.normalized(), Vector3.UP)
			foe.velocity = to.normalized() * 900.0
			if to.length() < Galaxy.CRUISE_BLOCK_RANGE:
				far[0] = false
				foe.cruise_state = 3
	get_tree().physics_frame.connect(fly)
	var t0 := now_s()
	var seen := -1.0
	var row := -1.0
	var held := -1.0
	var hit := -1.0
	var near := gap
	var say := 0.0
	while now_s() - t0 < 120.0 and s.alive and ship() == s and gx.ship_system(s) == nx:
		await get_tree().process_frame
		if gx.ship_system(s) != nx:
			break
		var t := now_s() - t0
		var d: float = foe.global_position.distance_to(s.global_position) if is_instance_valid(foe) else -1.0
		near = minf(near, d)
		var words := " | ".join(_screen_words())
		if seen < 0.0 and " CLOSING · " in words:
			seen = t
			qa("minerjump_says", {"what": "CLOSING", "s": snappedf(t, 0.1), "gap": roundi(d)})
			await shot("mj_closing")
		if row < 0.0 and "emergency jump" in str(ctl()._pilot_hud.space_words):
			row = t
			qa("minerjump_says", {"what": "HOLD SPACE", "s": snappedf(t, 0.1), "gap": roundi(d)})
			await shot("mj_row")
		if held < 0.0 and (row if _qa_opt("by", "") == "row" else seen) >= 0.0 and t >= (row if _qa_opt("by", "") == "row" else seen) + float(_qa_opt("wait", "0")):
			held = t
			_m_drop = true
			for k in [KEY_W, KEY_S, KEY_A, KEY_D, KEY_SHIFT]:
				key(k, false)
			key(KEY_SPACE, true)
		var hp := 0.0
		for h in s.hp:
			hp += h
		if hit < 0.0 and hp < full - 1.0:
			hit = t
			qa("minerjump_says", {"what": "first hit", "s": snappedf(t, 0.1), "gap": roundi(d)})
		if t > say:
			say = t + 1.0
			qa("minerjump_t", {"s": snappedf(t, 0.1), "gap": roundi(d), "foe_v": roundi(foe.velocity.length()) if is_instance_valid(foe) else 0, "charge": s.jump_charge, "hull": snappedf(s.health_fraction(), 0.01), "space": str(ctl()._pilot_hud.space_words) if ctl()._pilot_hud != null else ""})
	key(KEY_SPACE, false)
	await wait(0.5)
	qa("minerjump_end", {"away": s.alive and gx.ship_system(s) != nx, "s": snappedf(now_s() - t0, 0.1), "closing_s": seen, "row_s": row, "held_s": held, "hit_s": hit, "nearest": roundi(near), "hull": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) else 0.0})
	await shot("mj_end")


## --qa-scene=finds [--qa-only=cache] [--qa-list]: to each rare find of this map, looks
## from three distances, then W held straight at it: does it take my Dart apart?
func scene_finds() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var all := []   # where the map itself puts them (a cache has its rack only there)
	for sy in gx.data.systems:
		for f in sy.get("finds", []):
			all.append([str(f.kind), int(sy.id), f])
	qa("finds_here", {"all": all.map(func(q): return "%s in %s" % [q[0], gx.system(q[1]).name])})
	if "--qa-list" in OS.get_cmdline_user_args():
		return
	var n := 0
	for q in all:
		if _qa_opt("only", q[0]) != q[0]:
			continue
		n += 1
		var home: int = q[1]
		var at: Vector3 = q[2].pos
		arena.economy.finds.open(q[2], gx.system(home), int(me().team))
		await wait(1.0)
		var side := Vector3(cos(n * 2.1), 0.12, sin(n * 2.1)).normalized()
		var s = await scene_ship("Dart", home, at + side * 900.0, at)
		stock_ship(s)
		await wait(2.0)
		var goal: Vector3 = gx.to_world(home, at)
		for gap in [400.0, 200.0, 90.0]:
			s.global_position = goal + side * gap
			s.velocity = Vector3.ZERO
			var w1 := now_s()
			while now_s() - w1 < 5.0:
				steer_to(goal - Vector3(0, gap * 0.12, 0))   # a little under it: over my own hull I see it
				await get_tree().physics_frame
			await shot("find%d_%d" % [n, gap])
		s.global_position = gx.to_world(home, at + side * 400.0)
		s.velocity = Vector3.ZERO
		var w2 := now_s()
		while now_s() - w2 < 5.0:
			steer_to(goal)
			await get_tree().physics_frame
		var hp0: Array = Array(s.hp)
		key(KEY_W, true)
		var t0 := now_s()
		var least := INF
		var fast := 0.0
		var blows := []
		while now_s() - t0 < 40.0 and s.alive:
			if s.global_position.distance_to(goal) > 40.0:
				steer_to(goal)
			await get_tree().physics_frame
			var d: float = s.global_position.distance_to(gx.to_world(home, at))
			if d > least + 60.0:
				break
			least = minf(least, d)
			fast = maxf(fast, s.velocity.length())
			var harm := str(s.get_meta("last_harm", ""))
			if harm != "" and not harm in blows:
				blows.append(harm)
		key(KEY_W, false)
		var lost := []
		for i in s.hp.size():
			if s.hp[i] < hp0[i] - 0.5:
				lost.append("%s %d of %d" % [s.types[i], roundi(maxf(s.hp[i], 0.0)), roundi(hp0[i])])
		qa("find_ram", {"what": q[0], "top": roundi(fast), "blows": blows, "n": n, "nearest": roundi(least), "hull": snappedf(s.health_fraction(), 0.01) if s.alive else 0.0, "lost": lost, "harm": str(s.get_meta("last_harm", ""))})
		await shot("find%d_after" % n)


## --qa-scene=hullmake: can the broken hull of a find be made of every ship it is dealt?
func scene_hullmake() -> void:
	var B = load("res://assets/scripts/broken_hull.gd")
	for row in [["Ranger", "Lancer", "Pathfinder"], ["Vanguard", "Ravager", "Redoubt"]]:
		for d in row:
			var bad := 0
			for k in 12:
				var n = B.make(d, k + 1)
				if n == null:
					bad += 1
				else:
					n.free()
			qa("hullmake", {"ship": d, "of": 12, "nothing": bad})


## --qa-scene=pointw [--qa-ships=Dart,Ranger]: once round a rock with W, a step aside
## with E (from rest and with W held), and a ram dodged with SHIFT and E. All by keys.
func scene_pointw() -> void:
	get_window().size = Vector2i(1280, 720)
	var home: int = _base_of(int(me().team)).system
	var sy: Dictionary = arena.galaxy.system(home)
	var pick := -1
	var clear := 0.0
	for i in arena.rocks.size():
		var r: float = arena.rocks[i][1]
		if int(arena.economy.rock_info[i].get("system", -1)) != home or r < 9.0 or r > 90.0:
			continue
		var room := INF
		for k in arena.rocks.size():
			if k != i:
				room = minf(room, arena.rocks[i][0].distance_to(arena.rocks[k][0]) - r - arena.rocks[k][1])
		if room > clear:
			clear = room
			pick = i
	qa("pointw_rock", {"r": roundi(arena.rocks[pick][1]), "room": roundi(clear)})
	var legs := _qa_opt("legs", "round,step,ram")
	for n in _qa_opt("ships", "Dart,Ranger,Wayfarer").split(","):
		var c: Vector3 = arena.rocks[pick][0]
		var big: float = arena.rocks[pick][1]
		var s = await scene_ship(n, home, c - sy.offset + Vector3(big + 300.0, 0, 0), c - sy.offset)
		stock_ship(s)
		var lane: float = big + s.radius + 35.0
		var t0 := now_s()
		var near := INF
		var wide := 0.0
		var gone := 0.0
		var last := 0.0
		var worst := 0.0
		key(KEY_W, true)
		while now_s() - t0 < 180.0 and gone < TAU + 0.5 and s.alive and "round" in legs:
			var o: Vector3 = s.global_position - c
			var ang := atan2(o.z, o.x)
			if o.length() < lane * 1.6:
				gone += absf(wrapf(ang - last, -PI, PI))
				wide = maxf(wide, o.length() - big - s.radius)
				worst = maxf(worst, rad_to_deg(s.velocity.angle_to(-s.global_basis.z)) if s.velocity.length() > 3.0 else 0.0)
			last = ang
			near = minf(near, o.length() - big - s.radius)
			steer_to(c + Vector3(cos(ang + 0.7), 0, sin(ang + 0.7)) * lane)
			key(KEY_W, nose_error_to(c + Vector3(cos(ang + 0.7), 0, sin(ang + 0.7)) * lane) < 60.0)
			await get_tree().physics_frame
		key(KEY_W, false)
		qa("pointw_round", {"ship": n, "s": roundi(now_s() - t0), "round": snappedf(gone / TAU, 0.01), "lane": roundi(lane - big - s.radius), "nearest": roundi(near), "widest": roundi(wide), "way_off_nose": roundi(worst), "hull": snappedf(s.health_fraction(), 0.01), "harm": str(s.get_meta("last_harm", ""))})
		var at: Vector3 = sy.jumps.values()[0] * 0.8 + Vector3(0, 9000, 0)
		for with_w in ([false, true] if "step" in legs else []):
			s = await scene_ship(n, home, at, at + Vector3(0, 0, -1000))
			stock_ship(s)
			await wait(1.0)
			if with_w:
				key(KEY_W, true)
				await wait(12.0)
			var w0 := now_s()
			while now_s() - w0 < 2.0:   # a real hand on the mouse: the nose never stands quite on the aim
				steer_to(s.global_position + Vector3(120, 60, -1000))
				await get_tree().physics_frame
			var from: Vector3 = s.global_position
			var b0: Basis = s.global_basis
			key(KEY_E, true)
			await wait(4.0)
			key(KEY_E, false)
			var v1: Vector3 = b0.inverse() * s.velocity
			var d1: Vector3 = b0.inverse() * (s.global_position - from)
			await wait(4.0)
			var v2: Vector3 = b0.inverse() * s.velocity
			key(KEY_W, false)
			qa("pointw_step", {"ship": n, "W": with_w, "after_4s": {"side_m": roundi(maxf(absf(d1.x), absf(d1.y))), "ahead_m": roundi(-d1.z), "v": str(v1.snappedf(0.1))}, "4s_later": str(v2.snappedf(0.1))})
			at += Vector3(0, 2500, 0)
		var hits := []
		for k in (6 if "ram" in legs else 0):
			s = await scene_ship(n, home, at, at + Vector3(0, 0, -1000))
			stock_ship(s)
			var foe: Node = arena.ships[arena.spawn_design(1 - int(me().team), "Ranger", s.global_position + Vector3(20.0 * (k - 2.5), 0, -260.0), PI, 0, DesignLib.get_design("Ranger"), home)]
			key(KEY_W, true)
			await wait(3.0)
			foe.global_position = s.global_position + Vector3(12.0 * (k - 2.5), 0, -240.0)
			var way: Vector3 = (s.global_position - foe.global_position).normalized()
			var t1 := now_s()
			var gap := INF
			var keyed := false
			while now_s() - t1 < 14.0 and s.alive and is_instance_valid(foe):
				if not keyed and now_s() - t1 > 1.0:
					keyed = true
					key(KEY_SHIFT, true)
					key(KEY_W, true)
				if keyed:   # there is no key for a step to the side: I turn away across its way and boost
					steer_to(s.global_position + Vector3(1000.0 * (1.0 if k % 2 == 0 else -1.0), 0, 0))
				var to: Vector3 = (s.global_position + s.velocity * 0.8 - foe.global_position).normalized()
				if way.dot(s.global_position - foe.global_position) > 0.0:   # it steers as a heavy ship can: 8 degrees a second
					way = way.slerp(to, clampf(deg_to_rad(8.0) * get_physics_process_delta_time() / maxf(way.angle_to(to), 0.001), 0.0, 1.0)).normalized()
				foe.velocity = way * 24.0
				foe.global_basis = Basis.looking_at(way, Vector3.UP)
				await get_tree().physics_frame
				if is_instance_valid(foe):
					gap = minf(gap, s.global_position.distance_to(foe.global_position) - s.radius - foe.radius)
			for q in [KEY_SHIFT, KEY_E, KEY_W]:
				key(q, false)
			hits.append("hit" if "ram" in str(s.get_meta("last_harm", "")) else "past, %d m" % roundi(gap))
			if is_instance_valid(foe):
				foe.queue_free()
				arena.ships.erase(foe.ship_id)
			at += Vector3(0, 2500, 0)
		qa("pointw_ram", {"ship": n, "rams": hits})


## --qa-scene=lastwarn: a Vanguard with three aboard under real fire. I am the
## gunner nearest to the reactor. Its share runs down, a friend mends it, one of us
## leaves, and last I am on foot with a fire in the reactor's room. Every change of
## the plate goes to the log with the share it stood at. The friends are entries, the
## share is mine to set, the enemies and all on the screen are the game's own.
func scene_lastwarn() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var mr = arena.match_rules
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = gx.system(home).jumps.values()[0] * 0.9
	var s = await scene_ship(_qa_opt("ship", "Vanguard"), home, at, at * 0.5)
	stock_ship(s)
	var side: Vector3 = s.global_basis.x
	var f0: Vector3 = -s.global_basis.z
	_raid = {"haul": [], "ships": [], "fetch": []}
	var foes := []
	for q in [["Vanguard", f0 * 330.0], ["Ranger", side * 300.0]]:
		var way: Vector3 = -q[1].normalized()
		var id: int = arena.spawn_design(1 - int(me().team), q[0], s.global_position + q[1], atan2(-way.x, -way.z), 0, DesignLib.get_design(q[0]), home)
		var o: Node = arena.ships[id]
		stock_ship(o)
		_raid_people(o, true, 9, 1.0)
		mr._bot_state[id] = {"goal": "raid", "dest": s.global_position, "base": s.ship_id, "sys": home, "at": 1e9}
		foes.append(o)
	get_tree().physics_frame.connect(_raid_haul)
	var kind := "heart"
	var part: int = NearEnd.last_of(s, kind)
	if part < 0:
		kind = "brain"
		part = NearEnd.last_of(s, kind)
	var st := {"f": 1.0}
	get_tree().physics_frame.connect(func() -> void:
		if not is_instance_valid(s) or not s.alive:
			return
		for q in arena.crew:   # nobody of us dies of it
			if arena.crew[q].team == s.team:
				arena.crew[q]["hp"] = Defs.CREW_HP
		for i in s.hp.size():
			if not s.part_gone(i):
				s.hp[i] = s.max_hp[i] * (st.f if i == part else 1.0)
		for o in foes:
			if is_instance_valid(o) and o.alive:
				for i in o.hp.size():
					o.hp[i] = o.max_hp[i] if not o.part_gone(i) else o.hp[i]
				if mr._bot_state.has(o.ship_id):
					mr._raid_aim(o, mr._bot_state[o.ship_id]))
	var seats: Array = ["control"]
	for x in s.seats():
		if str(x).begins_with("gun"):
			seats.append(x)
	seats.sort_custom(func(a, b): return Interior.tile_center(Interior.seat_tile(s, a)).distance_to(Interior.tile_center(s.cells[part])) < Interior.tile_center(Interior.seat_tile(s, b)).distance_to(Interior.tile_center(s.cells[part])))
	var stand := Vector3i.ZERO
	for t: Vector3i in Interior.tiles(s):
		if Interior.walkable(s, t) and Interior.in_reach(s, Interior.tile_center(t), part):
			stand = t
	var put := func(p: int, nm: String, seat: String) -> void:
		Net.players[p] = nm
		arena.crew[p] = {"team": int(s.team), "ship": s.ship_id if seat != "" else 0, "seat": seat, "walk": 0 if seat != "" else s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		if seat == "":
			arena.avatar_pos[p] = [s.ship_id, Interior.tile_center(stand), 0.0]
		else:
			arena.avatar_pos.erase(p)
	var said := [""]
	var look := func(tag: String) -> void:
		var pl = ctl().plates
		var ov = ctl()._crew_overlay
		var now := "%s | stands: %s%s | arrow: %s" % [str(pl.now.get("text", "")).replace("\n", " / "), pl.standing.replace("\n", " / "), " RED" if pl.standing_red else "", ov.job_said if ctl()._my().get("seat", "") == "" else ""]
		var key := RegEx.create_from_string("[0-9]+ %").sub(now, "x", true)
		if key != said[0]:
			said[0] = key
			qa("plate", {"in": tag, "f": snappedf(st.f, 0.01), "board": ctl()._notice_board_was, "says": now, "shown": ctl()._notice.modulate.a > 0.5, "foot": ctl()._my().get("seat", "") == ""})
	var run := func(tag: String, from: float, to: float, secs: float, shots: Array) -> void:
		print("[qa] == ", tag)
		var t0 := now_s()
		shots = shots.duplicate()
		while now_s() - t0 < secs:
			st.f = lerpf(from, to, clampf((now_s() - t0) / secs, 0.0, 1.0))
			await RenderingServer.frame_post_draw
			look.call(tag)
			if not shots.is_empty() and now_s() - t0 > shots[0]:
				await shot("%s_%02d" % [tag, roundi(st.f * 100)])
				shots.pop_front()
	var mine: String = seats[0]
	arena._put_in_seat(multiplayer.get_unique_id(), s.ship_id, mine)
	put.call(950, "Ben", "helm")
	put.call(951, "Cem", seats[-1])
	arena._sync_crew.rpc(arena.crew)
	qa("lastwarn", {"part": s.types[part], "kind": kind, "me": mine, "cem": seats[-1], "people": (load("res://scripts/clarity/near_end.gd") as GDScript).call("people", arena, s).size()})
	await run.call("whole", 1.0, 1.0, 4.0, [])
	var legs := _qa_opt("legs", "three,two,foot")
	var p := []
	if "three" in legs:
		await run.call("three", 0.85, 0.55, 15.0, [6.0, 13.0])
		st.f = 0.5
		put.call(951, "Cem", "")
		await run.call("cem_mends", 0.5, 0.75, 12.0, [2.0, 7.0])
		await run.call("healed", 1.0, 1.0, 5.0, [])
		put.call(951, "Cem", seats[-1])
		await run.call("three_red", 0.35, 0.2, 8.0, [6.0])
		put.call(951, "Cem", "")
		await run.call("cem_mends_red", 0.2, 0.45, 12.0, [3.0, 9.0])
		await run.call("healed", 1.0, 1.0, 5.0, [])
	if "two" in legs:
		arena.crew.erase(951)
		arena.avatar_pos.erase(951)
		await run.call("two", 0.85, 0.5, 15.0, [6.0, 13.0])
		await run.call("healed", 1.0, 1.0, 5.0, [])
	if "foot" in legs:
		put.call(951, "Cem", seats[-1])
		# On foot: the fire in the reactor's room goes first.
		st.f = 0.7
		await run.call("up", 0.7, 0.7, 3.0, [])
		await tap(Keybinds.key("man"))
		await run.call("foot_no_fire", 0.7, 0.7, 4.0, [2.0])
		var burn := Vector3i(s.cells[part])
		for t: Vector3i in s.cells_of(part):
			if Interior.walkable(s, t):
				burn = t
		var fire := func() -> void: s.fires = {burn: 1.0}
		get_tree().physics_frame.connect(fire)
		await run.call("foot_fire", 0.7, 0.65, 6.0, [3.0])
		p = path_to(s, my_tile(), stand)
		await walk_to(p[maxi(0, p.size() - 3)] if p.size() > 0 else stand, 20.0, "fire")
		await run.call("foot_fire_near", 0.65, 0.65, 4.0, [2.0])
		get_tree().physics_frame.disconnect(fire)
		s.fires = {}
		await run.call("foot_fire_out", 0.65, 0.65, 5.0, [3.0])
	qa("lastwarn_end", {"alive": s.alive, "path": p.size()})


# --- One ship changed at the dock, two people aboard (refit-button, two linked games) ---

var _refit_worst := [0.0, 0.0]   # the longest picture so far, and when


func _refit_ship() -> Node:
	var c: Dictionary = me()
	var id := int(c.get("ship", 0))
	return arena.ships.get(id if id != 0 else int(c.get("walk", 0)))


func _refit_note(what: String) -> void:
	var s := _refit_ship()
	var out := {"at": what, "seat": me().get("seat", ""), "walk": me().get("walk", 0), "worst_ms": roundi(_refit_worst[0] * 1000.0)}
	if s != null:
		var t := {}
		for i in s.types.size():
			var k: String = s.types[i] + (" (planned)" if s.ghost[i] else "")
			t[k] = int(t.get(k, 0)) + 1
		out["class"] = s.design.get("class", "")
		out["parts"] = s.types.size()
		out["planned"] = Array(s.ghost).filter(func(g): return bool(g)).size()
		out["rooms"] = t
		out["speed"] = snappedf(s.velocity.length(), 0.1)
	var ec = arena.economy
	var y: Node = ec.yard_of(int(me().team))
	out["store"] = ec.team_refined(int(me().team))
	out["queue"] = ec.view.snap.get("jobs", []).map(func(j): return j.slice(0, 14)).map(func(j): return str(j).left(160))
	out["notice"] = str(ctl()._notice.text).replace("\n", " / ") if ctl()._notice.modulate.a > 0.1 else ""
	_refit_worst = [0.0, 0.0]
	qa("refit", out)


## CHANGE MY SHIP by the mouse: [builder] or [] with the reason in the log.
func _refit_open() -> Node:
	await tap(KEY_Y)
	await _wall(1.5)
	var p := _yard_panel()
	if p == null:
		qa("refit", {"no_yard": ctl()._notice.text})
		return null
	await shot("refit_%s_yard" % _duo_me)
	var w: float = p.W
	await _duo_mouse(p.get_global_transform_with_canvas() * Rect2(w - 282 - p.MINE_W, 10, p.MINE_W - 8, 28).get_center(), MOUSE_BUTTON_LEFT)
	await _wall(2.5)
	var mb = arena.get_node_or_null("MatchBuilder")
	if mb == null or mb.builder == null or not mb.is_open:
		qa("refit", {"no_builder": MatchBuilder.of(arena).refusal()})
		return null
	return mb.builder


## A room out with the right button, another of the same size in its place.
func _refit_swap(b: Node, from: String, to: String) -> bool:
	for c: Vector3i in b.cells.keys():
		if b.cells[c][0] == from:
			b.layer = c.y
			b._rebuild()
			await _wall(0.5)
			await _duo_mouse(_duo_cell(b, [c.x, c.z]), MOUSE_BUTTON_RIGHT)
			await _wall(0.5)
			if to != "":
				await _duo_put(b, to, [[c.x, c.z]])
			return true
	qa("refit", {"no_room": from})
	return false


## --qa-scene=refitduo, --qa-duo=owner (hosts, at the helm) and guest. Builder's five
## points. The ship, the store and where the guest stands are set by the scene; yard,
## builder, buttons and the flight away and back are the mouse and the keys.
func scene_refitduo() -> void:
	_duo_me = _qa_opt("duo", "owner")
	var own := _duo_me == "owner"
	get_window().size = Vector2i(1280, 720)
	var w0 := wall_s()
	while arena.crew.size() < 2 and wall_s() - w0 < 120.0:
		await get_tree().process_frame
	get_tree().process_frame.connect(func() -> void:
		var d: float = get_process_delta_time()
		if d > _refit_worst[0]:
			_refit_worst = [d, now_s()])
	ctl().said.connect(func(t): qa("said", {"to": _duo_me, "text": str(t).replace("\n", " / ")}))
	await _wall(4.0)
	await _duo_meet("here", 200.0)
	var ec = arena.economy
	var pal: int = 0
	var y: Node = ec.yard_of(int(me().team))
	var stock := func(f: float, v: float) -> void: ec.set_materials(y, {"ferrite": f, "volatiles": v})
	if own:
		for q in arena.crew:
			if q != multiplayer.get_unique_id():
				pal = q
		var id: int = arena.spawn_design(int(me().team), "Ranger", y.global_position + Vector3(0, y.radius + 40.0, 0), 0.0, 0, {}, ec.sys_of(y))
		stock.call(900.0, 300.0)
		await _wall(1.0)
		var s: Node = arena.ships[id]
		arena._put_on_foot(pal, id, Interior.tile_center(Interior.nearest_walkable(s, s.cells[s.types.find("medbay_s")])))
		arena._put_in_seat(multiplayer.get_unique_id(), id, "helm")
		arena._sync_crew.rpc(arena.crew)
	await _duo_meet("aboard")
	await _wall(3.0)
	_refit_note("aboard")
	await shot("refit_%s_aboard" % _duo_me)
	# 1. The guest stands in the medbay while it becomes a scanner.
	var b: Node = null
	var legs := _qa_opt("legs", "one,wait,grow")
	if "one" in legs:
		if own:
			b = await _refit_open()
			if b == null:
				return
			await shot("refit_owner_same")
			await _refit_swap(b, "medbay_s", "scanner")
			await _wall(1.0)
			qa("refit", {"button": b.refit_bar.btn.text.strip_edges(), "price": b.refit_bar.price.get_parsed_text(), "words": b.refit_bar.words.text})
			await shot("refit_owner_change")
		await _duo_meet("press1", 200.0)
		_refit_worst = [0.0, 0.0]
		if own:
			await _duo_button("FIT IT TO MY SHIP")
		for k in 12:
			await _wall(1.0)
			if k in [1, 3, 5, 8]:
				await shot("refit_%s_one_%d" % [_duo_me, k])
		_refit_note("one changed")
	elif own and "wait" in legs:
		b = await _refit_open()
	await _duo_meet("one")
	# 2. What the store cannot pay: scanner back to a medbay.
	if "wait" in legs:
		if own:
			stock.call(5.0, 5.0)
			await _wall(1.0)
			await _refit_swap(b, "cargo", "scanner")
			await _wall(1.0)
			qa("refit", {"button": b.refit_bar.btn.text.strip_edges(), "price": b.refit_bar.price.get_parsed_text(), "words": b.refit_bar.words.text})
			await shot("refit_owner_short")
			await _duo_button("FIT IT TO MY SHIP")
			await _wall(4.0)
			qa("refit", {"button": b.refit_bar.btn.text.strip_edges(), "words": b.refit_bar.words.text})
			_refit_note("two waits")
			await shot("refit_owner_waits")
			stock.call(20.0, 5.0)   # a little comes in: is it set aside?
			await _wall(4.0)
			qa("refit", {"button": b.refit_bar.btn.text.strip_edges(), "words": b.refit_bar.words.text})
			_refit_note("two waits, a little came")
			await _duo_button("CALL IT OFF")
			await _wall(2.5)
			_refit_note("two called off")
			await shot("refit_owner_off")
			# 3. Order again, fly away, come back.
			await _duo_button("FIT IT TO MY SHIP")
			await _wall(3.0)
			_refit_note("three waits")
		await _duo_meet("two", 200.0)
		await shot("refit_%s_two" % _duo_me)
		if own:
			await _duo_key(KEY_F10)
			await _wall(1.0)
			await _refit_away(y)
			_refit_note("three away")
			await shot("refit_owner_away")
			stock.call(400.0, 200.0)
			await _wall(5.0)
			_refit_note("three away, the store is full")
			await _refit_back(y)
			await _wall(12.0)
			_refit_note("three back")
			await shot("refit_owner_back")
	await _duo_meet("three", 300.0)
	_refit_note("after three")
	# 4 and 5. A bigger change with the guest at the gun; away in the middle of it.
	if own:
		stock.call(6000.0, 3000.0)
		var s: Node = _refit_ship()
		arena._put_in_seat(pal, s.ship_id, s.seats().filter(func(x): return str(x).begins_with("gun"))[0])
		arena._sync_crew.rpc(arena.crew)
		await _wall(2.0)
	await _duo_meet("gun")
	await shot("refit_%s_gun" % _duo_me)
	if own:
		b = await _refit_open()
		if b == null:
			return
		var top := -99
		var wide := 0
		for c: Vector3i in b._owner:
			if c.y == 0:
				top = maxi(top, c.z)
				wide = maxi(wide, c.x)
		b.layer = 0
		b._rebuild()
		await _wall(0.5)
		var spots := []
		for z in range(top, top - 9, -1):
			for x in [wide + 1, -wide - 1]:
				if b._owner.has(Vector3i(x - signi(x), 0, z)) and not b._owner.has(Vector3i(x, 0, z)):
					spots.append([x, z])
		await _duo_put(b, _qa_opt("grow", "cargo"), spots.slice(0, 16))
		await _wall(1.0)
		qa("refit", {"button": b.refit_bar.btn.text.strip_edges(), "price": b.refit_bar.price.get_parsed_text(), "words": b.refit_bar.words.text})
		await shot("refit_owner_bigger")
	await _duo_meet("press4", 200.0)
	if own:
		await _duo_button("FIT IT TO MY SHIP")
		await _duo_button("Fit anyway")
		w0 = wall_s()
		var s4: Node = _refit_ship()
		while wall_s() - w0 < 60.0 and Array(_refit_ship().ghost).filter(func(g): return bool(g)).size() == 0:
			await get_tree().process_frame
		_refit_note("four at work")
		await _duo_key(KEY_F10)
		await _refit_away(y)
		_refit_note("four away in the middle")
		await _refit_back(y)
		await _wall(3.0)
		_refit_note("four back")
		w0 = wall_s()
		while wall_s() - w0 < 90.0 and Array(_refit_ship().ghost).filter(func(g): return bool(g)).size() > 0:
			await get_tree().process_frame
		await _wall(3.0)
	_refit_note("four ready")
	await _duo_meet("four", 300.0)
	_refit_note("the end")
	await shot("refit_%s_end" % _duo_me)
	await _duo_meet("end")


## Away from the dock with W until the yard has no hold on it, and back with S and W by
## what docked_base says.
func _refit_away(y: Node) -> void:
	var s := _refit_ship()
	var t := now_s()
	key(KEY_W, true)
	while arena.economy.docked_base(_refit_ship()) != null and now_s() - t < 40.0:
		await get_tree().process_frame
	await wait(3.0)
	key(KEY_W, false)
	s = _refit_ship()
	qa("refit", {"away_after_s": roundi(now_s() - t), "m": roundi(s.global_position.distance_to(y.global_position))})


func _refit_back(y: Node) -> void:
	var t := now_s()
	key(KEY_S, true)
	while arena.economy.docked_base(_refit_ship()) == null and now_s() - t < 60.0:
		await get_tree().process_frame
	if arena.economy.docked_base(_refit_ship()) != null and _refit_ship().velocity.length() > 2.0:
		key(KEY_S, false)
		key(KEY_W, true)
		while _refit_ship().velocity.length() > 2.0 and now_s() - t < 90.0:
			await get_tree().process_frame
			if _refit_ship().velocity.dot(-_refit_ship().global_basis.z) > 0.0:
				break
		key(KEY_W, false)
	key(KEY_S, false)
	await wait(2.0)
	qa("refit", {"back_after_s": roundi(now_s() - t), "docked": arena.economy.docked_base(_refit_ship()) != null, "speed": snappedf(_refit_ship().velocity.length(), 0.1)})


## --qa-scene=storejam: a miner with a full hold of ore docks at an Outpost whose store
## is nearly full, three holds one after the other. Does the refinery go on, or does ore
## in the last empty storage stop everything for good (29 Dec)?
func scene_storejam() -> void:
	if "--qa-dark" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = false
	var ec = arena.economy
	var y: Node = ec.yard_of(int(me().team))
	var gx = arena.galaxy
	var s = await scene_ship(_qa_opt("ship", "Prospector"), int(ec.sys_of(y)), gx.local_of(y.global_position) + Vector3(0, y.radius + 60.0, 0), Vector3.ZERO)
	var st = ec.store()
	for full in [580.0, 880.0, 1180.0]:
		ec.set_materials(y, {})
		y.set_meta("refine_buf", {})
		st.put(y, "ferrite", full)
		st.put(y, "volatiles", 152.0)
		var moved := []
		for hold in 3:
			ec.clear_materials(s)
			for k in 40:
				st.put(s, "ferrite_ore" if hold != 1 else "volatiles_ore", 20.0)
			var had: float = st.count(s, "ferrite_ore") + st.count(s, "volatiles_ore")
			var t := now_s()
			var still := now_s()
			var last := 0.0
			while now_s() - t < 90.0 and st.count(s, "ferrite_ore") + st.count(s, "volatiles_ore") > 0.5 and now_s() - still < 15.0:
				await wait(1.0)
				var sum: float = st.count(y, "ferrite") + st.count(y, "volatiles")
				if absf(sum - last) > 0.05:
					still = now_s()
				last = sum
			moved.append([roundi(had), roundi(st.count(s, "ferrite_ore") + st.count(s, "volatiles_ore")), roundi(now_s() - t)])
		var ore := 0.0
		var was := -1.0
		while true:   # until it is refined, or nothing has moved for 15 s
			ore = st.count(y, "ferrite_ore") + st.count(y, "volatiles_ore")
			if ore < 0.5 or absf(ore - was) < 0.05:
				break
			was = ore
			await wait(15.0)
		qa("storejam", {"ferrite_at_start": full, "holds [had, left, s]": moved, "ore_left_in_store": snappedf(ore, 0.1), "stands_still": ore > 0.5, "docked": ec.docked_base(s) != null, "store": ec.team_refined(int(me().team))})
	qa("storejam_end", {})


# --- A star of strange matter (strange-field efc2d345b) -----------------------------

func _wind_words() -> Array:
	return _screen_words().filter(func(w):
		var u := str(w).to_upper()
		return "STRANGE" in u or "WIND" in u or "SHIELD" in u and "EATEN" in u or "CLEAR WAY" in u or "CRUISE" in u or "EATEN" in u)


## Runs until `secs` are over or `stop` says so; every new set of words goes to the log.
func _wind_watch(tag: String, s: Node, secs: float, each: Callable, stop: Callable) -> void:
	var ph = arena.galaxy.phenomena
	var t0 := now_s()
	var was := ""
	while now_s() - t0 < secs and is_instance_valid(s) and s.alive and not stop.call():
		each.call(now_s() - t0)
		await get_tree().physics_frame
		if Engine.get_physics_frames() % 15 == 0:
			var w := " | ".join(_wind_words().map(func(x): return str(x).replace("\n", " / ").left(150)))
			w += " # " + str(s.jump_note).replace("\n", " / ") + " # " + ClearWay.plate().replace("\n", " / ") + " " + str(ClearWay.active)
			if ResourceLoader.exists("res://scripts/clarity/strange_warn.gd") and "strangelets" in ph.effects(arena.galaxy.system(arena.galaxy.ship_system(s))):
				w += " # " + str((load("res://scripts/clarity/strange_warn.gd") as GDScript).call("wind_line", ph, s))
			var key_ := RegEx.create_from_string("[0-9][0-9.,]*").sub(w, "#", true)
			if key_ != was or Engine.get_physics_frames() % 300 == 0:
				was = key_
				qa("wind", {"in": tag, "s": snappedf(now_s() - t0, 0.1), "says": w, "bite_in": snappedf(ph.bite_in(s.ship_id), 0.1), "shield": roundi(Array(s.shield_arc_hp).max() if s.shield_arc_hp.size() > 0 else 0.0), "eaten": ph.eaten.has(s.ship_id), "v": roundi(s.velocity.length()), "km": snappedf(arena.galaxy.local_of(s.global_position).length() / 1000.0, 0.1)})
	qa("wind_end", {"in": tag, "s": snappedf(now_s() - t0, 0.1), "alive": is_instance_valid(s) and s.alive, "eaten": is_instance_valid(s) and ph.eaten.has(s.ship_id), "sys": arena.galaxy.system(arena.galaxy.ship_system(s)).name if is_instance_valid(s) and s.alive else "", "hull": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) and s.alive else 0.0})


## --qa-scene=strangewind --qa-legs=home,star,through,hold. home: my own system turned
## by a seed, with a shield, with it shot down, and a Dart without one. star (needs
## --system-types=common,strange,common): a Dart with SHIFT straight at it; through: a
## Vanguard behind its shield, which falls on the way. hold: strange matter aboard.
func scene_strangewind() -> void:
	if "--qa-dark" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = false
	get_window().size = Vector2i(1280, 720)
	var legs := _qa_opt("legs", "home")
	var gx = arena.galaxy
	var ph = gx.phenomena
	var home: int = _base_of(int(me().team)).system
	var gate: Vector3 = gx.system(home).jumps.values()[0]
	var none := func(_t: float) -> void: pass
	var never := func() -> bool: return false
	if "hold" in legs:
		var s = await scene_ship("Vanguard", home, gate * 0.8, Vector3.ZERO)
		stock_ship(s)
		await wait(2.0)
		var st = arena.economy.store()
		var got: float = st.put(s, "strange_matter", 5.0)
		qa("wind", {"in": "hold", "aboard": got})
		await _wind_watch("hold, shield up", s, 12.0, none, never)
		await _wind_watch("hold, shield down", s, 14.0, func(t: float) -> void:
			for i in s.shield_arc_hp.size():
				s.shield_arc_hp[i] = 0.0 if t < 5.0 else s.arc_max(i), never)
		await _wind_watch("hold, shield down for good", s, 14.0, func(_t: float) -> void:
			for i in s.shield_arc_hp.size():
				s.shield_arc_hp[i] = 0.0   # held down as a shot does
			s._arc_delay.fill(8.0), never)
		s._arc_delay.fill(0.0)
		await _wind_watch("hold, shield free again", s, 20.0, none, never)
	if "home" in legs:
		ph.seed_system(home, -1)
		await wait(1.0)
		var d: float = ph.seeds[home].dur
		ph._sync_seed.rpc(home, ph.clock() - d, d, -1)
		var s = await scene_ship("Vanguard", home, gate * 0.6, gate)
		stock_ship(s)
		var quick: bool = "quick" in legs   # only the Dart
		await _wind_watch("home, one shield up", s, 0.1 if quick else 40.0, none, never)
		await shot("wind_home_shield")
		await _wind_watch("home, shield shot down, back after 12 s", s, 0.1 if quick else 30.0, func(t: float) -> void:
			for i in s.shield_arc_hp.size():
				if t < 12.0:
					s.shield_arc_hp[i] = 0.0
				elif t < 12.2:
					s.shield_arc_hp[i] = s.arc_max(i) * 0.5, never)
		var dart = await scene_ship("Dart", home, gate * 0.6, gate)
		stock_ship(dart)
		var press := {"at": -1.0}
		if "jumps_left" in arena.economy:
			arena.economy.jumps_left[dart.ship_id] = 2
		qa("wind_jump", {"size": ShipSystems.can_jump_size(dart), "allowed": gx.emergency_allowed(dart), "secs": ShipSystems.emergency_secs(dart, arena), "charge": dart.jump_charge, "seat": str(me().get("seat", "")), "fuel": arena.economy.jumps_left.get(dart.ship_id) if "jumps_left" in arena.economy else null})
		await _wind_watch("home, a Dart without a shield, SPACE when it says so", dart, 45.0, func(t: float) -> void:
			if press.at < 0.0 and str(_wind_words()).contains("NO SHIELD IN THE WIND"):
				press.at = t
			if press.at >= 0.0 and t > press.at + 1.5 and not press.has("down"):
				press["down"] = true
				key(KEY_SPACE, true), func() -> bool: return gx.ship_system(dart) != home)
		key(KEY_SPACE, false)
		await wait(3.0)
		qa("wind", {"in": "after the jump", "sys": gx.system(gx.ship_system(dart)).name if is_instance_valid(dart) and dart.alive else "lost", "eaten": is_instance_valid(dart) and ph.eaten.has(dart.ship_id)})
	var star := -1
	for i in gx.system_count():
		if GalaxyGen.strange_wind(gx.system(i)) > 0.0:
			star = i
	qa("wind", {"strange_star": gx.system(star).name if star >= 0 else "none", "wind_km": snappedf(GalaxyGen.strange_wind(gx.system(star)) / 1000.0, 0.1) if star >= 0 else 0.0})
	if star >= 0 and "star" in legs:
		var js: Array = gx.system(star).jumps.values()
		var to: Vector3 = js[js.size() - 1]
		var from: Vector3 = js[0]
		if js.size() < 2:
			to = -from
		for straight in [true, false]:
			var s = await scene_ship("Dart", star, from * 0.9 if not straight else -to * 0.8, Vector3.ZERO if straight else to)
			stock_ship(s)
			var goal: Vector3 = gx.to_world(star, Vector3.ZERO if straight else to)
			key(KEY_W, true)
			key(KEY_SHIFT, true)
			await _wind_watch("SHIFT straight at the star" if straight else "gate to gate after CLEAR WAY", s, 60.0 if straight else 240.0, func(_t: float) -> void:
				steer_to(ClearWay.point if ClearWay.active and not straight else goal), func() -> bool: return not straight and s.global_position.distance_to(goal) < 5000.0)
			key(KEY_SHIFT, false)
			key(KEY_W, false)
			await shot("wind_star_%s" % ("straight" if straight else "round"))
	if star >= 0 and "through" in legs:
		var from: Vector3 = gx.system(star).jumps.values()[0]
		for falls in [false, true]:
			var s = await scene_ship("Vanguard", star, from * 0.6, Vector3.ZERO)
			stock_ship(s)
			var goal: Vector3 = gx.to_world(star, -from * 0.6 + Vector3(0, 2500.0, 0))
			var wind: float = GalaxyGen.strange_wind(gx.system(star))
			key(KEY_W, true)
			key(KEY_SHIFT, true)
			await _wind_watch("through behind the shield" if not falls else "through, the shield falls inside", s, 200.0, func(_t: float) -> void:
				steer_to(goal)
				if falls and gx.local_of(s.global_position).length() < wind * 0.6:
					for i in s.shield_arc_hp.size():
						s.shield_arc_hp[i] = 0.0, func() -> bool: return s.global_position.distance_to(goal) < 4000.0 or ph.eaten.has(s.ship_id))
			key(KEY_SHIFT, false)
			key(KEY_W, false)
			await wait(3.0)


# --- A ship shot at in the middle of a change at the dock (refit-mends 72e90938) -----

var _rs_seen := {}
var _rs_tag := ""


## Every line that was not on the screen before goes to the log once per leg.
func _rs_words() -> void:
	var all := _screen_words()
	for n in get_tree().root.find_children("*", "RichTextLabel", true, false):
		if n.is_visible_in_tree() and n.get_parsed_text() != "":
			all.append(n.get_parsed_text().replace("\n", " / ").left(140))
	for w in all:
		var key_ := RegEx.create_from_string("[0-9.,%]+").sub(str(w), "#", true)
		if key_.length() > 4 and not _rs_seen.has(key_):
			_rs_seen[key_] = true
			qa("rs_word", {"leg": _rs_tag, "w": w})


func _rs_state(s: Node, what: String) -> void:
	var brains := []
	for i in s.types.size():
		if s.types[i] in Defs.BRAINS or Defs.family(s.types[i]) == "reactor":
			brains.append("%s hp %d%s%s" % [s.types[i], int(s.hp[i]), " planned" if s.ghost[i] else "", " shot" if s.part_gone(i) else ""])
	qa("rs", {"leg": _rs_tag, "at": what, "alive": s.alive, "hull": snappedf(s.health_fraction(), 0.01), "stands": snappedf(s.rest_fraction(), 0.01), "planned": Array(s.ghost).count(1) + Array(s.ghost).count(true), "of": s.types.size(), "hearts": brains, "seat": me().get("seat", ""), "walk": me().get("walk", 0)})


## One change: `from` lies at the dock and becomes `to` (a preset, or "+cargo"). foe: an
## enemy with people aboard comes when the yard has begun, stays `foe_s` seconds and goes.
## kill: what happens to the cockpit: "" nothing, "old" shot away before the yard begins to
## set up, "new" shot away as soon as the new one stands.
func _rs_leg(tag: String, from: String, to: String, foe_s: float, kill: String) -> void:
	_rs_tag = tag
	_rs_seen = {}
	var ec = arena.economy
	var gx = arena.galaxy
	var y: Node = ec.yard_of(int(me().team))
	ec.set_materials(y, {"ferrite": 2500.0, "volatiles": 700.0})
	ec.prints.clear()
	var s = await scene_ship(from, int(ec.sys_of(y)), gx.local_of(y.global_position) + Vector3(0, y.radius + 45.0, 0), Vector3.ZERO)
	var id: int = s.ship_id
	stock_ship(s)
	await wait(3.0)
	_rs_words()
	_rs_state(s, "docked %s" % str(ec.docked_base(s) != null))
	var d: Dictionary
	if to == "+cargo":
		d = DesignLib.normalize(s.design.duplicate(true))
		var own := {}
		for c in d.cells:
			for p in DesignLib.covered(c):
				own[p] = true
		var n := 0
		for p: Vector3i in own.keys():
			var q := p + Vector3i(1, 0, 0)
			if n < 10 and p.y == 0 and not own.has(q) and p.x > 0:
				var c: Array = (d.cells[0] as Array).duplicate(true)
				c[0] = "cargo"
				c[1] = q.x
				c[2] = q.y
				c[3] = q.z
				d.cells.append(c)
				n += 1
	elif to != "":
		d = DesignLib.get_design(to).duplicate(true)
	var why: String = "" if to == "" else (load("res://scripts/economy/refit_yard.gd") as GDScript).call("order", ec, multiplayer.get_unique_id(), id, d)
	if kill == "weak":
		for i in s.types.size():
			if s.health_fraction() > 0.42 and not s.types[i] in Defs.BRAINS and Defs.family(s.types[i]) != "reactor":
				s.damage_module(i, 9999.0, 0.0, arena)
		qa("rs", {"leg": tag, "weak_hull": snappedf(s.health_fraction(), 0.01), "alive": s.alive})
		await tap(KEY_Y)
	qa("rs", {"leg": tag, "ordered": why if why != "" else "yes"})
	if why != "":
		return
	var t0 := now_s()
	var last := -9.0
	var foe: Node = null
	var foe_t := -1.0
	var killed := false
	var pics := 0
	var hp_was := 0.0
	var hits := 0
	var body := 0
	var came := false
	while now_s() - t0 < 150.0:
		await get_tree().physics_frame
		s = arena.ships.get(id)
		if s == null or not is_instance_valid(s) or not s.alive:
			qa("rs", {"leg": tag, "LOST_after_s": snappedf(now_s() - t0, 0.1), "pilot": str(me()).left(200)})
			break
		var planned: int = Array(s.ghost).filter(func(g): return bool(g)).size()
		var sum := 0.0
		for i in s.hp.size():
			sum += s.hp[i]
		if s.get_instance_id() != body:   # the yard swapped it: not a hit
			body = s.get_instance_id()
			hp_was = 0.0
		if sum < hp_was - 0.5 and (planned > 0 or to == ""):
			hits += 1
			if hits in [1, 2, 3, 4, 5, 8]:
				_rs_state(s, "hit %d" % hits)
				hp_was = sum
				await shot("rs_%s_hit%d" % [tag, hits])
				continue
		hp_was = sum
		if (planned > 0 or to == "") and not came and foe_s > 0.0:
			came = true
			var at: Vector3 = s.global_position + Vector3(0, 90, 160)
			foe = arena.ships[arena.spawn_design(1 - int(me().team), "Ranger", at, 0.0, 2, DesignLib.get_design("Ranger"), int(s.system))]
			stock_ship(foe)
			_foe_people(foe, s)
			foe_t = now_s()
		if foe != null and is_instance_valid(foe) and foe.alive and (now_s() - foe_t > 60.0 or hits >= int(foe_s)):
			qa("rs", {"leg": tag, "foe": "gone after", "s": snappedf(now_s() - foe_t, 0.1), "hits": hits})
			arena.ships.erase(foe.ship_id)
			foe.alive = false
			foe.queue_free()
		elif foe != null and is_instance_valid(foe) and foe.alive:   # it lives through my Outpost's guns, my shield is down
			for i in foe.hp.size():
				foe.hp[i] = foe.max_hp[i]
			for i in s.shield_arc_hp.size():
				s.shield_arc_hp[i] = 0.0
			if is_instance_valid(foe) and is_instance_valid(s) and arena.match_rules._bot_state.has(foe.ship_id):
				arena.match_rules._bot_state[foe.ship_id].merge({"goal": "raid", "dest": s.global_position, "base": id, "at": 1e9}, true)
		if kill == "all" and planned > 0 and planned < s.types.size() and now_s() - t0 > 3.0:
			for i in s.types.size():
				if s.hp[i] > 0.0 and not s.ghost[i]:
					s.damage_module(i, 9999.0, 0.0, arena)
			_rs_state(s, "all that stood is shot away")
			await wait(2.0)
			continue
		if kill != "" and not killed:
			for i in s.types.size():
				if s.types[i] in Defs.BRAINS and s.hp[i] > 0.0 and (kill == "new" and planned > 0 and now_s() - t0 > 4.0):
					killed = true
					_rs_state(s, "cockpit is shot now")
					s.damage_module(i, 9999.0, 0.0, arena)
					break
		if now_s() - last > 1.0:
			last = now_s()
			_rs_words()
			if kill == "weak":
				qa("rs", {"leg": tag, "hull": snappedf(s.health_fraction(), 0.02), "jobs": str(ec.view.snap.get("jobs", [])).left(400)})
			if pics < 7 and int(now_s() - t0) % 4 == 0:
				pics += 1
				_rs_state(s, "%d s" % int(now_s() - t0))
				await shot("rs_%s_%d" % [tag, pics])
				continue
		if planned == 0 and to != "" and now_s() - t0 > 8.0 and ec.view.snap.get("jobs", []).is_empty():
			_rs_state(s, "finished")
			break
	for k in 6:
		await wait(0.5)
		_rs_words()
	await shot("rs_%s_end" % tag)
	s = arena.ships.get(id) if arena.ships.has(id) else null
	if s != null and is_instance_valid(s):
		_rs_state(s, "end")
	if foe != null and is_instance_valid(foe):
		foe.queue_free()
	if s != null and is_instance_valid(s) and s.alive:   # room for the next one
		s.global_position += Vector3(0, 4000, 0)
	await wait(2.0)


## --qa-scene=refitshot --qa-legs=calm,whole,grow,cockpit,cockpit2
func scene_refitshot() -> void:
	ctl().said.connect(func(t): qa("said", {"leg": _rs_tag, "text": str(t).replace("\n", " / ")}))
	var legs := _qa_opt("legs", "calm,whole,grow,cockpit,cockpit2").split(",")
	if "calm" in legs:
		await _rs_leg("calm", "Dart", "Wayfarer", 0.0, "")
	if "whole" in legs:
		await _rs_leg("whole", "Dart", "Wayfarer", 3.0, "")
	if "long" in legs:   # the enemy stays: how many shells does it take?
		await _rs_leg("long", "Dart", "Wayfarer", 40.0, "")
	if "stub" in legs:   # everything that stands is shot away, again and again
		await _rs_leg("stub", "Dart", "Wayfarer", 0.0, "all")
	if "weak" in legs:   # less than half of its hull stands when the change is ordered
		await _rs_leg("weak", "Ranger", "+cargo", 0.0, "weak")
	if "still" in legs:   # the same Dart under the same fire, nothing ordered
		await _rs_leg("still", "Dart", "", 40.0, "")
	if "grow" in legs:
		await _rs_leg("grow", "Ranger", "+cargo", 6.0, "")
	if "cockpit" in legs:
		await _rs_leg("cockpit", "Ranger", "+cargo", 0.0, "new")
	if "cockpit2" in legs:
		await _rs_leg("cockpit2", "Dart", "Wayfarer", 0.0, "new")
	qa("rs_end", {})


## A home whose star has turned: what the yard says of ships with none and with one
## shield, and the builder over it. --qa-scene=windyard
func scene_windyard() -> void:
	var gx = arena.galaxy
	var ph = gx.phenomena
	var hb = _base_of(me().team)
	var home: int = int(hb.system)
	ph.seed_system(home, -1)
	await wait(1.0)
	var d: float = ph.seeds[home].dur
	ph._sync_seed.rpc(home, ph.clock() - d, d, -1)
	arena.economy.set_materials(hb, {"ferrite": 2500.0, "volatiles": 700.0})
	var s = await scene_ship("Vanguard", home, gx.local_of(hb.global_position) + Vector3(0, hb.radius + 60.0, 0), Vector3.ZERO)
	stock_ship(s)
	await wait(2.0)
	await shot("windyard_docked")
	if "--qa-watch" in OS.get_cmdline_user_args():   # nobody does anything at the dock
		for k in 30:
			var bat := {}
			for i in s.types.size():
				if Defs.family(s.types[i]) in ["shield", "reactor"]:
					bat[s.types[i]] = [snappedf(s.store[i], 0.1), roundi(s.hp[i])]
			qa("windyard", {"shield": s.shield_arc_hp.map(func(x): return roundi(x)) if s.shield_arc_hp is Array else str(s.shield_arc_hp), "bat": bat, "bite_in": snappedf(ph.bite_in(s.ship_id), 0.1), "eaten": ph.eaten.has(s.ship_id), "docked": arena.economy.docked_base(s) != null})
			await wait(3.0)
			if not is_instance_valid(s) or not s.alive:
				break
		qa("windyard_end", {})
		return
	get_tree().physics_frame.connect(func() -> void:
		if Engine.get_physics_frames() % 30 == 0 and is_instance_valid(s) and s.alive:
			qa("windyard_shield", {"hp": str(s.shield_arc_hp), "store": s.store[s.types.find("shield")] if s.types.has("shield") else -1, "bite": snappedf(ph.bite_in(s.ship_id), 0.1)}))
	await tap(KEY_Y)
	await wait(1.5)
	var p := _yard_panel()
	if p == null:
		qa("windyard", {"no_yard": ctl()._notice.text})
		return
	for want in ["Wayfarer", "Vanguard", "Citadel"]:
		for cat in p.CATEGORY_ORDER:
			if want in p._designs(cat):
				p.category = cat
				p.selected = want
				p._user_picked = true
				break
		await wait(1.0)
		qa("windyard", {"ship": want, "none": p._eaten(want), "one": p._thin(want)})
		await shot("windyard_%s" % want)
	var w: float = p.W
	var mine := Rect2(w - 282, 10, 186, 28)
	await _duo_mouse(p.get_global_transform_with_canvas() * mine.get_center(), MOUSE_BUTTON_LEFT)
	await _wall(3.0)
	await shot("windyard_builder")
	var mb = arena.get_node_or_null("MatchBuilder")
	if mb != null and mb.builder != null and mb.is_open:
		await _duo_button("New")
		await _duo_button("Start")
		await _wall(2.0)
		await shot("windyard_builder_none")
		qa("windyard", {"builder": _screen_words().filter(func(x): return "shield" in str(x).to_lower() or "wind" in str(x).to_lower())})
	qa("windyard_end", {})


## HOLD YOUR OUTPOST played by hand (--tutorial=14): a first-timer who reads every
## card, follows the arrow and shoots straight AT a raider, never ahead of it
## (--qa-lead=1: ahead). Slow mouse, a hand that is a little off.
func scene_holdlesson() -> void:
	var tut: Node = arena.tutorial
	while tut.lesson == null or tut.step_i < 0 or not tut.step().get("card", false):
		await get_tree().physics_frame
	var les: Node = tut.lesson
	get_window().size = Vector2i(1280, 720)
	var t0 := now_s()
	var last := -1
	while now_s() - t0 < 900.0 and tut.step_i < tut.steps.size() and not tut.free_play:
		if tut.step_i < 0 or tut.step_i == last:
			await get_tree().physics_frame
			continue
		last = tut.step_i
		var st: Dictionary = tut.step()
		var id: String = str(st.id)
		var g0 := now_s()
		await wait(1.0)
		await shot("ho_%d_%s_a" % [last, id])
		await wait(maxf(2.0, (str(st.get("title", "")) + " " + str(st.text)).split(" ", false).size() / 2.5 - 1.0))
		await shot("ho_%d_%s_b" % [last, id])
		qa("ho_read", {"goal": id, "words": _screen_words()})
		if st.get("card", false):
			await tap(KEY_ENTER)
			await wait(1.5)
		while tut.step_i == last and tut._done_t < 0.0 and now_s() - g0 < 240.0:
			await _ho_play(id, les)
			await wait(0.3)
		qa("ho_goal", {"goal": id, "secs": snappedf(now_s() - g0, 0.1), "ok": tut._done_t >= 0.0 or tut.step_i != last, "volleys": ctl()._volley - les._shots0, "me_hp": me().get("hp", 0), "raiders": les._raiders().size()})
		await shot("ho_%d_%s_z" % [last, id])
		if tut.step_i == last and tut._done_t < 0.0:
			issue("HOLD YOUR OUTPOST: %s not done in 4 minutes" % id)
			break
	qa("ho_end", {"min": snappedf((now_s() - t0) / 60.0, 0.1), "faults": Array(les.end_faults())})


func _ho_gun(les: Node) -> void:
	var b = les._own_base()
	if me().get("seat", "") != "":
		await tap(Keybinds.key("man"))
		await wait(0.8)
	var over = ctl()._crew_overlay
	var w0 := now_s()
	while now_s() - w0 < 15.0 and not str(over.job_said).contains("GUN"):
		await get_tree().physics_frame
	var i: int = over.job_part
	qa("ho_arrow", {"said": over.job_said, "after": snappedf(now_s() - w0, 0.1), "seat": str(b.seat_of[i]) if i >= 0 and i < b.types.size() else "", "at": str(my_tile())})
	if i < 0 or not str(b.seat_of[i]).begins_with("gun"):
		return
	await shot("ho_arrow")
	await go_sit(str(b.seat_of[i]))
	qa("ho_sat", {"seat": me().get("seat", ""), "after": snappedf(now_s() - w0, 0.1)})


func _ho_play(id: String, les: Node) -> void:
	var b = les._own_base()
	match id:
		"walk":
			await tap(KEY_Y)
			await wait(1.5)
			await shot("ho_yard")
			var y: Node = les._yard_panel()
			for h in y._hits:
				var r: Rect2 = h[0]
				if r.position.y < 60.0 and r.size.x > 250.0:
					var at: Vector2 = y.get_global_transform_with_canvas() * r.get_center()
					qa("ho_button", {"at": str(at.round()), "size": str(r.size.round())})
					await _click_at(y, r)
					break
			await wait(4.0)
			await shot("ho_inside")
			if y.visible:   # it still covers the card and the arrow: "Y closes" stands in its corner
				qa("ho_yard_open", {"after": 4.0})
				await tap(KEY_Y)
				await wait(1.0)
				await shot("ho_closed")
		"gun":
			await _ho_gun(les)
		"fire", "last":
			await _ho_shoot(les, 30.0)
		"reactor", "mend":
			if me().get("seat", "") != "":
				await tap(Keybinds.key("man"))
				await wait(0.8)
			var over = ctl()._crew_overlay
			var goal: Vector3i = tile_of_module(b, les._reactor) if id == "reactor" else les._hole
			qa("ho_job", {"said": over.job_said, "rows": over.troubles_said, "goal": str(goal), "at": str(my_tile())})
			await walk_to(goal, 40.0, "ho_" + id)
			await shot("ho_at_" + id)
			key(Keybinds.key("fix"), true)
			var w0 := now_s()
			while now_s() - w0 < 25.0 and not (les._reactor_up() if id == "reactor" else les._hole_shut()):
				await get_tree().physics_frame
			key(Keybinds.key("fix"), false)
			qa("ho_fixed", {"what": id, "held": snappedf(now_s() - w0, 0.1)})
		"away":
			if me().get("seat", "") != "":
				await tap(Keybinds.key("man"))
			await wait(3.0)
			await shot("ho_wait")


func _ho_shoot(les: Node, limit: float) -> void:
	var b = les._own_base()
	if not str(me().get("seat", "")).begins_with("gun") or _reaching(b).find(str(me().seat)) < 0:
		await _ho_gun(les)
		if not str(me().get("seat", "")).begins_with("gun"):
			return
	var seat := str(me().seat)
	var t0 := now_s()
	var n0: int = les._raiders().size()
	var v0: int = ctl()._volley
	var drawn := -1
	var ticks := 0
	var pic := 0.0
	var on := 0.0
	key_mouse(true)
	while now_s() - t0 < limit and les._raiders().size() == n0 and str(me().get("seat", "")) == seat:
		await get_tree().physics_frame
		var foe = les._raider()
		if foe == null:
			break
		var turret: Vector3 = ctl()._turret_pos(b, seat)
		var p: Vector3 = foe.global_position
		if _qa_opt("lead", "") != "":
			p += foe.velocity * (turret.distance_to(p) / 480.0)
		p += foe.global_basis.x * sin(now_s() * 1.7) * 4.0 + Vector3.UP * cos(now_s() * 1.1) * 3.0
		var ld: Vector3 = (b.global_basis.inverse() * (p - turret)).normalized()
		var dy := wrapf(atan2(-ld.x, -ld.z) - ctl()._aim_yaw, -PI, PI)
		var dp: float = asin(clampf(ld.y, -1.0, 1.0)) - ctl()._aim_pitch
		ticks += 1
		if Engine.get_process_frames() != drawn:
			drawn = Engine.get_process_frames()
			var e := InputEventMouseMotion.new()
			e.relative = Vector2(-dy / ctl().AIM_SENS, -dp / ctl().AIM_SENS).limit_length(8.0 * ticks)
			Input.parse_input_event(e)
			ticks = 0
		if absf(dy) + absf(dp) < 0.05:
			on += get_physics_process_delta_time()
		if now_s() - pic > 6.0:
			pic = now_s()
			qa("ho_aim", {"seat": seat, "off": snappedf(absf(dy) + absf(dp), 0.01), "gap": roundi(turret.distance_to(p)), "volleys": ctl()._volley - v0, "foe": snappedf(foe.health_fraction(), 0.02), "reach": _reaching(b).has(seat)})
			await shot("ho_shoot")
		if _reaching(b).find(seat) < 0:
			qa("ho_passed", {"seat": seat})
			break
	key_mouse(false)
	qa("ho_shot", {"seat": seat, "secs": snappedf(now_s() - t0, 0.1), "on_target": snappedf(on, 0.1), "volleys": ctl()._volley - v0, "left": les._raiders().size()})


func key_mouse(down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = get_viewport().get_visible_rect().size * 0.5
	e.global_position = e.position
	Input.parse_input_event(e)


## The gun seats of a base that bear on an enemy now (own reckoning: older heads have no BaseRaid.reaching).
func _reaching(b: Node) -> Array:
	var out := []
	for i in b.types.size():
		var seat := str(b.seat_of[i])
		if not seat.begins_with("gun") or seat in out or b.hp[i] <= 0.0 or not Defs.MODULES[b.types[i]].has("weapon"):
			continue
		for o in arena.ships.values():
			if is_instance_valid(o) and o.alive and o.team != b.team and arena.same_space(b, o) and o.global_position.distance_to(b.global_position) < 1500.0 and IdleGun.why(b, i, o) == "":
				out.append(seat)
				break
	return out


## Three aboard a Vanguard against a Vanguard and a Ranger that really fire (branch
## dead-view). --qa-legs=dead (the ship flies on without me), noone (and nobody flies
## her), cut (my gun room is shot off: guns go on, run dry, I go round outside).
## Staged: the friends are entries, my death and what is shot off are mine to set.
func scene_deadview() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var mr = arena.match_rules
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = gx.system(home).jumps.values()[0] * 0.9
	var s = await scene_ship(_qa_opt("ship", "Vanguard"), home, at, at * 0.5)
	stock_ship(s)
	_raid = {"haul": [], "ships": [], "fetch": []}
	var foes := []
	for q in ([["Vanguard", -s.global_basis.z * 330.0], ["Ranger", s.global_basis.x * 300.0]] if _qa_opt("foes", "2") == "2" else [["Ranger", s.global_basis.x * 300.0]]):
		var way: Vector3 = -q[1].normalized()
		var id: int = arena.spawn_design(1 - int(me().team), q[0], s.global_position + q[1], atan2(-way.x, -way.z), 0, DesignLib.get_design(q[0]), home)
		var o: Node = arena.ships[id]
		stock_ship(o)
		_raid_people(o, true, 9, 1.0)
		mr._bot_state[id] = {"goal": "raid", "dest": s.global_position, "base": s.ship_id, "sys": home, "at": 1e9}
		foes.append(o)
	get_tree().physics_frame.connect(_raid_haul)
	var st := {"keep": 1.0, "me": true, "dry": false, "seat": ""}
	get_tree().physics_frame.connect(func() -> void:
		if not is_instance_valid(s) or not s.alive:
			return
		for q in arena.crew:
			if arena.crew[q].team == s.team and (st.me or q != multiplayer.get_unique_id()) and float(arena.crew[q].get("dead", 0.0)) <= 0.0:
				arena.crew[q]["hp"] = Defs.CREW_HP
		for i in s.hp.size():
			if not s.part_gone(i) and not s.ghost[i]:
				s.hp[i] = maxf(s.hp[i], s.max_hp[i] * st.keep)
			if st.dry and str(s.seat_of[i]) == st.seat and i < s.store.size():
				s.store[i] = 0.0
		for o in foes:
			if is_instance_valid(o) and o.alive:
				for i in o.hp.size():
					o.hp[i] = o.max_hp[i] if not o.part_gone(i) else o.hp[i]
				if mr._bot_state.has(o.ship_id):
					mr._raid_aim(o, mr._bot_state[o.ship_id]))
	var guns: Array = s.seats().filter(func(x): return str(x).begins_with("gun"))
	var pid: int = multiplayer.get_unique_id()
	var put := func(p: int, nm: String, seat: String) -> void:
		Net.players[p] = nm
		arena.crew[p] = {"team": int(s.team), "ship": s.ship_id, "seat": seat, "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var said := {}
	var look := func(tag: String) -> void:
		var pl = ctl().plates
		var ov = ctl()._crew_overlay
		var words := [str(pl.now.get("text", "")).replace("\n", " / "), pl.standing.replace("\n", " / "), str(ov.job_said), str(ctl()._notice.text).replace("\n", " / ") if ctl()._notice.modulate.a > 0.5 else ""] + _screen_words()
		for r in ctl().walk_info.get("acts", []):
			words.append("%s %s" % [r[0], r[1]])
		var fresh := []
		for w: String in words:
			var k := RegEx.create_from_string("[0-9.]+").sub(w, "x", true)
			if w.length() > 4 and not said.has(tag + k):
				said[tag + k] = true
				fresh.append(w.left(120))
		if not fresh.is_empty():
			qa("dv", {"in": tag, "new": fresh, "hull": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) else 0.0})
	var run := func(tag: String, secs: float, shots: Array, stop: Callable) -> void:
		var t0 := now_s()
		shots = shots.duplicate()
		while now_s() - t0 < secs and not stop.call():
			await get_tree().process_frame
			look.call(tag)
			if not shots.is_empty() and now_s() - t0 > shots[0]:
				await shot("dv_%s_%02d" % [tag, roundi(shots[0])])
				shots.pop_front()
	var never := func() -> bool: return false
	put.call(950, "Ben", "helm")
	put.call(951, "Cem", guns[-1])
	arena._put_in_seat(pid, s.ship_id, guns[0])
	arena._sync_crew.rpc(arena.crew)
	st.seat = str(guns[0])
	await run.call("alive", 6.0, [5.0], never)
	for leg in _qa_opt("legs", "dead,noone,cut").split(","):
		if leg in ["dead", "noone"]:
			if me().get("seat", "") == "" and float(me().get("dead", 0.0)) <= 0.0:
				arena._put_in_seat(pid, s.ship_id, guns[0])
				arena._sync_crew.rpc(arena.crew)
				await run.call("before_" + leg, 3.0, [], never)
			st.me = false
			st.keep = 0.55   # she suffers while I wait
			arena._kill(pid, "shot")
			arena._sync_crew.rpc(arena.crew)
			var d0 := now_s()
			if leg == "noone":
				await run.call("noone_first", 4.0, [], never)
				arena.crew.erase(950)
				arena._sync_crew.rpc(arena.crew)
			await run.call(leg, 60.0, [1.0, 4.0, 8.0, 14.0, 22.0], func() -> bool: return float(me().get("dead", 0.0)) <= 0.0)
			qa("dv", {"in": leg, "dead_s": snappedf(now_s() - d0, 0.1), "woke": str(me()).left(160)})
			await run.call(leg + "_woke", 4.0, [2.0], never)
			st.me = true
			st.keep = 1.0
			put.call(950, "Ben", "helm")
			arena._sync_crew.rpc(arena.crew)
		else:
			var seat := ""
			for g in guns:
				arena._put_in_seat(pid, s.ship_id, g)
				seat = g
				var from: Vector3i = Interior.seat_tile(s, g)
				var kept := [s.hp.duplicate(), s.ghost.duplicate(), s.lost.duplicate()]
				_dv_cut(s, g)
				await wait(0.6)
				var WR = load("res://scripts/interior/way_round.gd")
				var e: Dictionary = WR.cut(s, from)
				qa("dv", {"in": "cut", "seat": g, "way": str(e).left(200)})
				if not e.is_empty() and not e.way.is_empty():
					break
				seat = ""
				s.lost.resize(s.types.size())
				for i in s.types.size():
					s.hp[i] = kept[0][i]
					s.ghost[i] = kept[1][i]
					s.lost[i] = kept[2][i] if i < kept[2].size() else 0
				await wait(0.4)
			if seat == "":
				issue("deadview: no gun room with a way round")
				continue
			st.seat = seat
			arena._sync_crew.rpc(arena.crew)
			await run.call("cut", 5.0, [1.0, 4.0], never)
			st.dry = true
			await run.call("cut_dry", 4.0, [2.0], never)
			st.me = false   # outside a shot near me kills, as in the game
			await tap(Keybinds.key("man"))
			await run.call("cut_up", 5.0, [1.0, 4.0], never)
			var w: Dictionary = (load("res://scripts/interior/way_round.gd") as GDScript).cut(s, my_tile())
			qa("dv", {"in": "cut_up", "at": str(my_tile()), "way": str(w).left(200)})
			if w.is_empty() or w.way.is_empty():
				continue
			await walk_to(w.way.out[0], 20.0, "to_mouth")
			var v: Vector3 = Interior.tile_center(w.way.out[1]) - ctl()._walk_pos
			ctl()._walk_yaw = atan2(-v.x, -v.z)
			await run.call("mouth", 3.0, [1.0], never)
			for k in 6:
				if me().get("eva", false) or float(me().get("dead", 0.0)) > 0.0:
					break
				v = Interior.tile_center(w.way.out[1]) - ctl()._walk_pos   # "walk on and you are outside"
				ctl()._walk_yaw = atan2(-v.x, -v.z)
				if ctl().walk_info.get("acts", []).any(func(r): return "open this door" in str(r[1])):
					await tap(Keybinds.key("use"))
					await wait(0.7)
				qa("dv", {"in": "going out", "try": k, "at": str(ctl()._walk_pos.snappedf(0.1)), "acts": str(ctl().walk_info.get("acts", [])).left(300)})
				await shot("dv_go_%d" % k)
				key(KEY_W, true)
				await wait(1.0)
				key(KEY_W, false)
				await wait(0.3)
			var o0 := now_s()
			qa("dv", {"in": "out", "eva": me().get("eva", false)})
			var go := func() -> void: await _eva_home(40.0)
			go.call()
			await run.call("outside", 40.0, [0.5, 2.0, 4.0, 8.0], func() -> bool: return not me().get("eva", false))
			qa("dv", {"in": "outside", "secs": snappedf(now_s() - o0, 0.1), "dead": me().get("dead", 0.0), "walk": me().get("walk", 0), "at": str(my_tile()), "home": (load("res://scripts/interior/way_round.gd") as GDScript).leads_home(s, my_tile()) if int(me().get("walk", 0)) == s.ship_id else false})
			await run.call("back", 4.0, [2.0], never)
			st.me = true
			st.dry = false


func _dv_cut(s: Node, seat: String) -> void:
	var mine: int = Interior.seat_part(s, seat)
	s.lost.resize(s.types.size())
	for i in s.types.size():
		if i != mine and not s.types[i] in Defs.BRAINS and Defs.family(s.types[i]) != "reactor" and s.cells_of(i).any(func(c): return [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)].any(func(d): return s.cell_owner.get(c + d, -1) == mine)):
			s.hp[i] = 0.0
			s.ghost[i] = 1
			s.lost[i] = 1


## SHIFT held on the way to the gate while a Ranger comes from 4.5 km down to 350 m
## and fights: the key row, HOLD SPACE, and the YOU plate while a thruster breaks.
func scene_approach() -> void:
	get_window().size = Vector2i(1280, 720)
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = arena.galaxy.system(home).jumps.values()[0] * 0.9
	var s = await scene_ship("Ranger", home, at, at * 0.5)
	stock_ship(s)
	var o: Node = arena.ships[arena.spawn_design(1 - int(me().team), "Ranger", s.global_position + Vector3(4500, 900, 0), 0.0, 0, DesignLib.get_design("Ranger"), home)]
	stock_ship(o)
	_foe_people(o, s)
	var gap := 4600.0
	var marks := [4400.0, 3400.0, 2450.0, 1900.0, 1450.0, 1000.0, 700.0, 450.0, 351.0]
	var t0 := now_s()
	var broke := -1.0
	var after := [0.2, 0.8, 2.0, 5.0]
	key(KEY_W, true)
	key(KEY_SHIFT, true)
	var line := 0.0
	while now_s() - t0 < 75.0 and is_instance_valid(s) and s.alive and is_instance_valid(o) and o.alive:
		await get_tree().physics_frame
		var t := now_s() - t0
		gap = maxf(350.0, gap - 130.0 * get_physics_process_delta_time())
		if gap > 350.0:
			var d: Vector3 = (o.global_position - s.global_position).normalized()
			o.global_position = s.global_position + d * gap
			o.velocity = s.velocity - d * 130.0
		if t > line:
			line = t + 2.0
			qa("ap", {"t": roundi(t), "gap": roundi(gap), "mps": roundi(s.velocity.length()), "cruise": s.cruise_state, "boost": s.shift_boost, "why": str(ShipSystems._fight_why(s, arena)).left(60), "words": _screen_words().filter(func(w): return w.length() > 5).slice(0, 14)})
		if not marks.is_empty() and gap < marks[0]:
			await shot("ap_%d" % marks[0])
			marks.pop_front()
		if marks.is_empty() and broke < 0.0:
			await wait(2.0)
			await shot("ap_before_thruster")
			broke = now_s()
			for i in s.types.size():
				if Defs.family(s.types[i]) == "thruster" and s.hp[i] > 0.0:
					s.damage_module(i, s.hp[i] + 1.0, 0.0, arena)
					break
		if broke > 0.0 and not after.is_empty() and now_s() - broke > after[0]:
			await shot("ap_thruster_%d" % roundi(after[0] * 10))
			after.pop_front()
		if broke > 0.0 and after.is_empty():
			break
	key(KEY_W, false)
	key(KEY_SHIFT, false)


## On foot in an enemy Ranger, once with a player of theirs aboard (a gunner in his
## seat, far from me) and once empty: may anything on my screen differ?
func scene_boardhush() -> void:
	get_window().size = Vector2i(1280, 720)
	var home: int = _base_of(int(me().team)).system
	var at: Vector3 = arena.galaxy.system(home).jumps.values()[0] * 0.9
	var s = await scene_ship("Ranger", home, at, at * 0.5)
	var o: Node = arena.ships[arena.spawn_design(1 - int(me().team), "Vanguard", s.global_position + Vector3(150, 0, 0), 0.0, 0, DesignLib.get_design("Vanguard"), home)]
	o.set_meta("bots_gone", true)
	stock_ship(o)
	var pid: int = multiplayer.get_unique_id()
	var gun: String = o.seats().filter(func(x): return str(x).begins_with("gun"))[0]
	var gt: Vector3i = Interior.seat_tile(o, gun)
	var far: Array = Interior.reachable(o, gt).keys().filter(func(t): return Interior.walkable(o, t))
	far.sort_custom(func(a, b): return Vector3(a - gt).length() > Vector3(b - gt).length())
	var seen := {}
	for who in ["empty", "player", "empty2", "player2"]:
		if who.begins_with("player"):
			Net.players[960] = "Rita"
			arena.crew[960] = {"team": int(o.team), "ship": o.ship_id, "seat": gun, "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		else:
			arena.crew.erase(960)
		arena.crew[pid].merge({"ship": 0, "seat": "", "walk": o.ship_id, "dead": 0.0, "hp": Defs.CREW_HP}, true)
		arena._sync_crew.rpc(arena.crew)
		await wait(0.5)
		ctl().teleport(Interior.tile_center(far[0]))
		var words := {}
		var t0 := now_s()
		var pics := [2.0, 6.0]
		while now_s() - t0 < 9.0:
			await get_tree().process_frame
			arena.crew[pid]["hp"] = Defs.CREW_HP
			for w: String in _screen_words() + ctl().walk_info.get("acts", []).map(func(r): return "%s %s" % [r[0], r[1]]) + [str(ctl()._crew_overlay.job_said)]:
				words[RegEx.create_from_string("[0-9.]+").sub(w, "x", true)] = true
			if not pics.is_empty() and now_s() - t0 > pics[0]:
				await shot("hush_%s_%d" % [who, pics.pop_front()])
		seen[who] = words.keys()
		qa("hush", {"who": who, "words": words.keys()})
	qa("hush", {"only_with_player": seen.player.filter(func(w): return not w in seen.empty and not w in seen.empty2), "only_empty": seen.empty.filter(func(w): return not w in seen.player and not w in seen.player2)})


## Dart and a fresh Ranger side by side at my dock, an enemy Ranger shoots at us: from
## the one into the other by the shipyard's own page. --qa-legs=over (to the end),
## off (I walk away), far (from open space), boarder (one of theirs aboard mine).
func scene_dockswap() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var ec = arena.economy
	var pid: int = multiplayer.get_unique_id()
	var hb: Node = _base_of(int(me().team))
	var home: int = int(ec.sys_of(hb))
	ctl().said.connect(func(t): qa("said", {"text": str(t).replace("\n", " / ")}))
	for leg in _qa_opt("legs", "over,off,far,boarder").split(","):
		var from: Vector3 = Vector3(-60, hb.radius + 45.0, 0) if leg != "far" else Vector3(0, hb.radius + 2600.0, 0)
		var s = await scene_ship("Dart", home, gx.local_of(hb.global_position) + from, Vector3.ZERO)
		stock_ship(s)
		var two: Node = arena.ships[arena.spawn_design(int(me().team), "Ranger", hb.global_position + Vector3(70, hb.radius + 45.0, 0), 0.0, 0, DesignLib.get_design("Ranger"), home)]
		stock_ship(two)
		await wait(3.0)
		var foe: Node = arena.ships[arena.spawn_design(1 - int(me().team), "Ranger", s.global_position + Vector3(0, 90, 260), 0.0, 2, DesignLib.get_design("Ranger"), home)]
		stock_ship(foe)
		_foe_people(foe, s)
		if leg == "boarder":
			arena.crew[970] = {"team": 1 - int(s.team), "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}, "bot": [0, ""], "name": "Red"}
			arena.avatar_pos[970] = [s.ship_id, Interior.tile_center(Interior.tiles(s).keys()[0]), 0.0]
			arena._sync_crew.rpc(arena.crew)
		var keep := func() -> void:
			for o in [s, two, foe]:
				if is_instance_valid(o) and o.alive:
					for i in o.hp.size():
						if not o.part_gone(i):
							o.hp[i] = o.max_hp[i]
			if is_instance_valid(foe) and is_instance_valid(s) and arena.match_rules._bot_state.has(foe.ship_id):
				arena.match_rules._bot_state[foe.ship_id].merge({"goal": "raid", "dest": s.global_position, "base": s.ship_id, "at": 1e9}, true)
		get_tree().physics_frame.connect(keep)
		await wait(5.0)
		await shot("ds_%s_helm" % leg)
		qa("ds", {"leg": leg, "docked": ec.docked_base(s) != null, "fights": me().get("fights", []), "words": _screen_words().slice(0, 14)})
		await tap(KEY_Y)
		await wait(1.5)
		await shot("ds_%s_yard" % leg)
		var y := _yard_panel()
		if y == null:
			qa("ds", {"leg": leg, "yard": "does not open", "notice": ctl()._notice.text})
		else:
			var sid: int = two.ship_id
			qa("ds", {"leg": leg, "take_said": y.take_said, "fly_said": y.fly_said if "fly_said" in y else "", "dock_ids": y._dock_ids if "_dock_ids" in y else ""})
			var hit = null
			for h in y._hits:
				if h[1] is Callable and sid in (h[1] as Callable).get_bound_arguments():
					hit = h[0]
					break
			if hit == null:
				qa("ds", {"leg": leg, "row": "no row for the Ranger"})
			else:
				await _click_at(y, hit)
			var t0 := now_s()
			var last := ""
			var pics := [1.0, 5.0, 9.0, 13.0]
			var walked := false
			while now_s() - t0 < 16.0:
				await get_tree().physics_frame
				var now := "%s ship %s walk %s over %s" % [me().get("seat", ""), arena.ships[me().ship].display_name() if arena.ships.has(int(me().get("ship", 0))) else "-", arena.ships[me().walk].display_name() if arena.ships.has(int(me().get("walk", 0))) else "-", str(me().get("over", "")).left(60)]
				if now != last:
					last = now
					qa("ds", {"leg": leg, "s": snappedf(now_s() - t0, 0.1), "am": now, "notice": ctl()._notice.text if ctl()._notice.modulate.a > 0.5 else "", "yard_open": y.visible})
				if not pics.is_empty() and now_s() - t0 > pics[0]:
					await shot("ds_%s_%d" % [leg, pics.pop_front()])
					qa("ds", {"leg": leg, "s": snappedf(now_s() - t0, 0.1), "words": _screen_words().filter(func(w): return w.length() > 6).slice(0, 12), "acts": str(ctl().walk_info.get("acts", [])).left(250), "job": ctl()._crew_overlay.job_said})
				if leg == "off" and not walked and now_s() - t0 > 4.0 and int(me().get("walk", 0)) == hb.ship_id:
					walked = true
					if y.visible:
						await tap(KEY_Y)
					key(KEY_W, true)
					await wait(1.5)
					key(KEY_W, false)
			if y.visible:
				await tap(KEY_Y)
		get_tree().physics_frame.disconnect(keep)
		arena.crew.erase(970)
		for o in [foe, two]:
			if is_instance_valid(o) and int(me().get("ship", 0)) != o.ship_id:
				arena.ships.erase(o.ship_id)
				o.alive = false
				o.queue_free()
		await wait(12.0)


## Hired crewmates seen in play: three aboard my Vanguard, I walk past them; then one
## dies; then aboard an enemy ship with a paid crew.
func scene_mates() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var home: int = int(arena.economy.sys_of(_base_of(int(me().team))))
	var at: Vector3 = gx.system(home).jumps.values()[0] * 0.9
	var s = await scene_ship("Vanguard", home, at, at * 0.5)
	stock_ship(s)
	s.crew_drones = 3
	await wait(0.3)
	for g in range(3):
		qa("mates", {"give": CrewDrones.give(arena, s, g, "gun%d" % (g + 1))})
	await tap(Keybinds.key("man"))
	await wait(1.5)
	await shot("mates_up")
	for g in (["gun1", "gun2", "gun3"] if _qa_opt("legs", "") != "foe" else []):
		var t: Vector3i = Interior.seat_tile(s, g)
		var near: Array = Interior.reachable(s, my_tile()).keys().filter(func(q): return q.y == t.y and Vector3(q - t).length() in [1.0, 2.0] and Interior.walkable(s, q))
		if near.is_empty():
			continue
		if _qa_opt("legs", "") == "die":   # right beside it, no walk
			ctl().teleport(Interior.tile_center(near[-1]))
			await wait(0.5)
		else:
			await walk_to(near[-1], 30.0, "mates")
		var d: Vector3 = Interior.tile_center(t) - ctl()._walk_pos
		ctl()._walk_yaw = atan2(-d.x, -d.z)
		await wait(1.0)
		await shot("mates_%s" % g)
		qa("mates", {"at": g, "words": _screen_words().filter(func(w): return w.length() > 5), "acts": str(ctl().walk_info.get("acts", [])).left(200)})
	if _qa_opt("legs", "") == "die":
		var tw0 := now_s()
		while not "gun3" in Array(s.hand_seats) and now_s() - tw0 < 25.0:
			await wait(0.5)
		var near3: Array = Interior.reachable(s, my_tile()).keys().filter(func(q): return q.y == Interior.seat_tile(s, "gun3").y and Vector3(q - Interior.seat_tile(s, "gun3")).length() == 1.0 and Interior.walkable(s, q))
		ctl().teleport(Interior.tile_center(near3[0]))
		await wait(1.0)
		await shot("mates_before")
		arena.hurt_drone(s, "gun3", 9999.0)
		for k in 6:
			await wait(0.2 if k < 3 else 0.6)
			await shot("mates_die_%d" % k)
			qa("mates", {"k": k, "jobs": s.crew_jobs, "words": _screen_words().slice(0, 8)})
			await wait(1.0)
		s.fires = {Interior.seat_tile(s, "gun3"): 1.0}
		await wait(3.0)
		await shot("mates_fire")
		return
	var o: Node = arena.ships[arena.spawn_design(1 - int(me().team), "Vanguard", s.global_position + Vector3(150, 0, 0), 0.0, 3, DesignLib.get_design("Vanguard"), home)]
	stock_ship(o)
	o.crew_drones = 3
	var tw := now_s()
	while o.crew_jobs.size() < 3 and now_s() - tw < 8.0:
		await wait(0.3)
	qa("mates", {"foe_jobs": o.crew_jobs, "drones": o.crew_drones})
	for g in range(3):
		qa("mates", {"foe_give": CrewDrones.give(arena, o, g, "gun%d" % (g + 1))})
	await wait(12.0)
	qa("mates", {"foe_at": o.hand_seats, "jobs": o.crew_jobs})
	var pid: int = multiplayer.get_unique_id()
	var gt: Vector3i = Interior.seat_tile(o, "gun1")
	var spots: Array = Interior.reachable(o, gt).keys().filter(func(q): return q.y == gt.y and Vector3(q - gt).length() in [2.0, 3.0] and Interior.walkable(o, q))
	arena.crew[pid].merge({"ship": 0, "seat": "", "walk": o.ship_id, "dead": 0.0, "hp": Defs.CREW_HP}, true)
	arena._sync_crew.rpc(arena.crew)
	await wait(0.5)
	ctl().teleport(Interior.tile_center(spots[-1]))
	var d2: Vector3 = Interior.tile_center(gt) - Interior.tile_center(spots[-1])
	ctl()._walk_yaw = atan2(-d2.x, -d2.z)
	for k in 9:
		await wait(1.0)
		qa("mates", {"k": k, "foe_hp": o.crew_hp, "me": me().get("hp", -1), "words": _screen_words().slice(0, 8), "acts": str(ctl().walk_info.get("acts", [])).left(200)})
		await shot("mates_enemy_%d" % k)
		if k in [1, 2, 3, 4]:
			for n in 6:
				ctl()._walk_yaw = atan2(-d2.x, -d2.z)
				await click(MOUSE_BUTTON_LEFT)
				await wait(0.35)


## The three contracts of the Exchange by hand: read the page, load, fly in, get paid.
## --qa-legs=deliver,bounty,survey
func scene_contracts() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var m = arena.economy.merchants
	var st: Dictionary = m.stations[0]
	var sys: int = st.sys
	var team: int = int(me().team)
	ctl().said.connect(func(t): qa("said", {"text": str(t).replace("\n", " / ")}))
	qa("ct", {"board": st.quests.map(func(q): return [q.kind, q.text, q.reward]), "home_sys": arena.economy.sys_of(_base_of(team)), "at": sys, "dict": str(st).left(700)})
	for leg in _qa_opt("legs", "deliver,bounty,survey").split(","):
		var q: Dictionary = {}
		for k in 60:
			var fit: Array = st.quests.filter(func(o): return o.kind == leg)
			if not fit.is_empty():
				q = fit[0]
				break
			while st.quests.size() > 1:
				st.quests.pop_back()
			st.quests.append(m._new_quest(0, arena.economy.time))
		if q.is_empty():
			qa("ct", {"leg": leg, "none": true})
			continue
		var pos: Vector3 = _station_spot(st)
		var from: Vector3 = pos + Vector3(0, 60, 2600.0 if leg != "bounty" else 500.0)
		var to: int = sys if leg != "survey" else int(q.sys)
		var s: Node
		if leg == "survey":
			s = await scene_ship("Ranger", to, gx.system(to).jumps.values()[0] * 0.9, Vector3.ZERO)
		else:
			s = await scene_ship("Ranger", sys, from, pos)
		stock_ship(s)
		var bank0: float = m.team_scrip(team)
		if leg == "deliver":
			for j in 6:
				Storage.current.put(s, q.item, q.n - Storage.current.count(s, q.item))
			qa("ct", {"leg": leg, "text": q.text, "reward": q.reward, "aboard": Storage.current.count(s, q.item)})
		await wait(1.0)
		await tap(KEY_M)
		await wait(1.0)
		await shot("ct_%s_map" % leg)
		await tap(KEY_M)
		await wait(0.3)
		await tap(KEY_M)
		await wait(0.6)
		await shot("ct_%s_start" % leg)
		var t0 := now_s()
		var pics := 0
		while now_s() - t0 < (150.0 if leg != "bounty" else 420.0) and q in st.quests and is_instance_valid(s) and s.alive:
			var goal: Vector3 = gx.to_world(sys, pos)
			var foe: Node = null
			if leg == "bounty":
				for id in arena.ships:
					var o = arena.ships[id]
					if o.alive and arena.get_node("Pirates")._info.has(id) and arena.economy.sys_of(o) == sys and (foe == null or o.global_position.distance_to(s.global_position) < foe.global_position.distance_to(s.global_position)):
						foe = o
				if foe == null and Engine.get_physics_frames() % 60 == 0:   # they flew on: STAGED, a lone one comes by
					qa("ct_pirate", {"staged": arena.get_node("Pirates").spawn_lone(sys, s.global_position + Vector3(0, 60, 1300))})
				if foe != null:
					goal = foe.global_position
					if not _m_threats(1500.0).is_empty():
						for k in [KEY_W, KEY_S]:
							key(k, false)
						cruise_off()
						await _m_fight(60.0)
						continue
			if leg != "survey":
				cruise_toward(goal)
				var d: float = s.global_position.distance_to(goal)
				key(KEY_W, d > (240.0 if leg == "deliver" else 300.0))
				key(KEY_S, d < 180.0)
				if foe != null and d < 700.0:
					if Engine.get_physics_frames() % 8 == 0:
						await click(MOUSE_BUTTON_LEFT)
			await get_tree().physics_frame
			if now_s() - t0 > 8.0 * (pics + 1) and pics < 2:
				pics += 1
				await shot("ct_%s_way%d" % [leg, pics])
		for k in [KEY_W, KEY_S]:
			key(k, false)
		qa("ct", {"leg": leg, "done": not q in st.quests, "s": snappedf(now_s() - t0, 0.1), "paid": m.team_scrip(team) - bank0, "reward": q.reward, "words": _screen_words().slice(0, 14)})
		await wait(0.6)
		await shot("ct_%s_paid" % leg)
		await wait(2.0)
		qa("ct", {"leg": leg, "words2": _screen_words().slice(0, 14)})


func _station_spot(st: Dictionary) -> Vector3:
	return arena.galaxy.local_of(st.pos)


## Growing a ship at the dock while other things happen there. --qa-legs=
## print (a Wayfarer printed by hand beside it), short (the same, half the metal),
## pal (a second person changes their own Dart, then calls mine off), raid (two Rangers
## come during the work and I shoot from the helm).
func scene_growbeside() -> void:
	get_window().size = Vector2i(1280, 720)
	ctl().said.connect(func(t): qa("said", {"leg": _rs_tag, "text": str(t).replace("\n", " / ")}))
	var ec = arena.economy
	var gx = arena.galaxy
	var team: int = int(me().team)
	var y: Node = ec.yard_of(team)
	var R = load("res://scripts/economy/refit_yard.gd")
	for tag in _qa_opt("legs", "print,short,pal,raid").split(","):
		_rs_tag = tag
		_rs_seen = {}
		ec.prints.clear()
		ec.set_materials(y, {"ferrite": 2500.0 if tag != "short" else 420.0, "volatiles": 700.0 if tag != "short" else 110.0})
		var up: Vector3 = Vector3(0, y.radius + 45.0, 0)
		var s = await scene_ship("Ranger" if not tag.begins_with("raid") else "Dart", int(ec.sys_of(y)), gx.local_of(y.global_position) + up, Vector3.ZERO)
		stock_ship(s)
		var id: int = s.ship_id
		await wait(2.0)
		var before: Array = arena.ships.keys()
		var why: String = "" if tag == "raidstill" else R.call("order", ec, multiplayer.get_unique_id(), id, _gb_more(s.design) if tag != "raid" else DesignLib.get_design("Wayfarer").duplicate(true))
		qa("gb", {"leg": tag, "ordered": why if why != "" else "yes"})
		var two := 0
		if tag in ["print", "short"]:
			await _m_yard("Wayfarer")
		if tag == "pal":
			var d: Node = arena.ships[arena.spawn_design(team, "Dart", y.global_position + up + Vector3(70, 0, 0), 0.0, 0, DesignLib.get_design("Dart"), int(s.system))]
			stock_ship(d)
			two = d.ship_id
			Net.players[960] = "Rita"
			arena.crew[960] = {"team": team, "ship": two, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}, "name": "Rita"}
			arena._sync_crew.rpc(arena.crew)
			await wait(1.5)
			qa("gb", {"leg": tag, "Rita_orders": R.call("order", ec, 960, two, DesignLib.get_design("Wayfarer").duplicate(true)), "Rita_same_ship": R.call("order", ec, 960, id, _gb_more(arena.ships[id].design))})
		var foes := []
		var t0 := now_s()
		var last := -9.0
		var close := 9999.0
		var was := ""
		var pics := 0
		var called := false
		var lost := false
		while now_s() - t0 < 170.0:
			await get_tree().physics_frame
			s = arena.ships.get(id)
			if s == null or not is_instance_valid(s) or not s.alive:
				lost = true
				break
			for o in arena.ships.values():
				if o != s and is_instance_valid(o) and o.alive and o.team == team and not ec.is_base(o) and not before.has(o.ship_id):
					close = minf(close, o.global_position.distance_to(s.global_position) - o.radius - s.radius)
			var planned: int = Array(s.ghost).count(1) + Array(s.ghost).count(true)
			if tag.begins_with("raid") and foes.is_empty() and (planned > 0 or tag == "raidstill"):
				for k in 2:
					var f: Node = arena.ships[arena.spawn_design(1 - team, "Ranger", s.global_position + Vector3(-60 + 120 * k, 120, 650), 0.0, 2, DesignLib.get_design("Ranger"), int(s.system))]
					stock_ship(f)
					_foe_people(f, s)
					foes.append(f)
				if not ctl().pilot_locked():
					await click(MOUSE_BUTTON_RIGHT)
			for f in foes:
				if is_instance_valid(f) and f.alive and arena.match_rules._bot_state.has(f.ship_id):
					arena.match_rules._bot_state[f.ship_id].merge({"goal": "raid", "dest": s.global_position, "base": id, "at": 1e9}, true)
			if tag.begins_with("raid") and Engine.get_physics_frames() % 10 == 0 and not foes.is_empty() and str(me().get("seat", "")) == "helm":
				for f in foes:
					if is_instance_valid(f) and f.alive:
						steer_to(f.global_position)
						break
				await click(MOUSE_BUTTON_LEFT)
			if tag == "pal" and not called and now_s() - t0 > 14.0:
				called = true
				qa("gb", {"leg": tag, "Rita_calls_mine_off": R.call("call_off", ec, 960, id), "planned": planned})
			if now_s() - last > 1.0:
				last = now_s()
				_rs_words()
				var jobs: Array = ec.prints.map(func(j): return "%s%s" % [j.get("design", j.get("name", "?")) if j.get("design") is String else str(j.get("name", "?")), " refit" if j.has("refit") else ""])
				var now := "%s planned %d of %d hull %.1f" % [jobs, planned, s.types.size(), s.health_fraction()]
				if now != was:
					was = now
					qa("gb", {"leg": tag, "s": snappedf(now_s() - t0, 0.1), "now": now, "store": ec.team_refined(team), "foes": foes.map(func(f): return snappedf(f.health_fraction(), 0.1) if is_instance_valid(f) and f.alive else 0), "ships": arena.ships.values().filter(func(o): return o.team == team and o.alive).map(func(o): return "%s %.2f" % [o.display_name(), o.health_fraction()])})
				if pics < 5 and now_s() - t0 > 6.0 * pics + 3.0:
					pics += 1
					await shot("gb_%s_%d" % [tag, pics])
				if ec.prints.is_empty() and planned == 0 and tag != "raidstill" and now_s() - t0 > 12.0 and (foes.is_empty() or foes.all(func(f): return not is_instance_valid(f) or not f.alive) or now_s() - t0 > 90.0):
					break
		qa("gb", {"leg": tag, "END": "LOST" if lost else "alive", "s": snappedf(now_s() - t0, 0.1), "nearest_new_ship_gap_m": snappedf(close, 0.1), "my_seat": str(me().get("seat", "")), "prints_left": ec.prints.size(), "ship": s.display_name() if not lost else "", "of": s.types.size() if not lost else 0})
		await wait(3.0)
		qa("gb", {"leg": tag, "3 s later": ec.prints.size(), "store": ec.team_refined(team)})
		await shot("gb_%s_end" % tag)
		for f in foes:
			if is_instance_valid(f) and f.alive:
				arena.ships.erase(f.ship_id)
				f.alive = false
				f.queue_free()
		arena.crew.erase(960)
		for o in arena.ships.values():   # room for the next one
			if o.team == team and o.alive and not ec.is_base(o) and not o.ship_id == int(me().get("ship", 0)):
				o.global_position += Vector3(0, 6000, 0)
		await wait(2.0)


func _gb_more(design: Dictionary) -> Dictionary:
	var d: Dictionary = DesignLib.normalize(design.duplicate(true))
	var own := {}
	for c in d.cells:
		for p in DesignLib.covered(c):
			own[p] = true
	var n := 0
	for p: Vector3i in own.keys():
		var q := p + Vector3i(1, 0, 0)
		if n < 10 and p.y == 0 and not own.has(q) and p.x > 0:
			var c: Array = (d.cells[0] as Array).duplicate(true)
			c[0] = "cargo"
			c[1] = q.x
			c[2] = q.y
			c[3] = q.z
			d.cells.append(c)
			n += 1
	return d


## Sitting at the Outpost's roof guns (GUN 3), real mouse. --qa-legs=small (three Rangers
## raid), frig (a Vanguard held at 800 m, a part marked in the target window, then at
## 520 m), far (a Ranger held at 760 m, then 560). I aim ahead like a person.
func scene_roofseat() -> void:
	get_window().size = Vector2i(1280, 720)
	var team: int = int(me().team)
	var b := _base_of(team)
	ctl().said.connect(func(t): qa("said", {"text": str(t).replace("\n", " / ")}))
	var gun: String = _qa_opt("gun", "gun3")
	arena._put_in_seat(multiplayer.get_unique_id(), b.ship_id, gun)
	arena._sync_crew.rpc(arena.crew)
	await wait(2.0)
	await shot("roof_sit")
	for leg in _qa_opt("legs", "small,frig,far").split(","):
		_rs_seen = {}
		_rs_tag = leg
		var foes := []
		for k in (3 if leg == "small" else 1):
			var design := "Vanguard" if leg == "frig" else "Ranger"
			var f: Node = arena.ships[arena.spawn_design(1 - team, design, b.global_position + Vector3(-150 + 150 * k, 260, -1100 if leg == "small" else -800), 0.0, 5 if leg == "frig" else 2, DesignLib.get_design(design), int(b.system))]
			stock_ship(f)
			_foe_people(f, b)
			foes.append(f)
		var t0 := now_s()
		var line := "?"
		var pics := 0
		var hold := [800.0, 520.0] if leg == "frig" else [760.0, 560.0]
		var marked := false
		var hits := {}
		var v0: int = ctl()._volley
		var drawn := -1
		var ticks := 0
		var old := foes.map(func(f): return f.health_fraction())
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		var secs: float = 150.0 if leg == "small" else 60.0
		while now_s() - t0 < secs and b.alive and foes.any(func(f): return is_instance_valid(f) and f.alive):
			await get_tree().physics_frame
			var live: Array = foes.filter(func(f): return is_instance_valid(f) and f.alive)
			if live.is_empty():
				break
			for f in live:
				if leg == "small" and arena.match_rules._bot_state.has(f.ship_id):
					arena.match_rules._bot_state[f.ship_id].merge({"goal": "raid", "dest": b.global_position, "base": b.ship_id, "at": 1e9}, true)
				elif leg != "small":
					var d: float = hold[0] if now_s() - t0 < 16.0 else hold[1]
					var w: Vector3 = b.global_position + Vector3(sin(now_s() * 0.12) * 0.35, 0.33, -1.0).normalized() * d
					f.velocity = (w - f.global_position).limit_length(1.0) * 12.0 if f.global_position.distance_to(w) < 40.0 else Vector3.ZERO
					if f.global_position.distance_to(w) >= 40.0:
						f.global_position = w
			live.sort_custom(func(x, z): return x.global_position.distance_to(b.global_position) < z.global_position.distance_to(b.global_position))
			var foe: Node = live[0]
			if leg != "small" and not marked and now_s() - t0 > 6.0 and b.target_id == foe.ship_id:
				marked = true
				await _roof_mark(b, foe, leg)
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			if leg == "small" and not marked and now_s() - t0 > 40.0 and b.target_id != 0:
				marked = true
				await _roof_mark(b, arena.ships.get(b.target_id), leg)
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			var turret: Vector3 = ctl()._turret_pos(b, gun)
			var p: Vector3 = foe.global_position + foe.velocity * (turret.distance_to(foe.global_position) / 480.0)
			var ld: Vector3 = (b.global_basis.inverse() * (p - turret)).normalized()
			var dy := wrapf(atan2(-ld.x, -ld.z) - ctl()._aim_yaw, -PI, PI)
			var dp: float = asin(clampf(ld.y, -1.0, 1.0)) - ctl()._aim_pitch
			ticks += 1
			if Engine.get_process_frames() != drawn:
				drawn = Engine.get_process_frames()
				var e := InputEventMouseMotion.new()
				e.relative = Vector2(-dy / ctl().AIM_SENS, -dp / ctl().AIM_SENS).limit_length(8.0 * ticks)
				Input.parse_input_event(e)
				ticks = 0
			if absf(dy) + absf(dp) < 0.05 and b.seat_full_charge(gun) >= 0.99 and Engine.get_physics_frames() % 6 == 0:
				await click(MOUSE_BUTTON_LEFT)
			var gs := get_tree().root.find_children("*", "GunSight", true, false)
			var far := ""
			for n in get_tree().root.find_children("*", "", true, false):
				if n.get_script() != null and "far_said" in n:
					far = str(n.far_said) + "|" + str(n.arc_said)
					break
			var now := "%s | target %d m part %d" % [far, roundi(foe.global_position.distance_to(b.global_position) / 50.0) * 50, b.target_module]
			if now.get_slice("|", 0) + str(b.target_module) != line:
				line = now.get_slice("|", 0) + str(b.target_module)
				qa("roof", {"leg": leg, "s": snappedf(now_s() - t0, 0.1), "line": now, "target": b.target_id == foe.ship_id})
			_rs_words() if Engine.get_physics_frames() % 60 == 0 else null
			if pics < 9 and now_s() - t0 > pics * (secs / 9.0) + 4.0:
				pics += 1
				qa("roof", {"leg": leg, "s": snappedf(now_s() - t0, 0.1), "m": roundi(foe.global_position.distance_to(b.global_position)), "volleys": ctl()._volley - v0, "foes": foes.map(func(f): return snappedf(f.health_fraction(), 0.02) if is_instance_valid(f) and f.alive else 0), "marked_part_hp": snappedf(foe.hp[b.target_module], 1.0) if b.target_module >= 0 and b.target_id == foe.ship_id else -1, "part": foe.types[b.target_module] if b.target_module >= 0 and b.target_id == foe.ship_id else "", "off": snappedf(absf(dy) + absf(dp), 0.01), "base": snappedf(b.health_fraction(), 0.01), "seat": me().get("seat", "")})
				qa("roof_win", {"pov": Clarity.gun_pov, "informed": Clarity.informed, "tab": Input.is_key_pressed(KEY_TAB), "rect": str(ctl()._split._rects[1]), "low": ctl()._split._card_low, "vs": str(ctl()._split.get_viewport().get_visible_rect().size), "zoom": ctl().get("_zoom_held") if "_zoom_held" in ctl() else ""})
				await shot("roof_%s_%d" % [leg, pics])
		qa("roof", {"leg": leg, "END_s": snappedf(now_s() - t0, 0.1), "volleys": ctl()._volley - v0, "foes": foes.map(func(f): return snappedf(f.health_fraction(), 0.02) if is_instance_valid(f) and f.alive else 0), "base": snappedf(b.health_fraction(), 0.01)})
		for f in foes:
			if is_instance_valid(f) and f.alive:
				arena.ships.erase(f.ship_id)
				f.alive = false
				f.queue_free()
		await wait(3.0)


## Points at the target window with TAB held and clicks a part there, then the right button at the ship itself.
func _roof_mark(b: Node, foe: Node, leg: String) -> void:
	await tap(KEY_Z)   # the window view, where a gunner marks
	await wait(0.8)
	await shot("roof_%s_point" % leg)
	var said := []
	for k in 6:
		var rc: Rect2 = ctl()._split._rects[1]
		if rc.size.x < 10.0:
			break
		var at: Vector2 = rc.get_center() + Vector2([0, 14, -14, 24, -24, 0][k], [0, 6, -6, 0, 8, 14][k])
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		Input.warp_mouse(at)
		var m := InputEventMouseMotion.new()
		m.position = at
		m.global_position = at
		Input.parse_input_event(m)
		await wait(0.4)
		var over: int = ctl()._split.hover_tile
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.position = at
		e.global_position = at
		e.pressed = true
		Input.parse_input_event(e)
		await frames(2)
		var u := e.duplicate()
		u.pressed = false
		Input.parse_input_event(u)
		await wait(0.5)
		said.append([over, b.target_module])
		if over >= 0 and b.target_module == over:
			break
	qa("roof", {"leg": leg, "tries [under the cursor, marked]": said, "part": foe.types[b.target_module] if foe != null and b.target_module >= 0 else "", "card": str(ctl()._split._rects[1]), "words": _screen_words().slice(0, 25)})
	await shot("roof_%s_marked" % leg)
	await tap(KEY_Z)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await wait(0.4)
	qa("roof", {"leg": leg, "back in the gun view, mark": b.target_module})



## A docked Ranger under fire, I sit at its gun (--qa-legs=gun) or stand in the gun room
## (room). The dock's arm puts parts back meanwhile: what hurts me, how often?
func scene_dockarm() -> void:
	get_window().size = Vector2i(1280, 720)
	ctl().said.connect(func(t): qa("said", {"leg": _rs_tag, "text": str(t).replace("\n", " / ")}))
	var ec = arena.economy
	var team: int = int(me().team)
	var pid: int = multiplayer.get_unique_id()
	var y: Node = ec.yard_of(team)
	for tag in _qa_opt("legs", "gun,room").split(","):
		_rs_tag = tag
		ec.set_materials(y, {"ferrite": 2500.0, "volatiles": 700.0})
		var s = await scene_ship("Ranger", int(ec.sys_of(y)), arena.galaxy.local_of(y.global_position) + Vector3(0, y.radius + 45.0, 0), Vector3.ZERO)
		stock_ship(s)
		var seat: String = s.seats().filter(func(x): return str(x).begins_with("gun"))[0]
		if tag == "gun":
			arena._put_in_seat(pid, s.ship_id, seat)
		else:
			arena._put_on_foot(pid, s.ship_id, Interior.tile_center(Interior.nearest_walkable(s, Interior.seat_tile(s, seat))))
		arena._sync_crew.rpc(arena.crew)
		await wait(1.0)
		var f: Node = arena.ships[arena.spawn_design(1 - team, "Ranger", s.global_position + Vector3(0, 90, 330), 0.0, 2, DesignLib.get_design("Ranger"), int(s.system))]
		stock_ship(f)
		_foe_people(f, s)
		var t0 := now_s()
		var hp := 100.0
		var broke := {}
		var stood := {}
		var hurts := []
		var core: Array = range(s.types.size()).filter(func(i): return s.types[i] in Defs.BRAINS or Defs.family(s.types[i]) == "reactor")
		var over := "still alive"
		while now_s() - t0 < 90.0:
			await get_tree().physics_frame
			if not is_instance_valid(s) or not s.alive:
				over = "ship lost"
				break
			for i in core:   # only the rooms count, the ship itself stays
				s.hp[i] = s.max_hp[i]
			for i in f.hp.size():
				f.hp[i] = f.max_hp[i]
			if arena.match_rules._bot_state.has(f.ship_id):
				arena.match_rules._bot_state[f.ship_id].merge({"goal": "raid", "dest": s.global_position, "base": s.ship_id, "at": 1e9}, true)
			for i in s.types.size():
				var up: bool = s.hp[i] > 0.0 and not s.part_gone(i)
				if not up and stood.get(i, true):
					broke[i] = broke.get(i, 0) + 1
				stood[i] = up
			var h: float = float(me().get("hp", 0.0))
			if h < hp - 0.5:
				hurts.append([snappedf(now_s() - t0, 0.1), roundi(hp - h)])
			hp = h
			if float(me().get("dead", 0.0)) > 0.0:
				over = "I died: %s" % str(me().get("why", ""))
				break
		qa("arm", {"leg": tag, "over": over, "s": snappedf(now_s() - t0, 0.1), "hurts": hurts.slice(0, 30), "broke_twice_or_more": broke.values().filter(func(n): return n > 1).size(), "most": broke.values().max() if not broke.is_empty() else 0, "hp": hp, "my_room_broke": broke.get(Interior.seat_part(s, seat), 0) if is_instance_valid(s) else -1})
		arena.ships.erase(f.ship_id)
		f.alive = false
		f.queue_free()
		if is_instance_valid(s) and s.alive:
			s.global_position += Vector3(0, 6000, 0)
		await wait(35.0 if float(me().get("dead", 0.0)) > 0.0 else 3.0)


## Builder's late mends of v0.23 at the dock. --qa-legs=rockets (a Vanguard with 24
## rockets becomes a Citadel while the store has no room for a rocket), fitit (in a
## Vanguard: Y, the Wayfarer's card, EDIT THIS DESIGN, then FIT IT, Stay, FIT IT, Fit it).
func scene_dockmend() -> void:
	get_window().size = Vector2i(1280, 720)
	ctl().said.connect(func(t): qa("said", {"leg": _rs_tag, "text": str(t).replace("\n", " / ")}))
	var ec = arena.economy
	var gx = arena.galaxy
	var team: int = int(me().team)
	var y: Node = ec.yard_of(team)
	var R = load("res://scripts/economy/refit_yard.gd")
	var st = Storage.current
	for tag in _qa_opt("legs", "rockets,fitit").split(","):
		_rs_tag = tag
		_rs_seen = {}
		ec.prints.clear()
		var s = await scene_ship("Ranger" if tag.begins_with("short") else "Vanguard", int(ec.sys_of(y)), gx.local_of(y.global_position) + Vector3(0, y.radius + 45.0, 0), Vector3.ZERO)
		var id: int = s.ship_id
		await wait(2.0)
		if tag == "rockets":
			for k in st.store(id).keys():
				st.take(s, k, 1.0e9)
			st.put(s, "rocket", 24.0)
			ec.clear_materials(y)
			for k in st.store(y.ship_id).keys():
				st.take(y, k, 1.0e9)
			var had: float = st.count(s, "rocket")
			var full := func():
				for k in ["ferrite", "volatiles", "shell"] + Items.ORDER:
					if not k in ["rocket", "core"]:
						st.put(y, k, 1.0e9)
			full.call()
			var why: String = R.call("order", ec, multiplayer.get_unique_id(), id, DesignLib.get_design("Citadel").duplicate(true))
			if not ec.prints.is_empty():
				ec.prints[0].aside = R.call("quote", ec, s, DesignLib.get_design("Citadel").duplicate(true)).cost   # paid already: the store stays full
			qa("dm", {"leg": tag, "ordered": why if why != "" else "yes", "rockets_aboard": had, "store": ec.team_refined(team)})
			var t0 := now_s()
			var was := ""
			var rk := 0.0
			var hold0 := ""
			var pics := 0
			while now_s() - t0 < 400.0 and not ec.prints.is_empty():
				await get_tree().physics_frame
				var oo = arena.ships.get(id)
				var hold := "%s in %s" % [st.store(id), st.zones(oo).map(func(z): return z.squares)] if oo != null else ""
				if oo != null and st.count(oo, "rocket") < rk - 0.01:
					qa("dm", {"leg": tag, "FEWER_ROCKETS": [rk, st.count(oo, "rocket")], "before": hold0, "now": hold})
				if oo != null:
					rk = st.count(oo, "rocket")
					hold0 = hold
				if Engine.get_physics_frames() % 60 != 0:
					continue
				full.call()   # a team that mines: whatever the yard takes comes in again
				_rs_words()
				if ec.prints.is_empty():
					break
				var j: Dictionary = ec.prints[0]
				var o = arena.ships.get(id)
				var now := "%s | %s | held %s | aboard %.0f in guns %s | store %.0f | owed %s" % [j.wait, j.short, j.get("held", {}), st.count(o, "rocket"), _dm_guns(o), st.count(y, "rocket"), ec.get("held_owed")]
				if now != was:
					was = now
					qa("dm", {"leg": tag, "s": snappedf(now_s() - t0, 0.1), "job": now})
				if pics < 2 and now_s() - t0 > 6.0 + 20.0 * pics:
					pics += 1
					await shot("dm_rockets_%d" % pics)
			s = arena.ships.get(id)
			qa("dm", {"leg": tag, "END": "changed" if ec.prints.is_empty() else "STILL WAITS", "s": snappedf(now_s() - t0, 0.1), "ship": s.display_name() if s != null else "gone", "rockets_aboard": st.count(s, "rocket") if s != null else -1, "in_guns": _dm_guns(s) if s != null else "", "in_store": st.count(y, "rocket"), "owed": ec.get("held_owed")})
			continue
		var want := "Vanguard" if tag.begins_with("short") else "Wayfarer"
		ec.set_materials(y, {"ferrite": 700.0, "volatiles": 60.0} if tag.begins_with("short") else {"ferrite": 3000.0, "volatiles": 900.0})
		await tap(KEY_Y)
		await wait(1.0)
		var p := _yard_panel()
		if p == null:
			issue("Y opens no shipyard")
			return
		for cat in p.CATEGORY_ORDER:
			if want in p._designs(cat):
				p.category = cat
				p.selected = want
				p._user_picked = true
				break
		await wait(0.6)
		await shot("dm_card")
		var hit := false
		for h in p._hits:
			if is_equal_approx((h[0] as Rect2).size.y, 25.0) and (h[0] as Rect2).position.y > 300.0:
				await _click_at(p, h[0])
				hit = true
				break
		await wait(2.0)
		var mb = arena.get_node_or_null("MatchBuilder")
		if mb == null or not hit:
			qa("dm", {"leg": tag, "no_builder": true, "clicked": hit, "rects": p._hits.map(func(h): return str(h[0]))})
			return
		var bar = mb.builder.refit_bar
		await shot("dm_builder")
		qa("dm", {"leg": tag, "drawing": str(mb.builder.design_name), "fit": str(bar.btn.text), "disabled": bar.btn.disabled, "print": str(mb.builder._test_btn.text), "said": str(bar.words.text)})
		for go in {"short": ["stay", "now"], "shortall": ["all"]}.get(tag, ["stay", "fly"]):
			await _click_at(bar.btn, Rect2(Vector2.ZERO, bar.btn.size))
			await wait(1.0)
			await shot("dm_ask_" + go)
			var box = mb.builder._fly_box()
			qa("dm", {"leg": tag, "asks": box.visible, "text": str(box.text).replace("\n", " / "), "prints": ec.prints.size()})
			if not box.visible:
				break
			var bt: Button = box.buttons[go]
			await _click_at(bt, Rect2(Vector2.ZERO, bt.size))
			await wait(1.5)
			s = arena.ships.get(id)
			qa("dm", {"leg": tag, "answer": go, "prints": ec.prints.size(), "ship": s.display_name(), "parts": s.types.size()})
			await shot("dm_after_" + go)
		if tag.begins_with("short"):
			for step in 6:
				await wait(10.0)
				s = arena.ships.get(id)
				var j: Dictionary = {} if ec.prints.is_empty() else ec.prints[0]
				qa("dm", {"leg": tag, "step": step, "words": str(bar.words.text), "fit": str(bar.btn.text), "wait": j.get("wait"), "short": j.get("short"), "left": j.get("left"), "swapped": j.get("swapped"), "ship": s.display_name(), "parts": s.types.size(), "ghosts": Array(s.ghost).count(1), "store": ec.team_refined(team)})
				await shot("dm_%s_%d" % [tag, step])
				if step == 2:
					await tap(KEY_F10)   # out of the builder: what the pilot sees
				if step >= 3:   # goods come in, as much as the store takes
					st.put(y, "ferrite", 900.0)
					st.put(y, "volatiles", 400.0)
			_rs_words()


func _dm_guns(s: Node) -> String:
	var out := []
	for i in s.types.size():
		if str(Defs.MODULES[s.types[i]].get("weapon", "")).contains("rocket") or str(s.types[i]).contains("rocket") or str(s.types[i]).contains("missile"):
			out.append("%s %s" % [s.types[i], s.store[i] if "store" in s and i < s.store.size() else "?"])
	return str(out)


## I am the last of my team (STAGED: our Outpost is gone at 60 s): my ship stands still far
## out in a system that is not theirs. Do the bots of the other team look for it, find it,
## end the match? Needs --bot-teams. --qa-hide=SYS
func scene_lastship() -> void:
	get_window().size = Vector2i(1280, 720)
	ctl().said.connect(func(t): qa("said", {"text": str(t).replace("\n", " / ")}))
	var team: int = int(me().team)
	var r = arena.match_rules
	var gx = arena.galaxy
	var ec = arena.economy
	await wait(60.0)
	var b := _base_of(team)
	var sys := int(_qa_opt("hide", "-1"))
	if sys < 0:
		for k in gx.data.systems.size():
			if k != int(b.system) and k != int(_base_of(1 - team).system) and not gx.no_entry(k):
				sys = k
	for o in arena.ships.values():   # everything else we had is gone
		if o.team == team and o.alive and o != b and o.ship_id != int(me().ship):
			o.alive = false
			arena.ships.erase(o.ship_id)
			o.queue_free()
	var s = await scene_ship("Mosquito", sys, gx.system(sys).jumps.values()[0].rotated(Vector3.UP, 2.0) * 0.7, Vector3.ZERO)
	stock_ship(s)
	for i in b.types.size():
		b.set_module_hp(i, 0.0)
	b._check_destroyed(arena)
	if _qa_opt("purse", "") != "":
		ec.merchants.add_scrip(1 - team, float(_qa_opt("purse", "")))
	await wait(5.0)
	qa("ls", {"base_alive": is_instance_valid(b) and b.alive, "out": r.out, "hidden_in": gx.system(sys).name, "beaten": r._beaten(1 - team), "teams": arena.team_count()})
	var last := -99.0
	while now_s() < qa_secs and int(r.winner) == -2:
		await get_tree().physics_frame
		if now_s() - last < 30.0:
			continue
		last = now_s()
		s = ship()
		var near := 1e9
		var there := 0
		var foes := []
		for o in arena.ships.values():
			if o.alive and o.team == 1 - team and not ec.is_base(o):
				foes.append(o.display_name())
				if s != null and gx.ship_system(o) == gx.ship_system(s):
					there += 1
					near = minf(near, o.global_position.distance_to(s.global_position))
		qa("ls", {"min": snappedf(now_s() / 60.0, 0.1), "me": snappedf(s.health_fraction(), 0.01) if s != null and is_instance_valid(s) else -1, "scrip": roundi(ec.merchants.team_scrip(1 - team)), "saving": r._saving.get(1 - team), "beaten": r._beaten(1 - team), "leads": str(r.survey.leads).left(160), "foes": foes, "in_my_system": there, "nearest": roundi(near) if near < 1e9 else -1})
	qa("ls", {"END": int(r.winner), "min": snappedf(now_s() / 60.0, 0.1), "out": r.out, "me": team})


## Goods pushed out of a hold: a ship of every preset with two storages of unequal size has
## its biggest one full of A, then ONE unit of B comes aboard. How much of A leaves the ship?
func scene_holdpush() -> void:
	var st = Storage.current
	var team: int = int(me().team)
	var y: Node = arena.economy.yard_of(team)
	var n := 0
	var kinds := ["ferrite", "volatiles", "shell", "rocket"]
	for d in _qa_opt("ships", "Ranger,Vanguard,Citadel,Prospector,Gleaner,Wayfarer,Mosquito,Dart,Shell,Lancer,Redoubt").split(","):
		n += 1
		var s: Node = arena.ships[arena.spawn_design(team, d, y.global_position + Vector3(900 * n, 5000, 0), 0.0, 0, DesignLib.get_design(d), int(y.system))]
		await wait(0.5)
		var sizes: Array = st.zones(s).map(func(z): return z.squares)
		for a in kinds:
			for b in kinds:
				if a == b or sizes.size() < 2:
					continue
				for k in st.store(s.ship_id).keys():
					st.take(s, k, 1.0e9)
				st.put(s, a, float(sizes.max() * Items.per_square(a)))
				var had: float = st.count(s, a)
				var got: float = st.put(s, b, 1.0)
				await wait(0.3)
				var left: float = st.count(s, a)
				if left < had - 0.01:
					qa("hold", {"ship": d, "storages": sizes, "had": "%.0f %s" % [had, a], "took": "%.0f %s" % [got, b], "left": left})
		qa("hold", {"ship": d, "storages": sizes, "done": true})


## A person builds rooms by hand while the yard works on the same ship (dock-next).
## --qa-legs=none (only the yard), touch (R for half a second in each of three rooms),
## hold (R in one room until it stands).
func scene_handbuild() -> void:
	get_window().size = Vector2i(1280, 720)
	ctl().said.connect(func(t): qa("said", {"leg": _rs_tag, "text": str(t).replace("\n", " / ")}))
	var ec = arena.economy
	var gx = arena.galaxy
	var team: int = int(me().team)
	var y: Node = ec.yard_of(team)
	var R = load("res://scripts/economy/refit_yard.gd")
	for tag in _qa_opt("legs", "none,touch,hold").split(","):
		_rs_tag = tag
		_rs_seen = {}
		ec.prints.clear()
		ec.set_materials(y, {"ferrite": 1800.0, "volatiles": 700.0})
		var s = await scene_ship("Ranger", int(ec.sys_of(y)), gx.local_of(y.global_position) + Vector3(0, y.radius + 45.0, 0), Vector3.ZERO)
		var id: int = s.ship_id
		await wait(3.0)
		var had: Dictionary = ec.team_refined(team).duplicate()
		var want: Dictionary = DesignLib.get_design("Vanguard").duplicate(true)
		var q: Dictionary = R.call("quote", ec, s, want)
		var why: String = R.call("order", ec, multiplayer.get_unique_id(), id, want)
		qa("hb", {"leg": tag, "ordered": why if why != "" else "yes", "price": q.get("cost"), "time": q.get("time"), "store": had})
		var t0 := now_s()
		while now_s() - t0 < 20.0 and (not is_instance_valid(arena.ships.get(id)) or Array(arena.ships[id].ghost).count(1) == 0):
			await get_tree().physics_frame
		s = arena.ships[id]
		var tried := []
		if tag.begins_with("all"):
			await _hb_all(id, tag, t0, ec)
		elif tag != "none":
			if str(me().get("seat", "")) != "":
				await tap(Keybinds.key("man"))
				await wait(0.6)
			var rooms := range(s.types.size()).filter(func(i): return s.ghost[i] == 1 and s.max_hp[i] >= 60.0 and not Defs.family(s.types[i]) in ["armor", "hull", "thruster"] and not path_to(s, my_tile(), tile_of_module(s, i)).is_empty())
			qa("hb", {"leg": tag, "rooms_in_reach": rooms.map(func(i): return s.types[i])})
			rooms.reverse()   # the yard begins at the other end
			for i in rooms.slice(0, 3 if tag == "touch" else 1):
				var ok: bool = await walk_to(tile_of_module(s, i), 20.0, "hb_walk")
				await wait(0.3)
				_rs_words()
				if tag == "hold" or i == rooms[0]:
					await shot("hb_%s_at" % tag)
				tried.append(i)
				var h0: float = s.hp[i]
				var store0: Dictionary = ec.team_refined(team).duplicate()
				key(Keybinds.key("fix"), true)
				var w0 := now_s()
				while now_s() - w0 < (0.5 if tag == "touch" else 60.0) and s.hp[i] < s.max_hp[i]:
					await get_tree().physics_frame
				key(Keybinds.key("fix"), false)
				qa("hb", {"leg": tag, "room": s.types[i], "i": i, "walked": ok, "at": str(my_tile()), "of": str(tile_of_module(s, i)), "held": snappedf(now_s() - w0, 0.1), "hp": [h0, snappedf(s.hp[i], 0.1), s.max_hp[i]], "store_before": store0, "after": ec.team_refined(team)})
				_rs_words()
				await wait(1.0)
				qa("hb", {"leg": tag, "i": i, "1 s later": snappedf(s.hp[i], 0.1), "ghost": s.ghost[i]})
			await shot("hb_%s_done" % tag)
		var fed := {"ferrite": 0.0, "volatiles": 0.0}
		var last := -9.0
		while now_s() - t0 < 260.0 and not ec.prints.is_empty():
			await get_tree().physics_frame
			if now_s() - last > 1.0:
				last = now_s()
				_rs_words()
				var now: Dictionary = ec.team_refined(team).duplicate()
				for m in fed:
					if now[m] < 100.0:   # somebody unloads: the store never runs dry
						Storage.current.put(y, m, 100.0)
						fed[m] += float(ec.team_refined(team)[m]) - float(now[m])
				if roundi(now_s() - t0) % 20 == 0 and not ec.prints.is_empty():
					var o = arena.ships.get(id)
					qa("hb", {"leg": tag, "s": roundi(now_s() - t0), "left": snappedf(ec.prints[0].left, 0.1), "wait": ec.prints[0].wait, "short": ec.prints[0].short, "ghosts": Array(o.ghost).count(1), "touched": tried.map(func(k): return "%.0f/%.0f" % [o.hp[k], o.max_hp[k]])})
		s = arena.ships.get(id)
		var left: Dictionary = ec.team_refined(team)
		qa("hb", {"leg": tag, "END_s": snappedf(now_s() - t0, 0.1), "prints_left": ec.prints.size(), "spent": {"ferrite": had.ferrite - left.ferrite + fed.ferrite, "volatiles": had.volatiles - left.volatiles + fed.volatiles}, "not_whole": range(s.types.size()).filter(func(i): return s.hp[i] < s.max_hp[i] * 0.98).map(func(i): return "%s %.0f/%.0f" % [s.types[i], s.hp[i], s.max_hp[i]]), "ghosts": Array(s.ghost).count(1), "class": s.display_name()})
		await wait(2.0)
		s.global_position += Vector3(0, 6000, 0)


## Builds everything within reach by hand: this person with real keys, all3 = and two more bodies
## who walk the same paths at the walking speed and mend at the rate of R (host side).
func _hb_all(id: int, tag: String, t0: float, ec: Node) -> void:
	var s: Node = arena.ships[id]
	if str(me().get("seat", "")) != "":
		await tap(Keybinds.key("man"))
		await wait(0.6)
	var open := func(i): return s.max_hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * 0.98 and not s.part_gone(i)
	var spots := {}
	var given := {}
	var look := func() -> void:   # an unbuilt room is a hole: what you can stand on grows with every one
		spots.clear()
		for i in s.types.size():
			if open.call(i) and not given.has(i):
				var c := reach_tiles(s, i)
				if not c.is_empty():
					spots[i] = c
	look.call()
	var holes := hash(s.ghost)
	var all: int = range(s.types.size()).filter(open).size()
	qa("hb", {"leg": tag, "planned": all, "within_reach": spots.size(), "begin": snappedf(now_s() - t0, 0.1)})
	var claimed := {}   # part -> who
	var hands := {}
	var near := func(from: Vector3i, who: int) -> Array:
		var prev := {from: from}
		var q := [from]
		while not q.is_empty():
			var a: Vector3i = q.pop_front()
			for i in spots:
				if open.call(i) and not (claimed.has(i) and claimed[i] != who) and a in spots[i]:
					var p := [a]
					while p[0] != from:
						p.push_front(prev[p[0]])
					return [i, p]
			for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, 1, 0), Vector3i(0, -1, 0)]:
				if not prev.has(a + d) and Interior.connected(s, a, a + d):
					prev[a + d] = a
					q.append(a + d)
		return []
	var bodies := []
	for k in (2 if tag == "all3" else 0):
		bodies.append({"at": my_tile(), "path": [], "job": -1, "go": 0.0, "done": 0, "walk": 0.0, "idle": 0.0})
	var yard_r = load("res://scripts/economy/refit_yard.gd")   # a hand builds faster in the yard (builder, from 261a75036)
	var faster: bool = yard_r.get_script_method_list().any(func(m): return m.name == "hand")
	var step := func(dt: float) -> void:
		for k in bodies.size():
			var b: Dictionary = bodies[k]
			if b.job < 0 or not open.call(b.job):
				if b.job >= 0:
					b.done += 1
					claimed.erase(b.job)
				b.job = -1
				var n: Array = near.call(b.at, k + 2)
				if n.is_empty():
					b.idle += dt
					continue
				b.job = n[0]
				claimed[n[0]] = k + 2
				b.at = n[1].back()
				var up := 0
				for j in range(1, n[1].size()):
					up += absi(n[1][j].y - n[1][j - 1].y)
				b.go = 0.4 + (n[1].size() - 1) * Interior.TILE / Defs.WALK_SPEED + up * 0.6   # 0.4 s: look and press
				b.walk += b.go
			elif b.go > 0.0:
				b.go -= dt
			else:
				s.heal_module(b.job, Defs.REPAIR_RATE * dt * (float(yard_r.call("hand", s, b.job, 9001 + k)) if faster else 1.0), s.team)
	var run := [true]
	var y: Node = ec.yard_of(int(me().team))
	var feed := func() -> void:
		while run[0]:
			await get_tree().physics_frame
			step.call(get_physics_process_delta_time())
			for m in ["ferrite", "volatiles"]:
				if ec.team_refined(int(me().team))[m] < 100.0:
					Storage.current.put(y, m, 100.0)
	feed.call()
	var mine := 0
	var walked := 0.0
	var held := 0.0
	var bad := {}
	var idle := 0.0
	var diag := false
	var told := -9.0
	while now_s() - t0 < 200.0 and not ec.prints.is_empty():
		await get_tree().physics_frame
		if now_s() - told > 15.0:
			told = now_s()
			qa("hb", {"leg": tag, "s": roundi(now_s() - t0), "open": range(s.types.size()).filter(open).size(), "mine": mine, "held": snappedf(held, 0.1), "walked": snappedf(walked, 0.1), "idle": snappedf(idle, 0.1), "bodies": bodies.map(func(b): return [b.done, snappedf(b.walk, 0.1), snappedf(b.idle, 0.1)])})
		if str(me().get("seat", "")) != "":
			qa("hb", {"leg": tag, "SEATED": me().seat, "s": snappedf(now_s() - t0, 0.1)})
			await tap(Keybinds.key("man"))
			await wait(0.8)
			continue
		var i: int = Interior.work_target(s, ctl()._walk_pos, true, false, ctl()._face_yaw)
		if i >= 0 and open.call(i) and not (claimed.has(i) and claimed[i] != 1) and bad.get(i, 0) < 3:
			claimed[i] = 1
			var w0 := now_s()
			key(Keybinds.key("fix"), true)
			var h0: float = s.hp[i]
			while now_s() - w0 < 60.0 and open.call(i):
				await get_tree().physics_frame
				if str(me().get("seat", "")) != "" and now_s() - w0 > 0.5:
					qa("hb", {"leg": tag, "PUT_IN_SEAT_AT_WORK": s.types[i], "hp": [snappedf(h0, 0.1), snappedf(s.hp[i], 0.1), s.max_hp[i]], "after": snappedf(now_s() - w0, 0.1)})
					break
				if now_s() - w0 > 1.5 and s.hp[i] <= h0:
					break
			key(Keybinds.key("fix"), false)
			held += now_s() - w0
			if open.call(i):
				bad[i] = bad.get(i, 0) + 1
			else:
				mine += 1
			claimed.erase(i)
			await get_tree().physics_frame
			continue
		for b in bad:
			if bad[b] >= 3:
				given[b] = 1
				spots.erase(b)
		if hash(s.ghost) != holes:
			holes = hash(s.ghost)
			look.call()
		var n: Array = near.call(my_tile(), 1)
		if n.is_empty():   # everything I can walk to is done or taken: wait for the way to open
			if idle == 0.0 or idle > 8.0 and not diag:
				diag = idle > 0.0
				var seen := func() -> Array:
					return Interior.tiles(s).keys().filter(func(k): return Interior.walkable(s, k) and not path_to(s, my_tile(), k).is_empty()).map(func(k): return str(k))
				var a: Array = seen.call()
				var m = s.get_meta("interior_links").size() if s.has_meta("interior_links") else -1
				s.remove_meta("interior_links")
				var b: Array = seen.call()
				qa("hb", {"leg": tag, "IDLE_AT": str(my_tile()), "tiles": Interior.tiles(s).size(), "walkable": Interior.tiles(s).keys().filter(func(k): return Interior.walkable(s, k)).size(), "path_to": a.size(), "links": m, "links_new": Interior.links(s).size(), "path_new": b.size(), "open_with_spots": spots.keys().filter(open).map(func(i): return "%s %s %.0f @%s" % [s.types[i], s.cells[i], s.max_hp[i], spots[i][0]])})
			idle += get_physics_process_delta_time()
			if ec.prints.is_empty():
				break
			continue
		claimed[n[0]] = 1
		var w1 := now_s()
		if n[1].size() > 1:
			await walk_to(n[1].back(), 20.0, "hb_walk")
		else:   # turn to it
			var to: Vector3 = Interior.near_cell_point(s, n[0], ctl()._walk_pos) - ctl()._walk_pos
			ctl()._walk_yaw = atan2(-to.x, -to.z)
			bad[n[0]] = bad.get(n[0], 0) + 0.75
			qa("hb", {"cannot_choose": s.types[n[0]], "i": n[0], "hp": "%.0f/%.0f" % [s.hp[n[0]], s.max_hp[n[0]]], "chosen": i, "of": s.types[i] if i >= 0 else ""})
			await wait(0.2)
		walked += now_s() - w1
		claimed.erase(n[0])
	qa("hb", {"leg": tag, "HANDS_END": snappedf(now_s() - t0, 0.1), "mine": mine, "held": snappedf(held, 0.1), "walked": snappedf(walked, 0.1), "idle": snappedf(idle, 0.1), "bodies": bodies.map(func(b): return [b.done, snappedf(b.walk, 0.1), snappedf(b.idle, 0.1)]), "still_open": range(s.types.size()).filter(open).map(func(i): return s.types[i]), "gave_up": bad})
	while now_s() - t0 < 200.0 and not ec.prints.is_empty():
		await get_tree().physics_frame
	run[0] = false
	await get_tree().physics_frame


## Doors after a change at the dock (v0.23 kept the old ship's only): --qa-legs=grow,shrink,few,back.
## --qa-legs=crewgrow,crewshrink: two hired crewmates aboard (scene_hbcrew).
## Each time the changed ship is held against the same drawing as printed; then every room is walked
## to with real keys. A joined friend stands aboard, looks at their own copy and walks too.
func scene_hbdoors() -> void:
	var ec = arena.economy
	if not multiplayer.is_server():
		var seen := ""
		while true:
			await get_tree().physics_frame
			var w := walk_ship()
			if Engine.get_physics_frames() % 600 == 0:
				qa("friend", {"walk": me().get("walk", 0), "seat": me().get("seat", ""), "ship": me().get("ship", 0), "team": me().get("team", -1)})
			if w == null or str(me().get("seat", "")) != "":
				continue
			var now := "%d %d %d" % [w.ship_id, w.types.size(), hash(w.door_set.keys())]
			if now != seen:
				seen = now
				await wait(1.0)
				_hb_doors("friend's copy", walk_ship())
				await _hb_rooms("friend")
	while arena.crew.keys().filter(func(q): return BotBoard.person(arena.crew[q])).size() < 1 + int(_qa_opt("friends", "0")):
		await get_tree().physics_frame
	await wait(5.0 + 12.0 * int(_qa_opt("friends", "0")))   # the friend's own start needs their ship
	var y: Node = ec.yard_of(int(me().team))
	var R = load("res://scripts/economy/refit_yard.gd")
	var many: bool = R.get_script_method_list().filter(func(m): return m.name == "order")[0].args.size() > 4
	var less := func(name: String, types: Array) -> Dictionary:
		var d: Dictionary = DesignLib.get_design(name).duplicate(true)
		d.cells = d.cells.filter(func(c): return not str(c[0]) in types)
		d.erase("doors")
		return d
	var up := 0.0
	for tag in _qa_opt("legs", "grow,shrink,few").split(","):
		var from: Dictionary = {"grow": DesignLib.get_design("Ranger"), "shrink": DesignLib.get_design("Vanguard"), "few": less.call("Vanguard", ["medbay", "teleporter", "o2"]), "back": DesignLib.get_design("Vanguard")}[tag].duplicate(true)
		var to: Dictionary = {"grow": DesignLib.get_design("Vanguard"), "shrink": DesignLib.get_design("Ranger"), "few": DesignLib.get_design("Vanguard"), "back": less.call("Vanguard", ["medbay", "teleporter", "o2"])}[tag].duplicate(true)
		if not to.has("cells") or to.cells.is_empty():
			qa("doors", {"leg": tag, "FAULT": "no such drawing"})
			continue
		ec.prints.clear()
		ec.set_materials(y, {"ferrite": 1800.0, "volatiles": 700.0})
		var pr: int = arena.spawn_design(int(me().team), "Printed", y.global_position + Vector3(0, y.radius + 900.0 + up, 0), 0.0, 0, to.duplicate(true), ec.sys_of(y))
		var id: int = arena.spawn_design(int(me().team), "Doors", y.global_position + Vector3(0, y.radius + 45.0, 0), 0.0, 0, from, ec.sys_of(y))
		await wait(1.0)
		var must := _hb_doors(tag + " printed", arena.ships[pr])
		_hb_doors(tag + " before", arena.ships[id])
		arena._put_in_seat(multiplayer.get_unique_id(), id, "helm")
		for q in arena.crew:
			if q != multiplayer.get_unique_id() and BotBoard.person(arena.crew[q]):
				arena._put_on_foot(q, id, Interior.tile_center(Interior.nearest_walkable(arena.ships[id], arena.ships[id].cells[0])))
		arena._sync_crew.rpc(arena.crew)
		await wait(3.0)
		var a := [ec, multiplayer.get_unique_id(), id, to]
		if many:
			a.append_array([false, true])
		qa("doors", {"leg": tag, "ordered": R.callv("order", a)})
		await wait(2.0)
		_hb_doors(tag + " under work", arena.ships[id])
		if not ec.prints.is_empty():
			for i in arena.ships[id].types.size():
				arena.ships[id].set_module_hp.rpc(i, arena.ships[id].max_hp[i])
			for k in 400:
				Storage.current.put(y, "ferrite", 1.0e5)
				Storage.current.put(y, "volatiles", 1.0e5)
				ec._step_prints(0.5)
				if ec.prints.is_empty():
					break
		await wait(1.5)
		var has := _hb_doors(tag + " done", arena.ships[id])
		qa("doors", {"leg": tag, "MISSING": must.filter(func(k): return not k in has).size(), "EXTRA": has.filter(func(k): return not k in must).size(), "prints_left": ec.prints.size()})
		if str(me().get("seat", "")) != "":
			await tap(Keybinds.key("man"))
			await wait(0.8)
		await _hb_rooms(tag)
		await wait(5.0)
		arena.ships[id].global_position += Vector3(0, 6000 + up, 0)
		up += 300.0


func _hb_rooms(tag: String) -> void:
	var s := walk_ship()
	if s == null:
		qa("doors", {"leg": tag, "FAULT": "not on foot"})
		return
	var rooms := range(s.types.size()).filter(func(i): return not Defs.family(s.types[i]) in ["armor", "hull", "thruster"] and (s.types[i] != "cargo" or i % 4 == 0) and Interior.walkable(s, s.cells[i]))
	var all := rooms.size()
	var miss := []
	var t0 := now_s()
	while not rooms.is_empty() and is_instance_valid(s) and walk_ship() == s:
		var here := my_tile()
		rooms.sort_custom(func(a, b): return Vector3(s.cells[a] - here).length() < Vector3(s.cells[b] - here).length())
		var i: int = rooms.pop_front()
		if path_to(s, my_tile(), s.cells[i]).is_empty() or not await walk_to(s.cells[i], 25.0, "hb_rooms"):
			miss.append("%s %s" % [s.types[i], s.cells[i]])
		elif is_instance_valid(s) and s.types[i] in ["medbay", "o2", "teleporter", "shield", "reactor"]:
			await shot("hb_room_%s_%s" % [tag, s.types[i]])
	qa("doors", {"leg": tag, "WALKED_TO": all - miss.size() - rooms.size(), "of": all, "not_reached": miss, "s": snappedf(now_s() - t0, 0.1), "same_ship": is_instance_valid(s) and walk_ship() == s})


## Two hired crewmates aboard while the yard changes the ship: do they keep their seats or walk
## to a new one through the new doors, and do they ever stand where nobody can?
func scene_hbcrew() -> void:
	var ec = arena.economy
	var y: Node = ec.yard_of(int(me().team))
	ctl().said.connect(func(t): qa("said", {"text": str(t).replace("\n", " / ")}))
	var up := 0.0
	for tag in _qa_opt("legs", "grow,shrink").split(","):
		var from := "Ranger" if tag == "grow" else "Vanguard"
		var to := "Vanguard" if tag == "grow" else "Ranger"
		ec.prints.clear()
		ec.set_materials(y, {"ferrite": 1800.0, "volatiles": 700.0})
		var id: int = arena.spawn_design(int(me().team), from, y.global_position + Vector3(0, y.radius + 45.0, 0), 0.0, 0, DesignLib.get_design(from).duplicate(true), ec.sys_of(y))
		await wait(1.0)
		arena._put_in_seat(multiplayer.get_unique_id(), id, "helm")
		arena._sync_crew.rpc(arena.crew)
		var s: Node = arena.ships[id]
		s.crew_drones = 2
		await wait(0.5)
		var g: Array = CrewDrones.guns(s)
		qa("hbcrew", {"leg": tag, "guns": g, "give": [CrewDrones.give(arena, s, 0, g[0]), CrewDrones.give(arena, s, 1, g[-1]) if g.size() > 1 else "-"]})
		await _hb_mates(id, tag + " before", 20.0)
		var R = load("res://scripts/economy/refit_yard.gd")
		var a := [ec, multiplayer.get_unique_id(), id, DesignLib.get_design(to).duplicate(true)]
		if R.get_script_method_list().filter(func(m): return m.name == "order")[0].args.size() > 4:
			a.append_array([false, true])
		qa("hbcrew", {"leg": tag, "ordered": R.callv("order", a)})
		await _hb_mates(id, tag + " under work", 25.0)
		for k in 400:
			Storage.current.put(y, "ferrite", 1.0e5)
			Storage.current.put(y, "volatiles", 1.0e5)
			ec._step_prints(0.5)
			if ec.prints.is_empty():
				break
		s = arena.ships[id]
		await _hb_mates(id, tag + " done", 15.0)
		g = CrewDrones.guns(s)
		for q in g:   # to every gun once
			if arena.seat_taken(id, q):
				continue
			var why: String = CrewDrones.give(arena, s, 0, q)
			var t0 := now_s()
			var bad := 0
			while now_s() - t0 < 60.0 and s.crew_sits[0] != q:
				await get_tree().physics_frame
				bad += _hb_bad(s)
			qa("hbcrew", {"leg": tag, "to": q, "why": why, "SITS": s.crew_sits[0] == q, "s": snappedf(now_s() - t0, 0.1), "ticks_in_a_wall": bad, "at": str(s.house_drones.get(-1, {}).get("at", "")) if s.crew_sits[0] != q else ""})
		s.global_position += Vector3(0, 6000 + up, 0)
		up += 300.0


## Crewmates on their feet that stand where nobody can.
func _hb_bad(s: Node) -> int:
	return s.house_drones.keys().filter(func(i): return i < 0 and not Interior.can_stand(s, s.house_drones[i].at)).size()


func _hb_mates(id: int, what: String, secs: float) -> void:
	var t0 := now_s()
	var bad := 0
	var was := ""
	while now_s() - t0 < secs:
		await get_tree().physics_frame
		var s: Node = arena.ships[id]
		bad += _hb_bad(s)
		var now := "jobs %s sits %s hand %s lost %d walking %s" % [s.crew_jobs, s.crew_sits, s.hand_seats, s.drones_lost, s.house_drones.keys().filter(func(i): return i < 0)]
		if now != was:
			was = now
			qa("hbcrew", {"what": what, "s": snappedf(now_s() - t0, 0.1), "state": now, "tiles": s.house_drones.keys().filter(func(i): return i < 0).map(func(i): return str(Interior.tile_of(s.house_drones[i].at)))})
	qa("hbcrew", {"what": what, "END": true, "ticks_in_a_wall": bad, "health": Array(arena.ships[id].crew_hp)})


func _hb_doors(what: String, s: Node) -> Array:
	var walk: Array = Interior.tiles(s).keys().filter(func(k): return Interior.walkable(s, k))
	var from: Vector3i = s.cells[range(s.types.size()).filter(func(i): return s.types[i] in Defs.BRAINS)[0]]
	var got: Array = walk.filter(func(k): return not path_to(s, from, k).is_empty())
	qa("doors", {"what": what, "from_bridge": got.size(), "of_tiles": walk.size(), "doors": s.door_set.size(), "links": Interior.links(s).size(), "parts": s.types.size(), "ghosts": Array(s.ghost).count(1), "cut_off": walk.filter(func(k): return not k in got).map(func(k): return "%s %s" % [s.types[Interior.tiles(s)[k][0]], k]).slice(0, 6)})
	return s.door_set.keys()


## The sleeping star for two (wake-star): I host, guard and wake it in a Ranger, my friend mines in
## a Gleaner near it. --qa-friends=1; --qa-legs=quiet (nobody comes), foe (two enemies come for the
## miner 60 s into the light). STAGED: both ships and where they begin, the two enemies.
## Words are logged on both screens whenever a line about the star changes.
func scene_wakeduo() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var ec = arena.economy
	var W = load("res://scripts/galaxy/wake_star.gd")
	var host := multiplayer.is_server()
	ctl().said.connect(func(t): qa("said", {"text": str(t).replace("\n", " / ")}))
	while not gx.data.has("systems") or ship() == null:
		await get_tree().physics_frame
	await wait(1.0)
	var sys := -1
	for k in gx.data.systems.size():
		if not gx.system(k).get("wake", []).is_empty():
			sys = k
	var sy: Dictionary = gx.system(sys)
	var star := 0   # the one with most common ore in its light
	var most := -1
	for w in sy.wake.size():
		var n: int = range(ec.rock_info.size()).filter(func(i): return int(ec.rock_info[i].get("system", -1)) == sys and str(ec.rock_info[i].material) == "ferrite" and arena.rocks[i][0].distance_to(sy.offset + sy.wake[w].at) < 13000.0).size()
		if n > most:
			most = n
			star = w
	var wk: Dictionary = sy.wake[star]
	var at: Vector3 = sy.offset + wk.at
	var words := func() -> void:
		var was := []
		while true:
			await wait(0.5)
			if ship() == null:
				continue
			var num := RegEx.create_from_string("[0-9]+ (s|min)")
			var now := [num.sub(W.line(gx, ship()), "N"), num.sub(W.label(wk, gx.phenomena.clock()), "N") if ship().global_position.distance_to(at) < 20000.0 else ""]
			if now != was:
				was = now
				qa("star_words", {"s_to_flare": snappedf(float(wk.t0) - gx.phenomena.clock(), 0.1) if float(wk.t0) > -1.0e5 else null, "words": now, "m": roundi(ship().global_position.distance_to(at)) if ship() != null else -1})
	words.call()
	var stars := func() -> void:   # every word about the star as it stands on this screen, numbers and all
		var was := []
		while true:
			await wait(0.7)
			var now: Array = _screen_words().filter(func(w): return "STAR" in w or "IN SIGHT" in w or "CLOSING" in w)
			if now != was:
				was = now
				qa("star_screen", {"w": now, "hurt": snappedf(float(wk.get("hurt", 0.0)), 0.1)})
	stars.call()
	if not host and "pal" in _qa_opt("legs", ""):   # the friend wakes it: does their own line move?
		while ship() == null or ship().display_name().find("Ranger") < 0:
			await get_tree().physics_frame
		await wait(4.0)
		await shot("pal_arrives")
		var ps = ship()
		var pt := now_s()
		var pd := false
		var pn := 0.0
		while now_s() - pt < 45.0 and float(wk.t0) < 0.0:
			await get_tree().physics_frame
			steer_to(at)
			var pa: bool = nose_error_to(at) < 6.0
			if pa != pd:
				pd = pa
				Input.parse_input_event(_mouse_button(MOUSE_BUTTON_LEFT, pa))
			if pd and now_s() - pn > 1.0:
				pn = now_s()
				qa("pal", {"s": snappedf(now_s() - pt, 0.1), "hurt_here": snappedf(float(wk.hurt), 0.1), "m": roundi(ps.global_position.distance_to(at))})
				await shot("pal_%d" % roundi(now_s() - pt))
		Input.parse_input_event(_mouse_button(MOUSE_BUTTON_LEFT, false))
		await wait(1.5)
		await shot("pal_wakes")
		qa("pal", {"woken_after": snappedf(now_s() - pt, 0.1)})
		await wait(12.0)
		return
	if not host:
		while ship() == null or not ship().types.has("mining"):
			await get_tree().physics_frame
		await wait(2.0)
		var s = ship()
		_m_rock = 0
		for i in ec.rock_info.size():
			if ec.asteroids.minable(i) and int(ec.rock_info[i].get("system", -1)) == sys and arena.rocks[i][0].distance_to(s.global_position) < arena.rocks[_m_rock][0].distance_to(s.global_position):
				_m_rock = i
		var t0 := now_s()
		var tell := func() -> void:   # what the hold gains, each half minute, and in what light
			var g0 := 0.0
			while is_instance_valid(s) and s.alive:
				var g := _m_goods(s)
				qa("wd", {"miner": _m_what, "s": roundi(now_s() - t0), "gain": snappedf(g - g0, 0.1), "hold": snappedf(g, 0.1), "lit": W.lit_ship(gx, s), "star_m": roundi(s.global_position.distance_to(at)), "hull": snappedf(s.health_fraction(), 0.01)})
				g0 = g
				await wait(30.0)
			qa("wd", {"MINER": "lost", "s": roundi(now_s() - t0), "cause": str(me().get("cause", "")), "by": str(me().get("ended", "")), "words": _screen_words().slice(0, 12)})
		tell.call()
		var word := _qa_opt("run", "") == "word"
		var scope := word or _qa_opt("run", "") == "scope"   # leaves by cruise as soon as an enemy stands on the scopes, not at CLOSING
		var watch := func() -> void:   # hands off the rock as soon as CLOSING can stand
			while is_instance_valid(s) and s.alive:
				await get_tree().physics_frame
				if word:   # the call on my own screen, and nothing else
					if Engine.get_physics_frames() % 20 == 0 and not _m_drop:
						var c: Array = _screen_words().filter(func(w): return "IN SIGHT" in w or "CLOSING" in w)
						if not c.is_empty():
							qa("wd", {"CALLED": c, "s": snappedf(now_s() - t0, 0.1), "foes_m": _wd_scope(s).map(func(e): return roundi(e.global_position.distance_to(s.global_position)))})
							await shot("wd_called")
							await wait(float(_qa_opt("react", "1.5")))
							_m_drop = true
					continue
				_m_drop = not (_wd_scope(s) if scope else _m_threats(2500.0)).is_empty()
		watch.call()
		while now_s() < qa_secs and is_instance_valid(s) and s.alive:
			await _m_mine(600.0)
			if not is_instance_valid(s) or not s.alive:
				break
			if scope and not _wd_scope(s).is_empty() and (_m_drop or not word):
				var f: Node = _wd_scope(s)[0]
				qa("wd", {"miner": "leaves by cruise", "s": roundi(now_s() - t0), "foe_km": snappedf(f.global_position.distance_to(s.global_position) / 1000.0, 0.1)})
				await shot("wd_miner_leaves")
				if not word:
					await wait(1.5)
				var gates: Array = sy.jumps.values().map(func(q): return sy.offset + q)
				gates.sort_custom(func(a, b): return (a - s.global_position).normalized().dot((f.global_position - s.global_position).normalized()) < (b - s.global_position).normalized().dot((f.global_position - s.global_position).normalized()))
				var r1 := now_s()
				_m_homing = true
				_m_far = 300.0
				var tell2 := func() -> void:
					while now_s() - r1 < 90.0 and is_instance_valid(s) and s.alive:
						var rk: Array = arena.rocks.map(func(r): return s.global_position.distance_to(r[0]) - r[1] - s.radius)
						var th: Array = _m_threats(9000.0)
						qa("leave", {"s": snappedf(now_s() - r1, 0.1), "v": roundi(s.velocity.length()), "cruise": s.cruise, "boosts": s.shift_boost, "rock_m": roundi(rk.min()), "foe_m": roundi(s.global_position.distance_to(th[0].global_position)) if not th.is_empty() else -1, "nose": roundi(nose_error_to(gates[0])), "thrusters": snappedf(_m_goods(s), 0.1), "row": _key_words().slice(0, 4), "hull": snappedf(s.health_fraction(), 0.01)})
						await wait(2.0)
				tell2.call()
				# First clear of the rock: back off, nose to the gate, then hold SHIFT and W whatever the numbers say, as a person does.
				var r0 := now_s()
				while now_s() - r0 < 5.0 and nose_error_to(gates[0]) > 20.0 and is_instance_valid(s) and s.alive:
					await get_tree().physics_frame
					steer_to(gates[0])
					key(KEY_S, true)
				key(KEY_S, false)
				key(KEY_W, true)
				key(KEY_SHIFT, true)
				while now_s() - r1 < 90.0 and is_instance_valid(s) and s.alive and s.global_position.distance_to(gates[0]) > 900.0:
					await get_tree().physics_frame
					steer_to(nav_to(gates[0]))
					if not s.cruise and Engine.get_physics_frames() % 90 == 0:   # it ended: let go, press again, as the screen says
						key(KEY_SHIFT, false)
						await frames(3)
						key(KEY_SHIFT, true)
				key(KEY_SHIFT, false)
				key(KEY_W, false)
				qa("wd", {"MINER": "at the gate" if is_instance_valid(s) and s.alive and s.global_position.distance_to(gates[0]) < 1200.0 else "still under way" if is_instance_valid(s) and s.alive else "lost", "after": roundi(now_s() - r1), "hull": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) else 0.0, "gate_m": roundi(s.global_position.distance_to(gates[0])) if is_instance_valid(s) else -1})
				break
			if not _m_threats(2500.0).is_empty():
				qa("wd", {"miner": "runs", "s": roundi(now_s() - t0), "foe_m": _m_threats(2500.0).map(func(e): return roundi(e.global_position.distance_to(s.global_position)))})
				await shot("wd_miner_runs")
				for k in [KEY_W, KEY_S, KEY_A, KEY_D, KEY_SHIFT]:
					key(k, false)
				key(KEY_SPACE, true)
				var r0 := now_s()
				while now_s() - r0 < 60.0 and is_instance_valid(s) and s.alive and gx.ship_system(s) == sys:
					await get_tree().physics_frame
				key(KEY_SPACE, false)
				qa("wd", {"MINER": "away" if is_instance_valid(s) and s.alive and gx.ship_system(s) != sys else "still here" if is_instance_valid(s) and s.alive else "lost", "after": roundi(now_s() - r0)})
				if is_instance_valid(s) and s.alive and gx.ship_system(s) != sys:
					break
				continue
			await wait(1.0)
		await wait(20.0)
		return
	while arena.crew.keys().filter(func(q): return BotBoard.person(arena.crew[q])).size() < 2:
		await get_tree().physics_frame
	await wait(17.0)
	var pal: int = arena.crew.keys().filter(func(q): return q != 1 and BotBoard.person(arena.crew[q]))[0]
	arena.crew[pal].team = me().team
	if "pal" in _qa_opt("legs", ""):
		var o := (wk.at as Vector3).normalized()
		var h = await scene_ship("Ranger", sys, wk.at + o * 900.0, wk.at)
		stock_ship(h)
		var pid: int = arena.spawn_design(int(me().team), "Ranger", at + o.rotated(Vector3.UP, 0.6) * 620.0, atan2(o.rotated(Vector3.UP, 0.6).x, o.rotated(Vector3.UP, 0.6).z), 0, DesignLib.get_design("Ranger"), sys)
		stock_ship(arena.ships[pid])
		arena._put_in_seat(pal, pid, "helm")
		await wait(5.0)
		await shot("host_arrives")
		var ph0 := now_s()
		while float(wk.hurt) <= 0.0 and now_s() - ph0 < 200.0:
			await get_tree().physics_frame
		for k in 14:
			await shot("host_%02d" % k)
			qa("pal", {"host_hurt": snappedf(float(wk.hurt), 0.1), "t0": float(wk.t0)})
			await wait(1.0)
		await wait(40.0)
		return
	var rock := -1
	for i in ec.rock_info.size():
		if ec.asteroids.minable(i) and int(ec.rock_info[i].get("system", -1)) == sys and str(ec.rock_info[i].material) == "ferrite" and float(ec.rock_info[i].amount) > 100.0:
			var d: float = arena.rocks[i][0].distance_to(at)
			if d < 13000.0 and d > 2500.0 and (rock < 0 or d < arena.rocks[rock][0].distance_to(at)):
				rock = i
	var rp: Vector3 = arena.rocks[rock][0]
	var side: Vector3 = (rp - at).normalized()
	var mid: int = arena.spawn_design(int(me().team), "Gleaner", rp + side * (arena.rocks[rock][1] + 260.0), atan2(side.x, side.z), 0, DesignLib.get_design("Gleaner"), sys)
	stock_ship(arena.ships[mid])
	arena._put_in_seat(pal, mid, "helm")
	var local: Vector3 = wk.at + side * 620.0
	var s = await scene_ship("Ranger", sys, local, wk.at)
	stock_ship(s)
	ec.jumps_left[mid] = 2
	ec.jumps_left[s.ship_id] = 2
	qa("wd", {"system": sy.name, "stars": sy.wake.size(), "rocks_in_light": most, "miner_to_star": roundi(rp.distance_to(at)), "guard_to_star": roundi(s.global_position.distance_to(at))})
	var got := [0.0]
	var unload := func() -> void:   # STAGED: somebody hauls it off, so the hold never ends the count
		while is_instance_valid(arena.ships.get(mid)):
			await wait(1.0)
			var o = arena.ships.get(mid)
			if o != null and _m_goods(o) > 40.0:
				got[0] += _m_goods(o)
				ec.clear_materials(o)
				qa("wd", {"unloaded_in_all": snappedf(got[0], 0.1), "after_flare": snappedf(gx.phenomena.clock() - float(wk.t0), 0.1) if float(wk.t0) > -1.0e5 else null, "lit": W.lit_ship(gx, o)})
	unload.call()
	await wait(3.0)
	await shot("wd_before")
	await wait(60.0 if _qa_opt("short", "0") == "0" else 12.0)   # the friend cuts in the fog, for the comparison
	# 1. Wake it: nose on it, guns, no lock.
	await _m_go(at, 520.0, 30.0)
	var t0 := now_s()
	var down := false
	var note := 0.0
	while float(wk.t0) < 0.0 and now_s() - t0 < 60.0:
		steer_to(at)
		if now_s() - note > 4.0:
			note = now_s()
			qa("wd", {"shooting": down, "nose": snappedf(nose_error_to(at), 0.1), "m": roundi(s.global_position.distance_to(at)), "hurt": snappedf(float(wk.hurt), 0.1), "seat": str(me().get("seat", ""))})
		var aim: bool = nose_error_to(at) < 6.0
		if aim != down:
			down = aim
			Input.parse_input_event(_mouse_button(MOUSE_BUTTON_LEFT, aim))
		await get_tree().physics_frame
	Input.parse_input_event(_mouse_button(MOUSE_BUTTON_LEFT, false))
	qa("wd", {"woken_after": snappedf(now_s() - t0, 0.1), "guard_to_star": roundi(s.global_position.distance_to(at))})
	await wait(1.0)
	await shot("wd_count")
	# 2. Back to the friend, by cruise.
	var foes := []
	var b0 := now_s()
	var pics := {}
	var came := false
	var back := -1.0
	var ms: Node = arena.ships[mid]
	while now_s() < qa_secs and is_instance_valid(s) and s.alive and gx.phenomena.clock() < float(wk.t0) + W.BURN + 10.0:
		var a: float = gx.phenomena.clock() - float(wk.t0)
		for p in [[1.0, "flare"], [20.0, "light"], [270.0, "closing"], [303.0, "burnt"]]:
			if a > p[0] and not pics.has(p[1]):
				pics[p[1]] = 1
				await shot("wd_" + p[1])
		if "foe" in _qa_opt("legs", "quiet") and a > (60.0 if _qa_opt("short", "0") == "0" else 15.0) and not came and is_instance_valid(ms):
			came = true
			var out: Vector3 = (ms.global_position - at).normalized().rotated(Vector3.UP, float(_qa_opt("angle", "1.2")))
			for n in _qa_opt("foes", "Ranger,Dart").split(","):
				var f: Node = arena.ships[arena.spawn_design(1 - int(me().team), n, ms.global_position + out * (float(_qa_opt("gap", "6000")) + 300.0 * foes.size()), atan2(out.x, out.z), 2, DesignLib.get_design(n), sys)]
				stock_ship(f)
				_foe_people(f, ms)
				foes.append(f)
			var fly := func() -> void:   # they cruise in as raiders do
				for f in foes:
					if is_instance_valid(f) and f.alive and is_instance_valid(ms) and ms.alive and gx.ship_system(ms) == sys:
						arena.match_rules._bot_state[f.ship_id] = {"goal": "raid", "dest": ms.global_position, "base": ms.ship_id, "sys": sys, "at": 1e9}
						if not f.has_meta("near"):
							var to: Vector3 = ms.global_position - f.global_position
							if _qa_opt("fly", "") == "hand":   # by its own cruise, as a person would hold SHIFT
								f.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": to.normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": (-f.global_basis.z).dot(to.normalized()) > 0.6 and to.length() > f.velocity.length() * 1.2 + 300.0})
								f.set_meta("test_helm", f.get_meta("dev_helm"))
								if to.length() < 1000.0:
									f.set_meta("near", 1)
									f.remove_meta("dev_helm")
									f.remove_meta("test_helm")
								continue
							f.global_basis = Basis.looking_at(to.normalized(), Vector3.UP)
							f.velocity = to.normalized() * 700.0
							if to.length() < Galaxy.CRUISE_BLOCK_RANGE:
								f.set_meta("near", 1)
			get_tree().physics_frame.connect(fly)
			qa("wd", {"FOES": foes.size(), "to_miner": roundi(foes[0].global_position.distance_to(ms.global_position)), "guard_to_miner": roundi(s.global_position.distance_to(ms.global_position))})
		if not _m_threats(1500.0).is_empty():
			qa("wd", {"guard": "fights", "after_flare": roundi(a)})
			await shot("wd_fight")
			await _m_fight(150.0)
			qa("wd", {"guard": "fight over", "after_flare": roundi(gx.phenomena.clock() - float(wk.t0)), "up": is_instance_valid(s) and s.alive, "foes_left": foes.filter(func(f): return is_instance_valid(f) and f.alive).size()})
			if ship() != s or str(me().get("seat", "")) != "helm":
				break
			continue
		if is_instance_valid(ms) and ms.alive and gx.ship_system(ms) == sys and s.global_position.distance_to(ms.global_position) > 400.0:
			_m_far = 300.0   # a person holds SHIFT as long as it goes; W alone is 10 m/s
			await _m_go(ms.global_position, 300.0, 30.0)
			_m_far = 0.0
		elif back < 0.0:
			back = now_s() - b0
			qa("wd", {"guard_back_at_miner_after": snappedf(back, 0.1), "after_flare": roundi(a)})
			await shot("wd_beside")
		await get_tree().physics_frame
	qa("wd", {"END": true, "guard_up": is_instance_valid(s) and s.alive, "guard_hull": snappedf(s.health_fraction(), 0.01) if is_instance_valid(s) else 0.0, "guard_cause": [str(me().get("cause", "")), str(me().get("ended", ""))],
		"miner_up": is_instance_valid(ms) and ms.alive, "miner_goods": snappedf(_m_goods(ms), 0.1) if is_instance_valid(ms) else 0.0, "foes_left": foes.filter(func(f): return is_instance_valid(f) and f.alive).size(), "back": back})


## How fast does a Ranger fly with W held, here and there? (a guard crawled at 10 m/s in Senve)
func scene_howfast() -> void:
	var gx = arena.galaxy
	while not gx.data.has("systems") or ship() == null:
		await get_tree().physics_frame
	for sys in gx.data.systems.size():
		var sy: Dictionary = gx.system(sys)
		var gate: Vector3 = sy.jumps.values()[0]
		var spots := {"beside a gate": gate * 0.95, "half way": gate * 0.5}
		if not sy.get("wake", []).is_empty():
			spots["2 km off a sleeping star"] = sy.wake[0].at + Vector3(2000, 0, 0)
			spots["9 km off a sleeping star"] = sy.wake[0].at + Vector3(9000, 0, 0)
		for what in spots:
			var s = await scene_ship("Ranger", sys, spots[what], spots[what] + Vector3(100, 0, 0))
			stock_ship(s)
			await wait(1.0)
			for how in ["W", "W pressed again every frame"]:
				s.velocity = Vector3.ZERO
				var t0 := now_s()
				var v := []
				var say := 0.0
				key(KEY_W, true)
				while now_s() - t0 < 12.0:
					await get_tree().physics_frame
					if how != "W":
						key(KEY_W, true)
					if now_s() - t0 > say:
						say += 2.0
						v.append(roundi(s.velocity.length()))
				key(KEY_W, false)
				qa("crawl", {"sys": sy.name, "type": sy.type, "at": what, "how": how, "v": v, "normal_top": snappedf(s.normal_top, 0.1), "own_top": snappedf(s.own_top, 0.1), "cruise_state": s.cruise_state, "mode": str(s.helm_mode), "words": str(ctl()._notice.text)})
				await wait(4.0)


## Enemies on my scopes here (every peer).
func _wd_scope(s: Node) -> Array:
	if not is_instance_valid(s) or not s.alive:
		return []
	var g = arena.galaxy
	return arena.ships.values().filter(func(e): return is_instance_valid(e) and e.alive and e.team != s.team and e.team < 8 and not MatchRules.is_base(e) and g.ship_system(e) == g.ship_system(s) and e.ship_id in g.contacts.get(s.team, []))


## Seat-first: a pilot and a gunner in a big ship whose best bridge is broken, two joined games.
## --qa-legs=beacon,light,fight. The host flies and presses P, the friend walks to the gun and sits down.
func scene_seatduo() -> void:
	get_window().size = Vector2i(1280, 720)
	var SO = load("res://scripts/clarity/stays_on.gd")
	var SF = load("res://scripts/combat/seat_first.gd")
	var host := multiplayer.is_server()
	var tag := ["-"]
	ctl().said.connect(func(t): qa("sd", {"leg": tag[0], "SAID": str(t).replace("\n", " / ")}))
	var here := func() -> Node:
		return walk_ship() if str(me().get("seat", "")) == "" else ship()
	var look := func() -> void:   # what runs, and which of the rule's words stand on this screen
		var was := ""
		while true:
			await wait(0.25)
			var s: Node = here.call()
			if s == null or not s.alive:
				continue
			var on := {}
			for i in s.types.size():
				if s.hp[i] > 0.0 and Defs.MODULES[s.types[i]].has("cp"):
					var k: String = "%s/%s" % [s.seat_of[i], s.types[i]]
					on[k] = on.get(k, 0) + int(s.is_online(i))
			var w := _screen_words().filter(func(t): return ["FIRST", "NO ONE", "BALANCED", "NO COMMAND", "TOO FEW", "to pay", "stays off", "switches off", "BOARDING,"].any(func(x): return x in t))
			var now := str([on, w, s.manned_seats])
			if now != was:
				was = now
				qa("sd", {"leg": tag[0], "runs": on, "words": w, "sit": s.manned_seats, "p": SO.name_of(s)})
	look.call()
	if not host:
		var done := 0
		while true:
			await get_tree().physics_frame
			var s := walk_ship()
			if s == null or str(me().get("seat", "")) != "" or s.ship_id == done or not s.hp.has(0.0):
				continue
			done = s.ship_id
			tag[0] = str(s.ship_id)
			await wait(1.0)
			var gun := "gun3" if s.design_name.contains("Lighthouse") else "gun1"
			if _qa_opt("gun", "") != "":
				gun = _qa_opt("gun", "")
			var t: Vector3i = Interior.seat_tile(s, gun)
			var near: Array = Interior.reachable(s, my_tile()).keys().filter(func(q): return q.y == t.y and Vector3(q - t).length() < 2.3 and Interior.walkable(s, q))
			near.sort_custom(func(x, y): return Vector3(x - t).length() < Vector3(y - t).length())
			qa("sd", {"walks_to": gun, "ways": near.size(), "ship": s.design_name})
			for q in near:
				await walk_to(q, 20.0, "sd")
				var d: Vector3 = Interior.tile_center(t) - ctl()._walk_pos
				ctl()._walk_yaw = atan2(-d.x, -d.z)
				await wait(0.7)
				qa("sd", {"at": str(my_tile()), "seat_tile": str(Interior.seat_tile(s, gun)), "free": arena.nearest_free_seat(s, ctl()._walk_pos), "info": str(ctl().walk_info).left(300)})
				if arena.nearest_free_seat(s, ctl()._walk_pos) == gun:
					break
			qa("sd", {"ROW": str(ctl().walk_info.get("acts", [])).left(400), "price": SF.price(s, gun).map(func(i): return s.types[i]), "dark": SF.dark(s, gun)})
			await shot("sd_row_%d" % s.ship_id)
			await tap(Keybinds.key("man"))
			await wait(0.7)
			await shot("sd_sat_%d" % s.ship_id)
			qa("sd", {"seat": me().get("seat", "")})
			for k in 5:
				await wait(4.0)
				await shot("sd_sat_%d_%d" % [s.ship_id, k])
		return
	while arena.crew.keys().filter(func(q): return BotBoard.person(arena.crew[q])).size() < 2:
		await get_tree().physics_frame
	await wait(18.0)
	var gx = arena.galaxy
	var home: int = int(arena.economy.sys_of(_base_of(int(me().team))))
	var at: Vector3 = gx.system(home).jumps.values()[0] * 0.8
	var fr: int = arena.crew.keys().filter(func(q): return q != multiplayer.get_unique_id() and BotBoard.person(arena.crew[q]))[0]
	for leg in _qa_opt("legs", "beacon,light,fight").split(","):
		tag[0] = leg
		at += Vector3(0, 1500, 0)
		var name := "Lighthouse" if leg.begins_with("light") else "Beacon"
		var gun := "gun3" if name == "Lighthouse" else "gun1"
		var s = await scene_ship(name, home, at, at * 0.5)
		stock_ship(s)
		var brains := range(s.types.size()).filter(func(i): return s.types[i] in Defs.BRAINS)
		brains.sort_custom(func(a, b): return Defs.MODULES[s.types[a]].cp_supply > Defs.MODULES[s.types[b]].cp_supply)
		var pal := func() -> void:
			var t: Vector3i = Interior.seat_tile(s, gun)
			var sp: Array = Interior.reachable(s, t).keys().filter(func(q): return q.y == t.y and Vector3(q - t).length() > 1.9 and Vector3(q - t).length() < 5.0 and Interior.walkable(s, q))
			arena._put_on_foot(fr, s.ship_id, Interior.tile_center(sp[-1]))
			arena._sync_crew.rpc(arena.crew)
		s.damage_module(brains[0], 99999.0, 0.0, arena)
		await wait(1.0)
		for k in 5:
			if SO.name_of(s).begins_with("SHIELDS"):
				break
			await tap(KEY_P)
			await wait(0.7)
		qa("sd", {"leg": leg, "ship": name, "p": SO.name_of(s), "seat": me().get("seat", ""), "broken": s.types[brains[0]]})
		await shot("sd_%s_before" % leg)
		var foe: Node = null
		if leg == "fight":
			foe = arena.ships[arena.spawn_design(1 - int(me().team), "Ranger", s.global_position - s.global_basis.z * 420.0, 0.0, 2, DesignLib.get_design("Ranger"), home)]
			stock_ship(foe)
			await wait(2.0)
		pal.call()
		var t0 := now_s()
		var sat := -1.0
		var pressed := false
		var pics := 0
		while now_s() - t0 < 75.0 and s.alive:
			await get_tree().physics_frame
			if sat < 0.0 and gun in Array(s.manned_seats):
				sat = now_s()
				await wait(0.5)
				await shot("sd_%s_sat" % leg)
			if foe != null and is_instance_valid(foe) and foe.alive:
				ctl().set("_head", null)
				if Engine.get_physics_frames() % 40 == 0:
					await click(MOUSE_BUTTON_LEFT)
			if sat > 0.0 and not pressed and now_s() - sat > 7.0 and leg != "beacon":
				pressed = true
				for k in 5:
					if SO.name_of(s).begins_with("GUNS"):
						break
					await tap(KEY_P)
					await wait(0.7)
				qa("sd", {"leg": leg, "P_NOW": SO.name_of(s)})
				await shot("sd_%s_guns" % leg)
			if sat > 0.0 and now_s() - sat > pics * 4.0 + 2.0 and pics < 5:
				pics += 1
				await shot("sd_%s_%d" % [leg, pics])
			if sat > 0.0 and now_s() - sat > 22.0:
				break
		if foe != null and is_instance_valid(foe) and foe.alive:
			arena.ships.erase(foe.ship_id)
			foe.alive = false
			foe.queue_free()
	qa("sd", {"END": true})
	await wait(2.0)


## The saw by hand (weapons' saw-show). --qa-foe=Ranger|Prospector --qa-start=900.
## A person in the Sawfish: go in behind a boost, grapple, hold G; go home once rooms are
## cut and the ship has had enough, or the arm is gone.
func scene_sawhand() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var S: GDScript = load("res://scripts/combat/saws.gd")
	var home: int = int(arena.economy.sys_of(_base_of(int(me().team))))
	var at: Vector3 = gx.system(home).jumps.values()[0] * float(_qa_opt("at", "0.8"))
	var s = await scene_ship("Sawfish", home, at, at * 0.5)
	stock_ship(s)
	ctl().said.connect(func(t): qa("said", {"text": str(t).replace("\n", " / ")}))
	var f: Node = arena.ships[arena.spawn_design(1 - int(me().team), _qa_opt("foe", "Ranger"), s.global_position + (-s.global_basis.z).rotated(Vector3.UP, deg_to_rad(float(_qa_opt("side", "0")))) * float(_qa_opt("start", "900")), s.rotation.y + PI, 2, DesignLib.get_design(_qa_opt("foe", "Ranger")), home)]
	stock_ship(f)
	_foe_people(f, s)
	f.set_meta("sd", true)
	var hunt := func() -> void:   # it hunts me, as a raider that met me does
		if is_instance_valid(f) and f.alive and is_instance_valid(s) and s.alive:
			arena.match_rules._bot_state[f.ship_id] = {"goal": "hunt", "dest": s.global_position, "sys": home, "at": 1e9}
	get_tree().physics_frame.connect(hunt)
	var gone := {}          # parts of theirs already lost
	var rooms := []         # parts the disc took, no armour
	var last_cut := -9.0
	var arm_gone := -1.0
	var t0 := now_s()
	var told := -9.0
	var words := {}
	var cuts := 0.0
	var home_why := ""
	var home_t := 0.0
	var free_t := -1.0
	var hooks := 0
	var held := false
	while now_s() - t0 < 240.0 and is_instance_valid(s) and s.alive and is_instance_valid(f) and f.alive:
		await get_tree().physics_frame
		var gap: float = s.global_position.distance_to(f.global_position) - s.radius - f.radius
		if s.saws.size() > 0 and int(s.saws[1]) == f.ship_id:
			last_cut = now_s()
			cuts += get_physics_process_delta_time()
		for i in f.types.size():
			if f.hp[i] <= 0.0 and not gone.has(i):
				gone[i] = true
				if now_s() - last_cut < 1.0 and not Defs.family(f.types[i]) in ["armor", "hull"] and not f.types[i] in ["armor", "hull", "wedge"]:
					rooms.append(f.types[i])
					qa("sh", {"ROOM": f.types[i], "s": snappedf(now_s() - t0, 0.1), "rooms": rooms.size()})
		if "--qa-armoff" in OS.get_cmdline_user_args() and gap < 60.0 and not S.arms(s).is_empty():   # staged: shot off as I arrive
			s.damage_module(S.arms(s)[0], 99999.0, 0.0, arena)
		if S.arms(s).is_empty() and arm_gone < 0.0:
			arm_gone = snappedf(now_s() - t0, 0.1)
			qa("sh", {"ARM_GONE": arm_gone, "hull": snappedf(s.health_fraction(), 0.01), "rooms": rooms.size()})
		var on: bool = s.hook_on.begins_with("ship:%d:" % f.ship_id)
		if on and not held:
			hooks += 1
		held = on
		for w in (_screen_words() if Engine.get_physics_frames() % 40 == 0 else []):
			if ("saw" in w.to_lower() or "reel" in w.to_lower() or "hook" in w.to_lower() or "grapple" in w.to_lower()) and not words.has(w):
				words[w] = snappedf(now_s() - t0, 0.1)
		if now_s() - told > 4.0:
			told = now_s()
			qa("sh", {"s": snappedf(now_s() - t0, 0.1), "gap": roundi(gap), "v": roundi(s.velocity.length()), "hook": on, "cut_s": snappedf(cuts, 0.1), "rooms": rooms.size(), "hull": snappedf(s.health_fraction(), 0.01), "foe": snappedf(f.health_fraction(), 0.01), "home": home_why, "foe_aims": f.target_id == s.ship_id, "foe_shot_ago": snappedf(now_s() - float(f.get_meta("last_fire", -99.0)), 0.1), "foe_v": roundi(f.velocity.length()), "foe_boosts": f.boosting})
			await shot("sh") if _qa_opt("pics", "0") == "1" else null
		if home_why == "":
			if arm_gone >= 0.0:
				home_why = "arm gone"
			elif s.health_fraction() < 0.6:
				home_why = "hull"
			elif rooms.size() >= int(_qa_opt("enough", "4")) and now_s() - last_cut > 3.0:
				home_why = "enough cut"
			elif s.count_brains() > 0 and range(s.types.size()).any(func(i): return s.types[i] in Defs.BRAINS and s.hp[i] > 0.0 and s.hp[i] < 0.4 * s.max_hp[i]):
				home_why = "cockpit under 40 %"
			if home_why != "":
				home_t = now_s()
				qa("sh", {"HOME": home_why, "s": snappedf(now_s() - t0, 0.1), "rooms": rooms, "hull": snappedf(s.health_fraction(), 0.01), "gap": roundi(gap)})
				key(KEY_G, false)
				key(KEY_S, false)
				key(KEY_SHIFT, false)
				if ctl().pilot_locked():
					await click(MOUSE_BUTTON_RIGHT)
				await shot("sh_home")
		if home_why != "":
			var away: Vector3 = (s.global_position - f.global_position).normalized()
			steer_to(s.global_position + away * 500.0)
			var good: bool = (-s.global_basis.z).dot(away) > 0.4
			key(KEY_W, good)
			key(KEY_S, not good and (-s.global_basis.z).dot(away) < -0.3)
			# SHIFT boosts here; let go and pressed again each 6 s, it becomes a cruise once the enemy is far enough.
			key(KEY_SHIFT, fmod(now_s() - home_t, 6.0) > 0.4)
			if on and Engine.get_physics_frames() % 30 == 0 and s.seat_full_charge("helm") >= 0.99:   # CLICK lets the line go
				await click(MOUSE_BUTTON_LEFT)
			if on and fmod(now_s() - home_t, 3.0) < 0.05:
				qa("sh", {"line_still_on": true, "acts": _key_words().slice(0, 6)})
			if gap > 3000.0:
				free_t = now_s() - home_t
				break
			if now_s() - home_t > 100.0:
				break
			continue
		var can: bool = rad_to_deg((-s.global_basis.z).angle_to(f.global_position - s.global_position)) < 7.0
		key(KEY_G, on or gap < 6.0)
		var closing: float = (s.velocity - f.velocity).dot((f.global_position - s.global_position).normalized())
		var pace: float = clampf((gap + 6.0) / 3.0, 3.0, 45.0)
		key(KEY_S, closing > pace + 3.0)
		key(KEY_W, closing < pace)
		key(KEY_SHIFT, gap > 25.0 and closing < pace)
		steer_to(f.global_position + (f.velocity - s.velocity) * 0.4)
		if not on and s.seat_full_charge("helm") >= 1.0 and can and gap < 190.0 and Engine.get_physics_frames() % 6 == 0:
			await click(MOUSE_BUTTON_LEFT)
	for q in [KEY_W, KEY_S, KEY_SHIFT, KEY_G]:
		key(q, false)
	var up: bool = is_instance_valid(s) and s.alive
	var fup: bool = is_instance_valid(f) and f.alive
	qa("sh", {"END": true, "foe": _qa_opt("foe", "Ranger"), "secs": roundi(now_s() - t0), "rooms": rooms, "cut_s": snappedf(cuts, 0.1), "hooks": hooks, "arm_gone": arm_gone, "home_why": home_why, "me_up": up, "hull": snappedf(s.health_fraction(), 0.01) if up else 0.0, "foe_up": fup, "foe_hull": snappedf(f.health_fraction(), 0.01) if fup else 0.0, "away_s": snappedf(free_t, 0.1), "gap": roundi(s.global_position.distance_to(f.global_position)) if up and fup else -1, "words": words})
	await shot("sh_end")


## A person in a Ranger, hooked by a bot Sawfish. --qa-late=1.5|5: seconds after the first plate
## until I do what it says (the keys that stand there).
func scene_sawflee() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var S: GDScript = load("res://scripts/combat/saws.gd")
	var home: int = int(arena.economy.sys_of(_base_of(int(me().team))))
	var at: Vector3 = gx.system(home).jumps.values()[0] * float(_qa_opt("at", "0.8"))
	var s = await scene_ship("Ranger", home, at, at * 0.5)
	stock_ship(s)
	ctl().said.connect(func(t): qa("said", {"text": str(t).replace("\n", " / ")}))
	var f: Node = arena.ships[arena.spawn_design(1 - int(me().team), "Sawfish", s.global_position + (-s.global_basis.z).rotated(Vector3.UP, deg_to_rad(float(_qa_opt("side", "0")))) * float(_qa_opt("start", "420")), s.rotation.y + PI, 2, DesignLib.get_design("Sawfish"), home)]
	stock_ship(f)
	_foe_people(f, s)
	var hunt := func() -> void:   # it hunts me, as a raider that met me does
		if is_instance_valid(f) and f.alive and is_instance_valid(s) and s.alive:
			arena.match_rules._bot_state[f.ship_id] = {"goal": "hunt", "dest": s.global_position, "sys": home, "at": 1e9}
	get_tree().physics_frame.connect(hunt)
	var late := float(_qa_opt("late", "1.5"))
	var t0 := now_s()
	var plate := -1.0
	var pulled := -1.0
	var acts := false
	var lost0 := []
	var gone := {}
	var txt := ""
	var latched := false
	var free := -1.0
	var first := -1.0
	var arm_off := -1.0
	var again := 0
	var clear := -1.0
	var told := -9.0
	var log := []
	var h0 := 1.0
	var marked := false
	while now_s() - t0 < 120.0 and is_instance_valid(s) and s.alive and is_instance_valid(f) and f.alive:
		await get_tree().physics_frame
		var gap: float = s.global_position.distance_to(f.global_position) - s.radius - f.radius
		for i in s.types.size():
			if s.hp[i] <= 0.0 and not gone.has(i):
				gone[i] = true
				if plate > 0.0:
					log.append([snappedf(now_s() - plate, 0.1), s.types[i]])
		if not latched and gap < 110.0 and f.hook_on == "" and "--qa-hook" in OS.get_cmdline_user_args():
			latched = true
			var bite: int = range(s.types.size()).filter(func(i): return s.hp[i] > 0.0 and s.types[i] == "thruster").front()
			ShipSystems.hook_latch(f, "helm", s, bite, arena)
			qa("sf2", {"latched_by_script": true})
		var said: String = ctl()._incoming.text if ctl()._incoming.visible else ""
		var it: bool = "SAW" in said.to_upper()
		if it and plate < 0.0:
			plate = now_s()
			h0 = s.health_fraction()
			qa("sf2", {"PLATE": said.replace("\n", " / "), "s": snappedf(now_s() - t0, 0.1), "gap": roundi(gap), "hook": f.hook_on})
			await shot("sf2_plate")
		if it and said != txt:
			txt = said
			qa("sf2", {"text": said.replace("\n", " / "), "after": snappedf(now_s() - plate, 0.1), "gap": roundi(gap), "biting": not S.on_us(s, arena).is_empty(), "hook": f.hook_on != ""})
			await shot("sf2_text")
		if now_s() - told > 5.0 and plate < 0.0:
			told = now_s()
			qa("sf2", {"before": snappedf(now_s() - t0, 0.1), "gap": roundi(gap), "aims": f.target_id == s.ship_id, "v": roundi(f.velocity.length())})
		if now_s() - told > 2.0 and plate > 0.0:
			told = now_s()
			qa("sf2", {"after": snappedf(now_s() - plate, 0.1), "gap": roundi(gap), "hook": f.hook_on != "", "biting": not S.on_us(s, arena).is_empty(), "hull": snappedf(s.health_fraction(), 0.01), "lost": log.size(), "acts": acts, "v": roundi(s.velocity.length()), "boost": s.boosting, "nose": roundi(nose_error()), "lock": ctl().pilot_locked(), "volleys": ctl()._volley, "charge": snappedf(s.seat_full_charge("helm"), 0.1), "shot_ago": snappedf(now_s() - float(s.get_meta("last_fire", -99.0)), 0.1), "foe": snappedf(f.health_fraction(), 0.01)})
			await shot("sf2_run") if _qa_opt("pics", "0") == "1" else null
		if plate > 0.0 and now_s() - plate > late:
			if not acts:
				acts = true
				if ctl().pilot_locked():
					await click(MOUSE_BUTTON_RIGHT)
			var held: bool = f.hook_on.begins_with("ship:%d:" % s.ship_id) or not S.on_us(s, arena).is_empty()
			if _qa_opt("then", "run") == "shoot":   # locked on all the time: S and SHIFT back off from them, the guns speak
				if held and free > 0.0 and now_s() - plate > free + 1.0:
					again += 1
					free = -1.0
					qa("sf2", {"CAUGHT_AGAIN": snappedf(now_s() - plate, 0.1), "biting": not S.on_us(s, arena).is_empty()})
				elif not held and free < 0.0:
					free = now_s() - plate
					if first < 0.0:
						first = free
						qa("sf2", {"FREE": snappedf(free, 0.1), "after_acting": snappedf(free - late, 0.1), "lost": log.duplicate(), "hull": snappedf(s.health_fraction(), 0.01), "gap": roundi(gap)})
				if S.arms(f).is_empty() and arm_off < 0.0:
					arm_off = now_s() - plate
					qa("sf2", {"ARM_OFF": snappedf(arm_off, 0.1), "gap": roundi(gap)})
				key(KEY_S, gap < 150.0)
				key(KEY_SHIFT, gap < 60.0 or held)
				if _qa_opt("mark", "0") in ["aim", "lock"] and first > 0.0 and now_s() - plate > first + 1.2 and not held and not S.arms(f).is_empty():   # a pilot cannot mark: nose on the sign, no lock, click
					if ctl().pilot_locked() != (_qa_opt("mark", "0") == "lock"):   # lock: locked on, the mouse on the sign; aim: no lock
						await click(MOUSE_BUTTON_RIGHT)
						await wait(0.2)
					var pa: Vector3 = f.global_transform * (S.disc(f, S.arms(f)[0]) * 0.5 + f.cell_pos(S.arms(f)[0]) * 0.5)
					steer_to(pa + (f.velocity - s.velocity) * (gap / 400.0))
					if s.seat_full_charge("helm") >= 1.0 and nose_error_to(pa) < 5.0 and Engine.get_physics_frames() % 6 == 0:
						await click(MOUSE_BUTTON_LEFT)
					if Engine.get_physics_frames() % 60 == 0:
						qa("sf2", {"hits": range(f.types.size()).filter(func(i): return f.hp[i] < float(_sf_hp.get(i, f.hp[i])) - 0.5).map(func(i): return "%s %s -%d" % [f.types[i], f.cells[i], roundi(float(_sf_hp[i]) - f.hp[i])]), "arm_cell": str(f.cells[S.arms(f)[0]]), "volleys": ctl()._volley, "shield_way": f.shield_blocks(s.global_position, pa), "arcs": Array(f.shield_arc_hp).map(func(x): return roundi(x)), "ray": str(ctl()._split.ray_tile(f, s.global_position, (pa - s.global_position).normalized())), "arm_hp": snappedf(f.hp[S.arms(f)[0]] / f.max_hp[S.arms(f)[0]], 0.01), "gap": roundi(gap), "nose_arm": roundi(nose_error_to(pa)), "after": snappedf(now_s() - plate, 0.1)})
						for i in f.types.size():
							_sf_hp[i] = f.hp[i]
					continue
				if not ctl().pilot_locked():
					await click(MOUSE_BUTTON_RIGHT)
					await wait(0.3)
				elif _qa_opt("mark", "0") == "1" and first > 0.0 and now_s() - plate > first + 1.5 and not marked and not S.arms(f).is_empty():
					marked = true
					await _mark_arm(f)
				elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 20.0:
					await click(MOUSE_BUTTON_LEFT)
			elif held:
				if free > 0.0 and now_s() - plate > free + 1.0:
					again += 1
					free = -1.0
					qa("sf2", {"CAUGHT_AGAIN": snappedf(now_s() - plate, 0.1), "biting": not S.on_us(s, arena).is_empty()})
				if ctl().pilot_locked():
					await click(MOUSE_BUTTON_RIGHT)
				var back: bool = S.back_off(s, f)
				if "[S]" in said or "[HOLD S]" in said:
					back = true
				elif "[W]" in said or "[HOLD W]" in said:
					back = false
				key(KEY_S, back)
				key(KEY_W, not back)
				key(KEY_SHIFT, true)
			else:
				if free < 0.0:
					free = now_s() - plate
					if first < 0.0:
						first = free
						qa("sf2", {"FREE": snappedf(free, 0.1), "after_acting": snappedf(free - late, 0.1), "lost": log.duplicate(), "hull": snappedf(s.health_fraction(), 0.01), "gap": roundi(gap)})
				if now_s() - plate < free + 0.8 or gap < 90.0 and not ctl().pilot_locked():   # the same push a moment longer, then the nose off them and away
					if now_s() - plate >= free + 0.8:
						var away: Vector3 = (s.global_position - f.global_position).normalized()
						steer_to(s.global_position + away * 500.0)
						var ahead: bool = (-s.global_basis.z).dot(away) > 0.2
						key(KEY_W, ahead)
						key(KEY_S, not ahead)
					key(KEY_SHIFT, true)
				else:   # far enough: turn on them and shoot the arm's ship
					key(KEY_W, false)
					key(KEY_S, gap < 120.0)
					key(KEY_SHIFT, gap < 60.0)
					if not ctl().pilot_locked():
						await click(MOUSE_BUTTON_RIGHT)
						await wait(0.3)
					elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
						await click(MOUSE_BUTTON_LEFT)
			if gap > 600.0 or now_s() - plate > 75.0:
				clear = now_s() - plate
				break
		elif plate < 0.0:   # fights on, slowly under way, as one who has not seen it coming
			if not ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
				await wait(0.3)
			elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0 and "--qa-shoot" in OS.get_cmdline_user_args():
				await click(MOUSE_BUTTON_LEFT)
	for k in [KEY_W, KEY_SHIFT, KEY_S]:
		key(k, false)
	var up: bool = is_instance_valid(s) and s.alive
	qa("sf2", {"END": true, "late": late, "me_up": up, "hull_before": snappedf(h0, 0.01), "hull": snappedf(s.health_fraction(), 0.01) if up else 0.0, "free": snappedf(first, 0.1), "caught_again": again, "arm_off": snappedf(arm_off, 0.1), "clear": snappedf(clear, 0.1), "lost": log, "foe_hull": snappedf(f.health_fraction(), 0.01) if is_instance_valid(f) and f.alive else 0.0, "foe_up": is_instance_valid(f) and f.alive, "arm": is_instance_valid(f) and f.alive and not S.arms(f).is_empty()})
	await shot("sf2_end")


## An emergency jump away from a frigate, by hand, doing what the screen says.
## --qa-ship=Ranger|Lancer --qa-foe=Vanguard --qa-start=450
func scene_ejumphand() -> void:
	get_window().size = Vector2i(1280, 720)
	var gx = arena.galaxy
	var home: int = int(arena.economy.sys_of(_base_of(int(me().team))))
	var at: Vector3 = gx.system(home).jumps.values()[0] * float(_qa_opt("at", "0.6"))
	var s = await scene_ship(_qa_opt("ship", "Ranger"), home, at, at * 0.5)
	stock_ship(s)
	Storage.current.put(s, "volatiles", 40.0)   # fuel for one jump aboard, as a ship leaves the dock
	qa("ej", {"fuel_ok": arena.jump_fuel_ok(s)})
	ctl().said.connect(func(t): qa("said", {"text": str(t).replace("\n", " / ")}))
	var f: Node = arena.ships[arena.spawn_design(1 - int(me().team), _qa_opt("foe", "Vanguard"), s.global_position + (-s.global_basis.z).rotated(Vector3.UP, deg_to_rad(float(_qa_opt("side", "0")))) * float(_qa_opt("start", "450")), s.rotation.y + PI, 2, DesignLib.get_design(_qa_opt("foe", "Vanguard")), home)]
	stock_ship(f)
	_foe_people(f, s)
	var hunt := func() -> void:
		if is_instance_valid(f) and f.alive and is_instance_valid(s) and s.alive:
			arena.match_rules._bot_state[f.ship_id] = {"goal": "hunt", "dest": s.global_position, "sys": home, "at": 1e9}
	get_tree().physics_frame.connect(hunt)
	var t0 := now_s()
	var hit := -1.0
	var asked := -1.0
	var began := -1.0
	var stops := 0
	var charge0 := 0.0
	var told := -9.0
	var was := []
	var sys0: int = int(s.system)
	while now_s() - t0 < 150.0 and is_instance_valid(s) and s.alive and int(s.system) == sys0:
		await get_tree().physics_frame
		var gap: float = s.global_position.distance_to(f.global_position) if is_instance_valid(f) else -1.0
		if Engine.get_physics_frames() % 30 == 0:
			var w := _screen_words().filter(func(t): return ["JUMP", "jump", "SPACE", "BOOST", "boost", "SHIFT", "TRACTOR", "charg"].any(func(x): return x in t))
			if str(w) != str(was):
				was = w
				qa("ej", {"s": snappedf(now_s() - t0, 0.1), "WORDS": w})
		if now_s() - told > 3.0:
			told = now_s()
			qa("ej", {"s": snappedf(now_s() - t0, 0.1), "gap": roundi(gap), "v": roundi(s.velocity.length()), "charge_left": snappedf(s.jump_charge, 0.1), "hull": snappedf(s.health_fraction(), 0.01), "boost": s.boosting, "note": str(s.jump_note), "foe": snappedf(f.health_fraction(), 0.01), "tractor": str(f.get("tractor_on"))})
			await shot("ej") if _qa_opt("pics", "0") == "1" else null
		if hit < 0.0 and s.health_fraction() < float(_qa_opt("hull", "0.93")):   # it goes badly: away
			hit = now_s()
			if ctl().pilot_locked() and _qa_opt("away", "turn") != "say":
				await click(MOUSE_BUTTON_RIGHT)
		if hit < 0.0:
			if not ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
				await wait(0.3)
			elif s.seat_full_charge("helm") >= 1.0 and nose_error() < 15.0:
				await click(MOUSE_BUTTON_LEFT)
			continue
		if s.jump_charge > 0.0 and began < 0.0:
			began = now_s()
			key(KEY_SPACE, false)
			asked = -1.0
			qa("ej", {"CHARGES": snappedf(s.jump_charge, 0.1), "s": snappedf(now_s() - t0, 0.1), "gap": roundi(gap), "hull": snappedf(s.health_fraction(), 0.01)})
			await shot("ej_charge")
		elif s.jump_charge <= 0.0 and began > 0.0:
			stops += 1
			qa("ej", {"STOPPED": str(s.jump_note), "after": snappedf(now_s() - began, 0.1), "hull": snappedf(s.health_fraction(), 0.01), "words": _screen_words().slice(0, 14)})
			await shot("ej_stopped")
			began = -1.0
			hit = now_s()
		if began < 0.0:   # hold SPACE until it charges, again if it was stopped
			if asked < 0.0:
				asked = now_s()
				key(KEY_SPACE, true)
			elif now_s() - asked > 2.5:
				key(KEY_SPACE, false)
				await wait(0.3)
				asked = -1.0
		var away: Vector3 = (s.global_position - f.global_position).normalized()
		if _qa_opt("away", "turn") == "say":   # the plate: RIGHT CLICK LOCK ON, THEN HOLD S, and HOLD SHIFT from the key row
			if not ctl().pilot_locked():
				await click(MOUSE_BUTTON_RIGHT)
				await wait(0.3)
			key(KEY_S, true)
			key(KEY_SHIFT, true)
			continue
		if _qa_opt("away", "turn") == "back":   # bow on, S and SHIFT
			steer_to(s.global_position - away * 500.0)
			key(KEY_S, true)
			key(KEY_SHIFT, true)
			continue
		steer_to(s.global_position + away * 500.0)
		var good: bool = (-s.global_basis.z).dot(away) > 0.3
		key(KEY_W, good)
		key(KEY_S, not good and (-s.global_basis.z).dot(away) < -0.3)
		key(KEY_SHIFT, true)
	for k in [KEY_W, KEY_S, KEY_SHIFT, KEY_SPACE]:
		key(k, false)
	var up: bool = is_instance_valid(s) and s.alive
	qa("ej", {"END": true, "ship": _qa_opt("ship", "Ranger"), "home": up and int(s.system) != sys0, "me_up": up, "secs": roundi(now_s() - t0), "stops": stops, "hull": snappedf(s.health_fraction(), 0.01) if up else 0.0, "fled_s": snappedf(now_s() - hit, 0.1) if hit > 0.0 else -1.0})
	await shot("ej_end")


## The shipyard on one page, for its words: --qa-page=KIT (its category as the panel names it).
func scene_yardpage() -> void:
	get_window().size = Vector2i(1280, 720)
	while ship() == null:
		await get_tree().physics_frame
	await wait(3.0)
	var y := _yard_panel()
	if y == null:
		y = arena.find_children("*", "", true, false).filter(func(n): return n.has_method("_draw_kit"))[0]
	y.open()
	await wait(1.0)
	for h in y._hits:
		qa("hit", {"h": str(h).left(120)})
	for page in _qa_opt("page", "FIELD POST").split(","):
		y.category = page
		y.selected = ""
		y._user_picked = true
		await wait(1.0)
		await shot("page_" + page.replace(" ", "_"))


## Right click on the enemy's saw arm in the target window, as a person does who reads
## "shoot the saw arm": the mouse goes over the picture until the arm is under it.
func _mark_arm(f: Node) -> bool:
	var S: GDScript = load("res://scripts/combat/saws.gd")
	var t0 := now_s()
	await tap(KEY_Z)
	await wait(0.4)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var got := false
	var seen := {}
	for pass_n in 1:
		var rc: Rect2 = ctl()._split._rects[1]
		if rc.size.x < 10.0:
			break
		for q in 160:
			var at := rc.position + rc.size * Vector2((q % 16 + 0.5) / 16.0, (q / 16 + 0.5) / 10.0)
			Input.warp_mouse(at)
			var m := InputEventMouseMotion.new()
			m.position = at
			m.global_position = at
			Input.parse_input_event(m)
			await frames(1)
			var over: int = ctl()._split.hover_tile
			seen[over] = true
			if over >= 0 and over in S.arms(f):
				for down in [true, false]:
					var e := InputEventMouseButton.new()
					e.button_index = MOUSE_BUTTON_RIGHT
					e.position = at
					e.global_position = at
					e.pressed = down
					Input.parse_input_event(e)
					await frames(2)
				await wait(0.2)
				got = ship() != null and ship().target_module in S.arms(f)
				break
		if got:
			break
	await tap(KEY_Z)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	qa("sf2", {"tiles": seen.keys(), "arm": S.arms(f), "aim": ship().target_module if ship() != null else -9, "MARKED_ARM": got, "took": snappedf(now_s() - t0, 0.1), "rect": str(ctl()._split._rects[1])})
	return got


## I wake at home where there is no air (--qa-legs=room: the room and what lies within --qa-hole=4
## tiles, all: everywhere). How long is it black, what do I lose, do I live if I walk at once?
## STAGED: the air, my death. --qa-idle=5: seconds I stand still first.
func scene_wakeair() -> void:
	get_window().size = Vector2i(1280, 720)
	while ship() == null:
		await get_tree().physics_frame
	await wait(2.0)
	var b: Node = _base_of(int(me().team))
	ctl().said.connect(func(t): if not "enemy Core" in str(t): qa("wa", {"SAID": str(t).replace("\n", " / ")}))
	var pid: int = multiplayer.get_unique_id()
	for leg in _qa_opt("legs", "room,all").split(","):
		var no_air := {}
		var hold := func() -> void:
			for t in no_air:
				b.air[t] = 0.0
				if not b.breaches.has(t) and no_air[t] == 2:
					b.breaches[t] = 0.0
		get_tree().physics_frame.connect(hold)
		if leg == "all":
			for t in Interior.tiles(b):
				no_air[t] = 1
		if _qa_opt("medbay", "") == "broken":
			for i in b.types.size():
				if b.types[i] == "medbay":
					b.damage_module(i, 99999.0, 0.0, arena)
		arena._kill(pid, "shot")
		arena._sync_crew.rpc(arena.crew)
		for o in arena.ships.values():   # no other bed than the Outpost's
			if is_instance_valid(o) and o.alive and o.team == b.team and o != b:
				for i in o.types.size():
					if o.types[i] in Defs.BRAINS or o.types[i] == "medbay":
						o.damage_module(i, 99999.0, 0.0, arena)
		var d0 := now_s()
		while float(me().get("dead", 0.0)) <= 0.0 and now_s() - d0 < 3.0:
			await get_tree().physics_frame
		while float(me().get("dead", 0.0)) > 0.0 or walk_ship() == null:
			if now_s() - d0 > 120.0:
				break
			await get_tree().physics_frame
		var w0 := now_s()
		var from: Vector3i = my_tile() if has_method("my_tile") else Interior.tile_of(me().at)
		if leg == "room":
			for t in Interior.tiles(b):
				if Vector3(t - from).length() <= float(_qa_opt("hole", "4")):
					no_air[t] = 1
		no_air[from] = 2
		hold.call()
		var hp0: float = float(me().hp)
		qa("wa", {"leg": leg, "WOKE_after": snappedf(w0 - d0, 0.1), "in": walk_ship().display_name() if walk_ship() != null else "?", "tile": str(from), "hp": hp0, "no_air_tiles": no_air.size(), "of": Interior.tiles(b).size()})
		var log := func() -> void:
			var last := -1.0
			for k in 90:
				await get_tree().create_timer(0.25).timeout
				if float(me().get("dead", 0.0)) > 0.0:
					qa("wa", {"DEAD": snappedf(now_s() - w0, 0.1), "cause": str(me().get("cause", ""))})
					return
				var img: Image = get_viewport().get_texture().get_image() if k < 16 else null
				var lum := -1.0
				if img != null:
					img.resize(32, 18)
					lum = 0.0
					for x in 32:
						for y in 18:
							lum += img.get_pixel(x, y).get_luminance() / 576.0
				if k < 16 or absf(float(me().hp) - last) > 8.0:
					last = float(me().hp)
					qa("wa", {"s": snappedf(now_s() - w0, 0.2), "hp": roundi(last), "bright": snappedf(lum, 0.001), "air_here": roundi(float(b.air.get(my_tile(), 100.0))) if walk_ship() != null else -1})
				if k in [0, 1, 2, 3, 4, 7, 12, 24, 48]:
					shot("wa_%s_%02d" % [leg, k])
		log.call()
		await wait(float(_qa_opt("idle", "0")) + 0.6)
		var walk: Array = Interior.tiles(b).keys().filter(func(k): return Interior.walkable(b, k) and not no_air.has(k) and float(b.air.get(k, 100.0)) > 50.0 and not path_to(b, from, k).is_empty())
		walk.sort_custom(func(x, y): return path_to(b, from, x).size() < path_to(b, from, y).size())
		qa("wa", {"leg": leg, "nearest_air": str(walk[0]) if not walk.is_empty() else "nowhere", "tiles_away": path_to(b, from, walk[0]).size() if not walk.is_empty() else -1, "words": _screen_words().slice(0, 25)})
		if not walk.is_empty():
			var ok := await walk_to(walk[0], 28.0, "to air")
			qa("wa", {"leg": leg, "IN_AIR": ok, "after": snappedf(now_s() - w0, 0.1), "hp": roundi(float(me().hp)), "dead": float(me().get("dead", 0.0)) > 0.0})
			await wait(3.0)
		else:
			while now_s() - w0 < 40.0 and float(me().get("dead", 0.0)) <= 0.0:
				await get_tree().physics_frame
		qa("wa", {"leg": leg, "END": true, "s": snappedf(now_s() - w0, 0.1), "hp": roundi(float(me().hp)), "dead": float(me().get("dead", 0.0)) > 0.0, "words": _screen_words().slice(0, 25)})
		get_tree().physics_frame.disconnect(hold)
		b.breaches.clear()
		for t in b.air:
			b.air[t] = 100.0
		while float(me().get("dead", 0.0)) > 0.0:
			await get_tree().physics_frame
		await wait(2.0)


## The second person at home during a raid: on foot, mends what matters most, fires and holes
## where it stands first. One job a call. Counts what it did.
var _mend_on := false
var _mended := {}
func _m_mend_base(b: Node) -> bool:
	if b == null or not b.alive:
		return false
	_m_do("defending")
	if walk_ship() != b:
		if str(me().get("seat", "")) != "":
			await tap(Keybinds.key("man"))
			await wait(0.6)
		if walk_ship() != b:   # my own ship: home the usual way
			return await _m_base_gun(b)
	var RANK := {"reactor": 0, "laser_heavy": 1, "shield": 2, "battery": 3, "command": 3, "bridge": 3}
	var want: Array = range(b.types.size()).filter(func(i): return b.hp[i] < b.max_hp[i] * 0.7 and not b.ghost[i] and not b.types[i] in ["hull", "armor", "wedge", "door"] and not str(b.types[i]).begins_with("armor") and not _mend_skip.has(i))
	want.sort_custom(func(x, y):
		var rx: int = RANK.get(str(b.types[x]).trim_suffix("_s"), 5)
		var ry: int = RANK.get(str(b.types[y]).trim_suffix("_s"), 5)
		return rx < ry if rx != ry else Vector3(tile_of_module(b, x) - my_tile()).length() < Vector3(tile_of_module(b, y) - my_tile()).length())
	if now_s() - _mend_said > 10.0:
		_mend_said = now_s()
		qa("mend", {"broken": want.map(func(i): return "%s %.2f" % [b.types[i], b.hp[i] / b.max_hp[i]]).slice(0, 8), "fires": b.fires.size(), "holes": b.breaches.size(), "hp": roundi(float(me().hp)), "done": _mended, "base": snappedf(b.health_fraction(), 0.01)})
	if want.is_empty():
		var spots: Array = b.fires.keys() + b.breaches.keys()
		if spots.is_empty() or _mend_skip.has(str(spots[0])):
			await wait(1.0)
			await _m_tick()
			return true
		var sp: Vector3i = spots[0]
		if await walk_to(sp, 15.0, "to_hole") or my_tile() == sp:
			key(Keybinds.key("fix"), true)
			var t1 := now_s()
			while now_s() - t1 < 12.0 and alive_on_ship() and (b.fires.has(sp) or b.breaches.has(sp)):
				await get_tree().physics_frame
				await _m_tick()
			key(Keybinds.key("fix"), false)
			_mended["holes and fires"] = int(_mended.get("holes and fires", 0)) + 1
		else:
			_mend_skip[str(sp)] = 1
		return true
	var i: int = want[0]
	var had: float = b.hp[i]
	var t := tile_of_module(b, i)
	if t.x > 900 or not await walk_to(t, 20.0, "to_mend") and my_tile() != t:
		_mend_skip[i] = 1
		return true
	var t2 := now_s()
	key(Keybinds.key("fix"), true)
	while now_s() - t2 < 15.0 and alive_on_ship() and b.hp[i] < b.max_hp[i] * 0.95 and float(me().hp) > 25.0:
		await get_tree().physics_frame
		await _m_tick()
	key(Keybinds.key("fix"), false)
	if b.hp[i] <= had:
		_mend_skip[i] = 1
		qa("mend", {"NO_USE": b.types[i], "secs": snappedf(now_s() - t2, 0.1), "tile": str(t), "me": str(my_tile()), "acts": _key_words().slice(0, 5)})
	else:
		_mended[b.types[i]] = int(_mended.get(b.types[i], 0)) + roundi(b.hp[i] - had)
	return true
var _mend_said := -99.0
var _mend_skip := {}


## The shipyard opened in the first second by whoever joins, page by page (strange_warn.gd:99).
func scene_yardearly() -> void:
	while me().is_empty():
		await get_tree().process_frame
	var t0 := now_s()
	await tap(KEY_Y)
	var y := _yard_panel()
	for k in 60:
		if y != null and y.visible:
			break
		await tap(KEY_Y)
		await wait(0.3)
		y = _yard_panel()
	qa("ye", {"host": multiplayer.is_server(), "open_after": snappedf(now_s() - t0, 0.1), "open": y != null and y.visible})
	while now_s() - t0 < 30.0 and y != null:
		for page in y.CATEGORY_ORDER:
			y.category = page
			await wait(0.25)
	qa("ye", {"END": true, "pages": y.CATEGORY_ORDER.size() if y != null else 0})
	await wait(12.0 if multiplayer.is_server() else 0.5)

var _sf_hp := {}


## --qa-scene=dekeys: Y held slides, Y tapped opens the yard, in flight, locked on, at a gun; Z at a gun.
func scene_dekeys() -> void:
	var home: int = int(arena.economy.sys_of(_base_of(int(me().team))))
	var at: Vector3 = arena.galaxy.system(home).jumps.values()[0] * 0.6
	var s = await scene_ship(_qa_opt("ship", "Ranger"), home, at, at * 0.5)
	stock_ship(s)
	await wait(2.0)
	for lap in [["held 2 s", 2.0], ["held 0.4 s", 0.4], ["short", 0.1], ["yard open, short again", 0.1]]:
		var p0: Vector3 = s.global_position
		var side: Vector3 = s.global_basis.x
		key(KEY_Y, true)
		await wait(lap[1])
		key(KEY_Y, false)
		await wait(0.6)
		qa("de", {"y": lap[0], "side_m": snappedf((s.global_position - p0).dot(side), 0.1), "yard": _yard_panel() != null, "seat": me().get("seat", ""), "words": _key_words()})
		await wait(2.0)
	var f: Node = arena.ships[arena.spawn_design(1 - int(me().team), "Dart", s.global_position - s.global_basis.z * 300.0, s.rotation.y, home)]
	await wait(1.0)
	await click(MOUSE_BUTTON_RIGHT)
	await wait(1.0)
	for lap in [["locked, held", 1.0], ["locked, short", 0.1]]:
		var up: Vector3 = s.global_basis.y
		key(KEY_Y, true)
		await wait(lap[1])
		key(KEY_Y, false)
		await wait(0.8)
		qa("de", {"y": lap[0], "locked": ctl().pilot_locked(), "rolled": roundi(rad_to_deg(up.angle_to(s.global_basis.y))), "yard": _yard_panel() != null})
		await wait(1.0)
	var foot: Array = s.seats().filter(func(x): return str(x).begins_with("gun"))
	if not foot.is_empty():
		arena._put_in_seat(1, s.ship_id, foot[0])
		arena._sync_crew.rpc(arena.crew)
		await wait(1.5)
		for lap in [["at a gun", KEY_Y], ["at a gun again", KEY_Y], ["at a gun, Z", KEY_Z]]:
			await tap(lap[1])
			await wait(0.8)
			qa("de", {"y": lap[0], "yard": _yard_panel() != null, "seat": me().get("seat", ""), "words": _screen_words().slice(0, 6)})
	qa("de", {"END": true, "f": is_instance_valid(f)})


## --qa-scene=aimfight [--qa-ship=Ranger --qa-foe=Ranger --qa-legs=range,duel --qa-fly=lock|free]:
## what my guns hit against what my nose points at, then a real fight. --qa-oldaim: each gun
## picks its own part again, as up to v0.24.
func scene_aimfight() -> void:
	if "--qa-oldaim" in OS.get_cmdline_user_args() and "NOSE" in load("res://scripts/combat/gunnery.gd"):
		load("res://scripts/combat/gunnery.gd").NOSE = false
	get_window().size = Vector2i(1280, 720)
	var home: int = int(arena.economy.sys_of(_base_of(int(me().team))))
	var at: Vector3 = arena.galaxy.system(home).jumps.values()[0] * 0.8
	var s = await scene_ship(_qa_opt("ship", "Ranger"), home, at, at * 0.5)
	stock_ship(s)
	var ctx := func() -> bool: return is_instance_valid(s) and s.alive
	if "range" in _qa_opt("legs", "range,duel"):
		for d in [120.0, 300.0]:
			for turn in [PI * 0.5, PI]:   # broadside, nose to nose
				var f: Node = arena.ships[arena.spawn_design(1 - int(me().team), _qa_opt("foe", "Ranger"), s.global_position - s.global_basis.z * (d + s.radius), s.rotation.y + turn, 0, {}, home)]
				f.set_meta("lab_crew", "empty")
				await wait(1.0)
				var spots: Array = range(f.types.size()).filter(func(i): return f.hp[i] > 0.0 and f.types[i] in ["helm", "thruster", "reactor", "reactor_s", "laser", "laser_lite", "cannon", "storage", "storage_s", "nose"])
				spots = spots.slice(0, 40).filter(func(i): return spots.find(i) % maxi(1, spots.size() / 5) == 0)
				var sum := [0.0, 0.0, 0.0]   # on the pointed part, beside it, elsewhere
				if _qa_opt("range", "free") != "free":   # lock: held on by the lock; once: locked and let go
					for n in 2 if _qa_opt("range", "free") == "once" else 1:
						steer_to(f.global_position)
						await wait(1.0)
						await click(MOUSE_BUTTON_RIGHT)
						await wait(0.6)
				for i in spots:
					for k in f.types.size():   # whole and bare each time
						f.hp[k] = f.max_hp[k] if "max_hp" in f else f.hp[k]
					var bare: Array = range(f.types.size()).filter(func(k): return "shield" in f.types[k])
					for k in bare:
						f.hp[k] = 0.0
					var want: Vector3 = f.global_transform * f.cell_pos(i)
					var t0 := now_s()
					while now_s() - t0 < 6.0 and nose_error_to(want) > 0.4 and ctx.call():
						steer_to(want)
						await get_tree().physics_frame
					var h0: Array = Array(f.hp)
					var v0: float = now_s()
					var n := 0
					while now_s() - v0 < 11.0 and ctx.call():
						steer_to(want)
						if s.seat_full_charge("helm") >= 1.0 and nose_error_to(want) < 0.8:
							await click(MOUSE_BUTTON_LEFT)
							n += 1
							await wait(0.8)
						await get_tree().physics_frame
					var on := 0.0
					var near := 0.0
					var off := 0.0
					for k in f.types.size():
						var lost: float = float(h0[k]) - f.hp[k]
						if lost <= 0.3:
							continue
						if k == i:
							on += lost
						elif f.cell_pos(k).distance_to(f.cell_pos(i)) < f.CELL * 1.8:
							near += lost
						else:
							off += lost
					sum = [sum[0] + on, sum[1] + near, sum[2] + off]
					qa("aim", {"at": "%s %s" % [f.types[i], f.cells[i]], "gap": d, "turn": roundi(rad_to_deg(turn)), "err": snappedf(nose_error_to(want), 0.1), "volleys": n, "on": roundi(on), "beside": roundi(near), "off": roundi(off), "locked": ctl().pilot_locked(), "target": s.target_id == f.ship_id})
				qa("aim_sum", {"gap": d, "turn": roundi(rad_to_deg(turn)), "on_beside_off": sum.map(func(x): return roundi(x))})
				f.damage_module(0, 1.0, 0.0, arena)
				arena.remove_ship(f.ship_id) if arena.has_method("remove_ship") else f.set("global_position", f.global_position + Vector3(0, 9000, 0))
				await wait(1.0)
	if "duel" in _qa_opt("legs", "range,duel"):
		var f2: Node = arena.ships[arena.spawn_design(1 - int(me().team), _qa_opt("foe", "Ranger"), s.global_position - s.global_basis.z * 700.0, s.rotation.y + PI, 0, {}, home)]
		stock_ship(f2)
		_foe_people(f2, s)
		_raid = {"haul": [], "ships": [], "fetch": []}   # even: as many hands on both ships
		_raid_people(f2, true, 2, 1.0)
		_raid_people(s, false, 2, 1.0)
		var t1 := now_s()
		if _qa_opt("fly", "lock") == "lock":
			while now_s() - t1 < 180.0 and ctx.call() and is_instance_valid(f2) and f2.alive:
				await phase_pilot(20.0)
		else:   # a newcomer: never locks, nose on them, holds the button
			var vol := 0
			while now_s() - t1 < 180.0 and ctx.call() and is_instance_valid(f2) and f2.alive:
				var gap: float = s.global_position.distance_to(f2.global_position)
				steer_to(f2.global_position + (f2.velocity - s.velocity) * (gap / 480.0))
				key(KEY_W, gap > 220.0)
				key(KEY_S, gap < 120.0)
				var spot2: Vector3 = f2.global_position + (f2.velocity - s.velocity) * (gap / 450.0)
				if s.seat_full_charge("helm") >= 1.0 and nose_error_to(spot2) < float(_qa_opt("steady", "6")):   # 6 = sloppy, 1.5 = waits for the ship to come under the nose
					var hp0: float = Array(f2.hp).reduce(func(x, y): return x + y, 0.0)
					await click(MOUSE_BUTTON_LEFT)
					vol += 1
					qa("free_shot", {"gap": roundi(gap), "off_deg": snappedf(nose_error_to(spot2), 0.1), "ship_deg": snappedf(rad_to_deg(atan(f2.radius / gap)), 0.1), "target": s.target_id, "their_v": roundi(f2.velocity.length()), "hp": roundi(hp0), "words": _screen_words().filter(func(w): return "LOCK" in str(w).to_upper() or "CLICK" in str(w).to_upper()).slice(0, 3)})
					await wait(0.3)
				await get_tree().physics_frame
				await tick("duel")
			qa("aim_free", {"volleys": vol})
		qa("aim_duel", {"ship": _qa_opt("ship", "Ranger"), "foe": _qa_opt("foe", "Ranger"), "fly": _qa_opt("fly", "lock"), "secs": roundi(now_s() - t1), "me": snappedf(s.health_fraction(), 0.01) if ctx.call() else 0.0, "them": snappedf(f2.health_fraction(), 0.01) if is_instance_valid(f2) and f2.alive else 0.0})


## --qa-scene=lessonfly --tutorial=N: any lesson read card by card and flown to its end, pictures
## of every step before, while and after; the keys are the lesson's own solvers, the yard page by mouse.
func scene_lessonfly() -> void:
	var tut: Node = arena.tutorial
	while tut.lesson == null or tut.step_i < 0 or not tut.step().get("card", false):
		await get_tree().physics_frame
	var les: Node = tut.lesson
	get_window().size = Vector2i(1280, 720)
	var t0 := now_s()
	var last := -1
	while now_s() - t0 < 1200.0 and tut.step_i < tut.steps.size() and not tut.free_play:
		if tut.step_i < 0 or tut.step_i == last:
			await get_tree().physics_frame
			continue
		last = tut.step_i
		var st: Dictionary = tut.step()
		var id: String = str(st.id)
		var g0 := now_s()
		await wait(1.0 + (str(st.get("title", "")) + " " + str(st.text)).split(" ", false).size() / 3.5)
		await shot("%d_%s_read" % [last, id])
		qa("lf_read", {"goal": id, "words": _screen_words()})
		if st.get("card", false):
			await tap(KEY_ENTER)
			await wait(1.5)
		elif st.has("solve") and tut.step_i == last and tut._done_t < 0.0:
			var busy := [true]
			(func(): await st.solve.call(); busy[0] = false).call()
			var n := 0
			while busy[0] and tut.step_i == last and now_s() - g0 < 260.0:
				await wait(6.0)
				if n < 4:
					await shot("%d_%s_do%d" % [last, id, n])
				n += 1
		while tut.step_i == last and tut._done_t < 0.0 and now_s() - g0 < 270.0:
			await wait(0.5)
		qa("lf_goal", {"goal": id, "secs": snappedf(now_s() - g0, 0.1), "ok": tut._done_t >= 0.0 or tut.step_i != last, "seat": me().get("seat", ""), "hp": me().get("hp", 0)})
		if tut.step_i == last and tut._done_t < 0.0:
			await shot("%d_%s_stuck" % [last, id])
			issue("lesson step %s not done" % id)
			break
	await wait(2.0)
	await shot("end")
	qa("lf_end", {"min": snappedf((now_s() - t0) / 60.0, 0.1), "faults": Array(les.end_faults()) if les.has_method("end_faults") else []})
