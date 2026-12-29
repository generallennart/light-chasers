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
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--end-bench="):
			names = a.trim_prefix("--end-bench=").split(",")
		elif a.begins_with("--end-n="):
			n = int(a.trim_prefix("--end-n="))
	Net.settings.bots = 1
	for i in 3:
		await get_tree().physics_frame
	for k in n:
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
	while t < 240.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		for w in 2:
			var s: Node = two[w]
			if not is_instance_valid(s) or not s.alive:
				var why: String = NearEnd.why(s) if is_instance_valid(s) else _last[w]   # the host's own word for it
				var steps: Array = (WHOLE if why == "whole" else PART)
				var left: Array = steps.map(func(f: float) -> String: return "%d%%:%s" % [roundi(f * 100.0), "%.1f" % (t - float(seen[w].get(why + str(f), t)))])
				if "--end-trace" in OS.get_cmdline_user_args() and is_instance_valid(s):
					print("  went in the last frame: ", range(s.types.size()).filter(func(i: int) -> bool: return s.hp[i] <= 0.0 and _hp[w][i] > 0.0).map(func(i: int) -> String: return "%s %.0f of %.0f at %s" % [s.types[i], _hp[w][i], s.max_hp[i], s.cells[i]]))
				return "%s lost its %s after %.0f s; seconds left at %s; a frame before: %s; %s" % [[who, by][w], why, t, " ".join(left), _was[w], s.get_meta("last_harm", "") if is_instance_valid(s) else ""]
			var f := _left(s)
			for kind: String in f:
				for step: float in (WHOLE if kind == "whole" else PART):
					if f[kind] <= step and not seen[w].has(kind + str(step)):
						seen[w][kind + str(step)] = t
			_last[w] = _next(f)
			_was[w] = f
			_hp[w] = s.hp.duplicate()
	return "open after %.0f s" % t


var _last := ["", ""]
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
