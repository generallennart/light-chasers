class_name DesignLib
## Every ship design the game knows: the presets in designs.gd plus the
## ones players saved in the ship builder (user://designs/*.json).
##
## A design is {"name", "class", "note", "cells": [[type, x, y, z, seat, facing, rot, ghost], ...]},
## one entry per PART. x, y, z is the part's anchor cell (its lowest corner);
## parts bigger than one cell (Defs.MODULES[type].size) cover more cells.
## Cells are 3 m (CELL_M). -Z is the front, +Y is up, y is the deck
## (deck 0 = main deck; every non-armour cell is walkable, stacked cells get
## ladders). seat says who fires a weapon: "helm" (pilot) or "gun1".."gun4".
## facing (shields): "front", "back", "left", "right", "" = outward.
## rot 1 turns the footprint 90 degrees (x and z swap). ghost true = a
## planned part that is not built yet: it spawns as an empty frame the crew
## can build with R (repair), and does not count toward the ship's health.

const SAVE_DIR := "user://designs"


## The one name of a deck, in the builder and aboard (vision, 29 Dec): the crew
## deck is cell row 0. It is a name, so in capitals also inside a sentence.
static func deck_name(y: int) -> String:
	return "CREW DECK" if y == 0 else "DECK %+d" % y


## Where saved designs live: SAVE_DIR, or --designs-dir=PATH (dev: two game
## instances on one machine with their own saved ships, LAN guard tests).
static func save_dir() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--designs-dir="):
			return a.trim_prefix("--designs-dir=")
	return SAVE_DIR
const CODE_PREFIX := "LC1:"
## Metres per grid cell (Unit.CELL).
const CELL_M := Unit.CELL
const SEAT_ORDER := ["helm", "gun1", "gun2", "gun3", "gun4", "control"]
const SEAT_NAMES := {"helm": "PILOT", "gun1": "GUNNER 1", "gun2": "GUNNER 2", "gun3": "GUNNER 3", "gun4": "GUNNER 4", "control": "CONTROL ROOM"}
const FACINGS := ["", "front", "right", "back", "left"]
const FACING_DIRS := {"front": Vector3(0, 0, -1), "back": Vector3(0, 0, 1), "left": Vector3(-1, 0, 0), "right": Vector3(1, 0, 0),
	"up": Vector3(0, 1, 0), "down": Vector3(0, -1, 0)}
## Weapons may also face up and down (weapons thread, S/M/L guns).
const WEAPON_FACINGS := ["", "front", "right", "back", "left", "up", "down"]
const WEAPONS := ["laser", "cannon", "rocket", "laser_lite", "laser_rapid", "laser_m", "laser_l", "cannon_lite", "cannon_m",
	"cannon_l", "rocket_lite", "rocket_m", "rocket_l", "ion", "emp", "stunner", "halberd", "aperture", "tractor",
	"firebomb", "breachbomb", "probe", "probe2", "strange_launcher", "hook"]


## A part a crew seat fires: listed above or any Defs entry with "weapon".
static func is_weapon(t: String) -> bool:
	return t in WEAPONS or Defs.MODULES.get(t, {}).has("weapon")


## Does this gun get wilder with the size of the ship when the pilot fires it?
static func scatters(t: String) -> bool:
	if not is_weapon(t):
		return false
	var w: Dictionary = Defs.WEAPONS.get(Defs.MODULES[t].get("weapon", ""), {})
	return w.get("kind", "") == "" and not w.has("homing") and not w.has("straight")


## Out of the prototype: in LATER_PARTS or marked "hidden" in Defs.
static func is_later(t: String) -> bool:
	if t == Fabricator.PART:
		return not Fabricator.on()
	return t in LATER_PARTS or Defs.MODULES.get(t, {}).get("hidden", false)

## Value from the design bible (recipe in materials). Control costs live in
## Defs.MODULES ("cp"); the "cp" here is only the bible's reference number.
const BIBLE := {
	"hull": {"value": 4, "cp": 0}, "armor": {"value": 10, "cp": 0}, "spikes": {"value": 20, "cp": 0},
	"helm": {"value": 60, "cp": 0}, "bridge": {"value": 150, "cp": 0}, "command": {"value": 390, "cp": 0},
	"reactor": {"value": 80, "cp": 0},
	"thruster": {"value": 20, "cp": 0}, "shield": {"value": 80, "cp": 2},
	"reactor_l": {"value": 240, "cp": 0}, "thruster_l": {"value": 60, "cp": 0}, "shield_l": {"value": 240, "cp": 5},
	"core_s": {"value": 40, "cp": 0}, "thruster_s": {"value": 18, "cp": 0}, "wedge": {"value": 5, "cp": 0}, "nose": {"value": 5, "cp": 0},
	"storage_l": {"value": 45, "cp": 0},
	"laser": {"value": 60, "cp": 3}, "cannon": {"value": 45, "cp": 4}, "rocket": {"value": 45, "cp": 5},
	"pd": {"value": 30, "cp": 1}, "pd_l": {"value": 85, "cp": 3},
	"laser_lite": {"value": 45, "cp": 2}, "laser_rapid": {"value": 75, "cp": 3},
	"teleporter": {"value": 150, "cp": 3}, "teleporter_l": {"value": 320, "cp": 5}, "dock_spike": {"value": 90, "cp": 2}, "laser_m": {"value": 138, "cp": 5}, "laser_heavy": {"value": 180, "cp": 5}, "laser_base": {"value": 138, "cp": 5}, "laser_l": {"value": 330, "cp": 8},
	"cannon_lite": {"value": 32, "cp": 3}, "cannon_m": {"value": 104, "cp": 6}, "cannon_l": {"value": 248, "cp": 10},
	"rocket_lite": {"value": 32, "cp": 3}, "rocket_m": {"value": 104, "cp": 6}, "rocket_l": {"value": 248, "cp": 10},
	"pod": {"value": 55, "cp": 2},
	"o2": {"value": 35, "cp": 0}, "extinguisher": {"value": 5, "cp": 0}, "hatch": {"value": 10, "cp": 0},
	"medbay": {"value": 50, "cp": 0}, "medbay_s": {"value": 30, "cp": 0}, "booster_s": {"value": 30, "cp": 0}, "booster": {"value": 70, "cp": 0}, "vault": {"value": 450, "cp": 0},
	"mining": {"value": 50, "cp": 1}, "cargo": {"value": 15, "cp": 0}, "collector": {"value": 45, "cp": 1}, "scanner": {"value": 50, "cp": 2}, "control": {"value": 60, "cp": 2}, "control_l": {"value": 160, "cp": 4}, "deep_scanner": {"value": 90, "cp": 4},
	"ion": {"value": 75, "cp": 4}, "emp": {"value": 75, "cp": 4}, "stunner": {"value": 85, "cp": 4},
	"halberd": {"value": 440, "cp": 10}, "strange_launcher": {"value": 460, "cp": 12}, "strange_seeder": {"value": 1020, "cp": 6}, "emitter": {"value": 75, "cp": 2}, "prism": {"value": 85, "cp": 0},
	"aperture": {"value": 60, "cp": 0}, "tractor": {"value": 140, "cp": 6}, "hook": {"value": 45, "cp": 2},
	"firebomb": {"value": 60, "cp": 3}, "breachbomb": {"value": 60, "cp": 3}, "probe": {"value": 75, "cp": 3},
	"charge": {"value": 10, "cp": 0}, "mines": {"value": 70, "cp": 2}, "saw": {"value": 60, "cp": 3}, "cloak": {"value": 120, "cp": 4}, "grinder": {"value": 50, "cp": 2}, "ram": {"value": 20, "cp": 0}, "jump": {"value": 60, "cp": 0}, "jump_l": {"value": 120, "cp": 0},
	"probe2": {"value": 110, "cp": 4}, "ward": {"value": 70, "cp": 2}, "drones": {"value": 65, "cp": 2}, "drones_watch": {"value": 75, "cp": 2}, "drones_guard": {"value": 85, "cp": 2}, "drones_fight": {"value": 138, "cp": 4},
	"refinery": {"value": 120, "cp": 0}, "dock": {"value": 60, "cp": 0}, "yard": {"value": 420, "cp": 0}, "gun_desk": {"value": 60, "cp": 0},
	"fabricator": {"value": 250, "cp": 0}, "lookout": {"value": 350, "cp": 0},
}

## What a part really costs, from the yard's own recipes (EconDefs.RECIPES).
## BIBLE above is the design bible's figure; econ_test fails when they differ.
static func part_value(t: String) -> int:
	return roundi(EconDefs.value_of(EconDefs.part_cost(t)))


## Two-letter codes used by the text layouts in designs.gd.
const CODES := {"h": "hull", "#": "armor", "H": "helm", "W": "bridge", "X": "command", "R": "reactor", "T": "thruster",
	"S": "shield", "L": "laser", "C": "cannon", "K": "rocket", "D": "pd", "B": "medbay_s",
	"M": "medbay", "O": "pod", "N": "mining", "Q": "cargo", "Y": "scanner", "Z": "deep_scanner",
	# Control rooms (crew thread, G answer 28): doors, cameras; big one also drones, scanners, linked guns, mining.
	"@": "control", "$": "control_l",
	# Workstream D parts.
	"I": "ion", "E": "emp", "U": "stunner", "|": "halberd", "e": "emitter", "q": "prism", "A": "aperture",
	"G": "tractor", "(": "hook", "F": "firebomb", "b": "breachbomb", "P": "probe", "!": "charge", ",": "mines", "<": "saw", "[": "cloak", "}": "grinder", "{": "spikes", "V": "ram", "J": "jump", "j": "jump_l", "p": "probe2", "k": "ward",
	# Drone bays: mending, watch, guard, fighting.
	"d": "drones", "5": "drones_watch", "6": "drones_guard", "7": "drones_fight",
	"f": "refinery", "_": "fabricator", "o": "dock", "y": "yard",
	# Size variants (2x2): big reactor, big thruster, big shield.
	"r": "reactor_l", "t": "thruster_l", "s": "shield_l",
	# Life inside (crew thread): O2 generator, extinguisher cabinet, outer hatch.
	"m": "o2", "i": "extinguisher", "~": "hatch",
	# Shuttle parts: small core, small 2-direction thruster, wedge, nose, 2x2 storage.
	"*": "core_s", "=": "thruster_s", "/": "wedge", "^": "nose", "%": "storage_l",
	# Prototype weapon variants.
	"l": "laser_lite", "w": "laser_m", "x": "laser_l", "c": "cannon_lite", "g": "cannon_m", "n": "cannon_l",
	"u": "rocket_lite", "v": "rocket_m", "z": "rocket_l", "a": "pd_l",
	# Mining loop: collector (tractor beams for drifting ore).
	"&": "collector",
	# Boost (v0.15): small and large booster (builder owns the catalogue).
	"]": "booster_s", ")": "booster",
	# Parts that had no letter of their own.
	"8": "laser_rapid", "9": "teleporter", "0": "teleporter_l", "?": "dock_spike"}
const SEAT_CODES := {"p": "helm", "1": "gun1", "2": "gun2", "3": "gun3", "4": "gun4"}
const FACING_CODES := {"f": "front", "b": "back", "l": "left", "r": "right", "u": "up", "d": "down"}

static var _saved: Dictionary = {}
static var _loaded := false


# --- Lookup ---------------------------------------------------------------------

## All design names: presets first (in designs.gd order), then saved ones.
## Parts kept in code but out of the prototype's part list and presets (G
## 2026-12-08: lasers, bullets and missiles are enough for now). --all-parts
## shows them again.
const LATER_PARTS := [
	"probe2", "saw"]

## Rooms nobody has to walk into: no corridor is opened to them, no door is
## missing. A spike is a block of steel at the bow (first-timer round 3).
const NO_WAY := ["ram"]


static func all_parts() -> bool:
	return "--all-parts" in OS.get_cmdline_user_args()


## True if a design uses only prototype parts.
static func prototype_ok(d: Dictionary) -> bool:
	if all_parts():
		return true
	for c in d.get("cells", []):
		if is_later(c[0]):
			return false
	return true


static var _names: Array = []   # perf: names() is asked every bot think; rebuilt when the saves reload


static func names() -> Array:
	_load_saved()
	if _names.is_empty():
		var out: Array = Designs.ORDER.filter(func(n): return not n in Designs.NOT_LISTED and prototype_ok(get_design(n)))
		for n in _saved:
			if not n in out:
				out.append(n)
		_names = out
	return _names.duplicate()


## Our ships of one group (yard). A ship with a part still kept back stands in
## the group Test and joins its own as soon as that part can be built.
static func group(cat: String) -> Array:
	return (Designs.CATEGORIES.get(cat, []) + Designs.JOINS_LATER.get(cat, [])).filter(func(n): return n in names())


static func is_preset(design_name: String) -> bool:
	return Designs.ALL.has(design_name)


static func has(design_name: String) -> bool:
	_load_saved()
	if "@" in design_name and OS.is_debug_build():   # a preset with a part swapped (_swapped)
		return has(design_name.get_slice("@", 0))
	return _saved.has(design_name) or Designs.ALL.has(design_name) or _remote.has(design_name)


## A teammate's ship this player has not saved: a changed copy needs a name of
## its own, or it hides the teammate's under Team designs.
static func only_theirs(n: String) -> bool:
	_load_saved()
	return _remote.has(n) and not _saved.has(n) and not Designs.ALL.has(n)


## "My ship", or "My ship 2" when a ship of that name is there already.
static func free_name(want: String) -> String:
	var out := want
	var n := 2
	var files: Array = names().map(func(s): return _file_name(s))
	var mk := want.trim_suffix(" mk2")   # Ranger mk2, Ranger mk3
	while has(out) or _file_name(out) in files:
		out = "%s %d" % [want, n] if mk == want else "%s mk%d" % [mk, n + 1]
		n += 1
	return out


## The design as cells, ready to spawn. Saved designs win over presets of the
## same name so a player can tweak a preset and keep its name.
## Dev builds only: "Ranger@laser>ion" = the preset with one gun swapped (the last of that type;
## cells the smaller part leaves free become hull). Chains: "Ranger@laser>laser_l@laser>laser_m".
static func _swapped(spec: String) -> Dictionary:
	var cut := spec.rfind("@")
	var d := get_design(spec.left(cut)).duplicate(true)
	var from := spec.substr(cut + 1).get_slice(">", 0)
	var every := ">>" in spec   # "Vanguard@armor>>spikes": all of them, else the last one
	var to := spec.get_slice(">", spec.get_slice_count(">") - 1)
	var free := []
	for i in range(d.cells.size() - 1, -1, -1):
		if d.cells[i][0] == from:
			free = covered(d.cells[i])
			d.cells[i][0] = to
			for q in covered(d.cells[i]):
				free.erase(q)
			if not every:
				break
	for q: Vector3i in free:
		d.cells.append(["hull", q.x, q.y, q.z, "", ""])
	return normalize(d)


static func get_design(design_name: String) -> Dictionary:
	_load_saved()
	if "@" in design_name and OS.is_debug_build():
		return _swapped(design_name)
	if _saved.has(design_name):
		return normalize(_saved[design_name])
	if _remote.has(design_name):
		return normalize(_remote[design_name])
	# Our own ships never change: each is read once, and everybody gets a copy.
	# (Bot teams go through all of them every few seconds.)
	var ours: String = design_name if Designs.ALL.has(design_name) else str(Designs.ORDER[0])
	if not _ours.has(ours):
		_ours[ours] = normalize(Designs.ALL[ours])
	return _ours[ours].duplicate(true)


static var _ours := {}


## Fills in cells (from text layers if needed), seats and class.
static func normalize(d: Dictionary) -> Dictionary:
	var out := d.duplicate(true)
	if not out.has("cells") and out.has("layers"):
		out.cells = cells_from_layers(out.layers)
		# Text layouts hold a seat OR a facing per cell; "facings" sets the
		# facing of seated guns: {"x,y,z": "front"} (anchor cell).
		for k in out.get("facings", {}):
			var xyz: PackedStringArray = str(k).split(",")
			for c in out.cells:
				if c[1] == int(xyz[0]) and c[2] == int(xyz[1]) and c[3] == int(xyz[2]):
					c[5] = str(out.facings[k])
		for k in out.get("rots", {}):
			var xyz2: PackedStringArray = str(k).split(",")
			for c in out.cells:
				if c[1] == int(xyz2[0]) and c[2] == int(xyz2[1]) and c[3] == int(xyz2[2]):
					c[6] = int(out.rots[k])
	out.erase("layers")
	out.erase("facings")
	out.erase("rots")
	var cells: Array = []
	for c in out.get("cells", []):
		var e: Array = [str(c[0]), int(c[1]), int(c[2]), int(c[3]), str(c[4]) if c.size() > 4 else "",
			str(c[5]) if c.size() > 5 else "", int(c[6]) if c.size() > 6 else 0, bool(c[7]) if c.size() > 7 else false]
		if Defs.MODULES.has(e[0]) or e[0] == OLD_CLONE:
			cells.append(e)
	cells = _swap_clone_bays(cells, out)
	out.cells = cells
	# Our own ships: the fewest doors plus some for a shorter walk ("door" lines of a .ship).
	if out.has("more_doors"):
		out.doors = Doorways.to_list(Doorways.complete(cells, out.more_doors.map(func(e): return Vector4i(e[0], e[1], e[2], e[3]))))
		out.erase("more_doors")
	out.seats = seats_of(cells)
	if not out.has("name") or str(out.name) == "":
		out.name = "Unnamed"
	out["class"] = class_of(cells)
	return out


## Clone bays are gone (G 17 Dec: the medbay is the respawn station). A saved
## ship or code that still has one loads with a Medbay S in its place: the same
## two cells, so nothing moves and no door breaks. With a medbay aboard it
## becomes corridor. out.clone_swap says which, for the builder's one line.
const OLD_CLONE := "clone"

static func _swap_clone_bays(cells: Array, out: Dictionary) -> Array:
	if not cells.any(func(c): return c[0] == OLD_CLONE):
		return cells
	var has_med := cells.any(func(c): return Defs.family(c[0]) == "medbay" and not c[7])
	out["clone_swap"] = "hull" if has_med else "medbay_s"
	var res := []
	for c in cells:
		if c[0] != OLD_CLONE:
			res.append(c)
		elif has_med:
			res.append(["hull", c[1], c[2], c[3], "", "", 0, c[7]])
			res.append(["hull", c[1] + (1 if c[6] % 2 == 1 else 0), c[2], c[3] + (0 if c[6] % 2 == 1 else 1), "", "", 0, c[7]])
		else:
			res.append(["medbay_s", c[1], c[2], c[3], "", "", c[6], c[7]])
	return res


## A part this game can load: its own, or an old one it swaps on loading.
static func known_part(t: String) -> bool:
	return Defs.MODULES.has(t) or t == OLD_CLONE


## Text layouts: {layer_y: [rows front to back]}, two characters per cell:
## part letter (CODES) + seat (p, 1-4) for weapons or facing (f b l r) for
## shields, or "t" = turned 90 degrees, "g" = ghost (planned, not built).
## ". " is empty, "+ " is a cell covered by a bigger part (written once, at
## its lowest corner). All layers share one grid, centred on the origin.
static func cells_from_layers(layers: Dictionary) -> Array:
	var out := []
	for y in layers:
		var rows: Array = layers[y]
		var depth := rows.size()
		for r in depth:
			var row: String = rows[r]
			var width := ceili(row.length() / 2.0)
			for col in width:
				var code := row.substr(col * 2, 2) + " "
				var part: String = CODES.get(code[0], "")
				if part == "":
					continue
				var seat := ""
				var facing := ""
				if is_weapon(part):
					seat = SEAT_CODES.get(code[1], "helm")
				elif part == "cargo" and code[1] >= "a" and code[1] <= "z" and not code[1] in ["t", "g"]:
					seat = "z" + code[1]            # storage zone (G Q6): cells of one zone are one room
				elif not facings_for(part).is_empty():
					facing = FACING_CODES.get(code[1], "")   # shields, thrusters, wedges
				out.append([part, col - (width - 1) / 2, int(y), r - (depth - 1) / 2, seat, facing,
					1 if code[1] == "t" else 0, code[1] == "g"])
	return out


## Storage zones (G 2026-12-09 Q6): cargo cells chosen together become one
## walk-in storage that holds one kind of thing. A cargo cell's seat field
## holds its zone id ("z" + letter); cells without one join the zone of the
## cargo they touch on the same deck. Returns [[entry indices], ...].
static func storage_zones(cells: Array) -> Array:
	var idx := {}
	for i in cells.size():
		if cells[i][0] == "cargo":
			idx[Vector3i(cells[i][1], cells[i][2], cells[i][3])] = i
	var seen := {}
	var out := []
	for p in idx:
		if seen.has(p):
			continue
		var zone: String = cells[idx[p]][4]
		var group := []
		var todo := [p]
		seen[p] = true
		while not todo.is_empty():
			var q: Vector3i = todo.pop_back()
			group.append(idx[q])
			for dv in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
				var n: Vector3i = q + dv
				if idx.has(n) and not seen.has(n) and cells[idx[n]][4] == zone:
					seen[n] = true
					todo.append(n)
		out.append(group)
	return out


## Does a storage zone hold a 2x2 block somewhere (G: minimum 2x2x1)?
static func zone_ok(cells: Array, group: Array) -> bool:
	var at := {}
	for i in group:
		at[Vector3i(cells[i][1], cells[i][2], cells[i][3])] = true
	for q in at:
		if at.has(q + Vector3i(1, 0, 0)) and at.has(q + Vector3i(0, 0, 1)) and at.has(q + Vector3i(1, 0, 1)):
			return true
	return false


## Footprint of a part (cells along x, y, z), turned by rot.
static func footprint(type: String, rot := 0) -> Vector3i:
	var sz: Vector3i = Defs.MODULES.get(type, {}).get("size", Vector3i.ONE)
	return Vector3i(sz.z, sz.y, sz.x) if rot % 2 == 1 else sz


## Every cell a design entry covers.
const SIDES := {"the front": Vector3i(0, 0, -1), "the stern": Vector3i(0, 0, 1), "the left": Vector3i(-1, 0, 0), "the right": Vector3i(1, 0, 0)}


## A full block of armour. A nose or a wedge has half its hit points: it shapes
## the hull, it does not hold a line.
static func is_plate(t: String) -> bool:
	return Defs.family(t) == "armor" and not Defs.MODULES[t].has("shape")


## The straight ways from outside to a part with no armour and no shield
## generator on them, on the level ships fight on:
## {"the front": [the cells of the barest line], ...}.
static func open_lines(cells: Array, occ: Dictionary, e: Array) -> Dictionary:
	var lo := Vector3i.ZERO
	var hi := Vector3i.ZERO
	for q: Vector3i in occ:
		lo = lo.min(q)
		hi = hi.max(q)
	var out := {}
	for side in SIDES:
		var own := covered(e)
		for c: Vector3i in own:
			var q: Vector3i = c + SIDES[side]
			if q in own:
				continue
			var line := [c]
			var bare := true
			while bare and q == q.clamp(lo, hi):
				if occ.has(q):
					line.append(q)
					bare = not (is_plate(cells[occ[q]][0]) or Defs.family(cells[occ[q]][0]) == "shield")
				q += SIDES[side]
			if bare and (not out.has(side) or line.size() < out[side].size()):
				out[side] = line
	return out


## The armour before each column of a bridge, on its own level: guns from the
## front drill one column open while the plates beside it stand (controls flew
## it 28 Dec, 108 hits). {} when no column has two plates fewer than the best,
## else {"thin": ["left", ...], "least", "most", "cells": what stands before the thin ones}.
static func thin_columns(cells: Array, occ: Dictionary, e: Array) -> Dictionary:
	var own := covered(e)
	var bow := 0
	var xs := {}   # column -> the front row of the bridge there
	for q: Vector3i in occ:
		bow = mini(bow, q.z)
	for c: Vector3i in own:
		xs[c.x] = mini(xs.get(c.x, c.z), c.z)
	var names := ["left", "right"] if xs.size() == 2 else ["left", "middle", "right"]
	if xs.size() != names.size():
		return {}
	var order := xs.keys()
	order.sort()
	var plates := []
	for x: int in order:
		plates.append(range(bow, xs[x]).filter(func(z): return occ.has(Vector3i(x, e[2], z)) and is_plate(cells[occ[Vector3i(x, e[2], z)]][0])).size())
	var most: int = plates.max()
	var out := {"thin": [], "least": plates.min(), "most": most, "cells": []}
	for i in order.size():
		if plates[i] <= most - 2:
			out.thin.append(names[i])
			out.cells.append_array(range(bow, xs[order[i]]).map(func(z): return Vector3i(order[i], e[2], z)).filter(func(q): return occ.has(q)))
	return {} if out.thin.is_empty() else out


## Can a ram or a charge be built at all?
static func bow_breakers() -> bool:
	return all_parts() or not (is_later("ram") and is_later("charge"))


## A blow at the bow gets to this part: from the front it is among the first
## RAM_ROOMS parts of a column (ShipSystems.ram_blow goes the same way).
## occ = cell -> index into cells, without planned parts.
static func ram_reaches(occ: Dictionary, e: Array) -> bool:
	var me: int = occ.get(Vector3i(e[1], e[2], e[3]), -1)
	if me < 0:
		return false
	var front := 0
	for q: Vector3i in occ:
		front = mini(front, q.z)
	for c: Vector3i in covered(e):
		var before := {}
		for z in range(front, c.z):
			var i: int = occ.get(Vector3i(c.x, c.y, z), me)
			if i != me:
				before[i] = true
		if before.size() < Defs.RAM_ROOMS:
			return true
	return false


## Works straight ahead of itself: a saw arm's disc, a grinder's mouth.
static func works_ahead(t: String) -> bool:
	return Defs.MODULES.get(t, {}).get("saw", false) or Defs.MODULES.get(t, {}).get("grinder", false)


## The cells a saw arm or a grinder needs free: all before it, and the round of
## the saw's disc.
static func ahead_cells(e: Array, n := 40) -> Array:
	var me := Vector3i(e[1], e[2], e[3])
	var out := range(1, n).map(func(k): return me + Vector3i.FORWARD * k)
	if Defs.MODULES[e[0]].get("saw", false):
		var r := ceili(Saws.TOUCH)
		for x in range(-r, r + 1):
			for y in range(-r, r + 1):
				for z in range(-r, r + 1):
					if (x != 0 or y != 0) and Vector3(x, y, z).length() < Saws.TOUCH:
						out.append(me + Vector3i(x, y, z - Saws.REACH))
	return out


## Our own cell that keeps a saw arm or a grinder from its work, null when it
## is free: the nearest one before it, else, for a saw, the bow that reaches
## farther than the disc. at = cell -> anything, the ship as built.
static func ahead_blocked(e: Array, at: Dictionary) -> Variant:
	for q in ahead_cells(e):
		if at.has(q):
			return q
	if Defs.MODULES[e[0]].get("saw", false):
		var bow = null
		for q: Vector3i in at:
			if q.z < e[3] - Saws.REACH and (bow == null or q.z < bow.z):
				bow = q
		return bow
	return null


## The fault of a part that can never work where it stands, {} when it can:
## {kind, sev, tag, text}. The check and the line beside the mouse share it.
## name_at(cell) = the plain name of what is built there.
static func useless(e: Array, at: Dictionary, cls: String, name_at: Callable) -> Dictionary:
	var def: Dictionary = Defs.MODULES.get(e[0], {})
	if works_ahead(e[0]):
		var q = ahead_blocked(e, at)
		if q == null:
			return {}
		if def.get("saw", false):
			return {"kind": "saw_reach", "sev": STOP, "tag": "SAW CAN'T REACH",
				"text": "The saw arm reaches %d m forward %s. Put it at the very front." % [roundi(Saws.REACH * CELL_M),
					"and meets %s first" % name_at.call(q) if q in ahead_cells(e) else "and your bow reaches farther"]}
		return {"kind": "mouth_blocked", "sev": STOP, "tag": "MOUTH BLOCKED",
			"text": "%s stands before the grinder's mouth: nothing gets to it. Put it at the very front." % name_at.call(q)}
	if def.get("cloak", false) and cls in ["Juggernaut", "Behemoth", "Base"]:
		return {"kind": "cloak_big", "sev": STOP, "tag": "TOO BIG TO CLOAK",
			"text": "A cloak hides ships up to a Frigate. This one is a %s: take the cloak off." % cls}
	if e[0] == Warhead.LAUNCHER and WarheadDock.on():
		var over := Warhead.roof_cover(covered(e), func(q): return at.has(q))
		if not over.is_empty():
			# The room, not the armour the skin put round it.
			var names := over.map(name_at)
			var rooms := names.filter(func(n): return n != _plain("armor"))
			return {"kind": "roof_covered", "sev": ADVICE, "tag": "ROOF COVERED",
				"text": "%s stands over this launcher: it can't fire an antimatter warhead. Its normal rocket still works." % (names if rooms.is_empty() else rooms)[0]}
	if def.get("spiked", false) and DroneGate.of(covered(e), func(q): return at.has(q)).is_empty():
		return {"kind": "plate_inside", "sev": ADVICE, "tag": "PLATE INSIDE",
			"text": "Nothing can touch this spike plate here. Put it on the outside."}
	return {}


## The ship has more parts than its jump drive moves: (moves, has), else zero.
## Counts like ShipSystems.can_jump_size.
static func weak_drive(cells: Array) -> Vector2i:
	var reach := 0
	for c in cells:
		reach = maxi(reach, int(Defs.MODULES[c[0]].get("jump", 0)))
	return Vector2i(reach, cells.size()) if reach > 0 and reach < cells.size() else Vector2i.ZERO


static func weak_say(weak: Vector2i) -> String:
	var over := weak.y - weak.x
	return "The ship is too big for this drive: fit a Jump drive L or remove %d part%s." % [over, "" if over == 1 else "s"]


static func covered(e: Array) -> Array:
	var sz := footprint(e[0], e[6] if e.size() > 6 else 0)
	var out := []
	for dx in sz.x:
		for dy in sz.y:
			for dz in sz.z:
				out.append(Vector3i(e[1] + dx, e[2] + dy, e[3] + dz))
	return out


## The middle of a part, in cells.
static func centre_of(e: Array) -> Vector3:
	return Vector3(e[1], e[2], e[3]) + Vector3(footprint(e[0], e[6] if e.size() > 6 else 0) - Vector3i.ONE) * 0.5


## Cell -> entry index for a list of design entries (later entries win).
static func owners(cells: Array) -> Dictionary:
	var at := {}
	for i in cells.size():
		for p in covered(cells[i]):
			at[p] = i
	return at


## One line for a solo pick (vision 2026-12-16): what nobody fires and what
## stays off when its pilot flies it alone. "" when one person runs it all.
static func solo_note(design_name: String) -> String:
	var cells: Array = get_design(design_name).get("cells", [])
	var say := alone(cells)
	return "" if say == "" else "%s: %s. %s" % [design_name, CrewNeed.head(CrewNeed.of(cells)), say]


## "Flown alone, nobody fires Laser S, and Fighting drone stays off (Command
## Points)." The order is CombatShip.control_plan's: balanced, and what nobody
## can work comes last, so its Command Points go to what the pilot can use.
static func alone(cells: Array) -> String:
	var brain := 0
	var guns := []
	var defence := []
	var pods := []
	var idle := {}   # gunners' guns: nobody sits there
	for c in cells:
		if is_ghost(c):
			continue
		var def: Dictionary = Defs.MODULES[c[0]]
		brain = maxi(brain, int(def.get("cp_supply", 0)))
		if is_weapon(c[0]) and c[4] != "helm":
			idle[c[0]] = int(idle.get(c[0], 0)) + 1
		elif def.has("cp") and Defs.family(c[0]) != "control":
			(guns if def.has("weapon") else (pods if c[0] == "pod" else defence)).append(c[0])
	defence.sort_custom(func(a, b): return Defs.family(a) == "shield" and Defs.family(b) != "shield")
	var order := []
	while not defence.is_empty() or not guns.is_empty():
		for l in [defence, guns]:
			if not l.is_empty():
				order.append(l.pop_front())
	order.append_array(pods)
	if _clone(cells):
		brain = roundi(brain * Defs.CLONE_CP)
	var left := brain + Defs.CP_PER_PLAYER
	var off := {}
	for t in order:
		var cp := int(Defs.MODULES[t].cp)
		if cp <= left:
			left -= cp
		else:
			off[t] = int(off.get(t, 0)) + 1
	var say := []
	if not idle.is_empty():
		say.append("nobody fires " + _several(idle))
	if not off.is_empty():
		say.append("%s stay%s off (Command Points)" % [_several(off), "s" if off.size() == 1 and off.values()[0] == 1 else ""])
	return "" if say.is_empty() else "Flown alone, %s." % ", and ".join(PackedStringArray(say))


## {type: how many} as "2x Laser S, Cannon S".
static func _several(n: Dictionary) -> String:
	return ", ".join(PackedStringArray(n.keys().map(func(t): return ("%dx %s" % [n[t], Clarity.part_name(t)]) if n[t] > 1 else Clarity.part_name(t))))


## No medbay built: the cockpit doubles as a CLONE COCKPIT and gives fewer
## Command Points (CombatShip.cp_supply).
static func _clone(cells: Array) -> bool:
	return respawn_kind({"cells": cells}) == "cockpit"


static func seats_of(cells: Array) -> Array:
	var used := {"helm": true}
	for c in cells:
		if is_weapon(c[0]) and c[4] != "":
			used[c[4]] = true
		elif Defs.family(c[0]) == "control" and not (c.size() > 7 and c[7]):
			used["control"] = true   # control room seat (G answer 28)
	var out := []
	for s in SEAT_ORDER:
		if used.has(s):
			out.append(s)
	return out


## Ship class = a blend of POWER USED and COMMAND POINTS USED (G 2026-12-08:
## "power consumption and [command points] can make even a noncombatant a
## technical behemoth"). Cell count is not an input: a huge low-power hull
## stays small, a farmer full of refineries and mining lasers can be a
## Behemoth. Both count only what the ship can actually run.
## score = CLASS_POWER_WEIGHT * power used + CLASS_CP_WEIGHT * CP used.
## Knobs: [class, min score], biggest first. No ceiling past Behemoth.
## G gave no numbers; these fit the presets and are for playtests.
const CLASSES := [
	["Behemoth", 100],
	["Juggernaut", 60],
	["Frigate", 30],
	["Corvette", 11],
	["Shuttle", 3],
]
const CLASS_BELOW := "Pod"   # vision 2026-12-18 (provisional): drones are NPC crew
const CLASS_POWER_WEIGHT := 0.1   # per bank unit per minute
const CLASS_CP_WEIGHT := 1.0

## POWER = the Cosmoteer model in play: reactors make power cells, crew carry
## them to the gun bank and shield bank, and running systems drain those
## banks. A part's draw comes from the same numbers the bank code uses, in
## bank units per minute of steady use (power_draw). A part can declare its
## own drain as "power" (bank units per second) in Defs.MODULES.
## Parts the bank code does not drain yet (economy runs them at fixed rates)
## use UNDRAINED_POWER, same units, so farmers can still be technical
## Behemoths. Remove an entry once that part really drains the banks.
const UNDRAINED_POWER := {"mining": 20.0, "collector": 10.0, "refinery": 30.0, "yard": 45.0, "fabricator": 30.0}


## Bank units per minute that one running part of this type drains.
static func power_draw(type: String) -> float:
	var def: Dictionary = Defs.MODULES.get(type, {})
	if def.has("power"):
		return float(def.power) * 60.0
	if Defs.family(type) == "shield":
		return float(def.regen) * Defs.FUEL_PER_SHIELD_HP * 60.0
	if type == "emitter":
		return Defs.ARRAY_FUEL_PER_EMITTER * 60.0
	if def.has("weapon") and Defs.WEAPONS.has(def.weapon):
		var w: Dictionary = Defs.WEAPONS[def.weapon]
		return float(w.get("fuel", 0.0)) / maxf(float(w.get("charge", 1.0)), 0.1) * 60.0
	return float(UNDRAINED_POWER.get(type, 0.0))


## [power used, CP used] of a design as built (ghost parts are not there
## yet). CP used = what the systems ask for, capped by what a full crew
## supplies. Power used = the draw of what can run: parts that cost CP run
## only as far as the Command Points reach.
static func power_command(cells: Array) -> Vector2i:
	var built := cells.filter(func(c): return not (c.size() > 7 and c[7]))
	var cost := 0
	var brain := 0
	var free_draw := 0.0
	var cp_draw := 0.0
	for c in built:
		var cp := int(Defs.MODULES[c[0]].get("cp", 0)) if not BayDrones.shelved(c[0]) else 0
		cost += cp
		brain = maxi(brain, int(Defs.MODULES[c[0]].get("cp_supply", 0)))
		if cp > 0:
			cp_draw += power_draw(c[0])
		else:
			free_draw += power_draw(c[0])
	var supply := brain + seats_of(built).size() * Defs.CP_PER_PLAYER
	var runs := 1.0 if cost <= supply else float(supply) / float(cost)
	return Vector2i(roundi(free_draw + cp_draw * runs), mini(cost, supply))


static func class_score(pc: Vector2i) -> float:
	return CLASS_POWER_WEIGHT * pc.x + CLASS_CP_WEIGHT * pc.y


## What is only planned counts too: a ship is what it was drawn as, whatever
## stands of it (vision, 29 Dec: half a Redoubt was a "Corvette Redoubt").
static func class_of(cells: Array) -> String:
	# Bases are ships without thrusters (economy: a dock makes it a base).
	if cells.any(func(c): return c[0] == "dock") and not cells.any(func(c): return Defs.family(c[0]) == "thruster"):
		return "Base"
	return class_for(power_command(cells.map(func(c): return c.slice(0, 7))))


## Indices of the parts that hang together, face to face, with the ship's
## brain (the biggest such group), {} without a brain.
static func held_parts(cells: Array) -> Dictionary:
	var at := {}
	for i in cells.size():
		for p in covered(cells[i]):
			at[p] = i
	var best := {}
	var done := {}
	for b in cells.size():
		if done.has(b) or not (Defs.family(cells[b][0]) in Defs.BRAINS or cells[b][0] in Defs.BRAINS):
			continue
		var seen := {b: true}
		var todo := [b]
		while not todo.is_empty():
			for p in covered(cells[todo.pop_back()]):
				for dv in Doorways.SIX:
					var j: int = at.get(p + dv, -1)
					if j >= 0 and not seen.has(j):
						seen[j] = true
						todo.append(j)
		done.merge(seen)
		if seen.size() > best.size():
			best = seen
	return best


## "Reactor", "2 x Reactor", "Reactor and Cockpit": each kind once.
static func _each_once(list: Array) -> String:
	var n := {}
	for c in list:
		n[_plain(c[0])] = int(n.get(_plain(c[0]), 0)) + 1
	return " and ".join(n.keys().map(func(w): return w if n[w] == 1 else "%d x %s" % [n[w], w]))


## One wording for loose parts, in the checks and before a flight.
static func left_behind(n: int) -> String:
	return "1 part is not attached and stays behind" if n == 1 else "%d parts are not attached and stay behind" % n


## Parts of a design that would not fly with it: NOT ATTACHED in the builder.
## A base may stand in pieces; a design with planned (ghost) parts is judged
## when they are built.
static func loose_count(d: Dictionary) -> int:
	if d.get("category", "") == "Base" or d.get("base", false) or class_of(d.cells) == "Base" or d.cells.any(func(c): return c.size() > 7 and c[7]):
		return 0
	var held := held_parts(d.cells)
	return 0 if held.is_empty() else d.cells.size() - held.size()


## The design as it flies: without its loose parts (weapons, vision
## 2026-12-23). They are never built or paid, so nothing breaks off, no
## salvage, no alarm, and mass and thrust are right from the start.
static func flying(d: Dictionary) -> Dictionary:
	if loose_count(d) == 0:
		return d
	var held := held_parts(d.cells)
	var out := d.duplicate(true)
	out.cells = []
	for i in d.cells.size():
		if held.has(i):
			out.cells.append(d.cells[i].duplicate())
	return out


## The class for [power used, CP used].
static func class_for(pc: Vector2i) -> String:
	var score := class_score(pc)
	for k in CLASSES:
		if score >= float(k[1]):
			return k[0]
	return CLASS_BELOW


## "next: Juggernaut at 70" for the builder, "" at the top.
static func next_class_hint(pc: Vector2i) -> String:
	var now := class_for(pc)
	var next: Array = []
	for k in CLASSES:
		if k[0] == now:
			break
		next = k
	if next.is_empty():
		return ""
	return "next: %s at %d" % [next[0], next[1]]


# --- Numbers for the builder and the scenario picker -------------------------------

## A part planned in the blueprint but not built yet.
static func is_ghost(c: Array) -> bool:
	return c.size() > 7 and bool(c[7])


## Numbers of the ship as it is built: ghosts are a plan, not parts. They
## come back as "ghosts" (how many) and "planned" (type -> how many).
static func stats(d: Dictionary) -> Dictionary:
	var cells: Array = d.cells.filter(func(c): return not is_ghost(c))
	var planned := {}
	for c in d.cells:
		if is_ghost(c):
			planned[c[0]] = planned.get(c[0], 0) + 1
	var count := {}
	var value := 0
	var cp_cost := 0
	var brain_cp := 0
	var guns := {}
	for c in cells:
		count[c[0]] = count.get(c[0], 0) + 1
		var fam := Defs.family(c[0])
		if fam != c[0]:
			count[fam] = count.get(fam, 0) + 1
		value += part_value(c[0])
		cp_cost += int(Defs.MODULES[c[0]].get("cp", 0)) if not BayDrones.shelved(c[0]) else 0
		brain_cp = maxi(brain_cp, int(Defs.MODULES[c[0]].get("cp_supply", 0)))
		if is_weapon(c[0]):
			guns[c[4]] = guns.get(c[4], []) + [c[0]]
	if _clone(cells):
		brain_cp = roundi(brain_cp * Defs.CLONE_CP)
	var seats := seats_of(cells)
	var tiles := owners(cells).size()
	var mass := float(maxi(tiles, 1))
	# Rooms = what G counts as a ship's tiles: no armour, wedges or guns.
	var rooms := 0
	for c in cells:
		if Defs.family(c[0]) != "armor" and not is_weapon(c[0]):
			rooms += covered(c).size()
	var thrusters := 0.0
	var shield := 0.0
	for c in cells:
		if Defs.family(c[0]) == "thruster":
			thrusters += Defs.turn_weight(c[0])
		elif Defs.family(c[0]) == "shield":
			shield += float(Defs.MODULES[c[0]].shield_hp)
	# Each thruster pushes one way (CombatShip.thrust_by_dir): the top speed is
	# what pushes forward, never engines that face back or sideways.
	var by := push_by_dir(cells)
	var scale := 6.0 / mass / Defs.DAMPING
	var top: float = by.get(Vector3i(0, 0, -1), 0.0) * scale
	if top <= 0.0 and thrusters > 0.0:
		top = Defs.DRIFT_ACCEL / Defs.DAMPING
	# Boost (v0.15, Shift in a fight): forward push while boosting.
	var more := 0.0
	var burst := 0.0
	for c in cells:
		if thruster_push(c) != Vector3i(0, 0, -1):
			continue
		var m: Dictionary = Defs.MODULES[c[0]]
		if Defs.family(c[0]) == "thruster":
			more += float(m.thrust) * (maxf(1.0, float(m.get("boost", 0.0))) - 1.0)
		elif Defs.family(c[0]) == "booster":
			more += float(m.boost_thrust)
			burst = maxf(burst, float(m.burst))
	var boost_speed: float = by.get(Vector3i(0, 0, -1), 0.0) * scale + more * scale if more > 0.0 else 0.0
	var turn := Defs.BASE_TURN * clampf(thrusters / 3.0, 0.2, 1.0) * sqrt(12.0 / maxf(mass, 12.0))
	var hp := 0.0
	for c in cells:
		hp += Defs.part_hp(c[0])
	# Doors and deck hatches are built and paid like parts (Doorways).
	var dh := Doorways.count(Doorways.of_design(d))
	value += (dh.x + dh.y) * int(EconDefs.value_of(EconDefs.part_cost("door")))
	return {
		"doors": dh.x, "hatches": dh.y,
		"tiles": tiles, "rooms": rooms, "parts": cells.size(), "ghosts": d.cells.size() - cells.size(), "planned": planned, "length_m": _extent(cells).z * CELL_M,
		"width_m": _extent(cells).x * CELL_M, "count": count, "value": value, "seats": seats, "crew": CrewNeed.of(cells),
		"cp_cost": cp_cost, "cp_supply": brain_cp + seats.size() * Defs.CP_PER_PLAYER,
		"top_speed": top, "back_speed": by.get(Vector3i(0, 0, 1), 0.0) * scale,
		"side_speed": minf(by.get(Vector3i(1, 0, 0), 0.0), by.get(Vector3i(-1, 0, 0), 0.0)) * scale, "turn_deg": rad_to_deg(turn),
		"shield": shield,
		"boost_speed": boost_speed, "boost_burst": burst,
		"hp": hp, "guns": guns, "class": class_of(cells), "cp_used": power_command(cells).y,
		"power_used": power_command(cells).x, "class_score": class_score(power_command(cells)),
		"class_hint": next_class_hint(power_command(cells)),
	}


static func _extent(cells: Array) -> Vector3i:
	if cells.is_empty():
		return Vector3i.ZERO
	var lo := Vector3i(1 << 20, 1 << 20, 1 << 20)
	var hi := -lo
	for p in owners(cells):
		lo = Vector3i(mini(lo.x, p.x), mini(lo.y, p.y), mini(lo.z, p.z))
		hi = Vector3i(maxi(hi.x, p.x), maxi(hi.y, p.y), maxi(hi.z, p.z))
	return hi - lo + Vector3i.ONE


## Paint (G via vision 2026-12-08: shades and patterns INSIDE the fixed team
## hue, so team colours stay readable). A design's "paint" is
## {"shade": i, "pattern": j}; the tint only changes brightness and a little
## saturation, never the hue.
const PAINT_SHADES := [["Standard", 1.0, 1.0], ["Pale", 1.35, 0.8], ["Dark", 0.7, 1.0], ["Steel", 1.05, 0.45], ["Deep", 0.85, 1.3]]
const PAINT_PATTERNS := ["Plain", "Stripes", "Two-tone"]


## Colour of a part at cell p after the design's paint.
static func paint_tint(base: Color, paint: Dictionary, p: Vector3i, type: String) -> Color:
	var sh: Array = PAINT_SHADES[clampi(int(paint.get("shade", 0)), 0, PAINT_SHADES.size() - 1)]
	var c := Color.from_hsv(base.h, clampf(base.s * float(sh[2]), 0.0, 1.0), clampf(base.v * float(sh[1]), 0.0, 1.0), base.a)
	if not type in ["hull", "armor", "spikes"]:
		return c
	match int(paint.get("pattern", 0)):
		1:
			if posmod(p.z, 4) < 2:
				c = c.lightened(0.18)
		2:
			if p.y > 0 or absi(p.x) <= 1:
				c = c.lightened(0.22)
	return c


## Facing direction of a shield entry (builder facing, else outward from the
## centre), snapped to the four sides.
static func arc_dir_of(c: Array) -> Vector3:
	if FACING_DIRS.has(c[5]):
		return FACING_DIRS[c[5]]
	var sz := footprint(c[0], c[6])
	var cen := Vector3(c[1], 0, c[3]) + Vector3(sz.x - 1, 0, sz.z - 1) * 0.5
	if cen.length() < 0.1:
		return Vector3.FORWARD
	return Vector3(signf(cen.x), 0, 0) if absf(cen.x) > absf(cen.z) else Vector3(0, 0, signf(cen.z))


## Facings the builder offers for a part type (F cycles them); [] = none.
static func facings_for(t: String) -> Array:
	if is_weapon(t):
		return WEAPON_FACINGS
	if Defs.family(t) == "shield":
		return FACINGS
	if Defs.MODULES.get(t, {}).get("side_nozzle", false):
		return ["", "left", "right", "up", "down"]
	if has_nozzle(t):
		return ["", "back", "left", "right", "up", "down"]   # the way it pushes
	if Defs.MODULES.get(t, {}).get("shape", "") != "":
		return ["front", "right", "back", "left"]
	return []


## Mirror a facing across left|right (flip_x) or front|back. Wedges name a
## cut-off corner (front = front-left, clockwise), so they map differently.
static func mirror_facing(t: String, f: String, flip_x: bool) -> String:
	if Defs.MODULES.get(t, {}).get("shape", "") == "wedge":
		if flip_x:
			return {"front": "right", "right": "front", "back": "left", "left": "back"}.get(f, f)
		return {"front": "left", "left": "front", "right": "back", "back": "right"}.get(f, f)
	if flip_x:
		return {"left": "right", "right": "left"}.get(f, f)
	return {"front": "back", "back": "front"}.get(f, f)


## Ship-local facing of a weapon entry, the same rule as Gunnery.gun_dir: the
## builder's facing, else forward for pilot guns and outward for gunner seats.
static func gun_dir_of(c: Array) -> Vector3:
	if FACING_DIRS.has(c[5]):
		return FACING_DIRS[c[5]]
	if c[4] == "helm":
		return Vector3.FORWARD
	return arc_dir_of([c[0], c[1], c[2], c[3], c[4], "", c[6]])


## Half-angle of a weapon's firing cone in degrees (180 = all round).
static func gun_arc_deg(t: String) -> float:
	var w: String = Defs.MODULES.get(t, {}).get("weapon", "")
	return float(Defs.WEAPONS.get(w, {}).get("arc", 180.0))


## True if a straight shot along the weapon's facing runs into one of the
## ship's own parts (Cosmoteer: guns never fire through you). at maps every
## covered cell to its entry index; ghosts do not block.
static func gun_blocked(cells: Array, at: Dictionary, i: int) -> bool:
	var c: Array = cells[i]
	var own := {}
	for p in covered(c):
		own[p] = true
	var sz := footprint(c[0], c[6])
	var from := Vector3(c[1], c[2], c[3]) + Vector3(sz.x - 1, 0, sz.z - 1) * 0.5
	var d := gun_dir_of(c)
	var t := 0.4
	while t < 80.0:
		var p := from + d * t
		t += 0.4
		var q := Vector3i(roundi(p.x), roundi(p.y), roundi(p.z))
		if own.has(q) or not at.has(q):
			continue
		var j: int = at[q]
		if j != i and not (cells[j].size() > 7 and cells[j][7]):
			return true
	return false


## Nozzle directions of a thruster entry: back for all, plus outward for the
## small 2-direction one (its facing "left"/"right", else away from the centre).
## Parts with a nozzle and an exhaust: thrusters, and boosters (v0.15
## boost: they push only while the helm boosts, but their exhaust is real).
static func has_nozzle(t: String) -> bool:
	var fam := Defs.family(t)
	return fam == "thruster" or fam == "booster"


static func nozzles(c: Array) -> Array:
	if not has_nozzle(c[0]):
		return []
	if not Defs.MODULES[c[0]].get("side_nozzle", false):
		return [-thruster_push(c)]
	# Outward: the facing if set (left/right/up/down), else away from the
	# centre sideways, else up or down (G: thrusters above and below).
	var out: Vector3i = Vector3i(FACING_DIRS.get(c[5], Vector3.ZERO))
	if out == Vector3i.ZERO:
		var sz := footprint(c[0], c[6])
		var sx := int(signf(c[1] + (sz.x - 1) * 0.5))
		out = Vector3i(sx, 0, 0) if sx != 0 else Vector3i(0, int(signf(c[2])), 0)
	return [Vector3i(0, 0, 1)] if out == Vector3i.ZERO else [Vector3i(0, 0, 1), out]


## The way a thruster pushes the ship (ship-local): its facing (G: any side,
## Cosmoteer), default forward. Small 2-way thrusters always push forward.
static func thruster_push(c: Array) -> Vector3i:
	if Defs.MODULES.get(c[0], {}).get("side_nozzle", false):
		return Vector3i(0, 0, -1)
	return Vector3i(FACING_DIRS.get(c[5], Vector3.FORWARD))


## Thrust of the built cells per push direction, as CombatShip.thrust_by_dir:
## the side nozzle of a small thruster gives half its push away from it.
static func push_by_dir(cells: Array) -> Dictionary:
	var out := {}
	for c in cells:
		if Defs.family(c[0]) != "thruster" or is_ghost(c):
			continue
		var t := float(Defs.MODULES[c[0]].thrust)
		var push := thruster_push(c)
		out[push] = out.get(push, 0.0) + t
		for n in nozzles(c):
			if n != -push:
				out[-n] = out.get(-n, 0.0) + t * 0.5
	return out


## Cells a thruster's exhaust must keep clear: 2 behind a thruster, 1 per
## nozzle for the small 2-direction one.
static func exhaust_cells(c: Array) -> Array:
	var out := []
	var reach := 1 if Defs.MODULES.get(c[0], {}).get("side_nozzle", false) else 2
	var own := {}
	for q in covered(c):
		own[q] = true
	for d in nozzles(c):
		for q in covered(c):
			for k in range(1, reach + 1):
				var p: Vector3i = q + d * k
				if not own.has(p) and p not in out:
					out.append(p)
	return out


## Every cell a thruster's exhaust flies through, out to reach cells (G:
## thrusters may never point into the ship, so none of these may hold a part).
static func exhaust_ray(c: Array, reach := 40) -> Array:
	var out := []
	var own := {}
	for q in covered(c):
		own[q] = true
	for d in nozzles(c):
		for q in covered(c):
			for k in range(1, reach + 1):
				var p: Vector3i = q + d * k
				if not own.has(p) and p not in out:
					out.append(p)
	return out


## True if a thruster entry's exhaust hits one of the ship's own parts.
## at maps covered cells to anything; own_key is what at holds for this
## thruster's own cells (so they are skipped). Ghosts count: they get built.
static func exhaust_blocked(c: Array, at: Dictionary, own_key) -> bool:
	for p in exhaust_ray(c):
		if at.has(p) and at[p] != own_key:
			return true
	return false


## Rule checks (Cosmoteer's, on a 3D grid). Errors stop a ship from working;
## warnings are advice.
## Flat sides a part can be hit from: a straight line out to space that
## crosses no armour or shield and at most EXPOSE_DEPTH other cells.
const EXPOSE_DEPTH := 3
const FLAT_DIRS := [Vector3i(0, 0, -1), Vector3i(0, 0, 1), Vector3i(-1, 0, 0), Vector3i(1, 0, 0)]


static func exposed_dirs(c: Array, at: Dictionary, cells: Array) -> Array:
	var out := []
	for dv: Vector3i in FLAT_DIRS:
		for p in covered(c):
			var depth := 0
			var ok := true
			var q: Vector3i = p + dv
			var guard := 0
			while at.has(q) and guard < 80:
				guard += 1
				var j: int = at[q]
				if cells[j] == c:
					q += dv
					continue
				var fam := Defs.family(cells[j][0])
				if fam in ["armor", "shield"]:
					ok = false
					break
				depth += 1
				if depth > EXPOSE_DEPTH:
					ok = false
					break
				q += dv
			if ok:
				out.append(dv)
				break
	return out


## The facing name of a shield arc that alone guards every gun, the brain
## and the reactor from every flat side they can be hit from; "" if none.
## An arc guards side dv when the two point the same way (arcs are 80 deg,
## sides 90 deg apart).
## A shield generator's bubble (Cosmoteer, weapons' physical shields), in
## cell units: a spherical cap "reach" cells around the generator's centre,
## "half" degrees either side of its facing.
static func shield_cap(c: Array) -> Dictionary:
	var sz := footprint(c[0], c[6])
	var m: Dictionary = Defs.MODULES.get(c[0], {})
	return {"centre": Vector3(c[1], c[2], c[3]) + Vector3(sz - Vector3i.ONE) * 0.5,
		"dir": arc_dir_of(c), "reach": float(m.get("reach", 6.0)), "half": float(m.get("arc_half", 45.0))}


## Does a shot from far away along side dv toward point p cross this cap?
static func cap_guards(cap: Dictionary, p: Vector3, dv: Vector3) -> bool:
	var from := p + dv * 400.0
	var seg := p - from
	var slen := seg.length()
	var d := seg / slen
	var oc: Vector3 = from - cap.centre
	var r: float = cap.reach
	var b := oc.dot(d)
	var disc := b * b - (oc.length_squared() - r * r)
	if disc < 0.0:
		return false
	var t := -b - sqrt(disc)
	if t < 0.0 or t > slen:
		return false
	var hit: Vector3 = from + d * t
	return rad_to_deg(Vector3(cap.dir).angle_to((hit - cap.centre).normalized())) <= float(cap.half)


## "" when some gun, the brain or the reactor can be hit from a flat side
## that no shield bubble guards; else "all-round" (a brick: no weak side).
static func brick_arc(cells: Array, at: Dictionary) -> String:
	var caps := []
	for c in cells:
		if Defs.family(c[0]) == "shield" and not (c.size() > 7 and c[7]):
			caps.append(shield_cap(c))
	if caps.is_empty():
		return ""
	var has_gun := false
	var need := []
	for c in cells:
		if c.size() > 7 and c[7]:
			continue
		if is_weapon(c[0]):
			has_gun = true
			need.append(c)
		elif Defs.family(c[0]) in ["helm", "bridge", "command", "reactor"]:
			need.append(c)
	if not has_gun:
		return ""
	for c in need:
		for dv: Vector3i in exposed_dirs(c, at, cells):
			var guarded := false
			for p in covered(c):
				for cap in caps:
					if cap_guards(cap, Vector3(p), Vector3(dv)):
						guarded = true
						break
				if not guarded:
					return ""   # one bare cell on that side is a weak spot
				guarded = false
	return "all-round"


## G 2026-12-10: "warn only. players can build nonsensical things. but do
## warn them." Nothing blocks test flight or printing; the builder shows
## the open warnings once more with "fly anyway". Kept as a knob (empty).
const BLOCKING := []
## Severity: STOP = the ship misses something it needs (stop mark),
## ADVICE = it works but badly (triangle mark).
const STOP := 2
const ADVICE := 1


## Where a boarding pod gets out (PodStand draws it): [up, down, side or none,
## whether it stands at the other long wall]. cells = the part's own, taken(cell).
static func pod_way(cells: Array, taken: Callable) -> Array:
	var open := func(d: Vector3i) -> bool:
		return cells.all(func(c: Vector3i) -> bool: return not taken.call(c + d))
	if open.call(Vector3i.UP):
		return ["up", false]
	if open.call(Vector3i.DOWN):
		return ["down", false]
	var wall := Vector3i.LEFT if (cells[0] as Vector3i).x == (cells[-1] as Vector3i).x else Vector3i.FORWARD
	if open.call(wall):
		return ["side", false]
	if open.call(-wall):
		return ["side", true]
	return ["none", false]


## The armour to take away so that a pod gets out, [] when every way it could
## take holds something else too. at = cell -> index into entries.
static func pod_plates(own: Array, at: Dictionary, entries: Array) -> Array:
	var wall := Vector3i.LEFT if (own[0] as Vector3i).x == (own[-1] as Vector3i).x else Vector3i.FORWARD
	for d: Vector3i in [wall, -wall, Vector3i.UP, Vector3i.DOWN]:
		var hit := own.map(func(c): return c + d).filter(func(q): return at.has(q))
		if hit.all(func(q): return entries[at[q]][0] == "armor"):
			return hit
	return []


## The design's rule checks. errors (STOP texts) and warnings (ADVICE texts)
## as before, plus issues: one per problem with WHERE it is, for the
## builder's marks: {kind, sev, tag (two words on the grid), text (what is
## wrong and what fixes it), cells (Vector3i to mark), fix ({} or
## {"doors": [Vector4i]} / {"part": type, "at": Vector3i})}, STOP first.
## Ghosts never count as parts (vision 2026-12-23): every check reads the
## ship as built. Only OVERLAP looks at them, and ONLY A GHOST names one.
static func check(d: Dictionary) -> Dictionary:
	var cells: Array = d.cells.filter(func(c): return not is_ghost(c))
	var ghosts: Array = d.cells.filter(is_ghost)
	var issues := []
	var add := func(kind: String, sev: int, tag: String, text: String, where := [], fix := {}) -> void:
		issues.append({"kind": kind, "sev": sev, "tag": tag, "text": text, "cells": where, "fix": fix})
	var at := {}
	var overlaps := []
	for i in cells.size():
		for p in covered(cells[i]):
			if at.has(p):
				overlaps.append(p)
			at[p] = i
	var ghost_at := {}
	for g in ghosts:
		for p in covered(g):
			if at.has(p) or ghost_at.has(p):
				overlaps.append(p)
			ghost_at[p] = true
	if overlaps.size() > 0:
		add.call("overlap", STOP, "OVERLAP", "%d cell(s) hold two parts at once: remove one of them." % overlaps.size(), overlaps)
	var n := {}
	for c in cells:
		n[Defs.family(c[0])] = n.get(Defs.family(c[0]), 0) + 1
	var only_ghost := func(brain: bool) -> Array:
		var out := []
		for g in ghosts:
			if (g[0] in Defs.BRAINS) if brain else (Defs.family(g[0]) == "reactor"):
				out.append_array(covered(g))
		return out
	if n.get("helm", 0) + n.get("bridge", 0) + n.get("command", 0) == 0:
		var gb: Array = only_ghost.call(true)
		if gb.is_empty():
			add.call("no_brain", STOP, "NO COCKPIT", "No cockpit, bridge or command deck: nobody can fly it. Add a Cockpit (Command tab).")
		else:
			add.call("no_brain", STOP, "ONLY A GHOST", "The only cockpit is a ghost: build at least one for real (Ghost off, place it again).", gb)
	if n.get("reactor", 0) == 0:
		var gr: Array = only_ghost.call(false)
		if gr.is_empty():
			add.call("no_reactor", STOP, "NO REACTOR", "No reactor: no power, and the ship counts as dead. Add a Reactor (Power & drive).")
		else:
			add.call("no_reactor", STOP, "ONLY A GHOST", "The only reactor is a ghost: build at least one for real (Ghost off, place it again).", gr)
	if n.get("thruster", 0) == 0:
		if n.get("dock", 0) > 0:
			add.call("base", ADVICE, "BASE", "No thrusters: this is a base (it has a dock), it stays where it is.")
		else:
			var spots := thrust_spots(d.cells)
			var marked := []
			for q in spots:
				marked.append_array([q, q + Vector3i(0, 0, 1)])
			add.call("no_thrust", STOP, "NO THRUSTERS", "No thrusters: it cannot move (it drifts). Add Thrusters (Power & drive) at the back, nozzles out%s." % (": the marked spots are a good place (Fix adds them)" if not spots.is_empty() else ""),
				marked, {"part": "thruster", "at": spots[0], "also": spots.slice(1)} if not spots.is_empty() else {})
	elif d.get("category", "") != "Base" and not cells.any(func(c): return (c.size() <= 7 or not c[7]) and (Defs.family(c[0]) == "booster" or (Defs.family(c[0]) == "thruster" and float(Defs.MODULES[c[0]].get("boost", 0.0)) > 1.0))):
		add.call("no_boost", ADVICE, "NO BOOST", Keybinds.fmt("Nothing boosts: large thrusters never do, so {cruise} does nothing in a fight. Thrusters, small thrusters and boosters (Power & drive) do."))
	if n.get("thruster", 0) > 0 and d.get("category", "") != "Base":
		# Cosmoteer: the ship moves only the ways its thrusters push.
		var dirs := {}
		for c in cells:
			if Defs.family(c[0]) != "thruster" or c[7]:
				continue
			dirs[thruster_push(c)] = true
			for nz in nozzles(c):
				dirs[-nz] = true
		var pair := func(ways: Array) -> Array:
			return push_spots(d.cells, ways) if overlaps.is_empty() and ghosts.is_empty() else []
		var spots_of := func(put: Array) -> Array:
			return put.reduce(func(acc, e): return acc + covered(e), [])
		if not dirs.has(Vector3i(0, 0, 1)):
			var put: Array = pair.call(["back"])
			add.call("thrust_back", ADVICE, "NO REVERSE", "Nothing pushes backwards: it brakes and backs off slowly. %s" % (
				"Fix adds %s that push back at the marked spots." % ("Thrusters" if put.size() > 1 else "a Thruster") if not put.is_empty() else "Add a Thruster that pushes back, nozzle to the front."),
				spots_of.call(put), {"put": put} if not put.is_empty() else {})
		if not (dirs.has(Vector3i(1, 0, 0)) and dirs.has(Vector3i(-1, 0, 0))):
			var ways := ["left", "right"].filter(func(w): return not dirs.has(Vector3i(FACING_DIRS[w])))
			var put: Array = pair.call(ways)
			add.call("thrust_side", ADVICE, "NO STRAFE", ("Nothing pushes %s: it strafes slowly that way. " + ("Fix adds Thrusters at the marked spots." if not put.is_empty() else "Add a Thruster on the other flank.")) % ("left or right" if not (dirs.has(Vector3i(1, 0, 0)) or dirs.has(Vector3i(-1, 0, 0))) else ("left" if not dirs.has(Vector3i(-1, 0, 0)) else "right")),
				spots_of.call(put), {"put": put} if not put.is_empty() else {})
	for g in storage_zones(cells):
		if not zone_ok(cells, g):
			var zc := []
			for gi in g:
				zc.append_array(covered(cells[gi]))
			add.call("storage_small", ADVICE, "STORAGE TOO SMALL", "This storage is %d cell(s): a storage room needs at least 2 x 2 cells. Drag it bigger (Shift+drag)." % g.size(), zc)
	# Armour must sit on the ship, not hang off it by one face.
	var occ := {}
	for i in cells.size():
		if not cells[i][7]:
			for q in covered(cells[i]):
				occ[q] = i
	var loose_armour := []
	for i in cells.size():
		var c: Array = cells[i]
		if Defs.family(c[0]) != "armor" or c[7]:
			continue
		var p := Vector3i(c[1], c[2], c[3])
		var touch := 0
		var holds := false
		for dv in Doorways.SIX:
			if occ.has(p + dv):
				touch += 1
				if Defs.family(cells[occ[p + dv]][0]) != "armor":
					holds = true
		if touch == 0 or (c[0] == "armor" and not holds and touch <= 1):
			loose_armour.append(p)
	if not loose_armour.is_empty():
		add.call("armour_loose", ADVICE, "LOOSE ARMOUR", "%d armour cell(s) barely touch the ship: armour should cover something." % loose_armour.size(), loose_armour)
	var deck := 0
	for c in cells:
		if c[2] == 0 and Defs.family(c[0]) != "armor":
			deck += 1
	if deck == 0 and not cells.is_empty():
		add.call("no_deck0", STOP, "NO CREW DECK", "Nothing on the CREW DECK: crew have nowhere to stand.")
	# Connected to the helm, face to face.
	var seen_held := held_parts(cells)
	if not seen_held.is_empty():
		var loose := []
		for i in cells.size():
			if not seen_held.has(i):
				loose.append_array(covered(cells[i]))
		if not loose.is_empty():
			add.call("loose", STOP, "NOT ATTACHED", left_behind(cells.size() - seen_held.size()) + " when you fly. Join %s to the ship face to face." % ("it" if cells.size() - seen_held.size() == 1 else "them"), loose)
	# Guns that face into their own hull cannot fire straight ahead.
	for i in cells.size():
		var c: Array = cells[i]
		if is_weapon(c[0]) and gun_arc_deg(c[0]) < 180.0 and not (c.size() > 7 and c[7]) and gun_blocked(cells, at, i):
			add.call("gun_into_hull", ADVICE, "GUN BLOCKED", "%s faces into its own hull: turn it (F) or move it to the edge." % _plain(c[0]), covered(c))
	# The heart and the brain: warn when exposed on the outer hull, and once a
	# ram can be built, when its blow at the bow gets to them.
	var rammed := []
	for c in cells:
		if Defs.family(c[0]) in ["helm", "bridge", "command", "reactor"]:
			var open := 0
			for p in covered(c):
				for dv in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
					if not at.has(p + dv):
						open += 1
			if open > 0:
				add.call("exposed", ADVICE, "EXPOSED", "%s is on the outer hull: one volley there ends the ship. Wrap it in hull or armour." % _plain(c[0]), covered(c))
			elif bow_breakers() and ram_reaches(occ, c):
				rammed.append(c)
	if not rammed.is_empty():
		var at_risk := []
		for c in rammed:
			at_risk.append_array(covered(c))
		add.call("ram_reach", ADVICE, "A RAM OR CHARGE REACHES THIS", "%s: in the first %d rooms from the front, as deep as either breaks. Put one more room or armour in front." % [_each_once(rammed), Defs.RAM_ROOMS], at_risk)
	# A straight line of bare rooms is a tunnel for every piercing shot: the
	# ship dies while it still looks whole (Redoubt, Citadel). The front counts
	# for everyone, most shots come from there; ours under Defensive owe it on
	# all four sides (PresetAudit).
	for c in cells:
		if c[0] in Defs.BRAINS and not c[7]:
			var bare: Dictionary = open_lines(cells, occ, c)
			if bare.has("the front"):
				add.call("open_line", ADVICE, "OPEN LINE", "A shot from the front meets no armour and no shield on its way to the %s: %s from there can end the ship. Put one block of armour in between.%s" % [_plain(c[0]).to_lower(), "one shell" if float(Defs.MODULES[c[0]].hp) <= 120.0 else "a few shells", " An armour nose or wedge is too thin to count." if bare["the front"].any(func(q): return Defs.MODULES[cells[occ[q]][0]].has("shape")) else ""], bare["the front"])
				continue
			var thin := thin_columns(cells, occ, c)
			if not thin.is_empty():
				add.call("thin_column", ADVICE, "THIN COLUMN before the %s" % _plain(c[0]).to_lower(), "The %s %d armour, the best has %d. Shots from the front drill one column at a time. Move one plate over." % [
					"%s one has" % thin.thin[0] if thin.thin.size() == 1 else "%s ones have" % " and ".join(PackedStringArray(thin.thin)), thin.least, thin.most], thin.cells)
	# Bricks (vision + weapons sims): one shield arc that guards every gun,
	# the brain and the reactor leaves no weak side to flank, so fights
	# stall. A hint, not a block: presets should teach better.
	if brick_arc(cells, at) != "":
		add.call("brick", ADVICE, "NO WEAK SIDE", "Shield bubbles guard every side a gun, the cockpit or the reactor shows: enemies have no weak spot to go for. Leave a flank, the stern or a system outside the bubbles.")
	# Pilot guns shoot straight ahead: warn when a part sits in front.
	for c in cells:
		if is_weapon(c[0]) and c[4] == "helm":
			var p := Vector3i(c[1], c[2], c[3])
			for k in range(1, 30):
				if at.has(p + Vector3i(0, 0, -k)):
					add.call("pilot_gun_blocked", ADVICE, "LINE BLOCKED", "The pilot's %s is blocked by a part in front of it: pilot guns fire straight ahead." % _plain(c[0]), covered(c) + [p + Vector3i(0, 0, -k)])
					break
	# Not one gun can shoot: a fault, not six ticks and a folded tip (cold run
	# of 29 Dec). One blocked gun among good ones stays a tip.
	var shooters := cells.filter(func(c): return is_weapon(c[0]) and Defs.WEAPONS.get(Defs.MODULES[c[0]].get("weapon", ""), {}).get("kind", "") != "tractor")
	if not shooters.is_empty():
		var stuck := {}
		for it in issues:
			if it.kind in ["gun_into_hull", "pilot_gun_blocked"]:
				stuck[it.cells[0]] = true
		if shooters.all(func(c): return stuck.has(covered(c)[0])):
			issues.assign(issues.filter(func(it): return not it.kind in ["gun_into_hull", "pilot_gun_blocked"]))
			var one: bool = shooters.size() == 1
			add.call("no_gun_fires", STOP, "NO GUN CAN FIRE", "%s into your own ship. Put one where no part of it stands in front." % ("The only gun shoots" if one else ("Both guns shoot" if shooters.size() == 2 else "All %d guns shoot" % shooters.size())),
				shooters.reduce(func(acc, c): return acc + covered(c), []))
	# Cosmoteer: thrusters need clear space behind the nozzle, guns need a
	# way out of the hull.
	for c in cells:
		var p := Vector3i(c[1], c[2], c[3])
		if has_nozzle(c[0]):
			if exhaust_blocked(c, at, at[Vector3i(c[1], c[2], c[3])]):
				add.call("exhaust", STOP, "EXHAUST BLOCKED", "%s points its exhaust into the ship: every nozzle needs a clear line out to space." % _plain(c[0]), covered(c) + exhaust_cells(c).filter(func(q): return at.has(q)))
		# Big shields project from the skin: no part outward of their facing.
		if Defs.MODULES[c[0]].get("outside", false):
			var out := Vector3i(arc_dir_of(c).round())
			var blocked := false
			for q in covered(c):
				for k in range(1, 4):
					var j: int = at.get(q + out * k, -1)
					if j >= 0 and j != at[q]:
						blocked = true
			if blocked:
				add.call("big_shield", STOP, "SHIELD COVERED", "Big shield must sit on the outer hull, nothing in front of its face (small shields work through hull).", covered(c))
		if is_weapon(c[0]) and c[4] != "helm":
			var free := 0
			for dv in Doorways.SIX:
				if not at.has(p + dv):
					free += 1
			if free == 0:
				add.call("gun_buried", ADVICE, "GUN BURIED", "The gunner's %s is buried: it needs an open side to shoot." % _plain(c[0]), covered(c))
	# A drone that flies outside needs one side of its bay on the outer hull
	# (specs/drones-plan.md, call 7).
	for c in cells:
		if DroneGate.needs(c[0]) and DroneGate.of(covered(c), func(q): return at.has(q)).is_empty():
			var off := DroneGate.armour_in_way(covered(c), at, cells)
			add.call("no_way_out", STOP, "NO WAY OUT", "%s can't leave the ship: one side of its %s needs a clear line out to space.%s" % ["Its mine" if DroneGate.what(c[0]) == "mine" else _plain(c[0]), "rack" if DroneGate.what(c[0]) == "mine" else "bay", " Fix takes away the armour in its way." if not off.is_empty() else ""],
				covered(c), {"clear": off} if not off.is_empty() else {})
		# A boarding pod takes any free side, roof and floor too (pod_way). Closed in
		# all round it flew out through the hull (28 Dec).
		if c[0] == "pod" and pod_way(covered(c), func(q): return at.has(q))[0] == "none":
			var plates := pod_plates(covered(c), at, cells)
			add.call("no_way_out", STOP, "NO WAY OUT", "The pod can't leave the ship: one side of its bay, the roof or the floor needs to be open to space.%s" % (" Fix takes away the armour in its way." if not plates.is_empty() else ""),
				covered(c), {"clear": plates} if not plates.is_empty() else {})
	# Parts that can never work where they stand (specs/builder-hidden-wave-plan.md).
	var cls := class_of(cells)
	for c in cells:
		var bad := useless(c, at, "Base" if d.get("base", false) else cls, func(q): return _plain(cells[at[q]][0]))
		if not bad.is_empty():
			add.call(bad.kind, bad.sev, bad.tag, bad.text, covered(c))
	var weak := weak_drive(cells)
	if weak != Vector2i.ZERO:
		var own := []
		for c in cells:
			if int(Defs.MODULES[c[0]].get("jump", 0)) > 0:
				own.append_array(covered(c))
		add.call("jump_weak", STOP, "JUMP DRIVE TOO SMALL", weak_say(weak), own)
	# Classes are size names only (G 2026-12-09 Q17): no hints tied to a class.
	# G 17 Dec: leaving out the medbay is a builder warning, except on shuttles
	# (their stats line says it instead, respawn_line).
	match respawn_kind(d):
		"none":
			add.call("no_medbay", ADVICE, "NO MEDBAY", "Nobody can come back at this base.")
		"cockpit":
			if not class_of(cells) in ["Shuttle", CLASS_BELOW]:
				var spot = medbay_spot(d.cells) if overlaps.is_empty() else null
				add.call("no_medbay", ADVICE, "NO MEDBAY", "Crew come back at a CLONE COCKPIT: 1 min each in a fight, no healing, and it drains the cockpit.%s" % (
					" Fix adds a Medbay S at the marked spot." if spot != null else ""),
					covered(spot) if spot != null else [], {"part": "medbay_s", "at": Vector3i(spot[1], spot[2], spot[3]), "rot": spot[6]} if spot != null else {})
	# An old ship may still carry a Mending drone: it did a person's work by itself (G: no automation).
	for c in cells:
		if BayDrones.shelved(c[0]) and not c[7]:
			add.call("bay_stays_off", ADVICE, "MENDING DRONE", "Its bay does not start in a match: people mend. Take it off, or put a storage room there.", covered(c))
	# A fabricator fetches its Ferrite from the hold only through a shared wall.
	for c in cells:
		if c[0] != Fabricator.PART:
			continue
		var beside := false
		for p in covered(c):
			for dv in [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
				var j: int = at.get(p + dv, -1)
				beside = beside or (j >= 0 and Defs.family(cells[j][0]) == "cargo")
		if not beside:
			add.call("fab_alone", ADVICE, "NO STORAGE BESIDE IT", "No storage room touches the fabricator, so somebody must carry its Ferrite to it by hand.", covered(c))
	# Outer hatches (G 2026-12-09): mandatory, on the outside of the hull;
	# the only way crew get on and off (boarders can't use them).
	var hatches := 0
	for c in cells:
		if c[0] != "hatch":
			continue
		hatches += 1
		var hp := Vector3i(c[1], c[2], c[3])
		var outside := false
		for dv in Doorways.SIX:
			if not at.has(hp + dv):
				outside = true
		if not outside:
			add.call("hatch_buried", ADVICE, "HATCH BURIED", "This outer hatch is buried: put it on the outside of the hull.", [hp])
	var has_brain: bool = n.get("helm", 0) + n.get("bridge", 0) + n.get("command", 0) + n.get("core_s", 0) > 0
	if hatches == 0 and not cells.is_empty() and has_brain and overlaps.is_empty():
		var spot = hatch_spot(cells, d)
		if spot != null and ghost_at.has(spot):
			spot = hatch_spot(d.cells, d)   # never on top of a planned part
		add.call("no_hatch", STOP, "NO HATCH", "No outer hatch: crew can't get on or off the ship. The first hatch is free%s." % (": the marked spot is a good place (Fix adds it)" if spot != null else ""),
			[spot] if spot != null else [], {"part": "hatch", "at": spot} if spot != null else {})
	# Doors (Cosmoteer): every room crew must reach needs a way in. Rooms
	# boxed in by armour on all sides can never get a door: say that too.
	if overlaps.is_empty() and not cells.is_empty():
		var have: Array = Doorways.of_design(d)
		var lost: Array = Doorways.unreachable(cells, have)
		if not lost.is_empty():
			var sealed: Array = Doorways.unreachable(cells, Doorways.every_spot(cells))
			var wanted: Array = Doorways.complete(cells, have).filter(func(k): return not have.has(k))
			var shut := []
			var names := {}
			for i in lost:
				if cells[i][0] in NO_WAY:
					continue
				if not seen_held.is_empty() and not seen_held.has(i):
					continue   # NOT ATTACHED says it already
				var nm := _plain(cells[i][0])
				if i in sealed and Defs.family(cells[i][0]) == "hull":
					# A corridor nobody can walk into harms nothing aboard: advice,
					# in plain words (vision 2026-12-19: "make room for a corridor"
					# told about a corridor was circular).
					add.call("cut_off", ADVICE, "CUT OFF", "Corridor nobody can walk into: no door spot joins it to the ship. Join it to another corridor or room, or remove it.", covered(cells[i]))
				elif i in sealed:
					var way = skin_path(cells, i)
					if way != null:
						# Cold run 1 (2026-12-19): built against the grey skin,
						# which is armour: one skin cell turned corridor joins it.
						add.call("sealed", STOP, "BOXED IN", "%s is behind armour you placed: crew can't get through armour. Fix opens a corridor through it." % _plain(cells[i][0]), covered(cells[i]), {"part": "hull", "at": way[0], "also": way.slice(1)})
					else:
						add.call("sealed", STOP, "BOXED IN", "%s is boxed in: no door can reach it. Make room for a corridor (hull) next to it, or move it." % nm, covered(cells[i]))
				else:
					shut.append_array(covered(cells[i]))
					if Defs.family(cells[i][0]) != "hull":
						names[_plain_low(cells[i][0])] = true
			if not shut.is_empty():
				var nl: Array = names.keys()
				var what := ", ".join(nl.slice(0, 3)) + (" and more" if nl.size() > 3 else "")
				add.call("no_door", STOP, "NO DOOR", "Crew can't walk to the striped area%s: it needs doors. %s" % [
					(" (" + what + ")") if what != "" else "",
					("Fix adds the %s of the shortest walk." % ("door" if wanted.size() == 1 else "%d doors" % wanted.size())) if not wanted.is_empty() else "Press D and click a wall to build one."],
					shut, {"doors": wanted} if not wanted.is_empty() else {})
	var pilot_guns := cells.filter(_is_pilot_gun)
	# Ion and EMP switch things off and hardly break anything: alone they win no fight.
	var armed := cells.filter(func(c): return is_weapon(c[0]) and not (c.size() > 7 and c[7]) and Defs.WEAPONS.get(Defs.MODULES[c[0]].get("weapon", ""), {}).get("kind", "") != "tractor")
	if not armed.is_empty() and armed.all(func(c): return Defs.WEAPONS.get(Defs.MODULES[c[0]].get("weapon", ""), {}).get("effect", "") in ["ion", "emp"]):
		add.call("no_breaker", ADVICE, "TOO LITTLE DAMAGE", "Your guns switch things off but hardly break anything. Add a laser, cannon or rocket.", armed.reduce(func(acc, c): return acc + covered(c), []))
	Wave2Checks.run(cells, at, add)
	# Every gun a gunner's: LMB at the helm fires nothing (cold run 3).
	var real_guns := cells.filter(func(c): return is_weapon(c[0]) and not (c.size() > 7 and c[7]))
	if not real_guns.is_empty() and pilot_guns.is_empty():
		add.call("no_pilot_gun", ADVICE, "NO PILOT GUN", "The pilot has no gun: alone, this ship can't shoot. Give one gun to P.")
	# Every gun is the pilot's on a ship so big that they miss: said on the card
	# of the gun only, until 0 of 8 shots hit a ship that held still (29 Dec).
	if not real_guns.is_empty() and pilot_guns.size() == real_guns.size() and pilot_guns.any(func(c): return scatters(c[0])) \
			and is_equal_approx(Defs.helm_scatter(at.size()), Defs.HELM_SPREAD_MAX) and not d.get("base", false):
		add.call("pilot_scatter", ADVICE, "PILOT GUNS SCATTER", "On a ship this big they miss far targets. A gunner's guns do not: pick the gun, set WHO FIRES IT to 1, click the old one.", pilot_guns.reduce(func(acc, c): return acc + covered(c), []))
	# A mining laser without anybody to run it stays dark, and nothing in the
	# match says why (QA in the Forge, 28 Dec).
	var idle := [] if d.get("base", false) else cells.filter(func(c): return Defs.family(c[0]) == "mining" and not (c.size() > 7 and c[7]) and CrewNeed.nobody_mines(cells, c))
	if not idle.is_empty():
		var all_idle: bool = idle.size() == cells.filter(func(c): return Defs.family(c[0]) == "mining").size()
		add.call("no_miner", ADVICE, "NOBODY CAN MINE" if all_idle else "NOBODY RUNS THIS MINING LASER",
			"Put a mining laser in reach of the cockpit (%d cells, middle to middle)." % ControlLinks.HELM_MINING_LINK if all_idle else "Move it in reach of the cockpit (%d cells, middle to middle)." % ControlLinks.HELM_MINING_LINK,
			idle.reduce(func(acc, c): return acc + covered(c), []))
	# One person can sit at everything and still not feed it (vision 24 Dec). A
	# ship that simply needs two gets no tip: CREW NEEDED says that.
	var need := CrewNeed.of(cells)
	if need.n == 2 and need.carry:
		add.call("too_much", ADVICE, "TOO MUCH TO CARRY", "Alone, the guns run dry. Fewer guns, or a second person.")
	# Guns that eat rounds, and no storage room a dock may fill with spares
	# (economy + vision 2026-12-23: one room always stays free for cargo).
	if real_guns.any(func(c): return Supply.ammo_kind(c[0]) != "") and class_of(cells) != "Shuttle" and not d.get("base", false):
		var rooms := storage_zones(cells.filter(func(c): return not (c.size() > 7 and c[7]))).size()
		if Storage.round_rooms(rooms) == 0:
			add.call("no_spare_rounds", ADVICE, "NO SPARE ROUNDS", "Cannons and rockets have only the rounds inside them. %s: docks fill one with spare rounds, one stays free for cargo." % ("Add a second storage room" if rooms == 1 else "Add two storage rooms"))
	var s := stats(d)
	# Slow for its size, with the number (cold run 3: a corvette on one
	# thruster crawled at 5 m/s and nothing said so).
	var pushers := cells.filter(func(c): return has_nozzle(c[0]) and not (c.size() > 7 and c[7]))
	if not pushers.is_empty() and float(s.top_speed) < Defs.SLOW_TIP_SPEED:
		add.call("slow", ADVICE, "SLOW", "%s m/s forward. %s for a ship this size: add thrusters at the back." % [String.num(s.top_speed, 0), "One thruster" if pushers.size() == 1 else "%d thrusters" % pushers.size()])
	# Guns that stay off are a fault, not advice (vision 24 Dec).
	if s.cp_cost > s.cp_supply:
		add.call("cp", STOP, "GUNS STAY OFF" if not real_guns.is_empty() else "PARTS STAY OFF", "This ship needs %d Command Points, a full crew gives %d. %s." % [s.cp_cost, s.cp_supply, more_cp(cells)])
	if real_guns.is_empty() and n.get("thruster", 0) > 0 and not d.get("category", "") in ["Farming", "Scouting", "Base"] \
			and not cells.any(func(c): return c[0] in ["ram", "charge", "mines", "saw", "grinder", "pod", "dock_spike", "mining", "drones_fight"]):   # it fights or works another way
		add.call("no_gun", ADVICE, "NO GUN", "This ship can't shoot. Add a gun (Weapons), unless it only hauls or scouts.")
	# Must-fix first; then tips one click solves, tips with a place on the
	# grid, general ones (cold run 6: the only tip with a Fix was the sixth).
	var sorted := []
	for want in 5:
		sorted.append_array(issues.filter(func(it): return issue_rank(it) == want))
	issues.assign(sorted)
	var errors := []
	var warnings := []
	for it in issues:
		(errors if it.sev == STOP else warnings).append(it.text)
	return {"errors": errors, "warnings": warnings, "issues": issues}


## The order of CHECKS. NO GUN stands with the first tips; NO REVERSE and NO
## STRAFE do not, though they have a Fix: most small ships fly without.
static func issue_rank(it: Dictionary) -> int:
	if it.sev == STOP:
		return 0
	if it.kind == "open_line":   # it can cost the ship at one blow: first of the tips (vision, 29 Dec)
		return 1
	if tip_first(it):
		return 2
	return 3 if not it.cells.is_empty() else 4


## A tip that shows, with its mark, before anybody opens the tips.
static func tip_first(it: Dictionary) -> bool:
	return it.kind in ["no_gun", "open_line", "storage_small"] or (not it.fix.is_empty() and not it.fix.has("put"))


## Ways out of too few Command Points, the cheapest first, each of them
## enough: a gunner costs nothing, then what to take off, then what to build.
static func more_cp(cells: Array) -> String:
	var cp := cp_of(cells)
	var gap := cp.x - cp.y
	var brain := 0
	for c in cells:
		brain = maxi(brain, int(Defs.MODULES[c[0]].get("cp_supply", 0)))
	var lost := brain - roundi(brain * Defs.CLONE_CP) if _clone(cells) else 0
	var ways := []
	var idle := cells.filter(func(c): return is_weapon(c[0]) and c[4] == "helm").size()
	var free := mini(idle, SEAT_ORDER.filter(func(q): return q.begins_with("gun")).size() + 1 - seats_of(cells).size())
	var want := ceili(float(gap) / Defs.CP_PER_PLAYER)
	if want <= free:
		ways.append(("give one gun to a gunner (+%d)" if want == 1 else "give %d guns to gunners of their own (+%%d each)" % want) % Defs.CP_PER_PLAYER)
	ways.append(_take_off(cells, gap))
	if lost >= gap:
		ways.append("build a Medbay S (without one the cockpit gives less)")
	else:
		for t in ["bridge", "command"]:
			if int(Defs.MODULES[t].cp_supply) - brain + lost >= gap:
				ways.append("build a %s (%d)" % [_plain(t), int(Defs.MODULES[t].cp_supply)])
				break
	var out := ", or ".join(PackedStringArray(ways.slice(0, 2)))
	return out[0].to_upper() + out.substr(1)


## "take off a Halberd beam (10)": the fewest parts of one kind that make
## room for `gap` points, guns before the rest, the smallest that does it.
static func _take_off(cells: Array, gap: int) -> String:
	var n := {}
	for c in cells:
		if not is_ghost(c) and not BayDrones.shelved(c[0]) and int(Defs.MODULES[c[0]].get("cp", 0)) > 0:
			n[c[0]] = n.get(c[0], 0) + 1
	var best := ""
	var least := [INF, INF, INF]
	for t in n:
		var each := int(Defs.MODULES[t].cp)
		var k := ceili(float(gap) / each)
		var cost := [k, 0 if is_weapon(t) else 1, each]
		if k <= n[t] and cost < least:
			best = t
			least = cost
	if best == "":
		return "take off parts worth %d" % gap
	var each := int(Defs.MODULES[best].cp)
	return "take off a %s (%d)" % [_plain(best), each] if least[0] == 1 else "take off %d x %s (%d each)" % [least[0], _plain(best), each]


## [Command Points the parts need, what a full crew gives].
static func cp_of(cells: Array) -> Vector2i:
	var need := 0
	var brain := 0
	for c in cells:
		if is_ghost(c):
			continue
		need += int(Defs.MODULES[c[0]].get("cp", 0)) if not BayDrones.shelved(c[0]) else 0
		brain = maxi(brain, int(Defs.MODULES[c[0]].get("cp_supply", 0)))
	if _clone(cells):
		brain = roundi(brain * Defs.CLONE_CP)
	return Vector2i(need, brain + seats_of(cells).size() * Defs.CP_PER_PLAYER)


## Where Thrusters that push these ways fit (the Fix of NO REVERSE and NO
## STRAFE): on the cockpit's deck, touching the ship, exhaust out to space,
## in nobody's exhaust and no gun's line. Back pushers come as a pair, one
## each side; for a side, one on the flank it pushes away from. Entries, or
## [] when a way finds no spot.
static func push_spots(cells: Array, ways: Array) -> Array:
	var at := owners(cells)
	var keep := {}
	var brain = null
	for c in cells:
		if has_nozzle(c[0]):
			for q in exhaust_ray(c):
				keep[q] = true
		if is_weapon(c[0]):
			var ahead := Vector3i(0, 0, -1) if str(c[4]) == "helm" else Vector3i(arc_dir_of(c).round())
			for q in covered(c):
				for k in range(1, 30):
					keep[q + ahead * k] = true
		if works_ahead(c[0]):
			for q in ahead_cells(c):
				keep[q] = true
		if DroneGate.needs(c[0]):
			var g := DroneGate.of(covered(c), func(q): return at.has(q))
			for q in DroneGate.lane(g):
				keep[q] = true
		if c[0] == "hatch":   # crew step out here
			for dv in Doorways.SIX:
				keep[Vector3i(c[1], c[2], c[3]) + dv] = true
		if c[0] in Defs.BRAINS and brain == null:
			brain = Vector3i(c[1], c[2], c[3])
	if brain == null:
		return []
	# Nothing further forward than the first ram spike: what touches first counts.
	var bow := -(1 << 20)
	var rams := cells.filter(func(c): return c[0] == "ram" and not is_ghost(c)).map(func(c): return int(c[3]))
	if not rams.is_empty():
		bow = rams.min()
	var lo := Vector3i(1 << 20, 0, 1 << 20)
	var hi := Vector3i(-(1 << 20), 0, -(1 << 20))
	for p: Vector3i in at:
		if p.y == brain.y:
			lo = Vector3i(mini(lo.x, p.x), 0, mini(lo.z, p.z))
			hi = Vector3i(maxi(hi.x, p.x), 0, maxi(hi.z, p.z))
	var mid := (lo.x + hi.x) * 0.5
	var out := []
	for way: String in ways:
		var push := Vector3i(FACING_DIRS[way])
		var turned := 1 if push.x != 0 else 0
		var spots := []   # [score, entry]
		for x in range(lo.x - 2, hi.x + 3):
			for z in range(lo.z - 2, hi.z + 3):
				var e := ["thruster", x, brain.y, z, "", way, turned, false]
				var mine := covered(e)
				if mine.any(func(q): return at.has(q) or keep.has(q) or q.z < bow):
					continue
				if out.any(func(o): return covered(o).any(func(q): return q in mine) or exhaust_ray(o).any(func(q): return q in mine)):
					continue
				var ray := exhaust_ray(e)
				if ray.any(func(q): return at.has(q) or out.any(func(o): return q in covered(o))):
					continue
				# It must hold on to the ship; armour beside a room is enough.
				var touch := 0
				for q in mine:
					for dv in Doorways.SIX:
						if at.has(q + dv):
							touch += 1
				if touch == 0:
					continue
				var middle := Vector2(mine[0].x + mine[-1].x, mine[0].z + mine[-1].z) * 0.5
				var score := -2.0 * touch
				if push.z != 0:
					score += absf(middle.y - lo.z) * 0.5 - absf(middle.x - mid) * 0.4   # near the bow, out to the sides
				else:
					score += absf(middle.y - (lo.z + hi.z) * 0.5) * 0.5   # midships: it slides without turning
				spots.append([score, e, middle])
		spots.sort_custom(func(a, b): return a[0] < b[0] if not is_equal_approx(a[0], b[0]) else (a[1][3] < b[1][3] if a[1][3] != b[1][3] else a[1][1] < b[1][1]))
		if spots.is_empty():
			return []
		if push.z == 0:
			out.append(spots[0][1])
			continue
		# A pair: the best spot whose mirror image is free too, else one alone.
		var found := false
		for s in spots:
			for o in spots:
				if is_equal_approx(o[2].x, 2.0 * mid - s[2].x) and o[1][3] == s[1][3] and absf(s[2].x - o[2].x) >= 1.0:
					out.append_array([s[1], o[1]])
					found = true
					break
			if found:
				break
		if not found:
			out.append(spots[0][1])
	return out


static func _is_pilot_gun(c: Array) -> bool:
	return is_weapon(c[0]) and str(c[4]) == "helm" and not is_ghost(c)


## Volleys the pilot's guns have in the cockpit's battery before someone must
## carry a fresh one, 0 = no pilot guns.
static func pilot_volleys(cells: Array) -> int:
	if not cells.any(_is_pilot_gun):
		return 0
	var bat := 0
	for c in cells:
		if not is_ghost(c) and int(Defs.MODULES[c[0]].get("cp_supply", 0)) > 0:
			bat = maxi(bat, roundi(Supply.capacity(c[0])))
	return int(floor(bat / Supply.PILOT_VOLLEY_COST))


## Must-haves for the builder's top strip: name -> true when the ship has it.
static func must_haves(cells: Array, issues: Array) -> Array:
	var kinds := {}
	for it in issues:
		kinds[it.kind] = true
	return [
		["Cockpit", not kinds.has("no_brain") and not cells.is_empty()],
		["Reactor", not kinds.has("no_reactor") and not cells.is_empty()],
		["Thrusters", not kinds.has("no_thrust") and not cells.is_empty()],
		["Hatch", not kinds.has("no_hatch") and cells.any(func(c): return Defs.family(c[0]) == "hatch" and not is_ghost(c))],
		["Doors", not (kinds.has("no_door") or kinds.has("sealed")) and not cells.is_empty()],
		["Attached", not kinds.has("loose") and not cells.is_empty()],
	]


## How crew come back on this ship: "medbay", "cockpit" (a CLONE COCKPIT: no
## medbay built) or "none" (a base without one, or no cockpit yet: ""). Ghosts
## are only planned, so they do not count (as Respawn.clone_cockpit).
static func respawn_kind(d: Dictionary) -> String:
	var built: Array = d.cells.filter(func(c): return not (c.size() > 7 and c[7]))
	if built.any(func(c): return Defs.family(c[0]) == "medbay"):
		return "medbay"
	if class_of(built) == "Base":
		return "none"
	return "cockpit" if built.any(func(c): return c[0] in Defs.BRAINS) else ""


## The same in one plain line for the stats ("" = nothing to say yet).
static func respawn_line(d: Dictionary) -> String:
	match respawn_kind(d):
		"medbay": return "medbay, %d s each in a fight" % roundi(Defs.RESPAWN_QUEUE)
		"cockpit": return "CLONE COCKPIT, 1 min each in a fight"
		"none": return "none, no medbay"
	return ""


## Where a Medbay S fits (the NO MEDBAY Fix): two free cells or armour against
## the ship, clear of exhausts and gun lines and not out at the bow, or else
## two corridor cells crew can do without. Every room stays reachable. The
## snuggest, then nearest to the cockpit. A design entry, or null.
static func medbay_spot(cells: Array):
	var lay := Doorways._layout(cells)
	var at: Dictionary = lay[0]
	var types: Array = lay[1]
	if at.is_empty():
		return null
	var keep := {}
	var brain = null
	for c in cells:
		if has_nozzle(c[0]):
			for q in exhaust_cells(c):
				keep[q] = true
		if is_weapon(c[0]):
			# Pilot guns shoot ahead, gunners' guns the way they face.
			var ahead := Vector3i(0, 0, -1) if str(c[4]) == "helm" else Vector3i(arc_dir_of(c).round())
			for q in covered(c):
				for k in range(1, 30):
					keep[q + ahead * k] = true
		if c[0] in Defs.BRAINS and brain == null:
			brain = Vector3i(c[1], c[2], c[3])
	if brain == null:
		return null
	var free := func(q: Vector3i) -> bool:
		return not keep.has(q) and (not at.has(q) or types[at[q]] in ["armor", "hull"])
	var shut: int = Doorways.unreachable(cells, Doorways.every_spot(cells)).size()
	var best = null
	var best_score := INF
	var tried := {}
	for p in at:
		if types[at[p]] == "armor":
			continue
		for dv in [Vector3i.ZERO, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
			for rot in 2:
				var step := Vector3i(1, 0, 0) if rot == 1 else Vector3i(0, 0, 1)
				for back in 2:
					var a: Vector3i = p + dv - step * back
					var e := ["medbay_s", a.x, a.y, a.z, "", "", rot, false]
					if tried.has([a, rot]) or not free.call(a) or not free.call(a + step):
						continue
					tried[[a, rot]] = true
					# Prefer a spot that touches much of the ship over one that
					# sticks out, then one near the cockpit.
					var touch := 0
					for q in [a, a + step]:
						for d2 in Doorways.SIX:
							if at.has(q + d2) and types[at[q + d2]] != "armor":
								touch += 1
					var walks := [a, a + step].filter(func(q): return at.has(q) and types[at[q]] == "hull").size()
					if walks == 1:
						continue
					var score := Vector3(a - brain).length() - 2.0 * touch + (6.0 if walks == 2 else 0.0) + (4.0 if a.z <= brain.z else 0.0)
					if score >= best_score:
						continue
					# A door must fit: try it for real.
					var after := cells.filter(func(c): return not (c[0] in ["armor", "hull"] and Vector3i(c[1], c[2], c[3]) in [a, a + step]))
					after.append(e)
					var lost: Array = Doorways.unreachable(after, Doorways.every_spot(after))
					if lost.has(after.size() - 1) or (walks == 2 and lost.size() > shut):
						continue
					best_score = score
					best = e
	return best


## Where storage beside a fabricator fits (the Fix of NO STORAGE BESIDE IT,
## vision 24 Dec): the fewest cells that do it, one to three that lengthen a
## storage room nearby, else a new room of 2 x 2. Only free cells and the grey
## auto skin (`soft`, a set of cells); nothing you placed gives way. Each spot
## is tried for real, it may bring no new fault or tip.
## {"cells": [...], "zone": id, "grown": bool} or {"why": what is in the way}.
static func storage_spot(d: Dictionary, part: Array, soft: Dictionary) -> Dictionary:
	var at := owners(d.cells)
	var sides := [Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]
	var keep := {}   # cell -> what it is needed for
	var brain := Vector3i.ZERO
	for c in d.cells:
		if has_nozzle(c[0]):
			for q in exhaust_cells(c):
				keep[q] = "a thruster's exhaust"
		if is_weapon(c[0]):
			var ahead := Vector3i(gun_dir_of(c).round())
			for q in covered(c):
				for k in range(1, 13):
					keep[q + ahead * k] = "a gun's line of fire"
		if c[0] in Defs.BRAINS:
			brain = Vector3i(c[1], c[2], c[3])
	var free := func(q: Vector3i) -> bool:
		return not keep.has(q) and (not at.has(q) or soft.has(q))
	var why := {}
	var edge := []
	for p in part:
		for dv in sides:
			var q: Vector3i = p + dv
			if q in part or q in edge:
				continue
			if free.call(q):
				edge.append(q)
			else:
				why[_plain(d.cells[at[q]][0]) if at.has(q) and not soft.has(q) else keep[q]] = true
	var tries := []   # [cells, zone, grown, score]
	var zone_at := {}
	var used := {}
	for g in storage_zones(d.cells):
		for i in g:
			used[d.cells[i][4]] = true
			if zone_ok(d.cells, g):
				zone_at[Vector3i(d.cells[i][1], d.cells[i][2], d.cells[i][3])] = d.cells[i][4]
	# Lengthen a room: the shortest way from the part's side to it.
	var ways := edge.map(func(q): return [q])
	while not ways.is_empty():
		var way: Array = ways.pop_front()
		for dv in sides:
			var q: Vector3i = way[-1] + dv
			if zone_at.has(q):
				tries.append([way, zone_at[q], true, way.size() * 100.0])
				break
			if way.size() < 3 and not q in way and not q in part and free.call(q):
				ways.append(way + [q])
	var fresh := "za"
	for l in "abcdefghijklmnopqrsuvwxyz":
		if not used.has("z" + l):
			fresh = "z" + l
			break
	var seen := {}
	for q in edge:
		for back in [Vector3i.ZERO, Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(1, 0, 1)]:
			var a: Vector3i = q - back
			var room := [a, a + Vector3i(1, 0, 0), a + Vector3i(0, 0, 1), a + Vector3i(1, 0, 1)]
			if seen.has(a) or not room.all(free):
				continue
			seen[a] = true
			var touch := 0
			for u in room:
				for dv in sides:
					touch += int(at.has(u + dv) and not soft.has(u + dv))
			tries.append([room, fresh, false, 1000.0 + Vector3(a - brain).length() - 3.0 * touch])
	if not edge.is_empty() and tries.is_empty():
		why["no room for 2 x 2 cells"] = true
	tries.sort_custom(func(a, b): return a[3] < b[3])
	# A new room brings grey skin with it: room for that under the jump
	# drive's limit too, else the Fix would leave a ship that can't jump.
	var reach := 0
	for c in d.cells:
		reach = maxi(reach, int(Defs.MODULES[c[0]].get("jump", 0)))
	if reach >= d.cells.size() and not tries.is_empty() and reach < d.cells.size() + STORAGE_ROOM:
		return {"why": "Jump drive S, it moves %d parts" % reach}
	var was := {}
	for it in check({"cells": d.cells}).issues:
		was[it.kind] = was.get(it.kind, 0) + 1
	for t in tries.slice(0, STORAGE_TRIES):
		var after: Array = d.cells.filter(func(c): return not Vector3i(c[1], c[2], c[3]) in t[0])
		for q in t[0]:
			after.append(["cargo", q.x, q.y, q.z, t[1], "", 0, false])
		var now := {}
		var bad := ""
		for it in check({"cells": after}).issues:
			now[it.kind] = now.get(it.kind, 0) + 1
			if now[it.kind] > was.get(it.kind, 0) or (it.kind == "fab_alone" and it.cells == part):
				bad = it.tag
				break
		if bad == "":
			return {"cells": t[0], "zone": t[1], "grown": t[2]}
		why["it would bring " + bad] = true
	return {"why": ", ".join(PackedStringArray(why.keys()))}


const STORAGE_TRIES := 6   # each is a whole check of the ship
const STORAGE_ROOM := 8     # parts a new storage room can add, its grey skin with it


## A good free cell for the first outer hatch: outside the hull, beside a
## walkable cell crew can reach, nearest the helm by walking, on the side
## rather than the bow, never in a nozzle's exhaust or a pilot gun's line.
## null when there is none.
## Where a first pair of thrusters fits (QA builder-learn #11): right behind
## the outermost cells of the stern row on the cockpit's deck, one each side,
## with the cells behind them clear for the exhaust.
static func thrust_spots(cells: Array) -> Array:
	var at := owners(cells)
	if at.is_empty():
		return []
	var y := 0
	for c in cells:
		if c[0] in Defs.BRAINS:
			y = c[2]
			break
	var zmax := -(1 << 20)
	for p: Vector3i in at:
		if p.y == y:
			zmax = maxi(zmax, p.z)
	if zmax == -(1 << 20):
		return []
	var xs := []
	for p: Vector3i in at:
		if p.y == y and p.z == zmax:
			xs.append(p.x)
	xs.sort()
	var cand := [Vector3i(xs[0], y, zmax + 1)]
	if xs[-1] != xs[0]:
		cand.append(Vector3i(xs[-1], y, zmax + 1))
	var out := []
	for q: Vector3i in cand:
		var free := true
		for k in range(0, 4):
			if at.has(q + Vector3i(0, 0, k)):
				free = false
		if free:
			out.append(q)
	return out


## Every part's name as the builder's tiles say it. CHECKS, cards and status
## lines all read it here: one part, one name (cold run 6).
const PART_NAMES := {"hull": "Hull (corridor)", "armor": "Armour", "spikes": "Spike plates", "helm": "Cockpit", "bridge": "Bridge", "command": "Command deck", "reactor": "Reactor",
	"thruster": "Thruster", "shield": "Shield", "laser": "Laser S", "cannon": "Cannon S", "rocket": "Rockets S",
	"pd": "Point defence", "medbay_s": "Medbay S", "medbay": "Medbay", "o2": "O2 generator", "extinguisher": "Extinguisher", "hatch": "Outer hatch", "pod": "Pod bay", "teleporter": "Teleporter", "teleporter_l": "Big teleporter", "dock_spike": "Docking spike", "strange_seeder": "Strange seed", "strange_launcher": "Strange warhead", "scanner": "Scanner", "deep_scanner": "Deep scanner", "control": "Control room", "control_l": "Control room L", "mining": "Mining laser", "collector": "Collector", "cargo": "Storage",
	"ion": "Ion pulser", "emp": "EMP launcher", "stunner": "Stun EMP", "halberd": "Halberd beam", "emitter": "Beam emitter",
	"prism": "Focus prism", "aperture": "Beam muzzle", "array_kit": "Ready-made array", "tractor": "Tractor beam", "booster_s": "Small booster", "booster": "Booster", "hook": "Grapple hook", "firebomb": "Fire bombs",
	"breachbomb": "Breach bombs", "probe": "Hacking probes", "charge": "Explosive charge", "mines": "Mine rack", "saw": "Saw arm", "cloak": "Cloak generator", "grinder": "Grinder", "ram": "Ram spike",
	"jump": "Jump drive S", "jump_l": "Jump drive L", "probe2": "Hacking probes II", "ward": "Bomb ward", "drones": "Mending drone", "drones_watch": "Watch drone", "drones_guard": "Guard drone", "drones_fight": "Fighting drone",
	"reactor_l": "Reactor L", "thruster_l": "Thruster L", "shield_l": "Shield L",
	"core_s": "Power core", "thruster_s": "Small thruster (2-way)", "wedge": "Armour wedge", "nose": "Armour nose", "storage_l": "Storage block (2x2)",
	"laser_lite": "Cheap laser", "laser_rapid": "Rapid laser", "laser_m": "Heavy laser M", "laser_heavy": "Roof laser", "laser_base": "Outpost laser", "laser_l": "Laser lance L",
	"cannon_lite": "Cheap cannon", "cannon_m": "Cannon M", "cannon_l": "Deck cannon L",
	"rocket_lite": "Cheap rockets", "rocket_m": "Missile rack M", "rocket_l": "Heavy missile L", "pd_l": "Flak M", "refinery": "Refinery", "fabricator": "Fabricator", "dock": "Dock", "yard": "Ship yard", "lookout": "Lookout", "gun_desk": "Gun control"}


## A part's tile name inside a sentence ("Laser S", "Small thruster"): the
## bracket a tile may carry is left out.
static func _plain(t: String) -> String:
	return str(PART_NAMES.get(t, t.capitalize().replace("_", " "))).get_slice(" (", 0)


## The same in the middle of a sentence: "power core", "laser S", "O2 generator".
static func _plain_low(t: String) -> String:
	var n := _plain(t)
	return n if n.length() > 1 and n[1] != n[1].to_lower() or n.begins_with("O2") else n[0].to_lower() + n.substr(1)


## For a part nobody can reach: the 1x1 armour cell(s) touching it that,
## turned corridor, let crew walk to it (tried for real, shortest first:
## one cell, then a pair). Returns the first cell; "also" cells via
## skin_path. null when no armour opening helps.
static func skin_way(cells: Array, i: int, _lost: Array, only := {}):
	var p = skin_path(cells, i, only)
	return null if p == null else p[0]


static func skin_path(cells: Array, i: int, only := {}):
	var at := owners(cells)
	var mine := {}
	for q in covered(cells[i]):
		mine[q] = true
	var flat := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
	var ok := func(n: Vector3i) -> bool:
		if mine.has(n) or not at.has(n):
			return false
		var j: int = at[n]
		return Defs.family(cells[j][0]) == "armor" and footprint(cells[j][0]) == Vector3i.ONE and (only.is_empty() or only.has(n))
	var firsts := []
	for q in mine:
		for dv in flat:
			if ok.call(q + dv) and not firsts.has(q + dv):
				firsts.append(q + dv)
	var paths := []
	for n in firsts:
		paths.append([n])
	for n in firsts:
		for dv in flat:
			var n2: Vector3i = n + dv
			if ok.call(n2) and not firsts.has(n2):
				paths.append([n, n2])
	for path in paths.slice(0, 30):
		var trial := cells.duplicate()
		for c in path:
			trial[at[c]] = ["hull", c.x, c.y, c.z, "", "", 0, false]
		var lost := Doorways.unreachable(trial, Doorways.every_spot(trial))
		if not (i in lost):
			return path
	return null


static func hatch_spot(cells: Array, _d := {}):
	var lay := Doorways._layout(cells)
	var at: Dictionary = lay[0]
	var types: Array = lay[1]
	var plan: Dictionary = lay[2]
	if at.is_empty():
		return null
	var keep := {}
	for c in cells:
		if has_nozzle(c[0]):
			for q in exhaust_cells(c):
				keep[q] = true
		if is_weapon(c[0]):
			for k in range(1, 30):
				keep[Vector3i(c[1], c[2], c[3] - k)] = true
	var src := Doorways._start(at, types, cells, plan)
	var dist := {src: 0}
	var todo := [src]
	var best = null
	var best_score := INF
	# Doors come by themselves (auto doors, or the Fix): walk through any
	# wall a door could stand in.
	while not todo.is_empty():
		var t: Vector3i = todo.pop_front()
		for dv in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var q: Vector3i = t + dv
			if keep.has(q):
				continue
			var cand := not at.has(q)
			if not cand and Defs.family(types[at[q]]) == "armor" and footprint(types[at[q]]) == Vector3i.ONE:
				# Skin armour with open space behind it: the hatch replaces it.
				cand = not at.has(q + dv) and not keep.has(q + dv)
			if not cand:
				continue
			var score: float = dist[t] + (0.5 if dv.z != 0 else 0.0) + absf(t.y) * 2.0 + (0.25 if at.has(q) else 0.0)
			if score < best_score:
				best_score = score
				best = q
		for dv in Doorways.SIX:
			var q: Vector3i = t + dv
			if dist.has(q) or not Doorways.open_cell(at, types, q, plan):
				continue
			if Doorways.free_pass(at, types, t, q, plan) or Doorways.can_hold(at, types, Doorways.key(t, q), plan):
				dist[q] = dist[t] + 1
				todo.append(q)
	return best


# --- Saving and sharing -------------------------------------------------------------

static func _load_saved() -> void:
	if _loaded:
		return
	_loaded = true
	_saved.clear()
	_names = []
	var dir := DirAccess.open(save_dir())
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".json"):
			var txt := FileAccess.get_file_as_string(save_dir() + "/" + f)
			var d = JSON.parse_string(txt)
			if d is Dictionary and d.has("cells"):
				_saved[str(d.get("name", f.get_basename()))] = d


static func save(d: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(save_dir())
	var clean := {"name": d.name, "note": d.get("note", ""), "cells": d.cells, "paint": d.get("paint", {})}
	if d.has("doors"):
		clean["doors"] = d.doors
	if AsDesigned.origin(d) != d.name and AsDesigned.origin(d) != "":
		clean["from"] = d.from
	var path := "%s/%s.json" % [save_dir(), _file_name(d.name)]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return "Could not save to %s" % path
	f.store_string(JSON.stringify(clean, "\t"))
	f.close()
	_loaded = false
	return ""


static func delete(design_name: String) -> void:
	DirAccess.remove_absolute("%s/%s.json" % [save_dir(), _file_name(design_name)])
	_loaded = false


static func _file_name(design_name: String) -> String:
	var out := ""
	for ch in design_name:
		out += ch if (ch.is_valid_identifier() or ch.is_valid_int() or ch in "-_ ") else "_"
	return out.strip_edges()


## A short text to paste into Discord: LC1: + base64 of the zipped JSON.
static func to_code(d: Dictionary) -> String:
	var out := {"name": d.name, "cells": d.cells, "paint": d.get("paint", {})}
	if d.has("doors"):
		out["doors"] = d.doors
	if AsDesigned.origin(d) != d.name and AsDesigned.origin(d) != "":
		out["from"] = d.from
	var raw := JSON.stringify(out).to_utf8_buffer()
	var packed := raw.compress(FileAccess.COMPRESSION_DEFLATE)
	return "%s%d:%s" % [CODE_PREFIX, raw.size(), Marshalls.raw_to_base64(packed)]


## Ship codes a host takes from a player (vision 2026-12-19): limits.
const CODE_MAX_CHARS := 200000
const CODE_MAX_RAW := 2000000
const CODE_MAX_PARTS := 4000


## A ship code sent by another player, checked as the builder checks a ship.
## Returns [design, ""] or [{}, reason in plain words]. Never trusts the
## sender: size limits, shape of every entry, known parts, bounds, and no
## must-fix (STOP) fault; anyway = the player was asked, so only two parts in
## one cell are refused.
static func from_code_checked(code: String, anyway := false) -> Array:
	code = code.strip_edges()
	if code.length() > CODE_MAX_CHARS:
		return [{}, "the ship code is too big to send"]
	if not code.begins_with(CODE_PREFIX):
		return [{}, "that is not a ship code"]
	var parts := code.trim_prefix(CODE_PREFIX).split(":", false, 1)
	if parts.size() != 2 or not parts[0].is_valid_int() or int(parts[0]) <= 0 or int(parts[0]) > CODE_MAX_RAW:
		return [{}, "the ship code is damaged"]
	var raw := Marshalls.base64_to_raw(parts[1]).decompress(int(parts[0]), FileAccess.COMPRESSION_DEFLATE)
	var d = JSON.parse_string(raw.get_string_from_utf8())
	if not (d is Dictionary) or not (d.get("cells") is Array):
		return [{}, "the ship code is damaged"]
	if d.cells.size() == 0 or d.cells.size() > CODE_MAX_PARTS:
		return [{}, "the ship has no parts" if d.cells.is_empty() else "the ship has too many parts"]
	for c in d.cells:
		if not (c is Array) or c.size() < 4 or not (c[0] is String) or not known_part(c[0]):
			return [{}, "the ship has a part this game does not know"]
		for k in [1, 2, 3]:
			if not (c[k] is float or c[k] is int) or absf(float(c[k])) > 64.0:
				return [{}, "the ship is bigger than the build area"]
	if d.has("doors") and not (d.doors is Array):
		d.erase("doors")
	d["name"] = str(d.get("name", "Unnamed")).strip_edges().left(40)
	var out := normalize(d)
	for it in check(out).issues:
		if it.sev == STOP and (not anyway or it.kind == "overlap"):
			return [{}, "%s: %s" % [it.tag, it.text]]
	return [out, ""]


## Ships other players sent this host (name -> design), for this session
## only: get_design / has find them like saved ones.
static var _remote := {}


static func add_remote(d: Dictionary) -> void:
	_remote[str(d.name)] = d
	_names = []


## Host: keep a checked ship another player sent; returns the name it goes
## by here. Same name as a different ship here: the builder's name goes
## with it ("Hornet (Dana)").
static func take_remote(d: Dictionary, sender: String) -> String:
	# A changed ship never overwrites one already here (net review: it would
	# change rebuilds of the ship already flying): "Hornet (Dana) mk2", ...
	var base := str(d.name)
	var key := base
	var n := 1
	while has(key) and to_code(get_design(key)) != to_code(_named(d, key)):
		key = "%s (%s)" % [base, sender] if n == 1 else "%s (%s) mk%d" % [base, sender, n]
		n += 1
	d.name = key
	if not is_preset(key):
		add_remote(d)
	return key


static func _named(d: Dictionary, n: String) -> Dictionary:
	var c := d.duplicate()
	c.name = n
	return c


static func from_code(code: String) -> Dictionary:
	return read_code(code)[0]


## Reads a pasted ship code. Returns [design, ""] or [{}, why]: "not" (no
## ship code in there), "cut" (the end is missing or it is damaged) or
## "newer" (made by a version of the game with parts this one lacks).
static func read_code(text: String) -> Array:
	var rx := RegEx.create_from_string("LC(\\d+):(?:(\\d+):)?([A-Za-z0-9+/=]*)")
	var m := rx.search(text)
	if m == null:
		return [{}, "not"]
	if "LC%s:" % m.get_string(1) != CODE_PREFIX:
		return [{}, "newer"]
	var size := int(m.get_string(2))
	var b64 := m.get_string(3)
	if size <= 0 or size > CODE_MAX_RAW or b64 == "" or b64.length() % 4 != 0:
		return [{}, "cut"]
	var raw := Marshalls.base64_to_raw(b64).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	var js := JSON.new()
	if raw.size() != size or js.parse(raw.get_string_from_utf8()) != OK:
		return [{}, "cut"]
	var d = js.data
	if not (d is Dictionary) or not (d.get("cells") is Array):
		return [{}, "cut"]
	for c in d.cells:
		if not (c is Array) or c.size() < 4 or not (c[0] is String):
			return [{}, "cut"]
		if not known_part(c[0]):
			return [{}, "newer"]
	d["name"] = str(d.get("name", "Unnamed"))
	return [normalize(d), ""]
