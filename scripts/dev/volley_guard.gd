extends Node
## Four big guns land together on a near hull, on a slow computer (20 frames a
## second): under 3 % of the view may jump from one frame to the next, the limit
## for every flash (vision, 25 Dec: "on every computer"). Same measure as
## tools/flash_check.py: 64 x 36 blocks, a jump = more than 40 levels.
## Needs a display (xvfb) and --fixed-fps 20 (60 = the fast one):
##   --offline --bots=0 --scenario=1 --test-mode --no-loading --quality=0
##   --my-ship=Ranger --enemy-ship=Vanguard --volley-guard=cannon_l[,rocket_m] [--volley-film=DIR]

const LIMIT := 3.0
const STEP := 40
const GAP := 45.0       # m to the hull
const GUNS := 4
const SECONDS := 1.3    # the volley, its hits and the next volley
const AGAIN := 0.85     # s from one volley to the next
const SIZE := Vector2i(640, 360)

var arena: Node
var weapons: PackedStringArray = []
var film := ""
var _hold := {}         # ship -> where it stands


func _ready() -> void:
	process_priority = -999
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--volley-film="):
			film = a.trim_prefix("--volley-film=")
			DirAccess.make_dir_recursive_absolute(film)
	await get_tree().create_timer(2.0).timeout
	var split: Node = arena.controller._split
	var me: Node = arena.ships.get(int(arena.crew[multiplayer.get_unique_id()].ship))
	var foe: Node = arena.ships.get(arena._nearest_enemy(me.team, me.global_position))
	for s in [me, foe]:
		s.set_meta("tutorial_safe", true)
	var eye := Transform3D(Basis.looking_at(Vector3(0.4, -0.15, -1.0), Vector3.UP), me.global_position + Vector3(0, 60, 0))
	var b := eye.basis
	_hold[me] = Transform3D(b, eye * Vector3(-14, -22, 40))
	_hold[foe] = Transform3D(Basis.looking_at(b * Vector3(-0.8, 0.0, -0.45), b * Vector3(0.0, 0.85, 0.5)), eye * Vector3(0, 0, -GAP))
	await get_tree().create_timer(0.5).timeout
	# The camera stands still. The trails behind shots are sized for the split's
	# main camera, so it has to be that one.
	arena.controller.set_process(false)
	split.set_process(false)
	var cam: Camera3D = split._cams[0]
	cam.global_transform = eye
	cam.fov = 60.0
	var vp: SubViewport = split._subs[0]
	split._holders[0].stretch = false
	vp.size = SIZE
	vp.size_2d_override = Vector2i.ZERO
	var bad := ""
	var fps := 0.0
	for w in weapons:
		for k in foe.shield_arc_hp.size():
			foe.shield_arc_hp[k] = 0.0
		seed(7)
		var last := PackedInt32Array()
		var worst := 0.0
		var at := -1
		var fired := 0
		var landed := 0
		var t := 0.0
		var k := 0
		var hp := _hp(foe)
		while t < SECONDS:
			if t >= fired * AGAIN:
				fired += 1
				var from := eye * Vector3(-10, -12, -8)
				for g in GUNS:
					var to: Vector3 = foe.global_position + b * Vector3(randf_range(-9, 9), randf_range(-3, 3), 0)
					arena.fire(me, w, from, (to - from).normalized() * Clarity.speed(Defs.WEAPONS[w]), "gun1")
			await RenderingServer.frame_post_draw
			var im := vp.get_texture().get_image()
			if film != "":
				im.save_png("%s/%s_%03d.png" % [film, w, k])
			var now := _blocks(im)
			if not last.is_empty():
				var n := 0
				for i in now.size():
					n += 1 if absi(now[i] - last[i]) > STEP else 0
				if n * 100.0 / now.size() > worst:
					worst = n * 100.0 / now.size()
					at = k
			last = now
			var d: float = get_process_delta_time()
			fps = 1.0 / d
			t += d
			k += 1
			if _hp(foe) < hp - 0.1:
				landed += 1
				hp = _hp(foe)
		print("VOLLEY %d x %s: worst jump %.2f %% of the view at frame %d of %d (%.0f a second, limit %.0f %%)" % [GUNS, w, worst, at, k, fps, LIMIT])
		if landed == 0:
			bad += " %s hit nothing;" % w
		elif worst > LIMIT:
			bad += " %s %.2f %%;" % [w, worst]
		await get_tree().create_timer(4.0).timeout   # its glow has gone
	print("VOLLEY GUARD ", "PASS" if bad == "" else "FAIL:" + bad)
	get_tree().quit(0 if bad == "" else 1)


func _process(_delta: float) -> void:
	for s: Node3D in _hold.keys():
		if is_instance_valid(s):
			s.global_transform = _hold[s]
			s.velocity = Vector3.ZERO


func _hp(s: Node) -> float:
	var sum := 0.0
	for h: float in s.hp:
		sum += h
	return sum


## Mean brightness of 64 x 36 blocks.
func _blocks(im: Image) -> PackedInt32Array:
	im.convert(Image.FORMAT_L8)
	var data := im.get_data()
	var wide := im.get_width()
	var step := wide / 64
	var out := PackedInt32Array()
	out.resize(64 * 36)
	for y in 36 * step:
		for x in 64 * step:
			out[y / step * 64 + x / step] += data[y * wide + x]
	for i in out.size():
		out[i] /= step * step
	return out
