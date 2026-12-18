extends RefCounted
## Flight School target ships: small, clearly laid out, no armour in the way,
## so a newcomer's first shots visibly break things. Text layers as in
## scripts/combat/designs.gd (two characters per cell, rows front to back).

const DUMMY := {
	"name": "Target dummy", "category": "Training", "size": "S",
	"note": "Flight School target: an open cockpit, a power core, two small thrusters.",
	"layers": {0: [
		". H . ",
		"h * h ",
		"= h = ",
	]},
}

const SHIELD_DUMMY := {
	"name": "Shield dummy", "category": "Training", "size": "S",
	"note": "Flight School target with one shield guarding its nose.",
	"layers": {0: [
		". Sf. ",
		"* H h ",
		"= h = ",
	]},
}


static func design(d: Dictionary) -> Dictionary:
	return DesignLib.normalize(d)
