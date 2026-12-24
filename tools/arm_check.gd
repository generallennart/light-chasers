extends SceneTree
## The dust arm of colliding-wind stars, over a whole turn of the pair:
## every gate stands clear, a clear way joins every two gates, the arm covers
## enough to matter, and the formula gives the numbers written down here
## (art's shader uses the same formula; change both).
## Usage: godot --headless --path . -s tools/arm_check.gd   (about 10 s)

const Gen := preload("res://scripts/galaxy/galaxy_gen.gd")
const Arm := preload("res://scripts/galaxy/wind_arm.gd")
const SEEDS := 6
const TIMES := 8
const LONGEST := 1.6     # the clear way, at most this many times the straight line

## [x, z, time, how much of the arm is there] for the arm in _fixed().
const KNOWN := [
	[20000, 0, 0, 0.0000],
	[-19541, 17900, 137, 0.0000],
	[2887, -32873, 274, 0.0000],
	[24030, 31350, 411, 0.0000],
	[-45296, -8019, 548, 1.0000],
	[44302, -28170, 685, 0.0000],
	[-15329, 56974, 822, 1.0000],
	[-30174, -58136, 959, 0.0000],
	[67624, 24719, 1096, 0.5973],
	[-72571, 29928, 1233, 0.0000],
	[36055, -76974, 1370, 0.0000],
	[27349, 87317, 1507, 0.0000],
	[-84769, -49175, 1644, 0.0000],
	[102073, -22389, 1781, 1.0000],
	[-63886, 90772, 1918, 0.0000],
	[-15036, -116534, 2055, 1.0000],
	[94769, 79967, 2192, 0.0000],
	[-130392, 5310, 2329, 1.0000],
	[97174, -96573, 2466, 0.0000],
	[-6729, 143342, 2603, 1.0000],
	[-96022, -115238, 2740, 0.0000],
	[155086, 20989, 2877, 0.9854],
	[-133875, 92986, 3014, 1.0000],
	[37342, -165336, 3151, 0.0000],
]


func _fixed() -> Dictionary:
	return {"r0": 24000.0, "r1": 167000.0, "step": 40000.0, "w0": 2500.0, "w1": 12000.0, "half_h": 20000.0, "id": 1.0,
		"holes": [Vector4(140000, 0, 7750, 32000), Vector4(-70000, 120000, 7750, 32000)]}


func _init() -> void:
	var fails := 0
	for w in KNOWN:
		var got := Arm.at(_fixed(), Vector3(w[0], 0, w[1]), w[2])
		if absf(got - float(w[3])) > 0.01:
			printerr("FAIL formula at %s: %.4f" % [w, got])
			fails += 1
	# The first turn has no hole in it: dust in every direction, at every time.
	var ring := _fixed()
	ring.holes = []
	for k in 12:
		for q in 48:
			var th := TAU * q / 48.0 - PI
			var most := 0.0
			for m in 60:
				var rho: float = ring.r0 + ring.step * (m + 0.5) / 60.0
				most = maxf(most, Arm.at(ring, Vector3(cos(th), 0, sin(th)) * rho, Gen.BINARY_PERIOD * k / 12.0))
			if most < 0.9:
				printerr("FAIL no dust in the first turn, direction %.2f, time %.0f" % [th, Gen.BINARY_PERIOD * k / 12.0])
				fails += 1
	var all := ""
	for type in ["colliding_wind", "binary"]:
		var got := _ways(type)
		fails += int(got[0])
		all += ", " + str(got[1])
	printerr("ARM CHECK %s%s" % ["FAILED (%d)" % fails if fails else "PASSED", all])
	quit(1 if fails else 0)


## Over a whole turn in systems of this type: [faults, summary].
func _ways(type: String) -> Array:
	var fails := 0
	var crossed := 0
	var trips := 0
	var seen := 0
	var longest := 0.0
	var least := 1.0
	for sd in range(1, SEEDS + 1):
		var g := Gen.generate(sd, {"systems": 4, "teams": 2, "system_types": ["common", type, "common", "common"]}, 6)
		for s in g.systems:
			if not s.get("turns", false):
				continue
			seen += 1
			var gates: Array = s.jumps.values()
			for k in TIMES:
				Arm.clock = Gen.BINARY_PERIOD * k / TIMES
				least = minf(least, Gen.region_coverage(s, 48, -1.0))
				var free := Gen.clear_way_free(s)
				for i in gates.size():
					if Arm.arm_at(s, gates[i], Arm.clock) > 0.0:
						printerr("FAIL %s seed %d t %.0f: dust on gate %d" % [type, sd, Arm.clock, i])
						fails += 1
					for j in range(i + 1, gates.size()):
						trips += 1
						for n in 60:
							if Arm.arm_at(s, gates[i].lerp(gates[j], (n + 0.5) / 60.0), Arm.clock) > 0.5:
								crossed += 1
								break
						var way := Gen.clear_way(s, gates[i], gates[j], free)
						var at: Vector3 = gates[i]
						var sum := 0.0
						for p in way + [gates[j]]:
							sum += at.distance_to(p)
							at = p
						var r: float = sum / gates[i].distance_to(gates[j])
						longest = maxf(longest, r)
						if way.is_empty() or r > LONGEST:
							printerr("FAIL %s seed %d t %.0f: gate %d to %d, way %d corners, %.2fx the straight line" % [type, sd, Arm.clock, i, j, way.size(), r])
							fails += 1
	if seen < SEEDS or least < (0.36 if type == "colliding_wind" else 0.2):
		printerr("FAIL %s %d systems seen, least cover %.2f" % [type, seen, least])
		fails += 1
	return [fails, "%s: %d systems, %d times each, least cover %.2f, longest clear way %.2fx, dust on %d of %d straight ways" % [type, seen, TIMES, least, longest, crossed, trips]]
