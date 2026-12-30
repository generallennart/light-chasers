extends SceneTree
## On paper: the three legs from one Outpost to the other over the system between
## (km of clear way and seconds by HomeMarks' formula). env FROM, N.
## Ends with 1 when one takes over 300 s (vision, 30 Dec 2026).
func _init() -> void:
	var Gen = load("res://scripts/galaxy/galaxy_gen.gd")
	var Marks = load("res://scripts/galaxy/home_marks.gd")
	var over := 0
	var long := 0
	for sd in range(int(OS.get_environment("FROM")), int(OS.get_environment("FROM")) + int(OS.get_environment("N"))):
		var g: Dictionary = Gen.generate(sd, {"teams": 2}, 2)
		var h := []
		for s in g.systems:
			for t in s.get("outposts", {}):
				h.append([int(s.id), s.outposts[t]])
		if h.size() < 2:
			continue
		var prev := {h[0][0]: -1}
		var q := [h[0][0]]
		while not q.is_empty():
			var c: int = q.pop_front()
			for n in g.systems[c].jumps:
				if not prev.has(int(n)):
					prev[int(n)] = c
					q.append(int(n))
		var way := [h[1][0]]
		while int(prev[way[0]]) >= 0:
			way.push_front(int(prev[way[0]]))
		var out := []
		var all := 0.0
		for i in way.size():
			var s: Dictionary = g.systems[way[i]]
			var a: Vector3 = h[0][1] if i == 0 else s.jumps[way[i - 1]]
			var b: Vector3 = h[1][1] if i == way.size() - 1 else s.jumps[way[i + 1]]
			var pts: Array = Gen.clear_way(s, a, b)
			var km := 0.0
			if pts.is_empty():
				km = a.distance_to(b)
			else:
				var at := a
				for p in pts:
					km += at.distance_to(p)
					at = p
			km /= 1000.0
			var R: float = Gen.radius_of(s) / 1000.0
			var secs := 8.0 + 3.15 * pow(km, 0.907) * pow(R, -0.449)
			all += secs
			out.append("%s R%.0f %.0f km %.0f s" % [s.type, R, km, secs])
		over += int(all + 13.0 * (way.size() - 1) > 300.0)
		long += int(all + 13.0 * (way.size() - 1) > 250.0)
		print("LEGS map %d jumps %d all %.0f s | %s" % [sd, way.size() - 1, all + 13.0 * (way.size() - 1), " | ".join(out)])
	print("LEGS GUARD %s: %d over 300 s, %d over 250 s" % ["PASS" if over == 0 else "FAIL", over, long])
	quit(0 if over == 0 else 1)
