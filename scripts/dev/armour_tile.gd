extends RefCounted
## Stills of the ARMOUR tile: whole, front half, front gone, the target on
## another side. --playtest=armour_tile, --bar-hover=sys:N shows the plate.

const ArmourSides := preload("res://scripts/clarity/armour_sides.gd")

var pt: Node


func run() -> void:
	var s = pt.ship()
	await pt.click(MOUSE_BUTTON_RIGHT)
	await pt.wait(2.0)
	var bar: Control = pt.ctl().get("ship_bar")
	var note := {"ship": s.display_name(), "lines": ArmourSides.lines(s).map(func(w): return "%d of %d" % [w[0].size(), w[1]]), "bar_h": roundi(bar._base.y), "room": roundi(bar.bar_room(pt.get_viewport().get_visible_rect().size, bar._scale))}
	note["full"] = _crowd(bar)
	if "--no-stills" in OS.get_cmdline_user_args():
		return pt.report("armour_tile", note)
	await pt.shot("whole")
	for step in [["half", 0.3], ["gone", 0.0]]:
		for walls in ArmourSides.lines(s)[ArmourSides.FRONT][0]:
			for i in walls:
				s.hp[i] = s.max_hp[i] * step[1]
		await pt.wait(0.5)
		note[step[0]] = str(ArmourSides.left(s)[0])
		await pt.shot(step[0])
	var c: Node = pt.ctl()
	await pt.mouse(-Vector2(PI / 2.0, 0.0) / c.FACE_SENS, 0.4)
	await pt.wait(9.0)
	note["seen"] = ArmourSides.WORDS[ArmourSides.side_to(s, pt.target().global_position)]
	await pt.shot("side")
	pt.report("armour_tile", note)


## The fullest bar there can be: six people aboard, a fire in the corridors
## and one in every small room. [height, room, people without a chip], with the
## tile and without it.
func _crowd(bar: Control) -> Dictionary:
	var out := {}
	var vs: Vector2 = pt.get_viewport().get_visible_rect().size
	var sys: Array = bar._sys
	var crew: Array = bar._crew
	bar._crew = []
	for k in 6:
		var e: Dictionary = crew[0].duplicate()
		e.you = k == 0
		bar._crew.append(e)
	for with: bool in [true, false]:
		bar._sys = sys.filter(func(g): return with or g.key != "armour").map(func(g):
			var d: Dictionary = g.duplicate()
			if not bar._is_core(d):
				d.word = "FIRE"
			return d)
		var hull: Dictionary = sys[0].duplicate()
		hull.merge({"key": "hull", "name": "CORRIDORS", "word": "FIRE"}, true)
		hull.erase("seat")
		bar._sys.append(hull)
		bar._layout_in(vs)
		out["with" if with else "without"] = [roundi(bar._base.y), roundi(bar.bar_room(vs, bar._scale)), bar._more]
	bar._sys = sys
	bar._crew = crew
	bar._layout()
	return out
