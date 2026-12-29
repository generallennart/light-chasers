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
				ph._ash_rpc(int(sy.id), ph.clock() - 85.0, 0)
				if OS.get_environment("SIDE") == "0":   # from the gate itself: it closes over you
					eye = ag * 0.985 + Vector3.UP * 200.0
					on = Vector3.ZERO
					# (from LEAD s before it closes over the picture)
					ph._ash_rpc(int(sy.id), ph.clock() - 20.0, 0)
					var lead := AshFront.reaches_in(sy, eye, ph.clock()) - float(OS.get_environment("LEAD") if OS.has_environment("LEAD") else "7")
					ph._ash_rpc(int(sy.id), ph.clock() - 20.0 - lead, 0)
				g.place(ship, int(sy.id), sy.offset + eye)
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
## graphics level can change in a match (High: full size, back: half again).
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
	for step in [level, Quality.HIGH, level]:
		Quality.level = step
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
		var ok: bool = (n > 0) == (step < Quality.HIGH) and off < 0.08
		bad += int(not ok)
		print("HALF OTHERS level %d: %d clouds at half size, the other camera differs by %.3f at most  %s" % [step, n, off, "ok" if ok else "FAIL"])
		if step == Quality.HIGH:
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
	var ok: bool = got.half[0] < 8.0 and got.half[1] < 200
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
