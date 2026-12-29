extends SceneTree
## Systems whose dust closes a ring round the star: whoever flies over its rim into
## the middle is caught there (dust stops every cruise). env SEEDS=1,2,3
func _init() -> void:
	var G = load("res://scripts/galaxy/galaxy_gen.gd")
	var Ph = load("res://scripts/galaxy/phenomena.gd")
	const N := 96
	for sd in OS.get_environment("SEEDS").split(","):
		var g: Dictionary = G.generate(int(sd), {}, 2)
		for s in g.systems:
			var R: float = G.radius_of(s)
			var c := R * 2.2 / N
			var lo: float = G.inner_orbit(s) * 0.5
			var free := PackedByteArray()
			free.resize(N * N)
			for i in N * N:
				var p := Vector3((i % N + 0.5 - N * 0.5) * c, 0, (i / N + 0.5 - N * 0.5) * c)
				free[i] = int(p.length() > R or not Ph.grit_at(s, p, 0.0))
			# from outside inwards
			var seen := PackedByteArray()
			seen.resize(N * N)
			var todo := [0]
			seen[0] = 1
			while not todo.is_empty():
				var i: int = todo.pop_back()
				for d in [1, -1, N, -N]:
					var j: int = i + d
					if j < 0 or j >= N * N or (absi(d) == 1 and j / N != i / N) or seen[j] or not free[j]:
						continue
					seen[j] = 1
					todo.append(j)
			var shut := 0
			var star := 0
			for i in N * N:
				var p := Vector3((i % N + 0.5 - N * 0.5) * c, 0, (i / N + 0.5 - N * 0.5) * c)
				if free[i] and not seen[i]:
					shut += 1
					star += int(p.length() < lo * 1.5)
			print("PIT seed %s %s %s%s: shut in %.1f %% of the disc%s" % [sd, s.name, s.type, " HOME" if not s.homes.is_empty() else "", 100.0 * shut / (PI * pow(N / 2.2, 2)), ", round the star" if star > 3 else ""])
	quit()
