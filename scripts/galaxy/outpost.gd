class_name Outpost
## The fixed home base every team starts with (design bible, "Bases"): a
## ship without thrusters, built from the same parts with the same inside,
## so it can be shot, boarded, sabotaged and repaired like any ship.
##
## Home advantage is modest on purpose (G): it shoots a bit (2 lasers, 2
## point defence, shields) and mainly REPAIRS friendly ships within 1 km.
## Economy parts (cargo, refinery, dock, yard) come from the economy branch;
## where a part type does not exist yet it is built as hull, so the shape and
## the inside stay the same either way.

const REPAIR_RANGE := 1000.0     # metres
const REPAIR_RATE := 10.0        # HP per second per damaged part
const NAME := "Outpost"

## Two-character cells like designs.gd: part letter + seat or facing.
## Local letters (base parts): V vault (the Core), G cargo, F refinery,
## k dock, Y shipyard. Rows run front (top) to back.
const CODES := {"h": "hull", "#": "armor", "X": "command", "R": "reactor", "S": "shield",
	"L": "laser", "D": "pd", "B": "clone", "M": "medbay",
	"V": "vault", "G": "cargo", "F": "refinery", "k": "dock", "Y": "yard"}
const SEATS := {"1": "gun1", "2": "gun2"}
const FACINGS := {"f": "front", "b": "back", "l": "left", "r": "right"}

## Deck 0 is the walkable crew deck. The vault sits in the middle, behind
## doors and the command room, so a raid has to dig in (FTL home turf).
const LAYERS := {
	0: [
		"# # # # k h h h h h k # # # # ",
		"# D h h h h h h h h h h D # ",
		"# h B B h F F h M M h h h # ",
		"k h h h h h h h h h h h h k ",
		"# h G G h # V # h G G h h # ",
		"# L1h h h X R X h h h L2h # ",
		"# h G G h # h # h G G h h # ",
		"# h h h h h h h h h h h h # ",
		"# h B B h Y Y Y h G G G h # ",
		"# # # # # # # # # # # # # # ",
	],
	1: [
		". . . . . . . . . . . . . . ",
		". . . . . . . . . . . . . . ",
		". . G G . G G . G G . . . . ",
		". . . . . . Sf. . . . . . . ",
		". . G G . . . . . G G . . . ",
		". Sl. . . . . . . . . . Sr. ",
		". . G G . . . . . G G . . . ",
		". . . . . . Sb. . . . . . . ",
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
				if part == "":
					continue
				if not Defs.MODULES.has(part):
					part = "hull"   # economy part not on this branch yet
				var seat := ""
				var facing := ""
				if part in ["laser", "cannon", "rocket"]:
					seat = SEATS.get(code[1], "gun1")
				elif part == "shield":
					facing = FACINGS.get(code[1], "")
				cells.append([part, col - (width - 1) / 2, int(y), r - (depth - 1) / 2, seat, facing])
	return {"name": NAME, "note": "Home base: holds the Core, repairs friendly ships within 1 km, shoots a bit.", "cells": cells, "base": true}


static func is_base(ship: Node) -> bool:
	return ship.design.get("base", false) or ship.count_alive("thruster") == 0 and ship.types.has("vault")
