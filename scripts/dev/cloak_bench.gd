extends "res://scripts/dev/ram_bench.gd"
## How many hurt runners a cloak saves (cloak plan): a Vanguard hunts a Ranger
## that has lost its laser and armour and has 30 % hull, both flown by bots and
## under way, the hunter's guns anywhere between empty and full. (A real fight
## of the two ends before the Ranger can run.)
## Each chase runs twice from the same start, with the cloak and with it broken.
##   -- --offline --spectate --pirates=0 --cloak-bench=Ranger[,Vanguard]
##      [--cloak-n=8] [--cloak-from=0] [--cloak-gap=M] [--cloak-trace]
## Raids: --cloak-raid instead: the named ship attacks (Sawfish), from 700 m,
## to the end; goal: it wins at most 60 % with its cloak.
## --cloak-raid --cloak-gap=250 --cloak-arrive: it has got there unseen, guns
## loaded on both sides (a frigate against its twin: it must still lose more).
## Goal of the chases: about half of those that die without it get away with it.

const LIMIT := 100.0      # a hide, and time to be found again
const NEED := [Defs.JUMP_CHARGE, Defs.EMERGENCY_CHARGE, Defs.EMERGENCY_CHARGE]   # away = its jump would have charged
const HULL := 0.3
const PACE := 25.0        # both fly the runner's way at the start, m/s

var _gap := 0.0   # 0 = 450, 600 and 750 m in turn


func _ready() -> void:
	var names: PackedStringArray = ["Ranger"]
	var n := 8
	var from := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cloak-bench="):
			names = a.trim_prefix("--cloak-bench=").split(",")
		elif a.begins_with("--cloak-n="):
			n = int(a.trim_prefix("--cloak-n="))
		elif a.begins_with("--cloak-from="):
			from = int(a.trim_prefix("--cloak-from="))
		elif a.begins_with("--cloak-gap="):
			_gap = float(a.trim_prefix("--cloak-gap="))
	Net.settings.bots = 1
	for i in 3:
		await get_tree().physics_frame
	var hunter: String = names[1] if names.size() > 1 else "Vanguard"
	if "--cloak-raid" in OS.get_cmdline_user_args():
		for with in ([true] if "--cloak-only" in OS.get_cmdline_user_args() else [false, true]):
			var won := [0, 0, 0]
			for k in range(from, from + n):
				var r: Array = await _raid(names[0], hunter, k, with)
				won[r[0]] += 1
				print("CLOAK RAID %d %s: %s after %d s, hid %d times, hull left %d%%" % [k, "with" if with else "without", ["won", "lost", "open"][r[0]], r[1], r[2], r[3]])
			print("CLOAK BENCH %s raids %s, %s: of %d won %d, lost %d, open %d" % [names[0], hunter, "with" if with else "without", n, won[0], won[1], won[2]])
		get_tree().quit()
		return
	for with in [false, true]:
		var got := [0, 0, 0]
		var hid := 0
		for k in range(from, from + n):
			var r: Array = await _chase(names[0], hunter, k, with)
			hid += r[2]
			for j in 3:
				got[j] += int(r[4][j])
			print("CLOAK CHASE %d %s: %s after %d s, hid %d times, %d m apart, jumps %s" % [k, "with" if with else "without", r[0], r[1], r[2], r[3], r[4]])
		print("CLOAK BENCH %s hunted by %s, %s: of %d away by the duel jump %d, by the emergency jump %d, the same begun while hidden %d, hides %d" % [names[0], hunter, "with" if with else "without", n, got[0], got[1], got[2], hid])
	get_tree().quit()


func _raid(who: String, by: String, k: int, with: bool) -> Array:
	await _clear()
	arena._projectiles.clear()
	seed(7000 + k)
	var side := TAU * float(k) / 8.0
	var at := Vector3(0, 400, 0)
	var a: Node = _spawn(0, who, at + Vector3(sin(side), 0.1 * float(k % 3 - 1), cos(side)) * (_gap if _gap > 0.0 else 700.0), side)
	var b: Node = _spawn(1, by, at, side + PI)
	for i in 3:
		await get_tree().physics_frame
	if not with:
		a.cloak = Cloak.RESTING
		a.cloak_t = 1e9
	if "--cloak-arrive" in OS.get_cmdline_user_args():
		for s in [a, b]:
			s.charges.fill(1.0)
		if with:
			a.cloak = Cloak.HIDDEN
			a.cloak_t = 1.0
	var hides := 0
	var was: int = a.cloak
	var t := 0.0
	while t < 150.0:
		for i in a.types.size():
			if a.types[i] == "cloak":
				a.online[i] = 1
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if not is_instance_valid(b) or not b.alive:
			return [0, t, hides, a.health_fraction() * 100.0 if is_instance_valid(a) else 0.0]
		if not is_instance_valid(a) or not a.alive:
			return [1, t, hides, b.health_fraction() * 100.0]
		if a.cloak != was:
			hides += int(a.cloak == Cloak.HIDDEN)
			was = a.cloak
			if "--cloak-trace" in OS.get_cmdline_user_args():
				print("  %5.1f s state %d, %d m, hull %d%%" % [t, was, a.global_position.distance_to(b.global_position), a.health_fraction() * 100.0])
	return [2, t, hides, a.health_fraction() * 100.0]


func _hurt(s: Node) -> void:
	for i in s.types.size():
		if s.types[i] in ["armor", "laser", "hull"] and s.health_fraction() > 0.55:
			s._destroy_part(i)
	var share: float = HULL / s.health_fraction()
	for i in s.types.size():
		if s.hp[i] > 0.0:
			s.set_module_hp(i, s.hp[i] * share)


func _chase(who: String, by: String, k: int, with: bool) -> Array:
	await _clear()
	arena._projectiles.clear()
	seed(4000 + k)
	var side := TAU * float(k) / 8.0
	var at := Vector3(0, 400, 0)
	var a: Node = _spawn(0, who + "@control>cloak", at, side + 0.4 * float(k % 3 - 1))
	var b: Node = _spawn(1, by, at + Vector3(sin(side), 0.1 * float(k % 3 - 1), cos(side)) * (_gap if _gap > 0.0 else 450.0 + 150.0 * float(k % 3)), side)
	for i in 3:
		await get_tree().physics_frame
	_hurt(a)
	a.set_meta("bot_flee", true)
	a.velocity = -a.global_basis.z * PACE
	b.velocity = a.velocity
	for i in b.charges.size():
		b.charges[i] = randf()
	if not with:
		a.cloak = Cloak.RESTING
		a.cloak_t = 1e9
	var hides := 0
	var was: int = a.cloak
	var t := 0.0
	var drive: float = ShipSystems._drive_hp(a)
	var ch := [0.0, 0.0, 0.0]   # s charged: duel jump, emergency jump, emergency jump begun at once and running on while hidden, as in the game
	while t < LIMIT:
		a.online.fill(1)
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if not is_instance_valid(a) or not a.alive:
			return _out(ch, "dead", t, hides, 0.0)
		if not is_instance_valid(b) or not b.alive:
			break
		if a.cloak != was:
			hides += int(a.cloak == Cloak.HIDDEN)
			was = a.cloak
			if "--cloak-trace" in OS.get_cmdline_user_args():
				print("  %5.1f s state %d, %d m, hull %d%%, seen %s" % [t, was, a.global_position.distance_to(b.global_position), a.health_fraction() * 100.0, a.cloak_seen])
		var now: float = ShipSystems._drive_hp(a)
		for j in 3:
			if ch[j] >= NEED[j]:
				continue
			if now < drive - 0.01 and j > 0:
				ch[j] = 0.0
			var hot: bool = j == 0 and a.last_hit > Defs.game_time() - 5.0
			if not Cloak.on(a) or j == 2:
				ch[j] += (0.5 if hot else 1.0) / 60.0
		drive = now
		if ch.min() >= 99.0 or ch[1] >= NEED[1]:
			break
	return _out(ch, "open", t, hides, a.global_position.distance_to(b.global_position) if is_instance_valid(b) else 0.0)


func _out(ch: Array, end: String, t: float, hides: int, dist: float) -> Array:
	return [end, t, hides, dist, range(3).map(func(j): return ch[j] >= NEED[j])]
