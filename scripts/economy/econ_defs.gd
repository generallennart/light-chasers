class_name EconDefs
## Every economy number in one place (design bible, "Thin slice for code":
## https://claude.ai/artifact/JRkh5V97NibJqsbQs6DuLR). Units: value (1 Ferrite
## = 1), material units, seconds, metres. All are first guesses for playtests.

## Materials. Shape is the cue players learn; colour is muted and never alone
## (clarity thread checked these for deuteranopia and protanopia).
const MATERIALS := {
	"ferrite":   {"name": "Ferrite",   "value": 1, "icon": "square",  "color": Color("9aa0a6")},
	"volatiles": {"name": "Volatiles", "value": 2, "icon": "droplet", "color": Color("7a5a30")},
}
## The thin slice mines only these two.
const SLICE := ["ferrite", "volatiles"]

## Recipes from the bible's parts catalogue. Materials outside the slice are
## paid in slice materials of the same value until they can be mined
## (see SUBSTITUTE), so every price already has its final value.
const RECIPES := {
	"hull":     {"ferrite": 4},
	"armor":    {"ferrite": 10},
	"spikes":   {"ferrite": 20},
	"helm":     {"ferrite": 40, "volatiles": 10},
	"bridge":   {"ferrite": 90, "volatiles": 30},
	"command":  {"ferrite": 150, "coil": 30, "focus": 5},
	"reactor":  {"ferrite": 40, "volatiles": 20},
	"thruster": {"ferrite": 10, "volatiles": 5},
	"shield":   {"ferrite": 40, "volatiles": 20},
	"reactor_l":  {"ferrite": 120, "volatiles": 60},
	"thruster_l": {"ferrite": 30, "volatiles": 15},
	"shield_l":   {"ferrite": 120, "volatiles": 60},
	"laser":    {"ferrite": 30, "volatiles": 15},
	"cannon":   {"ferrite": 35, "volatiles": 5},
	"rocket":   {"ferrite": 25, "volatiles": 10},
	"pd":       {"ferrite": 20, "volatiles": 5},
	# Prototype weapon variants: cheap ~0.6x the S part's value and a bit worse
	# per value; M ~2.3x value for 2.5x damage, L ~5.5x for 6x (bigger is
	# better per value, G's rule; scripts/dev/weapons_test.gd checks it).
	"laser_lite": {"ferrite": 23, "volatiles": 11},
	"laser_rapid": {"ferrite": 45, "volatiles": 15},
	"teleporter": {"ferrite": 90, "volatiles": 30},
	"teleporter_l": {"ferrite": 180, "volatiles": 70},
	"dock_spike": {"ferrite": 80, "volatiles": 5},
	"strange_seeder": {"ferrite": 120, "exotics": 90},
	"strange_launcher": {"ferrite": 180, "volatiles": 40, "exotics": 20},
	"laser_m":  {"ferrite": 74, "volatiles": 32},
	"laser_l":  {"ferrite": 170, "volatiles": 80},
	"laser_base": {"ferrite": 74, "volatiles": 32},
	"laser_heavy": {"ferrite": 100, "volatiles": 40},
	"gun_desk": {"ferrite": 40, "volatiles": 10},
	"lookout":  {"ferrite": 210, "volatiles": 70},   # 350, as bought (Roof)
	"cannon_lite": {"ferrite": 24, "volatiles": 4},
	"cannon_m": {"ferrite": 84, "volatiles": 10},
	"cannon_l": {"ferrite": 204, "volatiles": 22},
	"rocket_lite": {"ferrite": 18, "volatiles": 7},
	"rocket_m": {"ferrite": 62, "volatiles": 21},
	"rocket_l": {"ferrite": 140, "volatiles": 54},
	"pd_l":     {"ferrite": 55, "volatiles": 15},
	"hook":     {"ferrite": 35, "volatiles": 5},
	"tractor":  {"ferrite": 100, "volatiles": 20},
	"medbay":   {"ferrite": 20, "biomass": 15},
	"medbay_s": {"ferrite": 12, "biomass": 9},
	"o2":       {"ferrite": 25, "volatiles": 5},
	"extinguisher": {"ferrite": 5},
	"hatch":    {"ferrite": 10},
	"pod":      {"ferrite": 35, "volatiles": 10},
	"mining":   {"ferrite": 30, "volatiles": 10},
	"collector": {"ferrite": 25, "volatiles": 10},
	"cargo":    {"ferrite": 15},
	"storage_l": {"ferrite": 45},
	# Shuttle parts (builder, G's sketch): bigger is better per value.
	"core_s":   {"ferrite": 30, "volatiles": 5},
	"thruster_s": {"ferrite": 12, "volatiles": 3},
	"wedge":    {"ferrite": 5},
	"nose":     {"ferrite": 5},
	# Doors and deck hatches are built and paid like parts (G, 2026-12-09,
	# Cosmoteer): one entry per door in the design.
	"door":     {"ferrite": 5, "volatiles": 1},
	"refinery": {"ferrite": 80, "volatiles": 20},
	"dock":     {"ferrite": 60},
	"fabricator": {"ferrite": 150, "volatiles": 50},
	"yard":     {"ferrite": 260, "volatiles": 60, "biomass": 20},
	# The room that holds the Core. It had no recipe, so a lost one came back
	# for the 10 Ferrite fallback (vision 23 Dec: a fault). Only bases carry it.
	# Had no recipe before 23 Dec and cost the 10 Ferrite fallback. Values are
	# the builder's (DesignLib.BIBLE); econ_test holds the two tables together.
	"control":  {"ferrite": 40, "volatiles": 10},
	"control_l": {"ferrite": 100, "volatiles": 30},
	"scanner":  {"ferrite": 30, "volatiles": 10},
	"deep_scanner": {"ferrite": 50, "volatiles": 20},
	"jump":     {"ferrite": 30, "volatiles": 15},
	"jump_l":   {"ferrite": 60, "volatiles": 30},
	"booster_s": {"ferrite": 16, "volatiles": 7},
	"booster":  {"ferrite": 36, "volatiles": 17},
	"ion":      {"ferrite": 45, "volatiles": 15},
	"emp":      {"ferrite": 45, "volatiles": 15},
	"stunner":  {"ferrite": 55, "volatiles": 15},
	"halberd":  {"ferrite": 300, "volatiles": 70},   # the strongest single gun (vision 23 Dec)
	"emitter":  {"ferrite": 45, "volatiles": 15},
	"prism":    {"ferrite": 45, "volatiles": 20},
	"aperture": {"ferrite": 40, "volatiles": 10},
	"firebomb": {"ferrite": 20, "volatiles": 20},
	"breachbomb": {"ferrite": 40, "volatiles": 10},
	"probe":    {"ferrite": 45, "volatiles": 15},
	"probe2":   {"ferrite": 70, "volatiles": 20},
	"ward":     {"ferrite": 50, "volatiles": 10},
	"drones":   {"ferrite": 45, "volatiles": 10},
	"drones_watch": {"ferrite": 55, "volatiles": 10},
	"drones_guard": {"ferrite": 55, "volatiles": 15},
	"drones_fight": {"ferrite": 88, "volatiles": 25},
	"saw":      {"ferrite": 60},
	"grinder":  {"ferrite": 50},
	"cloak":    {"ferrite": 80, "volatiles": 20},
	"mines":    {"ferrite": 40, "volatiles": 15},
	"charge":   {"ferrite": 4, "volatiles": 3},
	"ram":      {"ferrite": 20},
	"vault":    {"ferrite": 280, "volatiles": 80, "biomass": 5},
}
## Value-neutral stand-ins (a Coil 5 = 3 Ferrite + 1 Volatiles, and so on).
const SUBSTITUTE := {
	"biomass": {"volatiles": 1},
	"exotics": {"ferrite": 4, "volatiles": 3},
	"alloy":   {"ferrite": 3, "volatiles": 1},
	"coil":    {"ferrite": 3, "volatiles": 1},
	"charge":  {"ferrite": 1, "volatiles": 2},
	"gel":     {"ferrite": 1, "volatiles": 3},
	"focus":   {"ferrite": 6, "volatiles": 6},
}
## Built first when a print cannot be paid in full, so a ship with ghost
## parts can always fly.
const CRITICAL := ["helm", "bridge", "command", "reactor", "thruster", "reactor_l", "thruster_l", "core_s", "thruster_s",
	"jump", "jump_l"]   # launched early a Vanguard flew 35 km to a gate it could not use (crew, 28 Dec)
## Then this, whatever order the ship was drawn in: a Vanguard with one room
## changed used to leave the yard with its corridors and stores and without a
## gun (29 Dec). Air before guns: a ship without a gun is weak, one without air
## kills its own crew (vision, 29 Dec). Families; "gun" = whatever fires; what is not named comes
## before the plates.
const PRINT_AFTER := ["hull", "hatch", "o2", "gun", "shield", "control", "medbay", "", "armor", "cargo"]


## [what is printed when, how many of them a ship needs to fly at all]: indices
## into d.cells, doors as -1, -2 ... Planned parts are not printed.
static func print_order(d: Dictionary) -> Array:
	var first := []
	var rest := []
	for i in d.cells.size():
		if d.cells[i].size() > 7 and d.cells[i][7]:
			continue
		if d.cells[i][0] in CRITICAL:
			first.push_front(i)
		else:
			rest.append(i)
	# Within a family the cheap ones first (the most guns for what is there),
	# then by name: the yard and the builder tell the same parts for one ship.
	var rank := func(i: int) -> Array:
		var t: String = d.cells[i][0]
		var f: String = t if t == "hatch" else ("gun" if Defs.MODULES[t].has("weapon") else Defs.family(t))
		var price := 0.0
		var c := part_cost(t)
		for m in c:
			price += c[m]
		return [PRINT_AFTER.find(f if f in PRINT_AFTER else ""), price, t, i]
	var turn := {}
	for i in rest:
		turn[i] = rank.call(i)
	rest.sort_custom(func(a, b): return turn[a] < turn[b])
	# Doors with the parts it flies by: whoever launches early can walk.
	for n in Doorways.of_design(d).size():
		first.append(-1 - n)
	return [first + rest, first.size()]

# --- Gathering ------------------------------------------------------------------
## Value per second per mining laser on a good source (45 per minute).
const MINING_VALUE_PER_S := 0.75
const MINING_RANGE := 150.0
## Raw takes 3x the space of refined. A cargo bay holds 180 refined units.
const RAW_SPACE := 3.0
const CARGO_PER_TILE := 180.0
## Rocks: share that are ice (Volatiles), and units per m^2 of radius.
const ICE_SHARE := 0.35
const ROCK_UNITS_PER_R2 := 9.0
## Abundance knob names -> multiplier on rock amounts.
const ABUNDANCE := {"absent": 0.0, "scarce": 0.5, "normal": 1.0, "rich": 2.0}

# --- Asteroids and pickups (Cosmoteer in 3D, design doc
# https://claude.ai/artifact/DTz48HamP6TQDZtjCFaf9t) -----------------------------
## Chunk edge in metres; rocks bigger than 6 chunks across use bigger chunks.
const CHUNK := 6.0
## Ore one piece holds. Few and large pieces read as a rock, and a mouse stays on
## them (vision, 30 Dec; it was 4 until then): the rock holds the same ore.
const ORE_PER_CHUNK := 10.0
const PIECE_PICKUP := 8.0      # at most this much floats free in one crate: two storage squares
const RARE_PER_CHUNK := 4.0   # rare matter keeps small pieces: few units, whole ones
## Refined material one salvage pickup holds (cut loose from a wreck).
const SALVAGE_PICKUP := 8.0
## Toughness a mining laser cuts per second, and what chunks take: a rock
## chunk 40 (5 s), an ore chunk 8 per point of value it holds (about one
## value per second per laser on pure ore; rock in the way brings it to the
## bible's 45 value per minute).
const CUT_RATE := 8.0
const ROCK_TOUGH := 40.0
const ORE_TOUGH_PER_VALUE := 9.5
## Collector tractor beams (4 per collector part) and how fast they pull.
const COLLECT_RANGE := 150.0
const PULL_SPEED := 20.0
## A ship with no collector scoops pickups its hull touches below this
## relative speed (a slow fallback, vision thread 2026-12-09).
const SCOOP_SPEED := 15.0
## Unclaimed pickups vanish after this many seconds.
const PICKUP_LIFE := 300.0

# --- Bases ----------------------------------------------------------------------
const DOCK_RANGE := 100.0
## Spare rounds a dock loads into a hold per second, and the value it always
## leaves in the team's store (more than a Dart costs).
const DOCK_ROUNDS_PER_S := 1.0
const DOCK_RESERVE := 600
## A full load of spares costs at most this share of the ship's value.
const SPARES_SHARE := 0.15
const UNLOAD_RATE := 40.0          # units per second moved from a docked ship
## Refined units per second per refinery tile on a base. The bible's Outpost
## does 2/s; with three tiles a team of four farmers is not throttled.
const REFINE_PER_TILE := 2.0
## A docked ship is repaired and its ghost parts filled at the printing rate.
const DOCK_REPAIR_HP := 30.0       # HP per second per damaged part

# --- Printing -------------------------------------------------------------------
const PRINT_VALUE_PER_S := 20.0
## No free fallback ships (G, 2026-12-07). Each player starts in a ship, and
## the base holds spare ships equal to 51% of the team's players, rounded
## (2 for 3 players, 2 for 4). A dead player respawns at base and takes a
## spare, or joins a teammate. Dying early is cheap, dying a lot is not.
const SPARE_SHARE := 0.51
## Starting and spare ships alternate through this list.
const START_SHIPS := ["Gleaner", "Wayfarer"]
## Was 1500 until every part had a real price (23 Dec 2026, vision).
const START_BANK := 1750
## One miner stands at every team's own dock from the start, nobody aboard, so the
## first thing the screen asks for (ore) is possible at once. Most of its price (556)
## comes out of the start money, before a rough home's help. What is left has to pay for
## the cheapest ship that fights with a full jump tank and a little more (vision, 30 Dec).
const START_MINER := "Gleaner"
const START_MINER_PRICE := 500
## What every ship a player can start in is worth, with what comes to the store for it.
const START_LEVEL := 641.0
## Share of the base's storage the starting bank may fill. Rough homes get up to
## twice the bank, more than an Outpost holds; the rest follows as room frees up.
const BANK_FILL := 0.75
## Starting ships and spares come with fuel for this many jumps in their
## tanks (no cargo needed); after that a jump burns refined Volatiles.
const START_JUMPS := 2
## Passive income (G via vision, 2026-12-09): every base slowly earns a
## print, so a wiped team is rarely out for good. Value per minute per team
## while it has a working base; paid as Ferrite + Volatiles in START_FERRITE_SHARE.
## 75/min = a Sparrow (~280) in under 4 minutes, a Prospector in ~10.
const BASE_INCOME_PER_MIN := 75.0
## How the starting bank splits by value: the rest is Volatiles.
## A rock of rare matter holds this many times the value of a Ferrite rock of
## its size (at most RARE_ROCK_MAX) and takes as long to cut (rare-matter-plan.md).
const RARE_ROCK_WORTH := 2.0
const RARE_ROCK_MAX := 800.0
const START_FERRITE_SHARE := 0.6

## Seconds the base staff need to get a broken base medbay working, counted
## while the base is out of a fight (vision 2026-12-23).
const MEDBAY_MEND_TIME := 20.0

# --- Salvage --------------------------------------------------------------------
const WRECK_LIFE := 1200.0
const WRECK_FADE_TO := 0.5
## Share of a wreck's full value (paid parts, cargo, loaded ammo) a salvager
## gets back. G: your own wreck returns nearly everything; anyone else gets
## a decreased but still good return (knob econ_salvage_enemy).
## Rebuilding a wreck to take it (route A): what anyone but its builders pays.
const CAPTURE_REBUILD_MULT := 1.5
const SALVAGE_OWN := 0.95
const SALVAGE_ENEMY := 0.35
const SALVAGE_DERELICT := 0.6   # galaxy finds: nobody's wreck (vision 2026-12-10)

# --- Ammo -----------------------------------------------------------------------
## Cost per shot.
## Per volley. Bigger guns burn more (Cosmoteer: a deck cannon shell is 10
## ammo); Defs.WEAPONS "ammo_mult" is the multiple of the S round.
const AMMO := {
	"cannon_lite": {"name": "shell",  "cost": {"ferrite": 2, "volatiles": 2}},
	"cannon":   {"name": "shell",  "cost": {"ferrite": 3, "volatiles": 2}},
	"cannon_m": {"name": "heavy shell", "cost": {"ferrite": 8, "volatiles": 5}},
	"cannon_l": {"name": "deck shell", "cost": {"ferrite": 18, "volatiles": 12}},
	"rocket_lite": {"name": "rocket", "cost": {"ferrite": 5, "volatiles": 7}},
	"rocket":   {"name": "rocket", "cost": {"ferrite": 6, "volatiles": 9}},
	"rocket_m": {"name": "missile salvo", "cost": {"ferrite": 15, "volatiles": 22}},
	"rocket_l": {"name": "HE missile", "cost": {"ferrite": 36, "volatiles": 54}},
	"strange_launcher": {"name": "Strange warhead", "cost": {"ferrite": 310, "volatiles": 210}},
}


# --- Helpers --------------------------------------------------------------------

## What a rock can hold: value, colour and shape of a material or of rare matter.
static func ore_info(m: String) -> Dictionary:
	if MATERIALS.has(m):
		return MATERIALS[m]
	if Items.is_rare(m):
		var k: Dictionary = Items.KINDS[m]
		return {"name": k.name, "value": k.value, "icon": k.shape, "color": k.color}
	return {"name": m, "value": 1, "icon": "square", "color": MATERIALS.ferrite.color}


## What a rock holds, by its name: "Ferrite", "Pure Ferrite". Pure (info.pure,
## set where the galaxy places it, never in a home system): what is cut comes
## aboard refined, in a quarter of the room (specs/pure-metal-plan.md).
static func rock_holds(info: Dictionary) -> String:
	return ("Pure " if is_pure(info) else "") + str(ore_info(str(info.material)).name)


static func is_pure(info: Dictionary) -> bool:
	return info.get("pure", false) and MATERIALS.has(info.material)


## The kind of goods a piece of this rock is.
static func rock_goods(info: Dictionary) -> String:
	return info.material if Items.is_rare(info.material) or is_pure(info) else Items.ore(info.material)


static func knob(key: String, fallback):
	return Net.settings.get(key, fallback)


## Slice materials needed for one part.
static func part_cost(type: String) -> Dictionary:
	var out := {}
	var recipe: Dictionary = RECIPES.get(type, {"ferrite": 10})
	for m in recipe:
		var n: int = recipe[m]
		if MATERIALS.has(m):
			out[m] = out.get(m, 0) + n
		else:
			for s in SUBSTITUTE[m]:
				out[s] = out.get(s, 0) + n * SUBSTITUTE[m][s]
	return out


## What part `i` of a ship leaves as scrap: what it cost to build, or the share
## of it that the ship carries (a pirate nest's dear guns, Pirates.NEST_SCRAP).
static func scrap_of(s: Node, i: int) -> Dictionary:
	var out := part_cost(s.types[i])
	var share: Dictionary = s.get_meta("scrap_share", {})
	for m in out:
		out[m] = out[m] * float(share.get(m, 1.0))
	return out


static func value_of(cost: Dictionary) -> float:
	var v := 0.0
	for m in cost:
		v += cost[m] * MATERIALS[m].value
	return v


static func add_to(into: Dictionary, cost: Dictionary, times := 1.0) -> void:
	for m in cost:
		into[m] = into.get(m, 0.0) + cost[m] * times


## Whole design, including guns' full built-in ammo stores. Finding the doors of
## a big ship takes tens of milliseconds, so the bill is kept until the design's
## parts or doors change. The caller gets its own copy.
const BILLS_KEPT := 256
static var _bills := {}

static func design_cost(d: Dictionary) -> Dictionary:
	var key := [hash(d.cells), d.cells.size(), hash(d.doors) if d.has("doors") else -1, Supply.store_mult]
	if not _bills.has(key):
		if _bills.size() >= BILLS_KEPT:
			_bills.clear()
		_bills[key] = _design_cost(d)
	return _bills[key].duplicate()


static func _design_cost(d: Dictionary) -> Dictionary:
	var out := {}
	var free_hatch := true
	for c in d.cells:
		if c.size() > 7 and c[7]:
			continue  # ghost: planned, not built
		if c[0] == "hatch" and free_hatch:
			free_hatch = false   # G: the first outer hatch per ship is free
			continue
		add_to(out, part_cost(c[0]))
		if AMMO.has(c[0]):
			add_to(out, AMMO[c[0]].cost, Supply.capacity(c[0]) if Supply.kind(c[0]) == "ammo" else 0.0)
	add_to(out, part_cost("door"), Doorways.of_design(d).size())
	return out


static func design_value(d: Dictionary) -> float:
	return value_of(design_cost(d))


static func print_time(value: float) -> float:
	return value / print_rate()


## Print/repair speed in value per second; the test lab's instant build multiplies it.
static func print_rate() -> float:
	return PRINT_VALUE_PER_S * float(knob("econ_print_mult", 1.0))


## A warhead: a disc with the sign of the matter inside cut out of it. It
## fills its square: 8 px of size are all a store tile has.
static func draw_warhead(on: CanvasItem, at: Vector2, kind: String, size: float) -> void:
	var h := size * 0.5
	var hole := Color(0.03, 0.04, 0.07)
	on.draw_circle(at, h * 1.35, Items.KINDS[kind].color)
	if Items.KINDS[kind].in == "cross":
		on.draw_rect(Rect2(at + Vector2(-h, -h * 0.28), Vector2(h * 2.0, h * 0.56)), hole)
		on.draw_rect(Rect2(at + Vector2(-h * 0.28, -h), Vector2(h * 0.56, h * 2.0)), hole)
	else:
		on.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -h * 1.05), at + Vector2(h * 0.95, h * 0.62), at + Vector2(-h * 0.95, h * 0.62)]), hole)


## A material's sign, the same on every screen: square Ferrite, droplet Volatiles.
static func draw_sign(on: CanvasItem, at: Vector2, m: String, size: float) -> void:
	var col: Color = MATERIALS[m].color.lightened(0.25)
	match MATERIALS[m].icon:
		"square":
			on.draw_rect(Rect2(at - Vector2(size, size) * 0.5, Vector2(size, size)), col)
		"droplet":
			var r := size * 0.42
			var c := at + Vector2(0, size * 0.15)
			on.draw_circle(c, r, col)
			on.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.92, -r * 0.35), c + Vector2(r * 0.92, -r * 0.35), at + Vector2(0, -size * 0.6)]), col)


## How much of the price the team cannot pay yet, in words. A count of parts
## went up when a big room went out and ten bits of corridor filled the hole.
static func later(q: Dictionary) -> String:
	var share := 1.0 - paid_share(q)
	for w in LATER:
		if share < w[0]:
			return w[1]
	return LATER[-1][1]


## Up to this share of the price: these words (vision, 29 Dec).
const LATER := [[0.1, "a few parts come later"], [0.3, "about a quarter comes later"], [0.42, "about a third comes later"],
	[0.6, "about half comes later"], [1.01, "most of it comes later"]]


## What of it you would miss, guns first: "Heavy laser M, O2 generator, Control
## room and more". Corridor, plates and stores have no name here.
static func later_what(q: Dictionary, most := 3) -> String:
	var rank := func(t: String) -> int:
		if Defs.MODULES[t].has("weapon"):
			return 0
		return ["o2", "shield", "jump", "control", "medbay"].find(Defs.family(t)) + 1 if Defs.family(t) in ["o2", "shield", "jump", "control", "medbay"] else 9
	var n := {}
	for t: String in q.get("later", []):
		if not Defs.family(t) in ["hull", "armor", "cargo", "spikes"]:
			n[t] = n.get(t, 0) + 1
	var kinds: Array = n.keys()
	kinds.sort_custom(func(a, b): return rank.call(a) < rank.call(b))
	var said := kinds.slice(0, most).map(func(t): return ("%d " % n[t] if n[t] > 1 else "") + DesignLib._plain(t))
	return ", ".join(said) + (" and more" if kinds.size() > most else "")


## 0..1: the part of a price (Economy.quote) that lies in the store.
static func paid_share(q: Dictionary) -> float:
	var need := 0.0
	var got := 0.0
	for m in q.cost:
		var v: float = MATERIALS[m].value
		need += q.cost[m] * v
		got += minf(q.have.get(m, 0.0), q.cost[m]) * v
	return clampf(got / maxf(need, 1.0), 0.0, 1.0)
