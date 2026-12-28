class_name NestBench
## Other nests for the duel bench ("Nest" = the game's, "Nest0" = the one of v0.20, "Nest4" ...): the same
## house, other guns on its roof. "Ranger+Ranger:Nest4*turn180+Dart+Mosquito" =
## two Rangers come at its back while two guards are home.

const Pirates := preload("res://scripts/match/pirates.gd")

## name -> [part, column, row, facing] of each roof gun; rows count from the bow.
const GUNS := {
	"Nest": [],   # the one in the game, as it is
	"Nest0": [["laser", 1, 1, "front"], ["laser", 3, 1, "back"]],
	"Nest4": [["laser", 0, 1, "front"], ["laser", 2, 1, "front"], ["laser", 4, 1, "front"], ["laser", 2, 3, "back"]],
	"Nest5": [["laser", 0, 1, "front"], ["laser", 2, 1, "front"], ["laser", 4, 1, "front"], ["laser", 1, 3, "back"], ["laser", 3, 3, "back"]],
	"Nest6": [["laser", 0, 0, "front"], ["laser", 1, 1, "front"], ["laser", 2, 0, "front"], ["laser", 3, 1, "front"], ["laser", 4, 0, "front"], ["laser", 2, 3, "back"]],
	"Nest5u": [["laser", 0, 1, "front"], ["laser", 2, 1, "front"], ["laser", 4, 1, "front"], ["laser", 2, 3, "back"], ["laser", 2, 1, "front", -1]],
	"Nest6u": [["laser", 0, 1, "front"], ["laser", 2, 1, "front"], ["laser", 4, 1, "front"], ["laser", 2, 3, "back"], ["laser", 1, 1, "front", -1], ["laser", 3, 1, "front", -1]],
	"Nest3m": [["laser_m", 0, 0, "front"], ["laser_m", 3, 0, "front"], ["laser", 2, 3, "back"]],
	"Nest4m": [["laser_m", 0, 0, "front"], ["laser_m", 3, 0, "front"], ["laser", 2, 3, "back"], ["laser_m", 1, 0, "front", -1]],
	"Nest4c": [["laser_m", 0, 0, "front"], ["laser_m", 3, 0, "front"], ["laser", 2, 3, "back"], ["cannon", 1, 0, "front", -1]],
}


static func design(what: String) -> Dictionary:
	var d: Dictionary = Pirates.nest_design()
	d.name = what
	if GUNS[what].is_empty():
		return d
	d.cells = d.cells.filter(func(c): return c[2] == 0)
	var n := 0
	for g in GUNS[what]:
		n += 1
		d.cells.append([g[0], g[1] - 2, g[4] if g.size() > 4 else 1, g[2] - 2, "gun%d" % n, g[3]])
	return d


## How many of its guns bear on a ship 250 m off, every 15 degrees, level and 30 up.
static func arcs(s: Node) -> String:
	var out := ""
	for el in [0, 30, -30]:
		var row := []
		for az in range(0, 360, 15):
			var to: Vector3 = Vector3(sin(deg_to_rad(az)) * cos(deg_to_rad(el)), sin(deg_to_rad(el)), -cos(deg_to_rad(az)) * cos(deg_to_rad(el))) * 250.0
			var n := 0
			for i in s.types.size():
				if Defs.family(s.types[i]) == "laser" and Gunnery.can_bear(s, i, (s.global_basis * (to - s.cell_pos(i))).normalized()) == "":
					n += 1
			row.append(n)
		out += "ARCS %s %+d deg up: %s\n" % [s.design.name, el, row]
	return out
