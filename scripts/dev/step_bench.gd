extends Node
## What one step of the host costs, with this many ships alive.
##   godot --headless --fixed-fps 60 --path . -- --offline --galaxy --economy --no-loading
##     --bot-teams --bots=2 --quality=0 --seed=21 --step-bench=16 [--step-secs=10] [--step-warm=6]
##     [--step-scene=raid]  the fighters of both teams meet at team 1's Outpost, nothing is mended
##     [--step-scene=brawl] the same fight without mending, ships die
##     [--step-scene=as-is]  nothing staged: the match, or a duel without --galaxy (--sim=999)
##     [--step-moment=helm|foot|board|gun|map|map2|tab]  with --step-scene=raid: the fight is at
##         your own Outpost, and you fly, walk inside it, have two boarders in your
##         Vanguard, sit at its gun, or look at the map or the TAB page
##     [--step-friend=gun1]  a joined friend sits there (time that side with --lan-pace)
##     [--step-views]  the moment stands still, and each view that is drawn (main view,
##         windows, globe) is switched off in turn: what it costs, its pieces, triangles
##     [--step-nodraw]  with a window: all that a picture needs is there, nothing is drawn
## The match starts as it does; ships are added or taken out until SHIPS are
## alive: three in eight fight around your ship, the rest are where the match has
## them or in other systems. Damage is
## mended every second, so the ship count stands. Prints "[step] ..." lines:
## milliseconds of the arena's step, of all other steps, and of the frame.
## With godot's own "-d --profiling" in front it also names the functions.

const FIGHT := ["Vanguard", "Ranger", "Lancer", "Ravager", "Wayfarer", "Dart"]
const REST := ["Reclaimer", "Gleaner", "Pathfinder", "Vanguard", "Ranger", "Prospector"]

var arena: Node
var want := 16
var secs := 10.0
var scene := "fight"
var warm := 6.0
var moment := ""
var _t := {}
var _near: Array = []
## --step-trace: a line every half second with a hash of every ship's place, way,
## parts, charges, batteries and shields and of every shot. Two builds that print
## the same lines fought the same fight, to the last bit.
var trace := "--step-trace" in OS.get_cmdline_user_args()
var _n := 0
var _hash := 0


class Mark extends Node:
	var bench: Node
	var last := false
	func _physics_process(_d: float) -> void:
		bench.mark("phys", last)
		if last and bench.trace:
			bench.note()
	func _process(_d: float) -> void:
		bench.mark("proc", last)


func mark(kind: String, last: bool) -> void:
	var now := Time.get_ticks_usec()
	if not last:
		_t["_" + kind] = now
	elif _t.has("_" + kind):
		_t.get_or_add(kind, []).append((now - int(_t["_" + kind])) / 1000.0)


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--step-bench="):
			want = int(a.get_slice("=", 1))
		elif a.begins_with("--step-secs="):
			secs = float(a.get_slice("=", 1))
		elif a.begins_with("--step-warm="):
			warm = float(a.get_slice("=", 1))
		elif a.begins_with("--step-moment="):
			moment = a.get_slice("=", 1)
		elif a.begins_with("--step-scene="):
			scene = a.get_slice("=", 1)
	for l in [false, true]:
		var m := Mark.new()
		m.bench = self
		m.last = l
		m.process_priority = 100000 if l else -100000
		m.process_physics_priority = m.process_priority
		add_child(m)
	if "--step-nodraw" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = false
	seed(7)
	_run.call_deferred()


func note() -> void:
	if _near.is_empty() and scene != "as-is":
		return
	_n += 1
	var all: Array = [_hash, randi()]   # one die thrown more or fewer shows too
	for id in arena.ships:
		var s = arena.ships[id]
		if is_instance_valid(s):
			all.append_array([id, s.alive, s.system, s.transform, s.velocity, s.ang_velocity, s.hp, s.charges, s.cooldown, s.store, s.shield_arc_hp, s.target_id, s.target_module,
				s.ion_t, s.stun, s.online_bits, s.fires, s.breaches, s.shield_hp, s.autopilot, s.crew_aboard])
	if arena.economy and arena.economy.get("drift"):
		var it: Dictionary = arena.economy.drift.items
		for k in it:
			all.append_array([k, it[k].pos, it[k].vel, it[k].by])
	for k in arena._projectiles:
		var p: Dictionary = arena._projectiles[k]
		all.append_array([k, p.get("pos"), p.get("vel")])
	_hash = hash(all)
	if OS.get_environment("STEP_DBG") != "" and _n <= 400:
		for id in arena.ships:
			var s = arena.ships[id]
			print("[dbg] %d %d %s %s v%s w%s hp%d ch%d st%d sh%d t%s" % [_n, id, s.design.name, var_to_str(s.position), var_to_str(s.velocity), var_to_str(s.ang_velocity), hash(s.hp), hash(s.charges), hash(s.store), hash(s.shield_arc_hp), s.target_id])
	if _n % 30 == 0:
		print("[trace] %d %d shots %d" % [_n, _hash, arena._projectiles.size()])


func _alive() -> Array:
	return arena.ships.values().filter(func(s): return is_instance_valid(s) and s.alive)


func _run() -> void:
	seed(7)
	await get_tree().create_timer(2.0).timeout
	if scene != "as-is":
		_stage()
	var mend := Timer.new()
	add_child(mend)
	mend.timeout.connect(_mend)
	if scene == "fight":
		mend.start(1.0)
	if moment != "":
		_be_there()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--step-friend="):
			_seat_friend(a.trim_prefix("--step-friend="))
	await get_tree().create_timer(warm).timeout
	if moment != "":
		var c: Dictionary = arena.crew[1]
		print("[step] moment %s: seat '%s' ship %s on foot in %s, walking %s, map %s, tab %s, aboard %d" % [moment, c.seat, c.ship, c.walk, Clarity.walking, arena.match_rules._hud.map_mode, Clarity.informed, arena.crew.values().filter(func(o): return int(o.walk) == int(c.walk) + int(c.ship)).size()])
	if "--step-look" in OS.get_cmdline_user_args():
		RenderingServer.render_loop_enabled = true
		for i in 3:
			await RenderingServer.frame_post_draw
		get_tree().root.get_texture().get_image().save_png("%s/%s_%d.png" % [OS.get_environment("STEP_DIR"), moment, Quality.level])
		RenderingServer.render_loop_enabled = not "--step-nodraw" in OS.get_cmdline_user_args()
	if "--step-views" in OS.get_cmdline_user_args():
		await _views()
		get_tree().quit()
		return
	_t.clear()
	var n0 := Engine.get_physics_frames()
	var w0 := Time.get_ticks_usec()
	print("[step] start")
	await get_tree().create_timer(secs).timeout
	var n: int = Engine.get_physics_frames() - n0
	print("[step] stop")
	var up := _alive()
	print("[step] ships %d (%d in the fight), parts %d, shots %d, steps %d, fires %s" % [up.size(), _near.filter(func(o): return is_instance_valid(o) and o.alive).size(), up.reduce(func(c, s): return c + s.types.size(), 0), arena._projectiles.size(), n, str(_near.map(func(s): return s._last_volley.size() if is_instance_valid(s) else -1))])
	print("[step] parts broken %d, ships lost %d, shots in all %d" % [up.reduce(func(c, s): return c + Array(s.hp).count(0.0), 0), _near.filter(func(o): return not is_instance_valid(o) or not o.alive or o.wreck >= 0.0).size(), arena._next_proj_id])
	print("[step] a step and its frame %.1f ms; steps %s; frames %s" % [(Time.get_ticks_usec() - w0) / 1000.0 / n, _say(_t.get("phys", [])), _say(_t.get("proc", []))])
	get_tree().quit()


func _stage() -> void:
	var g = arena.galaxy
	var me: Dictionary = arena.crew.get(1, {})
	var own = arena.ships.get(int(me.get("ship", 0)))
	var home: int = own.system
	var there: int = g.system(home).links[0]
	var at: Vector3 = g.to_world(there, (g.system(there).jumps.values()[0] as Vector3) * 0.85)
	if scene == "raid":
		var b: Node = _alive().filter(func(s): return s.design.get("base", false) and s.team == (1 if moment == "" else int(me.team)))[0]
		there = b.system
		at = b.global_position + Vector3(0, 0, -420)
	g.place(own, there, at + Vector3(0, 60, 0))
	own.velocity = Vector3.ZERO
	var fight: int = want * 3 / 8
	# The match's own small ships make room, the newest first.
	var spare: Array = _alive().filter(func(s): return s != own and not s.design.get("base", false) and s.team < 4)
	while _alive().size() + fight > want and not spare.is_empty():
		var o: Node = spare.pop_back()
		arena.ships.erase(o.ship_id)
		o.queue_free()
	var add: int = maxi(fight, want - _alive().size())
	for k in fight:
		var side: int = k % 2
		var n: String = FIGHT[(k / 2) % FIGHT.size()]
		var p: Vector3 = at + Vector3((k / 2) * 90.0 - 150.0, (k % 3) * 30.0, 160.0 if side else -160.0)
		_near.append(arena.ships[arena.spawn_design(side, n, p, 0.0 if side else PI, 0, {}, there)])
	var n_sys: int = g.data.systems.size()
	for k in add - fight:
		var sys: int = (there + 1 + k % (n_sys - 1)) % n_sys
		var a := TAU * k / 9.0
		arena.spawn_design(k % 2, REST[k % REST.size()], g.to_world(sys, Vector3(cos(a), 0, sin(a)) * g.system(sys).radius * 0.7), a, 0, {}, sys)
	for s in _near:
		s.set_meta("dev_people", Array(s.seats()))
		s.target_id = 0
		arena.match_rules._bot_state[s.ship_id] = {"goal": "raid", "dest": at, "base": s.ship_id, "sys": there, "at": 1e9}


## The person's part in it (see --step-moment).
func _be_there() -> void:
	var c: Dictionary = arena.crew[1]
	var own: Node = arena.ships[int(c.ship)]
	if moment != "foot":
		var kind := "Vanguard"
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--step-ship="):
				kind = a.get_slice("=", 1)
		print("[step] near ", _near.map(func(s): return [s.team, s.design.name, s.types.size()]))
		var fit := (_near + _alive()).filter(func(s): return s.design.name.contains(kind))
		fit.sort_custom(func(a, b): return int(a.team == int(c.team)) > int(b.team == int(c.team)))
		print("[step] near ", _alive().map(func(s): return [s.team, s.design.name, s.types.size()]))
		own = fit[0] if not fit.is_empty() else arena.ships[int(c.ship)]
		own.team = int(c.team)
		own.set_meta("dev_people", ["gun1" if moment != "gun" else "helm"])
		arena._put_in_seat(1, own.ship_id, "gun1" if moment == "gun" else "helm")
	match moment:
		"foot":
			var b: Node = _alive().filter(func(s): return s.design.get("base", false) and s.team == int(c.team))[0]
			arena._put_on_foot(1, b.ship_id, _floor(b, 0))
		"deck":
			arena._put_on_foot(1, own.ship_id, _floor(own, 0))
		"board":
			arena._put_on_foot(1, own.ship_id, _floor(own, 0))
			var foe: Node = _near.filter(func(s): return s.team != int(c.team))[0]
			for k in 2:
				var id: int = BotBoard.make(arena, foe, ["gun1", "gun2"][k])
				arena.crew[id].walk = own.ship_id
				arena.avatar_pos[id] = [own.ship_id, _floor(own, 6 + k * 4), 0.0]
		"map", "map2":
			arena.match_rules._hud.map_mode = 1 if moment == "map" else 2
		"tab":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			var ev := InputEventKey.new()
			ev.keycode = KEY_TAB
			ev.physical_keycode = KEY_TAB
			ev.pressed = true
			Input.parse_input_event(ev)
	arena._sync_crew.rpc(arena.crew)


## --step-friend=gun1: who has joined sits there in the biggest ship of the scene.
func _seat_friend(seat: String) -> void:
	for id: int in multiplayer.get_peers():
		var c: Dictionary = arena.crew.get(id, {})
		var mine := _near.filter(func(s): return s.alive and s.team == int(c.get("team", -1)) and s.seats().has(seat))
		mine.sort_custom(func(a, b): return a.hp.size() > b.hp.size())
		if mine.is_empty():
			print("[step] friend %d: no ship of theirs has a %s (team %s, there %s)" % [id, seat, c.get("team"), _near.map(func(s): return [s.team, s.design.name])])
		else:
			mine[0].set_meta("dev_people", [seat])
			arena._put_in_seat(id, mine[0].ship_id, seat)
			print("[step] friend %d at %s of %s" % [id, seat, mine[0].design.name])
	arena._sync_crew.rpc(arena.crew)


## ms a picture, middle of several.
func _drawn(n := 5) -> float:
	var ms := []
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	for i in n:
		var t := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		ms.append((Time.get_ticks_usec() - t) / 1000.0)
	ms.sort()
	return ms[n / 2]


func _views() -> void:
	Engine.time_scale = 0.0
	var all := await _drawn()
	RenderingServer.render_loop_enabled = false
	var t := Time.get_ticks_usec()
	for i in 10:
		await get_tree().process_frame
	var bare := (Time.get_ticks_usec() - t) / 10000.0
	RenderingServer.render_loop_enabled = true
	print("[step] nodes %d, of them in the rooms %d" % [Performance.get_monitor(Performance.OBJECT_NODE_COUNT), get_tree().root.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n is ShipInterior).reduce(func(c, n): return c + n.find_children("*", "", true, false).size(), 0)])
	print("[step] views %s level %d: a picture %.0f ms, %.0f of it without drawing" % [moment, Quality.level, all, bare])
	for v: SubViewport in get_tree().root.find_children("*", "SubViewport", true, false):
		var rid := v.get_viewport_rid()
		var calls := RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		if v.render_target_update_mode in [SubViewport.UPDATE_DISABLED, SubViewport.UPDATE_ONCE] or calls == 0:
			continue
		var tris := RenderingServer.viewport_get_render_info(rid, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
		RenderingServer.viewport_set_active(rid, false)
		var off := await _drawn()
		RenderingServer.viewport_set_active(rid, true)
		var on := await _drawn()
		print("[step]   %s %s: %.0f ms, %d draw calls, %d triangles" % [v.get_path(), v.size, on - off, calls, tris])
	var root := get_tree().root
	if not root.disable_3d:
		var calls := RenderingServer.viewport_get_render_info(root.get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
		var tris := RenderingServer.viewport_get_render_info(root.get_viewport_rid(), RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
		root.disable_3d = true
		var off := await _drawn()
		root.disable_3d = false
		var on := await _drawn()
		print("[step]   the window itself, space or rooms: %.0f ms, %d draw calls, %d triangles" % [on - off, calls, tris])
	var layers := root.find_children("*", "CanvasLayer", true, false).filter(func(c: Node) -> bool: return c.visible and c.find_children("*", "SubViewportContainer", true, false).is_empty())
	for c: CanvasLayer in layers:
		c.visible = false
	var no_hud := await _drawn()
	for c: CanvasLayer in layers:
		c.visible = true
	print("[step]   words and plates (%d layers): %.0f ms" % [layers.size(), await _drawn() - no_hud])
	Engine.time_scale = 1.0


## The k-th floor cell a person can stand on.
func _floor(s: Node, k: int) -> Vector3:
	var free: Array = ShipInterior.tiles(s).keys().filter(func(t): return ShipInterior.walkable(s, t))
	return ShipInterior.tile_center(free[k % free.size()])


func _say(a: Array) -> String:
	if a.is_empty():
		return "-"
	a.sort()
	return "mean %.1f median %.1f p95 %.1f ms" % [a.reduce(func(c, x): return c + x, 0.0) / a.size(), a[a.size() / 2], a[int(a.size() * 0.95)]]


func _mend() -> void:
	for s in _alive():
		for i in s.hp.size():
			if s.hp[i] < s.max_hp[i]:
				s.set_module_hp(i, s.max_hp[i])
		s.fires = {}
		s.breaches = {}
