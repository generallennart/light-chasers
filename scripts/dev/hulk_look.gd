extends Node3D
## Dev aid (art): wrecks beside living ships. Four across: takeable, no way in,
## reactor gone (in pieces), alive. OUT_<design>_t<team>_<dist>m[_case].png
## xvfb-run godot --rendering-driver opengl3 --path . res://scripts/dev/hulk_look.tscn -- --out=/tmp/hk
##   [--designs=Ranger] [--teams=3] [--dists=90,150,400] [--cases=open,shut,scrap,alive] [--row] [--fire] [--cloud] [--view=x,y,z] [--shade=0..4]
const CombatShip := preload("res://scripts/combat/combat_ship.gd")
var opt := {"out": "/tmp/hk", "designs": "Ranger", "teams": "3", "dists": "70,150,400",
	"cases": "open,shut,scrap,alive", "view": "0.75,0.45,0.85", "shade": "0"}
var flags := OS.get_cmdline_user_args()


func _ready() -> void:
	for a in flags:
		var kv := a.trim_prefix("--").split("=")
		if kv.size() == 2 and opt.has(kv[0]):
			opt[kv[0]] = kv[1]
	WorldArt.build(self, {"mood": "deep", "seed": 3, "sun_dir": Vector3(0.4, 0.7, 0.6)})
	if "--clip" in flags:
		await _clip()
		return
	if "--bench" in flags:
		await _bench()
		return
	var cam := Camera3D.new()
	cam.fov = 55.0
	cam.far = 100000.0
	add_child(cam)
	cam.make_current()
	var v: PackedStringArray = opt.view.split(",")
	var dir := Vector3(float(v[0]), float(v[1]), float(v[2])).normalized()
	if "--cloud" in flags:
		# the worst ground for a pale light: a bright flat cloud behind it
		var q := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 3000.0
		s.height = 6000.0
		q.mesh = s
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_FRONT
		m.albedo_color = Color(0.62, 0.42, 0.42)
		q.material_override = m
		add_child(q)
	for d in opt.designs.split(","):
		for tm in opt.teams.split(","):
			var nodes := []
			var cases: PackedStringArray = opt.cases.split(",")
			for c in cases:
				nodes.append(_case(d, int(tm), c))
			for i in 100:
				await get_tree().process_frame
			for m in opt.dists.split(","):
				for k in nodes.size():
					for j in nodes.size():
						nodes[j].visible = j == k
					cam.position = dir * float(m)
					cam.look_at(Vector3.ZERO, Vector3.UP)
					for i in 3:
						await get_tree().process_frame
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png("%s_%s_t%s_%sm_%s.png" % [opt.out, d, tm, m, cases[k]])
			for n in nodes:
				n.queue_free()
			await get_tree().process_frame
	get_tree().quit()


func _ship(design: String, team: int) -> Node3D:
	var ship := CombatShip.new()
	ship.setup({"id": 1, "team": team, "design": design, "pos": Vector3.ZERO})
	if int(opt.shade) > 0:   # a player's own paint shade (DesignLib.PAINT_SHADES)
		ship.design = ship.design.duplicate(true)
		ship.design.paint = {"shade": int(opt.shade), "pattern": 0}
	add_child(ship)
	ship.set_view_team(0)
	ship.set_process(false)
	ship.set_physics_process(false)
	for k in ["_shield_mesh", "_tag"]:
		if ship.get(k):
			ship.get(k).visible = false
	return ship


## A plausible kill: the cockpit shot out, a corner of the hull gone.
func _wound(ship: Node) -> void:
	var pit := 0
	for i in ship.types.size():
		if Defs.family(ship.types[i]) in Defs.BRAINS:
			pit = i
	for i in ship.types.size():
		var d: float = ship.cell_pos(i).distance_to(ship.cell_pos(pit)) / ship.CELL
		if i == pit or (i * 7 % 11 == 0 and Defs.family(ship.types[i]) != "reactor"):
			ship.hp[i] = 0.0
			ship._paint(i)
		elif d < 1.6 and i % 2 == 0 and Defs.family(ship.types[i]) != "reactor":
			ship.hp[i] = 0.0
			ship.ghost[i] = 1
			ship._paint(i)


func _case(design: String, team: int, what: String) -> Node3D:
	var ship := _ship(design, team)
	if what == "alive":
		return ship
	if what in ["quarter", "half", "bare", "new"]:   # being taken (TakeLook)
		TakeLook.hold(ship, {"quarter": 0.25, "half": 0.5}.get(what, 1.0))
		ship._take.set_process(false)
		if what == "new":
			ship.set_team(0)
		ship._take.step(TakeLook.RUN * 0.5)
		return ship
	if what in ["off", "broken"]:   # the same half of the ship switched off, or broken
		TakeLook.hold(ship, 0.0)
		var half: Array = ship._take._order.slice(0, ship.types.size() / 2)
		ship._take.free()
		ship._take = null
		for i: int in half:
			if what == "off":
				ship.ion_t[i] = 99.0
			else:
				ship.hp[i] = 0.0
			ship._paint(i)
		return ship
	_wound(ship)
	ship.rotation = Vector3(0.12, 0.3, 0.16)
	if what in ["open", "take"]:
		var w := HulkLook.ways(ship)
		var torn := _hole(ship)
		if not torn.is_empty():
			w.append(torn)
		HulkLook.wear(ship, w)
		print("WAYS ", design, " ", w.size())
		if "--fire" in flags:
			# a burning hole on the deck, next to the opening
			var fx := ArtFx.room_fire(ship.CELL, 1.0)
			fx.position = (Vector3(torn.cell) + Vector3(-1, 0.6, 1)) * ship.CELL
			ship.add_child(fx)
		return ship
	if what == "shut":
		HulkLook.wear(ship, [])
		return ship
	# scrap: the pieces, where they come to rest
	var root := Node3D.new()
	add_child(root)
	var gs := HulkLook.groups(ship)
	for g: PackedInt32Array in gs:
		var mid := Vector3.ZERO
		for i in g:
			mid += ship.cell_pos(i)
		mid /= g.size()
		var piece := Node3D.new()
		root.add_child(piece)
		piece.position = mid * 1.0 + mid.normalized() * ship.CELL * 2.0
		piece.rotation = Vector3(0.25, 0.2, -0.3) if root.get_child_count() == 1 else Vector3(0.3, -0.5, 0.15)
		for i in g:
			var c: Node3D = ship._meshes[i].duplicate()
			c.position = ship.cell_pos(i) - mid
			piece.add_child(c)
			HulkLook.char_all(c)
			FarHull.keep_detail(c)
		piece.add_child(FarHull.edge(ship, g, mid))
	ship.queue_free()
	return root


## One breach in the side nearest the camera.
func _hole(ship: Node) -> Dictionary:
	var best := {}
	var bd := -INF
	for i in ship.types.size():
		if ship.ghost[i] or ship.hp[i] <= 0.0 or not ship.types[i] in ["hull", "armor"]:
			continue
		for d: Vector3i in [Vector3i.RIGHT, Vector3i.BACK, Vector3i.UP]:
			if not ship.cell_owner.has(ship.cells[i] + d):
				var s: float = Vector3(ship.cells[i]).dot(Vector3(0.6, 0.0, 0.3)) + (0.5 if d == Vector3i.RIGHT else 0.0)
				if s > bd:
					bd = s
					best = {"cell": ship.cells[i], "dir": d, "torn": true}
	return best


## A closed wreck; at 2 s a breach is cut and the light comes out; from 4 s lost parts are rebuilt; at 6 s blue
## takes it. Record with --fixed-fps 30 --write-movie.
func _clip() -> void:
	var cam := Camera3D.new()
	cam.fov = 55.0
	cam.far = 100000.0
	add_child(cam)
	cam.make_current()
	cam.position = Vector3(0.75, 0.45, 0.85).normalized() * 45.0
	cam.look_at(Vector3.ZERO, Vector3.UP)
	var ship := _case(opt.designs, int(opt.teams), "shut")
	var torn := _hole(ship)
	var look: HulkLook = ship.get_node("HulkLook")
	for f in 300:
		await get_tree().process_frame
		ship.rotate_y(0.0006)
		if f == 60:
			look.set_ways([torn])
		if f >= 110 and f < 170 and f % 8 == 0:
			for i in ship.types.size():   # rebuilt one by one, in bare steel
				if ship.hp[i] <= 0.0:
					ship.hp[i] = ship.max_hp[i]
					ship.ghost[i] = 0
					ship._paint(i)
					break
		if f == 180:
			ship.team = 0
			ship._view_team = -999
			ship.set_view_team(0)
			look.take_off(ship.cell_pos(0))
	get_tree().quit()


func _bench() -> void:
	Quality.set_level(0)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var cam := Camera3D.new()
	cam.far = 100000.0
	add_child(cam)
	cam.make_current()
	cam.position = Vector3(0, 60, 150)
	cam.look_at(Vector3.ZERO, Vector3.UP)
	var sets := [[], []]
	var far_only := "--bench-far" in flags   # eight living ships without and with FarHull
	if far_only:
		cam.position *= 1.6
	for on in 2:
		for k in 8:
			var s := _case("Ranger", k % 4, "open" if on == 1 and not far_only else "alive")
			if far_only and on == 0:
				s._far_hull.free()
				s._far_hull = null
			s.position = Vector3((k % 4 - 1.5) * 50.0, 0, (k / 4 - 0.5) * 60.0)
			sets[on].append(s)
	for i in 40:
		await get_tree().process_frame
	var sum := [0.0, 0.0]
	for r in 10:
		for on in 2:
			for j in 2:
				for s in sets[j]:
					s.visible = j == on
			for i in 3:
				await get_tree().process_frame
			var t0 := Time.get_ticks_usec()
			for i in 12:
				await get_tree().process_frame
			sum[on] += (Time.get_ticks_usec() - t0) / 120000.0
	print(("BENCH Low, 8 Rangers: bare %.1f ms, with FarHull %.1f ms" if far_only else "BENCH Low, 8 Rangers: alive %.1f ms, takeable wrecks %.1f ms") % sum)
	get_tree().quit()
