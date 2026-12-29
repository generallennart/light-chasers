extends Node
## Changing a docked ship (specs/refit-at-dock-plan.md, step 1).
##   --refit-test=time   how long everything stands still when a ship is put in
##                       place of another of the same drawing (host, real time)

var arena: Node


func _ready() -> void:
	await get_tree().create_timer(4.0).timeout
	for n in ["Sparrow", "Ranger", "Vanguard", "Citadel"]:
		await _time(n)
	get_tree().quit()


func _time(n: String) -> void:
	var data := DesignLib.get_design(n)
	var ms := []
	for k in 5:
		var base := []
		for i in 6:
			var b := Time.get_ticks_usec()
			await get_tree().process_frame
			base.append((Time.get_ticks_usec() - b) / 1000.0)
		base.sort()
		var t0 := Time.get_ticks_usec()
		var id: int = arena.spawn_design(0, n, Vector3(600 + 200 * k, 900, 0), 0.0, 0, data, 0)
		var made := (Time.get_ticks_usec() - t0) / 1000.0
		var frames := []
		for i in 4:
			var b := Time.get_ticks_usec()
			await get_tree().process_frame
			frames.append(snappedf((Time.get_ticks_usec() - b) / 1000.0, 0.1))
		t0 = Time.get_ticks_usec()
		arena.ships[id].free()
		ms.append([snappedf(made, 0.1), frames, snappedf(base[3], 0.1), snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)])
	print("REFIT TIME %s %d parts: [made, next frames, a usual frame, taken away] %s" % [n, data.cells.size(), ms])
