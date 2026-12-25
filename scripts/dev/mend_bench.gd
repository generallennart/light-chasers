extends "res://scripts/dev/ram_bench.gd"
## How long a shot-up ship waits at home until it is whole: the dock's arm
## (worst part first), hands inside, hands outside, and together. The ship is
## real (parts, floor, reach, walking speeds), the clock is counted. Ore,
## fires and lost parts are left out: only parts that are damaged.
## Run: -- --offline --spectate --pirates=0 --mend-bench=Dart,Ranger,Vanguard
## Prints minutes to whole, and to 90 % of the hull.

const STEP := 0.1
const EVA_PACE := 3.0       # m/s along the hull
const HATCH := 15.0         # s to suit up, out and back in


func _ready() -> void:
	Net.settings.bots = Net.BOTS_DUMMIES
	var ships: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mend-bench="):
			ships = a.trim_prefix("--mend-bench=").split(",")
	for i in 3:
		await get_tree().physics_frame
	for n in ships:
		await _clear()
		var s: Node = _spawn(0, n, Vector3(0, 400, 0), 0.0)
		for i in 5:
			await get_tree().physics_frame
		var crew: int = maxi(1, int(DesignLib.stats(DesignLib.get_design(n)).crew.n))
		var skin := 0.0
		var all := 0.0
		for i in s.types.size():
			if not s.ghost[i]:
				all += s.max_hp[i]
				skin += s.max_hp[i] if Defs.family(s.types[i]) in ShipInterior.STRUCTURE else 0.0
		print("MEND %s: %d hit points, %d %% of it plating and corridors, crew %d" % [n, all, 100.0 * skin / all, crew])
		for hurt in ["all half", "one side", "hull at 80"]:
			for how in [[1.0, 0, false], [0.0, 1, false], [1.0, 1, false], [1.0, 1, true], [1.0, crew, false], [1.0, crew, true], [3.0, 0, false], [3.0, 1, false]]:
				if how[1] > 1 and crew == 1:
					continue
				var r := _mend(s, hurt, how[0], how[1], how[2])
				print("MEND %s, %s: dock x%d, %d people%s | hull 90 %% after %s, whole after %s%s" % [n, hurt, how[0], how[1],
						" (one outside)" if how[2] else "", _min(r.most), _min(r.whole), ", %d %% of the damage out of hands' reach" % r.far if how[1] > 0 and not how[2] else ""])
	get_tree().quit()


func _min(t: float) -> String:
	return "never" if t == INF else "%.1f min" % (t / 60.0)


func _hurt(s: Node, how: String) -> PackedFloat32Array:
	var hp := PackedFloat32Array()
	var mid := 0.0
	for i in s.types.size():
		mid += s.cells[i].x if s.cells[i] is Vector3i else 0.0
	mid /= s.types.size()
	for i in s.types.size():
		var f := 0.5
		if how == "hull at 80":
			f = 0.4 if i % 3 == 0 else 1.0
		elif how == "one side":
			f = 0.1 if s.cells[i].x > mid else 0.9
		hp.append(s.max_hp[i] * f if not s.ghost[i] else 0.0)
	return hp


func _mend(s: Node, hurt: String, dock: float, people: int, outside: bool) -> Dictionary:
	var hp := _hurt(s, hurt)
	var full := 0.0
	var now := 0.0
	for i in hp.size():
		if not s.ghost[i]:
			full += s.max_hp[i]
			now += hp[i]
	var start := now
	var stand: Array = ShipInterior.stand_spots(s, ShipInterior.reachable(s, ShipInterior.seat_tile(s, "helm")))
	var at: Array = []
	for p in people:
		at.append({"pos": stand[0], "part": -1, "wait": 0.0, "out": outside and p == 0, "left": outside and p == 0})
	var spots := {}
	var far := 0.0
	for i in hp.size():
		spots[i] = stand.filter(func(p): return ShipInterior.in_reach(s, p, i))
		if spots[i].is_empty() and not s.ghost[i]:
			far += s.max_hp[i] - hp[i]
	for a in at:
		if a.out:
			a.wait = HATCH
	var t := 0.0
	var most := INF if now < full * 0.9 else 0.0
	while t < 7200.0:
		if now >= full * 0.9 and most == INF:
			most = t
		if now >= full - 0.5:
			return {"whole": t, "most": most, "far": 100.0 * far / maxf(full - start, 1.0)}
		# The dock: its worst parts, one per arm.
		var taken := []
		for arm in int(dock):
			var w := -1
			var wf := 1.0
			for i in hp.size():
				if s.ghost[i] or i in taken or hp[i] >= s.max_hp[i]:
					continue
				if hp[i] / s.max_hp[i] < wf:
					wf = hp[i] / s.max_hp[i]
					w = i
			if w >= 0:
				taken.append(w)
				hp[w] = minf(s.max_hp[w], hp[w] + 10.0 * STEP)
		for a in at:
			if a.wait > 0.0:
				a.wait -= STEP
				continue
			if a.part >= 0 and hp[a.part] < s.max_hp[a.part]:
				hp[a.part] = minf(s.max_hp[a.part], hp[a.part] + Defs.REPAIR_RATE * (Defs.OUTSIDE_MEND if a.out else 1.0) * STEP)
				continue
			a.part = -1
			var best := INF
			var to := Vector3.ZERO
			for i in hp.size():
				if s.ghost[i] or hp[i] >= s.max_hp[i] or at.any(func(b): return b.part == i):
					continue
				if a.out:
					if not Defs.family(s.types[i]) in ShipInterior.STRUCTURE or not _skin(s, i):
						continue
					var p: Vector3 = s.cell_pos(i)
					if p.distance_to(a.pos) / EVA_PACE < best:
						best = p.distance_to(a.pos) / EVA_PACE
						a.part = i
						to = p
					continue
				for p: Vector3 in spots[i]:
					# Along the corridors: right angles, and half a second to stop and turn.
					var d: float = (absf(p.x - a.pos.x) + absf(p.y - a.pos.y) * 2.0 + absf(p.z - a.pos.z)) / Defs.WALK_SPEED
					if d < best:
						best = d
						a.part = i
						to = p
			if a.part >= 0:
				a.wait = best + (0.5 if best > 0.05 else 0.0)
				a.pos = to
			elif a.out:   # nothing left outside: in again, for the machines
				a.out = false
				a.pos = stand[0]
				a.wait = HATCH
		now = 0.0
		for i in hp.size():
			now += hp[i]
		t += STEP
	return {"whole": INF, "most": most, "far": 100.0 * far / maxf(full - start, 1.0)}


## A part with open space on one side.
func _skin(s: Node, i: int) -> bool:
	for c: Vector3i in s.cells_of(i):
		for d: Vector3i in ShipInterior.NEIGHBOURS:
			if not _solid(s).has(c + d):
				return true
	return false


var _cells := {}
func _solid(s: Node) -> Dictionary:
	if not _cells.has(s.ship_id):
		var out := {}
		for i in s.types.size():
			for c: Vector3i in s.cells_of(i):
				out[c] = true
		_cells[s.ship_id] = out
	return _cells[s.ship_id]
