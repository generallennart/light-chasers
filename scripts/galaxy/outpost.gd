class_name Outpost
## The fixed home base every team starts with (design bible, "Bases"): a
## ship without thrusters, built from the same parts with the same inside,
## so it can be shot, boarded, sabotaged and repaired like any ship.
##
## Home advantage is modest on purpose (G): it shoots a bit (4 heavy lasers, 2
## roof lasers for big raiders, 2 point defence, shields) and mainly REPAIRS docked friendly ships.
## Economy parts (cargo, refinery, dock, yard) come from the economy branch;
## where a part type does not exist yet it is built as hull, so the shape and
## the inside stay the same either way.

const DOCK_GAP := 60.0          # metres of open space between hulls that counts as docked
const REPAIR_RATE := 10.0        # HP per second, one part at a time (lobby "home_repair", 0 = off)
const NAME := "Outpost"
## Seconds per battery or hand load the base's NPC staff haul (per seat,
## like Supply.BOT_HAUL_TIME 9 s for a bot playing a player's part). Lobby
## "base_staff_haul". Tuned with --vault-bench (2026-12-09).
const STAFF_HAUL_TIME := 9.0
const SHIELDS := 4   # all four sides (vision 23 Dec; 2 = front and back only). Lobby "outpost_shields".
const VAULT_ARMOR := true
## Multiplier on the HP of the Outpost's plain structure (hull, armour, cargo,
## refinery, dock, yard, medbay); lobby "outpost_structure".
## Provisional, tuned with --vault-bench toward a 3k raid in 3-4 min.
const STRUCTURE_HP := 0.35  # vault bench, seed 4/9: 3 Lancers (3.0k) ~3-4 min of siege (was ~6 at 1.0); 2 Darts hold

## Multiplier on everything else (reactor, command rooms, guns, shield
## generators): lobby "outpost_systems".
const SYSTEMS_HP := 2.5
## The vault's own multiplier: lobby "outpost_vault". Vision 28 Dec: one frigate
## with a full crew opens an undefended vault in 2 to 3 min and leaves hurt, two
## in no less than 1, three corvettes in about 2, a lone corvette never. The
## frigates drawn on 28 Dec had it open after 50 s at 4.5. Goes with the base's
## bolts (Defs laser_base, laser_heavy): they decide how long a raider keeps its
## guns. Guard: tools/outpost_guard.sh.
const VAULT_HP := 8.0

## Dev (--outpost-without=guns,waist): the base without what lies below.
static func _bench_out() -> Array:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--outpost-without="):
			return Array(a.get_slice("=", 1).split(","))
	return []


static func _bench_without() -> Array:
	var codes := []
	for what in _bench_out():
		codes.append_array({"guns": ["L6", "L7"], "waist": ["h "]}.get(what, []))
	return codes


## Dev (--vault-hp=X): the vault bench with another multiplier.
static func _bench_vault() -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vault-hp="):
			return float(a.trim_prefix("--vault-hp="))
	return BattleStations.OPEN_HP if BattleStations.wanted() else VAULT_HP


## A base is wrecked below this share of its hull, the vault not counted (ships:
## 0.35): a raid that only came for the vault must not end the whole base
## (vision 23 Dec). Three corvettes that shoot on for minutes after the vault
## broke level out at 7 to 12 %; at 0.08 with the tougher vault in the sum one
## such base in eight died (R19).
const WRECKED_BELOW := 0.04


## Share of a base's hull left, without the vault.
static func hull_left(base: Node) -> float:
	var total := 0.0
	var cur := 0.0
	for i in base.hp.size():
		if not base.ghost[i] and base.types[i] != "vault":
			total += base.max_hp[i]
			cur += base.hp[i]
	return cur / total if total > 0.0 else 0.0

## Two-character cells like designs.gd: part letter + seat or facing.
## Local letters (base parts): V vault (the Core), G cargo, F refinery,
## k dock, Y shipyard. Rows run front (top) to back.
const CODES := {"h": "hull", "#": "armor", "X": "command", "R": "reactor", "S": "shield",
	"L": "laser_base", "C": "laser_heavy", "D": "pd", "M": "medbay",
	"V": "vault", "G": "cargo", "F": "refinery", "k": "dock", "Y": "yard", "H": "gun_desk"}
## The two roof guns ("Cl", "Cr"): seat and facing. ONE seat of their own (vision, 29
## Dec: a gunner whose gun was shot out sat at the other ten seconds later, so going for
## the guns bought raiders nothing), not the side guns', because
## they fire at other ships than the side guns do (Defs "tracks"). They turn
## all round and stand a deck above everything else, left and right, so only
## exactly beside the base does one hide the other.
const GUN_SIDES := {"l": ["gun3", "front"], "r": ["gun3", "front"]}
## Seven heavy lasers: five stand outside the hull at the corners: in front one on
## the roof and one under the belly, at the back one on each edge of the roof (its
## middle is for additions) and one under the belly. From behind and above one
## alone did not do: a lone corvette held there and broke the reactor (bench, 28
## Dec 2026). No more than two bear on a raider in front: with four at once no
## frigate and no three corvettes came through. Until then there were two, walled
## in on the crew deck, and level with the base neither bore on anybody. The two
## under its middle look straight down and swing less (Defs "arc_down"): with two
## guns on it, a lone corvette that mends sat 200 m below unhurt (QA, 28 Dec). The layer of
## hull there holds the halves together when the crew deck is shot through beside the
## vault (crew, 29 Dec): two wide all along
## was not enough; a fourth wide row right under the vault only made frigates slower.
const HEAVY := {"1": ["gun1", "front"], "2": ["gun2", "front"], "3": ["gun1", "back"], "4": ["gun2", "back"], "5": ["gun2", "back"], "6": ["gun1", "down"], "7": ["gun2", "down"]}
const FACINGS := {"f": "front", "b": "back", "l": "left", "r": "right"}

## Deck 0 is the walkable crew deck. The vault sits in the middle, behind
## doors and the command room, so a raid has to dig in (FTL home turf).
const LAYERS := {
	-1: [
		". . . . . . . . . . . . L2. ",
		". . . h h h h h h h . . . . ",
		". . . . h h h h h h . . . . ",
		". . L6. h h h h h h L7. . . ",
		". . . . h h h h h h . . . . ",
		". . . . h h h h h h . . . . ",
		". . . h h h h h h h . . . . ",
		". . . h h h h h h h . . L4. ",
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
	],
	0: [
		"# # # # k h h h h h k # # # ",
		"# D M . h h h h M . h h D # ",
		"# h . . h h h h . . h h h # ",
		"k h h h h h h h h h h h h k ",
		"# h h F F # V # h h h h h # ",
		"# h X . . . # R . h h G G # ",
		"# h . . . . h . . h h G G # ",
		"# h . . . . h h h h h h h # ",
		"# h . . . . h h Y Y Y H h # ",
		"# # # # # # # # # # # # # # ",
	],
	1: [
		"L1. . . . . . . . . . . . . ",
		". . . . . G G . . . . . . . ",
		". . G G . G G . . G G . . . ",
		"# h G G . h Sf. . G G h h # ",
		"Sl. h . . . . . . . h . Sr. ",
		". . G G . . . . . G G . . . ",
		". . G G . . h . . G G . . . ",
		"L3. G G . . Sb. . . . . L5. ",
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
	],
	2: [
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
		"Cl. . . . . . . . . . . Cr. ",
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
	],
}


## Every ladder of the Outpost, by the cell it stands in below: always a corridor on
## the crew deck, never the command deck, the reactor or a shield's room (vision, 29
## Dec). On the deck above, six small landings lead on through doors, so a broken
## ladder cuts nobody off from a shield or a roof gun.
const LADDERS := [
	Vector3i(-5, 0, -1), Vector3i(-5, 1, -1),   # left landing: shield, corner gun, and on to the left roof gun
	Vector3i(6, 0, -1), Vector3i(6, 1, -1),     # right landing: shield, and on to the right roof gun
	Vector3i(-4, 0, 0), Vector3i(4, 0, 0),      # the storage rooms, left and right
	Vector3i(0, 0, 2), Vector3i(-1, 0, -1),     # front and back shield, one at each end
	Vector3i(-5, 0, 3), Vector3i(6, 0, 3),      # the corner guns at the back
	Vector3i(4, 0, -3),                         # the Lookout, once bought
	Vector3i(-1, -1, -2), Vector3i(1, -1, 3),   # the hull below, one near each end: two guns hang on it
	Vector3i(6, -1, -2), Vector3i(6, -1, 4),    # the corner guns below
]
## Doors that must be there besides the fewest that reach every room: [cell, neighbour].
const WAYS := [
	[Vector3i(-5, 0, 3), Vector3i(-4, 0, 3)], [Vector3i(-1, 0, 3), Vector3i(0, 0, 3)],   # through the command deck: the second way from front to back
	[Vector3i(0, 0, 2), Vector3i(1, 0, 2)], [Vector3i(2, 0, 1), Vector3i(3, 0, 1)],      # the reactor, to two corridors
	[Vector3i(-3, 0, -3), Vector3i(-2, 0, -3)], [Vector3i(-4, 0, -2), Vector3i(-4, 0, -1)],
	[Vector3i(1, 0, -3), Vector3i(2, 0, -3)], [Vector3i(3, 0, -2), Vector3i(3, 0, -1)],  # both medbays, two each
	[Vector3i(-5, 1, -1), Vector3i(-5, 1, 0)], [Vector3i(-5, 1, 0), Vector3i(-4, 1, 0)], [Vector3i(-5, 1, 2), Vector3i(-5, 1, 3)],   # left shield
	[Vector3i(-4, 1, -1), Vector3i(-4, 1, 0)], [Vector3i(-4, 1, 0), Vector3i(-4, 1, 1)],   # storage on the left
	[Vector3i(0, 1, 1), Vector3i(0, 1, 2)], [Vector3i(-1, 1, -1), Vector3i(0, 1, -1)], [Vector3i(4, 1, -2), Vector3i(4, 1, -1)],    # front shield; storage on the right, never only through a Lookout nobody bought
	[Vector3i(4, 1, -1), Vector3i(5, 1, -1)], [Vector3i(5, 1, -1), Vector3i(6, 1, -1)],   # the second way to the storage on the right (builder: nine rooms hung on one ladder)
	[Vector3i(4, 1, -1), Vector3i(4, 1, 0)],   # joins the two: without it each ladder had its own half
	[Vector3i(6, 1, -1), Vector3i(6, 1, 0)], [Vector3i(6, 1, 2), Vector3i(6, 1, 3)],     # right shield
]


## Where a door may never stand (art): in front of the command deck's desks, and at
## the healing bed (front wall, right half of a medbay).
static func _no_door(at: Dictionary, types: Array, k: Vector4i) -> bool:
	var ab := Doorways.cells_of(k)
	if Doorways.is_deck_hatch(k):
		return not ab[0] in LADDERS
	if k.w != 1 or not at.has(ab[1]) or at.get(ab[0], -1) == at[ab[1]]:
		return false
	var i: int = at[ab[1]]   # the part behind this wall
	return types[i] == "command" or types[i] == "medbay" and at.get(ab[1] + Vector3i(1, 0, 0), -1) != i


## The Outpost's doors and ladders, written into the design. Again after Roof.on.
static func lay_ways(d: Dictionary) -> void:
	var at := DesignLib.owners(d.cells)
	var types: Array = d.cells.map(func(c): return str(c[0]))
	var keep := []
	for c: Vector3i in LADDERS:
		keep.append(Doorways.key(c, c + Vector3i(0, 1, 0)))
	for w in WAYS:
		keep.append(Doorways.key(w[0], w[1]))
	d["doors"] = Doorways.to_list(Doorways.complete(d.cells, keep, Doorways.every_spot(d.cells).filter(func(k): return _no_door(at, types, k))))


static func design() -> Dictionary:
	var cells: Array = []
	for y in LAYERS:
		var rows: Array = LAYERS[y]
		var depth := rows.size()
		var width := 14
		for r in depth:
			var row: String = rows[r]
			for col in width:
				var code := (row.substr(col * 2, 2) + "  ").left(2)
				var part: String = CODES.get(code[0], "")
				if part == "" or y < 0 and code in _bench_without():
					continue
				# Lobby "outpost_vault_armor" off: inner armour (around the
				# vault and command) is plain hull. Outer skin stays armour.
				if part == "armor" and not bool(Net.settings.get("outpost_vault_armor", VAULT_ARMOR)) \
						and r > 0 and r < depth - 1 and col > 0 and col < width - 1:
					part = "hull"
				if not Defs.MODULES.has(part):
					part = "hull"   # economy part not on this branch yet
				var seat := ""
				var facing := ""
				if code[0] == "C":
					seat = GUN_SIDES[code[1]][0]
					facing = GUN_SIDES[code[1]][1]
				elif code[0] == "L":
					seat = HEAVY[code[1]][0]
					facing = HEAVY[code[1]][1]
				elif part == "shield":
					facing = FACINGS.get(code[1], "")
					# Lobby "outpost_shields": 4 (all sides), 2 (front and
					# back only), 0 (none). Tuned with --vault-bench.
					var n_sh := int(Net.settings.get("outpost_shields", SHIELDS))
					if n_sh < 4 and facing in ["left", "right"] or n_sh < 2:
						part = "hull"
				cells.append([part, col - (width - 1) / 2, int(y), r - (depth - 1) / 2, seat, facing])
	_zone_cargo(cells)
	var sh := float(Net.settings.get("outpost_structure", STRUCTURE_HP))
	var d := {"name": NAME, "structure_hp": sh, "systems_hp": float(Net.settings.get("outpost_systems", SYSTEMS_HP)),
		"battle_stations": BattleStations.wanted(),
		"vault_hp": float(Net.settings.get("outpost_vault", _bench_vault())), "note": "Home base: holds the Core, slowly repairs docked friendly ships, one part at a time; shoots a bit.", "cells": cells, "base": true}
	lay_ways(d)
	return d


## Every two cells of cargo side by side are a storage of their own (one kind each,
## G Q6), so the base holds ore, refined goods and ammo and still has several left
## for Ferrite: with 6 storages of 4 a full base kept 320, too little for any ship
## (economy, 29 Dec). Zone ids go in the seat field ("z" + letter), as the builder
## writes them.
static func _zone_cargo(cells: Array) -> void:
	var at := {}
	for k in cells.size():
		if cells[k][0] == "cargo":
			at[Vector3i(cells[k][1], cells[k][2], cells[k][3])] = k
	var letter := 0
	for p: Vector3i in at:
		if cells[at[p]][4] != "":
			continue
		var zid := "z" + String.chr(97 + letter % 26) + ("" if letter < 26 else str(letter / 26))
		letter += 1
		for c: Vector3i in [p, p + Vector3i(1, 0, 0)]:
			if at.has(c):
				cells[at[c]][4] = zid


## What bot staff aim at on a raider: never its guns. When they did, a raider
## had none left 20 to 40 s after its shield fell (controls and vision, 28 Dec).
const STAFF_AIM := ["hull", "armor", "thruster", "shield"]


## The one test for "is this a base" (specs/bases-plan.md): how it was made,
## not what is left of it. A ship with its engines shot away stays a ship.
static func is_base(ship: Node) -> bool:
	return bool(ship.design.get("base", false))
