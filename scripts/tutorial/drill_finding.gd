extends "res://scripts/tutorial/drill_flying.gd"
## TRAINING: FINDING THINGS (G 2026-12-18 aspect list with vision): the
## globe, the system map, the galaxy map, and how nebulae, scanners and the
## Core's marker fit in. In your Gleaner out past the Exchange; a harmless
## practice drone waits behind you. About two minutes.

var _hud: Node = null


## The galaxy HUD (maps): found by its script, it has no fixed name.
func _maps() -> int:
	if _hud == null or not is_instance_valid(_hud):
		for n in get_tree().root.find_children("*", "Control", true, false):
			var sc = n.get_script()
			if sc and str(sc.resource_path).ends_with("galaxy_hud.gd"):
				_hud = n
				break
	return int(_hud.get("map_mode")) if _hud else -1


## Beside the open map, under the notes on its star: at the top the card lay
## over the map's name and those notes.
func _beside_map() -> Rect2:
	if _maps() <= 0:
		return Rect2()
	var vs: Vector2 = _hud.get_viewport_rect().size
	var x: float = vs.x - _hud.map_left_edge(vs) + 12.0
	return Rect2(x, vs.y * 0.36, vs.x - 12.0 - x, vs.y * 0.4)


func _globe_rect() -> Variant:
	return hud_rect("_globe")


## The globe whole, a ring on you (the white dart) in its middle.
func _globe_focus() -> Array:
	var g = _globe_rect()
	if g == null:
		return []
	return [[g, -1.0], [(g as Rect2).get_center(), 22.0]]


## The stranger: the practice drone, well behind you, out of sight.
func _spawn_far() -> void:
	var p := _clear_spot(900.0, PI * 0.8)
	var d := _spawn_pirate("drone", DRONE, p, _face_me(p), 1.0)
	if d:
		d.set_meta("tutorial_safe", true)


func _press_map_until(mode: int) -> void:
	await until(func():
		if _maps() != mode:
			tap(KEY_M)
		return _maps() == mode, 10.0)
	await wait(3.0)


var _note_t := -1.0   # when the note first stood

## A note stood long enough to be read.
func _noted() -> bool:
	if _maps() != 1 or str(_hud.get("note_said")) == "":
		_note_t = -1.0
	elif _note_t < 0.0:
		_note_t = tut._t_step
	return _note_t >= 0.0 and tut._t_step - _note_t > 1.5


## Autoplay: the ore mark nearest the middle of the map, so its note has room.
func _point_at_ore() -> void:
	key(KEY_TAB, true)
	await wait(0.6)
	var mid: Vector2 = _hud.map_middle()
	var ores: Array = _hud.note_marks.filter(func(m): return m[1].ends_with(" FIELD"))
	ores.sort_custom(func(a, b): return mid.distance_to(a[0]) < mid.distance_to(b[0]))
	if ores.is_empty():
		push_error("FINDING THINGS: no ore on the map to point at")
	else:
		get_viewport().warp_mouse(ores[0][0])
		await until(_noted, 8.0)
	await wait(2.5)
	key(KEY_TAB, false)


var _was_at := Vector3.ZERO

## For the picture: your ship a little aside, or YOU stands on the Exchange's name.
func _aside() -> void:
	_was_at = my_ship().global_position
	var shop: Array = _hud.note_marks.filter(func(m): return m[1].ends_with("EXCHANGE"))
	if shop.is_empty():
		push_error("FINDING THINGS: no Exchange on the map")
		return
	var g: Node = arena.galaxy
	var at: Vector3 = g.system(g.ship_system(my_ship())).station
	var per_px: float = Vector2(at.x, at.z).length() / maxf(1.0, _hud.map_middle().distance_to(shop[0][0]))
	my_ship().global_position += Vector3(-90.0, 0.0, 60.0) * per_px


func steps() -> Array:
	return [
		{"id": "intro", "card": true, "title": "FINDING THINGS",
			"text": "Space is big and dark. The globe shows what's near you, the maps show the rest, and labels name what you see. There are no quest arrows: you find things by looking."},
		{"id": "globe", "sheet": 1.5, "enter": _spawn_far,
			"text": "Top left, the globe: you're the white dart. Something is **behind** you. Turn until it's on the far side of the globe: ahead.",
			"sheet_focus": _globe_focus,
			"check": func(): return _nose_to(_mark("drone")) < 0.3,
			"hint": "Ahead is the far side of the globe, behind is the near side. Spiky orange = enemy, ball = friend.",
			"solve": func(): await until(func(): aim_step(_mark("drone")); return _nose_to(_mark("drone")) < 0.2, 30.0),
			"limit": 60.0},
		{"id": "sysmap", "over": _beside_map, "text": "Press {M}: the **system map**. The star, worlds, stations, hazards, and you.",
			"check": func(): return _maps() == 1 and tut._t_step > 2.5,
			"solve": func(): await _press_map_until(1)},
		{"id": "note", "over": _beside_map, "sheet_out": [{"box": [370, 250, 865, 605]}], "sheet": 0.5, "sheet_pre": func():
				_aside()
				await until(func(): return str(_hud.note_said) != "", 8.0),
			"sheet_post": func(): my_ship().global_position = _was_at,
			"text": "Hold {TAB} and point at one of the **small squares**: a note says what it is and what your team last saw there.",
			"check": _noted,
			"hint": "Keep {TAB} held: the pointer comes out. Lay it on a square. Any mark with a note will do.",
			"solve": _point_at_ore,
			"limit": 60.0},
		{"id": "galmap", "over": _beside_map, "sheet_out": [{"box": [358, 310, 916, 560]}], "sheet": 1.5, "text": "{M} again: the **galaxy map**. Every system, and the gates between them.",
			"check": func(): return _maps() == 2 and tut._t_step > 2.5,
			"solve": func(): await _press_map_until(2)},
		{"id": "close", "over": _beside_map, "text": "{M} once more closes the map.",
			"check": func(): return _maps() == 0,
			"solve": func(): await _press_map_until(0)},
		{"id": "more", "card": true, "title": "WHAT HIDES, AND WHAT'S SHOWN",
			"text": "Nebulae hide: nobody sees far in one, you neither, and ships fade out. A scanner part lets you see inside ships close by: their rooms, crew and damage. And if your Core is ever lost, a marker shows where it is, through gates too."},
	]
