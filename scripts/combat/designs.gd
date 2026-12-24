class_name Designs
## The starter design library (game-design.md): 7 categories in 3 sizes
## (S = starter shuttle, M = solo kitted, L = crew of 2-3) plus the Behemoth
## Lighthouse and test ships. One cell is 3 m (CombatShip.CELL).
## Written as text grids per deck (see DesignLib.cells_from_layers), two
## characters per cell: part letter + seat / shield facing / flag.
##   h hull  # armour  H helm  W bridge (2x2)  X command deck (3x3)
##   R reactor  T thruster  S shield  L laser  C cannon  K rocket
##   D point defence  B medbay S  M medbay  O pod bay  Y scanner
##   Z deep scanner  N mining laser (1x2)  Q cargo bay
##   seat: p pilot, 1-4 gunner   shield facing: f b l r   t turned  g ghost
##   "+ " = covered by a bigger part (written at its front-left corner)
## Rows run front (top) to back; deck 0 is the main deck. Thrusters need two
## clear cells behind them (Cosmoteer).
const FRAME_S := {
	"name": "Sparrow", "category": "Frame", "size": "S",
	"note": "The starter shuttle: cockpit with two pilot guns, small core, a 2x2 storage room, two 2-way thrusters, armour wedges. Job: dart in, sting, dart out. Weakness: it dies fast: one good hit ends it, and it brakes slowly.",
	"layers": {
		0: [
			". ^f^f. ",
			"lpH * lp",
			"~ QaQaJ ",
			"= QaQa= ",
		],
	},
}

const FRAME_M := {
	"name": "Frame M", "category": "Frame", "size": "M",
	"note": "Adaptable corvette for a pilot and a gunner: two pilot lasers, a cannon turret on top, side shields, a small medbay. Job: learn crewing together. Weakness: slow, no specialty, average at everything. Runs fully with two aboard: the pilot and a gunner; a 3rd can run the control room. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-1,1,-1": "front"},
	"layers": {
		1: [
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . C1+ . . . . ",
			". . . + + . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . + + . . . . ",
			". . . + + . . . . ",
		],
		0: [
			". . TbLp^fLpTb. . ",
			". . + + H + + . . ",
			". ~ h h h h h # . ",
			"Sl+ h R + h m Sr+ ",
			"+ + h + + h i + + ",
			"+ + h @ + h B + + ",
			"# h h + + h + h # ",
			"TrQaQah h QbQbh Tl",
			"+ QaQah h QbQbh + ",
			". T h j + h h T . ",
			". + . + + . . + . ",
		],
	},
}

const FRAME_L := {
	"name": "Frame L", "category": "Frame", "size": "L",
	"note": "Adaptable crew frigate for three: bridge, side shields, cannon turrets on top and broadside cannons. Job: holds a line. Weakness: slow, also to turn. Runs fully with three aboard: the pilot and two gunners; a 4th can run the control room. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-4,1,-3": "front", "-6,0,1": "left", "2,1,-3": "front", "5,0,1": "right"},
	"layers": {
		1: [
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . g1+ + . . . g1+ + . . ",
			". . + + + . . . + + + . . ",
			". . + + + . . . + + + . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . + + . . . . . . ",
			". . . . . + + . . . . . . ",
		],
		0: [
			". . . . TbLp^fLpTb. . . . ",
			". . . . + + # + + . . . . ",
			". . # h h Wt+ + h h # . . ",
			". ~ h h h + + + h h h # . ",
			"Sl+ h R + h h h @ + h Sr+ ",
			"+ + h + + h m h + + h + + ",
			"+ + h h h h i h h h h + + ",
			"C2+ h M + h h h h O h C2+ ",
			"+ + h + + h h h h + h + + ",
			"D h QaQaQaQah h QbQbh h D ",
			"# h QaQaQaQah h QbQbh h # ",
			"TrT T h h j + h h h T T Tl",
			"+ + + . . + + . . . + + + ",
		],
	},
}

const WAYFARER := {
	"name": "Wayfarer", "category": "Allrounder", "size": "S",
	"note": "Free ferry shuttle: a small medbay and two storage squares to haul loot home, one laser. Job: get crew and goods places. Weakness: it dies fast, one gun, nothing else, and it brakes slowly.",
	"layers": {
		0: [
			". Lp^f. ",
			"/f+ H /r",
			"~ * QaQa",
			"B h QaQa",
			"+ h QbQb",
			"h h QbQb",
			"= J . = ",
		],
	},
}

const RANGER := {
	"name": "Ranger", "category": "Allrounder", "size": "M",
	"note": "Two-player corvette: the pilot's lasers up front, a gunner's cannon turret on top. A small medbay. Job: the first real crew ship. Weakness: no shield. Runs fully with two aboard: the pilot and a gunner; a 3rd can run the control room.",
	"facings": {"0,1,-1": "front"},
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . C1+ . . ",
			". . . + + . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
		0: [
			". . Lp^fLp. . ",
			". Tb+ H + Tb. ",
			". + h h h + . ",
			"TrR + h @ + Tl",
			"+ + + h + + + ",
			"~ h h h Bt+ # ",
			"# QaQah m i # ",
			"T QaQah QbQbT ",
			"+ . J . QbQb+ ",
		],
	},
}

const VANGUARD := {
	"name": "Vanguard", "category": "Allrounder", "size": "L",
	"note": "Allrounder frigate for four: bridge, a front shield, every weapon type, a tractor beam on top and a teleporter. Job: the team's backbone; the tractor holds a fleeing ship so it can't jump, the teleporter puts you aboard. Weakness: slow, and flanks and stern are bare. Runs fully with four aboard: the pilot and three gunners; a 5th can run the control room. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-1,-1,1": "back", "-3,1,-4": "front", "0,1,0": "front", "3,1,-4": "front"},
	"layers": {
		1: [
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . g1+ + . . . v2+ . . ",
			". . . + + + . . . + + . . ",
			". . . + + + . . . + + . . ",
			". . . . . . . . . . . . . ",
			". . . . . . G3+ + . . . . ",
			". . . . . . + + + . . . . ",
			". . . . . . + + + . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . + + . . . . . . ",
			". . . . . + + . . . . . . ",
		],
		0: [
			". . . . TbLp^fLpTb. . . . ",
			". . . . + + # + + . . . . ",
			". . # h h Wt+ + h h # . . ",
			". ~ h h h + + + h h h # . ",
			"D h h R + h Sf+ h @ + h D ",
			"# h h + + h + + h + + h # ",
			"# h m h h h + + 9 h i h # ",
			"# h M + h QcQch h h O h # ",
			"# h + + h QcQch h h + h # ",
			"# h h QaQaQah QbQbQbh h # ",
			"# h h QaQaQah QbQbQbh h # ",
			"TrT T h h j + h h h T T Tl",
			"+ + + . . + + . . . + + + ",
		],
		-1: [
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . w2+ . . . . . . ",
			". . . . . + + . . . . . . ",
			". . . . . + + . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
		],
	},
}

const GLEANER := {
	"name": "Gleaner", "category": "Farming", "size": "S",
	"note": "Starter miner: one mining laser, one collector, two storage, no guns. Job: farm quietly. Weakness: it dies fast to anything that shoots, and it brakes slowly.",
	"layers": {
		0: [
			"& N + J ",
			"/f+ + /r",
			"~ + + # ",
			"# H * # ",
			"= QaQa= ",
			". QaQa. ",
			". QbQb. ",
			". QbQb. ",
		],
	},
}

const PROSPECTOR := {
	"name": "Prospector", "category": "Farming", "size": "M",
	"note": "Solo miner: two mining lasers, a collector, four cargo bays. Its one laser is a gunner seat: bring a second player (or a bot) to fire it; a ship this big scatters pilot guns. Weakness: slow, one gun and no shield.",
	"layers": {
		1: [
			". . . . . . . . . ",
			". . . . L1. . . . ",
			". . . . + . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . + + . ",
			". . . . . . + + . ",
		],
		0: [
			"N + Tb# ^f# TbN + ",
			"+ + + h H h + + + ",
			"+ + h h h h h + + ",
			"~ h h m h i h h # ",
			"TrR + h h B QaQaTl",
			"+ + + h h + QaQa+ ",
			"# h QbQbh h h h # ",
			"T h QbQbh & j + T ",
			"+ . . . . . + + + ",
		],
	},
}

const RECLAIMER := {
	"name": "Reclaimer", "category": "Farming", "size": "L",
	"note": "Salvage barge for three: mining lasers, two collectors, lots of cargo, shields, turrets, two Flak guns against missiles, two Big thrusters and drones that mend it far from home. Weakness: it turns slowly and never sprints with its Big thrusters, and it has only two guns, both on gunners. Runs fully with three aboard: the pilot and two gunners; a 4th can run the control room. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-4,1,-3": "front", "3,1,-3": "front"},
	"layers": {
		1: [
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . g1+ + . . . . w2+ . . ",
			". . + + + . . . . + + . . ",
			". . + + + . . . . + + . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . a . . . . . . . a . . ",
			". . + . . . . . . . + . . ",
			". . . . . . . . . . . . . ",
			". . . . . + + . . . . . . ",
			". . . . . + + . . . . . . ",
			". . . . . . . . . . . . . ",
		],
		0: [
			"N + . . Tb^f^f^fTb. . N + ",
			"+ + # h + h # h + h # + + ",
			"+ + h h h Wt+ + h h h + + ",
			"~ h h h h + + + h h h h # ",
			"Sl+ h R + h m h @ + h Sr+ ",
			"+ + h + + h i h + + h + + ",
			"+ + h h h h h h h h h + + ",
			"# QaQah QbQbh QcQch QdQd# ",
			"# QaQah QbQbh QcQch QdQd# ",
			"# d + h h h M + O h h h # ",
			"# + + h h h + + + h h h # ",
			"Trt + h h j + h h h t + Tl",
			"+ + + . & + + . & . + + + ",
			". + + . . . . . . . + + . ",
		],
	},
}

const GLINT := {
	"name": "Mosquito", "category": "Scouting", "size": "S",
	"note": "The Mosquito, a scout shuttle: the Sparrow plus thrusters above and below the storage (each with a small reverse thruster beside it) and pilot guns above and below the cockpit. Job: insanely fast scouting and harassment. Weakness: no defence, it dies fast, long walks to refuel four thrusters.",
	"layers": {
		1: [
			". . . . ",
			". lp. . ",
			". . Tb. ",
			". = + . ",
		],
		0: [
			". ^f^f. ",
			"lpH * lp",
			"~ QaQaJ ",
			"= QaQa= ",
		],
		-1: [
			". . . . ",
			". lp. . ",
			". . Tb. ",
			". = + . ",
		],
	},
}

const PATHFINDER := {
	"name": "Pathfinder", "category": "Scouting", "size": "S",
	"note": "Scout shuttle: a scanner, two Rapid lasers and four thrusters. Job: find and track the enemy, shoot missiles and bare parts on the way. Weakness: a light hull, it dies fast.",
	"layers": {
		0: [
			". Tb8p^f8pTb. ",
			". + + H + + . ",
			"TrY h h m h Tl",
			"+ R + h QaQa+ ",
			"~ + + h QaQa# ",
			"# h h h h h # ",
			"T T . J . T T ",
			"+ + . . . + + ",
		],
	},
}

const WATCHTOWER := {
	"name": "Watchtower", "category": "Scouting", "size": "L",
	"note": "Crew scout for three: deep scanner and scanner, one huge long-range missile, side shields. Job: sees the fight first. Weakness: light guns up close. Runs fully with three aboard: the pilot and two gunners. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-1,1,-2": "front", "-2,1,2": "left", "2,1,2": "right"},
	"layers": {
		1: [
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . z1+ + . . . . . ",
			". . . . . + + + . . . . . ",
			". . . . . + + + . . . . . ",
			". . . . . + + + . . . . . ",
			". . . . L2. . . L2. . . . ",
			". . . . + . . . + . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . + + . . . . . . ",
			". . . . . + + . . . . . . ",
		],
		0: [
			". . . . TbLp^fLpTb. . . . ",
			". . . . + + # + + . . . . ",
			". . # QbQbWt+ + h h # . . ",
			". ~ h QbQb+ + + h Y h # . ",
			"Sl+ h R + h h Z + + h Sr+ ",
			"+ + h + + h m + + + h + + ",
			"+ + h h h h i + + + h + + ",
			"# h M + QaQaQaQah h O h # ",
			"# h + + QaQaQaQah h + h # ",
			"# h h h QaQaQaQah h h h # ",
			"TrT T h h j + h h h T T Tl",
			"+ + + . . + + . . . + + + ",
		],
	},
}

const SHELL := {
	"name": "Shell", "category": "Defensive", "size": "S",
	"note": "Armoured shuttle: a front shield and armour around the cockpit, one laser. Job: soak hits and block. Weakness: slow, little damage, it dies fast once the armour is gone, and it brakes slowly.",
	"layers": {
		0: [
			"/fLp# /r",
			"# + H # ",
			"~ * h J ",
			"= Sf+ = ",
			". + + . ",
			". + + . ",
			". QaQa. ",
			". QaQa. ",
		],
	},
}

const REDOUBT := {
	"name": "Redoubt", "category": "Defensive", "size": "L",
	"note": "Defensive frigate for a pilot and a gunner: shields front and sides, armour, a cannon turret, a bridge deep behind armour, and drones that mend it. Job: hold a point. Weakness: slow, modest damage, and an open stern. Runs fully with two aboard: the pilot and a gunner. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-1,1,-4": "front"},
	"layers": {
		1: [
			". . . C1+ Sf+ . . ",
			". . . + + + + . . ",
			". . . . . + + . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . + + . . . . ",
			". . . + + . . . . ",
		],
		0: [
			". . TbLp^fLpTb. . ",
			". . + + # + + . . ",
			"~ # h # # # h # # ",
			"Sl+ R + W + m Sr+ ",
			"+ + + + + + i + + ",
			"+ + h h + + h + + ",
			"TrB QaQad + QbQbTl",
			"+ + QaQa+ + QbQb+ ",
			". T h j + h h T . ",
			". + . + + . . + . ",
		],
	},
}

const CITADEL := {
	"name": "Citadel", "category": "Defensive", "size": "L",
	"note": "Fortress for three: two reactors, three shields, heavy armour, cannons on top, a bridge deep inside, a bomb ward, and watch drones against boarders. Job: holds a point nobody can take. Weakness: slow, barely turns, and the stern has no shield: armour alone holds shots off the bridge there. Runs fully with three aboard: the pilot and two gunners; a 4th can run the control room. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-2,1,4": "left", "-5,1,-1": "front", "2,1,4": "right", "3,1,-1": "front"},
	"layers": {
		1: [
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . lp. lp. . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". g1+ + . . . . . g1+ + . ",
			". + + + . . . . . + + + . ",
			". + + + . . . . . + + + . ",
			". . . . # # # . . . . . . ",
			". . . . # # # . . . . . . ",
			". . . . c2. . . c2. . . . ",
			". . . . + . . . + . . . . ",
			". . . . . . . + + . . . . ",
			". . . . . . . + + . . . . ",
		],
		0: [
			". . . # /f^f^f^f/r# . . . ",
			". . Tb# # # # # # # Tb. . ",
			". ~ + h h M + h h h + # . ",
			"D h h @ + + + h h h h h D ",
			"# h h + + # Sf+ h i h h # ",
			"Sl+ h R + # + + h R + Sr+ ",
			"+ + h + + # + + h + + + + ",
			"+ + h h h h h h h h h + + ",
			"# 5 + m Wt+ + h O h i h # ",
			"# + + h + + + h + h h k # ",
			"# h QaQaQaQah h h QbQbh # ",
			"# h QaQaQaQam h h QbQbh # ",
			"TrT T h # # # j + h T T Tl",
			"+ + + . . . . + + . + + + ",
		],
		-1: [
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . # # # # # . . . . ",
			". . . . # # # # # . . . . ",
			". . . . # # # # # . . . . ",
			". . . . # # # # # . . . . ",
			". . . . # # # # # . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
		],
	},
}

const DART := {
	"name": "Dart", "category": "Offensive", "size": "S",
	"note": "Glass cannon shuttle: a cheap cannon and cheap rockets on the cockpit, one ammo storage, two small boosters. Job: hold Shift, burst a weak spot, get away. Weakness: it dies fast, runs dry fast, brakes slowly.",
	"layers": {
		0: [
			"cp^f^fup",
			"+ H * + ",
			"~ QaQaJ ",
			"= QaQa= ",
			". ] ] . ",
		],
	},
}

const LANCER := {
	"name": "Lancer", "category": "Offensive", "size": "M",
	"note": "Strike corvette: a gunner's rocket pods on both flanks, the pilot's two cheap lasers, a front shield, point defence. Job: hit hard from range. Two boosters (Shift in a fight) to back off or close in. Weakness: rockets run dry, thin sides, no medbay (its crew come back at the CLONE COCKPIT). Runs fully with two aboard: the pilot and a gunner. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"layers": {
		0: [
			". . Tblp^flpTb. . ",
			". . + h H h + . . ",
			"K1+ h h h h h K1+ ",
			"+ + h Sf+ h m + + ",
			"~ QbQb+ + h i Qa# ",
			"# QbQb+ + h QaQa# ",
			"TrR + h h h QaQaTl",
			"+ + + h h h QaQa+ ",
			". T ) h h h ) T . ",
			". + + . J . + + . ",
		],
	},
}

const RAVAGER := {
	"name": "Ravager", "category": "Offensive", "size": "L",
	"note": "Offensive frigate for three: two Laser lances on the roof, more guns everywhere, one light front shield. Job: kills frigates. Weakness: thin armour, no side shields, everything points forward. Runs fully with three aboard: the pilot and two gunners; a 4th can run the control room. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-2,1,-3": "front", "-5,1,0": "front", "2,1,-3": "front", "4,1,0": "front"},
	"layers": {
		1: [
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . L1. . . L1. . . . ",
			". . . . + . . . + . . . . ",
			". . . . . . . . . . . . . ",
			". x2+ . . . . . . . x2+ . ",
			". + + . . . . . . . + + . ",
			". + + . . . . . . . + + . ",
			". + + . . . . . . . + + . ",
			". . . . . . . . . . . . . ",
			". . . . . + + . . . . . . ",
			". . . . . + + . . . . . . ",
		],
		0: [
			". . . . . /f^f/r. . . . . ",
			". . Kp+ Tbh # h TbKp+ . . ",
			". ~ + + + Wt+ + + + + # . ",
			"D h h h h + + + h h h h D ",
			"# h m h R + Sf+ M + h i # ",
			"# h h h + + + + + + h h # ",
			"# h O h QaQa+ + QbQbh h # ",
			"# h + h QaQa@ + QbQbh h # ",
			"# h QcQcQaQa+ + QbQbh h # ",
			"# h QcQcQaQah h Qbh h h # ",
			"TrT T h h j + h h h T T Tl",
			"+ + + . . + + . . . + + + ",
		],
	},
}

const NEEDLE := {
	"name": "Needle", "category": "Boarding", "size": "S",
	"note": "One-player boarding capsule: get close, launch the pod, fight inside. Job: deliver you. Weakness: it dies fast, a cheap laser, a bare power core at the back, no storage, and it brakes slowly.",
	"layers": {
		0: [
			". lp. ",
			"/fH /r",
			"~ O J ",
			"= + = ",
			". * . ",
			". ^b. ",
		],
	},
}

const WASP := {
	"name": "Wasp", "category": "Boarding", "size": "M",
	"note": "Boarding chaser corvette: two pods, a docking spike at the bow, pilot lasers, the gunner's laser on top and grapple hook under the bow. Job: hook a fleeing ship so it can't jump, then board it by pod or through the spike. Two boosters (Shift in a fight) run fleeing ships down. Weakness: weak once the pods are gone. Runs fully with two aboard: the pilot and a gunner. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"0,-1,-3": "front", "0,1,-1": "front"},
	"layers": {
		1: [
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . L1. . . . ",
			". . . . + . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . + + . . . . ",
			". . . + + . . . . ",
		],
		0: [
			". . TbLp? LpTb. . ",
			". . + + h + + . . ",
			". O h h h h h O . ",
			"# + h m H i h + # ",
			"TrR + h h h B h Tl",
			"+ + + h QaQa+ h + ",
			"~ h h h QaQah h # ",
			". T ) j + . ) T . ",
			". + + + + . + + . ",
		],
		-1: [
			". . . . . . . . . ",
			". . . . (1. . . . ",
			". . . . + . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
		],
	},
}

const SIEGE_BARGE := {
	"name": "Siege Barge", "category": "Boarding", "size": "L",
	"note": "Boarding carrier for four: four pod bays, a Big teleporter, two medbays. Job: puts a whole team aboard the enemy. Weakness: slow, with weak guns. Runs fully with four aboard: the pilot and two gunners, plus one more anywhere aboard (the control room seat is a good spot). Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-3,1,3": "left", "-5,1,-2": "left", "3,1,3": "right", "4,1,-2": "right"},
	"layers": {
		1: [
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . lp. lp. . . . . ",
			". . . . . . . . . . . . . ",
			". C1+ . . . . . . . C1+ . ",
			". + + . . . . . . . + + . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . . . . . . . . . . . ",
			". . . L2. . . . . L2. . . ",
			". . . + . . . . . + . . . ",
			". . . . . + + . . . . . . ",
			". . . . . + + . . . . . . ",
		],
		0: [
			". . Tb# # /f^f/r# # Tb. . ",
			". ~ + D h h # h h D + # . ",
			"O h h @ + Wt+ + h h h h O ",
			"+ h h + + + + + h h h h + ",
			"# h M + h h i h h M + h # ",
			"# h + + h m h h h + + h # ",
			"O h h h R + 0 h h h h h O ",
			"+ h h h + + h h h h h h + ",
			"Sl+ h QbQbh QaQah h h Sr+ ",
			"+ + h QbQbh QaQah h h + + ",
			"+ + h h h h h h h h h + + ",
			"TrT T h h j + h h h T T Tl",
			"+ + + . . + + . . . + + + ",
		],
	},
}

const BEACON := {
	"name": "Beacon", "category": "Behemoth", "size": "L",
	"note": "Smallest Behemoth: just over the line on size and power. For five: two Deck cannons on the roof, a command deck plus a backup bridge, three reactors, four shields over the front and flanks, an open stern. Weakness: slow, and nothing guards the stern. Runs fully with five aboard: the pilot and four gunners; a 6th can run the control room. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-6,-1,-3": "left", "-6,-1,2": "back", "-6,1,-4": "front", "-8,1,1": "front", "3,1,-4": "front", "5,-1,-3": "right", "5,-1,2": "back", "7,1,1": "front"},
	"layers": {
		1: [
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . n1+ + + . . . . . n1+ + + . . ",
			". . + + + + . . . . . + + + + . . ",
			". . + + + + . . . . . + + + + . . ",
			". . + + + + . # # # . + + + + . . ",
			". . . . . . . # D # . . . . . . . ",
			"v2+ . . . . . # # # . . . . . v2+ ",
			"+ + . . . . . . . . . . . . . + + ",
			"+ + . . . . . . . . . . . . . + + ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . + + . . . . . . . . ",
			". . . . . . . + + . . . . . . . . ",
		],
		0: [
			". . . . . . . . . . . . . . . . . ",
			". . . . /fTbLp# # # LpTb/r. . . . ",
			". . . # # + + h # h + + # # . . . ",
			"# D QbQbSf+ X + + + Sf+ QcQch D # ",
			"# h QbQb+ + + + + + + + QcQch h # ",
			"~ h QbQb+ + + + + + + + @ + h h # ",
			"# h QbQbh h + + + + h h + + h h # ",
			"Sl+ QbQbR + h h h h h R + h h Sr+ ",
			"+ + QbQb+ + h W + h h + + h h + + ",
			"+ + h h h h h + + h h h h h h + + ",
			"# h O h h h h + + h R + h h h h # ",
			"# h + h M + h h h h + + h h h m # ",
			"# h h h + + h QaQaQaQaQaQah h i # ",
			"# D h h h h h QaQaQaQaQaQah h D # ",
			"TrT T h T T h j + h h T T h T T Tl",
			"+ + + . + + . + + . . + + . + + + ",
		],
		-1: [
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . w3+ . . . . . . . . . w3+ . . ",
			". . + + . . . . . . . . . + + . . ",
			". . + + . . . # # # . . . + + . . ",
			". . . . . . . # D # . . . . . . . ",
			". . . . . . . # # # . . . . . . . ",
			". . C4+ . . . . . . . . . C4+ . . ",
			". . + + . . . . . . . . . + + . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . ",
		],
	},
}

const LIGHTHOUSE := {
	"name": "Lighthouse", "category": "Behemoth", "size": "L",
	"note": "The biggest ship of all (value about 12,000) for five: command deck, backup bridge, big reactors, four small shields plus four big ones on the upper deck, a rocket battery at the bow, a cannon broadside, a big jump drive. Weakness: slow, and turns slower than any other ship, so get behind it. Runs fully with five aboard: the pilot and three gunners, plus one more anywhere aboard (the control room seat is a good spot). Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-7,-1,-3": "left", "-7,1,-13": "front", "-7,1,-5": "left", "5,1,-5": "right", "6,1,-13": "front", "7,-1,-3": "right"},
	"layers": {
		1: [
			". . . . . . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . . . . . ",
			". . . v1+ # sf+ + # # # sf+ + # v1+ . . . ",
			". . . + + h + + + h h h + + + h + + . . . ",
			". . . + + h + + + h h h + + + h + + . . . ",
			". . . # h h + + + h h h + + + h h # . . . ",
			". . . # h h + + + h h h + + + h h # . . . ",
			". . . # h h + + + h h h + + + h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . g3+ + h h h h h h h h h g3+ + . . . ",
			". . . + + + h h h h h h h h h + + + . . . ",
			". . . + + + h h h h h h h h h + + + . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . D h h h h h h h h h h h h h D . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . sl+ + h h h h h h h h h sr+ + . . . ",
			". . . + + + h h h h h h h h h + + + . . . ",
			". . . + + + h h h + + h h h h + + + . . . ",
			". . . + + + h h h + + h h h h + + + . . . ",
			". . . + + + h h h h h h h h h + + + . . . ",
			". . . + + + h h h h h h h h h + + + . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # # h h h h h h h h h h h # # . . . ",
			". . . . . T T T T T T T T T T T . . . . . ",
			". . . . . + + + + + + + + + + + . . . . . ",
			". . . . . . . . . . . . . . . . . . . . . ",
		],
		0: [
			". . . . . . . . . ^f. ^f. . . . . . . . . ",
			". # # # # Tb# # Lp# # # Lp# # Tb# # # # . ",
			". # h h h + h h + h h h + h h + h h h # . ",
			"Trh h h h h h h h h h h h h h h h h h h Tl",
			"+ h h h h h h h h h h h h h h h h h h h + ",
			". # h h h h h h h h h h h $ + + h h h # . ",
			". # h h M + h h h h h h h + + + h h h # . ",
			". # h h + + h h h h h h h + + + h h h # . ",
			". ~ h h h h h h h h h h h h h h h h h # . ",
			". # h h h h h h X + + + h h h h h h h # . ",
			". # Sl+ h i h h + + + + h h h h h Sr+ # . ",
			". # + + h h h h + + + + h h h h h + + # . ",
			". # + + h h h h + + + + h h h h h + + # . ",
			". # h h h h h h h h h h h h h i h h h # . ",
			". D h h h h h h h h h h h h h h h h h D . ",
			". # h h h h h m h h h h h h h h h h h # . ",
			". # h h h r + + h h h h h r + + h h h # . ",
			". # h h h + + + h h h h h + + + h h h # . ",
			". # h h h + + + h h h h h + + + h h h # . ",
			". # h h h h h h h h h h h h h h h h h # . ",
			". # h h h h h h h j + h h h h M + h h # . ",
			". # h h h h h h h + + h h h h + + h h # . ",
			". # QaQah h h h h h h h h h h h h QbQb# . ",
			". # QaQah h h h h h h h h h h h h QbQb# . ",
			". # QaQah h h h h W + h h h h h h QbQb# . ",
			". # QaQah h h h h + + h h m h h h QbQb# . ",
			". # QaQah h h h h + + h h h h h h QbQb# . ",
			". # QaQah h h h h h h h h h h h h QbQb# . ",
			"Trh h h h h h h h h h h h h h h h h h h Tl",
			"+ h h h h R + h h h h h h h R + h h h h + ",
			". # h h h + + h h h i h h h + + h h h # . ",
			". # h h h h h h h h h h h h h h h h h # . ",
			". . T T T T T T T T T T T T T T T T T . . ",
			". . + + + + + + + + + + + + + + + + + . . ",
		],
		-1: [
			". . . . . . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . . . . . ",
			". . . . . . . . . . . . . . . . . . . . . ",
			". . . # # # # # # # # # # # # # # # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # f h h h h h h h h h h h f # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . L2h h h h h h h h h h h h h L2. . . ",
			". . . + h h h h h h h h h h h h h + . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h y h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h f h h h h h h h h h f h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h QcQch h h h QdQdh h h # . . . ",
			". . . # h h QcQch h h h QdQdh h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # h h h h h h h h h h h h h # . . . ",
			". . . # # h h h h h h h h h h h # # . . . ",
			". . . . . T T T T T T T T T T T . . . . . ",
			". . . . . + + + + + + + + + + + . . . . . ",
			". . . . . . . . . . . . . . . . . . . . . ",
		],
	},
}

const MALLET := {
	"name": "Mallet", "category": "Offensive", "size": "M",
	"note": "Gun corvette: two pilot cannons and a rocket. Job: hit hard in the first pass. No medbay on purpose: a CLONE COCKPIT. Weakness: no shield, and its crew come back slowly.",
	"layers": {
		1: [
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . . . . . . ",
			". . . # # . . . ",
			". . . # # . . . ",
			". . . # # . . . ",
			". . . . . . . . ",
		],
		0: [
			"TbCp+ Kp+ Cp+ Tb",
			"+ + + + + + + + ",
			"# h h m h h ~ # ",
			"TrR + h h QaQaTl",
			"+ + + # i QaQa+ ",
			"# QbQbH h QcQc# ",
			"T QbQbh h QcQcT ",
			"+ . . J . . . + ",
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
## Ships that wait for a part kept back (vision 23 Dec): DesignLib.group adds
## them once every part of theirs can be built.
## A group's fourth ship and up stand here too: the three above are the sizes
## S, M and L the bot teams buy by.
const JOINS_LATER := {"Allrounder": ["Ward Ranger", "Tug", "Stun Ranger"], "Offensive": ["Mallet", "Halberdier", "Prism", "Ionizer", "Firestarter", "Hive", "Minelayer", "Hacker"], "Scouting": ["Shade"], "Farming": ["Thresher"], "Boarding": ["Bomber", "Sawfish"]}


# --- Workstream D test ships (new weapons and systems) ---------------------------
# Letters: I ion, E EMP, U stun EMP, | Halberd, e emitter, q prism, A aperture, G tractor,
# F fire bombs, b breach bombs, P hacking probes, p probes II, ! charge, V ram spike, J jump drive,
# j jump drive L, k bomb ward, d repair drones.

const IONIZER := {
	"name": "Ionizer", "category": "Offensive", "size": "M",
	"note": "Shield-breaker corvette: a gunner's ion pulser and heavy laser on top, the pilot's EMP and one Laser S below. Job: take the shields down, then burn through. A small medbay. Weakness: slow to kill, and only its front is shielded. Runs fully with two aboard: the pilot and a gunner. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . I1. . . . ",
			". . . . . . . ",
			". . . w1+ . . ",
			". . . + + . . ",
			". . . + + . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
		0: [
			". . Lp^fEp. . ",
			". Tb+ H h Tb. ",
			". + h h h + . ",
			"TrR + h Sf+ Tl",
			"+ + + h + + + ",
			"~ QaQah + + i ",
			"h QaQah Bt+ m ",
			"T . . J . . T ",
			"+ . . . . . + ",
		],
	},
}

const STUN_RANGER := {
	"name": "Stun Ranger", "category": "Allrounder", "size": "M",
	"note": "Ranger with a stun EMP and fire bombs for the pilot, a cannon turret for the gunner. Job: switch a ship off, then burn it. Weakness: no shield, and point defence stops both special weapons. Runs fully with two aboard: the pilot and a gunner.",
	"facings": {"0,1,-1": "front"},
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . C1+ . . ",
			". . . + + . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
		0: [
			". . Up^fFp. . ",
			". Tbh H h Tb. ",
			". + h h h + . ",
			"TrR + h @ + Tl",
			"+ + + h + + + ",
			"~ h h h Bt+ # ",
			"# QaQah m i # ",
			"T QaQah QbQbT ",
			"+ . J . QbQb+ ",
		],
	},
}

const WARD_RANGER := {
	"name": "Ward Ranger", "category": "Allrounder", "size": "M",
	"note": "Ranger with a bomb ward in place of one laser. Job: fly where fire and breach bombs rain. Weakness: no shield, and only one pilot laser. Runs fully with two aboard: the pilot and a gunner.",
	"facings": {"0,1,-1": "front"},
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . C1+ . . ",
			". . . + + . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
		0: [
			". . Lp^fkp. . ",
			". Tb+ H h Tb. ",
			". + h h h + . ",
			"TrR + h @ + Tl",
			"+ + + h + + + ",
			"~ h h h Bt+ # ",
			"# QaQah m i # ",
			"T QaQah QbQbT ",
			"+ . J . QbQb+ ",
		],
	},
}

const HALBERDIER := {
	"name": "Halberdier", "category": "Offensive", "size": "M",
	"note": "Beam corvette: the gunner's Halberd cuts a line across several rooms at once, the pilot has one laser. Job: open up a ship whose shield is down. Weakness: one shield layer halves the cut, two stop it. Runs fully with two aboard: the pilot and a gunner. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"layers": {
		0: [
			". . |1^fLp. . ",
			". Tb+ H + Tb. ",
			". + + h h + . ",
			"TrR + h @ + Tl",
			"+ + + h + + + ",
			"~ h h h Bt+ # ",
			"# QaQah m i # ",
			"T QaQah h h T ",
			"+ . J . . . + ",
		],
	},
}

const PRISM := {
	"name": "Prism", "category": "Offensive", "size": "S",
	"note": "Beam array ship: 2 emitters and 2 prisms feed one muzzle, 80 damage a second for 10 s. Job: burn through one spot. Weakness: shoot the muzzle, or any piece while it glows, and the whole array blows up. Runs fully with two aboard: the pilot and a gunner.",
	"layers": {
		0: [
			". . # A1# . . ",
			". Tb# q # Tb. ",
			". + e q e + . ",
			". # h h h # . ",
			"TrR + H @ + Tl",
			"+ + + h + + + ",
			"~ h h h Bt+ # ",
			"# QaQah m i # ",
			"T QaQah h h T ",
			"+ . J . . . + ",
		],
	},
}

const TUG := {
	"name": "Tug", "category": "Allrounder", "size": "S",
	"note": "Tractor tug: a 3x3 tractor beam and no guns. The gunner grabs ships or small rocks within 300 m and pulls them in (Q pushes). Job: hold a fleeing ship for your friends. Weakness: it can't shoot, and it brakes slowly and dies fast. Runs fully with two aboard: the pilot and a gunner.",
	"layers": {
		0: [
			". G1+ + . ",
			". + + + . ",
			". + + + . ",
			"~ h H h # ",
			"# R + B # ",
			"# + + + # ",
			"= T J T = ",
			". + . + . ",
		],
	},
}

const BOMBER := {
	"name": "Bomber", "category": "Boarding", "size": "S",
	"note": "One blow. If it misses, go back to a dock. Ram ship: three spikes at the bow, an explosive charge on each side of them and two more on the flanks behind, a front shield to get there and one small laser for the pilot. Job: ram the target, touch it with your bow or a flank and set the charges off to tear a hole where you touch it. Weakness: a shot at a charge sets it off and opens its own bow, and it only flies forward: it hardly brakes or sidesteps.",
	"layers": {
		1: [
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . lp. . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
		0: [
			"! V V V ! ",
			"# h h h # ",
			"! h h h ! ",
			"# h H h # ",
			"# R + h ~ ",
			"# + + h # ",
			"# Sf+ h J ",
			"h + + h h ",
			"h + + h h ",
			"T T T T T ",
			"+ + + + + ",
		],
	},
}

const FIRESTARTER := {
	"name": "Firestarter", "category": "Offensive", "size": "M",
	"note": "Throws from close. Thin skin. Bomb corvette: a front shield, two fire bomb launchers, a breach bomb launcher and one small laser on the roof. Job: set rooms on fire straight through shields, then finish the burning ship with the laser. Weakness: point defence and bomb wards stop its slow bombs, one laser does little alone, and it brakes slowly.",
	"layers": {
		1: [
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . Lp. . ",
			". . + . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
		0: [
			". FpbpFp. ",
			"# h h h # ",
			"TrR + h Tl",
			"+ + + h + ",
			"# Sf+ h ~ ",
			"# + + h # ",
			"# + + h # ",
			"# Bt+ h # ",
			"# h H h # ",
			"# QaQah # ",
			"= QaQaJ = ",
			". T . T . ",
			". + . + . ",
		],
	},
}

const HACKER := {
	"name": "Hacker", "category": "Offensive", "size": "M",
	"note": "Hacking corvette: a probe launcher on a tower switches off the system you choose until the enemy crew tears it off, three lasers finish the job, a front shield buys the time. Job: make a bigger ship helpless. Flying alone, get up and fetch batteries while the enemy is hacked: a pilot who stays seated runs dry. Weakness: light guns, nothing guards its flanks and stern, and it brakes slowly.",
	"layers": {
		2: [
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . Pp. . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
		1: [
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". Lp. . . ",
			". + h . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
			". . . . . ",
		],
		0: [
			". Lp# Lp. ",
			"# + # + # ",
			"# R + h # ",
			"# + + h ~ ",
			"# Sf+ h # ",
			"# + + h # ",
			"# + + h # ",
			"# Bt+ h # ",
			"# h H h # ",
			"# QaQah # ",
			"= QaQaJ = ",
			". T . T . ",
			". + . + . ",
		],
	},
}

## Order shown in menus: by category, then the Behemoth and test ships.
## Stand-in home base for economy matches until the galaxy thread's Outpost
## lands: a ship without thrusters. Q cargo, f refinery, o dock, y shipyard.
## Cargo is split into six storage rooms (Qa..Qf): one kind per room (G Q6).
const OUTPOST := {
	"name": "Outpost", "category": "Base", "size": "L",
	"note": "Home base (stand-in): cargo bays, three refineries, two docks, a shipyard, a medbay. Weakness: it can't move.",
	"layers": {
		0: [
			". QaQaQbQbQcQcQdQd. ",
			"~ QaQaQbQbQcQcQdQd# ",
			"# f o h y f o f h # ",
			"# h h Wt+ + h h m # ",
			"# h h + + + h h i # ",
			"# h h R + h h M + # ",
			"# h h + + h h + + # ",
			"# QeQeQfQfQiQiQhQh# ",
			". QeQeQfQfQiQiQhQh. ",
		],
	},
}

const ANVIL := {
	"name": "Anvil", "category": "Test", "size": "L",
	"note": "Big-part test ship: big reactor, big shield, big thrusters. Weakness: four small lasers are all it shoots with, and no storage. Runs fully with two aboard: the pilot and a gunner. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"-4,1,-3": "front", "4,1,-3": "front"},
	"layers": {
		1: [
			". . . . . . . . . ",
			". . . . . . . . . ",
			"L1. . . . . . . L1",
			"+ . . . . . . . + ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . + + . . . . ",
			". . . + + . . . . ",
		],
		0: [
			". . TbLp^fLpTb. . ",
			". . + + H + + . . ",
			"~ h h h h h h h h ",
			"sl+ + r + + h B h ",
			"+ + + + + + h + h ",
			"+ + + + + + h m # ",
			"+ + + h h h h i # ",
			"+ + + h h h h h # ",
			"+ + + h h h h h # ",
			"Trt + h h h t + Tl",
			"+ + + j + . + + + ",
			". + + + + . + + . ",
		],
	},
}

const HIVE := {
	"name": "Hive", "category": "Offensive", "size": "M",
	"note": "Drone carrier for two: two fighting bays and a guard bay at the stern, lasers for the pilot and one for the gunner. Job: stay behind a rock and send drones at a ship up to 600 m away. Weakness: point defence shoots its drones down, and little is left without them. Somebody has to bring a bay its battery. Runs fully with two aboard: the pilot and a gunner. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"layers": {
		1: [
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . l1. . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
			". . . . . . . . . ",
		],
		0: [
			". . TbLp^fLpTb. . ",
			". . + + # + + . . ",
			". # h h # h h # . ",
			"~ h h h # h h h # ",
			"TrR + h # m h B Tl",
			"+ + + h H h i + + ",
			"# QbQbh h h QaQa# ",
			"# QbQbh h h QaQa# ",
			"T 7 + 6 + h 7 + T ",
			"+ + + + + J + + + ",
		],
	},
}

const MINELAYER := {
	"name": "Minelayer", "category": "Offensive", "size": "M",
	"note": "Mine corvette for one. It guards a place, it does not hunt. Job: lay mines where others must pass, each one stays behind you; whoever flies into it loses a room. Six stay out at most. Two racks behind the stern on a forked tail, two lasers and a cheap one in front, a shield at the bow. Weakness: light guns, nothing shields its stern, and a pilot who sees the mines flies round them or shoots them.",
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . lp. . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
		0: [
			". . Lp# Lp. . ",
			". Tb+ # + Tb. ",
			". + h h h + . ",
			"Trh J H Sf+ Tl",
			"+ h R + + + + ",
			"~ h + + + + # ",
			"# QaQah Bt+ # ",
			"# QaQah h i # ",
			"# h m h h h # ",
			"T h T # T h T ",
			"+ h + . + h + ",
			". , . . . , . ",
			". + . . . + . ",
		],
	},
}

const SHADE := {
	"name": "Shade", "category": "Scouting", "size": "M",
	"note": "Scout corvette for two that can hide: a cloak on the roof with five lamped blades, a scanner, a jump drive, the pilot's lasers and a gunner's cannon on top. Job: look at them, cloak, and jump away while hidden. Cloak before they shoot, about 1000 m from a frigate: under fire it rarely closes. Weakness: no shield, and a hit on the hull stops the cloak. Runs fully with two aboard: the pilot and a gunner. Flown alone, part of it stays off: each crew member aboard adds Command Points.",
	"facings": {"0,1,-1": "front"},
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . C1+ . . ",
			". . # + + . . ",
			". # [ + # . . ",
			". # + + # . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
		0: [
			". . Lp^fLp. . ",
			". Tb+ Y + Tb. ",
			". + # h # + . ",
			"# h h H h h # ",
			"Trh J h h h Tl",
			"+ h R + QbQb+ ",
			"~ h + + QbQb# ",
			"# QaQah B m # ",
			"T QaQah + i T ",
			"+ . . # . . + ",
		],
	},
}

const THRESHER := {
	"name": "Thresher", "category": "Farming", "size": "M",
	"note": "Salvage corvette for two: a grinder at the bow with a grapple hook beside it, two lasers for the pilot, a cannon on top and storage for what it grinds. Job: after a fight, hold the bow against a wreck and it runs into your hold, three times as fast as a Mining laser. Somebody floating outside can be hooked and pulled in: a lucky catch, no plan. Weakness: no shield, and the grinder does nothing to a ship that is whole.",
	"facings": {"0,1,-1": "front"},
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . Lp. . . . ",
			". . + C1+ . . ",
			". . . + + . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
		],
		0: [
			". . (p} Lp. . ",
			". Tb+ + + Tb. ",
			". + # h # + . ",
			"# h h H h h # ",
			"Trh J h h h Tl",
			"+ h R + QbQb+ ",
			"~ h + + QbQb# ",
			"# QaQah B m # ",
			"T QaQah + i T ",
			"+ . . # . . + ",
		],
	},
}

const SAWFISH := {
	"name": "Sawfish", "category": "Boarding", "size": "M",
	"note": "Saw corvette for one: a saw arm on the bow, a grapple beside it, armour and a shield behind, two lasers for the way in. Job: grapple a slow ship, hold the saw key to reel it in and eat through it, shield and armour and all. Weakness: the saw reaches 6 m and no farther, so a ship that boosts away or shoots the arm off has won. Only its bow is shielded.",
	"layers": {
		1: [
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . Lp. . . ",
			". . . + . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". . . . . . . ",
			". T . . . T . ",
			". + . . . + . ",
		],
		0: [
			". . . < . . . ",
			"Tb( # + # LpTb",
			"+ + # h # + + ",
			"# h # h # h # ",
			"# h h h h h # ",
			"TrR + h Sf+ Tl",
			"+ + + h + + + ",
			"~ h H h + + # ",
			"# QaQah Bt+ # ",
			"# QaQah m i # ",
			"T T h h h T T ",
			"+ + ] J ] + + ",
		],
	},
}

## Loadable by name for our tests, in no list a player sees.
const NOT_LISTED := ["Anvil"]
const ORDER := ["Sparrow", "Frame M", "Frame L", "Wayfarer", "Ranger", "Vanguard", "Gleaner", "Prospector", "Reclaimer", "Mosquito", "Pathfinder", "Watchtower", "Shell", "Redoubt", "Citadel", "Dart", "Lancer", "Ravager", "Hive", "Needle", "Wasp", "Siege Barge", "Beacon", "Lighthouse", "Mallet",
	"Ionizer", "Stun Ranger", "Ward Ranger", "Halberdier", "Prism", "Tug", "Bomber", "Firestarter", "Hacker", "Minelayer", "Sawfish", "Shade", "Thresher", "Outpost", "Anvil"]
const ALL := {"Sparrow": FRAME_S, "Frame M": FRAME_M, "Frame L": FRAME_L, "Wayfarer": WAYFARER, "Ranger": RANGER, "Vanguard": VANGUARD, "Gleaner": GLEANER, "Prospector": PROSPECTOR, "Reclaimer": RECLAIMER, "Mosquito": GLINT, "Pathfinder": PATHFINDER, "Watchtower": WATCHTOWER, "Shell": SHELL, "Redoubt": REDOUBT, "Citadel": CITADEL, "Dart": DART, "Lancer": LANCER, "Ravager": RAVAGER, "Hive": HIVE, "Needle": NEEDLE, "Wasp": WASP, "Siege Barge": SIEGE_BARGE, "Beacon": BEACON, "Lighthouse": LIGHTHOUSE, "Mallet": MALLET,
	"Ionizer": IONIZER, "Stun Ranger": STUN_RANGER, "Ward Ranger": WARD_RANGER, "Halberdier": HALBERDIER, "Prism": PRISM, "Tug": TUG, "Bomber": BOMBER,
	"Firestarter": FIRESTARTER, "Hacker": HACKER, "Minelayer": MINELAYER, "Sawfish": SAWFISH, "Shade": SHADE, "Thresher": THRESHER, "Outpost": OUTPOST, "Anvil": ANVIL}
