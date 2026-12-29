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
	"V": "vault", "G": "cargo", "F": "refinery", "k": "dock", "Y": "yard"}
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
		". . . . L6. h h L7. . . . . ",
		". . . . . . h h . . . . . . ",
		". . . . h h h h h h . . . . ",
		". . . h h h h h h h . . . . ",
		". . . h h h h h h h . . L4. ",
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
	],
	0: [
		"# # # # k h h h h h k # # # # ",
		"# D h h h h h h h h h h D # ",
		"# h M M h F F h M M h h h # ",
		"k h h h h h h h h h h h h k ",
		"# h G G h # V # h G G h h # ",
		"# h h h h X R X h h h h h # ",
		"# h G G h # h # h G G h h # ",
		"# h h h h h h h h h h h h # ",
		"# h M M h Y Y Y h G G G h # ",
		"# # # # # # # # # # # # # # ",
	],
	1: [
		"L1. . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
		". . G G . G G . G G . . . . ",
		". . . . . . Sf. . . . . . . ",
		"# . G G . . . . . G G . . # ",
		". Sl. . . . . . . . . . Sr. ",
		". . G G . . . . . G G . . . ",
		"L3. . . . . Sb. . . . . L5. ",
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
	return {"name": NAME, "structure_hp": sh, "systems_hp": float(Net.settings.get("outpost_systems", SYSTEMS_HP)),
		"battle_stations": BattleStations.wanted(),
		"vault_hp": float(Net.settings.get("outpost_vault", _bench_vault())), "note": "Home base: holds the Core, slowly repairs docked friendly ships, one part at a time; shoots a bit.", "cells": cells, "base": true}


## Each cargo group on a deck is its own storage room (G Q6: one kind per
## storage), so the base can hold ore, refined goods and ammo side by side.
## Zone ids go in the seat field ("z" + letter), as the builder writes them.
static func _zone_cargo(cells: Array) -> void:
	var at := {}
	for k in cells.size():
		if cells[k][0] == "cargo":
			at[Vector3i(cells[k][1], cells[k][2], cells[k][3])] = k
	var letter := 0
	var done := {}
	for p in at:
		if done.has(p):
			continue
		var zid := "z" + String.chr(97 + letter % 26) + ("" if letter < 26 else str(letter / 26))
		letter += 1
		var todo := [p]
		done[p] = true
		while not todo.is_empty():
			var c: Vector3i = todo.pop_back()
			cells[at[c]][4] = zid
			for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
				if at.has(c + d) and not done.has(c + d):
					done[c + d] = true
					todo.append(c + d)


## What bot staff aim at on a raider: never its guns. When they did, a raider
## had none left 20 to 40 s after its shield fell (controls and vision, 28 Dec).
const STAFF_AIM := ["hull", "armor", "thruster", "shield"]


## The one test for "is this a base" (specs/bases-plan.md): how it was made,
## not what is left of it. A ship with its engines shot away stays a ship.
static func is_base(ship: Node) -> bool:
	return bool(ship.design.get("base", false))
