class_name Defs
## All tunable combat numbers live here, so balancing never means hunting
## through code. Units: metres, seconds, hit points.

enum Dmg { LASER, BALLISTIC, ROCKET }


## The part family a type behaves as ("reactor_l" -> "reactor").
static var _family_of := {}

static func family(t: String) -> String:
	var f = _family_of.get(t)
	if f == null:
		var m = MODULES.get(t)
		f = m.get("family", t) if m != null else t
		_family_of[t] = f
	return f

## Module types. size = cells (1 m each). hp = hit points.
## CONTROL (Cosmoteer command points): an OCCUPIED pilot seat supplies the
## "cp_supply" of the best working command part (helm 10; bigger command parts
## later), every player (or seat bot) aboard adds CP_PER_PLAYER. Empty helm =
## no helm control. Extra helm tiles add nothing (people are the limit). Systems with a "cp" cost
## run only while the budget covers them; the pilot picks the order (P).
## Equally effective whoever runs them: control decides IF a system works.
const CP_PER_PLAYER := 4
## Pilot stands up (to refuel, fight boarders): systems that were on stay on,
## running on stored power, for CP_HOLD_SECONDS ("only for a bit", G), then
## the helm's control is gone until someone sits down again.
const CP_HOLD_WHEN_HELM_EMPTY := true
const CP_HOLD_SECONDS := 12.0
## CAPTURE route B (specs/capture-rules.md; G 2026-12-16 "enter a crewless
## ship"). PROVISIONAL knobs (vision's reading, not G's words):
## seconds at an enemy cockpit, with no living owner crew aboard, to take it;
const CAPTURE_HOLD := 20.0   # vision r2: 10 s left owners 70 m away no real chance
## when a crewed ship's invisible seat bots leave for good: "boarded" = once
## its last living crew is gone AND enemy crew are aboard (a player dying
## alone in a skirmish keeps the gunners); "always" = as soon as the last
## living crew is gone;
const CAPTURE_BOTS_LEAVE := "boarded"
## a player who JOINS the match may be seated on a ship that has enemies on it.
## (Respawns follow the station's line instead, boarders or not: respawn.gd.)
const RESPAWN_ABOARD_WHEN_BOARDED := false
## Drone bodies (vision: "weak, one per seat bot, killable like FTL crew"):
## every bot-run seat has a drone sitting at it. Kill it and the seat stops.
## PROVISIONAL: hit points (pistol does PISTOL_DAMAGE 20), and drones shoot
## back at boarders on their deck within PISTOL_RANGE.
const DRONE_HP := 40.0
const DRONE_DAMAGE := 8.0
const DRONE_SHOT_GAP := 1.5
## Solo pilot away (vision, pending G): the autopilot keeps flying the
## preferred spot, and the one station the player physically mans stays
## online past the hold; everything else drops.
const SOLO_STATION_STAYS_ON := true
## Preferred spot measured from the enemy's heading (true) or from north.
const SPOT_FROM_HEADING := true
## Autopilot (helm empty) flies at this fraction of a player's top speed.
## G: it only ever flies, never shoots, and a player should beat it.
const AUTOPILOT_SPEED := 0.6
## Pilot away on autopilot: thrusters burn this much more energy (G).
const AUTOPILOT_ENERGY := 1.15
## Preferred spot around the enemy (hold N). G 2026-12-09: autopilot only
## holds current distance or movement, so the spot editor is off.
const PREFERRED_SPOT := false
## An offline gun bleeds its charge at this fraction of its charge time per
## second instead of losing it at once.
const CP_OFFLINE_DRAIN := 0.5
## Command parts: the ship's brains. Steering works and the ship lives while
## any of them works; the pilot sits at the best one.
const BRAINS := ["helm", "bridge", "command"]
## Pilot priority presets (P cycles). Each is an order of system groups.
const CP_MODES := [
	{"name": "BALANCED", "order": ["mix"]},
	{"name": "GUNS FIRST", "order": ["guns", "defence", "pod"]},
	{"name": "SHIELDS FIRST", "order": ["defence", "guns", "pod"]},
	{"name": "BOARDING", "order": ["pod", "defence", "guns"]},
]

## Storage squares per 3 m cell (vision 2026-12-09: a small part is 2x2
## squares). Knob in case G meant one square per cell.
const SQUARES_PER_CELL := 2
## Directions with no thruster still get this share of forward acceleration
## (manoeuvring jets). G 2026-12-09 Q15: a ship moves only the ways its
## thrusters push, so this is 0 now and missing directions only DRIFT.
const RCS_FLOOR := 0.0
## G Q15: with no thruster pushing a way, the ship still creeps that way,
## about an hour across a system (12 km): drift accel and top drift speed.
const DRIFT_ACCEL := 0.6
const DRIFT_SPEED := 3.5
## KNOB (provisional, G has not answered Q9 yet): true = each thruster pushes
## the way it faces (Cosmoteer); false = all thrust is shared by every axis.
const DIRECTIONAL_THRUST := true

## Storage squares a part holds (0 if it is not storage).
static func squares(t: String) -> int:
	return int(MODULES.get(t, {}).get("squares", 0))


## How much a thruster counts toward turning (small 2-direction ones 1.5).
static func turn_weight(t: String) -> float:
	return float(MODULES.get(t, {}).get("turn_weight", 1.0))


## Room footprints (G 2026-12-09, Cosmoteer-style multi-cell rooms, agreed
## with the doors thread): reactor 2x2, reactor_l 3x3, thruster/shield/clone/
## pod/deep scanner 1x2, medbay 2x2; HP scaled with the room.
const MODULES := {
	"hull":    {"hp": 85.0,  "color": Color("5a6273")},
	# Armour soaks a flat amount off every hit (lasers barely scratch it) and
	# costs a piercing shot ARMOR_PIERCE_COST of its pierce budget.
	"armor":   {"hp": 120.0, "color": Color("3b4250"), "soak": 12.0},
	# Cockpit: squishy (G: "cockpits are squishy"); its battery feeds every
	# gun the pilot fires (scripts/combat/supply.gd).
	"helm":    {"size": Vector3i(1, 1, 1), "hp": 80.0, "fragile": true,  "color": Color("4fc3f7"), "cp_supply": 10, "battery": 6},
	# Bigger command parts (bible: bridge, command deck). One tile for now;
	# sturdier and they give a full crew enough control for big ships.
	"bridge":  {"hp": 450.0,  "color": Color("81d4fa"), "cp_supply": 24, "battery": 8, "size": Vector3i(2, 1, 3)},
	"command": {"hp": 600.0,  "color": Color("b3e5fc"), "cp_supply": 50, "battery": 10, "size": Vector3i(4, 1, 4)},
	# Reactors make batteries (power_out per s, power_store held ready) that
	# crew carry to systems; blast_* when it dies.
	"reactor": {"hp": 480.0,  "color": Color("ffd54f"), "power_out": 0.15, "power_store": 4, "size": Vector3i(2, 1, 2)},
	# Thrusters burn their battery while thrusting (Supply.THRUST_DRAIN).
	"thruster":{"hp": 90.0,  "color": Color("ff8a65"), "thrust": 16.0, "boost": 1.6, "battery": 6, "pop_damage": 15.0, "size": Vector3i(1, 1, 2)},
	"shield":  {"hp": 110.0,  "color": Color("7e57c2"), "battery": 4, "seg_hp": 100.0, "shield_hp": 200.0, "regen": 40.0, "regen_delay": 1.5, "cp": 2, "size": Vector3i(2, 1, 3),
		"reach": 6.0, "arc_half": 45.0},
	# Size variants ("family" = the part they behave as; bigger is better per
	# cell and per value, G's rule). Every check of a family goes through
	# Defs.family(type), so new variants need no code changes.
	"reactor_l":  {"hp": 1200.0, "color": Color("ffd54f"), "family": "reactor", "power_out": 0.5, "power_store": 8, "size": Vector3i(3, 1, 3)},
	"thruster_l": {"hp": 170.0, "color": Color("ff8a65"), "family": "thruster", "thrust": 60.0, "boost": 0.0, "battery": 10, "size": Vector3i(2, 1, 3)},
	# Shuttle parts (G's 2026-12-09 sketch). Small energy core: half a reactor,
	# a small battery. Small 2-direction thruster: nozzles back and outward
	# (strafe), counts 1.5 for turning so shuttles are the most agile ships.
	"core_s":     {"hp": 30.0, "fragile": true, "color": Color("ffe082"), "family": "reactor", "power_out": 0.12, "power_store": 3,
		"blast_radius": 1.5, "blast_damage": 90.0},
	"thruster_s": {"hp": 28.0, "fragile": true, "color": Color("ffab91"), "family": "thruster", "thrust": 12.0, "boost": 1.4, "turn_weight": 1.5, "side_nozzle": true,
		"battery": 4, "pop_damage": 15.0},
	# Boosters (G 2026-12-16, v0.15: Shift in a fight boosts; "some actually
	# specialize on it"). One-way nozzles that push only while boosting, for
	# "burst" s, then recharge; each burst drains their own battery.
	"booster_s": {"hp": 40.0, "fragile": true, "color": Color("ffcc80"), "family": "booster", "boost_thrust": 30.0,
		"burst": 2.5, "recharge": 8.0, "battery": 4, "pop_damage": 10.0},
	"booster":   {"hp": 80.0, "color": Color("ffb74d"), "family": "booster", "boost_thrust": 70.0,
		"burst": 3.5, "recharge": 10.0, "battery": 6, "size": Vector3i(1, 1, 2)},
	# Armour wedges: triangular half-cells (hits treat them as a full cell).
	# "wedge" = right triangle, its facing names the cut-off corner (front =
	# front-left, right = front-right, back = back-right, left = back-left);
	# "nose" = a point toward its facing.
	# Spike plates: armour that gives half of a touching blow back (RAM_BACK): ram, saw, collision, never a shot.
	"spikes":  {"hp": 120.0, "color": Color("3b4250"), "family": "armor", "soak": 12.0, "spiked": true},
	"wedge":   {"hp": 60.0, "color": Color("3b4250"), "family": "armor", "soak": 12.0, "shape": "wedge"},
	"nose":    {"hp": 60.0, "color": Color("3b4250"), "family": "armor", "soak": 12.0, "shape": "nose"},
	# Big shields must sit on the outer hull (DesignLib.check): small ones
	# work through hull, big ones project from the skin.
	"shield_l":   {"hp": 200.0, "color": Color("7e57c2"), "family": "shield", "battery": 4, "seg_hp": 350.0, "shield_hp": 700.0, "regen": 120.0, "regen_delay": 2.0, "cp": 5, "size": Vector3i(3, 1, 6), "outside": true,
		"reach": 11.5, "arc_half": 80.0},
	# --- Prototype weapon families (Cosmoteer, translated; G 2026-12-08). Each
	# family has a cheap-and-worse 1x1, the standard S, and bigger M/L parts that
	# are better per cell and per value. Numbers per shot are in WEAPONS.
	"laser":   {"size": Vector3i(1, 1, 2), "hp": 45.0,  "color": Color("ef5350"), "weapon": "laser", "cp": 3},
	# Rapid-fire laser (G Q19): a hail of weak bolts. Shreds missiles and bare
	# parts, armour soaks most of each bolt.
	"laser_rapid": {"size": Vector3i(1, 1, 2), "hp": 50.0, "color": Color("ef9a9a"), "weapon": "laser_rapid", "family": "laser", "cp": 3},
	"laser_lite": {"hp": 25.0, "fragile": true, "color": Color("e57373"), "weapon": "laser_lite", "family": "laser", "cp": 2},
	"laser_m": {"hp": 120.0, "color": Color("e53935"), "weapon": "laser_m", "family": "laser", "cp": 5, "size": Vector3i(2, 1, 3)},
	"laser_l": {"hp": 300.0, "color": Color("c62828"), "weapon": "laser_l", "family": "laser", "cp": 8, "size": Vector3i(2, 1, 4)},
	# The Outpost's own guns that follow every ship (vision 28 Dec): their bolts
	# hit a shield as hard as a hull. Base only, not in the builder.
	"laser_base": {"hp": 120.0, "color": Color("e53935"), "weapon": "laser_base", "family": "laser", "cp": 5, "size": Vector3i(2, 1, 3), "model": "laser_m", "hidden": true, "base_only": true},
	# Roof guns of a field post and of the Outpost (vision 23 Dec): big barrels that
	# turn too slowly for anything under frigate size. Base only, not in the builder.
	"laser_heavy": {"hp": 120.0, "color": Color("c62828"), "weapon": "laser_heavy", "family": "laser", "cp": 5, "size": Vector3i(2, 1, 4), "model": "laser_l", "hidden": true, "base_only": true},
	"cannon":  {"size": Vector3i(2, 1, 2), "hp": 70.0,  "color": Color("bdbdbd"), "weapon": "cannon", "cp": 4},
	"cannon_lite": {"size": Vector3i(1, 1, 2), "hp": 50.0, "color": Color("a0a0a0"), "weapon": "cannon_lite", "family": "cannon", "cp": 3},
	"cannon_m": {"hp": 170.0, "color": Color("cfcfcf"), "weapon": "cannon_m", "family": "cannon", "cp": 6, "size": Vector3i(3, 1, 3)},
	"cannon_l": {"hp": 450.0, "color": Color("e0e0e0"), "weapon": "cannon_l", "family": "cannon", "cp": 10, "size": Vector3i(4, 1, 4)},
	"rocket":  {"size": Vector3i(2, 1, 2), "hp": 50.0,  "color": Color("ffa726"), "weapon": "rocket", "cp": 5},
	"rocket_lite": {"size": Vector3i(1, 1, 2), "hp": 38.0, "color": Color("ffb74d"), "weapon": "rocket_lite", "family": "rocket", "cp": 3},
	"rocket_m": {"hp": 130.0, "color": Color("fb8c00"), "weapon": "rocket_m", "family": "rocket", "cp": 6, "size": Vector3i(2, 1, 3)},
	"rocket_l": {"hp": 380.0, "color": Color("ef6c00"), "weapon": "rocket_l", "family": "rocket", "cp": 10, "size": Vector3i(3, 1, 4)},
	"pd":      {"hp": 40.0,  "color": Color("80cbc4"), "point_defense": true, "cp": 1},
	# Flak: longer reach, hurts every missile, pod and probe near its burst.
	"pd_l":    {"hp": 120.0, "color": Color("4db6ac"), "point_defense": true, "family": "pd", "cp": 3, "size": Vector3i(1, 1, 2),
		"pd_range": 160.0, "pd_damage": 6.0, "pd_cooldown": 0.25, "pd_burst": 12.0},
	# Life inside (FTL): the O2 generator refills every room's air while it
	# works and the reactor runs; damage slows it, broken = no refill. Ships
	# without one only get a weak sealed-cockpit refill from the helm.
	"o2":      {"hp": 60.0,  "color": Color("56b4e9"), "o2_refill": 2.5},
	# Wall cabinet with a fire extinguisher (G: picked up with USE). Carried,
	# it fights fire EXTINGUISHER_MULT times faster than bare hands.
	"extinguisher": {"hp": 30.0, "color": Color("e69f00")},
	# Outer hatch (G's sketch): opened with Q it vents its room to space,
	# which starves a fire (FTL door venting). Crew never step outside.
	"hatch":   {"hp": 70.0,  "color": Color("7b8a99")},
	# Control room (G answer 28: "merge camera, doors, drones and scanners all
	# into this one room", good and cheap variants). Works only while a
	# player MANS its seat ("control"; vision 2026-12-09). "controls" = what
	# that seat runs: ship.control_manned(kind). "link_range" (cells) = how
	# far linked guns / mining lasers may be (weapons thread). Builder owns
	# letters, footprints and presets; numbers are PROVISIONAL knobs.
	"control":   {"size": Vector3i(2, 1, 2), "hp": 60.0,  "color": Color("4fc3f7"), "cp": 2, "controls": ["doors", "cameras"], "link_range": 4},
	"control_l": {"hp": 180.0, "color": Color("29b6f6"), "family": "control", "cp": 4, "size": Vector3i(3, 1, 3),
		"controls": ["doors", "cameras", "drones", "scanners", "guns", "mining"], "link_range": 10},
	# Respawn station and healing room (G 17 Dec: the clone bay is gone). "heal"
	# = crew HP per second; both sizes bring crew back equally fast.
	"medbay":  {"hp": 200.0,  "color": Color("f48fb1"), "size": Vector3i(2, 1, 2), "heal": 15.0},
	"medbay_s": {"hp": 110.0, "color": Color("f4a3c8"), "family": "medbay", "size": Vector3i(1, 1, 2), "heal": 8.0},
	"pod":     {"hp": 120.0,  "color": Color("4db6ac"), "cp": 2, "size": Vector3i(1, 1, 2)},
	# Boarding (G Q27, scripts/combat/boarding.gd). Teleporter: beams one
	# player into the targeted room when no shield covers the line of sight;
	# the big one gets through one small shield. One battery segment per beam.
	"teleporter":   {"hp": 120.0, "color": Color("80deea"), "cp": 3, "battery": 2,
		"teleport": {"range": 350.0, "shield_pass": 0}},
	"teleporter_l": {"hp": 220.0, "color": Color("4dd0e1"), "cp": 5, "battery": 3, "family": "teleporter",
		"teleport": {"range": 500.0, "shield_pass": 1}},
	# Docking spike: cheap forced docking, faces forward like a gun; pierces
	# the struck part and opens a passage both ways for Boarding.SPIKE_OPEN s.
	"dock_spike":   {"hp": 300.0, "color": Color("90a4ae"), "cp": 2,
		"spike": {"range": 45.0, "damage": 150.0, "cooldown": 25.0}},
	# Strange matter (galaxy-variety, G "overload with options"). Seeder: stand
	# on it in a system and use: after "arm" seconds it converts the whole
	# system to strange matter (Phenomena.seed_system, ~7 min) and is used up.
	"strange_seeder": {"hp": 160.0, "color": Color("d8dce4"), "cp": 6, "size": Vector3i(2, 1, 2),
		"seeder": {"arm": 20.0}},
	# Strange warhead launcher: one slow, homing missile that ERASES the ship
	# it reaches (no wreck) and leaves a strangelet cloud. Shields and point
	# defence stop it; it is very expensive to load.
	"strange_launcher": {"hp": 260.0, "color": Color("d8dce4"), "weapon": "strange_warhead", "family": "rocket",
		"cp": 12, "size": Vector3i(2, 1, 3)},
	# Galaxy matches: holds the team's Core (bases). Tough, deep inside.
	"vault":   {"hp": 450.0, "color": Color("e8e0ff")},
	# Scanners look inside the locked target (G: "possible to look inside other
	# ships with some upgrades or modules"). Tier 1: rooms and systems, so you
	# find the reactor and helm. Tier 2 adds crew, fires, breaches, boarders.
	"scanner": {"hp": 50.0,  "color": Color("009e73"), "cp": 2, "scan_tier": 1},
	"deep_scanner": {"hp": 100.0, "color": Color("00c08b"), "cp": 4, "scan_tier": 2, "size": Vector3i(3, 1, 3)},
	# Industry (design bible). No function in combat yet: the economy work
	# gives them one. They are here so farming designs can be built now.
	"mining":  {"hp": 50.0,  "color": Color("9aa0a6"), "cp": 1, "size": Vector3i(2, 1, 3)},
	# Collector (Cosmoteer): tractor beams pull drifting ore and salvage into
	# storage. EconDefs.COLLECT_BEAMS beams per part, range COLLECT_RANGE.
	"collector": {"hp": 45.0, "color": Color("7fb3a6"), "cp": 1},
	# Storage (Cosmoteer): a cell is SQUARES_PER_CELL squares, each square
	# holds one kind of thing. 1-cell storage = 4 squares, 2x2 block = 16.
	"cargo":   {"hp": 60.0,  "color": Color("8d6e63"), "squares": 4},
	"storage_l": {"hp": 200.0, "color": Color("8d6e63"), "family": "cargo", "squares": 16, "size": Vector3i(2, 1, 2)},
	# --- Workstream D: weapons and ship systems (see scripts/combat/systems.gd).
	# "size" is the bible footprint in cells (x, y up, z), as for the bridge.
	"ion":     {"hp": 50.0,  "color": Color("64b5f6"), "weapon": "ion", "cp": 4},
	"emp":     {"hp": 50.0,  "color": Color("90caf9"), "weapon": "emp", "cp": 4},
	"stunner": {"hp": 50.0,  "color": Color("bbdefb"), "weapon": "stunner", "cp": 4},
	"halberd": {"hp": 200.0, "color": Color("fff176"), "weapon": "halberd", "cp": 10, "size": Vector3i(1, 1, 3)},
	"emitter": {"hp": 50.0,  "color": Color("ffe082"), "cp": 2, "array": true},
	"prism":   {"hp": 40.0,  "color": Color("e1f5fe"), "array": true, "cp": 0},
	"aperture":{"hp": 80.0,  "color": Color("ffecb3"), "weapon": "array", "array": true, "cp": 0},
	"tractor": {"hp": 250.0, "color": Color("80deea"), "weapon": "tractor", "cp": 6, "size": Vector3i(3, 1, 3)},
	# Grapple hook (G 2026-12-10: hooks and tractors stop a fleeing ship):
	# fires a harpoon on a line; it bites the tile it hits and holds.
	"hook":    {"hp": 90.0, "color": Color("d7a86e"), "weapon": "hook", "cp": 2, "size": Vector3i(1, 1, 2)},
	"firebomb":{"hp": 50.0,  "color": Color("ffb74d"), "weapon": "firebomb", "cp": 3},
	"breachbomb":{"hp": 50.0, "color": Color("a1887f"), "weapon": "breachbomb", "cp": 3},
	"probe":   {"hp": 50.0,  "color": Color("ce93d8"), "weapon": "probe", "cp": 3},
	"probe2":  {"hp": 60.0,  "color": Color("ba68c8"), "weapon": "probe2", "cp": 4, "hidden": true},
	"ward":    {"hp": 60.0,  "color": Color("9fa8da"), "ward": true, "cp": 2},
	"drones":  {"hp": 60.0,  "color": Color("a5d6a7"), "bay": "mend", "cp": 2, "size": Vector3i(2, 1, 2), "hidden": true},
	"drones_guard": {"hp": 60.0, "color": Color("80cbc4"), "bay": "guard", "cp": 2, "size": Vector3i(2, 1, 2),
		"pd_range": 110.0, "pd_damage": 6.0, "pd_cooldown": 0.25},
	"drones_fight": {"hp": 60.0, "color": Color("a1887f"), "bay": "fight", "cp": 4, "size": Vector3i(2, 1, 2)},
	"drones_watch": {"hp": 60.0, "color": Color("90a4ae"), "bay": "watch", "cp": 2, "size": Vector3i(2, 1, 2)},
	# Mine rack (Mines): the pilot presses C, a mine stays behind the ship.
	# Saw arm (Saws): the pilot holds G, a disc on a 6 m arm eats what it touches.
	"saw":     {"hp": 370.0, "color": Color("cfd8dc"), "saw": true, "cp": 3, "size": Vector3i(1, 1, 2), "hidden": true},
	# Grinder (Grinder): an open mouth at the front; who touches it in a suit is dead.
	"grinder": {"hp": 200.0, "color": Color("d84a3c"), "grinder": true, "cp": 2, "size": Vector3i(1, 1, 2)},
	# Cloak generator (Cloak): the pilot taps I, the ship is gone for 20 s.
	"cloak":   {"hp": 80.0,  "color": Color("7e8aa2"), "cloak": true, "cp": 4, "size": Vector3i(2, 1, 2)},
	"mines":   {"hp": 60.0,  "color": Color("ffa000"), "mine_rack": true, "cp": 2, "size": Vector3i(1, 1, 2)},
	"charge":  {"hp": 30.0,  "color": Color("ff7043"), "explosive": true, "cp": 0},
	"ram":     {"hp": 300.0, "color": Color("78909c"), "ram": true, "cp": 0},
	"jump":    {"hp": 80.0,  "color": Color("b39ddb"), "jump": 64, "cp": 0},   # parts it moves: every corvette of ours (the biggest has 61), no frigate but the Redoubt
	"jump_l":  {"hp": 200.0, "color": Color("9575cd"), "jump": 100000, "cp": 0, "size": Vector3i(2, 2, 2)},
	# Base parts (scripts/economy/). A ship with a dock and no thrusters is a
	# base: ships nearby unload, refine, rearm and repair; a yard prints ships.
	"refinery":{"hp": 150.0, "color": Color("8d8371")},
	"dock":    {"hp": 120.0, "color": Color("5e7b8c")},
	# Rare matter in, plates and loads out (scripts/economy/fabricator.gd).
	"fabricator": {"hp": 300.0, "color": Color("a7a08c"), "cp": 0, "size": Vector3i(2, 1, 2)},
	"yard":    {"hp": 300.0, "color": Color("7d8a96")},
	# The Outpost's Repair dock (Roof): bought at the base, not in the builder.
	# A base's second control place (vision, 29 Dec): its points come on top of the
	# command deck's and need nobody at the helm. No brain: it flies nothing.
	"gun_desk": {"hp": 60.0, "color": Color("9fc4d6"), "house_cp": 10, "hidden": true, "base_only": true},
	"lookout": {"hp": 100.0, "color": Color("8fa3b0"), "cp": 0, "size": Vector3i(2, 1, 2), "hidden": true, "base_only": true},
}

## Weapons charge up, then fire a whole VOLLEY with one click (FTL and
## Cosmoteer pacing: few shots, each one matters). charge = seconds to
## recharge; burst = shots per volley; damage is per shot.
## Prototype families (Cosmoteer translated, G 2026-12-08). Extra keys:
##   arc     half-angle of the firing cone in degrees around the gun's facing
##           (Cosmoteer: blasters 190-200 deg, cannons 115, deck cannon 270);
##           out of arc or blocked by your own parts = the gun holds its fire.
##   pierce  parts a shot goes on through after the first (armour costs
##           ARMOR_PIERCE_COST); every part crossed takes damage minus its soak.
##   barrels synced shots side by side per burst shot (heavy laser).
##   spread  radians of random error (cheap parts).
##   look    projectile shape for the visuals: bolt, shell, missile, flak.
##   battery energy weapons: volleys per full battery (scripts/combat/supply.gd)
##   mag     cannons/missiles: rounds in the built-in magazine, 1 per volley
## Lasers run on power (gun bank "fuel"); cannons and missiles also need ammo.
## PACE KNOB (provisional: fight length is not G's call yet, question is with
## the vision thread). Every part's hit points are multiplied by this, except
## "fragile" shuttle parts that G wants to pop on nearly any hit.
const HULL_HP_SCALE := 2.0


static func part_hp(t: String) -> float:
	var m: Dictionary = MODULES[t]
	return float(m.hp) * (1.0 if m.get("fragile", false) else HULL_HP_SCALE)


## Fire and breach bomb turn this much (radians per second) toward where the
## part they were thrown at will be, on one pass only. Vision 24 Dec: a bomb
## never out-turns the smallest corvette, so speed x this stays under the
## 2.7 m/s2 a Ranger pulls sideways. At 0.1 (6 m/s2) 67 of 72 hit a Ranger that
## dodged (QA round 33); at 0.02 12 of 18 missed, and one that sits still is hit.
const BOMB_TURNS := 0.02
const PROBE_SPEED := 46.0  # m/s; at 70 only 8 of 42 got away from QA's pilot, at 46 about half (--probe-bench)
const PROBE_TURNS := 0.016   # rad/s; a pilot who breaks away within a second escapes about half of them (vision 24 Dec)
const BOMB_KEEP := 200.0   # m a bot keeps from its target while it carries bombs: thrown from nearer, nobody can dodge
const BOMB_NEAR := 130.0   # m under which it holds the bombs back
const WEAPONS := {
	# LASERS: fast, accurate, wide arcs, no pierce; armour shrugs them off.
	"laser_lite": {"type": Dmg.LASER, "damage": 45.0, "burst": 2, "burst_gap": 0.14, "speed": 420.0,
		"charge": 7.0, "range": 480.0, "fuel": 0.5, "dmg_vs_shield": 0.5, "splash": 0.0,
		"battery": 2, "arc": 95.0, "pierce": 0, "spread": 0.008, "look": "bolt", "color": Color("ff5252")},
	"laser_rapid": {"type": Dmg.LASER, "damage": 10.0, "burst": 10, "burst_gap": 0.05, "speed": 480.0,
		"charge": 4.0, "range": 480.0, "fuel": 0.8, "dmg_vs_shield": 0.5, "splash": 0.0,
		"battery": 3, "arc": 95.0, "pierce": 0, "spread": 0.04, "look": "bolt", "size": [0.12, 3.0], "color": Color("ff5252")},
	"laser":  {"type": Dmg.LASER, "damage": 30.0, "burst": 3, "burst_gap": 0.12, "speed": 450.0,
		"charge": 5.0, "range": 560.0, "fuel": 0.8, "dmg_vs_shield": 0.5, "splash": 0.0,
		"battery": 3, "arc": 95.0, "pierce": 0, "look": "bolt", "color": Color("ff5252")},
	# Heavy laser blaster: two synced barrels (Cosmoteer).
	"laser_m": {"type": Dmg.LASER, "damage": 38.0, "burst": 3, "burst_gap": 0.14, "speed": 480.0,
		"charge": 5.0, "range": 640.0, "fuel": 1.6, "dmg_vs_shield": 0.5, "splash": 0.0,
		"battery": 4, "arc": 95.0, "pierce": 0, "barrels": 2, "look": "bolt", "size": [0.22, 7.0], "color": Color("ff5252")},
	# Gun of an Outpost: with a ship's Laser M in its place no vault was ever
	# opened. At 5 a bolt nobody left hurt, at 16 three corvettes lost two.
	"laser_base": {"type": Dmg.LASER, "damage": 12.0, "burst": 3, "burst_gap": 0.14, "speed": 480.0,
		"charge": 5.0, "range": 640.0, "fuel": 1.6, "dmg_vs_shield": 1.0, "splash": 0.0,
		"battery": 4, "arc": 105.0, "arc_down": 60.0, "pierce": 0, "barrels": 2, "look": "bolt", "size": [0.22, 7.0], "color": Color("ff5252")},
	# Roof gun of a base: "tracks" = the only ship classes it can follow. Two of
	# them together get through a frigate's shield; at 27 a bolt they killed
	# every lone frigate, at 20 they broke its guns before the vault opened.
	# Further than a frigate's missiles (900 m): at 640 m it stood at 690 m and
	# opened the vault without a scratch (specs/base-outreached-plan.md).
	"laser_heavy": {"type": Dmg.LASER, "damage": 9.0, "burst": 3, "burst_gap": 0.14, "speed": 480.0,
		"charge": 5.0, "range": 960.0, "fuel": 1.6, "dmg_vs_shield": 0.5, "splash": 0.0,
		"battery": 4, "arc": 180.0, "pierce": 0, "barrels": 2, "look": "bolt", "size": [0.4, 9.0], "color": Color("ff5252"),
		"tracks": ["Frigate", "Juggernaut", "Behemoth"]},
	# What a person's roof gun goes on with once its hard shells are gone (BattleStations.PLAIN).
	# With 9 a bolt three Rangers by hand opened 0 of 3 vaults, with nothing 5 of 8 (controls, 29 Dec).
	"laser_plain": {"type": Dmg.LASER, "damage": 3.0, "burst": 3, "burst_gap": 0.14, "speed": 480.0,
		"charge": 5.0, "range": 960.0, "fuel": 1.6, "dmg_vs_shield": 0.5, "splash": 0.0,
		"battery": 4, "arc": 180.0, "pierce": 0, "barrels": 2, "look": "bolt", "size": [0.3, 7.0], "color": Color("ff5252"),
		"tracks": ["Frigate", "Juggernaut", "Behemoth"]},
	# What it fires at battle stations (BattleStations), while its shells last.
	"laser_shell": {"type": Dmg.LASER, "damage": 36.0, "burst": 3, "burst_gap": 0.14, "speed": 480.0,
		"charge": 5.0, "range": 960.0, "fuel": 1.6, "dmg_vs_shield": 0.5, "splash": 0.0,
		"battery": 4, "arc": 180.0, "pierce": 0, "barrels": 2, "look": "bolt", "size": [0.5, 10.0], "color": Color("ffb74d"),
		"tracks": ["Frigate", "Juggernaut", "Behemoth"]},
	# Lance: three heavy bolts that burn through a part each.
	"laser_l": {"type": Dmg.LASER, "damage": 180.0, "burst": 3, "burst_gap": 0.25, "speed": 560.0,
		"charge": 5.0, "range": 760.0, "fuel": 3.0, "dmg_vs_shield": 0.5, "splash": 0.0,
		"battery": 3, "arc": 60.0, "pierce": 1, "look": "bolt", "size": [0.5, 10.0], "color": Color("ff5252")},
	# Meteor-field rocks (galaxy hazard, not a gun): they come at every ship
	# inside a field, shields take them, point defence can pop them.
	"meteor": {"type": Dmg.BALLISTIC, "damage": 40.0, "burst": 1, "burst_gap": 0.0, "speed": 130.0,
		"charge": 0.0, "range": 900.0, "fuel": 0.0, "dmg_vs_shield": 1.0, "splash": 0.6,
		"arc": 360.0, "pierce": 0, "hp": 20.0, "look": "meteor", "color": Color("8a7d70")},
	# CANNONS: slower shells that punch through parts, cost shells.
	"cannon_lite": {"type": Dmg.BALLISTIC, "damage": 80.0, "burst": 1, "burst_gap": 0.0, "speed": 165.0,
		"charge": 8.0, "range": 560.0, "fuel": 1.0, "dmg_vs_shield": 1.4, "splash": 1.0,
		"mag": 6, "arc": 57.0, "pierce": 0, "spread": 0.03, "look": "shell", "color": Color("fff3e0")},
	"cannon": {"type": Dmg.BALLISTIC, "damage": 120.0, "burst": 1, "burst_gap": 0.0, "speed": 175.0,
		"charge": 8.0, "range": 640.0, "fuel": 2.0, "dmg_vs_shield": 1.4, "splash": 1.5,
		"mag": 6, "arc": 57.0, "pierce": 1, "look": "shell", "color": Color("fff3e0")},
	# Large cannon (Cosmoteer 2400 dmg, 7 m penetration).
	"cannon_m": {"type": Dmg.BALLISTIC, "damage": 300.0, "burst": 1, "burst_gap": 0.0, "speed": 160.0,
		"charge": 8.0, "range": 720.0, "fuel": 2.0, "dmg_vs_shield": 1.4, "splash": 1.5,
		"mag": 4, "arc": 50.0, "pierce": 2, "look": "shell", "size": [0.45, 1.8], "color": Color("fff3e0")},
	# Deck cannon (Cosmoteer 7500 dmg, 270 deg, 10 ammo a shell): sits on top.
	"cannon_l": {"type": Dmg.BALLISTIC, "damage": 720.0, "burst": 1, "burst_gap": 0.0, "speed": 135.0,
		"charge": 8.0, "range": 820.0, "fuel": 3.5, "dmg_vs_shield": 1.4, "splash": 2.5,
		"mag": 3, "arc": 135.0, "pierce": 3, "look": "shell", "size": [0.7, 2.4], "color": Color("fff3e0")},
	# MISSILES: slow, homing, big blasts; point defence shoots them down.
	"rocket_lite": {"type": Dmg.ROCKET, "damage": 110.0, "burst": 1, "burst_gap": 0.0, "speed": 120.0,
		"charge": 11.0, "range": 700.0, "fuel": 1.5, "dmg_vs_shield": 1.0, "splash": 2.0,
		"hp": 6.0, "mag": 3, "arc": 70.0, "pierce": 0, "launch": 0.3, "ignite": 0.18, "accel": 150.0, "look": "missile", "color": Color("ffab40")},
	"rocket": {"type": Dmg.ROCKET, "damage": 180.0, "burst": 1, "burst_gap": 0.0, "speed": 110.0,
		"charge": 12.0, "range": 900.0, "fuel": 3.0, "dmg_vs_shield": 1.0, "splash": 3.0,
		"homing": 1.4, "hp": 20.0, "mag": 2, "arc": 90.0, "pierce": 0, "launch": 0.25, "ignite": 0.28, "accel": 110.0, "look": "missile", "color": Color("ffab40")},
	# Missile rack: a salvo of three that saturates point defence.
	"rocket_m": {"type": Dmg.ROCKET, "damage": 100.0, "burst": 3, "burst_gap": 0.22, "speed": 120.0,
		"charge": 8.0, "range": 900.0, "fuel": 3.0, "dmg_vs_shield": 1.0, "splash": 2.0,
		"homing": 1.8, "hp": 14.0, "mag": 2, "arc": 90.0, "pierce": 0, "launch": 0.3, "ignite": 0.22, "accel": 130.0, "look": "missile", "size": [0.2, 1.4], "color": Color("ffab40")},
	# Heavy HE missile (Cosmoteer HE: 15000 dmg, 4 m blast): slow and tough.
	"rocket_l": {"type": Dmg.ROCKET, "damage": 1000.0, "burst": 1, "burst_gap": 0.0, "speed": 80.0,
		"charge": 11.0, "range": 1000.0, "fuel": 4.0, "dmg_vs_shield": 1.0, "splash": 3.0,
		"homing": 1.0, "hp": 36.0, "mag": 1, "arc": 90.0, "pierce": 0, "launch": 0.2, "ignite": 0.4, "accel": 60.0, "look": "missile", "size": [0.5, 2.6], "color": Color("ffab40")},
	# Strange warhead: slow and fragile on purpose (PD and shields are the
	# answer); on a hull it erases the whole ship (ShipSystems.strange_erase).
	"strange_warhead": {"type": Dmg.ROCKET, "damage": 60.0, "burst": 1, "burst_gap": 0.0, "speed": 45.0,
		"charge": 30.0, "range": 900.0, "fuel": 6.0, "dmg_vs_shield": 1.0, "splash": 0.0,
		"homing": 0.8, "hp": 24.0, "mag": 1, "arc": 90.0, "pierce": 0, "launch": 0.2, "ignite": 0.6, "accel": 25.0,
		"look": "strange", "size": [0.6, 3.0], "color": Color("e6eaf2"), "effect": "strange"},
	# Antimatter warhead (warhead.gd): no damage of its own, the blast does it.
	"antimatter_warhead": {"type": Dmg.ROCKET, "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": 45.0,
		"charge": 11.0, "range": 900.0, "fuel": 6.0, "dmg_vs_shield": 0.0, "splash": 0.0,
		"homing": 0.8, "loft": 120.0, "hp": 12.0, "mag": 1, "arc": 90.0, "pierce": 0, "launch": 0.4, "ignite": 0.6, "accel": 25.0,
		"look": "warhead", "size": [0.7, 3.2], "color": Color("f4f7ff"), "effect": "antimatter"},
	# Ion pulser (FTL ion): each hit on a shield strips a layer and stalls that
	# arc's regen; a hull hit switches the part off. Stacks. Little damage.
	"ion":    {"type": Dmg.LASER, "damage": 10.0, "burst": 2, "burst_gap": 0.2, "speed": 220.0,
		"charge": 6.0, "range": 600.0, "fuel": 1.0, "dmg_vs_shield": 10.0, "splash": 0.0,
		"effect": "ion", "look": "ion", "size": [0.32, 0.9]},
	# EMP torpedo: slow, point defence can shoot it. On a shield it reaches the
	# generator and switches it off; on hull it switches off everything near.
	# No hull damage (G). The stunner variant also stuns crew at stations.
	"emp":    {"type": Dmg.ROCKET, "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": 70.0,
		"charge": 16.0, "range": 700.0, "fuel": 2.0, "dmg_vs_shield": 0.0, "splash": 0.0,
		"hp": 16.0, "effect": "emp", "look": "emp", "size": [0.5, 1.0]},
	"stunner": {"type": Dmg.ROCKET, "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": 70.0,
		"charge": 18.0, "range": 700.0, "fuel": 2.0, "dmg_vs_shield": 0.0, "splash": 0.0,
		"hp": 16.0, "effect": "emp", "stun": true, "look": "stun_emp", "size": [0.5, 1.0]},
	# Halberd beam (FTL): instant, sweeps a line of rooms. Gets through one
	# shield layer at half damage; two or more layers stop it (one is stripped).
	"halberd": {"type": Dmg.LASER, "kind": "beam", "damage": 120.0, "burst": 1, "burst_gap": 0.0, "speed": 100000.0,
		"charge": 7.0, "range": 650.0, "fuel": 1.5, "dmg_vs_shield": 1.0, "splash": 0.0},   # + HALBERD_WIND = a cut every 10 s
	# Beam array (Cosmoteer ion beam): emitters + prisms + aperture. Click to
	# switch it on; it burns as long as power and heat allow (G's exception to
	# volley pacing). Damage per s = 20 x E x (1 + 0.5 x P), P <= E.
	"array":  {"type": Dmg.LASER, "kind": "array", "damage": 20.0, "burst": 1, "burst_gap": 0.0, "speed": 100000.0,
		"charge": 1.0, "range": 600.0, "fuel": 0.0, "dmg_vs_shield": 0.6, "splash": 0.0},
	# Tractor: click grabs what you aim at (ships, small rocks); Q pushes,
	# E pulls, click again lets go.
	"hook": {"type": Dmg.BALLISTIC, "damage": 20.0, "burst": 1, "burst_gap": 0.0, "speed": 220.0,
		"charge": 6.0, "range": 260.0, "fuel": 0.5, "dmg_vs_shield": 0.2, "splash": 0.0,
		"effect": "hook", "arc": 60.0, "straight": true,   # one aimed shot: it never scatters (vision 24 Dec)
		"look": "shell", "color": Color("ffcc80")},
	"tractor": {"type": Dmg.LASER, "kind": "tractor", "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": 100000.0,
		"charge": 2.0, "range": 300.0, "fuel": 0.5, "dmg_vs_shield": 0.0, "splash": 0.0},
	# FTL bombs: slow, shootable, low damage, a sure fire / breach in the room.
	"firebomb": {"type": Dmg.ROCKET, "damage": 15.0, "burst": 1, "burst_gap": 0.0, "speed": 60.0,
		"charge": 13.0, "range": 600.0, "turns": BOMB_TURNS, "fuel": 1.0, "dmg_vs_shield": 0.3, "splash": 0.0,
		"hp": 12.0, "effect": "fire", "ammo": "charge", "look": "firebomb", "size": [0.55, 1.1]},
	"breachbomb": {"type": Dmg.ROCKET, "damage": 60.0, "burst": 1, "burst_gap": 0.0, "speed": 60.0,
		"charge": 12.0, "range": 600.0, "turns": BOMB_TURNS, "fuel": 1.0, "dmg_vs_shield": 0.3, "splash": 0.0,
		"hp": 12.0, "effect": "breach", "ammo": "charge", "look": "breachbomb", "size": [0.55, 1.1]},
	# Hacking probe: bounces off strong shields like a pod; sticks to the
	# declared tile. Later clicks pulse it: the part goes off for HACK_ON_TIME.
	"probe":  {"type": Dmg.ROCKET, "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": PROBE_SPEED,
		"charge": 20.0, "range": 500.0, "turns": PROBE_TURNS, "fuel": 1.0, "dmg_vs_shield": 0.0, "splash": 0.0,
		"hp": 12.0, "effect": "hack", "hack_parts": 1, "pod_like": true, "ammo": "probe", "look": "probe", "size": [0.22, 0.8]},
	# Hacking probe II: reaches the 3 parts nearest where it sticks, armoured (harder to shoot down).
	"probe2": {"type": Dmg.ROCKET, "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": PROBE_SPEED,
		"charge": 24.0, "range": 500.0, "turns": PROBE_TURNS, "fuel": 1.5, "dmg_vs_shield": 0.0, "splash": 0.0,
		"hp": 24.0, "effect": "hack", "hack_parts": 3, "pod_like": true, "ammo": "probe", "look": "probe2", "size": [0.3, 1.0]},
}

## --- Workstream D knobs (scripts/combat/systems.gd) ----------------------------
const ION_TIME := 5.0            # seconds a part stays off per ion hit
const ION_MAX := 15.0            # stacking cap (storms, and how long a shield stays without charge)
## s a part holds out after a pulser or an EMP switched it off: no shot does it
## again so soon. Without it one Ionizer kept a gunner idle 65 % of a fight, 26 s
## in one go (duel_sim --duel-off, 24 Dec); vision: being hit is never just waiting.
const ION_REST := 8.0
const EMP_TIME := 4.0
const EMP_RADIUS := 1.5          # CELLS: parts switched off around a hull hit
const EMP_DRAIN := 25.0          # shield and gun bank drained per hit
const STUN_TIME := 3.0           # crew at stations in the blast lose control
## Fire and breach bombs pass through shields (FTL). Knob while G decides.
const BOMBS_PIERCE_SHIELDS := true
const HALBERD_SWEEP := 12.0      # metres swept across the target (4 cells)
const HALBERD_SWEEP_TIME := 0.6
const HALBERD_WIND := 3.0         # s from the trigger to the cut: whoever is aimed at sees it and can turn a shield (vision 23 Dec)
const HALBERD_ONE_LAYER_MULT := 0.5
const HALBERD_CUT := 0.4          # one cut takes at most this share of a room's full health: small rooms need three
const ARRAY_HEAT_PER_EP := 2.5   # heat per s = this x emitters x prisms, at least one (max 100): a 2x2 array burns 10 s
const ARRAY_COOL := 8.0          # heat lost per s when not firing
const ARRAY_FUEL_PER_EMITTER := 0.4   # gun bank per s per emitter while burning
const ARRAY_VENT_RATE := 40.0    # heat per s a crew member vents (hold R at a part)
const ARRAY_BOT_VENT := 12.0     # the same on a ship without humans: its bots walk there first
const ARRAY_BLAST_DAMAGE := 90.0
const ARRAY_HOT := 60.0          # above this heat a lost piece blows the whole chain; below it the beam only weakens
const TRACTOR_ACCEL := 10.0      # m/s^2 shared between the two ends by mass
const TRACTOR_HOLD := 10.0       # seconds before it lets go by itself: rocks, friends, empty ships
## ... and an enemy with somebody aboard. A trial of 5 s changed nothing by hand: 1 of 10
## home with either (controls, 29 Dec), so it stays 10 until we know what kills them.
const TRACTOR_CATCH := 10.0
## Caught is not lost (vision 29 Dec, trial for v0.24): after a full hold no enemy
## tractor takes that ship again for this long. One emergency jump (25 s) and 5 s to
## see that you are free. Bots who back off nose on: 11 of 60 home; by hand 4 of 10 (before: held again at once).
const TRACTOR_REST := 30.0
## Grapple hook (PROVISIONAL knobs). The line is as long as the gap when the
## harpoon bit; it never stretches past HOOK_SNAP x that, then it snaps.
## The gunner reels in (E / pull) or pays out (Q / push) at HOOK_REEL m/s.
## It lets go when the bitten tile or the launcher breaks, or on a 2nd shot.
const HOOK_STIFF := 2.0
const HOOK_REEL := 8.0
const HOOK_REEL_SAW := 6.0      # m/s a pilot with a saw pulls in at while the saw key is held
const HOOK_SNAP := 1.6
const HOOK_MIN_LEN := 25.0
## Boosting against a hold (vision 2026-12-16): strain builds at
## (pull / hold - 1) x HOOK_TEAR_RATE per s; at 1 the harpoon tears out.
## hold = HOOK_HOLD_BASE + the holder's forward thrust. A booster corvette
## tears off a corvette's hook in ~2-3 s; plain thrusters mostly can't.
const HOOK_HOLD_BASE := 60.0
## Shift rule: a fight is an enemy within FIGHT_RANGE m or a hit on us / a shot of
## ours at a locked enemy in the last FIGHT_MEMORY s (then Shift boosts, else it cruises).
const FIGHT_RANGE := 480.0
const FIGHT_MEMORY := 8.0
const FIGHT_HOLD := 25.0    # ... or this long, while a foe is within FIGHT_SIGHT
const FIGHT_SIGHT := 1200.0
## Cruise can't be started inside a fight (vision 2026-12-16, provisional;
## settle with galaxy + controls). Running cruise continues while held.
const CRUISE_FIGHT_LOCK := true
## Cross-system missiles (space-local): a homing missile this close to a
## jump point goes through it; it comes out this far past the far gate.
const MISSILE_GATE_REACH := 120.0
## Aim lines sample belt boulders / bodies every this many metres along the shot.
const AIM_ROCK_STEP := 300.0
const MISSILE_GATE_OUT := 40.0
const MISSILE_GATE_COOL := 3.0   # s after a crossing before a gate can take it again
const HOOK_TEAR_RATE := 0.4
const HOOK_TEAR_DAMAGE := 60.0
const HOOK_TEAR_LAUNCHER_DAMAGE := 40.0
const TRACTOR_STRAIN := 2.0
const TRACTOR_ROCK_MAX := 12.0   # largest rock radius (m) a tractor can move
const HACK_TIME := 3.0           # seconds of R on the probe to tear it off
const HACK_BOT_CLEAR := 36.0     # ships without humans clear a hack in this long: the launcher (20 to 24 s) can switch it on once more
const HACK_ON_TIME := 10.0       # seconds a pulse keeps the hacked parts off (vision 24 Dec: 10 of every 20)
const HACK_EVERY := 20.0         # no part goes dark by a probe more often than this, however many probes and launchers
const HACK_ROUNDS := 3            # times a probe switches its parts off before it drops off by itself (vision 24 Dec)
const HACK_LIFE := 60.0         # s it holds on at most
const HACK_MAX_PARTS := 5        # G: never more than 5 parts per probe
const WARD_RECHARGE := 12.0      # bomb ward: one bomb stopped per this many seconds
const CHARGE_RADIUS := 2.0       # CELLS
const CHARGE_DAMAGE := 450.0     # enough for the armour it touches; the rooms are counted
const CHARGE_ROOMS := 3          # rooms one bang breaks at most, however many charges (vision 24 Dec: two or three)
const DEFUSE_TIME := 2.0         # a boarder holds R at a charge this long: it is dead and the blast is off
const DETONATE_HOLD := 8.0       # pilot holds K this long to detonate. Every door aboard opens with it, so a boarder reaches a charge from anywhere (vision 23 Dec)
const RAM_MIN_SPEED := 8.0       # closing speed below this only bumps (docking-speed touches do nothing, QA 2026-12-09)
const RAM_DAMAGE_PER_SPEED := 9.0
const RAM_SPIKE_DEALS := 3.0
const RAM_SPIKE_TAKES := 0.2
# Vision 24 Dec: a run-in can be dodged, and a blow wrecks a front, not a ship.
const RAM_BACK := 0.5            # share of a blow that spike plates send back into whoever flew into them
const RAM_ROOMS := 2             # a spike's blow reaches this many rooms deep, no further (the card says "two")
const RAM_AGAIN := 2.0           # s before the same two ships can take another blow from a spike
const RAM_RUN_TURN := 0.14       # share of its turning a ship with a spike keeps while it boosts
const RAM_RUN_SIDE := 0.1       # and of its sideways push
const RAM_RUN_AFTER := 1.5       # s this lasts after the boost ends (letting go at the last moment does not help)
const JUMP_CHARGE := 10.0
const JUMP_CHARGE_UNDER_FIRE := 20.0
const JUMP_CHARGE_NO_FUEL := 60.0
## Emergency jump (disengage, G 2026-12-10 "a note off FTL's book"): from
## anywhere, clearly slower and dearer than a gate jump, easily stopped.
## Provisional knobs (vision D1-D3); Net.settings "emergency_jump" turns it off.
const EMERGENCY_CHARGE := 25.0
## Cruise (v0.15, G: Space spam gave endless speed): Shift held starts it.
## CHARGE s of holding before the boost; after release the speed above the
## ship's normal top bleeds off (BLEED of the excess per second, at least
## BLEED_MIN m/s/s) and a new cruise starts from charging again.
const CRUISE_CHARGE := 0.6
const CRUISE_BLEED := 0.8
const CRUISE_BLEED_MIN := 40.0
const EMERGENCY_FUEL_MULT := 2
const JUMP_FAKE_DISTANCE := 2000.0   # stand-in hop when no galaxy is loaded

## Shields are split into layers (FTL pips). A layer refills in about 2.5 s,
## one after another, starting 1.5 s after the last hit: a volley has to land
## its shield-breaking shots together, or the layer is back.
const SHIELD_LAYER := 100.0
## Directional shields (Cosmoteer): each generator covers a cone facing out
## from the ship's centre through the generator. Half-angle in degrees.
## Shields are physical (Cosmoteer, vision 2026-12-09): each generator
## projects a curved surface "reach" cells from itself, "arc_half" degrees
## either side of its facing (small 90 deg at 6, large 160 deg at 11.5, as
## in Cosmoteer). Only shots that cross that surface are stopped.
const SHIELD_ARC_DEG := 80.0
## A collapsed shield arc stays down this long before it regrows (Cosmoteer
## collapse; knob, vision 2026-12-09).
const SHIELD_REBOOT_TIME := 8.0
## Star heat held on a shield costs this many times its HP in shield energy
## (vision 12-18, provisional): at the working distance a big shield needs a
## reactor given over to it; deep in the band, a big reactor or a battery chain.
const SUN_SHIELD_COST := 4.0
## A broken part is destroyed (flies off, leaves a hole) after taking this
## share of its max HP more while broken (G 2026-12-10: two stages).
## 0.6 let worn tiles hang on too long (G 2026-12-10: "some hit tiles should
## have broken off"); overkill also carries into it (combat_ship._hurt).
const RUIN_SHARE := 0.4
## Hits push ships (combat_ship.take_impulse): m/s per damage per cell of
## mass, spin per damage, and caps per hit.
## Boost (Shift in a fight, v0.15). Thrusters with "boost" > 0 push that
## many times harder while boosting and burn battery that much faster; boosters
## add "boost_thrust" for "burst" s, then rest "recharge" s. PROVISIONAL.
const BOOST_DRAIN_MULT := 1.6   # thrusters burn battery this much faster while boosting
const KNOCK_LINEAR := 0.13
## No spin from hits (G 2026-12-11, no shake ever: spin swung every
## ship-attached camera). Only a small straight shove remains.
const KNOCK_ANGULAR := 0.0
const KNOCK_MAX_DV := 1.5
const KNOCK_MAX_SPIN := 0.0
## Strangelet cloud a strange warhead leaves (m, s).
const STRANGE_CLOUD_RADIUS := 140.0
const STRANGE_CLOUD_TIME := 150.0
## Pods slip through an arc below this fraction of its strength.
const POD_SHIELD_PASS := 0.5

## Aim helper: a volley fired within this angle of the declared target tile
## is steered onto it (with lead). Radians.
const AIM_ASSIST := 0.22
const HELM_AIM_ASSIST := 0.14
## A person who points just past a ship: their shot goes this far (m) further in than
## its outermost part there. Bent onto that part itself, half the pilot's scatter flew
## past the ship: at 320 m 43 % of a corvette's shots landed, with 6 m 76, with 9 m 78
## (measured, 29 Dec 2026). Whoever points at a part hits that part.
const AIM_INSIDE := 6.0

## Helm-linked guns (fired by the pilot) get worse as ships grow, so big
## ships want gunners. Spread in radians, added per module in the ship.
const HELM_SPREAD_PER_MODULE := 0.0006
## Cells a pilot can aim for without scatter: a small ship's first volley at a
## still target hits (23 Dec: it missed one time in five).
const HELM_SPREAD_FREE := 15.0
## It grows no further than this (1.7 degrees, reached at 65 cells; a Vanguard
## had 3.4): a frigate's pilot hits a still ship at 75 m 8 times in 10 and at
## 150 m 4 in 10. At 0.02 it aimed as well as a corvette's, and big ships no
## longer wanted gunners.
const HELM_SPREAD_MAX := 0.03
## What a ship of this many cells adds to its pilot's scatter, in radians: the
## one value for the shots, the pilot's ring and the builder's words.
static func helm_scatter(n_cells: int) -> float:
	return minf(HELM_SPREAD_PER_MODULE * maxf(0.0, float(n_cells) - HELM_SPREAD_FREE), HELM_SPREAD_MAX)


## Base scatter of every gun (radians, on top of the weapon's own "spread"):
## ~1 m at a 170 m fight, ~2.5 m at 430 m, so close fights hit more
## (vision 2026-12-10: fights belong at 150-200 m; closing is rewarded).
## OFF (0.0) since 2026-12-10 22:30: 0.006 made the Flight School buoy
## kill fail every autoplay run (shots missed a nearly still target).
## Re-enable only with the tutorial act 4 autoplay passing.
const GUN_SPREAD := 0.0
## Each gun fired takes this share off the ship's speed (G 2026-12-10 21:37:
## "as shooting slows you slightly fleeing is favored", only very slightly).
## PROVISIONAL: a 6-gun broadside costs ~2.4 % speed.
const FIRE_SLOW := 0.004
const HELM_COOLDOWN_MULT := 1.0   # no seat penalty: control points decide what runs

const FUEL_PER_SHIELD_HP := 0.02
const CELL_PICKUP_TIME := 1.0    # seconds of USE at the reactor to take a power cell
const CELL_PLUG_TIME := 1.0      # seconds of USE to push a battery into a system (G answer 23: "maybe 1 s and 1 s")
const ITEM_TAKE_TIME := 0.35     # seconds of USE to take goods or rounds from storage
## Carrying lots at once (G answer 9: "way more than one person in
## Cosmoteer"). PROVISIONAL knob, no number from G: batteries in arms, and
## hand loads of goods/rounds (Items.per_hand each) of ONE kind.
const CARRY_LOADS := 4
const ITEM_LOAD_TIME := 0.5      # seconds of USE to load carried goods/rounds into a gun or storage
## Crew keys live in Keybinds (rebindable, G answer 25: E use, R repair,
## F/C ladders, left click combat; the man-station key is still open).
const EXTINGUISHER_MULT := 3.0   # fire fought this much faster with an extinguisher in hand
const HELM_O2_REFILL := 0.6      # % per second: sealed-cockpit life support without an O2 generator
const CELL_POWER := 30.0         # one cell adds this to the gun or shield bank
const BOT_REFUEL_RATE := 1.5     # ships with no human crew refuel on their own

# Crew on foot.
const CREW_HP := 100.0
## Damage to each crew member standing in a part that is hit (G 2026-12-10, FTL). PROVISIONAL.
const CREW_IMPACT_DAMAGE := 15.0
## G 2026-12-10: lost parts cannot be repaired mid battle. "Mid battle" =
## hit or fired within this many seconds. PROVISIONAL number.
const REBUILD_CALM_SECS := 20.0


## Game time in seconds (vision 18 Dec: no game rule runs on the wall clock;
## a slow frame or a recording must not shorten a fight's calm). Counts
## physics steps, so it follows Engine.time_scale and --fixed-fps.
## Fair starts (vision 2026-12-19, QA r13: an idle Ranger was tractored
## 0.18 s after the cover lifted). Duels and test fights open with the fleets
## the longest weapon/tractor/boarding reach aboard + DUEL_GAP_EXTRA apart,
## never under DUEL_MIN_GAP. In matches nothing spawns within an enemy's
## reach (or with an enemy in its own) plus SPAWN_CLEAR_MARGIN.
const DUEL_GAP_EXTRA := 60.0    # longest reach + this (vision 19 Dec: 100). At 100 a slow frigate whose first rockets point defence stopped landed its second volley only after 32 s
const DUEL_MIN_GAP := 400.0
## Builder test flight against a target that holds still (vision 2026-12-19,
## cold run 1): it starts inside your own guns, at this share of your
## shortest gun's reach. Real fights keep the fair start above.
const TEST_FLIGHT_REACH_FRAC := 0.8
## Builder SLOW tip: a ship slower than this (m/s top speed) is told so,
## with its number (vision cold run 3, 2026-12-19). Forward top speed; set so
## the slowest third of our own ships hears it (vision 24 Dec). Knob.
const SLOW_TIP_SPEED := 6.75
const SPAWN_CLEAR_MARGIN := 60.0
## ...but the enemy stays in sight at the start: never past
## Clarity.SIGHT_RADIUS minus this (ships beyond it are hidden, G 12-08),
## as long as that is still beyond every reach + SPAWN_CLEAR_MARGIN.
const DUEL_SIGHT_MARGIN := 100.0


## How far one part reaches another ship (m): gun range, tractor, hook,
## teleporter, dock spike. 0 = it does not.
static func part_reach(t: String) -> float:
	if not MODULES.has(t):
		return 0.0
	var m: Dictionary = MODULES[t]
	var r := 0.0
	if m.has("weapon") and WEAPONS.has(m.weapon):
		r = float(WEAPONS[m.weapon].get("range", 0.0))
	for k in ["teleport", "spike"]:
		if m.has(k):
			r = maxf(r, float(m[k].get("range", 0.0)))
	if family(t) == "hook":
		r = maxf(r, HOOK_RANGE)
	return r


## The longest reach of a design (cells as DesignLib.normalize gives them).
static func design_reach(d: Dictionary) -> float:
	var r := 0.0
	for c in d.get("cells", []):
		r = maxf(r, part_reach(str(c[0])))
	return r


static func game_time() -> float:
	return Engine.get_physics_frames() / float(Engine.physics_ticks_per_second)

const WALK_SPEED := 5.0
const REPAIR_RATE := 25.0        # module HP per second
const OUTSIDE_MEND := 3.0        # times that for plating worked on from outside (EvaMend)
const SABOTAGE_RATE := 18.0      # module HP per second on enemy ships
const PISTOL_DAMAGE := 20.0
const PISTOL_COOLDOWN := 0.35
const PISTOL_RANGE := 20.0
const HOOK_RANGE := 90.0
const REACH := 2.6

const ROCK_DAMAGE_SPEED := 6.0   # impacts slower than this only bounce
const ROCK_DAMAGE_PER_SPEED := 9.0
const PING_TIME := 8.0

## Respawn (scripts/combat/respawn.gd). Out of a fight: your own cooldown.
const RESPAWN_TIME := 10.0         # onto a medbay ship or the base (G)
const RESPAWN_TIME_CLONE := 30.0   # onto a clone-cockpit ship (vision's reading of G)
## In a fight: per person, one at a time.
const RESPAWN_QUEUE := 30.0        # at a medbay (G)
const RESPAWN_QUEUE_CLONE := 60.0  # at a clone cockpit (G: 1 min)
## What a clone cockpit costs all the time (G: "large constant energy drain
## even idle", "cockpit slightly worse"): battery segments per second, more on
## a bigger ship, and a smaller share of the cockpit's Command Points.
const CLONE_DRAIN := 0.01
const CLONE_DRAIN_PER_CELL := 0.0004
const CLONE_CP := 0.85
const SHIP_REBUILD_TIME := 20.0
## Interior defence (FTL): doors, medbay.
const DOOR_HP := 60.0            # boarders break a closed door in about 3 s
const LOCK_BREAK := 10.0         # seconds a boarder needs for a LOCKED door (as for an outer hatch)
const LOCK_PASS := 1.0           # seconds its own crew wait while a LOCKED door lets them through
const LOCK_HOLD := 1.8           # hold the door key this long to lock (longer than any pick-up: vision, 24 Dec)
const UNLOCK_HOLD := 1.0         # ... and to unlock
const DOOR_FIX_TIME := 2.0       # crew mend a broken door
## Boarding pods: the only way aboard an enemy ship.
const POD_RANGE := 260.0
const POD_SPEED := 60.0
const POD_COOLDOWN := 25.0
const POD_HP := 12.0             # point defence can shoot pods down
## Steerable pods (G 2026-12-09): aimed and fired, steered a little in flight.
const POD_FUEL_TIME := 8.0       # seconds of flight; then the boarder dies
const POD_TURN := 25.0           # degrees per second the boarder can turn it
const POD_HOMING_RANGE := 120.0  # an enemy hull this close ahead pulls the pod in
const POD_HOMING_CONE := 30.0    # degrees either side of the nose
const POD_HOMING := 0.5          # how strongly (0..1) the hull pulls the aim
const PD_RANGE := 90.0
## Sensor range multiplier by best working scanner (none / scanner / deep).
const SCAN_SENSOR_MULT := [1.0, 1.3, 1.8]
const SCAN_RANGE := 700.0      # metres: scanners see inside targets this close
## Losing the reactor kills the ship and blows up its surroundings.
const REACTOR_BLAST_RADIUS := 2.5
const REACTOR_BLAST_DAMAGE := 150.0
## A dying reactor's blast outside the hull (PROVISIONAL): metres of reach
## and damage at the centre, both scaled by the reactor's blast_damage.
const DEATH_BLAST_REACH := 22.0
const DEATH_BLAST_DAMAGE := 120.0
const PD_COOLDOWN := 0.35
const PD_DAMAGE := 4.0
## Piercing: armour uses up this many of a shot's pierce; a shot never deals
## less than this share of its damage to a part, however thick the armour.
const ARMOR_PIERCE_COST := 2
const MIN_DAMAGE_SHARE := 0.35
## Each further part a piercing shot crosses takes this share of the last.
const PIERCE_FALLOFF := 0.7
## Gun arcs are generous up and down (ships fight roughly level): the vertical
## offset counts this much when checking the cone.
const ARC_VERTICAL := 0.5

## Ship flight. Mass comes from module count.
const BASE_TURN := 1.6
const DAMPING := 0.35
const ANGULAR_DAMPING := 3.0
## Pilot assists: orbit and approach speed as a share of the ship's top speed,
## and the farthest range a lock holds.
const PILOT_SPEED_FRAC := 1.0
const LOCK_MAX_RANGE := 900.0
## Without a lock no key held sideways, up, down or back is slower than this, m/s, however
## weak that side's thrusters are (as long as the ship itself can fly that fast).
static var FREE_SIDE_SPEED := 4.0   # var: the systems test sets 0, which is how ships flew before
## A locked ship holding its range lets a closing enemy come in (it matches
## the enemy's sideways and retreating motion, never its approach) beyond its
## own reach or when the pilot set no distance (CombatShip.hold_yields).
## Vision 19 Dec (QA r14): a bot that chose the fight reaches a holding player.
const LOCK_HOLD_YIELDS := true
## A bot that chose a fight makes first contact (harm or effect) within this
## many seconds of the duel start, even on a passive or holding player
## (vision 19 Dec knob, the Ranger vs Vanguard guard; the passive preset
## audit runs with --fsm-secs=30: the bot crosses the whole gap alone).
const FIRST_CONTACT_SECS := 25.0
