extends Node
## Dev: stills of two colliding winds (WindPair) from fixed places in the
## pair's own frame. --wind-look=DIR[:view,view] with --offline --galaxy
## --lab-start=colliding_wind. Writes DIR/NAME.png and DIR/NAME_grey.png,
## without the HUD ("play" keeps it). --wind-film: a slow fly-past instead
## (use with --write-movie).

var arena: Node
var arg := ""
var _s: Node
var _sys: Dictionary
var _xf := Transform3D()
var _on := false

# name -> [eye, look at], km: +x to the big star, y up, small star at x = -24.
const VIEWS := {
	"far": [Vector3(10, 11, -88), Vector3(0, 0, 0)],
	"45km": [Vector3(-2, 8, -45), Vector3(-4, 0, 0)],
	"12km": [Vector3(-9, 4, 13), Vector3(-17, 0, 0)],
	"4km": [Vector3(-11.5, 1.2, 4), Vector3(-16, 0.2, 0)],
	"axis": [Vector3(1, 0.6, 0.4), Vector3(-24, 0, 0)],
	"axis_front": [Vector3(12, 1.5, 9), Vector3(-24, 0, 0)],
	"axis_back": [Vector3(-52, 2, 0.5), Vector3(-10, 0, 0)],
	"axis_side": [Vector3(-24, 2, -30), Vector3(-24, 0, 0)],
	"above": [Vector3(10, 330, 150), Vector3(0, 0, 8)],
}


func _ready() -> void:
	process_priority = 999
	_go.call_deferred()


## Own camera: after the game's cameras moved, before the dust looks at them.
func _process(_dt: float) -> void:
	if not _on:
		return
	var cams: Array = [get_viewport().get_camera_3d()]
	var split = arena.controller.get("_split") if arena.controller else null
	if split:
		cams.append_array(split._cams)
	for cm in cams:
		if is_instance_valid(cm) and cm:
			cm.global_transform = _xf
			cm.far = Clarity.far() * (2.2 if _sys.type == "colliding_wind" else 1.0)


func _pair() -> Basis:
	var x: Vector3 = (GalaxyGen.binary_pos(_sys, arena.galaxy.phenomena.clock())[0] as Vector3).normalized()
	return Basis(x, Vector3.UP, x.cross(Vector3.UP))


## A place at angle `th` (rad behind the small star): `lane` 0 = in the middle of
## the arm's turn n, 0.5 = in the middle of the lane outside it.
func _spot(th: float, n: float) -> Vector3:
	var p := WindArm.arm_params(_sys, arena.galaxy.phenomena.clock())
	var a := float(p.a2) - th
	var r := float(p.r0) + float(p.step) * (n + th / TAU)
	return Vector3(cos(a) * r, 0, sin(a) * r)


func _aim(eye: Vector3, at: Vector3, with_ship := false) -> void:
	_xf = Transform3D(Basis.looking_at(at - eye, Vector3.UP), eye + _sys.offset)
	var hold := _xf * (Vector3(0, -14, -70) if with_ship else Vector3(0, 0, 900))
	arena.galaxy.place(_s, _sys.id, hold)
	_s.global_basis = _xf.basis
	_s.velocity = Vector3.ZERO
	_s.set_meta("shot_hold", hold)


func _go() -> void:
	await get_tree().create_timer(6.5).timeout
	_s = arena.ships[arena.crew[1].ship]
	_sys = arena.galaxy.system(arena.galaxy.ship_system(_s))
	_on = true
	var dir := arg.get_slice(":", 0)
	var names: Array = VIEWS.keys() + ["lane", "in_arm", "arm_wall", "play", "play_lane", "play_arm", "play_gate", "play_across", "gate"]
	if ":" in arg:
		names = Array(arg.get_slice(":", 1).split(","))
	if "--wind-film" in OS.get_cmdline_user_args():
		names = []
		_hud(false)
		var t0: float = Time.get_ticks_msec() / 1000.0
		var k := 0.0
		while k < 1.0:
			k += get_process_delta_time() / 26.0
			var e := smoothstep(0.0, 1.0, k)
			var b := _pair()
			# In along a lane, past the bowl, out over the arm's first turn.
			var eye := (b * Vector3(8, 7, -82)).lerp(b * Vector3(-13, 4, -20), minf(e * 1.6, 1.0)).lerp(b * Vector3(-36, 6, -22), clampf(e * 2.4 - 1.4, 0.0, 1.0))
			_aim(eye * 1000.0, b * Vector3(-14, 0, 0) * 1000.0)
			await get_tree().process_frame
		print("WIND FILM done ", t0)
		get_tree().quit()
		return
	if "--wind-perf" in OS.get_cmdline_user_args():
		await _perf()
		return
	for n in names:
		_hud(n.begins_with("play"))
		if n == "lane":
			_aim(_spot(2.2, 0.5) + Vector3(0, 1500, 0), _spot(3.0, 0.5), true)
		elif n == "arm_wall":
			_aim(_spot(2.2, 0.72) + Vector3(0, 1500, 0), _spot(2.5, 0.0))
		elif n == "in_arm":
			_aim(_spot(2.6, 1.0), _spot(3.2, 1.0), true)
		elif n == "play_lane":
			_aim(_spot(2.2, 0.5) + Vector3(0, 1500, 0), _spot(3.0, 0.5), true)
		elif n in ["play_gate", "gate"]:
			# What you see on arrival: beside the first gate, toward the stars.
			var g: Vector3 = _sys.jumps.values()[0]
			_aim(g * 0.985 + Vector3(0, 300, 0), Vector3.ZERO, true)
		elif n == "play_across":
			_aim(_spot(4.2, 0.5) + Vector3(0, 900, 0), _spot(5.0, 0.3), true)
		elif n == "play_arm":
			_aim(_spot(2.6, 1.0), _spot(3.2, 1.0), true)
		elif n.begins_with("star"):   # any system with one star: star4 = from 4 of its radii away
			var r := float(GalaxyGen.star_of(_sys).r)
			_aim(Vector3(0.35, 0.22, -1.0).normalized() * r * float(n.trim_prefix("star")), Vector3.ZERO)
		elif n == "play":
			_aim(_spot(4.2, 0.45) + Vector3(0, 900, 0), Vector3.ZERO, true)
		else:
			var b := _pair()
			_aim(b * (VIEWS[n][0] as Vector3) * 1000.0, b * (VIEWS[n][1] as Vector3) * 1000.0)
		await get_tree().create_timer(2.6).timeout
		await RenderingServer.frame_post_draw
		var split2 = arena.controller.get("_split") if arena.controller else null
		var vp: Viewport = split2._cams[0].get_viewport() if split2 and not n.begins_with("play") else get_viewport()
		var im := vp.get_texture().get_image()
		im.save_png("%s/%s.png" % [dir, n])
		im.convert(Image.FORMAT_L8)
		im.save_png("%s/%s_grey.png" % [dir, n])
	print("WIND LOOK done")
	get_tree().quit()


func _hud(on: bool) -> void:
	for l in get_tree().root.find_children("*", "Label3D", true, false):
		(l as Label3D).visible = on
	_s.visible = on


## --wind-perf: the frame with and without the dust, Low and High. In any other
## system (--lab-start=TYPE) the same with its big clouds, to compare. Ratios
## only mean something on the machine that printed the adapter's name.
func _perf() -> void:
	print("WIND PERF on ", RenderingServer.get_video_adapter_name(), " in ", _sys.type)
	var root := get_tree().root
	var arm: MeshInstance3D = root.find_child("Arm", true, false)
	var dust: Array = [arm] if arm else []
	var spots := {}
	if arm:
		spots = {"gate": [(_sys.jumps.values()[0] as Vector3) * 0.985, Vector3.ZERO], "lane": [_spot(2.2, 0.5), _spot(3.0, 0.5)],
			"wall": [_spot(4.2, 0.5), Vector3.ZERO], "inside": [_spot(2.6, 1.0), _spot(3.2, 1.0)]}
	else:
		for n in root.find_children("*", "Node3D", true, false):
			if n is NebulaFog:
				dust.append_array(n.find_children("*", "VisualInstance3D", true, false))
		for f: Dictionary in _sys.features:
			if str(f.kind).begins_with("nebula") or f.kind == "dust":
				var c: Vector3 = f.pos
				spots["1.3 radii from a %s" % f.kind] = [c + Vector3(f.radius * 1.3, 0, 0), c]
				spots["inside a %s" % f.kind] = [c + Vector3(f.radius * 0.4, 0, 0), c]
				break
	for lv in [Quality.LOW, Quality.HIGH]:
		Quality.set_level(lv)
		if arm:
			(arm.material_override as ShaderMaterial).set_shader_parameter("steps", 26 if Quality.low() else 44)
			(arm.material_override as ShaderMaterial).set_shader_parameter("fine", 0 if Quality.low() else 1)
		for n in spots:
			_aim(spots[n][0] + Vector3(0, 300, 0), spots[n][1], true)
			await get_tree().create_timer(2.0).timeout
			var ms: Array = []
			var was: Array = dust.map(func(d): return d.layers)
			for on in [true, false]:
				for k in dust.size():
					dust[k].layers = was[k] if on else 0
				for i in 3:
					await get_tree().process_frame
				var t0 := Time.get_ticks_usec()
				for i in 14:
					await get_tree().process_frame
				ms.append((Time.get_ticks_usec() - t0) / 14000.0)
			for k in dust.size():
				dust[k].layers = was[k]
			print("WIND PERF %s %s: %.0f ms with the dust, %.0f without (%+.0f %%)" % [Quality.NAMES[lv], n, ms[0], ms[1], (ms[0] / ms[1] - 1.0) * 100.0])
	get_tree().quit()
