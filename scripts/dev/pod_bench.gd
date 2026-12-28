extends Node
## Can a boarding pod get aboard this ship? Its crew at work, shields full, nothing
## else around: straight pods from 26 sides, flown in thought by PodFlight.
##   --pod-bench with --bots=0 --scenario=1 --enemy-ship=NAME (headless, 10 s)

const FAR := 260.0

var arena: Node


func _ready() -> void:
	while arena.ships.size() < 2:
		await get_tree().process_frame
	await get_tree().create_timer(1.5).timeout
	var foe: Node = null
	for s in arena.ships.values():
		if s.team == 1:
			foe = s
	for r in arena.ships.keys():
		if arena.ships[r] != foe:
			arena.ships[r].global_position = Vector3(0, 9000, 0)
	foe.global_position = Vector3(0, 5000, 0)   # no rocks here
	foe.velocity = Vector3.ZERO
	foe.helm_empty_for = 0.0
	await get_tree().create_timer(0.5).timeout
	for a in foe.shield_arc_hp.size():
		foe.shield_arc_hp[a] = foe.arc_max(a)
	var pd := range(foe.types.size()).filter(func(i): return Defs.family(foe.types[i]) == "pd" and foe.is_online(i)).size()
	var as_is := _count(foe)
	for i in foe.types.size():
		if Defs.family(foe.types[i]) == "pd":
			foe.hp[i] = 0.0
	print("POD BENCH %-13s pd %d, aboard from %2d of 26 sides; its point defence shot off: %2d (open: %s)" % [foe.design.name, pd, as_is[0], _count(foe)[0], ", ".join(_count(foe)[1])])
	get_tree().quit()


func _count(foe: Node) -> Array:
	var n := 0
	var open := {}
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for z in [-1, 0, 1]:
				if x == 0 and y == 0 and z == 0:
					continue
				var from: Vector3 = foe.global_basis.orthonormalized() * Vector3(x, y, z).normalized()
				var c := PodFlight.course(arena, {"pos": foe.global_position + from * FAR, "vel": -from * Defs.POD_SPEED, "want": -from, "team": 0, "home": -1, "sys": -1}, Defs.POD_FUEL_TIME)
				if str(c.end) == "hull":
					n += 1
					if absi(x) + absi(y) + absi(z) == 1:
						open["right" if x > 0 else "left" if x < 0 else "above" if y > 0 else "below" if y < 0 else "behind" if z > 0 else "front"] = true
	return [n, open.keys()]
