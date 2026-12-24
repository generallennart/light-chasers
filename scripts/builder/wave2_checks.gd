class_name Wave2Checks
extends RefCounted
## CHECKS for parts that work only in the right place: the beam array's
## pieces, explosive charges, ram spikes. All advice (vision 23 Dec). Part of
## DesignLib.check; cells = the ship as built, no ghosts.

const FLAT: Array[Vector3i] = [Vector3i(0, 0, -1), Vector3i(-1, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 0, 1)]


static func run(cells: Array, at: Dictionary, add: Callable) -> void:
	_array(cells, at, add)
	_charges(cells, add)
	_rams(cells, add)


static func _pos(c: Array) -> Vector3i:
	return Vector3i(c[1], c[2], c[3])


static func _array(cells: Array, at: Dictionary, add: Callable) -> void:
	if not cells.any(func(c): return c[0] in BeamArray.PIECES):
		return
	var r := BeamArray.read(cells)
	var firing: Array = r.arrays.filter(func(a): return a.e > 0)
	var loose: Array = r.loose
	if not loose.is_empty():
		var where := loose.map(func(i): return _pos(cells[i]))
		if r.arrays.is_empty():
			var spot = _muzzle_spot(cells, at, where)
			add.call("array_no_muzzle", DesignLib.ADVICE, "NO MUZZLE", "This beam array has no Beam muzzle: it can't fire.", where,
				{"part": "aperture", "at": spot, "seat": "helm"} if spot != null else {})
		else:
			add.call("array_loose", DesignLib.ADVICE, "NOT JOINED", "%s no beam array: it does nothing. Put it beside another piece." % ("This piece touches" if loose.size() == 1 else "These pieces touch"), where)
	for a in r.arrays:
		if a.e == 0:
			var spot = _source_spot(cells, at, a)
			add.call("array_no_source", DesignLib.ADVICE, "NO SOURCE", "This Beam muzzle has no emitter: it can't fire.", a.chain.map(func(i): return _pos(cells[i])),
				{"part": "emitter", "at": spot} if spot != null else {})
		elif not a.idle.is_empty():
			add.call("array_idle", DesignLib.ADVICE, "PRISM ADDS NOTHING", "Prisms help only up to the number of emitters: %d here." % a.e, a.idle.map(func(i): return _pos(cells[i])))
	if firing.size() > 1:
		add.call("array_two", DesignLib.ADVICE, "ONE BEAM", "A ship fires one beam at a time: the second array waits.", firing.slice(1).map(func(a): return _pos(cells[a.muzzle])))
	# Blown up while hot, every piece of the chain hurts what is near it.
	for a in firing:
		_blast(cells, a.chain, 1.5, func(_d): return Defs.ARRAY_BLAST_DAMAGE, "If this array blows up while hot, it takes the %s with it.", add)


static func _charges(cells: Array, add: Callable) -> void:
	var ch := []
	for i in cells.size():
		if cells[i][0] == "charge":
			ch.append(i)
	if not ch.is_empty():
		_blast(cells, ch, Defs.CHARGE_RADIUS, func(d): return Defs.CHARGE_DAMAGE * ShipSystems.charge_share(d),
			"If %s, it takes the %%s with it." % ("this charge goes off" if ch.size() == 1 else "these charges go off"), add, _nearest_cell)


## From middle to middle, as an array's blast counts.
static func _middles(e: Array, src: Array) -> float:
	return DesignLib.centre_of(e).distance_to(DesignLib.centre_of(src))


## To the nearest cell of the part, as a charge counts (ShipSystems.part_gap).
static func _nearest_cell(e: Array, src: Array) -> float:
	var at := DesignLib.centre_of(src)
	return DesignLib.covered(e).map(func(q: Vector3i) -> float: return Vector3(q).distance_to(at)).min()


## Marks the cockpit or reactor that would not survive all of from going off.
static func _blast(cells: Array, from: Array, reach: float, dmg: Callable, text: String, add: Callable, far := _middles) -> void:
	for i in cells.size():
		if not (cells[i][0] in Defs.BRAINS or Defs.family(cells[i][0]) == "reactor"):
			continue
		var sum := 0.0
		var near := []
		for j in from:
			var d: float = far.call(cells[i], cells[j])
			if d <= reach:
				sum += float(dmg.call(d))
				near.append(j)
		if sum >= float(Defs.MODULES[cells[i][0]].hp):
			add.call("blast_beside", DesignLib.ADVICE, "BLAST BESIDE", text % str(DesignLib.PART_NAMES.get(cells[i][0], cells[i][0])).to_lower(), DesignLib.covered(cells[i]))


## A spike counts only when it touches first.
static func _rams(cells: Array, add: Callable) -> void:
	var rams: Array = cells.filter(func(c): return c[0] == "ram")
	if rams.is_empty():
		return
	var tip := 1 << 20
	for c in cells:
		if c[0] != "ram":
			tip = mini(tip, int(c[3]))
	var behind := rams.filter(func(c): return int(c[3]) > tip)
	if behind.size() == rams.size():
		add.call("ram_behind", DesignLib.ADVICE, "RAM BEHIND", "Only what touches first counts: put the ram spike at the very front.", behind.map(_pos))


static func _free(cells: Array, at: Dictionary, q: Vector3i) -> bool:
	return not at.has(q) or cells[at[q]][0] in ["armor", "spikes"]


static func _exhausts(cells: Array) -> Dictionary:
	var out := {}
	for c in cells:
		if DesignLib.has_nozzle(c[0]):
			for q in DesignLib.exhaust_cells(c):
				out[q] = true
	return out


## Beside a loose piece, as far forward as it goes, with nothing in its way.
static func _muzzle_spot(cells: Array, at: Dictionary, pieces: Array) -> Variant:
	var hot := _exhausts(cells)
	var best = null
	for p in pieces:
		for d in FLAT:
			var q: Vector3i = p + d
			if not _free(cells, at, q) or hot.has(q):
				continue
			var clear := true
			for k in range(1, 30):
				if not _free(cells, at, q + Vector3i(0, 0, -k)):
					clear = false
					break
			if clear and (best == null or q.z < best.z or q.z == best.z and absi(q.x) < absi(best.x)):
				best = q
	return best


## Beside the array, never in front of its muzzle.
static func _source_spot(cells: Array, at: Dictionary, a: Dictionary) -> Variant:
	var hot := _exhausts(cells)
	var m := _pos(cells[a.muzzle])
	var best = null
	for i in a.chain:
		for d in FLAT:
			var q: Vector3i = _pos(cells[i]) + d
			if not _free(cells, at, q) or hot.has(q) or (q.x == m.x and q.z < m.z):
				continue
			if best == null or q.z > best.z or q.z == best.z and absi(q.x) < absi(best.x):
				best = q
	return best
