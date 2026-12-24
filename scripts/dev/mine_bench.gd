extends "res://scripts/dev/ram_bench.gd"
## Who gets past a mine that lies on the way: a ship flies straight at one at
## PACE, and REACT seconds after MINE AHEAD shows its pilot brakes, flies round
## it, or does nothing.
## Run: -- --offline --spectate --pirates=0 --mine-bench=Ranger,Vanguard

const PACE := 20.0     # m/s
const FROM := 260.0    # m
const REACT := 1.0
const TRIES := 6


func _ready() -> void:
	Net.settings.bots = Net.BOTS_DUMMIES
	var ships: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mine-bench="):
			ships = a.trim_prefix("--mine-bench=").split(",")
	for i in 3:
		await get_tree().physics_frame
	for s in ships:
		var said := []
		for what in ["nothing", "brake", "round"]:
			var hit := 0
			var dead := 0
			var lost := 0.0
			for k in TRIES:
				var r: Array = await _fly(s, what, k)
				hit += int(r[0])
				dead += int(r[1])
				lost += float(r[2]) / TRIES
			said.append("%s: %d of %d set it off, %d dead, %d %% of the hull" % [what, hit, TRIES, dead, roundi(lost * 100.0)])
		print("MINE BENCH %s at %d m/s | %s" % [s, int(PACE), " | ".join(said)])
	get_tree().quit()


func _fly(design: String, what: String, k: int) -> Array:
	await _clear()
	arena.mines.clear()
	var s: Node = _spawn(1, design, Vector3(0, 400, 0), 0.0)
	_occupy(s)
	for i in 3:
		await get_tree().physics_frame
	s.velocity = Vector3(0, 0, -PACE)
	# Not dead ahead: up to 10 m off the line, to six sides.
	var off := Vector3(cos(TAU * k / TRIES), sin(TAU * k / TRIES), 0) * 10.0 * float(k % 3) / 2.0
	arena.mine_add(700 + k, s.global_position + Vector3(0, 0, -FROM - s.radius) + off, Vector3.ZERO, int(s.system), 0, -1, 10.0)
	var full := _hull(s)
	var since := -1.0
	for f in 60 * 30:
		var warned := not Mines.ahead(arena, s).is_empty()
		since = since + 1.0 / 60.0 if since >= 0.0 else (0.0 if warned else -1.0)
		var move := Vector3(0, 0, -0.5)
		var head := Vector3(0, 0, -1)
		var boost := false
		if since >= REACT and what == "brake":
			move = Vector3(0, 0, 1)
		elif since >= REACT and what == "round" and warned:
			head = Vector3(-signf(off.x) if absf(off.x) > 0.5 else 1.0, 0, 0)
			move = Vector3(0, 0, -1)
			boost = true
		s.inputs = {"helm": {"pilot": 1, "move": move, "heading": head, "boost": boost}}
		await get_tree().physics_frame
		if not is_instance_valid(s) or not s.alive:
			return [true, true, 1.0]
		if arena.mines.is_empty():
			for i in 30:
				await get_tree().physics_frame
			return [true, not s.alive, 1.0 - _hull(s) / full]
		if arena.mines.values()[0].p0.z > s.global_position.z + s.radius + 30.0 or (since > 6.0 and s.velocity.length() < 1.0):
			break
	return [false, false, 0.0]
