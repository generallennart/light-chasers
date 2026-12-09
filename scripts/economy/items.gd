class_name Items
## Everything that sits in storage or in a crew member's hands (G, 2026-12-09,
## Cosmoteer rules): each storage square holds ONE kind of item, up to
## per_square of it; a crew member carries per_hand of one kind at a time.
## G (2026-12-09, Q9): players carry "way more than one person in Cosmoteer":
## holding USE stacks up to Defs.CARRY_LOADS hand loads (crew thread), so
## per_hand stays one Cosmoteer-sized load.
## A 3 m cargo cell holds 2x2 = 4 squares (G: "most small things are a
## 2x2"); per_square follows G's example scale (5 bullets, ~10 iron).
##
## shape: drawn icon (never colour alone, colourblind rule). value: per unit,
## in the economy's value scale (Ferrite = 1).

const KINDS := {
	"ferrite_ore":   {"name": "Ferrite ore",   "per_square": 10, "per_hand": 10, "shape": "square",  "color": Color("6f747a"), "value": 1.0, "material": "ferrite"},
	"volatiles_ore": {"name": "Volatiles ice", "per_square": 10, "per_hand": 10, "shape": "droplet", "color": Color("5a4224"), "value": 2.0, "material": "volatiles"},
	"ferrite":       {"name": "Ferrite",       "per_square": 40, "per_hand": 20, "shape": "square",  "color": Color("9aa0a6"), "value": 1.0, "material": "ferrite"},
	"volatiles":     {"name": "Volatiles",     "per_square": 40, "per_hand": 20, "shape": "droplet", "color": Color("7a5a30"), "value": 2.0, "material": "volatiles"},
	"shell":         {"name": "shells",        "per_square": 5,  "per_hand": 5,  "shape": "bullet",  "color": Color("d6b25e"), "value": 7.0},
	"rocket":        {"name": "rockets",       "per_square": 2,  "per_hand": 1,  "shape": "rocket",  "color": Color("e0e0e0"), "value": 15.0},
	"battery":       {"name": "battery",       "per_square": 2,  "per_hand": 1,  "shape": "battery", "color": Color("56b4e9"), "value": 0.0},
	"core":          {"name": "Core",          "per_square": 1,  "per_hand": 1,  "shape": "star",    "color": Color("cc79a7"), "value": 0.0},
}

## Order squares are filled and listed in (stable for visuals and syncing).
const ORDER := ["ferrite", "volatiles", "ferrite_ore", "volatiles_ore", "shell", "rocket", "battery", "core"]

## Storage squares per 2 m cargo cell (builder's Defs.SQUARES_PER_CELL). Was 4 per 3 m
## cell; at the 2 m unit (4/9 the floor area) a cell holds 2, about the same
## volume per metre.
const SQUARES_PER_CELL := 2


static func per_square(kind: String) -> float:
	return float(KINDS.get(kind, {}).get("per_square", 1))


static func per_hand(kind: String) -> float:
	return float(KINDS.get(kind, {}).get("per_hand", 1))


static func label(kind: String) -> String:
	return str(KINDS.get(kind, {}).get("name", kind))


static func ore(material: String) -> String:
	return material + "_ore"


## The material an item is made of ("" for shells, batteries ...).
static func material(kind: String) -> String:
	return str(KINDS.get(kind, {}).get("material", ""))


static func is_ore(kind: String) -> bool:
	return kind.ends_with("_ore")


## Squares that n of a kind take (a started square counts whole).
static func squares_for(kind: String, n: float) -> int:
	if n <= 0.001:
		return 0
	return ceili(n / per_square(kind) - 0.0001)
