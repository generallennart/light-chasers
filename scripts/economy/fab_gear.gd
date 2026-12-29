class_name FabGear
extends RefCounted
## What the fabricator's products do (specs/fabricator-room-plan.md, a trial).
##
## NEUTRONIUM PLATE: bolted by hand from inside onto one armour block, which
## then has twice its hit points until it breaks, MAX_PLATES to a ship. Seen from outside by both
## sides: a pale flat slab with a dark weld across it on every open face.
## DENSE SHELLS: rounds for cannons. Bare armour does not stop them: the shell
## leaves a hole in the block (DENSE_HOLE of its damage) and strikes what is
## behind with the rest, at most half a room (DENSE_ROOM) per shell. Shields stop them, and so does a neutronium plate.
## The gunner switches between them and normal shells (key "shells").
##
## STRANGE WARHEAD: carried into an empty strange launcher.
## STRANGE SEED: carried into a used seeder, which then works once more. (With
## the fabricator on a seeder is empty after use, else it is destroyed.)
##
## Host state on the ship: meta "plates" {module: true}, "dense" {module: n},
## "dense_on" {module: true}, "no_seed" {module: true}.
## Clients get both with the economy snapshot, late joiners too.

const PLATE := "plate"
const DENSE := "dense_shell"
const WARHEAD := "strange_warhead"
const SEED := "strange_seed"
## Hit points a plate adds, as a share of the block's own.
const PLATE_HP := 1.0
## Plates one ship carries (vision, 28 Dec): Rangers wrapped in eight fought for
## over four minutes, and a Vanguard gains nothing from more. One that breaks
## makes room for the next.
const MAX_PLATES := 4
## Share of a dense shell's damage that a bare armour block takes.
const DENSE_HOLE := 0.35
## Most a dense shell takes from one room behind armour, as a share of its full
## health (QA round 23: aimed by a person, one shell ended a whole Ranger).
const DENSE_ROOM := 0.5
const THROUGH := "THROUGH ARMOUR"
const THROUGH_SHOWN := 2.5   # s, on the room's row aboard the ship that was hit
const WARN := "Dense shells go through your armour. Shields and Neutronium plates stop them."
const WARN_GAP := 60.0
const SITS := "Normal shells: "   # the line for whoever sits down at such a gun begins so


static func register(st: Storage) -> void:
	st.register_sink(PLATE, func(s, i, n): return fit(s, i) if n >= 1.0 else 0)
	st.register_sink(WARHEAD, func(s, i, n): return _arm_launcher(s, i) if n >= 1.0 else 0)
	st.register_sink(SEED, func(s, i, n): return _arm_seeder(s, i) if n >= 1.0 else 0)
	st.register_sink(WarheadDock.ITEM, func(s, i, n): return int(Warhead.load_one(s, i)) if n >= 1.0 else 0)
	st.register_sink(DENSE, func(s, i, n): return load_dense(s, i, int(n)))


## Would part i take this thing now?
static func takes(s: Node, i: int, kind: String) -> bool:
	if s.hp[i] <= 0.0:
		return false
	if kind == PLATE:
		return Defs.family(s.types[i]) == "armor" and not plated(s, i) and plates(s) < MAX_PLATES
	if kind == DENSE:
		return Supply.ammo_kind(s.types[i]) == "shell" and dense(s, i) < int(Supply.capacity(s.types[i]))
	if kind == WARHEAD:
		return Supply.is_warhead(s.types[i]) and s.store[i] + 1.0 <= Supply.capacity(s.types[i]) + 0.001
	if kind == SEED:
		return seedless(s, i)
	if kind == WarheadDock.ITEM:
		return Warhead.fits(s, i)
	return false


# --- At the dock ------------------------------------------------------------------

## What a fabricator makes and somebody bolts on or loads by hand.
const MADE := [PLATE, DENSE, WARHEAD, SEED]


## How many of these the parts of this ship could still take, what lies in its hold counted.
static func wants(s: Node, kind: String) -> int:
	var n := 0
	for i in s.types.size():
		if takes(s, i, kind):
			n += int(Supply.capacity(s.types[i])) - dense(s, i) if kind == DENSE else 1
	if kind == PLATE:
		n = mini(n, MAX_PLATES - plates(s))
	return maxi(n - int(Storage.current.count(s, kind)), 0)


## Host, a ship at its base's dock: one with a machine leaves what it made in the
## base's store, any other takes from there what its own parts can use, but for
## miners, whose hold is for ore (the rule of the spare rounds). Before,
## a plate never left the ship it was pressed in (QA, 28 Dec). Bolting on and
## loading stay done by hand, so a ship nobody is aboard takes nothing.
## Returns {kind: how many came aboard}.
static func at_dock(s: Node, b: Node, somebody: bool) -> Dictionary:
	var st := Storage.current
	var came := {}
	var makes: bool = s.count_alive(Fabricator.PART) > 0
	for kind in MADE:
		if makes:
			var left: float = st.put(b, kind, st.count(s, kind))
			if left > 0.0:
				st.take(s, kind, left)
		elif somebody and not "mining" in s.types and st.count(b, kind) >= 1.0:
			var n: float = st.put(s, kind, minf(floorf(st.count(b, kind)), wants(s, kind)))
			if n > 0.0:
				st.take(b, kind, n)
				came[kind] = int(n)
	return came


## What lies ready for this ship in the base's store and finds no room in its hold: {kind: n}.
static func waiting(s: Node, b: Node) -> Dictionary:
	var out := {}
	if s.count_alive(Fabricator.PART) > 0 or "mining" in s.types:
		return out
	for kind in MADE:
		var n := mini(int(Storage.current.count(b, kind)), wants(s, kind))
		if n > 0:
			out[kind] = n
	return out


## The dock's lines about it: what came aboard, and what waits for want of room.
static func dock_words(came: Dictionary, waits := {}) -> PackedStringArray:
	var out := PackedStringArray()
	if not came.is_empty():
		out.append(_made_words(came) + " loaded from the base's store")
	if not waits.is_empty():
		var one: bool = waits.size() == 1 and waits.values()[0] == 1
		out.append(_made_words(waits) + (" waits" if one else " wait") + ": no room in the hold")
	return out


static func _made_words(what_n: Dictionary) -> String:
	var bits := []
	for kind in what_n:
		var what: String = Items.label(kind) + ("s" if what_n[kind] > 1 and not Items.label(kind).ends_with("s") else "")
		bits.append("%d %s" % [what_n[kind], what])
	return " and ".join(bits) if bits.size() < 3 else ", ".join(bits)


# --- The strange loads --------------------------------------------------------------

static func _arm_launcher(s: Node, i: int) -> int:
	if not takes(s, i, WARHEAD):
		return 0
	s.store[i] += 1.0
	_heard(s, i, "warhead_load", 0.0)
	return 1


## A seeder whose seed is spent.
static func seedless(s: Node, i: int) -> bool:
	return s.has_meta("no_seed") and s.get_meta("no_seed").has(i)


static func set_seedless(s: Node, i: int, on: bool) -> void:
	var all: Dictionary = s.get_meta("no_seed", {}).duplicate()
	if on:
		all[i] = true
	else:
		all.erase(i)
	s.set_meta("no_seed", all)


static func _arm_seeder(s: Node, i: int) -> int:
	if not takes(s, i, SEED):
		return 0
	set_seedless(s, i, false)
	_heard(s, i, "warhead_load", 0.0)
	return 1


## Host: to everybody aboard, from part i.
static func _heard(s: Node, i: int, snd: String, delay: float) -> void:
	if s.arena_node:
		s.arena_node.board_heard.rpc(snd, s.ship_id, s.cell_pos(i), 0, delay)


# --- Plates -----------------------------------------------------------------------

static func plated(s: Node, i: int) -> bool:
	return s.has_meta("plates") and s.get_meta("plates").has(i)


static func plates(s: Node) -> int:
	return s.get_meta("plates").size() if s.has_meta("plates") else 0


static func fit(s: Node, i: int) -> int:
	if not takes(s, i, PLATE):
		return 0
	var more: float = s.max_hp[i] * PLATE_HP
	_set_plate(s, i, true)
	s.set_module_hp.rpc(i, s.hp[i] + more)
	_heard(s, i, "plate_bolt", 0.25)   # after it left the hands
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
# They lie in a small rack at the gun, one magazine at most, beside the normal
# shells: the magazine and its pips keep their meaning. The gunner chooses what
# is fired (vision: the rarest rounds in the game are never spent unasked).

static func dense(s: Node, i: int) -> int:
	return int(s.get_meta("dense", {}).get(i, 0)) if s.has_meta("dense") else 0


## Puts up to n dense shells into gun i's rack. Returns how many it took.
static func load_dense(s: Node, i: int, n: int) -> int:
	if not takes(s, i, DENSE):
		return 0
	var k := mini(n, int(Supply.capacity(s.types[i])) - dense(s, i))
	_set_dense(s, i, dense(s, i) + k)
	return k


static func _set_dense(s: Node, i: int, n: int) -> void:
	var all: Dictionary = s.get_meta("dense", {}).duplicate()
	if n > 0:
		all[i] = n
	else:
		all.erase(i)
	s.set_meta("dense", all)
	if n <= 0:
		_set_armed(s, i, false)   # the last one is gone: normal shells again


## Is gun i set to dense shells, with one there to fire?
static func armed(s: Node, i: int) -> bool:
	return s.has_meta("dense_on") and s.get_meta("dense_on").has(i)


static func _set_armed(s: Node, i: int, on: bool) -> void:
	if on == armed(s, i):
		return
	var all: Dictionary = s.get_meta("dense_on", {}).duplicate()
	if on:
		all[i] = true
	else:
		all.erase(i)
	s.set_meta("dense_on", all)


## The gunner at `seat` switches every cannon there that has dense shells.
static func switch_seat(s: Node, seat: String) -> void:
	var guns := range(s.types.size()).filter(func(i): return s.seat_of[i] == seat and dense(s, i) > 0)
	var on := not guns.any(func(i): return armed(s, i))
	for i in guns:
		_set_armed(s, i, on)
	Warhead.switch_seat(s, seat)


## Host: a person takes the seat. Normal shells, whatever the bot had chosen
## (vision: rare rounds are never spent unasked), and the line that says so.
static func person_sits(s: Node, seat: String, peer: int, arena: Node) -> void:
	Warhead.person_sits(s, seat, peer, arena)
	var n := 0
	var was := false
	for i in s.types.size():
		if s.seat_of[i] == seat and dense(s, i) > 0:
			n += dense(s, i)
			was = was or armed(s, i)
			_set_armed(s, i, false)
	var told: Dictionary = s.get_meta("dense_told", {})
	if n > 0 and (was or not told.has([peer, seat])):
		told[[peer, seat]] = true
		s.set_meta("dense_told", told)
		arena.notify_peer(peer, SITS + "{shells} for dense, %d left" % n)


## Every peer: part i was struck behind its armour. Shown on its room's row.
static func mark_through(s: Node, i: int) -> void:
	var all: Dictionary = s.get_meta("through", {})
	all[i] = Defs.game_time()
	s.set_meta("through", all)


static func shows_through(s: Node, parts: Array) -> bool:
	var all: Dictionary = s.get_meta("through", {})
	return parts.any(func(i): return Defs.game_time() - float(all.get(i, -INF)) < THROUGH_SHOWN)


## A seat without a human: dense shells against armour, normal ones otherwise.
static func bot_choice(s: Node, seat: String, foe: Node) -> void:
	if not s.has_meta("dense"):
		return
	var armoured: bool = foe != null and range(foe.types.size()).any(func(k): return foe.hp[k] > 0.0 and Defs.family(foe.types[k]) == "armor")
	for i in s.types.size():
		if s.seat_of[i] == seat:
			_set_armed(s, i, armoured and dense(s, i) > 0)


## Host: gun i fires. True if this round is a dense one (and is then spent).
static func spend(s: Node, i: int) -> bool:
	if not armed(s, i):
		return false
	_set_dense(s, i, dense(s, i) - 1)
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


## The words on a gun's tile: what is left while dense shells are fired, else
## what the key would switch to ("" without any).
static func tile_word(s: Node, i: int) -> String:
	if Warhead.loaded(s, i):
		return Warhead.tile_word(s, i)
	var n := dense(s, i)
	if n <= 0:
		return ""
	return "DENSE  %d LEFT" % n if armed(s, i) else "%d DENSE" % n


## Draws them at the right end of a gun's tile, behind the key's cap (it works
## both ways) and, while they are fired, the dart (volley_bar.gd). Returns the
## width used.
static func draw_tile(on: Control, font: Font, r: Rect2, s: Node, i: int, ink: Color) -> float:
	var word := tile_word(s, i)
	if word == "":
		return 0.0
	var ww := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var dark := Color(0.03, 0.04, 0.07)
	var key := Keybinds.label("shells")
	var kw := maxf(20.0, font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 12.0)
	var sign_w := 32.0 if armed(s, i) else 0.0
	var x := r.end.x - ww - 8.0
	var mid := r.position.y + r.size.y * 0.5
	if ink.get_luminance() > 0.5:
		on.draw_string_outline(font, Vector2(x, r.position.y + 20), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, dark)
	on.draw_string(font, Vector2(x, r.position.y + 20), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ink)
	if armed(s, i):
		# The dart: a long point with a cross bar at its tail, as in flight.
		x -= sign_w
		on.draw_colored_polygon(PackedVector2Array([Vector2(x + 2, mid - 2.5), Vector2(x + 18, mid - 2.5), Vector2(x + 26, mid), Vector2(x + 18, mid + 2.5), Vector2(x + 2, mid + 2.5)]), ink)
		on.draw_line(Vector2(x + 5, mid - 7), Vector2(x + 5, mid + 7), ink, 3.0)
	x -= kw + 6.0
	var cap := Rect2(x, mid - 10, kw, 20)
	on.draw_rect(cap, dark)
	on.draw_rect(cap, Color.WHITE, false, 1.5)
	var lw := font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	on.draw_string(font, Vector2(x + (kw - lw) * 0.5, mid + 4.5), key, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
	return ww + kw + sign_w + 20.0


# --- Snapshot ---------------------------------------------------------------------

static func pack(s: Node) -> Array:
	var p: Dictionary = s.get_meta("plates", {})
	var d: Dictionary = s.get_meta("dense", {})
	var e: Dictionary = s.get_meta("no_seed", {})
	var w: Dictionary = s.get_meta("warhead", {})
	return [] if p.is_empty() and d.is_empty() and e.is_empty() and w.is_empty() else [p.keys(), d, s.get_meta("dense_on", {}), e, w, s.get_meta("warhead_on", {})]


static func unpack(s: Node, data: Array) -> void:
	var p: Array = data[0] if data.size() > 0 else []
	if s.has_meta("plates"):
		for i in s.get_meta("plates").keys():
			if not i in p:
				_set_plate(s, i, false)
	for i in p:
		_set_plate(s, i, true)
	if data.size() > 2:
		s.set_meta("dense", data[1])
		s.set_meta("dense_on", data[2])
		s.set_meta("no_seed", data[3])
	elif s.has_meta("dense"):
		s.remove_meta("dense")
		s.remove_meta("dense_on")
	Warhead.unpack(s, data[4] if data.size() > 5 else {}, data[5] if data.size() > 5 else {})
	if data.size() <= 3 and s.has_meta("no_seed"):
		s.remove_meta("no_seed")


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
		var face := FabArt.hull_plate(s.CELL, shaped)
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
