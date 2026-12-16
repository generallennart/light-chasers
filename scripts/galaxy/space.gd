class_name Space
## How big space is next to ships (G 2026-12-10 20:46: "the spaceships are
## HUUUUUUGE compared to stars"; vision picked 10x by look).
##
## Two knobs, because one world holds every system and single-precision
## floats lose detail far from the origin (a 10x wider world made slow ships
## stick and 2 m interiors jitter):
## - BODY: star and black-hole radii (x10). A star's corona and heat band keep
##   their depth in metres above the bigger surface, so a star fills the sky
##   long before it can hurt you; a hole's horizon is its body and scales.
##   Capped at BODY_CAP of the system radius (giants).
## - WORLD: system radius, gate distance, orbits, field reach, cruise (x1.5).
## - PLANET: worlds and moons (x3), never more than PLANET_CAP of their star.
## Ship-scale things never change: rocks, pockets, meteor fields, tangle
## hollows, combat and sight ranges, the 850 m jump arrival, the Outpost.

const DEFAULT_BODY := 10.0
const DEFAULT_WORLD := 1.5
const PLANET := 3.0
const BODY_CAP := 0.3        # a star's radius at most this share of its system's
const PLANET_CAP := 0.6      # a world's radius at most this share of a compact body's / hole's
const PLANET_CAP_STAR := 0.18  # ... and of an ordinary star's (vision: worlds clearly smaller)

## SPACE-LOCAL stage B (specs/system-local-coords.md): every system's centre
## at the origin; a position means something only with its system id.
## DEFAULT since 2026-12-16 (every guard green stacked). --no-stack lays the
## systems side by side again (comparisons, old benches); --stack is accepted
## and changes nothing.
static var STACKED: bool = not "--no-stack" in OS.get_cmdline_user_args()

## --space-scale=N / --space-world=N override them (look comparisons).
static var BODY: float = _read("--space-scale=", DEFAULT_BODY)
static var WORLD: float = _read("--space-world=", DEFAULT_WORLD)
## Camera far planes: whole systems and their huge suns must draw.
static var FAR: float = 100000.0 * maxf(WORLD, 1.0) * 1.5


static func _read(flag: String, def: float) -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(flag):
			return maxf(1.0, a.trim_prefix(flag).to_float())
	return def


## World scale for a system type (Tangled space is ship-scale hollows).
static func of(type: String) -> float:
	return 1.0 if type == "tangle" else WORLD


## Body scale for a star of base radius r0 in a system of `radius` metres.
static func body(type: String, r0: float, radius: float) -> float:
	if type == "tangle" or r0 <= 0.0:
		return 1.0
	return maxf(1.0, minf(BODY, BODY_CAP * radius / r0))


## Planet scale (and the star radius it must stay under).
static func planet(type: String) -> float:
	return 1.0 if type == "tangle" else PLANET
