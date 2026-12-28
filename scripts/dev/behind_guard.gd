extends "res://scripts/dev/shape_guard.gd"
## A mark in the world passes behind a panel, never over one (PaneMask). An
## enemy flies behind the globe and the ship bar
## and through open sky; with the marks on and off the panel must be the same
## picture, the sky must not (or nothing was measured).
##   --offline --galaxy --seed=5 --pirates=0 --no-bot-teams --no-loading --shot-firing --behind-guard[=DIR]

const FAR := 700.0
const SAME := 12          # of 255: less is the noise of a drawn frame
const FEW := 60           # pixels that may differ: a hand of the globe moves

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
	await _dangers(panes)
	# The target's window steps out of its target's way: no mark lies on it.
	for k in 2 if not Clarity.card_windows.is_empty() else 0:
		var w := Clarity.card_windows[0]
		_me.target_id = _foe.ship_id
		_spot = w.get_center()
		await _wait(1.5)
		if _dir != "":
			await _view.still("%s/window_%d.png" % [_dir, k])
		for q: Rect2 in [ctl._pilot_hud._row_back, ctl._split.also_rect, ctl._volley_bar.get_global_rect()]:
			if Clarity.card_windows.any(func(c: Rect2) -> bool: return c.grow(8.0).intersects(q)):
				_bad.append("the target window touches the words at %s" % q)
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


## A danger is never lost behind a panel (vision, 28 Dec): the arrow and words
## of what comes, and FIRING AT YOU, stand in the open wherever it is.
func _dangers(panes: Dictionary) -> void:
	var bw: Control = ctl._body_warn
	var at := {"r": Rect2()}
	var spot := func() -> void:
		at.r = bw._way_mark(_foe.global_position, "HIDE BEHIND IT", true, true, WarheadWarn.COL)
		at.words = bw._way_own
	bw.draw.connect(spot)
	var tried := 0
	for what: String in panes:
		var r: Rect2 = panes[what]
		for k in 9:
			_spot = r.position + r.size * Vector2(0.1 + 0.4 * (k % 3), 0.1 + 0.4 * (k / 3))
			for lock: bool in [true, false]:
				_me.target_id = _foe.ship_id if lock else 0
				await _wait(0.2)
				tried += 1
				if not at.r.has_area() or PaneMask.cuts(at.words.grow(-2.0)):
					_bad.append("%s %d: the danger's words at %s are cut" % [what, k, at.words])
				elif bw.way_dir == Vector2.ZERO and PaneMask.hides(Rect2(_spot, Vector2.ZERO).grow(18.0)):
					_bad.append("%s %d: its ring lies behind it, and no arrow" % [what, k])
				var split: Control = ctl._split
				var listed: bool = _foe.ship_id in split.fire_listed
				if not split.fire_listed.is_empty() and PaneMask.cuts(split.also_rect.grow(-3.0)):
					_bad.append("%s %d: the line of who fires at %s is cut" % [what, k, split.also_rect])
				var words: bool = split.fire_words_at.any(func(q: Rect2) -> bool: return not PaneMask.cuts(q.grow(-3.0)))
				var corners: bool = lock and split.corners_drawn.filter(func(q: Rect2) -> bool: return not PaneMask.hides(q)).size() >= 2
				if not (listed or words or corners):
					_bad.append("%s %d, %s: nothing says that it fires" % [what, k, "locked" if lock else "free"])
				if _dir != "" and k == 4 and lock:
					await _view.still("%s/danger_%s.png" % [_dir, what.replace(" ", "_")])
	bw.draw.disconnect(spot)
	print("[behind] %d places tried for a danger" % tried)
	if not _foe.ship_id in ctl._split._attackers():
		_bad.append("nobody fires: --shot-firing is missing")
