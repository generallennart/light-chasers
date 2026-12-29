extends "res://scripts/dev/ram_bench.gd"
## How long a crew has from each step of the last warning (NearEnd) to its ship's
## end: two bots fight to the end; for the part that ended the loser, the seconds
## left when it first stood at 90, 80, 60, 45 and 30 % (the whole ship: 70 to 42 %).
##   --headless --fixed-fps 60 -- --offline --spectate --pirates=0 --end-bench=Vanguard,Vanguard [--end-n=12]
const PART := [0.9, 0.8, 0.6, 0.45, 0.3]
const WHOLE := [0.7, 0.6, 0.55, 0.5, 0.42]


func _ready() -> void:
	var names: PackedStringArray = ["Vanguard", "Vanguard"]
	var n := 12
	var from := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--end-bench="):
			names = a.trim_prefix("--end-bench=").split(",")
		elif a.begins_with("--end-n="):
			n = int(a.trim_prefix("--end-n="))
		elif a.begins_with("--end-from="):
			from = int(a.trim_prefix("--end-from="))
		elif a.begins_with("--end-mend="):
			mend = float(a.trim_prefix("--end-mend="))
	Net.settings.bots = 1
	for i in 3:
		await get_tree().physics_frame
	for k in range(from, from + n):
		print("END %s against %s, %d: %s" % [names[0], names[1], k, await _fight(names[0], names[1], k)])
	print("END BENCH DONE")
	get_tree().quit()


func _fight(who: String, by: String, k: int) -> String:
	await _clear()
	arena._projectiles.clear()
	seed(9000 + k)
	var side := TAU * float(k) / 8.0
	var at := Vector3(0, 400, 0)
	var two: Array[Node] = [_spawn(0, who, at + Vector3(sin(side), 0.1 * float(k % 3 - 1), cos(side)) * 350.0, side), _spawn(1, by, at, side + PI)]
	var seen := [{}, {}]   # kind -> [time of each step, INF = not yet]
	var t := 0.0
	_job = {}
	_low = [[1.0, ""], [1.0, ""]]
	mended = 0.0
	away = 0.0
	while t < 240.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if mend > 0.0 and is_instance_valid(two[0]) and two[0].alive:
			_mender(two[0], t)
		for w in 2:
			var s: Node = two[w]
			if not is_instance_valid(s) or not s.alive:
				var why: String = NearEnd.why(s) if is_instance_valid(s) else _last[w]   # the host's own word for it
				var steps: Array = (WHOLE if why == "whole" else PART)
				var left: Array = steps.map(func(f: float) -> String: return "%d%%:%s" % [roundi(f * 100.0), "%.1f" % (t - float(seen[w].get(why + str(f), t)))])
				if "--end-side" in OS.get_cmdline_user_args() and is_instance_valid(s) and why != "whole":
					print("  ", _side(s, two[1 - w], why, _hp[w], t))
				if "--end-trace" in OS.get_cmdline_user_args() and is_instance_valid(s):
					print("  went in the last frame: ", range(s.types.size()).filter(func(i: int) -> bool: return s.hp[i] <= 0.0 and _hp[w][i] > 0.0).map(func(i: int) -> String: return "%s %.0f of %.0f at %s" % [s.types[i], _hp[w][i], s.max_hp[i], s.cells[i]]))
				return "%s lost its %s after %.0f s; seconds left at %s; a frame before: %s; %s" % [[who, by][w], why, t, " ".join(left), _was[w], (s.get_meta("last_harm", "") if is_instance_valid(s) else "") + ("; a mender mended %.0f, away from the gun %.0f s, WON %s, LOW %.2f %.2f" % [mended, away, w == 1, _low[0][0], _low[1][0]])]
			var f := _left(s)
			for kind: String in f:
				for step: float in (WHOLE if kind == "whole" else PART):
					if f[kind] <= step and not seen[w].has(kind + str(step)):
						seen[w][kind + str(step)] = t
			for kind: String in ["brain", "heart"]:
				if f.has(kind) and float(f[kind]) < float(_low[w][0]):
					_low[w] = [f[kind], kind]
			_last[w] = _next(f)
			_was[w] = f
			_hp[w] = s.hp.duplicate()
	return "open after %.0f s; a mender mended %.0f, away from the gun %.0f s" % [t, mended, away]


var _last := ["", ""]
var _low := [[1.0, ""], [1.0, ""]]   # the least any last cockpit or reactor of each ship ever had
var _was := [{}, {}]
var _hp := [[], []]

func _left(s: Node) -> Dictionary:
	var out := {"whole": s.rest_fraction()}
	for kind: String in ["brain", "heart"]:
		var i := NearEnd.last_of(s, kind)
		if i >= 0:
			out[kind] = s.hp[i] / s.max_hp[i]
	return out


## What ends it next: the one nearest its end, a frame before the end.
func _next(f: Dictionary) -> String:
	var best := "whole"
	var near: float = (f.whole - Hulk.HULL_LINE) / (1.0 - Hulk.HULL_LINE)
	for kind: String in ["brain", "heart"]:
		if f.has(kind) and f[kind] < near:
			near = f[kind]
			best = kind
	return best


## Where the last shot came from, seen from the ship that was lost.
func _side(s: Node, foe: Node, kind: String, was: Array, t: float) -> String:
	var gone: Array = range(s.types.size()).filter(func(i: int) -> bool: return s.hp[i] <= 0.0 and was[i] > 0.0 and Defs.family(s.types[i]) == ("helm" if kind == "brain" else "reactor"))
	if gone.is_empty() or not is_instance_valid(foe):
		return "no part"
	var i: int = gone[0]
	var d: Vector3 = (s.global_transform.affine_inverse() * foe.global_position - s.cell_pos(i))
	var u := d.normalized()
	var cover := 0
	var lost := 0
	var seen := {}
	for k in range(1, 60):
		var q: Vector3 = s.cell_pos(i) + u * s.CELL * 0.5 * k
		var j: int = s.cell_owner.get(Vector3i(roundi(q.x / s.CELL), roundi(q.y / s.CELL), roundi(q.z / s.CELL)), -1)
		if j >= 0 and j != i and not seen.has(j):
			seen[j] = true
			if was[j] > 0.0:
				cover += 1
			else:
				lost += 1
	return "SIDE %s %.0f of %.0f, foe %.0f m, %.0f deg off the bow, %.0f deg up, parts between: %d stand, %d gone, t %.0f s, by %s" % [s.types[i], was[i], s.max_hp[i], d.length(), rad_to_deg(Vector2(u.x, u.z).angle_to(Vector2(0, -1))), rad_to_deg(asin(u.y)), cover, lost, t, s.get_meta("last_harm", "")]


## --end-mend=0.8: one gunner of the first ship follows the order. When its last
## cockpit or reactor stands at that share, the nearest gunner leaves the gun,
## walks, mends at the game's own rate and goes back when it is whole again.
var mend := 0.0
var mended := 0.0
var away := 0.0
var _job := {}   # part, seat, there (when they stand at it)
const STAND_UP := 1.5
const WALK := 5.0
const DETOUR := 1.5   # rooms and ladders against the straight line (guessed)


var _tick := 0
func _mender(s: Node, t: float) -> void:
	_tick += 1
	if "--end-trace" in OS.get_cmdline_user_args() and _tick % 120 == 0:
		print("  %.0f s job %s hp %s | cp %s used %s aboard %d gone %s manned %s | fires %s | shield %s" % [t, _job.get("seat", "-"), roundi(s.hp[NearEnd.last_of(s, "heart")]) if NearEnd.last_of(s, "heart") >= 0 else -1, s.cp_total() if s.has_method("cp_total") else "?", s.cp_used, s.crew_aboard, s.has_meta("bots_gone"), s.manned_seats, s.inputs.keys().filter(func(k): return s.inputs[k] is Dictionary and not s.inputs[k].is_empty()), roundi(s.shield_hp)])
	if _job.is_empty():
		var worst := -1
		for kind: String in ["brain", "heart"]:
			var i := NearEnd.last_of(s, kind)
			if i >= 0 and s.hp[i] > 0.0 and s.hp[i] / s.max_hp[i] <= mend and (worst < 0 or s.hp[i] / s.max_hp[i] < s.hp[worst] / s.max_hp[worst]):
				worst = i
		if worst < 0:
			return
		var seat := ""
		var near := INF
		for g in s.types.size():
			if str(s.seat_of[g]) in ["", "helm"] or s.hp[g] <= 0.0 or not Defs.MODULES[s.types[g]].has("weapon"):
				continue
			var d: float = s.cell_pos(g).distance_to(s.cell_pos(worst))
			if d < near:
				near = d
				seat = s.seat_of[g]
		if seat == "":
			return
		_job = {"part": worst, "seat": seat, "there": t + STAND_UP + near * DETOUR / WALK, "back": -1.0}
		if "--end-trace" in OS.get_cmdline_user_args():
			print("  %.1f s: %s leaves for %s, there in %.1f s" % [t, seat, s.types[worst], _job.there - t])
		return
	away += 1.0 / 60.0
	var out: Dictionary = s.bot_out.duplicate()
	out[_job.seat] = {"job": "mend", "at": s.cell_pos(_job.part), "path": []}   # this one bot is away from its gun, the others fight on
	s.bot_out = out
	var i: int = _job.part
	if _job.back < 0.0:
		if t < _job.there:
			return
		if s.hp[i] > 0.0 and s.hp[i] < s.max_hp[i] * 0.98:
			var had: float = s.hp[i]
			s.heal_module(i, Defs.REPAIR_RATE / 60.0, s.team)
			mended += s.hp[i] - had
			return
		_job.back = t + STAND_UP + 3.0
	elif t >= _job.back:
		out.erase(_job.seat)
		s.bot_out = out
		_job = {}
