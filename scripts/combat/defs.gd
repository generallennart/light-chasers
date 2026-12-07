class_name Defs
## All tunable combat numbers live here, so balancing never means hunting
## through code. Units: metres, seconds, hit points.

enum Dmg { LASER, BALLISTIC, ROCKET }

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

const MODULES := {
	"hull":    {"hp": 85.0,  "color": Color("5a6273")},
	"armor":   {"hp": 120.0, "color": Color("3b4250")},
	"helm":    {"hp": 220.0,  "color": Color("4fc3f7"), "cp_supply": 10},
	# Bigger command parts (bible: bridge, command deck). One tile for now;
	# sturdier and they give a full crew enough control for big ships.
	"bridge":  {"hp": 300.0,  "color": Color("81d4fa"), "cp_supply": 24, "size": Vector3i(2, 1, 2)},
	"command": {"hp": 600.0,  "color": Color("b3e5fc"), "cp_supply": 50, "size": Vector3i(3, 1, 3)},
	"reactor": {"hp": 240.0,  "color": Color("ffd54f")},
	"thruster":{"hp": 50.0,  "color": Color("ff8a65"), "thrust": 9.0},
	"shield":  {"hp": 60.0,  "color": Color("7e57c2"), "shield_hp": 200.0, "regen": 40.0, "regen_delay": 1.5, "cp": 2},
	"laser":   {"hp": 45.0,  "color": Color("ef5350"), "weapon": "laser", "cp": 3},
	"cannon":  {"hp": 70.0,  "color": Color("bdbdbd"), "weapon": "cannon", "cp": 4},
	"rocket":  {"hp": 50.0,  "color": Color("ffa726"), "weapon": "rocket", "cp": 5},
	"pd":      {"hp": 40.0,  "color": Color("80cbc4"), "point_defense": true, "cp": 1},
	"clone":   {"hp": 60.0,  "color": Color("cc79a7")},
	"medbay":  {"hp": 60.0,  "color": Color("f48fb1")},
	"pod":     {"hp": 70.0,  "color": Color("4db6ac"), "cp": 2},
	# Scanners look inside the locked target (G: "possible to look inside other
	# ships with some upgrades or modules"). Tier 1: rooms and systems, so you
	# find the reactor and helm. Tier 2 adds crew, fires, breaches, boarders.
	"scanner": {"hp": 50.0,  "color": Color("009e73"), "cp": 2, "scan_tier": 1},
	"deep_scanner": {"hp": 60.0, "color": Color("00c08b"), "cp": 4, "scan_tier": 2},
	# Industry (design bible). No function in combat yet: the economy work
	# gives them one. They are here so farming designs can be built now.
	"mining":  {"hp": 50.0,  "color": Color("9aa0a6"), "cp": 1, "size": Vector3i(1, 1, 2)},
	"cargo":   {"hp": 60.0,  "color": Color("8d6e63")},
	# Base parts (scripts/economy/). A ship with a dock and no thrusters is a
	# base: ships nearby unload, refine, rearm and repair; a yard prints ships.
	"refinery":{"hp": 150.0, "color": Color("8d8371")},
	"dock":    {"hp": 120.0, "color": Color("5e7b8c")},
	"yard":    {"hp": 300.0, "color": Color("7d8a96")},
}

## Weapons charge up, then fire a whole VOLLEY with one click (FTL and
## Cosmoteer pacing: few shots, each one matters). charge = seconds to
## recharge; burst = shots per volley; damage is per shot.
const WEAPONS := {
	"laser":  {"type": Dmg.LASER, "damage": 30.0, "burst": 3, "burst_gap": 0.12, "speed": 300.0,
		"charge": 5.0, "range": 560.0, "fuel": 0.8, "dmg_vs_shield": 0.5, "splash": 0.0,
		"color": Color("ff5252")},
	"cannon": {"type": Dmg.BALLISTIC, "damage": 120.0, "burst": 1, "burst_gap": 0.0, "speed": 175.0,
		"charge": 8.0, "range": 640.0, "fuel": 2.0, "dmg_vs_shield": 1.4, "splash": 1.5,
		"color": Color("fff3e0")},
	"rocket": {"type": Dmg.ROCKET, "damage": 180.0, "burst": 1, "burst_gap": 0.0, "speed": 75.0,
		"charge": 12.0, "range": 900.0, "fuel": 3.0, "dmg_vs_shield": 1.0, "splash": 3.0,
		"homing": 1.4, "hp": 10.0, "color": Color("ffab40")},
}

## Shields are split into layers (FTL pips). A layer refills in about 2.5 s,
## one after another, starting 1.5 s after the last hit: a volley has to land
## its shield-breaking shots together, or the layer is back.
const SHIELD_LAYER := 100.0
## Directional shields (Cosmoteer): each generator covers a cone facing out
## from the ship's centre through the generator. Half-angle in degrees.
const SHIELD_ARC_DEG := 80.0
## Pods slip through an arc below this fraction of its strength.
const POD_SHIELD_PASS := 0.5

## Aim helper: a volley fired within this angle of the declared target tile
## is steered onto it (with lead). Radians.
const AIM_ASSIST := 0.22
const HELM_AIM_ASSIST := 0.14

## Helm-linked guns (fired by the pilot) get worse as ships grow, so big
## ships want gunners. Spread in radians, added per module in the ship.
const HELM_SPREAD_PER_MODULE := 0.0006
const HELM_COOLDOWN_MULT := 1.0   # no seat penalty: control points decide what runs

const FUEL_PER_SHIELD_HP := 0.02
const CELL_PICKUP_TIME := 1.0    # seconds of R at the reactor to take a power cell
const CELL_POWER := 30.0         # one cell adds this to the gun or shield bank
const BOT_REFUEL_RATE := 1.5     # ships with no human crew refuel on their own

# Crew on foot.
const CREW_HP := 100.0
const WALK_SPEED := 5.0
const REPAIR_RATE := 25.0        # module HP per second
const SABOTAGE_RATE := 18.0      # module HP per second on enemy ships
const PISTOL_DAMAGE := 20.0
const PISTOL_COOLDOWN := 0.35
const PISTOL_RANGE := 20.0
const HOOK_RANGE := 90.0
const REACH := 2.6

const ROCK_DAMAGE_SPEED := 6.0   # impacts slower than this only bounce
const ROCK_DAMAGE_PER_SPEED := 9.0
const PING_TIME := 8.0

const RESPAWN_TIME := 10.0
const SHIP_REBUILD_TIME := 20.0
## Interior defence (FTL): doors, medbay.
const DOOR_HP := 60.0            # boarders break a closed door in about 3 s
const DOOR_FIX_TIME := 2.0       # crew mend a broken door
const MEDBAY_HEAL := 15.0        # crew HP per second standing in a working medbay
## Boarding pods: the only way aboard an enemy ship.
const POD_RANGE := 260.0
const POD_SPEED := 60.0
const POD_COOLDOWN := 25.0
const POD_HP := 12.0             # point defence can shoot pods down
const POD_COUNTDOWN := 3.0       # warning before a pod leaves (the target is told)
const PD_RANGE := 90.0
const SCAN_RANGE := 700.0      # metres: scanners see inside targets this close
## Losing the reactor kills the ship and blows up its surroundings.
const REACTOR_BLAST_RADIUS := 2.5
const REACTOR_BLAST_DAMAGE := 150.0
const PD_COOLDOWN := 0.35

## Ship flight. Mass comes from module count.
const BASE_TURN := 1.6
const DAMPING := 0.35
const ANGULAR_DAMPING := 3.0
## Pilot assists: orbit and approach speed as a share of the ship's top speed,
## and the farthest range a lock holds.
const PILOT_SPEED_FRAC := 1.0
const LOCK_MAX_RANGE := 900.0
