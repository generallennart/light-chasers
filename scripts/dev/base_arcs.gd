extends Node
## Dev (--base-arcs): how many of the home base's guns bear on a frigate 350 m
## off, every 15 degrees, level and 30 degrees up and down; 0 = over its bow.

var arena: Node


func _ready() -> void:
	await get_tree().create_timer(3.0).timeout
	var b: Node = arena.match_rules.home_base(0)
	for i in b.types.size():
		if Defs.MODULES[b.types[i]].has("weapon") or b.types[i] in ["shield", "command", "reactor"]:
			print("BASE PART %s at %s size %s seat '%s'" % [b.types[i], b.cells[i], b.sizes[i], b.seat_of[i]])
	for kind in ["laser_base", "laser_heavy", ""]:
		for el in [0, 30, 60, -30]:
			var row := []
			for az in range(0, 360, 15):
				var to := Vector3(sin(deg_to_rad(az)) * cos(deg_to_rad(el)), sin(deg_to_rad(el)), -cos(deg_to_rad(az)) * cos(deg_to_rad(el))) * 350.0
				var n := 0
				for i in b.types.size():
					if Defs.MODULES[b.types[i]].has("weapon") and Defs.family(b.types[i]) != "pd" and (kind == "" or b.types[i] == kind) and Gunnery.can_bear(b, i, (b.global_basis * (to - b.cell_pos(i))).normalized()) == "":
						n += 1
				row.append(n)
			print("BASE ARCS %s %+d up: %s" % [kind if kind != "" else "all", el, row])
	_near(b)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--base-arcs-still="):   # what it looks like, from ahead and a little below
			var cam := Camera3D.new()
			add_child(cam)
			cam.far = 100000.0
			cam.global_position = b.to_global(Vector3(45, 28, -75))
			cam.look_at(b.global_position)
			cam.make_current()
			await get_tree().create_timer(1.0).timeout
			get_viewport().get_texture().get_image().save_png(a.get_slice("=", 1))
	get_tree().quit()


## Every place round the base, from just off its hull outwards: where does none
## of the lasers that follow a small ship bear?
func _near(b: Node) -> void:
	for dist: float in [60.0, 80.0, 100.0, 130.0, 170.0, 250.0]:
		var free := []
		var all := 0
		for el: int in range(-90, 91, 10):
			for az in range(0, 360, 10):
				var to := Vector3(sin(deg_to_rad(az)) * cos(deg_to_rad(el)), sin(deg_to_rad(el)), -cos(deg_to_rad(az)) * cos(deg_to_rad(el))) * dist
				var off := INF
				var n := 0
				for i in b.types.size():
					off = minf(off, b.cell_pos(i).distance_to(to))
				if off < 15.0:
					continue   # inside the hull or scraping it
				all += 1
				for i in b.types.size():
					if b.types[i] == "laser_base" and Gunnery.can_bear(b, i, (b.global_basis * (to - b.cell_pos(i))).normalized()) == "":
						n += 1
				if n == 0:
					free.append(Vector2i(az, el))
		print("BASE NEAR %3.0f m: %d of %d places where no laser bears: %s" % [dist, free.size(), all, str(free.slice(0, 40))])
