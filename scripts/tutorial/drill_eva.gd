extends "res://scripts/tutorial/drill_crew.gd"
## TRAINING: BOARDING AND EVA (G 2026-12-18, aspect list with vision).
## Aboard a Ranger (drill_crew's start): stand up, out through the hatch,
## fly the suit to a small wreck, gather scrap, back in by the hatch. A last
## card: the same works on enemy ships. About two minutes (reading pace).

const WRECK_OFF := 30.0   # m from the hatch
const WRECK_R := 5.0

var _wreck_id := -1
var _wreck_pos := Vector3.ZERO


func _hatch_key() -> Variant:
	var s := my_ship()
	for k in s.doors:
		if Interior.is_hatch(k):
			return k
	return null


func _hatch_out() -> Variant:
	var k = _hatch_key()
	return Eva.hatch_outside(my_ship(), k) if k != null else null


func _hatch_part() -> int:
	return first_part(my_ship(), "hatch")


func _outside() -> bool:
	return bool(me().get("eva", false))


func _place_wreck() -> void:
	var s := my_ship()
	var out = _hatch_out()
	if out == null or Economy.current == null:
		return
	var away: Vector3 = (out as Vector3) - s.global_position
	away.y = 0.0
	_wreck_pos = (out as Vector3) + away.normalized() * WRECK_OFF
	_wreck_id = Economy.current.add_wreck(_wreck_pos, WRECK_R, {"ferrite": 40.0}, -1, null, true, [], Basis.IDENTITY, tut.home_sys)


## The wreck where the economy keeps it now (positions can be re-based).
func _wreck_at() -> Vector3:
	var w = Economy.current.wrecks.get(_wreck_id) if Economy.current else null
	return w.pos if w != null else _wreck_pos


func _suit_pos() -> Variant:
	var e = arena.evas.get(1)
	return e.pos if e != null else null


func _near_wreck() -> bool:
	var p = _suit_pos()
	return p != null and (p as Vector3).distance_to(_wreck_at()) - WRECK_R <= Eva.SCRAP_RANGE * 0.8


func _holding_scrap() -> bool:
	return str(me().get("item", {}).get("kind", "")) == "ferrite"


func _back_in() -> bool:
	return not _outside() and int(me().get("walk", 0)) == my_ship().ship_id


## Autoplay: look at p (the suit flies where you look).
func _look_suit(p: Vector3) -> void:
	var at = _suit_pos()
	if at == null:
		return
	var c := ctl()
	var fs: Node = Eva.frame_ship(arena, at, arena.my_outside_system())
	var frame: Basis = fs.global_basis.orthonormalized() if fs != null else Basis.IDENTITY
	var l: Vector3 = (frame.inverse() * (p - (at as Vector3))).normalized()
	c._walk_yaw = atan2(-l.x, -l.z)
	c._look_pitch = asin(clampf(l.y, -1.0, 1.0))


## Autoplay: look at p and hold W until done.
func _suit_to(p: Vector3, done: Callable, limit: float) -> void:
	key(KEY_W, true)
	await until(func():
		_look_suit(p)
		return done.call(), limit)
	key(KEY_W, false)


func _wreck_gap() -> float:
	var p = _suit_pos()
	return (p as Vector3).distance_to(_wreck_at()) - WRECK_R if p != null else INF


## Autoplay: hold USE by the wreck, nudging back in when the suit drifts.
func _solve_scrap() -> void:
	key(Keybinds.key("use"), true)
	await until(func():
		_look_suit(_wreck_at())
		key(KEY_W, _wreck_gap() > 2.5)
		return _holding_scrap(), 20.0)
	key(KEY_W, false)
	await wait(1.0)
	key(Keybinds.key("use"), false)


## Your Ranger waits for you: with nobody of yours aboard, the bot crew
## would take the helm and fly off (cruise), leaving the suit behind.
func before_simulate(s: Node) -> void:
	super.before_simulate(s)
	if s == my_ship() and not tut.free_play and not seated():
		s.inputs["helm"] = {}
		s.cruise_state = 0
		s.cruise = false


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "BOARDING AND EVA",
			"text": "Crew can go outside in a suit: to gather scrap from wrecks, cross to another ship, or board an enemy. Suits are slow, carry 90 s of air, and one shot kills."},
		{"id": "stand", "text": "{MAN} stands you up from the cockpit.",
			"enter": _place_wreck,
			"check": walking,
			"solve": func(): await tap(Keybinds.key("man")); await until(walking, 5.0)},
		{"id": "hatch", "sheet_out": [{"box": [390, 468, 880, 712], "ring": [610, 566, 62]}], "sheet": 0.1, "sheet_keep": ["keys"], "enter": beat_arm,
			"sheet_pre": func():
				await beat_pre()
				# Close over the hatch, the crewman low in the frame, right
				# above the prompt row (vision: hatch + prompt, near real size).
				var h: Vector3 = part_world(my_ship(), _hatch_part())
				var d: Vector3 = my_ship().global_position - h
				d.y = 0.0
				d = d.normalized() if d.length() > 0.1 else Vector3.BACK
				await sheet_cam(h - d * 1.9, h + d * 10.0, 6.0),
			"sheet_post": func(): sheet_cam_off(); beat_post(),
			"text": "Walk to the **hatch** and press {USE}: you step outside.",
			"check": _outside,
			"marker": func(): return part_world(my_ship(), _hatch_part()), "label": "HATCH",
			"hint": "Hatches are the ship's airlocks: going out through one lets no air out.",
			"solve": func():
				await walk_to(my_ship(), _hatch_part(), 25.0)
				await beat()
				await tap(Keybinds.key("use"))
				await until(_outside, 5.0),
			"limit": 50.0},
		{"id": "fly", "sheet_out": [{"box": [427, 188, 854, 428]}], "sheet": 2.0, "text": "The suit flies where you look: {W}{A}{S}{D}, {UP} and {DOWN}. Fly to the **wreck**.",
			"sheet_focus": func(): return [[_wreck_at(), 40.0]],
			"check": _near_wreck,
			"marker": func(): return _wreck_at(), "label": "WRECK",
			"hint": "Watch the AIR bar: 90 s, then you choke. Never go out near a fight.",
			"solve": func(): await _suit_to(_wreck_at(), _near_wreck, 60.0), "limit": 80.0},
		{"id": "scrap", "sheet": 0.2, "text": "Hold {USE} by the wreck: scrap goes into your hands.",
			"check": _holding_scrap,
			"marker": func(): return _wreck_at(), "label": "WRECK",
			"hint": "Wrecks hold materials: carry them home to rebuild and build.",
			# QA r15: the picture shows the act (suit at the wreck, hands
			# on it), not the HUD line.
			"sheet_pre": _scrap_pose, "sheet_moment": _scrap_moment, "sheet_post": sheet_cam_off,
			"sheet_out": _scrap_box,
			"solve": _solve_scrap, "limit": 40.0},
		{"id": "back", "sheet": 2.0, "text": "Fly back to the hatch and press {USE} to get in.",
			"sheet_focus": func(): return [[_hatch_out(), -50.0]],
			"check": _back_in,
			"marker": func(): return _hatch_out(), "label": "HATCH",
			"solve": func():
				await _suit_to(_hatch_out(), func(): return _suit_pos() == null or (_suit_pos() as Vector3).distance_to(_hatch_out()) < Eva.ENTER_DIST * 0.6, 60.0)
				await tap(Keybinds.key("use"))
				await until(_back_in, 5.0),
			"limit": 80.0},
		{"id": "board", "card": true, "title": "BOARDING",
			"text": "Enemy ships work the same way: a hole lets you straight in, a hatch takes 10 s to force and everyone sees you coming. Inside, hold {FIX} to sabotage and click to shoot their crew. There is no way back."},
	]


## The SCRAP still: once the suit is at the wreck with {USE} held, a close
## view from beside it.
func _scrap_pose() -> void:
	await until(func(): return _near_wreck() and Input.is_physical_key_pressed(Keybinds.key("use")), 25.0)
	var p = _suit_pos()
	if p == null:
		return
	# Vision: the wreck lit and readable as ship parts, so the star sits
	# behind the camera.
	var at: Vector3 = ((p as Vector3) + _wreck_at()) * 0.5
	var g = arena.get("galaxy")
	var st: Array = g.phenomena.stars(g.system(tut.home_sys)) if g else []
	if not st.is_empty():
		var sun: Vector3 = g.to_world(tut.home_sys, st[0][0])
		sheet_cam(at, at + (sun - at).normalized() * 10.0, 9.0)
	await wait(0.3)


## The SCRAP still waits for the load to show on the suit (vision: the act,
## with something in hand, not an empty suit beside a block).
func _scrap_moment() -> void:
	await until(_holding_scrap, 20.0)
	await wait(0.2)


## Halfway between the suit and the wreck: the SCRAP picture's centre.
func _scrap_mid() -> Variant:
	var p = _suit_pos()
	return (p as Vector3) * 0.5 + _wreck_at() * 0.5 if p != null else null


## SCRAP picture: the suit at the lit wreck, with the game's own "hold E:
## gather scrap (carrying ...)" line from the same still set above it.
func _scrap_box() -> Array:
	# QA r18: suit and wreck both whole (the suit sat at the top edge).
	var b := screen_box(_scrap_mid(), 460.0, 360.0, 0.0)
	b["slide"] = true
	for n in tut.get_tree().root.find_children("*", "Label", true, false):
		var l := n as Label
		if l.is_visible_in_tree() and l.text.contains("gather scrap"):
			# QA r18: only the "hold E: gather scrap" line: the suit plate's
			# first line wraps in a narrow strip ("any shot close by / kills").
			var r: Rect2 = l.get_global_rect()
			var lines := maxi(1, l.get_line_count())
			var lh := r.size.y / float(lines)
			var at := lines - 1
			var txt := l.text.split("\n")
			for k in txt.size():
				if txt[k].contains("gather scrap"):
					at = k
			# A wrapped first line pushes the scrap line down: count from the end.
			at = lines - (txt.size() - at)
			var y0 := r.position.y + lh * at
			b["above"] = [int(r.position.x - 6.0), int(y0 - 4.0), int(r.end.x + 6.0), int(y0 + lh + 4.0)]
			break
	return [b]
