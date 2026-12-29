extends Node
## --bots-look-test: a team too poor for a raid sends its look at the enemy's Outpost,
## and the look goes on until somebody has looked, however far it is (29 Dec 2026).
## On the way it hunts nobody who stands under that Outpost's guns (--old-hunt).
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
	# In sight of a miner at an enemy's dock: it goes on with its order.
	var them: Node = r.home_base(1)
	var ts: int = g.ship_system(them)
	var off := Vector3(0, 0, them.radius + 250.0)
	var miner = arena.ships[arena.spawn_ship_at(1, "Gleaner", DesignLib.get_design("Gleaner"), them.global_position + off, 0.0, ts)]
	var lone = arena.ships[arena.spawn_ship_at(0, "Ranger", DesignLib.get_design("Ranger"), them.global_position + off * 4.0, 0.0, ts)]
	g.contacts[0] = [miner.ship_id]
	var near: String = r._bot_decide(lone).goal
	miner.global_position += Vector3(0, 0, 2500)
	lone.global_position += Vector3(0, 0, 2500)
	var far: String = r._bot_decide(lone).goal
	for o in [miner, lone]:
		arena.ships.erase(o.ship_id)
		o.queue_free()
	g.contacts[0] = []
	if near == "hunt" or far != "hunt":
		print("BOTS LOOK TEST FAILED: a miner at the enemy's dock: %s, the same one out in the open: %s" % [near, far])
		get_tree().quit(1)
		return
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
	var ok: bool = not r._beaten(0).is_empty()
	print("BOTS LOOK TEST PASSED" if ok else "BOTS LOOK TEST FAILED")
	get_tree().quit(0 if ok else 1)
