extends Node
## How many of ten rams a person dodges (vision 24 Dec): a bot flies the ram
## ship at a target from ten sides. The target flies on, and REACT seconds
## after INCOMING RAM shows it breaks sideways with full boost, or it does not.
## Run: -- --offline --spectate --ram-bench=Ranger,Vanguard [--ram-react=1.0,99]
## --ram-answer=nose,turn,break: the target faces the rammer, as the lock makes
## a pilot do, and after the first reaction time stays so, turns its side to
## it, or breaks sideways. bot: it flies as a bot does from the start (with
## --bot-looks=1 one that looks). Counts who lives, 4 s after the blow, whose
## spike broke, and what the ram touched first.
## Prints per ship and reaction: dodged n of 10, blow, what was left.

const RAMMER := "Bomber"
static var RUNS := 10   # --ram-runs=N
const BOT := preload("res://scripts/combat/bot.gd")

var arena: Node


func _ready() -> void:
	if not Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--ram-bench=")):
		return   # the systems test only borrows run()
	Net.settings.bots = Net.BOTS_DUMMIES
	var ships: PackedStringArray = []
	var reacts := [1.0, 99.0]
	var answers: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ram-bench="):
			ships = a.trim_prefix("--ram-bench=").split(",")
		elif a.begins_with("--ram-react="):
			reacts = Array(a.trim_prefix("--ram-react=").split_floats(","))
		elif a.begins_with("--ram-runs="):
			RUNS = int(a.trim_prefix("--ram-runs="))
		elif a.begins_with("--ram-answer="):
			answers = a.trim_prefix("--ram-answer=").split(",")
	for i in 3:
		await get_tree().physics_frame
	for s in ships:
		for w in answers:
			await _answer(s, reacts[0], w)
		if not answers.is_empty():
			continue
		for r in reacts:
			await _series(s, r)
	get_tree().quit()


func _series(target: String, react: float) -> void:
	var missed := 0
	var dead := 0
	var never := 0
	var speeds := []
	var gaps := []
	var warned := []
	for k in RUNS:
		var r: Dictionary = await run(target, react, k, "--ram-close" in OS.get_cmdline_user_args())
		if r.hit:
			speeds.append(roundi(r.speed))
			dead += int(r.dead)
		elif r.warned < 0.0:
			never += 1
		else:
			missed += 1
			gaps.append(roundi(r.near))
		warned.append(snappedf(r.warned, 0.1))
	print("RAM BENCH %s, reacts after %s s: dodged %d of %d, hit %d (dead at once %d), no warning %d; hit at m/s %s, passed at m %s, warned s before %s" % [
		target, react, missed, RUNS, speeds.size(), dead, never, speeds, gaps, warned])


## A stand-in in the pilot's seat, so the arena leaves the inputs alone.
func _occupy(s: Node) -> void:
	arena.crew[900 + s.ship_id] = {"team": s.team, "ship": s.ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}


func _clear() -> void:
	for p in arena.crew.keys():
		if p >= 900:
			arena.crew.erase(p)
	for id in arena.ships.keys():
		var s = arena.ships[id]
		arena.ships.erase(id)
		s.queue_free()
	arena._rebuild_queue.clear()
	await get_tree().physics_frame


func _spawn(team: int, design: String, pos: Vector3, yaw: float) -> Node:
	var id: int = arena._next_ship_id
	arena._next_ship_id += 1
	arena._spawner.spawn({"id": id, "team": team, "design": design, "design_data": DesignLib.get_design(design), "slot": 0, "pos": pos, "yaw": yaw})
	return arena.ships[id]


func _answer(target: String, react: float, what: String) -> void:
	var n := {"missed": 0, "hit": 0, "dead": 0}
	var lost := 0.0
	var spike := 0.0
	var broke := 0
	var brain := 0
	var hits := 0
	var bows := 0
	var touched := {}
	for k in RUNS:
		var r: Dictionary = await run(target, react, k, false, what, 4.0)
		if r.hit:
			hits += 1
			if "--ram-trace" in OS.get_cmdline_user_args():
				print("RAM HIT run %d: %s, %d deg off the bow, touched %s, spike down %d%%, %s" % [k, "dead" if r.dead else "alive", r.off, r.touched, r.spikes * 100.0, r.get("why", "")])
			broke += int(r.spikes > 0.99)
			brain += int(not r.dead)
			bows += int(r.off < 45.0)
			touched[r.touched] = touched.get(r.touched, 0) + 1
		spike += float(r.spikes) / RUNS
		n["dead" if r.dead else ("hit" if r.hit else "missed")] += 1
		lost += float(r.lost) / RUNS
	print("RAM ANSWER %s, %s after %s s: missed %d, hit and alive %d, dead %d, hull lost %d%% on average, the ram spike down %d%%; of %d hits: spike broken %d, cockpit kept %d, bow to the rammer %d, touched %s" % [target, what, react, n.missed, n.hit, n.dead, roundi(lost * 100.0), roundi(spike * 100.0), hits, broke, brain, bows, touched])


func _hull(s: Node) -> float:
	var n := 0.0
	for v in s.hp:
		n += v
	return n


## close: starts on the run-in itself, 220 m off at speed (the guard's short way).
func run(target: String, react: float, k: int, close := false, answer := "", after := 0.0) -> Dictionary:
	await _clear()
	var at := Vector3(0, 400, 0)
	var side := TAU * float(k) / RUNS
	var a: Node = _spawn(0, RAMMER, at + Vector3(sin(side), 0.12 * float(k % 3 - 1), cos(side)) * (220.0 if close else 320.0), side)
	var b: Node = _spawn(1, target, at, 0.0)
	_occupy(a)
	if answer != "bot":
		_occupy(b)
	for i in 3:
		await get_tree().physics_frame
	if close:
		b.velocity = Vector3(0, 0, -9.0)   # already at the pace it flies on with
		a.velocity = (b.global_position - a.global_position).normalized() * 30.0
	var out := {"hit": false, "speed": 0.0, "dead": false, "near": INF, "warned": -1.0, "lost": 0.0, "spikes": 0.0, "touched": "-", "off": 180.0}
	var since := -1.0
	var full := _hull(b)
	var way := Vector3.RIGHT if k % 2 == 0 else Vector3.LEFT
	for f in 60 * 25:
		a.inputs = {"helm": BotRam.think(a, b, arena)}
		var warn: Array = ShipSystems.ram_coming(b, arena)
		if since < 0.0 and not warn.is_empty():
			since = 0.0
			out.warned = float(warn[0])
		elif since >= 0.0:
			since += 1.0 / 60.0
		# Flies on at a fighting pace. The break: nose across the ram's way in,
		# to the side it already points to, full thrust and boost.
		var move := Vector3(0, 0, -0.5)
		var boost := false
		var head := Vector3(0, 0, -1)
		if answer != "":   # locked on: nose at the rammer, circling slowly
			head = (a.global_position - b.global_position).normalized()
			move = Vector3(0.4 if k % 2 == 0 else -0.4, 0, 0)
		if since >= react and answer == "turn":
			head = head.cross(Vector3.UP).normalized() * (1.0 if k % 2 == 0 else -1.0)
		elif since >= react and answer in ["", "break"]:
			var line: Vector3 = (b.global_position - a.global_position).normalized()
			var nose: Vector3 = -b.global_basis.z
			var off: Vector3 = nose - line * nose.dot(line)
			if off.length() < 0.3:
				off = b.global_basis * way
				off -= line * off.dot(line)
			head = off.normalized()
			move = Vector3(0, 0, -1)
			boost = true
		b.inputs = {"helm": {"pilot": 1, "move": move, "heading": head, "boost": boost} if answer != "bot" else BOT.think(b, "helm", arena)}
		var was: PackedFloat32Array = PackedFloat32Array(b.hp)
		var types: PackedStringArray = b.types
		var off: float = rad_to_deg((-b.global_basis.z).angle_to(a.global_position - b.global_position))
		var closing: float = (a.velocity - b.velocity).length()
		await get_tree().physics_frame
		if "--ram-trace" in OS.get_cmdline_user_args() and f % 30 == 0 and is_instance_valid(b):
			var to: Vector3 = b.global_position - a.global_position
			print("RAM TRACE run %d %4.1f s: gap %d m, nose %.2f, speed %d, way %.2f, target %d, boost %s, warned %.1f" % [k, f / 60.0, to.length() - a.radius - b.radius,
				(-a.global_basis.z).dot(to.normalized()), a.velocity.length(), a.velocity.normalized().dot(to.normalized()), b.velocity.length(), a.boosting, out.warned])
		if not is_instance_valid(b) or not b.alive:
			out.hit = true
			out.speed = closing
			out.dead = true
			out.lost = 1.0
			out.off = off
			out.why = "%s, last harm: %s" % [out.get("why", ""), b.get_meta("last_harm", "") if is_instance_valid(b) else "?"]
			break
		if not is_instance_valid(a) or not a.alive:
			break
		var gap: float = a.global_position.distance_to(b.global_position) - a.radius - b.radius
		out.near = minf(out.near, gap)
		# In the long run only the ram's own blow counts, not its pilot's laser.
		if _hull(b) < full - 1.0 if after <= 0.0 else a.get_meta("ram_struck", {}).has(b.ship_id):
			out.hit = true
			out.speed = closing
			out.off = off
			var most := 0.0
			for i in was.size():
				if was[i] - maxf(b.hp[i], 0.0) > most:
					most = was[i] - maxf(b.hp[i], 0.0)
					out.touched = types[i]
			if after > 0.0:   # what the hulls and the charges still do to each other
				for g in int(after * 60.0):
					if not is_instance_valid(b) or not b.alive or not is_instance_valid(a):
						break
					a.inputs = {"helm": BotRam.think(a, b, arena)}
					await get_tree().physics_frame
				if not is_instance_valid(b):
					out.dead = true
					out.lost = 1.0
					break
			out.dead = not b.alive
			out.lost = 1.0 if out.dead else 1.0 - _hull(b) / full
			break
		if since > 0.0 and a.velocity.dot(b.global_position - a.global_position) < 0.0:
			break   # it flew past; the next run has its own warning
	if is_instance_valid(a):
		for i in a.types.size():
			if a.types[i] == "ram":
				out.spikes = maxf(out.spikes, 1.0 - maxf(a.hp[i], 0.0) / a.max_hp[i])
	return out
