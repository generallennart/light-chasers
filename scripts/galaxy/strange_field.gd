class_name StrangeField
extends RefCounted
## When a seed turns a star, one ore field of that system turns too (vision and
## economy, 29 Dec; TRIAL, off: --strange-field or the setting strange_field).
## Six pieces of strange matter, one in each of six rocks, once a match: just what a
## seed eats, so whoever fired it is no further, and for the others it is two warheads.
## A star that is strange from the start has its own fields of it already.

const PIECES := 6
const FROM_BASE := 15000.0   # m: neutral ground, no base's guns over it

## Elsewhere, white and silent, behind the star's own news; in that system the large amber plate.
const NEWS := "an ore field there too, 6 pieces"
const HEAD := "AN ORE FIELD HERE TURNED TO STRANGE MATTER"
const WHAT := "6 pieces of it, marked on the map: carry them only behind a shield"

## Its note on the map, before anybody flies in alone (vision, 29 Dec).
const NAME := "STRANGE MATTER FIELD"   # printed on the map
const CREW := "needs a shield kept up: one flies, one carries batteries"

static var FLAG := "--strange-field" in OS.get_cmdline_user_args()


static func on() -> bool:
	return FLAG or bool(EconDefs.knob("strange_field", false))


## Host: the field that turns in this system, {} = none fits.
static func pick(ph: Node, sys: int) -> Dictionary:
	var g: Node = ph.galaxy
	var arena: Node = ph.arena
	var s: Dictionary = g.system(sys)
	var bases: Array = arena.ships.values().filter(func(b): return b.alive and b.design.get("base", false) and g.ship_system(b) == sys).map(func(b): return b.global_position)
	var fields := {}   # field -> its rocks that still hold ore, the biggest first
	for i in arena.rock_info.size():
		var info: Dictionary = arena.rock_info[i]
		if int(info.system) == sys and int(info.pocket) >= 0 and info.kind == "rock" and not info.get("motion", false) and float(info.amount) > 0.01:
			fields.get_or_add(int(info.pocket), []).append(i)
	var best := {}
	var most := -INF
	for f: int in fields:
		var at: Vector3 = s.offset + s.pockets[f].pos
		if GalaxyGen._find_hurts(s, s.pockets[f].pos):
			continue
		var near := INF
		for b: Vector3 in bases:
			near = minf(near, b.distance_to(at))
		if near < FROM_BASE:
			continue
		# Room for six rocks counts before all else, then the way from the bases.
		var worth := minf(fields[f].size(), PIECES) * 1e6 + (minf(near, 200000.0) if bases else -at.distance_to(s.offset))
		if worth > most:
			most = worth
			best = {"sys": sys, "field": f}
	if best.is_empty():
		return {}
	var rocks: Array = fields[best.field]
	rocks.sort_custom(func(a, b) -> bool: return float(arena.rocks[a][1]) > float(arena.rocks[b][1]))
	rocks = rocks.slice(0, PIECES)
	best["rocks"] = {}
	for n in PIECES:
		var i: int = rocks[n % rocks.size()]
		best.rocks[i] = int(best.rocks.get(i, 0)) + 1
	return best


## Every peer: the field is strange matter now. Its other rocks hold nothing more.
static func turn(ph: Node, f: Dictionary) -> void:
	var arena: Node = ph.arena
	var s: Dictionary = ph.galaxy.system(int(f.sys))
	var econ = arena.get("economy")
	s.pockets[f.field].material = "strange_matter"
	s.pockets[f.field].kind = "strange"
	for i in arena.rock_info.size():
		var info: Dictionary = arena.rock_info[i]
		if int(info.system) != int(f.sys) or int(info.pocket) != int(f.field) or info.kind != "rock":
			continue
		var n := float(f.rocks.get(i, 0))
		info.merge({"material": "strange_matter" if n > 0.0 else "", "amount": n, "max_amount": n, "start": n}, true)
		if econ != null:
			econ.asteroids.renew(i)

