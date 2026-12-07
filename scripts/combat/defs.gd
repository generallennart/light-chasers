class_name Defs
## All tunable combat numbers live here, so balancing never means hunting
## through code. Units: metres, seconds, hit points.

enum Dmg { LASER, BALLISTIC, ROCKET }

## Module types. size = cells (1 m each). hp = hit points.
const MODULES := {
	"hull":    {"hp": 85.0,  "color": Color("5a6273")},
	"armor":   {"hp": 120.0, "color": Color("3b4250")},
	"helm":    {"hp": 50.0,  "color": Color("4fc3f7")},
	"reactor": {"hp": 70.0,  "color": Color("ffd54f")},
	"thruster":{"hp": 50.0,  "color": Color("ff8a65"), "thrust": 9.0},
	"shield":  {"hp": 60.0,  "color": Color("7e57c2"), "shield_hp": 200.0, "regen": 12.0, "regen_delay": 4.0},
	"laser":   {"hp": 45.0,  "color": Color("ef5350"), "weapon": "laser"},
	"cannon":  {"hp": 70.0,  "color": Color("bdbdbd"), "weapon": "cannon"},
	"rocket":  {"hp": 50.0,  "color": Color("ffa726"), "weapon": "rocket"},
	"pd":      {"hp": 40.0,  "color": Color("80cbc4"), "point_defense": true},
	"clone":   {"hp": 60.0,  "color": Color("66bb6a")},
}

## Weapons. dmg_vs_shield multiplies damage that lands on a shield.
const WEAPONS := {
	"laser":  {"type": Dmg.LASER, "damage": 9.0, "speed": 260.0, "cooldown": 0.22,
		"range": 520.0, "fuel": 0.12, "dmg_vs_shield": 0.45, "splash": 0.0, "color": Color("ff5252")},
	"cannon": {"type": Dmg.BALLISTIC, "damage": 34.0, "speed": 170.0, "cooldown": 1.1,
		"range": 600.0, "fuel": 0.5, "dmg_vs_shield": 1.3, "splash": 1.5, "color": Color("fff3e0")},
	"rocket": {"type": Dmg.ROCKET, "damage": 70.0, "speed": 75.0, "cooldown": 3.5,
		"range": 900.0, "fuel": 1.5, "dmg_vs_shield": 1.0, "splash": 3.5, "homing": 1.4, "hp": 10.0,
		"color": Color("ffab40")},
}

## Helm-linked guns (fired by the pilot) get worse as ships grow, so big
## ships want gunners. Spread in radians, added per module in the ship.
const HELM_SPREAD_PER_MODULE := 0.0012
const HELM_COOLDOWN_MULT := 1.35

const FUEL_PER_SHIELD_HP := 0.02
const REFUEL_RATE := 30.0        # fuel per second while a crew member works the reactor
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
const PD_RANGE := 45.0
const PD_COOLDOWN := 0.35

## Ship flight. Mass comes from module count.
const BASE_TURN := 1.6
const DAMPING := 0.35
const ANGULAR_DAMPING := 3.0
