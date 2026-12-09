class_name Designs
## The starter design library (game-design.md): 7 categories in 3 sizes
## (S = starter shuttle, M = solo kitted, L = crew of 2-3) plus the Behemoth
## Lighthouse and test ships. One cell is 3 m (CombatShip.CELL).
## Written as text grids per deck (see DesignLib.cells_from_layers), two
## characters per cell: part letter + seat / shield facing / flag.
##   h hull  # armour  H helm  W bridge (2x2)  X command deck (3x3)
##   R reactor  T thruster  S shield  L laser  C cannon  K rocket
##   D point defence  B clone bay  M medbay  O pod bay  Y scanner
##   Z deep scanner  N mining laser (1x2)  Q cargo bay
##   seat: p pilot, 1-4 gunner   shield facing: f b l r   t turned  g ghost
##   "+ " = covered by a bigger part (written at its front-left corner)
## Rows run front (top) to back; deck 0 is the main deck. Thrusters need two
## clear cells behind them (Cosmoteer).
const FRAME_S := {
	"name": "Frame S", "category": "Frame", "size": "S",
	"note": "Efficient adaptable starter: two lasers, point defence, a clone bay.",
	"layers": {
		0: [
			"lp. lp",
			"h H h ",
			"D R B ",
			"T h T ",
		],
	},
}

const FRAME_M := {
	"name": "Frame M", "category": "Frame", "size": "M",
	"note": "Adaptable solo ship with a gunner seat: front shield, lasers, a cannon.",
	"layers": {
		0: [
			". . # . . ",
			". LpH Lp. ",
			"D h Sfh D ",
			"h B R M h ",
			"T h C1h T ",
			". T . T . ",
		],
	},
}

const FRAME_L := {
	"name": "Frame L", "category": "Frame", "size": "L",
	"note": "Adaptable crew frigate: bridge, side shields, cannons on two decks.",
	"layers": {
		0: [
			". . # # # . . ",
			". LpW + h Lp. ",
			"D h + + h h D ",
			"h B h R h M h ",
			"C2Slh h h SrC2",
			"h h O h h h h ",
			". T T . T T . ",
		],
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". g1. . . g1. ",
			". + . . . + . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
	},
}

const WAYFARER := {
	"name": "Wayfarer", "category": "Allrounder", "size": "S",
	"note": "The free starter shuttle: one laser, a clone bay, gets you anywhere.",
	"layers": {
		0: [
			". Lp. ",
			"h H h ",
			"h R h ",
			"T B T ",
		],
	},
}

const RANGER := {
	"name": "Ranger", "category": "Allrounder", "size": "M",
	"note": "Allrounder for one pilot plus a gunner cannon on top.",
	"layers": {
		0: [
			". # . ",
			"LpH Lp",
			"h h h ",
			"O R M ",
			"T B T ",
			". T . ",
		],
		1: [
			". . . ",
			". . . ",
			". . . ",
			". C1. ",
			". . . ",
			". . . ",
		],
	},
}

const VANGUARD := {
	"name": "Vanguard", "category": "Allrounder", "size": "L",
	"note": "Allrounder frigate for three: bridge, one shield, every weapon type.",
	"layers": {
		0: [
			". # # # . ",
			"LpW + h Lp",
			"h + + h h ",
			"D h Sfh D ",
			"# h R h # ",
			"M h B h O ",
			"T h h h T ",
			". T . T . ",
		],
		1: [
			". . . . . ",
			". . . . . ",
			". g1. g1. ",
			". + . + . ",
			". . v2. . ",
			". . + . . ",
			". . . . . ",
			". . . . . ",
		],
		-1: [
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . w2. . ",
			". . + . . ",
			". . . . . ",
			". . . . . ",
		],
	},
}

const GLEANER := {
	"name": "Gleaner", "category": "Farming", "size": "S",
	"note": "Starter miner: two mining lasers and cargo, a point defence, no guns.",
	"layers": {
		0: [
			"N . N ",
			"+ H + ",
			"Q R Q ",
			"T D T ",
		],
	},
}

const PROSPECTOR := {
	"name": "Prospector", "category": "Farming", "size": "M",
	"note": "Solo miner: two mining lasers, four cargo bays, one laser to argue with.",
	"layers": {
		0: [
			". N LpN . ",
			". + H + . ",
			"D Q h Q D ",
			"Q h R h Q ",
			"T Q B Q T ",
			". T . T . ",
		],
	},
}

const RECLAIMER := {
	"name": "Reclaimer", "category": "Farming", "size": "L",
	"note": "Salvage barge for three: mining lasers, lots of cargo, shields and turrets.",
	"layers": {
		0: [
			". N . # . N . ",
			"D + h W + + D ",
			"h Q h + + Q h ",
			"SlQ Q R Q Q Sr",
			"h Q B h M Q h ",
			"h h O h h h h ",
			". T T . T T . ",
		],
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". g1. . . g1. ",
			". + . . . + . ",
			". w2. . . w2. ",
			". + . . . + . ",
			". . . . . . . ",
		],
	},
}

const GLINT := {
	"name": "Glint", "category": "Scouting", "size": "S",
	"note": "Scout shuttle: fastest thing in space, a scanner, one laser, no shield.",
	"layers": {
		0: [
			". Lp. ",
			"h H h ",
			"Y R h ",
			"T T T ",
		],
	},
}

const PATHFINDER := {
	"name": "Pathfinder", "category": "Scouting", "size": "M",
	"note": "Solo scout: scanner, two lasers, point defence, very fast.",
	"layers": {
		0: [
			". Lp. Lp. ",
			". h H h . ",
			"D h Y h D ",
			"h h R B h ",
			"T T T T T ",
		],
	},
}

const WATCHTOWER := {
	"name": "Watchtower", "category": "Scouting", "size": "L",
	"note": "Crew scout: deep scanner and scanner, long-range rockets, side shields.",
	"layers": {
		0: [
			". # # # . ",
			"D W + Z D ",
			"h + + Y h ",
			"Slh R h Sr",
			"h B h M h ",
			"T h O h T ",
			". T . T . ",
		],
		1: [
			". . . . . ",
			". lp. lp. ",
			"v1. . . v1",
			"+ . . . + ",
			". L2. L2. ",
			". . . . . ",
			". . . . . ",
		],
	},
}

const SHELL := {
	"name": "Shell", "category": "Defensive", "size": "S",
	"note": "Defensive shuttle: a front shield and armour, two lasers.",
	"layers": {
		0: [
			". Sf. ",
			"LpH Lp",
			"# R # ",
			"T B T ",
		],
	},
}

const REDOUBT := {
	"name": "Redoubt", "category": "Defensive", "size": "M",
	"note": "Defensive brick for a pilot and a gunner: four shields, armour all round, slow.",
	"layers": {
		0: [
			"# # # # # ",
			"# h H h # ",
			"SlD SfD Sr",
			"# h R h # ",
			"# M SbB # ",
			"# h h h # ",
			". T T T . ",
		],
		1: [
			". . . . . ",
			". lp. lp. ",
			". . . . . ",
			". . C1. . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
	},
}

const CITADEL := {
	"name": "Citadel", "category": "Defensive", "size": "L",
	"note": "Fortress for three: two reactors, four shields, heavy armour, cannons on top.",
	"layers": {
		0: [
			". # # # # # # # . ",
			"# # h W + h h # # ",
			"# D h + + Sfh D # ",
			"# h B h R h M h # ",
			"Slh h h h h h h Sr",
			"# h O h R h O h # ",
			"# h h h Sbh h h # ",
			"# h h h h h h h # ",
			". T T T . T T T . ",
		],
		1: [
			". . . . . . . . . ",
			". . . lp. lp. . . ",
			". . . . . . . . . ",
			". g1. . . . . g1. ",
			". + . . H . . + . ",
			". c2. . . . . c2. ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
		],
		-1: [
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . # # # . . . ",
			". . . # # # . . . ",
			". . . # # # . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
		],
	},
}

const DART := {
	"name": "Dart", "category": "Offensive", "size": "S",
	"note": "Glass cannon shuttle: lasers, cannon and a rocket, no shield. Slightly over control: the pilot picks what runs.",
	"layers": {
		0: [
			"lpCplp",
			"h H h ",
			"h R h ",
			"T T T ",
		],
		1: [
			". . . ",
			". Kp. ",
			". . . ",
			". . . ",
		],
	},
}

const LANCER := {
	"name": "Lancer", "category": "Offensive", "size": "M",
	"note": "Offensive ship for a pilot and a rocket gunner, one front shield.",
	"layers": {
		0: [
			". . # . . ",
			". lpH lp. ",
			"D h Sfh D ",
			"h h R h h ",
			"T h B h T ",
			". T M T . ",
		],
		1: [
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". K1. K1. ",
			". . . . . ",
			". . . . . ",
		],
	},
}

const RAVAGER := {
	"name": "Ravager", "category": "Offensive", "size": "L",
	"note": "Offensive frigate for three: guns everywhere, one light front shield.",
	"layers": {
		0: [
			". . # # . . . ",
			". KpW + lpKp. ",
			"h h + + Sfh h ",
			"D h B R M h D ",
			"h h O h h h h ",
			"h h h h h h h ",
			". T T . T T . ",
		],
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". L1. . . L1. ",
			". . . . . . . ",
			". g2. . . g2. ",
			". + . . . + . ",
			". . . . . . . ",
		],
	},
}

const NEEDLE := {
	"name": "Needle", "category": "Boarding", "size": "S",
	"note": "One-player boarding capsule: get close, launch the pod, fight inside.",
	"layers": {
		0: [
			". # . ",
			"LpH Lp",
			"h O h ",
			"T R T ",
			". T . ",
		],
	},
}

const WASP := {
	"name": "Wasp", "category": "Boarding", "size": "M",
	"note": "Boarding ship: three pod bays, medbay and clone bay to win inside.",
	"layers": {
		0: [
			". . # . . ",
			"D LpH LpD ",
			"O h R h O ",
			"h M h B h ",
			"T h O h T ",
			". T h T . ",
		],
		1: [
			". . . . . ",
			". . . . . ",
			". . L1. . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
	},
}

const SIEGE_BARGE := {
	"name": "Siege Barge", "category": "Boarding", "size": "L",
	"note": "Boarding carrier for three: six pod bays, two clone bays, two medbays.",
	"layers": {
		0: [
			"# # # # # # # ",
			"# D W + h D # ",
			"O h + + h h O ",
			"O M h R h B O ",
			"SlB h h h M Sr",
			"h h O h O h h ",
			". T T . T T . ",
		],
		1: [
			". . . . . . . ",
			". . lp. lp. . ",
			". . . . . . . ",
			". C1. . . C1. ",
			". . . . . . . ",
			". . L2. L2. . ",
			". . . . . . . ",
		],
	},
}

const BEACON := {
	"name": "Beacon", "category": "Behemoth", "size": "S",
	"note": "Smallest Behemoth: just over the line on size and power. For five: command deck plus a backup bridge, three reactors, four shields over the front and flanks, an open stern. Slow.",
	"layers": {
		0: [
			". . . # # # # # . . . ",
			". . # # X + + # # . . ",
			". # # S + + + S # # . ",
			"# # D h + + + h D # # ",
			"# h h B h R h M h h # ",
			"Slh h h h h h h h h Sr",
			"# h O h h R h h O h # ",
			"# h h h W + h h h h # ",
			"# h B h + + R h M h # ",
			"# # D h h h h h D # # ",
			"# h h h h h h h h h # ",
			". T T T T T T T T T . ",
		],
		1: [
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . LpLpLp. . . . ",
			". . . . . . . . . . . ",
			". . g1. . . . . g1. . ",
			". . + . # # # . + . . ",
			". . v2. # D # . v2. . ",
			". . + . # # # . + . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
		],
		-1: [
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . w3. . . . . w3. . ",
			". . + . # # # . + . . ",
			". . C4. # D # . C4. . ",
			". . . . # # # . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
			". . . . . . . . . . . ",
		],
	},
}

const LIGHTHOUSE := {
	"name": "Lighthouse", "category": "Behemoth", "size": "L",
	"note": "Bible-size Behemoth (value about 10,000) for five: command deck, backup bridge, big reactors, four small shields plus four big ones on the upper deck, a rocket battery at the bow, a cannon broadside, a big jump drive. Slow.",
	"layers": {
		0: [
			". . . . . # # Lp# Lp# # . . . . . ",
			". . . # # # # h h h # # # # . . . ",
			". . # # # # # h h h # # # # # . . ",
			". # # # # h h h h h h h # # # # . ",
			"# # # # h h h h h h h h h # # # # ",
			"# # # h h h h h h h h h h h # # # ",
			"# # h h h h M h h h B h h h h # # ",
			"# # h h h h h h h h h h h h h # # ",
			"# # Slh h h h X + + h h h h Sr# # ",
			"# # h h h h h + + + h h h h h # # ",
			"# # h B h h h + + + h h h B h # # ",
			"# # h h h h h h h h h h h h h # # ",
			"D # h h h r + h h h r + h h h # D ",
			"# # h h h + + h h h + + h h h # # ",
			"# # h M h h h h h h h h h M h # # ",
			"# # h h h h h h j + h h h h h # # ",
			"# # h h h h h h + + h h h h h # # ",
			"# # h h h h h h h h h h h h h # # ",
			"# # h h h h h W + h B h h h h # # ",
			"# # h h h h h + + h h h h h h # # ",
			"# # h h h h h h h h h h h h h # # ",
			"# # h h h R h h h h h R h h h # # ",
			"# # h Q Q h h h h h h h Q Q h # # ",
			"# # h h h h h h R h h h h h h # # ",
			"# # h h h h h h h h h h h h h # # ",
			". T T T T T T T T T T T T T T T . ",
		],
		1: [
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . sf+ # # # sf+ . . . . . ",
			". . . . v1+ + h h h + + v1. . . . ",
			". . . # + h h h h h h h + # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . g3h h h h h h h h h g3. . . ",
			". . . + h h h h h h h h h + . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . c4h h h h h h h h h c4. . . ",
			". . . # h h h h + + h h h # . . . ",
			". . . sl+ h h h + + h h sr+ . . . ",
			". . . + + h h h h h h h + + . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . D h h h h h h h h h D . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # # # # # # # # # # # . . . ",
			". . . . T T T T T T T T T . . . . ",
		],
		-1: [
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . # # # # # # # . . . . . ",
			". . . . # h h h h h h h # . . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . f h h h h h h h h h f . . . ",
			". . . # h h h h Q h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . L2h h h h h h h h h L2. . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h y h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h f h h h h h f h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h Q Q h Q Q h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h # . . . ",
			". . . # # # # # # # # # # # . . . ",
			". . . . T T T T T T T T T . . . . ",
		],
	},
}

const MALLET := {
	"name": "Mallet", "category": "Test", "size": "",
	"note": "Anti-shield test shuttle: two cannons and a rocket for one pilot, no shield.",
	"layers": {
		0: [
			"CpKpCp",
			"h H h ",
			"h R h ",
			"h h h ",
			"T T T ",
		],
	},
}

## Categories in menu order, each with its S, M, L design.
const CATEGORIES := {
	"Frame": ["Frame S", "Frame M", "Frame L"],
	"Allrounder": ["Wayfarer", "Ranger", "Vanguard"],
	"Farming": ["Gleaner", "Prospector", "Reclaimer"],
	"Scouting": ["Glint", "Pathfinder", "Watchtower"],
	"Defensive": ["Shell", "Redoubt", "Citadel"],
	"Offensive": ["Dart", "Lancer", "Ravager"],
	"Boarding": ["Needle", "Wasp", "Siege Barge"],
}


# --- Workstream D test ships (new weapons and systems) ---------------------------
# Letters: I ion, E EMP, U stun EMP, | Halberd, e emitter, q prism, A aperture, G tractor,
# F fire bombs, b breach bombs, P hacking probes, p probes II, ! charge, V ram spike, J jump drive,
# j jump drive L, k bomb ward, d repair drones.

const IONIZER := {
	"name": "Ionizer", "category": "Test", "size": "", "note": "Shield breaker shuttle: two ion pulsers and an EMP for one pilot. Strips shields, does little damage itself.",
	"layers": {0: [
		"IpEpIp",
		"h H h ",
		"J R h ",
		"T h T ",
	]},
}

const HALBERDIER := {
	"name": "Halberdier", "category": "Test", "size": "", "note": "Beam corvette: a Halberd beam (3 cells long) for the gunner that sweeps a line of rooms, pilot lasers.",
	"layers": {0: [
		"|1. Lp",
		". H h ",
		". R B ",
		"J h h ",
		"T h T ",
	]},
}

const PRISM := {
	"name": "Prism", "category": "Test", "size": "", "note": "Beam array corvette: 2 emitters + 2 prisms feed one aperture (100 dmg/s while it burns). Fragile: a heavy hit on the aperture blows the array.",
	"layers": {0: [
		"# A1# ",
		"# q # ",
		"e q e ",
		"h H h ",
		"J R B ",
		"T h T ",
	]},
}

const TUG := {
	"name": "Tug", "category": "Test", "size": "", "note": "Tractor corvette: a 3x3 tractor beam and no guns; the gunner grabs ships or small rocks within 300 m, pulls them in (Q pushes).",
	"layers": {0: [
		"G1. . ",
		". . . ",
		". . . ",
		"h H h ",
		"J R B ",
		"T h T ",
	]},
}

const BOMBER := {
	"name": "Bomber", "category": "Test", "size": "", "note": "Suicide bomber: ram spikes and three explosive charges. Ram the target, hold K to blow it all up.",
	"layers": {0: [
		"V V V ",
		"! ! ! ",
		"h H h ",
		"h R h ",
		"T T T ",
	]},
}

const FIRESTARTER := {
	"name": "Firestarter", "category": "Test", "size": "", "note": "FTL bomber shuttle: fire bombs and a breach bomb. Slow shots that point defence can stop.",
	"layers": {0: [
		"FpbpFp",
		"h H h ",
		"J R h ",
		"T h T ",
	]},
}

const HACKER := {
	"name": "Hacker", "category": "Test", "size": "", "note": "Hacking shuttle: a probe switches off the declared system until the enemy crew tears it off; lasers to finish.",
	"layers": {0: [
		"LpPpLp",
		"h H h ",
		"J R h ",
		"T h T ",
	]},
}

## Order shown in menus: by category, then the Behemoth and test ships.
## Stand-in home base for economy matches until the galaxy thread's Outpost
## lands: a ship without thrusters. Q cargo, f refinery, o dock, y shipyard.
const OUTPOST := {
	"name": "Outpost", "category": "Base", "size": "L",
	"note": "Home base (stand-in): cargo bays, three refineries, two docks, a shipyard, clone bays.",
	"layers": {0: [
		". Q Q Q Q Q . ",
		"Q f o y o f Q ",
		"Q h B W + B Q ",
		"Q f h + + M Q ",
		"Q h h R h h Q ",
		"Q Q Q Q Q Q Q ",
	]},
}

const ANVIL := {
	"name": "Anvil", "category": "Test", "size": "", "note": "Big-part test corvette: a big shield on the bow, a big reactor and two big thrusters. Bigger parts give more per cell and per value.",
	"layers": {0: [
		". . sf+ . . ",
		". . + + . . ",
		"# L1h h L1# ",
		"# h H h h # ",
		"# h r + h # ",
		"# h + + h # ",
		"# B h h M # ",
		". t + t + . ",
		". + + + + . ",
	]},
}

const ORDER := ["Frame S", "Frame M", "Frame L", "Wayfarer", "Ranger", "Vanguard", "Gleaner", "Prospector", "Reclaimer", "Glint", "Pathfinder", "Watchtower", "Shell", "Redoubt", "Citadel", "Dart", "Lancer", "Ravager", "Needle", "Wasp", "Siege Barge", "Beacon", "Lighthouse", "Mallet",
	"Ionizer", "Halberdier", "Prism", "Tug", "Bomber", "Firestarter", "Hacker", "Outpost", "Anvil"]
const ALL := {"Frame S": FRAME_S, "Frame M": FRAME_M, "Frame L": FRAME_L, "Wayfarer": WAYFARER, "Ranger": RANGER, "Vanguard": VANGUARD, "Gleaner": GLEANER, "Prospector": PROSPECTOR, "Reclaimer": RECLAIMER, "Glint": GLINT, "Pathfinder": PATHFINDER, "Watchtower": WATCHTOWER, "Shell": SHELL, "Redoubt": REDOUBT, "Citadel": CITADEL, "Dart": DART, "Lancer": LANCER, "Ravager": RAVAGER, "Needle": NEEDLE, "Wasp": WASP, "Siege Barge": SIEGE_BARGE, "Beacon": BEACON, "Lighthouse": LIGHTHOUSE, "Mallet": MALLET,
	"Ionizer": IONIZER, "Halberdier": HALBERDIER, "Prism": PRISM, "Tug": TUG, "Bomber": BOMBER,
	"Firestarter": FIRESTARTER, "Hacker": HACKER, "Outpost": OUTPOST, "Anvil": ANVIL}
