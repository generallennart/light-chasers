extends Node
## Clouds whole and at half size, side by side (CloudHalf):
## --half-look=DIR with --system-types: at a gate, near the star, at a cloud's
## rim with another ship close by, and deep in it: the same frozen moment both
## ways as <type>_<spot>_whole.png and _half.png, and how long a picture takes.
## Switching inside one match disturbs the picture a little, so for comparing in
## numbers: --half-film=whole (with --whole-clouds) and --half-film=half in two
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
		if "--half-ash" in OS.get_cmdline_user_args():   # a flare star's ash front instead (AshFront)
			var ph: Node = g.phenomena
			ph._ash_rpc(int(sy.id), ph.clock() - 95.0, 0)
			var fr: Dictionary = AshFront.at_time(sy, ph.clock())
			var out := Vector3(cos(fr.ang), 0.0, sin(fr.ang))
			var mid := out * float(fr.r)
			var ag: Vector3 = sy.jumps[int(fr.gate)]
			if "--half-ash-film" in OS.get_cmdline_user_args():   # 15 s of it coming at the gate, 30 pictures a second (--fixed-fps 30)
				# From the side, so that it is seen to travel across the things that stand still.
				var side := out.cross(Vector3.UP)
				var on := out * (float(fr.r) + float(fr.half))
				var eye := on + side * float(OS.get_environment("SIDE") if OS.has_environment("SIDE") else "16000") + out * 2500.0 + Vector3.UP * 1500.0
				g.place(ship, int(sy.id), sy.offset + eye)
				ph._ash_rpc(int(sy.id), ph.clock() - 85.0, 0)
				for i in 40 + int(OS.get_environment("FILM") if OS.has_environment("FILM") else "450"):
					_put(sy, eye, on)
					await RenderingServer.frame_post_draw
					if i >= 40:
						get_tree().root.get_texture().get_image().save_jpg("%s/ash_%03d.jpg" % [dir, i - 40], 0.92)
				break
			if "--half-marks" in OS.get_cmdline_user_args():   # an enemy's corners before a bright and a dark sky
				ph._ash_rpc(int(sy.id), ph.clock() - 9999.0, 0)
				for way: Array in [["bright", -1.0], ["dark", 1.0]]:
					var eye: Vector3 = ag.normalized() * float(Gen.star_of(sy).r) * 5.0 + Vector3.UP * 300.0
					var to: Vector3 = eye + ag.normalized() * float(way[1]) * 400.0
					var foe: Node = arena.ships[arena.spawn_ship_at(1, "Dart", {}, sy.offset + to + Vector3.UP * 30.0, 0.0, int(sy.id))]
					foe.set_meta("lab_crew", "hostile")
					await _still(sy, "marks_" + str(way[0]), eye, to, "now")
					foe.queue_free()
				break
			for age: float in [25.0, 40.0]:   # from its gate: it comes
				ph._ash_rpc(int(sy.id), ph.clock() - age, 0)
				await _still(sy, "a_gate%d" % int(age), ag * 0.985 + Vector3.UP * 200.0, Vector3.ZERO, "now")
			ph._ash_rpc(int(sy.id), ph.clock() - 40.0, 0)
			await _still(sy, "b_across", -mid * 0.55 + out.cross(Vector3.UP) * mid.length() * 0.35, mid, "now")
			await _still(sy, "c_side", ag.rotated(Vector3.UP, 0.75) * 1.3 + Vector3.UP * 3000.0, mid * 0.8, "now")
			ph._ash_rpc(int(sy.id), ph.clock() - 95.0, 0)
			var red: Node = arena.ships[arena.spawn_ship_at(1, "Dart", {}, sy.offset + mid + out * (float(fr.half) + 3600.0) + out.cross(Vector3.UP) * 60.0, 0.0, int(sy.id))]
			red.set_meta("lab_crew", "hostile")
			await _still(sy, "d_edge", mid + out * (float(fr.half) + 4000.0), mid, "now")
			await _still(sy, "e_in", mid, ag, "now")
			break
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
		if "--half-others" in OS.get_cmdline_user_args():
			await _others(sy, gate.normalized() * near)
			break
		if Array(OS.get_cmdline_user_args()).any(func(x: String): return x.begins_with("--half-twin")):
			for x in OS.get_cmdline_user_args():
				if x.begins_with("--half-move="):
					await _twin(sy, gate * 0.985 + Vector3.UP * 200.0, x.trim_prefix("--half-move="))
			break
		if "--half-edges" in OS.get_cmdline_user_args():
			await _edges(sy, edge + away * 3000.0, away)
			break
		if "--half-fog" in OS.get_cmdline_user_args():
			await _fog(sy, f.pos + away * f.radius * rim * 0.5, away)
			break
		if "--half-guard" in OS.get_cmdline_user_args():
			await _bright(sy, edge, away, f.pos)
			break
		if "--half-close" in OS.get_cmdline_user_args():
			await _film(sy, edge + away * 6000.0, edge - away * 3000.0, film)
			break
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


## --half-others: another camera at the same place sees the same clouds, and the
## graphics level can change in a match (the sheet stays), and whole clouds come
## and go cleanly (-1).
func _others(sy: Dictionary, at: Vector3) -> void:
	g.place(ship, int(sy.id), sy.offset + at)
	var level := Quality.level
	var main: Camera3D = PhenomenaArt.main_view(self).cam
	var sv := SubViewport.new()
	sv.world_3d = main.get_viewport().world_3d
	sv.size = (main.get_viewport() as SubViewport).size
	add_child(sv)
	var cam := Camera3D.new()
	sv.add_child(cam)
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var bad := 0
	for step in [level, Quality.LOW if level == Quality.HIGH else Quality.HIGH, -1, level]:
		CloudHalf.hold = step < 0
		Quality.level = level if step < 0 else step
		for i in (30 if step == level else 8):
			_put(sy, at, Vector3.ZERO)
			cam.global_transform = main.global_transform
			cam.fov = main.fov
			cam.near = main.near
			cam.far = main.far
			cam.cull_mask = CloudHalf.other_view(main.cull_mask)
			await RenderingServer.frame_post_draw
		var a := main.get_viewport().get_texture().get_image()
		var off := _off(a, sv.get_texture().get_image(), "copy_%d" % step)
		a.save_png("%s/others_%d_main.png" % [dir, step])
		var n: int = CloudHalf._one._halves.size() if CloudHalf._one else 0
		var ok: bool = (n > 0) == (step >= 0) and off < 0.08
		bad += int(not ok)
		print("HALF OTHERS level %d: %d clouds at half size, the other camera differs by %.3f at most  %s" % [step, n, off, "ok" if ok else "FAIL"])
		if step != level:
			continue
		# The game's own other cameras: the window on foot, the last look of the
		# dead, the pictures the kill camera keeps.
		var c: Node = rules.arena.controller
		var win: SubViewport = c._window_cam.get_viewport()
		win.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		for i in 3:
			_put(sy, at, Vector3.ZERO)
			c._window_cam.global_transform = main.global_transform
			c._window_cam.fov = main.fov
			c._window_cam.far = main.far
			if i == 1:
				c._fade_from_life()
				Clarity.fighting = true
				c._kc_clock = 9.0
				c._kc_record(0.0)
			await RenderingServer.frame_post_draw
			if i == 1:
				a = main.get_viewport().get_texture().get_image()
				var o := {"window": _off(a, win.get_texture().get_image(), "window_%d" % step),
						"death": _off(a, c._death_vp.get_texture().get_image(), "death_%d" % step),
						"kill camera": _off(a, c._kc_vp.get_texture().get_image(), "kill_%d" % step)}
				print("HALF OTHERS level %d, the game's own: %s" % [step, o])
				for k in o:
					bad += int(o[k] >= (0.08 if k == "death" else 0.2))   # the other two are smaller pictures: the ship's edges and the flat line of paths differ up to 0.16; a missing cloud is 0.4 and more
	print("HALF OTHERS ", "PASS" if bad == 0 else "FAIL")


## How far two pictures of the same view are apart at most, seen small (0..1).
func _off(whole: Image, other: Image, name_: String) -> float:
	other.save_png("%s/others_%s.png" % [dir, name_])
	var a: Image = whole.duplicate()
	var b: Image = other.duplicate()
	a.resize(80, 45, Image.INTERPOLATE_LANCZOS)
	b.resize(80, 45, Image.INTERPOLATE_LANCZOS)
	var off := 0.0
	for y in 45:
		for x in 80:
			off = maxf(off, absf(a.get_pixel(x, y).get_luminance() - b.get_pixel(x, y).get_luminance()))
	return off


## --half-guard: bright things before a cloud (shots, a shield taking a hit, a
## blast, engine glow), the same frozen moment with whole and with half-size
## clouds. A cloud may be softer, but it ends where it ended, and nothing before
## it gets a rim. Both measures are then shown a fault, which they must see.
func _bright(sy: Dictionary, edge: Vector3, away: Vector3, mid: Vector3) -> void:
	var arena: Node = rules.arena
	var side := away.cross(Vector3.UP).normalized()
	var at := edge + away * 170.0
	g.place(ship, int(sy.id), sy.offset + at)
	var foe: Node = arena.ships[arena.spawn_design(1, "Vanguard", sy.offset + edge + away * 110.0 + side * 22.0, 0.6, 0, {}, int(sy.id))]
	var foe_at: Vector3 = foe.global_position
	for s in [ship, foe]:
		s.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": -away, "move": Vector3(0, 0, -1), "volley": 0, "cruise": false})
	for c in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if c.find_children("*", "SubViewportContainer", true, false).is_empty():
			c.visible = false
	for i in 40:
		_put(sy, at, mid)
		foe.global_position = foe_at
		foe.velocity = Vector3.ZERO
		foe.look_at(foe_at + away + side * 0.8, Vector3.UP)
		if i == 28:
			arena._explode(sy.offset + edge + away * 100.0 - side * 32.0, 12.0, true)
		if i in [34, 36, 38]:
			for k in 3:
				var w: String = ["laser", "cannon", "rocket"][k]
				var from: Vector3 = sy.offset + at - away * 20.0 + side * (k * 7.0 - 10.0) + Vector3.UP * (7.0 + k * 3.0)
				arena.fire(ship, w, from, -away * minf(60.0, Clarity.speed(Defs.WEAPONS[w])))
		if i == 38:
			for a in foe.shield_arc_hp.size():
				foe.damage_shield(5.0, a)
		await RenderingServer.frame_post_draw
	Engine.time_scale = 0.0
	var shots := {}
	for how in ["whole", "again", "half", "moved"]:
		CloudHalf.hold = how in ["whole", "again"]
		if how == "moved":
			RenderingServer.frame_pre_draw.connect(_move_balls)
		for i in 4:
			foe.shield_hit_time = Time.get_ticks_msec() / 1000.0 - 0.12
			await RenderingServer.frame_post_draw
		shots[how] = get_tree().root.get_texture().get_image()
		shots[how].convert(Image.FORMAT_RGB8)
		if how != "moved":
			shots[how].save_png("%s/bright%d_%s.png" % [dir, Quality.level, how])
	RenderingServer.frame_pre_draw.disconnect(_move_balls)
	CloudHalf.hold = false
	Engine.time_scale = 1.0
	for s in [ship, foe]:
		s.remove_meta("dev_helm")
	# What everything at half size would do to a ship's edge.
	var soft: Image = shots.whole.duplicate()
	soft.resize(soft.get_width() / 2, soft.get_height() / 2, Image.INTERPOLATE_BILINEAR)
	soft.resize(shots.whole.get_width(), shots.whole.get_height(), Image.INTERPOLATE_BILINEAR)
	var got := {"again": _apart(shots.whole, shots.again), "half": _apart(shots.whole, shots.half), "moved": _apart(shots.whole, shots.moved), "soft": _apart(shots.whole, soft)}
	# Measured 25 Dec: the same twice 2.7 and 43, half size 3.6 and 65, moved 21, soft 53000.
	# Another computer draws a ship's fine edges a little differently each time (240 to
	# 360 on one of ours): what counts is what half size adds. 29 Dec: 16 to 93.
	var ok: bool = got.half[0] < 8.0 and got.half[1] - got.again[1] < 150
	var sees: bool = got.moved[0] >= 8.0 and got.soft[1] >= 200
	print("HALF BRIGHT [worst 16-pixel block, pixels wrong at hard edges] ", got)
	print("HALF GUARD ", "PASS" if ok and sees else ("FAIL: a rim moved or a ship has a fringe" if sees else "FAIL: it no longer sees a fault"))


func _move_balls() -> void:
	for c in CloudHalf._one._halves:
		var bm: ShaderMaterial = CloudHalf._one._halves[c][1].material_override
		bm.set_shader_parameter("half_from", bm.get_shader_parameter("half_from") + Vector2(4, 0))   # 8 pixels of the picture


## Two pictures: how far the worst 16-pixel block is apart (0..255), and how many
## pixels beside a hard edge of the first are clearly brighter or darker.
func _apart(a: Image, b: Image) -> Array:
	var w := a.get_width()
	var h := a.get_height()
	var pa := a.get_data()
	var pb := b.get_data()
	var blocks := PackedFloat32Array()
	blocks.resize((w / 16 + 1) * (h / 16 + 1))
	var wrong := 0
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var i := (y * w + x) * 3 + 1   # green stands for brightness
			var d := pb[i] - pa[i]
			blocks[(y / 16) * (w / 16 + 1) + x / 16] += d
			if absi(d) > 20 and (absi(pa[i + 3] - pa[i - 3]) > 50 or absi(pa[i + w * 3] - pa[i - w * 3]) > 50):
				wrong += 1
	var worst := 0.0
	for v in blocks:
		worst = maxf(worst, absf(v) / 256.0)
	return [snappedf(worst, 0.1), wrong]


func _still(sy: Dictionary, spot: String, at: Vector3, to: Vector3, how: String) -> void:
	g.place(ship, int(sy.id), sy.offset + at)
	for i in 40:
		_put(sy, at, to)
		await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png("%s/%s%d_%s_%s.png" % [dir, sy.type, Quality.level, spot, how])


func _film(sy: Dictionary, from: Vector3, to: Vector3, how: String) -> void:
	const N := 192
	var close := "--half-close" in OS.get_cmdline_user_args()   # only the fog closing, at 190 m/s
	var first := 126 if close else 0
	g.place(ship, int(sy.id), sy.offset + from)
	for i in 30:
		_put(sy, from.lerp(to, first / float(N)), to + (to - from))
		await RenderingServer.frame_post_draw
	var ms := []
	var was: Image = null
	var worst := [0.0, 0]
	for i in range(first, N if not close else 176):
		_put(sy, from.lerp(to, (first + (i - first) * (0.2 if close else 1.0)) / N), to + (to - from))
		var t := Time.get_ticks_usec()
		await RenderingServer.frame_post_draw
		ms.append((Time.get_ticks_usec() - t) / 1000.0)
		var img := get_tree().root.get_texture().get_image()
		img.save_jpg("%s/%s_%03d.jpg" % [dir, how, i], 0.92)
		# Judged without words: names that go as the fog closes are 2 to 3 % by themselves.
		img = PhenomenaArt.main_view(self).cam.get_viewport().get_texture().get_image()
		img.convert(Image.FORMAT_L8)
		img.resize(64, 36, Image.INTERPOLATE_TRILINEAR)
		if was != null:
			var jump := _jump(was, img)
			if jump > worst[0]:
				worst = [jump, i]
		was = img
	print("HALF FILM ", how, " ms a picture: ", ms.map(func(x): return roundi(x)))
	if close:   # vision's limit for a sudden change, as in tools/flash_check.py
		print("HALF CLOSING %s: at most %.2f %% of the picture jumps in one step (at %d), limit 3" % ["PASS" if worst[0] <= 3.0 else "FAIL", worst[0], worst[1]])


## The share (percent) of a 64 x 36 picture that changes by more than 40 of 255.
func _jump(a: Image, b: Image) -> float:
	var pa := a.get_data()
	var pb := b.get_data()
	var n := 0
	for i in 64 * 36:
		n += int(absi(pa[i] - pb[i]) > 40)
	return n * 100.0 / (64 * 36)


## --half-twin=now|half --half-move=turn|cruise: the same flight in two matches, a
## picture per frame, whole clouds in one and half-size clouds in the other. (Not
## both in one match: the sheet is empty in the first frame after a switch, and a
## sheet that came a frame late would not show.)
func _twin(sy: Dictionary, at: Vector3, move: String) -> void:
	const N := 75
	var how := "now" if "--half-twin=now" in OS.get_cmdline_user_args() else "half"
	CloudHalf.hold = how == "now"
	g.place(ship, int(sy.id), sy.offset + at)
	for i in 40:
		RenderingServer.render_loop_enabled = i >= 36
		_put(sy, at, Vector3.ZERO)
		await get_tree().process_frame
	if move == "cruise":
		ship.set_meta("dev_helm", {"pilot": 1, "lock": false, "heading": -at.normalized(), "move": Vector3(0, 0, -1), "volley": 0, "cruise": true})
	var view := PhenomenaArt.main_view(self).cam.get_viewport() as SubViewport
	for i in N:
		if move == "turn":   # 10 degrees a second
			_put(sy, at, at + (-at).rotated(Vector3.UP, deg_to_rad(i / 3.0)))
		await RenderingServer.frame_post_draw
		view.get_texture().get_image().save_png("%s/%s_%s_%03d.png" % [dir, move, how, i])
	print("HALF TWIN %s %s %s: %d pictures, speed %d" % [sy.type, move, how, N, ship.velocity.length()])


## --half-edges: my ship, an Outpost and a far ship before the bright cloud.
func _edges(sy: Dictionary, at: Vector3, away: Vector3) -> void:
	var arena: Node = rules.arena
	var side := away.cross(Vector3.UP).normalized()
	# All three outside every cloud, the nearest such place to the rim.
	var free := func(q: Vector3) -> bool:
		return not sy.features.any(func(f): return f.has("pos") and f.has("radius") and PhenomenaArt.REGION_NAME.has(str(f.kind)) and CloudShape.inside(f, q - f.pos))
	for step in 400:
		var q := at + away * 150.0 * step
		if free.call(q) and free.call(q - away * 700.0 + side * 230.0) and free.call(q - away * 1500.0 - side * 260.0 + Vector3.UP * 120.0):
			at = q
			print("HALF EDGES %d m from the rim" % (150 * step + 3000))
			break
	g.place(ship, int(sy.id), sy.offset + at)
	var things := {"my_ship": ship}
	var spots := {"outpost": at - away * 260.0 + side * 90.0 + Vector3.UP * 40.0, "far_ship": at - away * 600.0 - side * 130.0 + Vector3.UP * 90.0}
	things.outpost = arena.ships[arena.spawn_design(1, "Outpost", sy.offset + spots.outpost, 0.6, 0, {}, int(sy.id))]
	things.far_ship = arena.ships[arena.spawn_design(1, "Vanguard", sy.offset + spots.far_ship, 0.6, 0, {}, int(sy.id))]
	for i in 40:
		_put(sy, at, at - away * 1000.0)
		for k in spots:
			things[k].global_position = sy.offset + spots[k]
			things[k].velocity = Vector3.ZERO
			things[k].global_basis = Basis(Vector3.RIGHT, 0.9) * Basis(Vector3.UP, 0.7)   # not edge on
		await RenderingServer.frame_post_draw
	Engine.time_scale = 0.0
	for k in spots:
		print("HALF EDGES %s was shown: %s, clouds count it in: %s" % [k, things[k].visible, g.system(int(sy.id)).features.any(func(q): return q.has("pos") and CloudShape.inside(q, spots[k] - q.pos))])
	var show := func() -> void:
		for k in spots:
			things[k].visible = true
	RenderingServer.frame_pre_draw.connect(show)
	var cam: Camera3D = PhenomenaArt.main_view(self).cam
	var view := cam.get_viewport() as SubViewport
	var pics := {}
	for how in ["now", "again", "half"]:
		CloudHalf.hold = how != "half"
		for i in 3:
			await RenderingServer.frame_post_draw
		pics[how] = view.get_texture().get_image()
		pics[how].convert(Image.FORMAT_RGB8)
		pics[how].save_png("%s/edges_%s.png" % [dir, how])
	for k in things:
		var c: Vector2 = cam.unproject_position(things[k].global_position)
		print("HALF EDGES %s at %d %d, %d m" % [k, c.x, c.y, cam.global_position.distance_to(things[k].global_position)])
	print("HALF EDGES [worst 16-pixel block, pixels wrong at hard edges] again %s half %s" % [_apart(pics.now, pics.again), _apart(pics.now, pics.half)])
	RenderingServer.frame_pre_draw.disconnect(show)
	Engine.time_scale = 1.0


## --half-fog: a ship in the thick fog at several distances, with the five layers
## as they are and with three: how strongly does it stand out from the empty fog?
func _fog(sy: Dictionary, at: Vector3, away: Vector3) -> void:
	var arena: Node = rules.arena
	g.place(ship, int(sy.id), sy.offset + at)
	var foe: Node = arena.ships[arena.spawn_design(1, "Vanguard", sy.offset + at - away * 300.0, 0.6, 0, {}, int(sy.id))]
	var side := away.cross(Vector3.UP).normalized()
	var ways := {"five": [0.26, 0.34, 0.42, 0.7, 1.0], "three_a": [0.0, 0.51, 0.0, 0.83, 1.0], "four": [0.0, 0.51, 0.42, 0.7, 1.0]}
	for far: float in [100.0, 200.0, 300.0, 400.0, 500.0, 1000.0]:
		var there := at - away * far + side * far * 0.2 + Vector3.UP * far * 0.12
		Engine.time_scale = 1.0
		for i in 46 if far == 100.0 else 8:
			_put(sy, at, at - away * 1000.0)
			foe.global_position = sy.offset + there
			foe.velocity = Vector3.ZERO
			await RenderingServer.frame_post_draw
		Engine.time_scale = 0.0
		var fog: NebulaFog = NebulaFog._owner
		var view := PhenomenaArt.main_view(self).cam.get_viewport() as SubViewport
		var line := ""
		for way in ways:
			for k in fog._shells.size():
				fog._shells[k][2] = ways[way][k]
				fog._shells[k][0].layers = Clarity.LAYER_FAR if ways[way][k] > 0.0 else 0
			var pics := []
			for there_is in [true, false]:
				foe.set_meta("dev_gone", not there_is)
				var gone := func() -> void: foe.visible = there_is
				RenderingServer.frame_pre_draw.connect(gone)
				for i in 3:
					await RenderingServer.frame_post_draw
				RenderingServer.frame_pre_draw.disconnect(gone)
				var im := view.get_texture().get_image()
				im.convert(Image.FORMAT_RGB8)
				pics.append(im)
				if there_is:
					im.save_png("%s/fog_%d_%s.png" % [dir, far, way])
			line += " %s=%s" % [way, _stands_out(pics[0], pics[1])]
		if far == 100.0:
			var ms := {"five": [], "three_a": [], "four": []}
			for turn in 11:
				for way in ms:
					for k in fog._shells.size():
						fog._shells[k][2] = ways[way][k]
						fog._shells[k][0].layers = Clarity.LAYER_FAR if ways[way][k] > 0.0 else 0
					await RenderingServer.frame_post_draw
					ms[way].append(await _frame())
			for way in ms:
				ms[way].sort()
			print("HALF FOG ms of processor a picture: five %d, three %d, four %d" % [ms.five[5], ms.three_a[5], ms.four[5]])
		print("HALF FOG sight %d, ship at %d m [pixels over 8 shades, over 20, mean of the ship's, most]:%s" % [fog.sight, far, line])
	Engine.time_scale = 1.0


func _stands_out(a: Image, b: Image) -> Array:
	var pa := a.get_data()
	var pb := b.get_data()
	var n := [0, 0]
	var sum := 0.0
	var most := 0.0
	for i in range(0, pa.size(), 3):
		var d := absf((pa[i] - pb[i]) * 0.3 + (pa[i + 1] - pb[i + 1]) * 0.59 + (pa[i + 2] - pb[i + 2]) * 0.11)
		if d > 8.0:
			n[0] += 1
			sum += d
		n[1] += int(d > 20.0)
		most = maxf(most, d)
	return [n[0], n[1], snappedf(sum / maxf(n[0], 1.0), 0.1), roundi(most)]
