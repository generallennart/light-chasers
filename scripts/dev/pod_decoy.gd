extends Node
## Can a crew draw a ship's point defence off its boarding pod? Flown in the real
## game, crew at work, shields full; the pod leaves 230 m from the hull's middle.
##   --pod-decoy with --bots=0 --scenario=1 --my-ship=Vanguard --enemy-ship=NAME (headless)
## Each row: what is fired, how many seconds before the pod leaves, from three sides.

const FAR := 230.0
const PLANS := [["nothing", [], [0.0]],
	["one missile rack", ["rocket_m"], [0.5, 0.0, -0.5, -0.8, -1.0, -1.2]],
	["two missile racks", ["rocket_m", "rocket_m"], [0.5, 0.0, -0.5, -0.8, -1.0, -1.2]],
	["two racks and an EMP", ["emp", "rocket_m", "rocket_m"], [0.5, 0.0, -0.5]],
	["EMP alone", ["emp"], [4.0]],
	["nothing", [], [0.0]]]

var arena: Node


func _ready() -> void:
	while arena.ships.size() < 2 or not arena.crew.has(1):
		await get_tree().process_frame
	await get_tree().create_timer(1.5).timeout
	var home: Node = null
	var foe: Node = null
	for s in arena.ships.values():
		if s.team == 1:
			foe = s
		else:
			home = s
	foe.design["own_cp"] = 99   # nobody aboard has to keep it running
	await get_tree().create_timer(0.5).timeout
	for plan in PLANS:
		for early in plan[2]:
			var ends := []
			for side in [Vector3.RIGHT, Vector3.BACK, Vector3.UP]:
				ends.append(await _fly(home, foe, plan[1], early, side))
			var n: int = ends.filter(func(e): return e == "aboard").size()
			print("POD DECOY %-11s %-26s %+.1f s: aboard %d of 3 (%s)" % [foe.design.name, plan[0], early, n, ", ".join(ends)])
	get_tree().quit()


func _fly(home: Node, foe: Node, shots: Array, early: float, side: Vector3) -> String:
	foe.global_position = Vector3(0, 5000, 0)   # no rocks here
	var from: Vector3 = foe.global_basis.orthonormalized() * side
	for s in [home, foe]:
		s.velocity = Vector3.ZERO
		for i in s.types.size():
			s.set_module_hp(i, s.max_hp[i])
		s.breaches = {}
		s.fires = {}
	for i in foe.types.size():
		foe.ion_t[i] = 0.0
		foe.ion_free[i] = 0.0
	arena._projectiles.clear()
	home.global_position = foe.global_position + from * FAR
	home.look_at(foe.global_position, Vector3.UP if absf(side.y) < 0.5 else Vector3.RIGHT)
	home.target_id = foe.ship_id
	home.target_module = -1
	var near := INF
	for i in foe.types.size():   # the gunner aims at the point defence nearest to the way in
		if Defs.family(foe.types[i]) == "pd":
			var d: float = (foe.global_transform * foe.cell_pos(i)).distance_to(home.global_position)
			if d < near:
				near = d
				home.target_module = i
	for a in foe.shield_arc_hp.size():
		foe.shield_arc_hp[a] = 0.0 if "bare" in shots else foe.arc_max(a)
	await get_tree().physics_frame
	var pds := range(foe.types.size()).filter(func(i): return Defs.family(foe.types[i]) == "pd")
	if "--pod-one" in OS.get_cmdline_user_args() and pds.size() > 1:   # the one nearest to the way in is left
		for i in pds:
			if i != home.target_module:
				foe.set_module_hp(i, 0.0)
		pds = [home.target_module]
	if not pds.all(foe.is_online):
		return "point defence off by itself"
	var t := -maxf(early, 0.0)
	var pod := false
	var bursts := {}
	var c: Dictionary = arena.crew[1]
	while t < 9.0:
		if not pod and t >= 0.0:
			pod = true
			c.walk = home.ship_id
			c.dead = 0.0
			arena._launch(1, c, home, 0, -from)
			arena._pods[1].pos = home.global_position
		for n in shots.size():
			if shots[n] == "bare":
				continue
			var w: Dictionary = Defs.WEAPONS[shots[n]]
			var k: int = bursts.get(n, 0)
			if k < int(w.burst) and t >= -early + k * float(w.burst_gap):
				bursts[n] = k + 1
				arena.fire(home, shots[n], home.global_position - from * 12.0 + home.global_basis.x * (n * 6.0 - 6.0), -from * Clarity.speed(w), "gun1")
		if pod and not arena._pods.has(1):
			break
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	var ok: bool = int(c.walk) == foe.ship_id
	arena._pods.erase(1)
	var why := "aboard" if ok else "shot down %.1f s" % t
	c.dead = 0.0
	c.walk = home.ship_id
	await get_tree().create_timer(0.3).timeout
	return why
