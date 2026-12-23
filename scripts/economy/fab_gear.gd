class_name FabGear
extends RefCounted
## What the fabricator's products do (specs/fabricator-room-plan.md, a trial).
##
## NEUTRONIUM PLATE: bolted by hand from inside onto one armour block, which
## then has twice its hit points until it breaks. Seen from outside by both
## sides: a pale hexagon with a dark seam on every open face.
## DENSE SHELLS: rounds for cannons. Bare armour does not stop them: the shell
## leaves a hole in the block (DENSE_HOLE of its damage) and strikes what is
## behind with all of it. Shields stop them, and so does a neutronium plate.
## A gun fires its dense rounds first, then normal shells again.
##
## Host state on the ship: meta "plates" {module: true}, "dense" {module: n}.
## Clients get both with the economy snapshot, late joiners too.

const PLATE := "plate"
const DENSE := "dense_shell"
## Hit points a plate adds, as a share of the block's own.
const PLATE_HP := 1.0
## Share of a dense shell's damage that a bare armour block takes.
const DENSE_HOLE := 0.35
const WARN := "DENSE SHELLS go through your ARMOUR: shields and Neutronium plates stop them"
const WARN_GAP := 60.0


static func register(st: Storage) -> void:
	st.register_sink(PLATE, func(s, i, n): return fit(s, i) if n >= 1.0 else 0)
	st.register_sink(DENSE, func(s, i, n): return load_dense(s, i, int(n)))


## Would part i take this thing now?
static func takes(s: Node, i: int, kind: String) -> bool:
	if s.hp[i] <= 0.0:
		return false
	if kind == PLATE:
		return Defs.family(s.types[i]) == "armor" and not plated(s, i)
	if kind == DENSE:
		return Supply.ammo_kind(s.types[i]) == "shell" and dense(s, i) < int(Supply.capacity(s.types[i]))
	return false


# --- Plates -----------------------------------------------------------------------

static func plated(s: Node, i: int) -> bool:
	return s.has_meta("plates") and s.get_meta("plates").has(i)


static func fit(s: Node, i: int) -> int:
	if not takes(s, i, PLATE):
		return 0
	var more: float = s.max_hp[i] * PLATE_HP
	_set_plate(s, i, true)
	s.set_module_hp.rpc(i, s.hp[i] + more)
	return 1


static func _set_plate(s: Node, i: int, on: bool) -> void:
	var all: Dictionary = s.get_meta("plates", {}).duplicate()
	if on == all.has(i):
		return
	if on:
		all[i] = true
		s.max_hp[i] *= 1.0 + PLATE_HP
	else:
		all.erase(i)
		s.max_hp[i] /= 1.0 + PLATE_HP
	s.set_meta("plates", all)


## Host, every economy base step: a block that broke has lost its plate.
static func step(s: Node) -> void:
	if not s.has_meta("plates"):
		return
	for i in s.get_meta("plates").keys():
		if s.hp[i] <= 0.0:
			_set_plate(s, i, false)


# --- Dense shells -----------------------------------------------------------------

static func dense(s: Node, i: int) -> int:
	return int(s.get_meta("dense", {}).get(i, 0)) if s.has_meta("dense") else 0


## Normal shells that no longer fit in the magazine go back to the hold.
static func load_dense(s: Node, i: int, n: int) -> int:
	if not takes(s, i, DENSE):
		return 0
	var cap := int(Supply.capacity(s.types[i]))
	var k := mini(n, cap - dense(s, i))
	_set_dense(s, i, dense(s, i) + k)
	var total: float = s.store[i] + k
	if total > cap and Storage.current:
		Storage.current.put(s, "shell", floorf(total - cap))
	s.store[i] = minf(cap, total)
	return k


static func _set_dense(s: Node, i: int, n: int) -> void:
	var all: Dictionary = s.get_meta("dense", {}).duplicate()
	if n > 0:
		all[i] = n
	else:
		all.erase(i)
	s.set_meta("dense", all)


## Host: gun i fires. True if this round is a dense one (and is then spent).
static func spend(s: Node, i: int) -> bool:
	var n := dense(s, i)
	if n <= 0:
		return false
	_set_dense(s, i, n - 1)
	return true


## Host: a dense shell went through armour. Everybody aboard is told what it
## was, once per fight, or a broken room behind whole armour looks like a fault.
static func warn(s: Node, arena: Node) -> void:
	if arena._time - float(s.get_meta("dense_warned", -INF)) < WARN_GAP:
		return
	s.set_meta("dense_warned", arena._time)
	for peer in arena.crew:
		var c: Dictionary = arena.crew[peer]
		if s.ship_id in [int(c.get("ship", 0)), int(c.get("walk", 0))]:
			arena.notify_peer(peer, WARN)


## The words on a gun's tile: "3 DENSE", or "".
static func tile_word(s: Node, i: int) -> String:
	var n := dense(s, i)
	return "%d DENSE" % n if n > 0 else ""


# --- Snapshot ---------------------------------------------------------------------

static func pack(s: Node) -> Array:
	var p: Dictionary = s.get_meta("plates", {})
	var d: Dictionary = s.get_meta("dense", {})
	return [] if p.is_empty() and d.is_empty() else [p.keys(), d]


static func unpack(s: Node, data: Array) -> void:
	var p: Array = data[0] if data.size() > 0 else []
	if s.has_meta("plates"):
		for i in s.get_meta("plates").keys():
			if not i in p:
				_set_plate(s, i, false)
	for i in p:
		_set_plate(s, i, true)
	if data.size() > 1:
		s.set_meta("dense", data[1])
	elif s.has_meta("dense"):
		s.remove_meta("dense")


# --- Looks ------------------------------------------------------------------------

## Every peer with a window: the plates on this ship's hull.
static func show(s: Node) -> void:
	if not s.has_meta("plates") or s._meshes.is_empty():
		return
	for i in s.types.size():
		var holder: Node3D = s._meshes[i]
		var has := holder.has_node("FabPlate")
		if plated(s, i) == has:
			continue
		if has:
			var old := holder.get_node("FabPlate")
			holder.remove_child(old)
			old.queue_free()
			continue
		var n := _plate_node(s, i)
		n.name = "FabPlate"
		holder.add_child(n)
		s._set_layers(n, Clarity.LAYER_OUTSIDE if s._cutaway != -999 else 1)


static func _plate_node(s: Node, i: int) -> Node3D:
	var root := Node3D.new()
	var shaped: bool = Defs.MODULES[s.types[i]].has("shape")
	for d in Doorways.SIX:
		var open := true
		for c: Vector3i in s.cells_of(i):
			open = open and not s.cell_owner.has(c + d)
		# Wedges and noses slope: only their flat top and bottom take a plate.
		if not open or (shaped and d.y == 0):
			continue
		var face := FabArt.hull_plate(s.CELL)
		face.position = Vector3(d) * s.CELL * 0.5
		# The plate is built facing up (+y): turn it to the open side.
		var up := Vector3(d)
		if up.y < -0.5:
			face.basis = Basis(Vector3.RIGHT, PI)
		elif absf(up.y) < 0.5:
			face.basis = Basis(up.cross(Vector3.UP).normalized(), up, Vector3.UP).orthonormalized()
			if face.basis.determinant() < 0.0:
				face.basis.x = -face.basis.x
		root.add_child(face)
	return root
