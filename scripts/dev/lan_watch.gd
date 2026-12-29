extends Node
## --lan-watch: twice a second, at the same moments on every computer of a match,
## one "[watch] {...}" line with what this computer knows of every ship: place,
## parts, what is on or off, batteries, shields, how far it sees, how it flies.
## tools/lan_fight.sh runs a host and a friend with it and lays the two side by side.

var arena: Node
## With --lan-pace (a window, nothing drawn, no limit) it says how long a frame takes.
var _last := 0
var _pace := "--lan-pace" in OS.get_cmdline_user_args()
var _f0 := 0
var _t0 := 0


func _physics_process(_d: float) -> void:
	var beat := int(Time.get_unix_time_from_system() * 2.0)
	if beat == _last:
		return
	_last = beat
	if _pace:
		RenderingServer.render_loop_enabled = false
		Engine.max_fps = 0
		var now := Time.get_ticks_usec()
		var n := Engine.get_process_frames() - _f0
		print("[pace] %d ships, %.2f ms a frame" % [arena.ships.size(), (now - _t0) / 1000.0 / maxi(n, 1)])
		_f0 += n
		_t0 = now
	var out := {}
	for id in arena.ships:
		var s = arena.ships[id]
		if not is_instance_valid(s) or not s.is_inside_tree():
			continue
		var p: Vector3 = s.global_position if multiplayer.is_server() else s.net_p
		var g = arena.galaxy
		out[str(id)] = {"n": s.design.name, "sys": s.system, "p": [p.x, p.y, p.z], "alive": s.alive, "wreck": s.wreck >= 0.0,
			"types": hash(s.types), "hp": Array(s.hp).map(func(h): return roundi(h)), "on": hash(s.online_bits), "store": hash(s.store_bytes),
			"arcs": Array(s.shield_arc_hp).map(func(h): return roundi(h)), "target": s.target_id,
			"kinds": hash([s.parts_of("weapon"), s.parts_of("power"), s.parts_of("cargo")]) if s.has_method("parts_of") else 0,
			"sees": roundi(g.sensor_range(s)) if g else 0, "thrust": snappedf(arena.env_thrust_mult(s), 0.01)}
	print("[watch] ", JSON.stringify({"beat": beat, "ships": out}))
