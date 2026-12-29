class_name PostPortrait
## Dev: a grown field post from outside, a Gleaner docked at it, ore beside it,
## nothing of the screen's words. Two views.
##   --offline --galaxy --seed=5 --bots=0 --pirates=0 --field-posts --post-portrait=PREFIX


static func run(econ: Node, prefix: String) -> void:
	var tree := econ.get_tree()
	await tree.create_timer(5.0).timeout
	var arena: Node = econ.arena
	var g = arena.galaxy
	var me: int = econ.multiplayer.get_unique_id()
	var team := int(arena.crew[me].team)
	var home: Node = econ.team_bases(team)[0]
	var sys: int = g.ship_system(home)
	var posts: FieldPosts = econ.posts
	# The densest ore where a post may stand.
	var rocks: Array = range(econ.rock_info.size()).filter(func(k): return econ.same_sys(sys, econ.rock_sys(k)) and econ.rock_info[k].amount > 0.0).map(func(k): return arena.rocks[k][0])
	var best := Vector3.INF
	var most := 0
	for r: Vector3 in rocks:
		var n := rocks.filter(func(o): return o.distance_to(r) < 260.0).size()
		if n > most and posts.refusal(team, r + Vector3(0, 70, 0), sys) == "":
			most = n
			best = r
	if best == Vector3.INF:
		print("post portrait: no place, ", rocks.size(), " rocks")
		tree.quit(1)
		return
	var sun: Vector3 = (g.system(sys).offset - best).normalized()
	var yaw := atan2(sun.x, sun.z) + 1.1
	var p := posts.raise(team, best + Vector3(0, 70, 0) + sun * 60.0, yaw, sys)
	posts.finish(p)
	for what in ["guns", "storage"]:
		posts.buy(p, what)
	posts.finish(p)
	var s: Node = arena.ships[arena.spawn_design(team, "Gleaner", p.global_position - p.global_basis.z * (p.radius + 14.0), yaw + PI, 0, {}, sys)]
	arena._put_in_seat(me, s.ship_id, "helm")
	arena._sync_crew(arena.crew)
	await tree.create_timer(2.0).timeout
	print("post portrait: ", most, " rocks near, ", p.radius, " m, my ship docked: ", econ.docked_base(s) == p)
	for n in tree.root.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	arena.controller._split.set_process(false)   # the game draws the world in windows of its own; here the main picture does it
	arena.controller.set_process(false)
	econ.get_viewport().disable_3d = false
	var cam := Camera3D.new()
	cam.far = 40000.0
	cam.fov = 32.0
	arena.add_child(cam)
	var side: Vector3 = sun.cross(Vector3.UP).normalized()
	var k := 0
	for off: Vector3 in [sun * 70 + side * 85 + Vector3.UP * 25, sun * 85 + side * 70 + Vector3.UP * 45]:
		cam.global_position = p.global_position + off
		cam.look_at(p.global_position - p.global_basis.z * 14.0 - Vector3.UP * 9.0)
		cam.make_current()
		await tree.create_timer(1.5).timeout
		cam.make_current()
		for n in tree.root.find_children("*", "CanvasLayer", true, false):
			n.visible = false
		await tree.process_frame
		await tree.process_frame
		econ.get_viewport().get_texture().get_image().save_png("%s_%d.png" % [prefix, k])
		k += 1
	tree.quit(0)
