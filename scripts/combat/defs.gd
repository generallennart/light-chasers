class_name Defs
## All tunable combat numbers live here, so balancing never means hunting
## through code. Units: metres, seconds, hit points.

enum Dmg { LASER, BALLISTIC, ROCKET }


## The part family a type behaves as ("reactor_l" -> "reactor").
static func family(t: String) -> String:
	return MODULES.get(t, {}).get("family", t)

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
	# Size variants ("family" = the part they behave as; bigger is better per
	# cell and per value, G's rule). Every check of a family goes through
	# Defs.family(type), so new variants need no code changes.
	"reactor_l":  {"hp": 640.0, "color": Color("ffd54f"), "family": "reactor", "size": Vector3i(2, 1, 2)},
	"thruster_l": {"hp": 170.0, "color": Color("ff8a65"), "family": "thruster", "thrust": 44.0, "size": Vector3i(2, 1, 2)},
	# Big shields must sit on the outer hull (DesignLib.check): small ones
	# work through hull, big ones project from the skin.
	"shield_l":   {"hp": 200.0, "color": Color("7e57c2"), "family": "shield", "shield_hp": 700.0, "regen": 120.0, "regen_delay": 2.0, "cp": 5, "size": Vector3i(2, 1, 2), "outside": true},
	"laser":   {"hp": 45.0,  "color": Color("ef5350"), "weapon": "laser", "cp": 3},
	"cannon":  {"hp": 70.0,  "color": Color("bdbdbd"), "weapon": "cannon", "cp": 4},
	"rocket":  {"hp": 50.0,  "color": Color("ffa726"), "weapon": "rocket", "cp": 5},
	"pd":      {"hp": 40.0,  "color": Color("80cbc4"), "point_defense": true, "cp": 1},
	"clone":   {"hp": 60.0,  "color": Color("cc79a7")},
	"medbay":  {"hp": 60.0,  "color": Color("f48fb1")},
	"pod":     {"hp": 70.0,  "color": Color("4db6ac"), "cp": 2},
	# Galaxy matches: holds the team's Core (bases). Tough, deep inside.
	"vault":   {"hp": 450.0, "color": Color("e8e0ff")},
	# Scanners look inside the locked target (G: "possible to look inside other
	# ships with some upgrades or modules"). Tier 1: rooms and systems, so you
	# find the reactor and helm. Tier 2 adds crew, fires, breaches, boarders.
	"scanner": {"hp": 50.0,  "color": Color("009e73"), "cp": 2, "scan_tier": 1},
	"deep_scanner": {"hp": 60.0, "color": Color("00c08b"), "cp": 4, "scan_tier": 2},
	# Industry (design bible). No function in combat yet: the economy work
	# gives them one. They are here so farming designs can be built now.
	"mining":  {"hp": 50.0,  "color": Color("9aa0a6"), "cp": 1, "size": Vector3i(1, 1, 2)},
	"cargo":   {"hp": 60.0,  "color": Color("8d6e63")},
	# --- Workstream D: weapons and ship systems (see scripts/combat/systems.gd).
	# "size" is the bible footprint in cells (x, y up, z), as for the bridge.
	"ion":     {"hp": 50.0,  "color": Color("64b5f6"), "weapon": "ion", "cp": 4},
	"emp":     {"hp": 50.0,  "color": Color("90caf9"), "weapon": "emp", "cp": 4},
	"stunner": {"hp": 50.0,  "color": Color("bbdefb"), "weapon": "stunner", "cp": 4},
	"halberd": {"hp": 120.0, "color": Color("fff176"), "weapon": "halberd", "cp": 6, "size": Vector3i(1, 1, 3)},
	"emitter": {"hp": 50.0,  "color": Color("ffe082"), "cp": 2, "array": true},
	"prism":   {"hp": 40.0,  "color": Color("e1f5fe"), "array": true, "cp": 0},
	"aperture":{"hp": 80.0,  "color": Color("ffecb3"), "weapon": "array", "array": true, "cp": 0},
	"tractor": {"hp": 250.0, "color": Color("80deea"), "weapon": "tractor", "cp": 6, "size": Vector3i(3, 1, 3)},
	"firebomb":{"hp": 50.0,  "color": Color("ffb74d"), "weapon": "firebomb", "cp": 3},
	"breachbomb":{"hp": 50.0, "color": Color("a1887f"), "weapon": "breachbomb", "cp": 3},
	"probe":   {"hp": 50.0,  "color": Color("ce93d8"), "weapon": "probe", "cp": 3},
	"probe2":  {"hp": 60.0,  "color": Color("ba68c8"), "weapon": "probe2", "cp": 4},
	"ward":    {"hp": 60.0,  "color": Color("9fa8da"), "ward": true, "cp": 2},
	"drones":  {"hp": 60.0,  "color": Color("a5d6a7"), "repair_drone": true, "cp": 2},
	"charge":  {"hp": 30.0,  "color": Color("ff7043"), "explosive": true, "cp": 0},
	"ram":     {"hp": 300.0, "color": Color("78909c"), "ram": true, "cp": 0},
	"jump":    {"hp": 80.0,  "color": Color("b39ddb"), "jump": 45, "cp": 0},
	"jump_l":  {"hp": 200.0, "color": Color("9575cd"), "jump": 100000, "cp": 0, "size": Vector3i(2, 2, 2)},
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
	# Ion pulser (FTL ion): each hit on a shield strips a layer and stalls that
	# arc's regen; a hull hit switches the part off. Stacks. Little damage.
	"ion":    {"type": Dmg.LASER, "damage": 10.0, "burst": 2, "burst_gap": 0.2, "speed": 220.0,
		"charge": 7.0, "range": 600.0, "fuel": 1.0, "dmg_vs_shield": 10.0, "splash": 0.0,
		"effect": "ion", "size": [0.32, 0.9]},
	# EMP torpedo: slow, point defence can shoot it. On a shield it reaches the
	# generator and switches it off; on hull it switches off everything near.
	# No hull damage (G). The stunner variant also stuns crew at stations.
	"emp":    {"type": Dmg.ROCKET, "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": 70.0,
		"charge": 16.0, "range": 700.0, "fuel": 2.0, "dmg_vs_shield": 0.0, "splash": 0.0,
		"hp": 16.0, "effect": "emp", "size": [0.5, 1.0]},
	"stunner": {"type": Dmg.ROCKET, "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": 70.0,
		"charge": 18.0, "range": 700.0, "fuel": 2.0, "dmg_vs_shield": 0.0, "splash": 0.0,
		"hp": 16.0, "effect": "emp", "stun": true, "size": [0.5, 1.0]},
	# Halberd beam (FTL): instant, sweeps a line of rooms. Gets through one
	# shield layer at half damage; two or more layers stop it (one is stripped).
	"halberd": {"type": Dmg.LASER, "kind": "beam", "damage": 60.0, "burst": 1, "burst_gap": 0.0, "speed": 100000.0,
		"charge": 10.0, "range": 650.0, "fuel": 1.5, "dmg_vs_shield": 1.0, "splash": 0.0},
	# Beam array (Cosmoteer ion beam): emitters + prisms + aperture. Click to
	# switch it on; it burns as long as power and heat allow (G's exception to
	# volley pacing). Damage per s = 25 x E x (1 + 0.5 x P), P <= E.
	"array":  {"type": Dmg.LASER, "kind": "array", "damage": 25.0, "burst": 1, "burst_gap": 0.0, "speed": 100000.0,
		"charge": 1.0, "range": 600.0, "fuel": 0.0, "dmg_vs_shield": 0.6, "splash": 0.0},
	# Tractor: click grabs what you aim at (ships, small rocks); Q pushes,
	# E pulls, click again lets go.
	"tractor": {"type": Dmg.LASER, "kind": "tractor", "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": 100000.0,
		"charge": 2.0, "range": 300.0, "fuel": 0.5, "dmg_vs_shield": 0.0, "splash": 0.0},
	# FTL bombs: slow, shootable, low damage, a sure fire / breach in the room.
	"firebomb": {"type": Dmg.ROCKET, "damage": 15.0, "burst": 1, "burst_gap": 0.0, "speed": 60.0,
		"charge": 13.0, "range": 600.0, "fuel": 1.0, "dmg_vs_shield": 0.3, "splash": 0.0,
		"hp": 12.0, "effect": "fire", "ammo": "charge", "size": [0.55, 1.1]},
	"breachbomb": {"type": Dmg.ROCKET, "damage": 40.0, "burst": 1, "burst_gap": 0.0, "speed": 60.0,
		"charge": 13.0, "range": 600.0, "fuel": 1.0, "dmg_vs_shield": 0.3, "splash": 0.0,
		"hp": 12.0, "effect": "breach", "ammo": "charge", "size": [0.55, 1.1]},
	# Hacking probe: bounces off strong shields like a pod; sticks to the
	# declared tile. Later clicks pulse it: the part goes off for HACK_ON_TIME.
	"probe":  {"type": Dmg.ROCKET, "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": 45.0,
		"charge": 20.0, "range": 500.0, "fuel": 1.0, "dmg_vs_shield": 0.0, "splash": 0.0,
		"hp": 12.0, "effect": "hack", "hack_parts": 1, "pod_like": true, "ammo": "probe", "size": [0.22, 0.8]},
	# Hacking probe II: reaches the 3 parts nearest where it sticks, armoured (harder to shoot down).
	"probe2": {"type": Dmg.ROCKET, "damage": 0.0, "burst": 1, "burst_gap": 0.0, "speed": 45.0,
		"charge": 24.0, "range": 500.0, "fuel": 1.5, "dmg_vs_shield": 0.0, "splash": 0.0,
		"hp": 24.0, "effect": "hack", "hack_parts": 3, "pod_like": true, "ammo": "probe", "size": [0.3, 1.0]},
}

## --- Workstream D knobs (scripts/combat/systems.gd) ----------------------------
const ION_TIME := 5.0            # seconds a part stays off per ion hit
const ION_MAX := 15.0            # stacking cap
const EMP_TIME := 4.0
const EMP_RADIUS := 1.5          # CELLS: parts switched off around a hull hit
const EMP_DRAIN := 25.0          # shield and gun bank drained per hit
const STUN_TIME := 3.0           # crew at stations in the blast lose control
## Fire and breach bombs pass through shields (FTL). Knob while G decides.
const BOMBS_PIERCE_SHIELDS := true
const HALBERD_SWEEP := 12.0      # metres swept across the target (4 cells)
const HALBERD_SWEEP_TIME := 0.6
const HALBERD_ONE_LAYER_MULT := 0.5
const ARRAY_HEAT_PER_EP := 2.5   # heat per s = this x emitters x prisms (max 100): a 2x2 array burns 10 s
const ARRAY_COOL := 8.0          # heat lost per s when not firing
const ARRAY_FUEL_PER_EMITTER := 0.4   # gun bank per s per emitter while burning
const ARRAY_VENT_RATE := 40.0    # heat per s a crew member vents (hold R at a part)
const ARRAY_BLAST_DAMAGE := 90.0
const TRACTOR_ACCEL := 10.0      # m/s^2 shared between the two ends by mass
const TRACTOR_HOLD := 10.0       # seconds before it lets go by itself
const TRACTOR_ROCK_MAX := 12.0   # largest rock radius (m) a tractor can move
const HACK_TIME := 3.0           # seconds of R on the probe to tear it off
const HACK_BOT_CLEAR := 15.0     # ships without humans clear a hack in this long
const HACK_ON_TIME := 6.0        # seconds a pulse keeps the hacked parts off
const HACK_MAX_PARTS := 5        # G: never more than 5 parts per probe
const WARD_RECHARGE := 12.0      # bomb ward: one bomb stopped per this many seconds
const DRONE_REPAIR := 8.0        # repair drone: part HP per second
const DRONE_WORK_MULT := 0.5     # repair drone fights fires/breaches at half a crew's speed
const CHARGE_RADIUS := 2.0       # CELLS
const CHARGE_DAMAGE := 300.0
const DETONATE_HOLD := 1.0       # pilot holds K this long to detonate
const RAM_MIN_SPEED := 4.0       # closing speed below this only bumps
const RAM_DAMAGE_PER_SPEED := 9.0
const RAM_SPIKE_DEALS := 3.0
const RAM_SPIKE_TAKES := 0.2
const JUMP_CHARGE := 10.0
const JUMP_CHARGE_UNDER_FIRE := 20.0
const JUMP_CHARGE_NO_FUEL := 60.0
const JUMP_FAKE_DISTANCE := 2000.0   # stand-in hop when no galaxy is loaded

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
