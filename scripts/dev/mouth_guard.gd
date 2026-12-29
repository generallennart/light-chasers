extends Node
## A ship flies into a wormhole's mouth and comes out of the far one: under 3 %
## of the screen may jump from one frame to the next, the limit for every flash
## (before 29 Dec the mouth vanished in one frame: 42 %). Same measure as
## tools/flash_check.py: 64 x 36 blocks, a jump = more than 40 levels, at the
## film's own rate. The frame in which you are in another system, and the next
## one, in which its sky and dust have arrived, are named apart: the old view
## fades over the new one, but plates and echoes change at once (4.6 % in dust,
## 49 % as a bare cut), so they have a limit of their own.
## Needs a display (xvfb) and --fixed-fps 30:
##   --offline --galaxy --seed=5 --no-bot-teams --no-loading --quality=0
##   --wormholes=1 --wormhole-kind=permanent --mouth-guard [--mouth-film=DIR]

const LIMIT := 3.0
const CHANGE := 8.0      # % in the frames of the change of system
const STEP := 40
const START := 330.0     # m from the mouth
const SPEED := 80.0

var arena: Node
var film := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mouth-film="):
			film = a.trim_prefix("--mouth-film=")
			DirAccess.make_dir_recursive_absolute(film)
	await get_tree().create_timer(3.0).timeout
	var g: Node = arena.galaxy
	var me: Node3D = arena.ships.get(int(arena.crew[multiplayer.get_unique_id()].ship))
	if me == null or g == null or g.data.get("wormholes", []).is_empty():
		_end("no ship or no wormhole")
		return
	me.set_meta("tutorial_safe", true)
	var hole: Dictionary = g.data.wormholes[0]
	var mouth: Vector3 = g.to_world(hole.a, hole.pos_a)
	var from: Vector3 = (g.system(hole.a).offset - mouth).normalized()
	g.place(me, hole.a, mouth + from * START)
	me.global_basis = Basis.looking_at(-from, Vector3.UP)
	me.velocity = -from * SPEED
	await get_tree().create_timer(1.0).timeout   # the view and its plates have settled
	var last := PackedInt32Array()
	var was: int = g.ship_system(me)
	var worst := 0.0
	var at := 0.0
	var cut := ""
	var cut_k := -9
	var change := 0.0
	var ride := -1.0
	var t := 0.0
	var k := 0
	while t < 20.0 and (ride < 0.0 or t < ride + g.WORM_TRANSIT + 1.5):
		if not me.has_meta("worm") and cut == "":
			me.velocity = (mouth - me.global_position).normalized() * SPEED
		elif ride < 0.0:
			ride = t
		await RenderingServer.frame_post_draw
		var im := get_viewport().get_texture().get_image()
		if film != "":
			im.save_png("%s/m%03d.png" % [film, k])
		var now := _blocks(im)
		if not last.is_empty():
			var n := 0
			for i in now.size():
				n += 1 if absi(now[i] - last[i]) > STEP else 0
			var jump := n * 100.0 / now.size()
			if g.ship_system(me) != was:
				was = g.ship_system(me)
				cut_k = k
				change = jump
				cut = "%.1f %% at %.2f s" % [jump, t - ride]
			elif k == cut_k + 1:
				cut += ", then %.1f %%" % jump
				change = maxf(change, jump)
			elif jump > worst:
				worst = jump
				at = t - ride
		last = now
		t += get_process_delta_time()
		k += 1
	print("MOUTH worst jump %.2f %% of the screen, %.2f s from being swallowed (limit %.0f %%, %d frames, %.0f a second); the other system: %s" % [worst, at, LIMIT, k, k / maxf(t, 0.01), cut])
	if cut == "":
		_end("never came out on the far side")
	elif worst > LIMIT:
		_end("%.2f %%" % worst)
	elif change > CHANGE:
		_end("the other system cuts in, %.1f %%" % change)
	else:
		_end("")


func _end(bad: String) -> void:
	print("MOUTH GUARD ", "PASS" if bad == "" else "FAIL: " + bad)
	get_tree().quit(0 if bad == "" else 1)


## Mean brightness of 64 x 36 blocks.
func _blocks(im: Image) -> PackedInt32Array:
	im.convert(Image.FORMAT_L8)
	im.resize(64, 36, Image.INTERPOLATE_TRILINEAR)
	var out := PackedInt32Array()
	for v in im.get_data():
		out.append(v)
	return out
