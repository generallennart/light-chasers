extends Node
## Dev: does a cool thing change a trip? (--cool-bench, vision 23 Dec)
## Flies one preset gate to gate with the pilot's own controls, through the
## system that holds a cosmic string: once along the string, or with
## --cool-way by the clear way every pilot is shown.
## godot --headless --fixed-fps 60 --path . -- --offline --galaxy --spectate \
##   --pirates=0 --no-bot-teams --system-types=,rogue --cool-kind=cosmic_string \
##   --cool-bench [--cool-way] [--cool-ship=Dart] [--cool-no-sling]
## Prints "COOL DONE ..." with the time.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const BodyWarn := preload("res://scripts/clarity/body_warn.gd")

var rules: Node


func _ready() -> void:
	await get_tree().create_timer(6.0).timeout
	var args := OS.get_cmdline_user_args()
	var g: Node = rules.galaxy
	for s in g.data.systems:
		for f in s.features:
			if f.kind == "cosmic_string" and f.get("gates", []).size() == 2:
				await _string(g, s, f, args)
				return
			if f.kind == "wandering_bh" and f.has("between"):
				await _string(g, s, f, args)
				return
			if f.kind == "rogue_planet" and f.has("gates"):
				await _rogue(g, s, f)
				return
	for s in g.data.systems:
		print("COOL ", s.type, " homes ", s.homes.size(), " gates ", s.jumps.size(), " ", s.features.filter(func(f): return f.kind == "cosmic_string"))
	print("COOL no string from gate to gate")
	get_tree().quit(1)


## Two ships, hands off, for 60 s: one beside the rogue planet, one 9 km further
## out. Is the first carried, unhurt, and can the other see it?
func _rogue(g: Node, sy: Dictionary, f: Dictionary) -> void:
	var arena: Node = rules.arena
	var out: Vector3 = (f.motion.dir as Vector3).cross(Vector3.UP).normalized()
	var ships: Array = []
	for team in 2:
		var at: Vector3 = Gen.feature_pos(f, g.phenomena.clock()) + out * (float(f.radius) * 1.5 + 9000.0 * team)
		var id: int = arena.spawn_ship_at(team, "Dart", {}, sy.offset + at, 0.0, int(sy.id))
		for k in 3:
			await get_tree().physics_frame
		ships.append(arena.ships[id])
		g.place(ships[team], sy.id, sy.offset + at)
	var a: Node = ships[0]
	var hp: float = rules._hp_sum(a)
	var from: Vector3 = a.global_position
	var open := (a.global_position as Vector3).distance_to(ships[1].global_position)
	print("COOL rogue planet, radius %.1f km, %s, %s, %.0f m/s, gates %s, others see from %.0f m, base range %.0f" % [float(f.radius) / 1000.0, sy.name, sy.type, float(f.motion.speed), f.gates, open, g.sensor_range(ships[1])])
	for k in 6:
		for i in 600:
			await get_tree().physics_frame
		var rel: Vector3 = a.global_position - sy.offset - Gen.feature_pos(f, g.phenomena.clock())
		print("COOL t %d  %.2f radii off  carried %.0f m  seen %s (limit %.0f)  %s" % [(k + 1) * 10, rel.length() / float(f.radius), a.global_position.distance_to(from), a.ship_id in g.contacts.get(1, []), g.phenomena.sight_limit(a.global_position, sy.id), BodyWarn.rogue_line(g, a, sy)])
	var ok: bool = a.alive and a.global_position.distance_to(from) > float(f.motion.speed) * 50.0 and not a.ship_id in g.contacts.get(1, [])
	print("COOL DONE rogue %s, hull lost %.0f%%" % ["ok" if ok else "FAILED", 100.0 * (1.0 - rules._hp_sum(a) / hp)])
	get_tree().quit(0 if ok else 1)


func _string(g: Node, sy: Dictionary, f: Dictionary, args: PackedStringArray) -> void:
	var by_way := "--cool-way" in args
	var name := "Dart"
	for x in args:
		if x.begins_with("--cool-ship="):
			name = x.trim_prefix("--cool-ship=")
	var hole: bool = f.kind == "wandering_bh"
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var along := Vector3.ZERO
	var wps: Array = []
	if hole:
		for j in sy.jumps.values():
			if Vector2(j.x, j.z).distance_to(Vector2(f.between[0].x, f.between[0].z)) < 10.0:
				a = j
			if Vector2(j.x, j.z).distance_to(Vector2(f.between[1].x, f.between[1].z)) < 10.0:
				b = j
		# By the way, but close round the hole on the way's side.
		var near := INF
		var turn := Vector3.ZERO
		var pos: Vector3 = f.pos
		var from := a
		for w in GalaxyGen.clear_way(sy, a, b):
			var q := Geometry3D.get_closest_point_to_segment(pos, from, w)
			if q.distance_to(pos) < near:
				near = q.distance_to(pos)
				turn = q
			from = w
		var side: Vector3 = (turn - pos)
		side.y = 0.0
		var p: Vector3 = pos + side.normalized() * float(f.kill) * 2.6
		wps = GalaxyGen.clear_way(sy, a, p) + GalaxyGen.clear_way(sy, p, b)
		for i in wps.size():
			if (wps[i] as Vector3).distance_to(p) < 3000.0:
				wps[i] = p
	else:
		a = sy.jumps[f.gates[0]]
		b = sy.jumps[f.gates[1]]
		along = (f.b - f.a).normalized()
		wps = [f.a + along * 500.0 - Vector3(0, 400, 0), f.b - along * 100.0 - Vector3(0, 400, 0), b]
	if by_way:
		wps = GalaxyGen.clear_way(sy, a, b)
	var arena: Node = rules.arena
	var start: Vector3 = a + ((wps[0] as Vector3) - a).normalized() * 800.0
	# --cool-shots=PREFIX: my own ship, with a picture every 2 s (needs a screen, no --spectate).
	var shots := ""
	for x in args:
		if x.begins_with("--cool-shots="):
			shots = x.trim_prefix("--cool-shots=")
	var s: Node = null
	if shots == "":
		var id: int = arena.spawn_ship_at(0, name, {}, sy.offset + start, 0.0, int(sy.id))
		for k in 3:
			await get_tree().physics_frame
		s = arena.ships[id]
	else:
		s = arena.ships.get(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var next_shot := 0.0
	var n_shot := 0
	g.place(s, sy.id, sy.offset + start)
	s.look_at(sy.offset + (wps[0] as Vector3), Vector3.UP)
	var hp: float = rules._hp_sum(s)
	print("COOL %s %.0f km, %s %s, %s, gates %.0f km apart" % ["hole, horizon" if hole else "string", (float(f.kill) if hole else f.a.distance_to(f.b)) / 1000.0, sy.name, sy.type, "clear way" if by_way else "by it", a.distance_to(b) / 1000.0])
	var t := 0.0
	var on := 0.0
	var close := INF
	var log_at := 0.0
	var wi := 0
	while t < 900.0 and is_instance_valid(s) and s.alive:
		var loc: Vector3 = s.global_position - sy.offset
		var v: float = s.velocity.length()
		var to: Vector3 = (wps[wi] as Vector3) - loc
		if wi < wps.size() - 1 and (to.length() < clampf(v * 1.5, 1200.0, 5000.0) or (not by_way and not hole and wi == 1 and to.dot(along) < 0.0)):
			wi += 1
			continue
		if hole:
			close = minf(close, loc.distance_to(Gen.feature_pos(f, g.phenomena.clock())) / float(f.kill))
		if "--cool-no-sling" in args:   # the same trip without its gift, to compare
			s.remove_meta("sling")
		var riding: Dictionary = g.phenomena.riding(s)
		var head: Vector3 = riding.dir if not riding.is_empty() else to.normalized()
		var inp := {"pilot": 1, "lock": false, "heading": head, "move": Vector3(0, 0, -1), "volley": 0, "cruise": (-s.global_basis.z).dot(head) > 0.6}
		if shots == "":
			s.set_meta("dev_helm", inp)
		else:
			arena.get_node("Controller").dev_input = inp
			if t >= next_shot:
				next_shot += 2.0
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_jpg("%s%02d.jpg" % [shots, n_shot], 0.9)
				n_shot += 1
		await get_tree().physics_frame
		var dt: float = get_physics_process_delta_time()
		t += dt
		on += dt if not riding.is_empty() else 0.0
		if t >= log_at:
			log_at += 10.0
			print("COOL t %4.0f  left %6.1f km  speed %6.0f  wp %d/%d  %s  y %.0f  %s" % [t, to.length() / 1000.0, v, wi + 1, wps.size(), "RIDING" if not riding.is_empty() else ("SLING %.1f" % g.phenomena.sling(s)[0] if g.phenomena.sling(s)[1] > 0.0 else ""), loc.y, s.jump_note])
		if wi == wps.size() - 1 and to.length() < maxf(1500.0, v * 0.5):
			print("COOL DONE %s %s %s in %.0f s (%.0f s riding, nearest %.1f horizons), hull lost %.0f%%" % [sy.type, name, "clear way" if by_way else "by it", t, on, close if hole else 0.0, 100.0 * (1.0 - rules._hp_sum(s) / hp)])
			get_tree().quit(0)
			return
	print("COOL FAILED after %.0f s, %s" % [t, str(s.get_meta("last_harm", "still flying")) if is_instance_valid(s) else "ship gone"])
	get_tree().quit(1)
