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
	_pairs(b)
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


## Which two guns see most, from 350 m all round (60 degrees down to 80 up)? For the
## two that go on without a command deck (CombatShip.control_plan).
func _pairs(b: Node) -> void:
	var guns: Array = range(b.types.size()).filter(func(i): return Defs.MODULES[b.types[i]].has("weapon") and Defs.family(b.types[i]) != "pd")
	var sees := {}
	var all := 0.0
	for el in range(-60, 81, 10):
		for az in range(0, 360, 10):
			var to := Vector3(sin(deg_to_rad(az)) * cos(deg_to_rad(el)), sin(deg_to_rad(el)), -cos(deg_to_rad(az)) * cos(deg_to_rad(el))) * 350.0
			var w := cos(deg_to_rad(el))
			all += w
			for g in guns:
				if Gunnery.can_bear(b, g, (b.global_basis * (to - b.cell_pos(g))).normalized()) == "":
					sees[[g, az, el]] = w
	var rows := []
	for x in guns.size():
		for y in range(x, guns.size()):
			var n := 0.0
			for el in range(-60, 81, 10):
				for az in range(0, 360, 10):
					n += maxf(sees.get([guns[x], az, el], 0.0), sees.get([guns[y], az, el], 0.0))
			rows.append([roundi(100.0 * n / all), "%s %s" % [b.types[guns[x]], b.cells[guns[x]]], "%s %s" % [b.types[guns[y]], b.cells[guns[y]]] if x != y else "alone"])
	rows.sort_custom(func(p, q): return p[0] > q[0])
	for r in rows:
		print("BASE PAIR %d%%: %s + %s" % r)
	var hp: float = b.hp[b.types.find("command")]
	b.hp[b.types.find("command")] = 0.0
	b._ctl_key = []
	var on: Array = b.online_plan(false)
	print("BASE GO ON: %s" % [guns.filter(func(g): return on[g] == 1).map(func(g): return "%s %s" % [b.types[g], b.cells[g]])])
	print("BASE GO ON, all else: %s" % [range(b.types.size()).filter(func(k): return on[k] == 1 and int(Defs.MODULES[b.types[k]].get("cp", 0)) > 0 and not k in guns).map(func(k): return b.types[k])])
	b.hp[b.types.find("command")] = hp
