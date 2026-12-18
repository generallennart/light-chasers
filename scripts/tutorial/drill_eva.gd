extends "res://scripts/tutorial/drill_crew.gd"
## TRAINING: BOARDING AND EVA (G 2026-12-18, aspect list with vision).
## Aboard a Ranger (drill_crew's start): stand up, out through the hatch,
## fly the suit to a small wreck, gather scrap, back in by the hatch. A last
## card: the same works on enemy ships. About three minutes.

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


func _suit_pos() -> Variant:
	var e = arena.evas.get(1)
	return e.pos if e != null else null


func _near_wreck() -> bool:
	var p = _suit_pos()
	return p != null and (p as Vector3).distance_to(_wreck_pos) - WRECK_R <= Eva.SCRAP_RANGE * 0.8


func _holding_scrap() -> bool:
	return str(me().get("item", {}).get("kind", "")) == "ferrite"


func _back_in() -> bool:
	return not _outside() and int(me().get("walk", 0)) == my_ship().ship_id


## Autoplay: look at p (the suit flies where you look) and hold W.
func _suit_to(p: Vector3, done: Callable, limit: float) -> void:
	key(KEY_W, true)
	await until(func():
		var at = _suit_pos()
		if at != null:
			var c := ctl()
			var fs: Node = Eva.frame_ship(arena, at, arena.my_outside_system())
			var frame: Basis = fs.global_basis.orthonormalized() if fs != null else Basis.IDENTITY
			var l: Vector3 = (frame.inverse() * (p - (at as Vector3))).normalized()
			c._walk_yaw = atan2(-l.x, -l.z)
			c._look_pitch = asin(clampf(l.y, -1.0, 1.0))
		return done.call(), limit)
	key(KEY_W, false)


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "BOARDING AND EVA",
			"text": "Crew can go outside in a suit: to gather scrap from wrecks, cross to another ship, or board an enemy. Suits are slow, carry 90 s of air, and one shot kills."},
		{"id": "stand", "text": "{MAN} stands you up from the cockpit.",
			"enter": _place_wreck,
			"check": walking,
			"solve": func(): await tap(Keybinds.key("man")); await until(walking, 5.0)},
		{"id": "hatch", "sheet": 0.6, "text": "Walk to the **hatch** and press {USE}: you step outside.",
			"sheet_focus": func(): return [[part_world(my_ship(), _hatch_part()), 30.0]],
			"check": _outside,
			"marker": func(): return part_world(my_ship(), _hatch_part()), "label": "HATCH",
			"hint": "Hatches are the ship's airlocks: going out through one lets no air out.",
			"solve": func():
				await walk_to(my_ship(), _hatch_part(), 25.0)
				await tap(Keybinds.key("use"))
				await until(_outside, 5.0),
			"limit": 50.0},
		{"id": "fly", "sheet": 2.0, "text": "The suit flies where you look: {W}{A}{S}{D}, {UP} and {DOWN}. Fly to the **wreck**.",
			"sheet_focus": func(): return [[_wreck_pos, 40.0]],
			"check": _near_wreck,
			"marker": func(): return _wreck_pos, "label": "WRECK",
			"hint": "Watch the AIR bar: 90 s, then you choke. Never go out near a fight.",
			"solve": func(): await _suit_to(_wreck_pos, _near_wreck, 60.0), "limit": 80.0},
		{"id": "scrap", "sheet": 1.0, "text": "Hold {USE} by the wreck: scrap goes into your hands.",
			"check": _holding_scrap,
			"marker": func(): return _wreck_pos, "label": "WRECK",
			"hint": "Wrecks hold materials: carry them home to rebuild and build.",
			"solve": func(): key(Keybinds.key("use"), true); await until(_holding_scrap, 8.0); await wait(1.0); key(Keybinds.key("use"), false)},
		{"id": "back", "sheet": 2.0, "text": "Fly back to the hatch and press {USE} to get in.",
			"sheet_focus": func(): return [[_hatch_out(), 30.0]],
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
