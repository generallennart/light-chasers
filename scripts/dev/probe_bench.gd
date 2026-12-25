extends "res://scripts/dev/ram_bench.gd"
## Who gets out of the way of a hacking probe: thrown with the right lead from
## six distances at a ship that flies at a fighting pace, whose pilot breaks
## away with boost --probe-react seconds after the throw, or flies on.
## Run: -- --offline --spectate --pirates=0 --probe-bench=Ranger,Dart [--probe-react=0.8]

const FAR := [170.0, 210.0, 250.0, 300.0, 360.0, 430.0]


func _ready() -> void:
	Net.settings.bots = Net.BOTS_DUMMIES
	var ships: PackedStringArray = []
	var react := 0.8
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--probe-bench="):
			ships = a.trim_prefix("--probe-bench=").split(",")
		elif a.begins_with("--probe-react="):
			react = float(a.trim_prefix("--probe-react="))
	for i in 3:
		await get_tree().physics_frame
	for s in ships:
		var said := []
		for wait in [react, INF]:
			var out := 0
			var at := []
			for k in FAR.size():
				for way in 2:
					var hit: bool = await _throw(s, FAR[k], wait, k * 2 + way)
					out += int(not hit)
					if not hit:
						at.append(int(FAR[k]))
			said.append("%s: escapes %d of %d %s" % ["breaks away" if wait < INF else "flies on", out, FAR.size() * 2, at])
		print("PROBE BENCH %s, speed %d, turns %.3f | %s" % [s, int(Defs.WEAPONS.probe.speed), Defs.PROBE_TURNS, " | ".join(said)])
	get_tree().quit()


func _throw(design: String, far: float, react: float, k: int) -> bool:
	await _clear()
	arena._projectiles.clear()
	var b: Node = _spawn(1, design, Vector3(0, 400, 0), 0.0)
	var yaw := TAU * k / 12.0 + 0.3
	var from := Vector3(sin(yaw), 0, cos(yaw))
	var a: Node = _spawn(0, "Hacker", b.global_position + from * far, yaw)
	_occupy(a)
	_occupy(b)
	for i in 3:
		await get_tree().physics_frame
	# At the pace a pilot fights with, across the line of the throw or along it.
	b.velocity = -b.global_basis.z * 10.0
	for i in b.shield_arc_hp.size():
		b.damage_shield(99999.0, i)
	for n in b.types.size():   # no point defence: only flying gets it out of the way
		if Defs.family(b.types[n]) == "pd":
			b.cooldown[n] = 99.0
	var i: int = a.types.find("probe")
	a.target_id = b.ship_id
	a.target_module = -1
	var pos: Vector3 = a.global_transform * a.cell_pos(i)
	var speed: float = Clarity.speed(Defs.WEAPONS.probe)
	var aim: Vector3 = b.global_position
	for n in 6:
		aim = b.global_position + b.velocity * (aim - pos).length() / speed
	arena.fire(a, "probe", pos, (aim - pos).normalized() * speed, "helm")
	var shot: int = arena._next_proj_id - 1
	var t := 0.0
	var near := INF
	while arena._projectiles.has(shot) and t < 12.0:
		t += 1.0 / 60.0
		var give := {"pilot": 1, "move": Vector3(0, 0, -0.4), "heading": -b.global_basis.z, "boost": false}
		if t > react:   # sideways and up with boost, the nose stays on the thrower's side
			give = {"pilot": 1, "move": Vector3(1.0 if k % 2 == 0 else -1.0, 0.7, 0.0), "heading": -b.global_basis.z, "boost": true}
		b.inputs = {"helm": give}
		await get_tree().physics_frame
		if arena._projectiles.has(shot):
			near = minf(near, Mines.gap(b, arena._projectiles[shot].pos))
	if "--probe-trace" in OS.get_cmdline_user_args():
		print("PROBE %s from %d, way %d: %.1f s, ship moved %.0f m, now %.0f m/s, turned %d deg, passed at %.1f m" % [design, far, k, t, b.global_position.distance_to(Vector3(0, 400, 0)), b.velocity.length(), rad_to_deg(b.global_basis.z.angle_to(Vector3(0, 0, 1))), near])
	return near < 2.0
