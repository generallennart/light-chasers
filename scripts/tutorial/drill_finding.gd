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
		{"id": "sysmap", "sheet_out": [{"box": [400, 200, 832, 600]}], "sheet": 1.5, "text": "Press {M}: the **system map**. The star, worlds, stations, hazards, and you.",
			"check": func(): return _maps() == 1 and tut._t_step > 2.5,
			"solve": func(): await _press_map_until(1)},
		{"id": "galmap", "sheet_out": [{"box": [300, 310, 910, 520]}], "sheet": 1.5, "text": "{M} again: the **galaxy map**. Every system, and the gates between them.",
			"check": func(): return _maps() == 2 and tut._t_step > 2.5,
			"solve": func(): await _press_map_until(2)},
		{"id": "close", "text": "{M} once more closes the map.",
			"check": func(): return _maps() == 0,
			"solve": func(): await _press_map_until(0)},
		{"id": "more", "card": true, "title": "WHAT HIDES, AND WHAT'S SHOWN",
			"text": "Nebulae hide: inside one you see only a little way, and ships fade out. A scanner part lets you see inside ships close by: their rooms, crew and damage. And if your Core is ever lost, a marker shows where it is: the only arrow in the game."},
	]
