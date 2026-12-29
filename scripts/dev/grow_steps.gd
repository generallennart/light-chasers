class_name GrowSteps
extends RefCounted
## A Ranger grown into a frigate around everything it has: what each step adds
## (refit-at-dock-plan.md, "Growing"). Used by --grow-bench.
## An entry on the cell of an old part takes its place.
const ADDS := [
	["a heavy cannon on the roof", [["cannon_m", -3, 1, -1, "gun2", "front"]]],
	["a second reactor on the right", [["hull", 3, 0, 2], ["reactor", 4, 0, 2], ["hull", 4, 0, 1], ["hull", 5, 0, 1], ["armor", 6, 0, 2], ["armor", 6, 0, 3], ["thruster", 4, 0, 4], ["thruster", 5, 0, 4]]],
	["a shield on the left", [["hull", -3, 0, 2], ["shield", -5, 0, 2, "", "front"], ["thruster", -5, 0, 5], ["thruster", -4, 0, 5]]],
	["a heavy laser on the roof and point defence", [["laser_m", 2, 1, -1, "gun3", "front"], ["pd", 0, 1, 1]]],
]


## The drawing after `n` steps.
static func drawing(n: int) -> Dictionary:
	var d: Dictionary = DesignLib.get_design("Ranger").duplicate(true)
	for step in ADDS.slice(0, n):
		for a: Array in step[1]:
			var e: Array = a.duplicate()
			while e.size() < 8:
				e.append([0, 0, 0, 0, "", "", 0, false][e.size()])
			d.cells = d.cells.filter(func(c): return [c[1], c[2], c[3]] != [e[1], e[2], e[3]])
			d.cells.append(e)
	if n > 0:
		d.erase("doors")
		d.name = "Grown Ranger"
	return DesignLib.normalize(d)
