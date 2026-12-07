class_name Designs
## Premade ship designs for the combat prototype.
## Cells are [type, x, y, z, seat]. -Z is forward, +Y is up.
## seat: "helm" = fired by the pilot, "gun1"/"gun2" = fired by that gunner.

const RANGER := {
	"name": "Ranger", "class": "Corvette",
	"seats": ["helm", "gun1"],
	"cells": [
		["helm", 0, 0, -2, ""],
		["laser", -1, 0, -3, "helm"], ["laser", 1, 0, -3, "helm"],
		["armor", 0, 0, -1, ""], ["hull", -1, 0, -1, ""], ["hull", 1, 0, -1, ""],
		["reactor", 0, 0, 0, ""],
		["cannon", 0, 1, 0, "gun1"],
		["clone", 0, 0, 1, ""],
		["pod", -1, 0, 0, ""], ["medbay", 1, 0, 0, ""],
		["thruster", -1, 0, 1, ""], ["thruster", 1, 0, 1, ""], ["thruster", 0, 0, 2, ""],
	],
}

const VANGUARD := {
	"name": "Vanguard", "class": "Frigate",
	"seats": ["helm", "gun1", "gun2"],
	"cells": [
		["armor", -1, 0, -4, ""], ["armor", 0, 0, -4, ""], ["armor", 1, 0, -4, ""],
		["laser", -2, 0, -3, "helm"], ["helm", 0, 0, -3, ""], ["laser", 2, 0, -3, "helm"],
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

const ALL := {"Ranger": RANGER, "Vanguard": VANGUARD}
