extends "res://scripts/tutorial/lesson.gd"
## Act 4, A GUN. The see-through (planned) laser on your hull: walk to it and
## hold FIX; it is built from the materials in your hold. Then back to the
## cockpit: the pilot fires it, straight ahead.

func laser() -> int:
	return tut.lessons[2].laser()


func _built() -> bool:
	var s := my_ship()
	var i := laser()
	return s != null and i >= 0 and not s.ghost[i] and s.hp[i] >= s.max_hp[i] * 0.99


func skip_to_here() -> void:
	var s := my_ship()
	var i := laser()
	if s and i >= 0:
		arena.economy.ship_pay(s.ship_id, EconDefs.part_cost(s.types[i]))
		s.set_module_hp.rpc(i, s.max_hp[i])


func steps() -> Array:
	return [
		{"id": "up", "text": "Stand up ({MAN}) and walk to the **planned laser**: the see-through part at the front.",
			"check": func(): return near_part(my_ship(), laser(), 1.3),
			"marker": func(): return part_world(my_ship(), laser()), "label": "PLANNED LASER",
			"hint": "Planned parts are drawn see-through. You build them by hand, from what's in the hold.",
			"solve": _solve_up},
		{"id": "build", "text": "Hold {FIX} to build it. It takes %s from your hold." % _cost_text(),
			"check": _built,
			"progress": func(): var s := my_ship(); return s.hp[laser()] / s.max_hp[laser()] if s and laser() >= 0 else 0.0,
			"marker": func(): return part_world(my_ship(), laser()), "label": "LASER",
			"hint": "Keep {FIX} held. Building and repairing are the same job.",
			"solve": func(): await hold(Keybinds.key("fix"), 14.0), "limit": 30.0},
		{"id": "sit", "text": "Back to the cockpit: {MAN}. The pilot fires this laser, straight ahead.",
			"check": func(): return seated("helm"),
			"marker": func(): return part_world(my_ship(), first_part(my_ship(), "helm")), "label": "COCKPIT",
			"solve": func(): await walk_to(my_ship(), first_part(my_ship(), "helm")); await tap(Keybinds.key("man"))},
	]


func _cost_text() -> String:
	var s := my_ship()
	if s == null or laser() < 0:
		return "materials"
	var c := EconDefs.part_cost(s.types[laser()])
	var parts := []
	for m in c:
		parts.append("%d %s" % [int(c[m]), Items.label(m)])
	return " and ".join(parts)


func _solve_up() -> void:
	if seated():
		await tap(Keybinds.key("man"))
	await wait(0.6)
	await walk_to(my_ship(), laser())
