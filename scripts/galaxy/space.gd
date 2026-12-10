class_name Space
## One knob for how big space is next to ships (G 2026-12-10 20:46: "the
## spaceships are HUUUUUUGE compared to stars"). Every celestial size reads
## it: star and hole radii (kill, heat and discs are in units of r), planets
## and moons, system radius, gate distance and orbits, the reach of pulls.
## Ship-scale things do NOT: rocks, pockets, meteor fields, tangle hollows,
## combat and sight ranges, the 850 m jump arrival, the Outpost.
## Cruise in open space goes SCALE times faster, so crossing takes as long.

const DEFAULT := 4.0
## --space-scale=N on the command line overrides it (vision: compare 4/10/20).
static var SCALE: float = _read()


static func _read() -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--space-scale="):
			return maxf(1.0, a.trim_prefix("--space-scale=").to_float())
	return DEFAULT


## Scale for a system type (Tangled space is ship-scale hollows: unscaled).
static func of(type: String) -> float:
	return 1.0 if type == "tangle" else SCALE
