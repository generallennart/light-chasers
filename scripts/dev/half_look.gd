extends Node
## Clouds whole and at half size, side by side (--half-clouds, CloudHalf):
## --half-look=DIR with --system-types: at a gate, near the star, at a cloud's
## rim with another ship close by, and deep in it: the same frozen moment both
## ways as <type>_<spot>_whole.png and _half.png, and how long a picture takes.
## Switching inside one match disturbs the picture a little, so for comparing in
## numbers: --half-film=whole (without --half-clouds) and --half-film=half in two
## matches: the same stills and a flight into the cloud, a picture per frame.

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")

var rules: Node
var dir := ""
var g: Node
var ship: Node


func _ready() -> void:
	await get_tree().create_timer(4.0).timeout
	g = rules.galaxy
	var arena: Node = rules.arena
	ship = arena.ships.get(arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0))
	var film := ""
	var want := ""
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--half-look="):
			dir = x.trim_prefix("--half-look=")
		if x.begins_with("--half-film="):
			film = x.trim_prefix("--half-film=")
		if x.begins_with("--half-type="):
			want = x.trim_prefix("--half-type=")
	for sy in g.data.systems:
		if str(sy.type) != want or not sy.homes.is_empty():
			continue
		# The cloud to fly into: the biggest the main view draws as a volume.
		var f := {}
		for q in sy.features:
			if q.has("pos") and not q.has("arm") and PhenomenaArt.REGION_NAME.has(str(q.kind)) and (f.is_empty() or q.radius > f.radius):
				f = q
		var gate: Vector3 = sy.jumps.values()[0]
		if f.is_empty():
			print("HALF LOOK no cloud in ", want)
			break
		# From outside towards its middle, down to the first point the game counts as cloud.
		var away := (Vector3(gate.x, 0, gate.z) - Vector3(f.pos.x, 0, f.pos.z)).normalized()
		var rim := 1.2
		while rim > 0.0 and not CloudShape.inside(f, away * f.radius * rim):
			rim -= 0.002
		var edge: Vector3 = f.pos + away * f.radius * rim
		var st: Dictionary = Gen.star_of(sy)
		var near := maxf(maxf(float(st.heat) * 1.3, float(st.kill) * 3.0), float(st.r) * 2.5)
		if film != "":
			await _still(sy, "gate", gate * 0.985 + Vector3.UP * 200.0, Vector3.ZERO, film)
			await _still(sy, "centre", gate.normalized() * near, Vector3.ZERO, film)
			var by: int = arena.spawn_design(1, "Vanguard", sy.offset + edge - away * 90.0 + away.cross(Vector3.UP) * 45.0, 0.6, 0, {}, int(sy.id))
			await _still(sy, "rim", edge + away * 60.0, f.pos, film)
			if arena.ships.has(by):
				arena.ships[by].queue_free()
			await _film(sy, edge + away * 6000.0, edge - away * 3000.0, film)
			break
		if "--half-gate" in OS.get_cmdline_user_args():
			await _pair(sy, "gate", gate * 0.985 + Vector3.UP * 200.0, Vector3.ZERO)
			break
		await _pair(sy, "gate", gate * 0.985 + Vector3.UP * 200.0, Vector3.ZERO)
		await _pair(sy, "centre", gate.normalized() * near, Vector3.ZERO)
		var other: int = arena.spawn_design(1, "Vanguard", sy.offset + edge - away * 90.0 + away.cross(Vector3.UP) * 45.0, 0.6, 0, {}, int(sy.id))
		await _pair(sy, "rim", edge + away * 60.0, f.pos)
		if arena.ships.has(other):
			arena.ships[other].global_position = sy.offset + f.pos + away * f.radius * rim * 0.5 - away * 90.0 + away.cross(Vector3.UP) * 45.0
		await _pair(sy, "deep", f.pos + away * f.radius * rim * 0.5, f.pos)
		break
	get_tree().quit(0)


func _put(sy: Dictionary, at: Vector3, to: Vector3) -> void:
	ship.global_position = sy.offset + at
	ship.velocity = Vector3.ZERO
	ship.look_at(sy.offset + to, Vector3.UP)
	ship.hp = ship.max_hp.duplicate()


func _pair(sy: Dictionary, spot: String, at: Vector3, to: Vector3) -> void:
	g.place(ship, int(sy.id), sy.offset + at)
	CloudHalf.hold = false
	for i in 40:   # rocks come in, thick fog closes
		_put(sy, at, to)
		await RenderingServer.frame_post_draw
	if "--half-bare" in OS.get_cmdline_user_args():   # the views alone, no plates: for comparing in numbers
		for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
			if c.find_children("*", "SubViewportContainer", true, false).is_empty():
				c.visible = false
	var line := ""
	Engine.time_scale = 0.0   # the same moment both ways
	for round in 2:
		for whole: bool in [true, false]:
			CloudHalf.hold = whole
			for i in 4:
				await RenderingServer.frame_post_draw
			var ms := []
			for i in 9:
				ms.append(await _frame())
			if "--half-count" in OS.get_cmdline_user_args():
				print("  HALF each ", whole, " ", ms.map(func(x): return roundi(x)))
			ms.sort()
			line += " %s=%d" % ["whole" if whole else "half", roundi(ms[4])]
			if round == 1:
				get_tree().root.get_texture().get_image().save_png("%s/%s%d_%s_%s.png" % [dir, sy.type, Quality.level, spot, "whole" if whole else "half"])
	if "--half-count" in OS.get_cmdline_user_args():
		var area := 0.0
		for c in CloudHalf._one._halves:
			var bm: ShaderMaterial = CloudHalf._one._halves[c][1].material_override
			var z: Vector2 = bm.get_shader_parameter("half_size")
			area += z.x * z.y
			print("  HALF on ", z, " steps ", c.material_override.get_shader_parameter("steps"), "/", c.material_override.get_shader_parameter("max_steps"), " lobes ", c.material_override.get_shader_parameter("lobe_n"), " r ", c.global_basis.x.length())
		for m in get_tree().root.find_children("*", "MeshInstance3D", true, false):
			if m.is_visible_in_tree() and m.material_override is ShaderMaterial and (m.layers & (CloudHalf.LAYER | CloudHalf.LAID | CloudHalf.WHOLE) or m.is_in_group("cloud_volumes")):
				print("  HALF seen ", m.name, " ", m.layers, " ", m.material_override.shader.resource_path.get_file())
		line += " area %.2f of a whole view" % (area / 1280.0 / 720.0)
	if "--half-parts" in OS.get_cmdline_user_args():   # what the rest costs, and the bare sheet
		var vols := get_tree().get_nodes_in_group("cloud_volumes")
		for what in ["none", "bare sheet", "none", "bare sheet"]:
			CloudHalf.hold = what == "none"
			for i in 3:
				await RenderingServer.frame_post_draw
			for c in vols:
				if what == "none":
					c.visible = false
				elif c.get_child_count() > 0:
					(c.get_child(0) as MeshInstance3D).layers = 0
					(c.get_child(1) as MeshInstance3D).layers = 0
			var ms := []
			for i in 6:
				ms.append(await _frame())
			ms.sort()
			line += " %s=%d" % [what, roundi(ms[2])]
			for c in vols:
				c.visible = true
		line += " sheet %s, %d clouds on it" % [CloudHalf._one._sheet.size, CloudHalf._one._halves.size()]
	Engine.time_scale = 1.0
	print("HALF LOOK %d %s %s%s" % [Quality.level, sy.type, spot, line])


## One picture from start to finish (reading it back waits until it is drawn).
## Counted in processor time: the clock on the wall also counts what the machine
## does meanwhile (it gave the same frozen picture 330 and 800 ms).
func _frame() -> float:
	var t := _cpu()
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image()
	return _cpu() - t


func _cpu() -> float:
	var f := FileAccess.open("/proc/self/stat", FileAccess.READ)
	var p := f.get_line().get_slice(") ", 1).split(" ")
	return (float(p[11]) + float(p[12])) * 10.0   # 100 ticks a second


func _still(sy: Dictionary, spot: String, at: Vector3, to: Vector3, how: String) -> void:
	g.place(ship, int(sy.id), sy.offset + at)
	for i in 40:
		_put(sy, at, to)
		await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png("%s/%s%d_%s_%s.png" % [dir, sy.type, Quality.level, spot, how])


func _film(sy: Dictionary, from: Vector3, to: Vector3, how: String) -> void:
	g.place(ship, int(sy.id), sy.offset + from)
	for i in 30:
		_put(sy, from, to)
		await RenderingServer.frame_post_draw
	const N := 192
	var ms := []
	for i in N:
		_put(sy, from.lerp(to, i / float(N)), to + (to - from))
		var t := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		ms.append((Time.get_ticks_usec() - t) / 1000.0)
		get_tree().root.get_texture().get_image().save_jpg("%s/%s_%03d.jpg" % [dir, how, i], 0.92)
	print("HALF FILM ", how, " ms a picture: ", ms.map(func(x): return roundi(x)))
