class_name Designs
## Preset ship designs, from fast and unshielded to huge and shielded.
## Two ways to write one: "cells" = [type, x, y, z, seat, facing] (see
## scripts/builder/design_lib.gd), or "layers" = text grids per deck, two
## characters per cell (part letter + seat or shield facing):
##   h hull  # armour  H helm  W bridge  X command deck  R reactor  T thruster  S shield  L laser
##   C cannon  K rocket  D point defence  B clone bay  M medbay  O pod bay
##   seat: p pilot, 1-4 gunner    shield facing: f b l r (empty = outward)
## Rows run front (top) to back; layer 0 is the crew deck.
## Players can copy any preset in the ship builder and save their own.

const GLINT := {
	"name": "Glint", "note": "Scout shuttle. Fastest thing in space, one laser, no shield.",
	"layers": {0: [
		". Lp. ",
		"h H h ",
		"T R T ",
		"T . T ",
	]},
}

const DART := {
	"name": "Dart", "note": "Glass cannon shuttle: lasers, cannon and a rocket for one pilot, no shield. Slightly over control: the pilot picks what runs.",
	"layers": {
		0: [
			"LpCpLp",
			"h H h ",
			"T R T ",
			"T h T ",
		],
		1: [
			". . . ",
			". Kp. ",
			". . . ",
			". . . ",
		],
	},
}

const MALLET := {
	"name": "Mallet", "note": "Anti-shield shuttle: two cannons and a rocket for one pilot, no shield.",
	"layers": {0: [
		"CpKpCp",
		"h H h ",
		"h R h ",
		"T h T ",
		"T . T ",
	]},
}

const NEEDLE := {
	"name": "Needle", "note": "One-player boarding capsule: get close, launch the pod, fight inside.",
	"layers": {0: [
		". # . ",
		"LpH Lp",
		"h O h ",
		"T R T ",
		". T . ",
	]},
}

const RANGER := {
	"name": "Ranger", "note": "Allrounder corvette (v0.7 classic): pilot lasers, a gunner cannon.",
	"cells": [
		["armor", 0, 0, -3, ""], ["helm", 0, 0, -2, ""],
		["laser", -1, 0, -2, "helm"], ["laser", 1, 0, -2, "helm"],
		["armor", 0, 0, -1, ""], ["hull", -1, 0, -1, ""], ["hull", 1, 0, -1, ""],
		["reactor", 0, 0, 0, ""],
		["cannon", 0, 1, 0, "gun1"],
		["clone", 0, 0, 1, ""],
		["pod", -1, 0, 0, ""], ["medbay", 1, 0, 0, ""],
		["thruster", -1, 0, 1, ""], ["thruster", 1, 0, 1, ""], ["thruster", 0, 0, 2, ""],
	],
}

const LANCER := {
	"name": "Lancer", "note": "Offensive corvette: rockets and lasers, one shield facing forward.",
	"layers": {
		0: [
			". . # . . ",
			". LpW Lp. ",
			"Kph Sfh Kp",
			"D h R h D ",
			"T h B h T ",
			". T M T . ",
		],
		1: [
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". L1. L1. ",
			". . . . . ",
			". . . . . ",
		],
	},
}

const WASP := {
	"name": "Wasp", "note": "Boarding corvette: three pod bays, medbay and clone bay to win inside.",
	"layers": {
		0: [
			". . # . . ",
			"D LpH LpD ",
			"O h R h O ",
			"h M h B h ",
			"T h O h T ",
			". T h T . ",
		],
		1: [
			". . . . . ",
			". . . . . ",
			". . L1. . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
	},
}

const VANGUARD := {
	"name": "Vanguard", "note": "Allrounder frigate (v0.7 classic): three seats, one shield.",
	"cells": [
		["armor", -1, 0, -4, ""], ["armor", 0, 0, -4, ""], ["armor", 1, 0, -4, ""],
		["laser", -2, 0, -3, "helm"], ["bridge", 0, 0, -3, ""], ["laser", 2, 0, -3, "helm"],
		["hull", -1, 0, -3, ""], ["hull", 1, 0, -3, ""],
		["hull", -2, 0, -2, ""], ["hull", -1, 0, -2, ""], ["hull", 0, 0, -2, ""], ["hull", 1, 0, -2, ""], ["hull", 2, 0, -2, ""],
		["cannon", -1, 1, -2, "gun1"], ["cannon", 1, 1, -2, "gun1"],
		["shield", 0, 0, -1, ""], ["hull", -1, 0, -1, ""], ["hull", 1, 0, -1, ""],
		["pd", -2, 0, -1, ""], ["pd", 2, 0, -1, ""],
		["reactor", 0, 0, 0, ""], ["hull", -1, 0, 0, ""], ["hull", 1, 0, 0, ""],
		["rocket", 0, 1, 0, "gun2"], ["laser", 0, -1, 0, "gun2"],
		["clone", 0, 0, 1, ""], ["medbay", -1, 0, 1, ""], ["pod", 1, 0, 1, ""],
		["armor", -2, 0, 0, ""], ["armor", 2, 0, 0, ""],
		["thruster", -2, 0, 1, ""], ["thruster", -1, 0, 2, ""], ["thruster", 0, 0, 2, ""],
		["thruster", 1, 0, 2, ""], ["thruster", 2, 0, 1, ""],
	],
}

const RAVAGER := {
	"name": "Ravager", "note": "Offensive frigate: lots of guns, one light front shield, thin sides.",
	"layers": {
		0: [
			". . . # . . . ",
			". KpLpW LpKp. ",
			"h h h Sfh h h ",
			"D h B R M h D ",
			"h h O h h h h ",
			"h T h h h T h ",
			". T T . T T . ",
		],
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". L1. K1. L1. ",
			". . . . . . . ",
			". C2. . . C2. ",
			". . . . . . . ",
			". . . . . . . ",
		],
	},
}

const REDOUBT := {
	"name": "Redoubt", "note": "Defensive brick: four shields (front, back, both sides), armour all round, slow.",
	"layers": {
		0: [
			"# # # # # # # ",
			"# h h W h h # ",
			"# D h Sfh D # ",
			"Slh h R h h Sr",
			"# M h Sbh B # ",
			"# T h O h T # ",
			". T T h T T . ",
		],
		1: [
			". . . . . . . ",
			". . LpLpLp. . ",
			". C1. . . C1. ",
			". . . . . . . ",
			". C2. . . C2. ",
			". . . . . . . ",
			". . . . . . . ",
		],
	},
}

const CITADEL := {
	"name": "Citadel", "note": "Juggernaut for four: two reactors, three shields, guns on both decks.",
	"layers": {
		0: [
			". # # # # # # # . ",
			"# # h h X h h # # ",
			"# D h h Sfh h D # ",
			"# h B h R h M h # ",
			"Slh h h h h h h Sr",
			"# h O h R h O h # ",
			"# D h H Sbh h D # ",
			"# T h T h T h T # ",
			". T . T . T . T . ",
		],
		1: [
			". . . . . . . . . ",
			". . . LpLpLp. . . ",
			". . . . . . . . . ",
			". C1. . . . . C1. ",
			". . . L2. L2. . . ",
			". C3. . . . . C3. ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
		],
		-1: [
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . # # # . . . ",
			". . K2# # # K2. . ",
			". . . # # # . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
		],
	},
}

const LIGHTHOUSE := {
	"name": "Lighthouse", "note": "Behemoth for five: command deck plus a backup bridge, three reactors, four shields over the front and flanks, an open stern. Slow.",
	"layers": {
		0: [
			". . . # # # # # . . . ",
			". . # # h X h # # . . ",
			". # # S h h h S # # . ",
			"# # D h h h h h D # # ",
			"# h h B h R h M h h # ",
			"Slh h h h h h h h h Sr",
			"# h O h h R h h O h # ",
			"# h h h h W h h h h # ",
			"# h B h h R h h M h # ",
			"# # D h h h h h D # # ",
			"# T h T h T h T h T # ",
			". T . T . T . T . T . ",
		],
		1: [
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . LpLpLp. . . . ",
			". . . . . . . . . . . ",
			". . C1. . . . . C1. . ",
			". . . . # # # . . . . ",
			". . K2. # D # . K2. . ",
			". . . . # # # . . . . ",
			". . C1. . . . . C1. . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
		],
		-1: [
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . L3. . . . . L3. . ",
			". . . . # # # . . . . ",
			". . C4. # D # . C4. . ",
			". . . . # # # . . . . ",
			". . L3. . . . . L3. . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
		],
	},
}

## Order shown in menus: small and fast first, huge and shielded last.
const ORDER := ["Glint", "Dart", "Mallet", "Needle", "Ranger", "Lancer", "Wasp", "Vanguard",
	"Ravager", "Redoubt", "Citadel", "Lighthouse"]
const ALL := {"Glint": GLINT, "Dart": DART, "Mallet": MALLET, "Needle": NEEDLE, "Ranger": RANGER,
	"Lancer": LANCER, "Wasp": WASP, "Vanguard": VANGUARD, "Ravager": RAVAGER,
	"Redoubt": REDOUBT, "Citadel": CITADEL, "Lighthouse": LIGHTHOUSE}
