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
	# Rare matter from exotic systems (galaxy catalogue, G 2026-12-10: rare
	# matter pays off hugely in money and overpowered tech). Dense: few per
	# square. Exchanges buy it dear and never sell it. Values are knobs.
	"heavy_metals":     {"name": "Heavy metals",     "per_square": 5, "per_hand": 2, "shape": "diamond",  "color": Color("e0b84a"), "value": 12.0, "rare": true},
	"neutronium":       {"name": "Neutronium",       "per_square": 4, "per_hand": 1, "shape": "hexagon",  "color": Color("9fb4c8"), "value": 20.0, "rare": true},
	"exotics":          {"name": "Exotic matter",    "per_square": 4, "per_hand": 1, "shape": "star",     "color": Color("cc79a7"), "value": 30.0, "rare": true},
	"axion_condensate": {"name": "Axion condensate", "per_square": 3, "per_hand": 1, "shape": "ring",     "color": Color("8fd0ff"), "value": 45.0, "rare": true},
	"antimatter":       {"name": "Antimatter",       "per_square": 2, "per_hand": 1, "shape": "cross",    "color": Color("b07cff"), "value": 60.0, "rare": true},
	# Antimatter is violet and strange matter white wherever they are met (vision).
	# Needs a raised shield while it is aboard, or it eats the hold (galaxy).
	"strange_matter":   {"name": "Strange matter",   "per_square": 2, "per_hand": 1, "shape": "triangle", "color": Color("f0f0f0"), "value": 80.0, "rare": true},
	# Made in the fabricator room (fabricator.gd). Value = what went in. A
	# warhead's sign: a disc with the sign of the matter inside cut out of it.
	"dense_shell":      {"name": "dense shells",     "per_square": 6, "per_hand": 6, "shape": "bullet",   "color": Color("8a8f98"), "value": 3.7},
	"strange_warhead":  {"name": "Strange warhead",  "per_square": 1, "per_hand": 1, "shape": "warhead",  "color": Color("f0f0f0"), "in": "triangle", "value": 270.0},
	"strange_seed":     {"name": "Strange seed",     "per_square": 1, "per_hand": 1, "shape": "ring",     "color": Color("f0f0f0"), "value": 580.0},
	"antimatter_warhead": {"name": "Antimatter warhead", "per_square": 1, "per_hand": 1, "shape": "warhead",  "color": Color("b07cff"), "in": "cross", "value": 160.0},
	"plate":            {"name": "Neutronium plate", "per_square": 2, "per_hand": 1, "shape": "hexagon",  "color": Color("5f6b78"), "value": 60.0},
	# A field post, folded (field_post.gd): fills a whole storage room.
	"post_kit":         {"name": "Field post kit",   "per_square": 1, "per_hand": 0, "shape": "square",   "color": Color("d8d4c8"), "value": 960.0},
}

const RARE := ["heavy_metals", "neutronium", "exotics", "axion_condensate", "antimatter", "strange_matter"]

## Order squares are filled and listed in (stable for visuals and syncing).
const ORDER := ["ferrite", "volatiles", "ferrite_ore", "volatiles_ore", "shell", "rocket", "battery", "core",
	"heavy_metals", "neutronium", "exotics", "axion_condensate", "antimatter", "strange_matter", "dense_shell", "plate", "strange_warhead", "strange_seed", "antimatter_warhead", "post_kit"]

## Storage squares per 2 m cargo cell (builder's Defs.SQUARES_PER_CELL). Was 4 per 3 m
## cell; at the 2 m unit (4/9 the floor area) a cell holds 2, about the same
## volume per metre.
const SQUARES_PER_CELL := 2


static func per_square(kind: String) -> float:
	return float(KINDS.get(kind, {}).get("per_square", 1))


static func per_hand(kind: String) -> float:
	return float(KINDS.get(kind, {}).get("per_hand", 1))


## Money and materials, one way everywhere: "318", "9,971" (vision 2026-12-23).
static func num(v: float) -> String:
	var t := str(absi(int(v)))
	var at := t.length() - 3
	while at > 0:
		t = t.insert(at, ",")
		at -= 3
	return ("-" if int(v) < 0 else "") + t


static func label(kind: String) -> String:
	return str(KINDS.get(kind, {}).get("name", kind))


static func ore(material: String) -> String:
	return material + "_ore"


## The material an item is made of ("" for shells, batteries ...).
static func material(kind: String) -> String:
	return str(KINDS.get(kind, {}).get("material", ""))


static func is_rare(kind: String) -> bool:
	return bool(KINDS.get(kind, {}).get("rare", false))


static func is_ore(kind: String) -> bool:
	return kind.ends_with("_ore")


## Squares that n of a kind take (a started square counts whole).
static func squares_for(kind: String, n: float) -> int:
	if n <= 0.001:
		return 0
	return ceili(n / per_square(kind) - 0.0001)
