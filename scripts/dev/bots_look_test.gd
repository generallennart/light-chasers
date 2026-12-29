extends Node
## --bots-look-test: a team too poor for a raid sends its look at the enemy's Outpost,
## and the look goes on until somebody has looked, however far it is (29 Dec 2026).
## --old-look shows that it catches (every look was called home after 4 minutes).
## godot --headless --fixed-fps 20 --path . -- --offline --spectate --pirates=0 --bots-look-test --seed=3
var arena: Node


func _ready() -> void:
	Engine.physics_ticks_per_second = 20
	Engine.max_physics_steps_per_frame = 1
	await get_tree().create_timer(2.0).timeout
	var r: Node = arena.match_rules
	var g: Node = arena.galaxy
	for id in arena.ships.keys():
		var o = arena.ships[id]
		if not r.is_base(o):
			arena.ships.erase(id)
			o.queue_free()
	if arena.economy:
		arena.economy.prints.clear()
	var home: Node = r.home_base(0)
	var hs: int = g.ship_system(home)
	for sy in g.data.systems:
		g.known[0][sy.id] = maxi(int(g.known[0][sy.id]), 1)
	for k in 2:
		arena.spawn_ship_at(0, "Ranger", r.with_jump_drive(DesignLib.get_design("Ranger")), home.global_position + Vector3(300, 0, 300 + 200 * k), 0.0, hs)
	r._saving[0] = {"lost": 9, "short": 0.0, "on": true}
	arena._time = 7.0 * r.PATROL_LEG + 1.0   # the look's turn begins
	await get_tree().physics_frame
	await get_tree().physics_frame
	var t0: float = r.clock
	var goals := {}
	while r.clock - t0 < 900.0 and r._beaten(0).is_empty():
		await get_tree().physics_frame
		if arena.economy:
			arena.economy.prints.clear()   # the enemy stays without a warship
		r._saving[0] = {"lost": 9, "short": 0.0, "on": true}
		for s in arena.ships.values():
			if s.team == 0 and not r.is_base(s):
				goals[r.st_prev(s)] = float(goals.get(r.st_prev(s), 0.0)) + 0.05
	var took: float = r.clock - t0
	print("bots look: %s after %.0f s, goals %s" % ["the enemy is known to be beaten" if not r._beaten(0).is_empty() else "nobody has looked", took, goals])
	print("BOTS LOOK TEST PASSED" if not r._beaten(0).is_empty() else "BOTS LOOK TEST FAILED")
	get_tree().quit(0 if not r._beaten(0).is_empty() else 1)
