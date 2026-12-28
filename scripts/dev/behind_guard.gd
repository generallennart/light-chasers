extends "res://scripts/dev/shape_guard.gd"
## A mark in the world passes behind a panel, never over one (PaneMask). An
## enemy flies behind the globe and the ship bar
## and through open sky; with the marks on and off the panel must be the same
## picture, the sky must not (or nothing was measured).
##   --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading --behind-guard[=DIR]

const FAR := 700.0
const SAME := 12          # of 255: less is the noise of a drawn frame
const FEW := 40           # pixels that may differ: a hand of the globe moves

var _spot := Vector2.INF  # where on the screen the enemy stands
var _bad: Array[String] = []
var layers: Array = []    # what draws marks


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--behind-guard="):
			_dir = a.trim_prefix("--behind-guard=")
	add_child(_view)
	_run.call_deferred()


func _process(_d: float) -> void:
	if _spot == Vector2.INF or not is_instance_valid(_foe) or get_tree().paused:
		return
	var split: Control = ctl._split
	var big: Rect2 = split._rects[0]
	_foe.global_position = split._cams[0].project_position((_spot - big.position) * split._subs[0].get_visible_rect().size / big.size, FAR)
	_foe.velocity = _me.velocity


func _physics_process(_d: float) -> void:
	pass


func _run() -> void:
	await _wait(4.0)
	ctl = arena.controller
	_me = arena.ships.get(arena.crew[1].ship)
	_me.global_basis = _me.global_basis.rotated(Vector3.UP, PI)   # away from the star
	await _wait(1.0)
	_foe = arena.ships[arena.spawn_ship_at(1 - int(_me.team), "Ranger", DesignLib.get_design("Ranger"), _me.global_transform * Vector3(0, 0, -FAR), 0.0, int(_me.system))]
	for s: Node in [_me, _foe]:
		s.set_meta("tutorial_safe", true)
	_me.target_id = _foe.ship_id
	await _wait(2.0)
	layers = ctl._markers.get_parent().get_children().filter(func(c: Node) -> bool: return c is CanvasItem and c.material is ShaderMaterial and c.material.shader.code == PaneMask.CODE)
	if "--no-mask" in OS.get_cmdline_user_args():   # as it was before, for a picture
		for l: CanvasItem in layers:
			l.material = null
	var panes := {"the globe": ctl._globe.get_global_rect(), "the ship bar": ctl.ship_bar.get_global_rect()}
	panes["open sky"] = Rect2(700, 180, 200, 160)
	for what: String in panes:
		var r: Rect2 = panes[what]
		if not r.has_area():
			continue
		for lock: bool in [true, false]:
			_me.target_id = _foe.ship_id if lock else 0
			_spot = r.get_center()
			await _wait(0.8)
			var n: int = await _over(r, "%s%s" % [what.replace(" ", "_"), "" if lock else "_free"])
			print("[behind] %s, %s: %d pixels at %s" % [what, "locked" if lock else "free", n, r])
			if what == "open sky" and lock and n < 100:
				_bad.append("the mark in open sky was not seen (%d pixels)" % n)
			elif what != "open sky" and n > FEW:
				_bad.append("%s: %d pixels of a mark lie on it (%s)" % [what, n, "locked" if lock else "free"])
	# The target's window steps out of its target's way: no mark lies on it.
	for w: Rect2 in Clarity.card_windows:
		_me.target_id = _foe.ship_id
		_spot = w.get_center()
		await _wait(1.5)
		if Clarity.card_windows.any(func(c: Rect2) -> bool: return c.has_point(_spot)):
			_bad.append("the target window stays over its target")
	print("BEHIND GUARD ", "PASS" if _bad.is_empty() else "FAIL: %s" % "; ".join(_bad))
	get_tree().quit(0 if _bad.is_empty() else 1)


## Pixels in `r` that are another colour with the marks than without. The
## game stands still for the two pictures.
func _over(r: Rect2, name: String) -> int:
	if _dir != "":
		await _view.still("%s/%s.png" % [_dir, name])
	get_tree().paused = true
	var pics: Array[Image] = []
	for shown: bool in [true, false]:
		for l: CanvasItem in layers:
			l.self_modulate.a = 1.0 if shown else 0.0   # its own drawing, not its children
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		pics.append(get_viewport().get_texture().get_image())
	for l: CanvasItem in layers:
		l.self_modulate.a = 1.0
	get_tree().paused = false
	var n := 0
	var c := r.get_center()
	for y in range(int(maxf(0.0, r.position.y)), int(minf(r.end.y, pics[0].get_height()))):
		for x in range(int(maxf(0.0, r.position.x)), int(minf(r.end.x, pics[0].get_width()))):
			if name.begins_with("the_globe") and Vector2(x, y).distance_to(c) > r.size.x * 0.5 - 1.0:
				continue
			var a := pics[0].get_pixel(x, y)
			var b := pics[1].get_pixel(x, y)
			if maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))) * 255.0 > SAME:
				n += 1
	return n
