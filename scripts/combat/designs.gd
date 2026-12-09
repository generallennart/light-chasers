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
	"name": "Sparrow", "category": "Frame", "size": "S",
	"note": "G's sketch, the starter shuttle: cockpit with two pilot guns, small core, one storage, two 2-way thrusters, armour wedges. Job: dart in, sting, dart out. Weakness: one good hit ends it.",
	"layers": {
		0: [
			". ^f. ",
			"lpH lp",
			"/f* /r",
			"= Q = ",
			". ^b. ",
		],
	},
}

const FRAME_M := {
	"name": "Frame M", "category": "Frame", "size": "M",
	"note": "Adaptable corvette for a pilot and a gunner: two pilot lasers, a cannon turret on top, side shields, a clone bay. Job: learn crewing together. Weakness: no specialty, average at everything.",
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . . C1. . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
		0: [
			". . Lp^fLp. . ",
			". /fh H h /r. ",
			"/fh m R + h /r",
			"Slh Q + + h Sr",
			"+ h B i h h + ",
			"# h + h h h # ",
			"# T h h h T # ",
			"# + . . . + # ",
		],
	},
}

const FRAME_L := {
	"name": "Frame L", "category": "Frame", "size": "L",
	"note": "Adaptable crew frigate for three: bridge, side shields, cannon turrets on top and broadside cannons. Job: holds a line. Weakness: slow to turn.",
	"facings": {"-1,1,-2": "front", "-3,0,1": "left", "2,1,-2": "front", "4,0,1": "right"},
	"layers": {
		1: [
			". . . . . . . . ",
			". . . . . . . . ",
			". . g1. . g1. . ",
			". . + . . + . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
		],
		0: [
			". . /f^f^f/r. . ",
			". Lph W + h Lp. ",
			"/fh h + + h h /r",
			"Slh M + h h h Sr",
			"+ h + + R + h + ",
			"C2h B h + + h C2",
			"h h + m i O h h ",
			"D h Q Q h + h D ",
			"T T h h h h T T ",
			"+ + . . . . + + ",
		],
	},
}

const WAYFARER := {
	"name": "Wayfarer", "category": "Allrounder", "size": "S",
	"note": "Free ferry shuttle: a clone bay and two storage squares to haul loot home, one laser. Job: get crew and goods places. Weakness: one gun, nothing else.",
	"layers": {
		0: [
			". Lp. ",
			"/fH /r",
			"Q * Q ",
			"= B = ",
			". + . ",
			". ^b. ",
		],
	},
}

const RANGER := {
	"name": "Ranger", "category": "Allrounder", "size": "M",
	"note": "Two-player corvette: the pilot's lasers up front, a gunner's cannon turret on top. Job: the first real crew ship. Weakness: no shield.",
	"facings": {"-1,1,0": "front"},
	"layers": {
		1: [
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". C1. . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
		0: [
			"Lp. ^f. Lp",
			"h h H h h ",
			"h Q h m h ",
			"h R + B h ",
			"h + + + h ",
			"T h i h T ",
			"+ . . . + ",
		],
	},
}

const VANGUARD := {
	"name": "Vanguard", "category": "Allrounder", "size": "L",
	"note": "Allrounder frigate for three: bridge, a front shield, every weapon type. Job: the team's backbone. Weakness: flanks and stern are bare.",
	"facings": {"-1,1,-2": "front", "0,1,1": "front", "1,-1,1": "back", "2,1,-2": "front"},
	"rots": {"0,0,-1": 1},
	"layers": {
		1: [
			". . . . . . . . ",
			". . . . . . . . ",
			". . g1. . g1. . ",
			". . + . . + . . ",
			". . . . . . . . ",
			". . . v2. . . . ",
			". . . + . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
		],
		0: [
			". . /f^f^f/r. . ",
			". Lph W + h Lp. ",
			"/fh h + + h h /r",
			"D h Q Sf+ h i D ",
			"# h h R + h m # ",
			"# M + + + h B # ",
			"h + + h h h + h ",
			"h h O h h h h h ",
			"T T + h h h T T ",
			"+ + . . . . + + ",
		],
		-1: [
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . w2. . . ",
			". . . . + . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
		],
	},
}

const GLEANER := {
	"name": "Gleaner", "category": "Farming", "size": "S",
	"note": "Starter miner: one mining laser, two storage, no guns. Job: farm quietly. Weakness: anything that shoots.",
	"layers": {
		0: [
			". N . ",
			"/f+ /r",
			"Q H Q ",
			"= * = ",
			". ^b. ",
		],
	},
}

const PROSPECTOR := {
	"name": "Prospector", "category": "Farming", "size": "M",
	"note": "Mining corvette: two mining lasers, four storage squares, a laser on the roof. Job: farm fast and haul home. Weakness: one gun.",
	"layers": {
		1: [
			". . . . . ",
			". . Lp. . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
		0: [
			"N . ^f. N ",
			"+ /fH /r+ ",
			"Q h m h Q ",
			"Q R + h Q ",
			"h + + h h ",
			"T h h h T ",
			"+ . . . + ",
		],
	},
}

const RECLAIMER := {
	"name": "Reclaimer", "category": "Farming", "size": "L",
	"note": "Salvage barge for three: two mining lasers, lots of cargo, side shields and turrets. Job: farms while it can defend itself. Weakness: a big soft target.",
	"facings": {"-1,1,-2": "front", "-1,1,1": "left", "2,1,-2": "front", "2,1,1": "right"},
	"layers": {
		1: [
			". . . . . . . . ",
			". . . . . . . . ",
			". . g1. . g1. . ",
			". . + . . + . . ",
			". . . . . . . . ",
			". . w2. . w2. . ",
			". . + . . + . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
		],
		0: [
			". N . /f/r. N . ",
			". + h W + h + . ",
			"D h h + + h h D ",
			"SlQ Q i m Q Q Sr",
			"+ Q Q R + Q Q + ",
			"h Q Q + + Q Q h ",
			"h h B M + h O h ",
			"h h + + + h + h ",
			"T T h h h h T T ",
			"+ + . . . . + + ",
		],
	},
}

const GLINT := {
	"name": "Mosquito", "category": "Scouting", "size": "S",
	"note": "G's own shuttle, The Mosquito: the sketch plus thrusters above and below the storage and pilot guns above and below the cockpit. Job: insanely fast scouting and harassment. Weakness: no defence, long walks to refuel four thrusters.",
	"layers": {
		1: [
			". . . ",
			". lp. ",
			". . . ",
			". = . ",
			". . . ",
		],
		0: [
			". ^f. ",
			"lpH lp",
			"/f* /r",
			"= Q = ",
			". ^b. ",
		],
		-1: [
			". . . ",
			". lp. ",
			". . . ",
			". = . ",
			". . . ",
		],
	},
}

const PATHFINDER := {
	"name": "Pathfinder", "category": "Scouting", "size": "M",
	"note": "Scout corvette: a scanner, two lasers and four thrusters. Job: find and track the enemy. Weakness: light hull.",
	"layers": {
		0: [
			". Lp^fLp. ",
			"/fh H h /r",
			"h Y R + h ",
			"h h + + h ",
			". h m h . ",
			"T T h T T ",
			"+ + . + + ",
		],
	},
}

const WATCHTOWER := {
	"name": "Watchtower", "category": "Scouting", "size": "L",
	"note": "Crew scout for three: deep scanner and scanner, long-range rockets, side shields. Job: sees the fight first. Weakness: light guns up close.",
	"facings": {"-1,1,-3": "front", "-1,1,1": "left", "-3,1,-1": "front", "2,1,-3": "front", "2,1,1": "right", "4,1,-1": "front"},
	"layers": {
		1: [
			". . . . . . . . ",
			". . lp. . lp. . ",
			". . . . . . . . ",
			"v1. . . . . . v1",
			"+ . . . . . . + ",
			". . L2. . L2. . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
		],
		0: [
			". . /f^f^f/r. . ",
			". D h W + h D . ",
			"/fh Z + + Y h /r",
			"Slh + R + h i Sr",
			"+ m h + + h B + ",
			"h M + h Q h + h ",
			"h + + h O h h h ",
			"T T h h + h T T ",
			"+ + . . . . + + ",
		],
	},
}

const SHELL := {
	"name": "Shell", "category": "Defensive", "size": "S",
	"note": "Armoured shuttle: a front shield and armour around the cockpit, one laser. Job: soak hits and block. Weakness: slow, little damage.",
	"layers": {
		0: [
			"/fLp/r",
			"# H # ",
			"# * # ",
			"= Sf= ",
			". + . ",
			". Q . ",
		],
	},
}

const REDOUBT := {
	"name": "Redoubt", "category": "Defensive", "size": "M",
	"note": "Defensive corvette for a pilot and a gunner: shields front, sides and back, armour, a cannon turret. Job: hold a point. Weakness: slow, modest damage.",
	"layers": {
		1: [
			". . . . . ",
			". . C1. . ",
			". . Sf. . ",
			". . + . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
		0: [
			". lp^flp. ",
			"/fh H h /r",
			"Slh h h Sr",
			"+ h R + + ",
			"# B + + # ",
			"# + m Q # ",
			"T h Sbh T ",
			"+ . + . + ",
		],
	},
}

const CITADEL := {
	"name": "Citadel", "category": "Defensive", "size": "L",
	"note": "Fortress for three: two reactors, four shields, heavy armour, cannons on top. Job: holds a point nobody can take. Weakness: barely turns.",
	"facings": {"-1,1,-3": "front", "-2,1,-1": "front", "-2,1,2": "left", "2,1,-3": "front", "3,1,-1": "front", "3,1,2": "right"},
	"rots": {"0,0,-1": 1, "0,0,3": 1},
	"layers": {
		1: [
			". . . . . . . . . . ",
			". . . . . . . . . . ",
			". . . lp. . lp. . . ",
			". . . . . . . . . . ",
			". . g1. . . . g1. . ",
			". . + . . . . + . . ",
			". . . . . . . . . . ",
			". . c2. . . . c2. . ",
			". . . . . . . . . . ",
			". . . . . . . . . . ",
			". . . . . . . . . . ",
		],
		0: [
			". . . /f# # /r. . . ",
			". . /f# # # # /r. . ",
			". /f# h W + h # /r. ",
			"# D h h + + h h D # ",
			"# h B i Sf+ i M + # ",
			"Slh + h R + h + + Sr",
			"+ h m h + + h h h + ",
			"# h O h Q Q h R + # ",
			"# h + h Sb+ h + + # ",
			"# T T h h h h T T # ",
			". + + . . . . + + . ",
		],
		-1: [
			". . . . . . . . . . ",
			". . . . . . . . . . ",
			". . . . . . . . . . ",
			". . . . . . . . . . ",
			". . . . . . . . . . ",
			". . . . # # . . . . ",
			". . . # # # # . . . ",
			". . . # # # # . . . ",
			". . . . # # . . . . ",
			". . . . . . . . . . ",
			". . . . . . . . . . ",
		],
	},
}

const DART := {
	"name": "Dart", "category": "Offensive", "size": "S",
	"note": "Glass cannon shuttle: a cheap cannon and cheap rockets on the cockpit, one ammo storage. Job: burst a weak spot. Weakness: dies to anything, runs dry fast.",
	"layers": {
		0: [
			". ^f. ",
			"cpH up",
			"/f* /r",
			"= Q = ",
			". ^b. ",
		],
	},
}

const LANCER := {
	"name": "Lancer", "category": "Offensive", "size": "M",
	"note": "Strike corvette: a gunner's rocket pods on both flanks, pilot lasers, a front shield, point defence. Job: hit hard from range. Weakness: rockets run dry, thin sides.",
	"layers": {
		0: [
			". lp^flp. ",
			"D h H h D ",
			"K1h m h K1",
			"h R + Sfh ",
			"h + + + h ",
			"T Q h B T ",
			"+ . . + + ",
		],
	},
}

const RAVAGER := {
	"name": "Ravager", "category": "Offensive", "size": "L",
	"note": "Offensive frigate for three: guns everywhere, one light front shield. Job: kills frigates. Weakness: thin armour, no side shields.",
	"facings": {"-1,1,-2": "front", "-1,1,0": "left", "2,1,-2": "front", "2,1,0": "right"},
	"rots": {"2,0,-2": 1},
	"layers": {
		1: [
			". . . . . . . . ",
			". . . . . . . . ",
			". . L1. . L1. . ",
			". . . . . . . . ",
			". . g2. . g2. . ",
			". . + . . + . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
		],
		0: [
			". . /flp^f/r. . ",
			". Kph W + h Kp. ",
			"h h h + + Sf+ h ",
			"D m B R + M + D ",
			"h h + + + + + h ",
			"h h O Q h i h h ",
			"# h + h h h h # ",
			"T T h h h h T T ",
			"+ + . . . . + + ",
		],
	},
}

const NEEDLE := {
	"name": "Needle", "category": "Boarding", "size": "S",
	"note": "One-player boarding capsule: get close, launch the pod, fight inside. Job: deliver you. Weakness: a cheap laser, nothing else.",
	"layers": {
		0: [
			". lp. ",
			"/fH /r",
			"# O # ",
			"= + = ",
			". * . ",
			". ^b. ",
		],
	},
}

const WASP := {
	"name": "Wasp", "category": "Boarding", "size": "M",
	"note": "Boarding corvette: two pods, pilot lasers, a gunner's laser on top. Job: put two boarders on an enemy. Weakness: weak once the pods are gone.",
	"facings": {"1,1,0": "front"},
	"layers": {
		1: [
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . L1. ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
		0: [
			"Lp. ^f. Lp",
			"h h H h h ",
			"O h m h O ",
			"+ R + h + ",
			"h + + B h ",
			"T Q h + T ",
			"+ . . . + ",
		],
	},
}

const SIEGE_BARGE := {
	"name": "Siege Barge", "category": "Boarding", "size": "L",
	"note": "Boarding carrier for three: six pod bays, two clone bays, two medbays. Job: puts a whole team aboard the enemy. Weakness: weak guns.",
	"facings": {"-1,1,-4": "front", "-1,1,2": "left", "-2,1,-2": "left", "2,1,-4": "front", "2,1,2": "right", "3,1,-2": "right"},
	"layers": {
		1: [
			". . . . . . . . ",
			". . lp. . lp. . ",
			". . . . . . . . ",
			". C1. . . . C1. ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . L2. . L2. . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
		],
		0: [
			". # # ^f^f# # . ",
			"# D h W + h D # ",
			"O h h + + h h O ",
			"+ M + h i M + + ",
			"O + + m h + + O ",
			"+ h B R + B h + ",
			"SlO + + + + O Sr",
			"+ + h Q h h + + ",
			"h h h h h h h h ",
			"T T h h h h T T ",
			"+ + . . . . + + ",
		],
	},
}

const BEACON := {
	"name": "Beacon", "category": "Behemoth", "size": "S",
	"note": "Smallest Behemoth: just over the line on size and power. For five: command deck plus a backup bridge, three reactors, four shields over the front and flanks, an open stern. Slow.",
	"facings": {"-2,-1,-1": "left", "-2,-1,2": "back", "-2,1,-1": "front", "-2,1,2": "left", "4,-1,-1": "right", "4,-1,2": "back", "4,1,-1": "front", "4,1,2": "right"},
	"layers": {
		1: [
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . Lp. Lp. Lp. . . ",
			". . . . . . . . . . . . ",
			". . . g1. . . . . g1. . ",
			". . . + . # # # . + . . ",
			". . . . . # D # . . . . ",
			". . . v2. # # # . v2. . ",
			". . . + . . . . . + . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
		],
		0: [
			". . . . /f^f^f/r. . . . ",
			". . . /f# # # # /r. . . ",
			". . /f# h X + + h # /r. ",
			"# D Sfh h + + + h SfD # ",
			"# h + h B + + + h + h # ",
			"# h h h + h R + h M + # ",
			"Slh O h h h + + h + + Sr",
			"+ h + h Q Q h h h h h + ",
			"# h h W + h R + h B h # ",
			"# m h + + h + + h + O # ",
			"# D h M + h R + h i + # ",
			"# h h + + h + + h h h # ",
			"# T T h T T T T h T T # ",
			". + + . + + + + . + + . ",
		],
		-1: [
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . w3. . . . . w3. . ",
			". . . + . # # # . + . . ",
			". . . . . # D # . . . . ",
			". . . C4. # # # . C4. . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
			". . . . . . . . . . . . ",
		],
	},
}

const LIGHTHOUSE := {
	"name": "Lighthouse", "category": "Behemoth", "size": "L",
	"note": "Bible-size Behemoth (value about 10,000) for five: command deck, backup bridge, big reactors, four small shields plus four big ones on the upper deck, a rocket battery at the bow, a cannon broadside, a big jump drive. Slow.",
	"layers": {
		1: [
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . sf+ # # # sf+ . . . . . ",
			". . . v1# + + h h h + + # v1. . . ",
			". . . + h h h h h h h h h + . . . ",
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
			". . . . + + + + + + + + + . . . . ",
		],
		0: [
			". . . . . # # Lp# Lp# # . . . . . ",
			". . . # # # # h h h # # # # . . . ",
			". . # # # # # h h h # # # # # . . ",
			". # # # # h h h h h h h # # # # . ",
			"# # # # h h h h h h h h h # # # # ",
			"# # # h h h h h h h h h h h # # # ",
			"# # h h h h M + h h B h h h h # # ",
			"# # h h h h + + h h + h h h h # # ",
			"# # Slh h h h X + + h h h h Sr# # ",
			"# # + h h h h + + + h h h h + # # ",
			"# # h B h h h + + + h h h B h # # ",
			"# # h + h i h h h h h h h + h # # ",
			"D h h h h r + + m h r + + h h h D ",
			"# # h h h + + + h h + + + h h # # ",
			"# # h M + + + + h h + + + M + # # ",
			"# # h + + h h h j + h h h + + # # ",
			"# # h h h h h h + + h h h h h # # ",
			"# # h h h h h h h h h h h h h # # ",
			"# # h h h h h W + h B h h h h # # ",
			"# # h h h h h + + h + h h h h # # ",
			"# # h h h h h h h h h h h h h # # ",
			"# # h h h R + h h h h R + h h # # ",
			"# # h Q Q + + h h h h + + Q Q # # ",
			"# # h h h h h h R + h h h h h # # ",
			"# # h h h h h h + + h h h h h # # ",
			". T T T T T T T T T T T T T T T . ",
			". + + + + + + + + + + + + + + + . ",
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
			". . L2# h h h h h h h h h # L2. . ",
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
			". . . . + + + + + + + + + . . . . ",
		],
	},
}

const MALLET := {
	"name": "Mallet", "category": "Test", "size": "S",
	"note": "Test ship: two pilot cannons and a rocket.",
	"layers": {
		0: [
			". CpKpCp. ",
			"/fh H h /r",
			"h R + Q h ",
			"h + + m h ",
			"T h h h T ",
			"+ . . . + ",
		],
	},
}

## Categories in menu order, each with its S, M, L design.
const CATEGORIES := {
	"Frame": ["Sparrow", "Frame M", "Frame L"],
	"Allrounder": ["Wayfarer", "Ranger", "Vanguard"],
	"Farming": ["Gleaner", "Prospector", "Reclaimer"],
	"Scouting": ["Mosquito", "Pathfinder", "Watchtower"],
	"Defensive": ["Shell", "Redoubt", "Citadel"],
	"Offensive": ["Dart", "Lancer", "Ravager"],
	"Boarding": ["Needle", "Wasp", "Siege Barge"],
}


# --- Workstream D test ships (new weapons and systems) ---------------------------
# Letters: I ion, E EMP, U stun EMP, | Halberd, e emitter, q prism, A aperture, G tractor,
# F fire bombs, b breach bombs, P hacking probes, p probes II, ! charge, V ram spike, J jump drive,
# j jump drive L, k bomb ward, d repair drones.

const IONIZER := {
	"name": "Ionizer", "category": "Test", "size": "",
	"note": "Shield breaker shuttle: two ion pulsers and an EMP for one pilot. Strips shields, does little damage itself.",
	"layers": {
		0: [
			"IpEpIp",
			"h H h ",
			"J R + ",
			"h + + ",
			"T h T ",
			"+ . + ",
		],
	},
}

const HALBERDIER := {
	"name": "Halberdier", "category": "Test", "size": "",
	"note": "Beam corvette: a Halberd beam (3 cells long) for the gunner that sweeps a line of rooms, pilot lasers.",
	"layers": {
		0: [
			"|1. Lp",
			"+ H h ",
			"+ h B ",
			"R + + ",
			"+ + h ",
			"T J T ",
			"+ . + ",
		],
	},
}

const PRISM := {
	"name": "Prism", "category": "Test", "size": "",
	"note": "Beam array corvette: 2 emitters + 2 prisms feed one aperture (100 dmg/s while it burns). Fragile: a heavy hit on the aperture blows the array.",
	"layers": {
		0: [
			"# A1# ",
			"# q # ",
			"e q e ",
			"h H h ",
			"R + B ",
			"+ + + ",
			"T J T ",
			"+ . + ",
		],
	},
}

const TUG := {
	"name": "Tug", "category": "Test", "size": "",
	"note": "Tractor corvette: a 3x3 tractor beam and no guns; the gunner grabs ships or small rocks within 300 m, pulls them in (Q pushes).",
	"layers": {
		0: [
			"G1+ + ",
			"+ + + ",
			"+ + + ",
			"h H h ",
			"R + B ",
			"+ + + ",
			"T J T ",
			"+ . + ",
		],
	},
}

const BOMBER := {
	"name": "Bomber", "category": "Test", "size": "",
	"note": "Suicide bomber: ram spikes and three explosive charges. Ram the target, hold K to blow it all up.",
	"layers": {
		0: [
			"V V V ",
			"! ! ! ",
			"h H h ",
			"h R + ",
			"h + + ",
			"T T T ",
			"+ + + ",
		],
	},
}

const FIRESTARTER := {
	"name": "Firestarter", "category": "Test", "size": "",
	"note": "FTL bomber shuttle: fire bombs and a breach bomb. Slow shots that point defence can stop.",
	"layers": {
		0: [
			"FpbpFp",
			"h H h ",
			"J R + ",
			"h + + ",
			"T h T ",
			"+ . + ",
		],
	},
}

const HACKER := {
	"name": "Hacker", "category": "Test", "size": "",
	"note": "Hacking shuttle: a probe switches off the declared system until the enemy crew tears it off; lasers to finish.",
	"layers": {
		0: [
			"LpPpLp",
			"h H h ",
			"J R + ",
			"h + + ",
			"T h T ",
			"+ . + ",
		],
	},
}

## Order shown in menus: by category, then the Behemoth and test ships.
## Stand-in home base for economy matches until the galaxy thread's Outpost
## lands: a ship without thrusters. Q cargo, f refinery, o dock, y shipyard.
const OUTPOST := {
	"name": "Outpost", "category": "Base", "size": "L",
	"note": "Home base (stand-in): cargo bays, three refineries, two docks, a shipyard, clone bays.",
	"layers": {
		0: [
			". Q Q Q Q Q Q . ",
			"Q f o h y o f Q ",
			"Q h B W + B h Q ",
			"Q f + + + + m Q ",
			"Q h h R + M + Q ",
			"Q h h + + + + Q ",
			"Q Q Q Q Q Q Q Q ",
		],
	},
}

const ANVIL := {
	"name": "Anvil", "category": "Test", "size": "M",
	"note": "Big-part test ship: big reactor, big shield, big thrusters.",
	"layers": {
		1: [
			". . . . . ",
			". . . . . ",
			"L1. . . L1",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
		0: [
			". Lp^fLp. ",
			"/fh H h /r",
			"h r + + h ",
			"h + + + h ",
			"h + + + h ",
			"sl+ h B h ",
			"+ + m + h ",
			"t + h t + ",
			"+ + . + + ",
		],
	},
}

const ORDER := ["Sparrow", "Frame M", "Frame L", "Wayfarer", "Ranger", "Vanguard", "Gleaner", "Prospector", "Reclaimer", "Mosquito", "Pathfinder", "Watchtower", "Shell", "Redoubt", "Citadel", "Dart", "Lancer", "Ravager", "Needle", "Wasp", "Siege Barge", "Beacon", "Lighthouse", "Mallet",
	"Ionizer", "Halberdier", "Prism", "Tug", "Bomber", "Firestarter", "Hacker", "Outpost", "Anvil"]
const ALL := {"Sparrow": FRAME_S, "Frame M": FRAME_M, "Frame L": FRAME_L, "Wayfarer": WAYFARER, "Ranger": RANGER, "Vanguard": VANGUARD, "Gleaner": GLEANER, "Prospector": PROSPECTOR, "Reclaimer": RECLAIMER, "Mosquito": GLINT, "Pathfinder": PATHFINDER, "Watchtower": WATCHTOWER, "Shell": SHELL, "Redoubt": REDOUBT, "Citadel": CITADEL, "Dart": DART, "Lancer": LANCER, "Ravager": RAVAGER, "Needle": NEEDLE, "Wasp": WASP, "Siege Barge": SIEGE_BARGE, "Beacon": BEACON, "Lighthouse": LIGHTHOUSE, "Mallet": MALLET,
	"Ionizer": IONIZER, "Halberdier": HALBERDIER, "Prism": PRISM, "Tug": TUG, "Bomber": BOMBER,
	"Firestarter": FIRESTARTER, "Hacker": HACKER, "Outpost": OUTPOST, "Anvil": ANVIL}
