extends Node
## What a whole match weighs, from its first minute to its last.
##   godot --fixed-fps 30 --path . --rendering-driver opengl3 -- --offline --galaxy --economy
##     --no-loading --bot-teams --bots=1 --teams=4 --systems=5 --quality=0 --seed=7
##     --long-watch=75 [--long-pictures]
## Once a game minute it prints "[long] {...}": the host's step and the frame's scripts in ms,
## a fixed piece of work (calib: this computer's own speed at that moment), ships, nodes by
## script, memory, and the size of every list and dictionary that holds 20 things or more, so
## that whatever only ever grows can be named. With a window nothing is drawn, except at the
## MARKS with --long-pictures: what the player sees, and one fixed look at the player's
## Outpost, the match standing still, "[long picture] {...}".
## tools/long_read.py LOG... makes the tables.

const MARKS := [1, 2, 10, 15, 30, 45, 60, 75]

## Asks the clock before the first and after the last script of a step or a frame.
class Clock extends Node:
	var other: Clock
	var at := 0
	var sums := [0, 0, 0, 0]     # step us, steps, frame us, frames
	var last := false
	func _init(ends: bool) -> void:
		last = ends
		process_priority = 1 << 20 if ends else -(1 << 20)
		process_physics_priority = process_priority
	func _physics_process(_d: float) -> void:
		_tick(0)
	func _process(_d: float) -> void:
		_tick(2)
	func _tick(k: int) -> void:
		if not last:
			at = Time.get_ticks_usec()
		else:
			sums[k] += Time.get_ticks_usec() - other.at
			sums[k + 1] += 1

var arena: Node
var minutes := 75
var _end: Clock
var _next := 60.0
var _joined := 0.0
var _busy := false
var _home := Vector3.INF
var _pictures := "--long-pictures" in OS.get_cmdline_user_args()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--long-watch="):
			minutes = int(a.trim_prefix("--long-watch="))
	var first := Clock.new(false)
	_end = Clock.new(true)
	_end.other = first
	add_child(first)
	add_child(_end)
	if DisplayServer.get_name() != "headless":
		RenderingServer.render_loop_enabled = false


func _physics_process(d: float) -> void:
	_joined += d
	if _busy or (arena._time if multiplayer.is_server() else _joined) < _next:   # a friend: minutes since they came
		return
	_busy = true
	var minute := int(_next / 60.0)
	_next += 60.0
	_line(minute)
	if _pictures and minute in MARKS and DisplayServer.get_name() != "headless":
		await _picture(minute)
	if minute >= minutes or arena.get("match_over") == true:
		print("[long] done")
		get_tree().quit()
	_end.sums.fill(0)
	_busy = false


func _calib() -> float:
	var t0 := Time.get_ticks_usec()
	var x := 0.0
	for k in 200000:
		x += sqrt(float(k))
	return (Time.get_ticks_usec() - t0) / 1000.0


func _line(minute: int) -> void:
	var s: Array = _end.sums
	var alive := 0
	for id in arena.ships:
		if is_instance_valid(arena.ships[id]) and arena.ships[id].alive:
			alive += 1
	var by := {}
	var sizes := {}
	var told := {}
	for n: Node in get_tree().root.find_children("*", "", true, false):
		var key := n.get_class()
		if n.get_script():
			key = str(n.get_script().resource_path.get_file())
			_sizes(n, key, sizes, told, 0)
		by[key] = int(by.get(key, 0)) + 1
	print("[long] ", JSON.stringify({"min": minute, "step": snappedf(s[0] / 1000.0 / maxi(s[1], 1), 0.01), "frame": snappedf(s[2] / 1000.0 / maxi(s[3], 1), 0.01),
		"calib": snappedf(_calib(), 0.1), "ships": arena.ships.size(), "alive": alive,
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT), "objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"orphans": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), "mb": OS.get_static_memory_usage() / 1048576,
		"by": _big(by, 5), "sizes": _big(sizes, 20)}))


func _big(d: Dictionary, least: int) -> Dictionary:
	var out := {}
	for k in d:
		if d[k] >= least:
			out[k] = d[k]
	return out


## Every list and dictionary a scripted object holds, and those of the objects it holds.
func _sizes(o: Object, key: String, sizes: Dictionary, told: Dictionary, deep: int) -> void:
	if told.has(o.get_instance_id()) or o == self:
		return
	told[o.get_instance_id()] = true
	for p in o.get_property_list():
		if not p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			continue
		var v = o.get(p.name)
		if v is Dictionary or v is Array or (typeof(v) >= TYPE_PACKED_BYTE_ARRAY and typeof(v) <= TYPE_PACKED_VECTOR4_ARRAY):
			sizes[key + "." + p.name] = int(sizes.get(key + "." + p.name, 0)) + v.size()
			if deep < 1 and v is Dictionary:   # what lies one deeper: a team's lists, a system's
				var under := 0
				for k in v:
					if v[k] is Dictionary or v[k] is Array:
						under += v[k].size()
				if under > 0:
					sizes[key + "." + p.name + "/"] = int(sizes.get(key + "." + p.name + "/", 0)) + under
		elif v is Object and is_instance_valid(v) and not v is Node and not v is Resource and v.get_script() and deep < 3:
			_sizes(v, str(v.get_script().resource_path.get_file()), sizes, told, deep + 1)


func _picture(minute: int) -> void:
	var mode: int = arena.process_mode
	arena.process_mode = Node.PROCESS_MODE_DISABLED
	RenderingServer.render_loop_enabled = true
	print("[long picture] ", JSON.stringify({"min": minute, "seen": await _read()}))
	var home: Node = arena.match_rules.home_base(0) if arena.match_rules else null
	if home and _home == Vector3.INF:
		_home = home.global_position
	if _home != Vector3.INF:
		var v := SubViewport.new()
		v.size = Vector2i(1280, 720)
		v.world_3d = arena.get_world_3d() if arena is Node3D else get_viewport().world_3d
		v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var cam := Camera3D.new()
		cam.far = 200000.0
		v.add_child(cam)
		add_child(v)
		cam.look_at_from_position(_home + Vector3(0, 250, 700), _home, Vector3.UP)
		cam.current = true
		print("[long picture] ", JSON.stringify({"min": minute, "with home": await _read()}))
		v.queue_free()
	RenderingServer.render_loop_enabled = false
	arena.process_mode = mode


## [ms, draw calls, triangles] of the middle one of 11 pictures.
func _read() -> Array:
	for k in 6:
		await RenderingServer.frame_post_draw
	var got := []
	for k in 11:
		var t0 := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		got.append([(Time.get_ticks_usec() - t0) / 1000.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	got.sort()
	return got[5]
