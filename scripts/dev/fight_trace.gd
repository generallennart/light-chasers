extends Node
## Bench (respawn stations, vision 23 Dec): does "in a fight" hold through a
## real bot duel? From the first shot until a ship is gone, prints for each
## ship how long the test said "no fight", its longest run of that, and how
## long a lull (nobody hits or fires) lasts at which distance.
## Run: --offline --spectate --bots=1 --my-ship=A --enemy-ship=B --fight-trace=SECS

var arena: Node


func _ready() -> void:
	var secs := 90.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fight-trace="):
			secs = float(a.trim_prefix("--fight-trace="))
	for k in 3:
		await get_tree().physics_frame
	var two := []
	for team in 2:
		for id in arena.ships:
			if arena.ships[id].team == team and two.size() == team:
				two.append(arena.ships[id])
	var t := 0.0
	var first := -1.0
	var off := [0.0, 0.0]
	var off_run := [0.0, 0.0]
	var worst := [0.0, 0.0]
	var worst_d := [0.0, 0.0]
	var open_t := [-1.0, -1.0]   # when the test first said "fight"
	var max_d := 0.0
	while t < secs and two.all(func(s): return is_instance_valid(s) and s.alive):
		await get_tree().physics_frame
		var dt := 1.0 / Engine.physics_ticks_per_second
		t += dt
		if two.any(func(s): return not is_instance_valid(s) or not s.alive):
			break
		var d: float = two[0].global_position.distance_to(two[1].global_position)
		if first < 0.0 and two.any(func(s): return float(s.get_meta("last_fire", -100.0)) > 0.0):
			first = t
			print("[fight] first shot at %.1f s, %d m" % [t, int(d)])
		for k in 2:
			if ShipSystems.in_fight(two[k], arena):
				if open_t[k] < 0.0:
					open_t[k] = t
				off_run[k] = 0.0
			elif first >= 0.0:
				off[k] += dt
				off_run[k] += dt
				if off_run[k] > worst[k]:
					worst[k] = off_run[k]
					worst_d[k] = d
		if first >= 0.0:
			max_d = maxf(max_d, d)
	print("[fight] %s vs %s: %.0f s fought, farthest %d m; no-fight %.1f / %.1f s, longest %.1f / %.1f s at %d / %d m; opened %.1f / %.1f s after the first shot" % [
		two[0].design_name if is_instance_valid(two[0]) else "?", two[1].design_name if is_instance_valid(two[1]) else "?", t - first, int(max_d), off[0], off[1], worst[0], worst[1], int(worst_d[0]), int(worst_d[1]), open_t[0] - first, open_t[1] - first])
	get_tree().quit(0)
