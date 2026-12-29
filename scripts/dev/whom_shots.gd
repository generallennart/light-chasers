extends "res://scripts/dev/playtest.gd"
## Guard and stills: the broken ring before the name of a ship that is nearly lost
## (NearEnd.before, specs/whom-to-hit.md): enemies and your own team, in free
## flight, locked on, at the edge and on the globe; never on a ship you do not see.
## Run: -- --offline --no-loading --test-mode --lab-my-count=3 --lab-enemy-count=3
##   --bots=4 --my-ship=Ranger --enemy-ship=Vanguard --playtest=whom --whom-out=/tmp/x
## Prints "WHOM GUARD OK", or the fails.

const Globe := preload("res://scripts/clarity/globe.gd")

var _fails := []
var _out := "/tmp/whom"
var _beside: Node
var _cloaked := []   # [ship, state]
var _hold := {}   # ship -> its place seen from yours


func _physics_process(_d: float) -> void:
	if _cloaked:
		_cloaked[0].cloak = _cloaked[1]   # it has no cloak: the host would end it
		_cloaked[0].cloak_t = 30.0
	for s: Node in _hold.keys():   # everybody stays where the picture wants them
		s.global_position = ship().global_position + _hold[s]
		s.velocity = Vector3.ZERO


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)


func _picture() -> Image:
	await wait(0.5)
	await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _still(name: String) -> void:
	(await _picture()).save_png("%s_%s.png" % [_out, name])


func _hurt(s: Node, f: float) -> void:
	var i := NearEnd.last_of(s, "brain")
	s.hp[i] = s.max_hp[i] * f


## Ship ids with a ring before their name now.
func _ringed() -> Array:
	await wait(0.4)
	await RenderingServer.frame_post_draw
	var ids: Array = NearEnd.signs.map(func(r: Array) -> int: return r[0]) if Engine.get_process_frames() - NearEnd._signs_frame <= 1 else []
	ids.sort()
	return ids


func _on_globe(s: Node) -> bool:
	var c: Dictionary = ctl()._globe._contacts.get(s.ship_id, {})
	return not c.is_empty() and c.crack.is_visible_in_tree()


## In grey the ring is light where it stands and dark at its crack.
func _in_grey(img: Image, what: String) -> void:
	var k := img.get_width() / get_viewport().get_visible_rect().size.x
	for r: Array in NearEnd.signs:
		var c: Vector2 = r[4]
		var lum := func(a: float) -> float: return img.get_pixelv(Vector2i((c + Vector2.from_angle(a) * NearEnd.SIGN_R) * k)).get_luminance()
		for half in 2:
			var a := NearEnd.CRACK + PI * half
			_check(lum.call(a) < 0.35, "%s, ship %d: the ring is not broken in grey (%.2f)" % [what, r[0], lum.call(a)])
			_check(lum.call(a + PI / 2.0) > 0.6, "%s, ship %d: the ring is faint in grey (%.2f)" % [what, r[0], lum.call(a + PI / 2.0)])


## With Tab every name is longest: none on the target's bracket, the line to it
## ends before its words.
func _tab_clear() -> void:
	await RenderingServer.frame_post_draw
	var v: Control = ctl()._split
	for id: int in v.names_said:
		var n: Array = v.names_said[id]
		if Engine.get_process_frames() - n[2] <= 1:
			_check(not v._target_corners.any(func(q: Rect2) -> bool: return q.intersects(n[1])), "%s lies on the target's bracket" % n[0])
	var words: Rect2 = Clarity.target_label_rect
	_check(not v._other_hulls(target()).any(func(q: Rect2) -> bool: return q.intersects(words)), "the target's words lie on another ship, its bracket or bar")
	_check(NearEnd.signs.any(func(r: Array) -> bool: return r[0] == _beside.ship_id), "with Tab the weak ship beside the target lost its ring")
	_check(Engine.get_process_frames() - v.names_said.get(_beside.ship_id, ["", Rect2(), -99])[2] <= 1, "with Tab the weak ship beside the target lost its name, with free sky over it")
	_check(words.has_area() and v.lock_line.size() == 2, "no words or no line at the target")
	if v.lock_line.size() == 2:
		for k in 21:
			_check(not words.has_point(v.lock_line[0].lerp(v.lock_line[1], k / 20.0)), "the line to the target runs through its words")


func _run() -> void:
	while ship() == null:
		await get_tree().process_frame
	await frames(20)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--whom-out="):
			_out = a.trim_prefix("--whom-out=")
	var me: Node = ship()
	var foes := []
	var own := []
	for id in arena.ships:
		var s: Node = arena.ships[id]
		if s != me:
			(own if s.team == me.team else foes).append(s)
	var b: Basis = me.global_basis
	_hold[foes[0]] = b * Vector3(-60, 14, -240)
	_hold[foes[1]] = b * Vector3(45, 8, -300)
	_hold[foes[2]] = b * Vector3(260, 10, 60)
	_hold[own[0]] = b * Vector3(95, -70, -210)
	_hold[own[1]] = b * Vector3(-240, 0, 80)
	await wait(1.0)
	_check((await _ringed()).is_empty(), "a whole ship has a ring")
	for s: Node in foes + own:
		_hurt(s, 0.45)
	_check((await _ringed()).is_empty(), "a ring before the red step")
	for s: Node in foes + own:
		_hurt(s, 1.0)
	var weak := [foes[1], foes[2], own[0], own[1]]
	for s: Node in weak:
		_hurt(s, 0.2)
	var ids: Array = weak.map(func(s: Node) -> int: return s.ship_id)
	ids.sort()
	_check((await _ringed()) == ids, "free flight: rings on %s, not %s" % [NearEnd.signs, ids])
	for s: Node in weak:
		_check(_on_globe(s), "no ring on the globe for %s" % s.mark_name())
	_check(not _on_globe(foes[0]), "a ring on the globe for a whole ship")
	var img := await _picture()
	_in_grey(img, "free flight")
	img.save_png(_out + "_free.png")
	# Locked on, a weak target, then a whole one with weak ships beside it.
	me.target_id = foes[1].ship_id
	await wait(2.0)
	_check(target() == foes[1], "not locked on")
	_check(foes[1].ship_id in (await _ringed()), "no ring before the target's name")
	_check(own[0].ship_id in NearEnd.signs.map(func(r): return r[0]), "locked on: no ring for a teammate nearly lost")
	var c: Dictionary = ctl()._globe._contacts[foes[1].ship_id]
	for own_ring: bool in [false, true]:
		var box: AABB = ctl()._globe._crack_mesh(own_ring).get_aabb()
		var wide: float = maxf(box.size.x, box.size.z) * 0.5
		_check(wide <= 1.41, "the globe's ring is %.2f times the ship's sign" % wide)
		var stroke: float = 0.24 if own_ring else 0.16
		var lock: TorusMesh = c.ring.mesh
		_check(stroke < (lock.outer_radius - lock.inner_radius) * 2.4, "the globe's ring is heavier than the lock's")
	_check(c.crack.visible and c.ring.visible and c.crack.global_basis.get_scale().x * 1.4 < c.ring.global_basis.get_scale().x * 0.86, "the globe's ring reaches the lock's")
	img = await _picture()
	_in_grey(img, "locked on")
	img.save_png(_out + "_locked.png")
	me.target_id = foes[0].ship_id
	await wait(2.0)
	await _still("mate")
	key(KEY_TAB, true)
	await wait(0.6)
	_beside = foes[1]
	await _tab_clear()
	await _still("tab")
	key(KEY_TAB, false)
	# Never on a cloaked ship, or one out of sight.
	for s: Node in own:
		_hurt(s, 1.0)
	_hurt(foes[2], 1.0)
	for state: int in [Cloak.FADING, Cloak.HIDDEN]:
		_cloaked = [foes[1], state]
		_check(not foes[1].ship_id in (await _ringed()) and not _on_globe(foes[1]), "a cloaked ship has a ring (state %d)" % state)
	_cloaked = []
	foes[1].cloak = 0
	foes[1].cloak_t = 0.0
	_check(foes[1].ship_id in (await _ringed()), "the ring does not come back after the cloak")
	_check(Globe.cracked(me, foes[1], null) and not Globe.cracked(me, foes[1], [Vector3.ZERO]) and not Globe.cracked(me, foes[1], []), "an echo has a ring on the globe")
	_hold[foes[1]] = b * Vector3(0, 0, -Clarity.SIGHT_RADIUS - 500.0)
	_check(not foes[1].ship_id in (await _ringed()) and not _on_globe(foes[1]), "a ship out of sight has a ring")
	# A base, a field post and a wreck have none, however little is left of them.
	var s: Node = foes[2]
	_hurt(s, 0.2)
	await get_tree().process_frame
	_check(NearEnd.weak(s), "the test ship is not near its end")
	for key: String in ["base", "places"]:
		s.design[key] = true
		await get_tree().process_frame   # NearEnd remembers one frame
		_check(not NearEnd.weak(s), "a %s has a ring" % ("base" if key == "base" else "field post"))
		s.design.erase(key)
	await get_tree().process_frame
	_check(NearEnd.weak(s), "the ring does not come back on the test ship")
	s.hp[NearEnd.last_of(s, "brain")] = 0.0
	s._check_destroyed(arena)
	await wait(1.0)
	_check(not s.alive and not NearEnd.weak(s) and not s.ship_id in (await _ringed()) and not _on_globe(s), "a wreck has a ring")
	print("WHOM GUARD OK" if _fails.is_empty() else "WHOM GUARD FAILS:\n  " + "\n  ".join(_fails))
	get_tree().quit(0 if _fails.is_empty() else 1)
