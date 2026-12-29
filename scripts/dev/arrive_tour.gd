extends Node
## Pictures of a jump into a system as its pilot sees it: a moment after the jump, some
## seconds later, the map, and the galaxy's line about it. Needs a screen, no --spectate.
##   -- --offline --galaxy --systems=3 --seed=1 --system-types=common,TYPE,common --pirates=0
##   --no-bot-teams --no-loading --arrive-tour=DIR
## Writes DIR/TYPE_1.png (2 s), _2.png (9 s), _3.png (the map); also every word on the screen.

var rules: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--first-look="):   # the first seconds after the loading cover (critic, item 49)
			var to := a.get_slice("=", 1)
			DirAccess.make_dir_recursive_absolute(to)
			while LoadingScreen.active == null:
				await get_tree().process_frame
			while LoadingScreen.active != null:
				await get_tree().process_frame
			for k in 8:
				await _shot(to, "first", k)
				await get_tree().create_timer(0.5).timeout
			get_tree().quit()
			return
	await get_tree().create_timer(4.0).timeout
	var dir := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--arrive-tour="):
			dir = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(dir)
	var g: Node = rules.galaxy
	var arena: Node = rules.arena
	var me: Node = null
	while me == null:
		await get_tree().process_frame
		me = arena.ships.get(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var to: int = -1
	for s in g.data.systems:
		if s.homes.is_empty():
			to = int(s.id)
	if to < 0:
		to = int(g.system(g.ship_system(me)).links[0])
	var s: Dictionary = g.system(to)
	print("ARRIVE %s '%s' R %d gates %d planets %s features %s" % [s.type, s.name, GalaxyGen.radius_of(s), s.jumps.size(), s.planets.map(func(p): return p[3]), s.features.map(func(f): return f.kind)])
	g.place(me, int(s.links[0]), g.jump_point(int(s.links[0]), to) * 0.999)
	await get_tree().create_timer(1.0).timeout
	g.on_jump(me, to)
	await get_tree().create_timer(2.0).timeout
	await _shot(dir, s.type, 1)
	await get_tree().create_timer(7.0).timeout
	await _shot(dir, s.type, 2)
	for k in 6:
		rules._hud.map_mode = 1
		await RenderingServer.frame_post_draw
	await _shot(dir, s.type, 3)
	get_tree().quit()


func _shot(dir: String, what: String, n: int) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s_%d.png" % [dir, what, n])
