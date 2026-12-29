class_name Storage
extends Node
## What every ship holds (G, 2026-12-09, Q6): cargo cells that touch form one
## STORAGE (a walk-in room); each storage holds ONE kind of item. A storage of
## N cells holds N x SQUARES_PER_CELL x per_square of its kind (a "square" is
## now only a unit of volume). A kind may fill several storages. Crew carry one
## hand load of one kind (crew[peer].item = {kind, n}).
## Zones: connected groups of working cargo cells, until the builder's zone
## ids land (then cargo cells with the same zone id form one storage).
##
## Always there, economy or not (skirmish ships start stocked with ammo).
## The economy (economy.gd) adds prices, mining, docks and refining on top.
## Host-authoritative; clients get a snapshot twice a second for HUDs.
##
## Other systems plug in through sinks and sources, per item kind:
##   register_sink(kind, f)   f(ship, module, n) -> accepted   (gun ammo, batteries ...)
##   register_source(kind, f) f(ship, module, n) -> given      (a reactor's batteries ...)
##   register_source(kind, f, ready)  ready(ship, module) -> bool: can it give one now?

static var current: Storage

var arena: Node
## ship_id -> {kind: n}
var stores: Dictionary = {}
## kind -> [Callable]
var sinks: Dictionary = {}
var sources: Dictionary = {}
var source_ready: Dictionary = {}   # kind -> [Callable(ship, module) -> bool]
## Called with (ship, {kind: n}) when cargo bays are lost and items no longer fit.
var on_spill: Callable
## Client copy: ship_id -> {kind: n}
var seen: Dictionary = {}
## Where each kind lies: ship_id -> {kind: [first cell of a storage]}. Goods stay
## in their storages: given out afresh each time, one shell coming aboard took the
## rockets' big storage and threw 8 of them out (QA, 29 Dec).
var lies: Dictionary = {}
var seen_lies: Dictionary = {}

var _stocked: Dictionary = {}
var _sync := 0.0


func _init(the_arena: Node = null) -> void:
	arena = the_arena
	name = "Storage"
	current = self


func _exit_tree() -> void:
	if current == self:
		current = null


## Cargo-family parts (cargo, storage_l ...) are storage.
static func _is_cargo(ship: Node, i: int) -> bool:
	return Defs.family(ship.types[i]) == "cargo"


# --- Contents ---------------------------------------------------------------------

func store(ship_id: int) -> Dictionary:
	# Clients read the host's snapshot (HUDs, shipyard quotes); never write it.
	if not multiplayer.is_server():
		return seen.get(ship_id, {})
	if not stores.has(ship_id):
		stores[ship_id] = {}
	return stores[ship_id]


func count(ship: Node, kind: String) -> float:
	return float(store(ship.ship_id).get(kind, 0.0))


## Storage squares of the ship's working cargo bays.
func squares_total(ship: Node) -> int:
	var n := 0
	for z in zones(ship):
		n += z.squares
	return n


## Squares of the storages in use (a started storage counts whole: it holds
## nothing else).
func squares_used(ship: Node) -> int:
	var lay := _layout(ship, store(ship.ship_id))
	var n := 0
	for k in lay.taken:
		for zi in lay.taken[k]:
			n += lay.zones[zi].squares
	return n


var _zone_cache: Dictionary = {}   # ship_id -> [frame, zones]

## The ship's storages: [{cells: [Vector3i], modules: [int], squares: int}],
## biggest first. Cargo cells that share a face join one storage.
func zones(ship: Node) -> Array:
	# Perf: zones change only when a part dies/returns or rooms are redrawn.
	var frame: int = (ship.alive_sig() ^ (hash(ship.zone_of) * 7)) if ship.has_method("alive_sig") else Engine.get_physics_frames()
	var c = _zone_cache.get(ship.ship_id)
	if c != null and c[0] == frame:
		return c[1]
	var out := []
	if ship.has_method("storage_zones"):
		# The builder's rooms (zone ids on cargo cells); other cargo-family
		# parts (big holds) are a room each.
		var listed := {}
		for z in ship.storage_zones():
			if z.cells.is_empty() or ship.zone_of.size() <= z.cells[0] or str(ship.zone_of[z.cells[0]]) == "":
				continue   # unzoned cargo: grouped per deck below
			var cells := []
			var mods := []
			for i in z.cells:
				listed[i] = true
				if ship.hp[i] > 0.0:
					mods.append(i)
					cells.append_array(ship.cells_of(i))
			if not mods.is_empty():
				out.append({"cells": cells, "modules": mods, "squares": cells.size() * Items.SQUARES_PER_CELL})
		_group_unzoned(ship, listed, out)
		out.sort_custom(func(a, b): return a.squares > b.squares)
		_zone_cache[ship.ship_id] = [frame, out]
		return out
	_group_unzoned(ship, {}, out)
	out.sort_custom(func(a, b): return a.squares > b.squares)
	_zone_cache[ship.ship_id] = [frame, out]
	return out


## Cargo cells without a room id: cells touching on the same deck form one
## room (a deck above is another room, as the builder paints them).
func _group_unzoned(ship: Node, skip: Dictionary, out: Array) -> void:
	var owner := {}
	for i in ship.types.size():
		if _is_cargo(ship, i) and ship.hp[i] > 0.0 and not skip.has(i):
			for cell in ship.cells_of(i):
				owner[cell] = i
	var seen_c := {}
	for start in owner:
		if seen_c.has(start):
			continue
		var cells := []
		var mods := []
		var todo := [start]
		seen_c[start] = true
		while not todo.is_empty():
			var cur: Vector3i = todo.pop_back()
			cells.append(cur)
			if not owner[cur] in mods:
				mods.append(owner[cur])
			for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
				var nb: Vector3i = cur + d
				if owner.has(nb) and not seen_c.has(nb):
					seen_c[nb] = true
					todo.append(nb)
		out.append({"cells": cells, "modules": mods, "squares": cells.size() * Items.SQUARES_PER_CELL})


## Which storages each kind fills. {zones, taken: {kind: [zone]}, free: [zone],
## short: {kind: n that fits nowhere}}.
func _layout(ship: Node, st: Dictionary) -> Dictionary:
	var id: int = ship.ship_id
	var host: bool = multiplayer.is_server()
	var lay := lay_out(zones(ship), st, (lies if host else seen_lies).get(id, {}))
	if host and is_same(st, stores.get(id)):   # not for what somebody only asks about
		var at := {}
		for kind in lay.taken:
			at[kind] = lay.taken[kind].map(func(zi): return lay.zones[zi].cells[0])
		lies[id] = at
	return lay


## zs: storages, biggest first; lay_in: where each kind lies now. A kind takes from
## its own storages and the empty ones, never another kind's: whatever comes aboard,
## nothing that lies there loses its place. Of those it takes the smallest that
## holds it, or else the biggest and the smallest for the rest.
static func lay_out(zs: Array, st: Dictionary, lay_in := {}) -> Dictionary:
	var kinds: Array = Items.ORDER.filter(func(k): return st.get(k, 0.0) > 0.0001)
	var own := {}   # zone -> kind
	for zi in zs.size() if not lay_in.is_empty() else 0:
		for kind in kinds:
			if lay_in.has(kind) and lay_in[kind].any(func(c): return c in zs[zi].cells):
				own[zi] = kind
				break
	var need := {}
	for kind in kinds:
		need[kind] = Items.squares_for(kind, st[kind])
	# Those with a place first, then the new ones, the biggest load first.
	var first: Array = kinds.filter(func(k): return k in own.values())
	var rest: Array = kinds.filter(func(k): return not k in first)
	rest.sort_custom(func(a, b): return need[a] > need[b] or need[a] == need[b] and Items.ORDER.find(a) < Items.ORDER.find(b))
	var taken := {}
	var short := {}
	for kind in kinds:   # (the order others read them in)
		taken[kind] = []
	for kind in first + rest:
		var from: Array = range(zs.size()).filter(func(zi): return own.get(zi, kind) == kind)   # biggest first
		var left: int = need[kind]
		while left > 0 and not from.is_empty():
			var pick := 0
			for k in from.size():
				if zs[from[k]].squares >= left:
					pick = k   # the last one that still holds it
			var zi: int = from.pop_at(pick)
			taken[kind].append(zi)
			left -= zs[zi].squares
		for zi in from:
			own.erase(zi)
		for zi in taken[kind]:
			own[zi] = kind
		if left > 0:
			short[kind] = st[kind] - (need[kind] - left) * Items.per_square(kind)
	return {"zones": zs, "taken": taken, "free": range(zs.size()).filter(func(zi): return not own.has(zi)), "short": short}


## Squares of each storage that is empty or holds one of these kinds, biggest
## first: what they could share if they gave way to each other.
func zones_for(ship: Node, kinds: Array) -> Array:
	var lay := _layout(ship, store(ship.ship_id))
	var list: Array = lay.free.duplicate()
	for k in kinds:
		list.append_array(lay.taken.get(k, []))
	var out: Array = list.map(func(zi): return lay.zones[zi].squares)
	out.sort()
	out.reverse()
	return out


## Empty storages a base holds back from `kind` (see room_for).
func _base_keeps(ship: Node, kind: String, lay: Dictionary) -> int:
	if kind == "core" or lay.zones.size() < 4 or not "dock" in ship.types or not Outpost.is_base(ship):
		return 0
	var n := 0
	for m in EconDefs.SLICE:
		if m != kind and not lay.taken.has(m):
			n += 1
	return n


## How much is held, in squares (fractional: 1.5 = one and a half squares).
func fill(ship: Node) -> float:
	var f := 0.0
	var st := store(ship.ship_id)
	for k in st:
		f += st[k] / Items.per_square(k)
	return f


## How many more of a kind fit: the rest of the storages it already fills
## plus every empty storage. A base keeps an empty storage each for Ferrite and
## Volatiles: one material filling every room would end all printing for good.
## `contents`: what a client sees in it (view()); the host leaves it out.
func room_for(ship: Node, kind: String, contents := {}, refining := false) -> float:
	var st: Dictionary = contents if not contents.is_empty() else store(ship.ship_id)
	var lay := _layout(ship, st)
	var cap := Items.per_square(kind)
	var have: float = st.get(kind, 0.0)
	var sq := 0
	for zi in lay.taken.get(kind, []):
		sq += lay.zones[zi].squares
	var kept := _base_keeps(ship, kind, lay)
	for zi in lay.free.slice(0, maxi(0, lay.free.size() - kept)):   # keeps the smallest
		sq += lay.zones[zi].squares
	var n := maxf(0.0, sq * cap - have)
	if n > 0.0 and not refining and lay.zones.size() >= 4 and "refinery" in ship.types and Outpost.is_base(ship):
		return minf(n, _refinery_leaves(ship, kind, st, lay))
	return n


## How much of `kind` a refining base takes so that all its ore can still be refined.
## A storage holds one kind, and ore needs four times the space of what comes out of it:
## with ore in the last empty storage its output had nowhere to go, so nothing refined and
## nothing unloaded for good (29 Dec: two matches for two stood still from minute 10 and 14).
func _refinery_leaves(ship: Node, kind: String, st: Dictionary, lay: Dictionary) -> float:
	var ore := Items.is_ore(kind)
	var m := Items.material(kind)
	if not m in EconDefs.SLICE:   # shells, fuel, rare matter: only the storages nobody waits for
		m = ""
	var waits: Dictionary = ship.get_meta("refine_buf", {})
	var open := {}   # material -> what its own storages still take, less the ore that waits for it
	for q in EconDefs.SLICE:
		var sq := 0
		for zi in lay.taken.get(q, []):
			sq += lay.zones[zi].squares
		open[q] = sq * Items.per_square(q) - st.get(q, 0.0) - st.get(Items.ore(q), 0.0) - waits.get(q, 0.0)
	var free: Array = lay.free.duplicate()   # biggest first
	for q in EconDefs.SLICE:   # the other material's ore, or its first unit: from the smallest
		var lacks: float = -open[q] if lay.taken.has(q) else maxf(1.0, -open[q])
		while q != m and lacks > 0.001 and not free.is_empty():
			lacks -= lay.zones[free.pop_back()].squares * Items.per_square(q)
	var size := func(zis: Array, of: String) -> float:
		return zis.reduce(func(a, zi): return a + lay.zones[zi].squares, 0) * Items.per_square(of)
	if not ore or m == "":
		return maxf(0.0, size.call(free, kind) + (open[m] if m != "" else size.call(lay.taken.get(kind, []), kind) - st.get(kind, 0.0)))
	var best := 0.0
	for k in free.size() + 1:   # k more storages for the ore, the rest for what comes out of it
		var goes_in: float = size.call(lay.taken.get(kind, []) + free.slice(0, k), kind) - st.get(kind, 0.0)
		best = maxf(best, minf(goes_in, open[m] + size.call(free.slice(k), m)))
	return best


## Adds up to n; returns how many went in. `refining`: it comes out of the refinery.
func put(ship: Node, kind: String, n: float, refining := false) -> float:
	if not Items.KINDS.has(kind):
		return 0.0   # not a storable item (an extinguisher goes back to its cabinet)
	var got := minf(n, room_for(ship, kind, {}, refining))
	if got <= 0.0:
		return 0.0
	var st := store(ship.ship_id)
	st[kind] = st.get(kind, 0.0) + got
	return got


## Removes up to n; returns how many came out.
func take(ship: Node, kind: String, n: float) -> float:
	var st := store(ship.ship_id)
	var got: float = minf(n, st.get(kind, 0.0))
	if got <= 0.0:
		return 0.0
	st[kind] -= got
	if st[kind] <= 0.0001:
		st.erase(kind)
	return got


## Square by square, for HUDs and visuals: [{module, cell, kind, n, cap}].
## Each storage shows its one kind, filled cell by cell.
func squares(ship: Node, contents := {}) -> Array:
	var st: Dictionary = contents if not contents.is_empty() else store(ship.ship_id)
	var lay := _layout(ship, st)
	var slots := []
	var kind_of := {}
	for k in lay.taken:
		for zi in lay.taken[k]:
			kind_of[zi] = k
	var left := {}
	for k in st:
		left[k] = float(st[k])
	for zi in lay.zones.size():
		var z: Dictionary = lay.zones[zi]
		var kind: String = kind_of.get(zi, "")
		for c in z.cells:
			var mod: int = ship.cell_owner.get(c, z.modules[0]) if "cell_owner" in ship else z.modules[0]
			for k in Items.SQUARES_PER_CELL:
				var slot := {"module": mod, "cell": c, "kind": "", "n": 0.0, "cap": 0.0, "zone": zi}
				if kind != "" and left.get(kind, 0.0) > 0.0001:
					var cap := Items.per_square(kind)
					slot.kind = kind
					slot.n = minf(left[kind], cap)
					slot.cap = cap
					left[kind] -= slot.n
				slots.append(slot)
	return slots


## The kinds in a cargo part's squares (first one first).
func kinds_at(ship: Node, module: int) -> Array:
	var out := []
	for sq in squares(ship):
		if sq.module == module and sq.kind != "" and not sq.kind in out:
			out.append(sq.kind)
	return out


# --- Hands --------------------------------------------------------------------------

func register_sink(kind: String, f: Callable) -> void:
	if not sinks.has(kind):
		sinks[kind] = []
	sinks[kind].append(f)


func register_source(kind: String, f: Callable, ready := Callable()) -> void:
	if not sources.has(kind):
		sources[kind] = []
	sources[kind].append(f)
	if ready.is_valid():
		if not source_ready.has(kind):
			source_ready[kind] = []
		source_ready[kind].append(ready)


## Hands hold one kind of thing: batteries (carry = count) or an item.
func _hands_free(peer: int) -> bool:
	var c = arena.crew.get(peer) if arena else null
	return c != null and c.get("carry", 0) == 0 and c.get("item", {}).is_empty()


## Room left in the arms for more of `kind` (Defs.CARRY_LOADS hand loads of
## one kind; crew thread). 0 when holding something else.
func _arm_room(peer: int, kind: String) -> float:
	var c = arena.crew.get(peer) if arena else null
	if c == null or c.get("carry", 0) > 0:
		return 0.0
	var it: Dictionary = c.get("item", {})
	var cap := Items.per_hand(kind) * Skill.arms(c)
	if it.is_empty():
		return cap
	if it.get("kind", "") != kind:
		return 0.0
	return maxf(0.0, cap - float(it.get("n", 0.0)))


func item_of(peer: int) -> Dictionary:
	var c = arena.crew.get(peer) if arena else null
	if c == null:
		return {}
	return c.get("item", {})


func _set_item(peer: int, item: Dictionary) -> void:
	arena.crew[peer]["item"] = item
	if arena.has_method("_sync_crew"):
		arena._sync_crew.rpc(arena.crew)


## Can this crew member take `kind` here (arms not full of it / of
## something else)?
func can_take_more(peer: int, kind: String) -> bool:
	return kind != "" and _arm_room(peer, kind) >= minf(1.0, Items.per_hand(kind)) - 0.0001


## What a crew member could take from this part (kind, or "").
func can_pick_up(ship: Node, module: int) -> String:
	if module < 0 or module >= ship.types.size() or ship.hp[module] <= 0.0:
		return ""
	if _is_cargo(ship, module):
		var ks := kinds_at(ship, module)
		return ks[0] if not ks.is_empty() else ""
	for kind in source_ready:
		for f in source_ready[kind]:
			if bool(f.call(ship, module)):
				return kind
	return ""


## Takes one hand load from a storage square or a source. Host only.
## One hand load per call, added to what is already in the arms (same kind,
## up to Defs.CARRY_LOADS loads).
func pick_up(peer: int, ship: Node, module: int) -> bool:
	if module < 0 or module >= ship.types.size() or ship.hp[module] <= 0.0:
		return false
	var have: float = float(item_of(peer).get("n", 0.0))
	if _is_cargo(ship, module):
		var ks := kinds_at(ship, module)
		if ks.is_empty():
			return false
		var kind: String = ks[0]
		var want := minf(Items.per_hand(kind), _arm_room(peer, kind))
		if want <= 0.0:
			return false
		var got := take(ship, kind, want)
		if got <= 0.0:
			return false
		_set_item(peer, {"kind": kind, "n": have + got, "at": true})   # "at": still beside the hold (stepped_away)
		return true
	for kind in sources:
		var want := minf(Items.per_hand(kind), _arm_room(peer, kind))
		if want <= 0.0:
			continue
		for f in sources[kind]:
			var given = f.call(ship, module, want)
			if given is float or given is int:
				if float(given) > 0.0:
					_set_item(peer, {"kind": kind, "n": have + float(given)})
					return true
	return false


## Host, every tick: who took a load out of a hold and walked off may put it
## back into one. Until then the key only takes more (Interior.use_action).
func stepped_away() -> void:
	for p in arena.crew:
		var it: Dictionary = arena.crew[p].get("item", {})
		if not it.has("at"):
			continue
		var s = arena.ships.get(arena.crew[p].walk)
		var at = arena.avatar_pos.get(p)
		if s == null or at == null or not range(s.types.size()).any(func(i): return _is_cargo(s, i) and ShipInterior.in_reach(s, at[1], i)):
			it = it.duplicate()
			it.erase("at")
			_set_item(p, it)


## Whether the load in hand has somewhere to go at this part.
func can_put_down(peer: int, ship: Node, module: int) -> bool:
	var it := item_of(peer)
	if it.is_empty() or not Items.KINDS.has(it.kind) or module < 0 or module >= ship.types.size() or ship.hp[module] <= 0.0:
		return false
	if _is_cargo(ship, module):
		return room_for(ship, it.kind) > 0.0
	return sinks.has(it.kind)


## Puts the load into a storage square (empty or same kind) or a sink. What
## does not fit stays in hand. Host only.
func put_down(peer: int, ship: Node, module: int) -> bool:
	var it := item_of(peer)
	if it.is_empty() or not Items.KINDS.has(it.kind) or module < 0 or module >= ship.types.size() or ship.hp[module] <= 0.0:
		return false
	var moved := 0.0
	if _is_cargo(ship, module):
		moved = put(ship, it.kind, it.n)
	else:
		for f in sinks.get(it.kind, []):
			moved = float(f.call(ship, module, it.n))
			if moved > 0.0:
				break
	if moved <= 0.0:
		return false
	var left: float = it.n - moved
	_set_item(peer, {} if left <= 0.0001 else {"kind": it.kind, "n": left})
	return true


## Hands are emptied when a crew member dies; the load is lost.
func drop_hands(peer: int) -> void:
	if arena and arena.crew.has(peer) and Items.KINDS.has(item_of(peer).get("kind", "")):
		arena.crew[peer]["item"] = {}


func item_label(peer: int) -> String:
	var it := item_of(peer)
	if it.is_empty() or not Items.KINDS.has(it.kind):
		return ""
	var n := roundi(it.n)
	if it.kind == FabGear.PLATE:
		return "CARRYING %s: bolt %s to ARMOUR at the front, where you get hit first" % (["a Neutronium plate", "it"] if n < 2 else ["%d Neutronium plates" % n, "them"])
	return "CARRYING %d %s: put it in a storage square or the part that uses it" % [n, Items.label(it.kind)]


# --- Skirmish stock ---------------------------------------------------------------

## Seconds of steady fire a ship's magazines and hold carry at the start, and
## the least a gun gets in the hold (vision 23 Dec: a Vanguard's guns fell
## silent after 9 shells and 4 missiles; 23 Dec evening: 180 to 240 s, a
## frigate at a base ran dry before the vault gave).
const STOCK_SECS := 240.0
const STOCK_SQUARES := 4


## Rounds the hold needs so every gun of this ammo kind can fire for STOCK_SECS.
static func stock_need(ship: Node, kind: String) -> int:
	var n := 0
	for i in ship.types.size():
		if Supply.ammo_kind(ship.types[i]) != kind or ship.ghost[i]:
			continue
		var w: Dictionary = Defs.WEAPONS[Defs.MODULES[ship.types[i]].weapon]
		var rounds := ceili(STOCK_SECS / float(w.charge)) - int(Supply.capacity(ship.types[i]))
		n += maxi(rounds, STOCK_SQUARES * Items.per_square(kind))
	return n


## Without the economy ships start with rounds in storage for every shell and
## missile gun, as room allows. A hold too small for both is split so that the
## worse supplied kind gets as much as possible (a storage holds one kind).
func stock_default(ship: Node) -> void:
	_stocked[ship.ship_id] = true
	var want := stock_targets(ship)
	for kind in want:
		put(ship, kind, want[kind])


## Seconds until the first gun of this kind has emptied its magazine.
static func runs_dry(ship: Node, kind: String) -> float:
	var t := INF
	for i in ship.types.size():
		if Supply.ammo_kind(ship.types[i]) == kind and not ship.ghost[i]:
			t = minf(t, Supply.capacity(ship.types[i]) * float(Defs.WEAPONS[Defs.MODULES[ship.types[i]].weapon].charge))
	return t


## Rooms of n that spare rounds may take in a match with cargo: half of them,
## and always one left free (G: a room holds one kind; vision 23 Dec).
static func round_rooms(n: int) -> int:
	return mini(ceili(n / 2.0), n - 1) if n > 1 else 0


## What a dock loads, {"shell": n, "rocket": n}: one kind per room, the kind
## whose guns run dry first gets the first room. A one-room ship gets none.
func dock_targets(ship: Node) -> Dictionary:
	var zs := zones(ship)
	var may := round_rooms(zs.size())
	var need := {}
	for kind in ["shell", "rocket"]:
		var n := stock_need(ship, kind)
		if n > 0:
			need[kind] = n
	if may == 0 or need.is_empty():
		return {}
	var kinds: Array = need.keys()
	kinds.sort_custom(func(a, b): return runs_dry(ship, a) < runs_dry(ship, b))
	var rooms := {}
	for r in may:
		# First a room for each kind, then more for the one furthest from enough.
		var pick := ""
		var least := 1.0
		for kind in kinds:
			var got: float = rooms.get(kind, 0) * int(zs[r].squares) * Items.per_square(kind) / float(need[kind])
			if got < least:
				least = got
				pick = kind
		if pick == "":
			break
		rooms[pick] = rooms.get(pick, 0) + 1
	# Rooms fill in the order of Items.ORDER: shells take the first ones.
	var out := {}
	var at := 0
	for kind in ["shell", "rocket"]:
		if not rooms.has(kind):
			continue
		var sq := 0
		for k in rooms[kind]:
			sq += int(zs[at].squares)
			at += 1
		out[kind] = float(mini(sq * Items.per_square(kind), need[kind]))
	return out


## The spare rounds a ship starts a skirmish with (no cargo there, so the
## whole hold may be used): {"shell": n, "rocket": n}.
func stock_targets(ship: Node) -> Dictionary:
	var shells := stock_need(ship, "shell")
	var rockets := stock_need(ship, "rocket")
	var squares := squares_total(ship)
	var out := {}
	if shells > 0 and rockets > 0:
		var best := -1.0
		var best_shells := 0.0
		var best_rockets := 0.0
		var total := float(squares * Items.per_square("shell"))
		var sq := 0
		for z in zones(ship):
			sq += int(z.squares)
			var n := minf(minf(sq * Items.per_square("shell"), total), shells)
			var left := (total / Items.per_square("shell") - sq) * Items.per_square("rocket")
			var worst := minf(n / shells, minf(left, rockets) / rockets)
			if worst > best:
				best = worst
				best_shells = n
				best_rockets = minf(left, rockets)
		out = {"shell": best_shells, "rocket": best_rockets}
	elif shells > 0:
		out = {"shell": minf(squares * Items.per_square("shell"), shells)}
	elif rockets > 0:
		out = {"rocket": minf(squares * Items.per_square("rocket"), rockets)}
	return out


# --- Ticking ------------------------------------------------------------------------

func step(delta: float) -> void:
	stepped_away()
	for id in stores.keys():
		if not arena.ships.has(id):
			stores.erase(id)
			lies.erase(id)
			_stocked.erase(id)
	var econ_on: bool = arena.get("economy") != null
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive:
			continue
		if not econ_on and not _stocked.has(id):
			stock_default(s)
		_spill_over(s)
	_sync += delta
	if _sync >= 0.5:
		_sync = 0.0
		if multiplayer.get_peers().size() > 0:
			receive.rpc(stores, lies)
		else:
			seen = stores


## A cargo bay was lost: what no longer fits leaves the ship.
func _spill_over(s: Node) -> void:
	var st := store(s.ship_id)
	var short: Dictionary = _layout(s, st).short
	if short.is_empty():
		return
	var lost := {}
	for kind in short:
		var got := take(s, kind, short[kind])
		if got > 0.0:
			lost[kind] = got
	if on_spill.is_valid() and not lost.is_empty():
		on_spill.call(s, lost)


@rpc("authority", "call_remote", "unreliable_ordered")
func receive(data: Dictionary, where: Dictionary) -> void:
	seen = data
	seen_lies = where


## What a ship holds as this machine knows it (host: live, client: snapshot).
func view(ship_id: int) -> Dictionary:
	if multiplayer.is_server():
		return stores.get(ship_id, {})
	return seen.get(ship_id, {})
