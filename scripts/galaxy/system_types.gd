class_name SystemTypes
## Every kind of solar system the galaxy can roll, as data (thread "Fill the
## galaxy with varied systems", G's feedback 06-08, 2026-12-10). Spec:
## /mnt/project-files/light-chasers/specs/galaxy-variety.md
##
## Every entry changes play, not only the sky (G: "make all of them gameplay
## relevant"), and carries a TL;DR of very few words plus a longer text for
## the Shift tooltip (League-style). The tooltip numbers are made from the
## same values the generator uses, so the card never lies.
##
## Fields
##   name, tldr, desc      what the player reads
##   group                 "gentle" | "odd" | "hostile" | "extreme" (tooltip
##                         badge). Extreme systems are nearly uninhabitable and
##                         never sit on the only route between other systems
##                         (G 2026-12-10); they hold rare, valuable matter.
##   real                  what it is in real astrophysics (G: names must be
##                         real, or the most plausible real/theoretical thing)
##   weight                roll weight for neutral systems (0 = never rolled)
##   home                  allowed as the shared home type
##   mood                  WorldArt mood key for sky and light
##   star, light           star colour, light energy
##   body                  {r, kill, heat, dps, harvest {item: per s}, kind, g}
##                         g: surface gravity m/s^2 (G: every big body pulls)
##                         r: body radius m (0 = no body); kill: radius where a
##                         ship dies at once; heat: outer edge of the heat band;
##                         dps: heat damage per second at the inner edge.
##                         kind "star" | "gas" (diveable, no instant kill) |
##                         "hole" | "white_hole" | "none"
##   pockets [a, b]        asteroid pockets
##   mats {m: weight}      what the pockets hold
##   rocks {kind: weight}  extra asteroid kinds mixed in (see ROCK_KINDS)
##   planets [a, b], pkinds {kind: weight}
##   features {kind: [min, max]}   see FEATURES
##   effects []            system-wide rules (Phenomena handles them)
##   traders               chance of an Exchange (0..1); haulers per Exchange
##   pirates               nest weight (0 none .. 2 many), also roaming bias
##   sensor                sensor range multiplier (1 = normal)

const T := {
	# --- Gentle --------------------------------------------------------------
	"common": {"name": "Yellow star", "group": "gentle", "real": "a G-type main-sequence star like the Sun", "weight": 26, "home": true, "mood": "common",
		"tldr": "Steady, safe mining",
		"desc": "A calm yellow sun. Its corona kills at once and its heat band burns, but the rest of the system is quiet: steady fields, a few worlds, normal traffic. Some have an Earth-like ocean world with life: Biomass reefs drift around it.",
		"star": Color("fff4e0"), "light": 1.1,
		"body": {"r": 900.0, "kill": 1.15, "heat": 2.5, "dps": 60.0, "harvest": {"volatiles_ore": 0.5}, "kind": "star"},
		"pockets": [22, 32], "mats": {"ferrite": 6, "volatiles": 3, "biomass": 1},
		"rocks": {"plain": 2, "iron": 3, "carbon": 2, "ice": 1},
		"planets": [2, 4], "pkinds": {"rock": 3, "gas": 2, "ice": 1, "ocean": 1},
		"features": {"dust": [0, 1], "nebula_emission": [0, 1], "comet": [0, 1]},
		"effects": [], "traders": 0.7, "haulers": 2, "pirates": 0.6},
	"rich": {"name": "Orange dwarf", "group": "gentle", "real": "a K-type star with a metal-rich debris disc", "weight": 18, "home": true, "mood": "rich",
		"tldr": "Many ore fields in a crowded belt",
		"desc": "An orange star with many ore fields, some of them rich. Big ships crawl through its crowded belt; pirates come for the ore.",
		"star": Color("ffe58a"), "light": 1.15,
		"body": {"r": 1000.0, "kill": 1.15, "heat": 2.4, "dps": 55.0, "harvest": {"volatiles_ore": 0.5}, "kind": "star"},
		"pockets": [26, 36], "mats": {"ferrite": 6, "lumen": 4, "volatiles": 1},
		"rocks": {"plain": 1, "iron": 4, "veined": 3, "crystal": 2},
		"planets": [2, 3], "pkinds": {"rock": 3, "lava": 1, "gas": 2},
		"features": {"dust": [1, 2]},
		"effects": [], "traders": 0.6, "haulers": 2, "pirates": 1.2},
	"brown_dwarf": {"name": "Brown dwarf", "group": "gentle", "real": "a failed star too light to fuse hydrogen (e.g. Luhman 16)", "weight": 9, "home": true, "mood": "derelict",
		"tldr": "Charged belt fills batteries",
		"desc": "A star that never lit. No corona to fear: its centre is a huge gas ball you can dive into. Drag grows with depth, then the crush tears the hull. Skim its upper layers with collectors for Volatiles. A belt of charged gas rings it: it fills batteries and drains shields. Dim light.",
		"star": Color("b0603c"), "light": 0.55,
		"body": {"r": 3200.0, "kill": 0.0, "heat": 0.0, "dps": 0.0, "harvest": {"volatiles_ore": 0.9}, "kind": "gas", "g": 6.0},
		"pockets": [18, 26], "mats": {"volatiles": 5, "ferrite": 4},
		"rocks": {"plain": 2, "carbon": 3, "iron": 2},
		"planets": [1, 3], "pkinds": {"rock": 2, "ice": 2},
		"features": {"dust": [0, 1]},
		"effects": [], "traders": 0.4, "haulers": 1, "pirates": 0.5},
	"red_giant": {"name": "Red giant", "group": "gentle", "real": "a dying sun-like star swollen to giant size (e.g. Aldebaran)", "weight": 10, "home": true, "mood": "shattered",
		"tldr": "Huge mild sun, easiest skimming",
		"desc": "A bloated, dying star. The body is enormous but its heat band is the mildest anywhere: the least hard place to harvest a sun (still needs shields, power and fire crews). The soot it has shed stands round it in a broken shell: slow and harmless, and it hides whoever is in it. Sensors reach a third less far everywhere.",
		"star": Color("ff9a60"), "light": 1.0,
		"body": {"r": 5000.0, "kill": 1.1, "heat": 1.9, "dps": 30.0, "harvest": {"volatiles_ore": 0.8, "ferrite_ore": 0.3}, "kind": "star", "g": 2.5},
		"pockets": [20, 28], "mats": {"volatiles": 5, "lumen": 3, "ferrite": 3},
		"rocks": {"plain": 2, "carbon": 2, "iron": 2},
		"planets": [1, 3], "pkinds": {"lava": 2, "rock": 2, "gas": 1},
		"features": {"dust": [1, 2]},
		"effects": [], "sensor": 0.67, "traders": 0.6, "haulers": 2, "pirates": 0.8},
	"binary": {"name": "Binary star", "group": "gentle", "real": "two stars orbiting each other (e.g. Alpha Centauri A and B)", "weight": 8, "home": false, "mood": "rich",
		"tldr": "Two suns in a ring of dust",
		"desc": "Two stars circle each other inside a wide ring of dust. Cruise crawls in it and grit wears you down; every jump point has an opening beside it, and two more openings turn with the stars. Both coronas kill and their heat bands sweep around as they orbit; between them the heat overlaps into a deadly bridge. Trojan asteroids gather in the calm Lagrange points and hold rich fields.",
		"star": Color("ffe8b0"), "light": 1.25,
		"body": {"r": 650.0, "kill": 1.15, "heat": 2.4, "dps": 60.0, "harvest": {"volatiles_ore": 0.5}, "kind": "star", "binary": 1800.0},
		"pockets": [20, 28], "mats": {"ferrite": 5, "lumen": 3, "exotics": 1},
		"rocks": {"plain": 1, "iron": 3, "veined": 2, "crystal": 2, "geode": 1},
		"planets": [1, 3], "pkinds": {"rock": 2, "lava": 2, "gas": 1},
		"features": {"lagrange": [2, 2]},
		"effects": [], "traders": 0.6, "haulers": 2, "pirates": 1.0},

	# --- Odd ----------------------------------------------------------------
	"dwarf": {"name": "White dwarf", "group": "odd", "real": "the cooling rest of a sun-like star (e.g. Sirius B)", "weight": 8, "home": false, "mood": "white_dwarf",
		"tldr": "A torn planet, full of ore",
		"desc": "A tiny white-hot cinder. A planet came too near and was torn apart: its debris, half way round the star, holds the ore and slows cruise; the other half is open. The light is weak and space is cold: thrusters push 20 % less.",
		"star": Color("cfe6ff"), "light": 0.35,
		"body": {"r": 140.0, "kill": 2.5, "heat": 9.0, "dps": 70.0, "harvest": {"volatiles_ore": 0.3, "ferrite_ore": 0.3}, "kind": "star", "g": 40.0},
		"pockets": [12, 18], "mats": {"lumen": 5, "ferrite": 2},
		"rocks": {"plain": 2, "crystal": 4, "ice": 2},
		"planets": [1, 2], "pkinds": {"ice": 3, "rock": 1},
		"features": {}, "effects": ["cold"], "traders": 0.4, "haulers": 1, "pirates": 0.6},
	"nebula": {"name": "Stellar nursery", "group": "odd", "real": "a T Tauri protostar inside its birth cloud (e.g. the Orion Nebula)", "weight": 10, "home": false, "mood": "nebula",
		"tldr": "Blind fights, rich gas",
		"desc": "A newborn star still wrapped in the cloud it formed from. Sensors reach 400 m anywhere in the system, so every fight is a knife fight. Gas clouds everywhere; the young star's accretion outbursts (FU Orionis events) now and then heat a cloud until it flares and sets ships inside it on fire.",
		"star": Color("c08a40"), "light": 0.6,
		"body": {"r": 700.0, "kill": 1.2, "heat": 2.0, "dps": 40.0, "harvest": {"volatiles_ore": 0.7}, "kind": "star"},
		"pockets": [16, 24], "mats": {"volatiles": 6, "ferrite": 3, "lumen": 1},
		"rocks": {"plain": 2, "carbon": 3, "ice": 3},
		"planets": [0, 1], "pkinds": {"gas": 1},
		"features": {"nebula_emission": [2, 3], "gas_flash": [1, 1], "ion_storm": [0, 1]},
		"effects": ["nebula"], "sensor": 0.13, "traders": 0.3, "haulers": 1, "pirates": 1.4},
	"rogue": {"name": "Starless void", "group": "odd", "real": "interstellar space with rogue planets that were flung out of their systems", "weight": 6, "home": false, "mood": "derelict",
		"tldr": "Cruise is seen by all, slow only from close by",
		"desc": "No star at all, only rogue planets drifting between the stars. Space is black, and an engine at speed is the only light in it: a cruising ship is seen by everyone in the system, a slow one by nobody beyond 300 m. A shot gives you away for 5 s. Very little ore, but old wrecks to strip. Pirates love it here.",
		"star": Color("40485a"), "light": 0.12,
		"body": {"r": 0.0, "kill": 0.0, "heat": 0.0, "dps": 0.0, "harvest": {}, "kind": "none"},
		"pockets": [8, 12], "mats": {"ferrite": 4, "exotics": 1},
		"rocks": {"plain": 5, "iron": 2, "geode": 1},
		"planets": [1, 2], "pkinds": {"ice": 2, "rock": 1},
		"features": {"derelict": [2, 4], "dark_knot": [0, 1]},
		"effects": ["dark"], "sensor": 0.5, "traders": 0.0, "haulers": 0, "pirates": 1.8},
	# --- Hostile ------------------------------------------------------------
	"blue_giant": {"name": "Blue giant", "group": "hostile", "real": "a hot O/B-type giant (e.g. Rigel)", "weight": 6, "home": false, "mood": "pulsar",
		"tldr": "Scorching, deadly, richest sun",
		"desc": "A huge blue-white star. Its corona and heat band reach far and burn hard. Radiation reaches wide round it: it drains shields, then hurts crew. Harvesting it pays the most of any star, if you survive the setup.",
		"star": Color("bcd4ff"), "light": 1.6,
		"body": {"r": 3500.0, "kill": 1.2, "heat": 3.3, "dps": 140.0, "harvest": {"volatiles_ore": 1.2, "ferrite_ore": 0.6}, "kind": "star", "g": 11.0},
		"pockets": [14, 20], "mats": {"lumen": 5, "ferrite": 3, "exotics": 1},
		"rocks": {"plain": 1, "crystal": 4, "iron": 2, "geode": 1},
		"planets": [1, 2], "pkinds": {"lava": 3, "rock": 1},
		"features": {}, "effects": ["radiation"], "traders": 0.2, "haulers": 1, "pirates": 0.5},
	"flare": {"name": "Flare star", "group": "hostile", "real": "a red dwarf flare star (UV Ceti type, e.g. Proxima Centauri)", "weight": 7, "home": false, "mood": "derelict",
		"tldr": "Flares, and a wall of ash after each",
		"desc": "A small, angry red star. At random moments (warned 60 s before) it throws a flare: a wave of heat and ions sweeps the system. Ships out in the open lose shields, get parts switched off and catch fire. Ships in the shadow of a planet or a big rock are safe. Each flare also blows a wall of ash off the belt. For three minutes it rolls out to one gate, the gates taking turns; inside it others see you only within 450 m.",
		"star": Color("ff7050"), "light": 0.8,
		"body": {"r": 500.0, "kill": 1.2, "heat": 2.6, "dps": 50.0, "harvest": {"volatiles_ore": 0.4}, "kind": "star"},
		"pockets": [18, 26], "mats": {"ferrite": 5, "volatiles": 3, "lumen": 2},
		"rocks": {"plain": 2, "iron": 3, "carbon": 2},
		"planets": [2, 4], "pkinds": {"rock": 3, "lava": 1, "gas": 1},
		"features": {"dust": [0, 1], "ion_storm": [0, 1]},
		"effects": ["flares"], "traders": 0.4, "haulers": 1, "pirates": 1.0},
	"wolf_rayet": {"name": "Wolf-Rayet star", "group": "hostile", "real": "a massive star stripped by its own wind (e.g. WR 124 and its nebula)", "weight": 5, "home": false, "mood": "nebula",
		"tldr": "Star wind pushes you out",
		"desc": "A star blowing itself apart. Its wind pushes every ship outward, harder near the star: you have to thrust against it to stay put, and drifting ships get blown to the rim. The wind feeds ion nebulae.",
		"star": Color("d8c0ff"), "light": 1.3,
		"body": {"r": 900.0, "kill": 1.2, "heat": 3.0, "dps": 110.0, "harvest": {"volatiles_ore": 1.0}, "kind": "star"},
		"pockets": [12, 18], "mats": {"volatiles": 5, "exotics": 1, "ferrite": 2},
		"rocks": {"plain": 2, "ice": 2, "carbon": 2, "geode": 1},
		"planets": [0, 1], "pkinds": {"gas": 1},
		"features": {"nebula_ion": [1, 2], "ion_storm": [1, 1]},
		"effects": ["wind"], "traders": 0.0, "haulers": 0, "pirates": 0.5},
	"pulsar": {"name": "Pulsar", "group": "hostile", "real": "a fast-spinning neutron star sweeping beams of radiation (e.g. the Crab and Vela pulsars)", "weight": 4, "home": false, "mood": "pulsar", "rare": true,
		"tldr": "Beam strips shields, stops cruise",
		"desc": "A spinning neutron star. Two beams go round the system like a lighthouse, one comes by every 20 s, a fan 3 km wide and 7 km high (a faint glow runs ahead of it): anything it crosses loses its shields, its power and its cruise for a few seconds. Climb over it or fly round just behind it and it never catches you; hold straight on through the middle and it will.",
		"star": Color("ffffff"), "light": 1.0,
		"body": {"r": 60.0, "kill": 6.0, "heat": 20.0, "dps": 80.0, "harvest": {"volatiles_ore": 0.4, "ferrite_ore": 0.4}, "kind": "star", "g": 120.0},
		"pockets": [14, 20], "mats": {"lumen": 4, "exotics": 1, "ferrite": 2},
		"rocks": {"plain": 2, "crystal": 3, "iron": 2},
		"planets": [0, 1], "pkinds": {"rock": 1},
		"features": {}, "effects": ["pulsar"], "traders": 0.2, "haulers": 1, "pirates": 0.4},
	"magnetar": {"name": "Magnetar", "group": "hostile", "real": "a neutron star with a magnetic field ~1000x a pulsar's; crust cracks cause starquakes and giant flares (e.g. SGR 1806-20)", "weight": 4, "home": false, "mood": "pulsar", "rare": true,
		"tldr": "Lasers and shields off near it",
		"desc": "A neutron star with a monstrous magnetic field. Its field fills the inner half of the system: in there shields, lasers and beams are off and cruise is slow, while cannons and rockets work as ever. At random moments (about 10 s warning) a starquake shakes the system: every ship gets parts switched off for a few seconds, weapons and shields first. Iron rocks are dragged slowly toward the star.",
		"star": Color("e0d0ff"), "light": 0.9,
		"body": {"r": 60.0, "kill": 8.0, "heat": 22.0, "dps": 80.0, "harvest": {"ferrite_ore": 0.7}, "kind": "star", "g": 120.0},
		"pockets": [16, 22], "mats": {"ferrite": 6, "exotics": 1, "heavy_metals": 1},
		"rocks": {"plain": 1, "iron": 5, "veined": 2, "heavy": 1},
		"planets": [0, 1], "pkinds": {"rock": 1},
		"features": {"ion_storm": [1, 2]}, "effects": ["quakes"], "traders": 0.0, "haulers": 0, "pirates": 0.4},
	"blackhole": {"name": "Feeding black hole", "group": "hostile", "real": "a stellar-mass black hole with an accretion disc (e.g. Cygnus X-1)", "weight": 4, "home": false, "mood": "black_hole", "rare": true,
		"tldr": "Slowly eating its sun",
		"desc": "A black hole pulling a stream of gas off its companion star, as it has for millions of years (an X-ray binary). Gravity pulls every ship inward. Past the pale ring nothing comes back. The bright accretion disc in the plane burns but gives ore to skimmers, and so does the gas stream. Near the hole time runs slow (gravitational time dilation): ships there thrust, reload and recharge at 70 %.",
		"star": Color("ffc890"), "light": 0.8,
		"body": {"r": 180.0, "kill": 3.9, "heat": 12.0, "dps": 90.0, "harvest": {"volatiles_ore": 0.6, "ferrite_ore": 0.6}, "kind": "hole"},
		"pockets": [14, 20], "mats": {"exotics": 1, "ferrite": 3, "volatiles": 1},
		"rocks": {"plain": 2, "iron": 2, "geode": 2},
		"planets": [0, 1], "pkinds": {"rock": 1},
		"features": {"companion": [1, 1]}, "effects": ["pull", "dilation"], "traders": 0.1, "haulers": 1, "pirates": 0.6},
	"white_hole": {"name": "White hole", "group": "hostile", "real": "theoretical: the time-reverse of a black hole, allowed by general relativity", "weight": 2, "home": false, "mood": "pulsar", "rare": true,
		"tldr": "Spews matter, pushes out",
		"desc": "Theoretical: the time-reverse of a black hole. It pushes everything away and nothing gets in: fly at its horizon and you are thrown back out, tumbling and scorched (matter piles up there as blinding blueshifted light), and shots bounce back the same way. At random moments it erupts, throwing rocks outward through the system and scattering free material pickups for whoever grabs them first. Scavengers gather here.",
		"star": Color("f0f6ff"), "light": 1.3,
		"body": {"r": 300.0, "kill": 2.0, "heat": 6.0, "dps": 70.0, "harvest": {}, "kind": "white_hole"},
		"pockets": [12, 18], "mats": {"ferrite": 3, "volatiles": 3, "lumen": 2, "exotics": 1},
		"rocks": {"plain": 2, "iron": 2, "ice": 2, "crystal": 1, "geode": 1},
		"planets": [0, 1], "pkinds": {"rock": 1},
		"features": {}, "effects": ["push", "ejecta"], "traders": 0.3, "haulers": 1, "pirates": 1.2},
	"strange": {"name": "Strange quark star", "group": "extreme", "real": "hypothetical: a neutron star turned to strange quark matter (Witten's strange matter hypothesis)", "weight": 1, "home": false, "mood": "black_hole", "rare": true,
		"tldr": "Rots every ship without shields",
		"desc": "Hypothetical: if strange quark matter is more stable than ordinary matter, a neutron star can turn into a strange star, and strangelets it sheds convert any ordinary matter they touch. Nothing ordinary is left here: the star glows from a bare quark surface, a few tiny, enormously dense strange planets orbit very close in, and a wind of strangelets blows out to a little over half way to the gates. Shields push the charged strangelets away but drain fast. A touched part converts in about two seconds and the conversion spreads to every neighbour, faster each time; repair does nothing. Cut the part off at once or lose the ship. Warned crust bursts sweep out from the star.",
		"star": Color("ff9ae0"), "light": 0.7,
		"body": {"r": 80.0, "kill": 4.0, "heat": 11.0, "dps": 60.0, "harvest": {}, "kind": "star", "g": 100.0},
		"pockets": [3, 5], "mats": {"strange_matter": 1},
		"rocks": {"strange": 1},
		"planets": [1, 3], "pkinds": {"strange_planet": 1},
		"features": {"strangelet": [3, 5]}, "effects": ["strangelets", "strange_bursts"], "traders": 0.0, "haulers": 0, "pirates": 0.0},
	"shattered": {"name": "Shattered belt", "group": "odd", "real": "worlds do break in collisions: the star ASASSN-21qj may have shown the afterglow of one in 2021", "weight": 9, "home": false, "mood": "shattered",
		"tldr": "A broken planet: fly between its halves",
		"desc": "A planet broke in two round an orange star. Its glowing halves stand 8 km apart, and its rock lies from rim to rim: cruise crawls in it, so everybody takes the gap between the halves. Ferrite three times over, the best of it bare on the broken faces. Beware of meteor fields, and of whoever waits in the gap.",
		"star": Color("ffb070"), "light": 1.3,
		"body": {"r": 1100.0, "kill": 1.15, "heat": 2.3, "dps": 55.0, "harvest": {"volatiles_ore": 0.5}, "kind": "star"},
		"pockets": [30, 40], "mats": {"ferrite": 8, "volatiles": 1},
		"rocks": {"plain": 3, "iron": 4, "veined": 1},
		"planets": [1, 2], "pkinds": {"rock": 1, "gas": 1},
		"features": {}, "effects": [], "traders": 0.5, "haulers": 2, "pirates": 1.0},
	# --- More real (and theoretical) systems (G 2026-12-10: "there must be more") --
	"cepheid": {"name": "Cepheid variable", "group": "odd", "weight": 6, "home": false, "mood": "rich",
		"real": "a pulsating giant whose size and brightness rise and fall on a steady beat (e.g. Polaris, Delta Cephei)",
		"tldr": "Breathing star: its light finds you",
		"desc": "A giant star that swells and shrinks on a beat of about three minutes: harvest close in while it is small, get out before it swells. Two broken shells of soot lie round it. Soot is slow and hides you, but at every beat a ring of light runs outward through it, and whoever it passes is seen by everyone for a few seconds. The beat is steady, so it can be learned.",
		"star": Color("ffe0a0"), "light": 1.2,
		"body": {"r": 3500.0, "kill": 1.15, "heat": 2.4, "dps": 70.0, "harvest": {"volatiles_ore": 1.0, "ferrite_ore": 0.4}, "kind": "star", "g": 4.0},
		"pockets": [16, 24], "mats": {"ferrite": 4, "lumen": 3, "volatiles": 2},
		"rocks": {"plain": 2, "iron": 2, "crystal": 2},
		"planets": [1, 3], "pkinds": {"rock": 2, "gas": 1, "iron": 1},
		"features": {}, "effects": ["pulsating"], "traders": 0.5, "haulers": 2, "pirates": 0.8},
	"carbon_star": {"name": "Carbon star", "group": "odd", "weight": 5, "home": false, "mood": "derelict",
		"real": "a cool giant that dredged carbon to its surface and blows soot (e.g. La Superba, R Leporis)",
		"tldr": "Nobody sees far in its soot, diamond-rich",
		"desc": "A deep red giant puffing carbon soot. Its soot is as fine as smoke: it slows a ship, harms nothing and hides whoever is in it, so the slow way across is the one nobody sees. Sensors reach 60 % as far everywhere; the dark carbon rocks hold Volatiles. A carbon planet may orbit it: a diamond-crusted world.",
		"star": Color("ff6040"), "light": 0.7,
		"body": {"r": 4500.0, "kill": 1.1, "heat": 1.9, "dps": 35.0, "harvest": {"volatiles_ore": 0.9}, "kind": "star", "g": 2.0},
		"pockets": [20, 28], "mats": {"volatiles": 5, "lumen": 3, "ferrite": 2},
		"rocks": {"plain": 2, "carbon": 5, "crystal": 2},
		"planets": [1, 2], "pkinds": {"carbon": 3, "gas": 1},
		"features": {"dust": [3, 5]}, "effects": ["soot"], "sensor": 0.6, "traders": 0.4, "haulers": 1, "pirates": 1.0},
	"protoplanetary": {"name": "Protoplanetary disc", "group": "odd", "weight": 6, "home": false, "mood": "shattered",
		"real": "a young star ringed by the dusty disc its planets are still forming from (e.g. HL Tauri)",
		"tldr": "Planets forming: crowded, rich",
		"desc": "A young star in a thick disc of dust and rock. Everything near the plane is crowded: dense fields, dust lanes and meteor swarms, with planets still growing in the gaps. Above and below the plane space is clear: climb out to travel, dive in to mine.",
		"star": Color("ffd8a0"), "light": 1.0,
		"body": {"r": 800.0, "kill": 1.15, "heat": 2.4, "dps": 50.0, "harvest": {"volatiles_ore": 0.6}, "kind": "star"},
		"pockets": [34, 46], "mats": {"ferrite": 5, "volatiles": 4, "lumen": 1},
		"rocks": {"plain": 3, "iron": 3, "carbon": 2, "ice": 2},
		"planets": [1, 2], "pkinds": {"lava": 2, "rock": 1},
		"features": {"dust": [2, 4]}, "effects": ["disc"], "traders": 0.4, "haulers": 1, "pirates": 0.8},
	"planetary_nebula": {"name": "Planetary nebula", "group": "odd", "weight": 5, "home": false, "mood": "nebula",
		"real": "the glowing gas shell a dying sun-like star throws off around its white dwarf (e.g. the Ring and Cat's Eye nebulae)",
		"tldr": "Glowing shell, hot white dwarf",
		"desc": "A dying star's shed outer layers glow as a shell around the tiny, very hot white dwarf left behind. Inside the shell sensors are cut to 600 m; the dwarf's glare drains shields close in. Rich in gas.",
		"star": Color("d8f0ff"), "light": 0.7,
		"body": {"r": 120.0, "kill": 3.0, "heat": 14.0, "dps": 80.0, "harvest": {"volatiles_ore": 0.6}, "kind": "star", "g": 40.0},
		"pockets": [14, 20], "mats": {"volatiles": 4, "lumen": 4, "ferrite": 2},
		"rocks": {"plain": 2, "ice": 2, "crystal": 3},
		"planets": [0, 2], "pkinds": {"ice": 1, "rock": 1},
		"features": {"nebula_emission": [3, 4], "nebula_ion": [1, 1]}, "effects": ["radiation"], "traders": 0.3, "haulers": 1, "pirates": 0.6},
	"cataclysmic": {"name": "Cataclysmic variable", "group": "hostile", "weight": 4, "home": false, "mood": "white_dwarf", "rare": true,
		"real": "a white dwarf stripping gas off a close companion until it erupts as a nova (e.g. RS Ophiuchi, T Coronae Borealis)",
		"tldr": "Feeding white dwarf: novae",
		"desc": "A white dwarf is pulling a stream of gas off its red companion. The gas piles up until it ignites in a nova (warned about 60 s before): a blast of heat and radiation through the whole system that breaks shields, burns the facing side and starts fires, worse than any flare. Only the shadow of a world or a big rock is safe. The stream between the two stars is rich gas for brave skimmers.",
		"star": Color("e0f0ff"), "light": 0.9,
		"body": {"r": 140.0, "kill": 3.0, "heat": 10.0, "dps": 80.0, "harvest": {"volatiles_ore": 0.9, "ferrite_ore": 0.3}, "kind": "star", "g": 40.0},
		"pockets": [14, 20], "mats": {"ferrite": 3, "volatiles": 3, "lumen": 2, "exotics": 1},
		"rocks": {"plain": 2, "iron": 2, "ice": 2, "crystal": 1},
		"planets": [1, 3], "pkinds": {"rock": 2, "ice": 1},
		"features": {"companion": [1, 1]}, "effects": ["novae"], "traders": 0.1, "haulers": 1, "pirates": 0.6},

	# --- Extreme: nearly uninhabitable, never the only way through -----------------
	"lbv": {"name": "Luminous blue variable", "group": "extreme", "weight": 3, "home": false, "mood": "pulsar", "rare": true,
		"real": "a hypergiant on the edge of tearing itself apart in giant eruptions (e.g. Eta Carinae and its Homunculus nebula)",
		"tldr": "Two huge gas lobes, giant eruptions",
		"desc": "One of the biggest stars there are, barely holding together. Its corona and heat band reach farther than any other star's. At random it erupts (about 60 s warning): a wall of heat and debris rolls out through the whole system, ships in the open are set ablaze, and rocks fly outward. An earlier eruption threw off two hollow lobes of glowing gas, one on each side: slow to cross, hidden inside, and between them only the waist beside the star, where it is hottest.",
		"star": Color("c8dcff"), "light": 1.8,
		"body": {"r": 6000.0, "kill": 1.2, "heat": 2.6, "dps": 180.0, "harvest": {"volatiles_ore": 1.5, "ferrite_ore": 0.8}, "kind": "star", "g": 9.0},
		"pockets": [14, 20], "mats": {"lumen": 4, "exotics": 2, "ferrite": 2},
		"rocks": {"plain": 1, "crystal": 4, "geode": 2},
		"planets": [0, 1], "pkinds": {"lava": 1},
		"features": {"ion_storm": [1, 2]}, "effects": ["radiation", "lbv"], "traders": 0.0, "haulers": 0, "pirates": 0.0},
	"microquasar": {"name": "Microquasar", "group": "extreme", "weight": 3, "home": false, "mood": "black_hole", "rare": true,
		"real": "a black hole feeding on a companion star and firing relativistic jets (e.g. SS 433, which precesses)",
		"tldr": "Sweeping jets, two huge hot lobes",
		"desc": "A black hole tearing gas off a companion star fires two jets near the speed of light out of its poles. The jets wobble (precess) slowly around a cone through the system: anything a jet touches is gone at once. Watch the beams, cross between them. The gas they have blown up stands in two great lobes on either side: hot, slow to cross, and it wears shields down. Its disc and the companion's stream hold rich ore.",
		"star": Color("d0c0ff"), "light": 0.9,
		"body": {"r": 160.0, "kill": 4.0, "heat": 12.0, "dps": 110.0, "harvest": {"volatiles_ore": 0.8, "ferrite_ore": 0.8}, "kind": "hole"},
		"pockets": [10, 16], "mats": {"exotics": 3, "heavy_metals": 1, "ferrite": 2},
		"rocks": {"plain": 2, "geode": 3, "heavy": 1},
		"planets": [0, 1], "pkinds": {"rock": 1},
		"features": {"companion": [1, 1]}, "effects": ["pull", "dilation", "jets"], "traders": 0.0, "haulers": 0, "pirates": 0.0},
	"red_dwarf": {"name": "Red dwarf", "group": "gentle", "real": "an M-type star, the most common kind in the galaxy (e.g. Barnard's Star)", "weight": 1, "home": true, "mood": "derelict",
		"tldr": "Small cool sun, small system",
		"desc": "A small, cool red sun. Its corona is tiny and its system compact, so everything is close: fields, worlds and the jump points.",
		"star": Color("ffb08a"), "light": 0.8,
		"body": {"r": 400.0, "kill": 1.2, "heat": 2.4, "dps": 40.0, "harvest": {"volatiles_ore": 0.4}, "kind": "star"},
		"pockets": [14, 20], "mats": {"ferrite": 6, "volatiles": 3},
		"rocks": {"plain": 2, "iron": 3, "ice": 1},
		"planets": [1, 3], "pkinds": {"rock": 3, "ice": 2, "moon": 1},
		"features": {"dust": [0, 1]}, "effects": [], "traders": 0.6, "haulers": 1, "pirates": 0.4},
	"quiet_nebula": {"name": "Quiet nebula", "group": "gentle", "real": "a faint emission nebula with no star inside", "weight": 1, "home": true, "mood": "nebula",
		"tldr": "Empty glowing gas",
		"desc": "Faint glowing gas and little else. No star, few rocks, nothing that hurts. Sensors reach less far inside the thicker clouds.",
		"star": Color("c8b8ff"), "light": 0.6,
		"body": {"r": 0.0, "kill": 0.0, "heat": 0.0, "dps": 0.0, "harvest": {}, "kind": "none"},
		"pockets": [10, 14], "mats": {"volatiles": 4, "ferrite": 3},
		"rocks": {"plain": 3, "ice": 2, "carbon": 1},
		"planets": [0, 1], "pkinds": {"ice": 1, "moon": 1},
		"features": {"nebula_emission": [2, 3]}, "effects": [], "traders": 0.4, "haulers": 1, "pirates": 0.3},
	"wide_binary": {"name": "Wide binary", "group": "odd", "real": "two stars far apart, each with its own worlds (S-type planets, e.g. Gamma Cephei)", "weight": 1, "home": true, "mood": "common",
		"tldr": "Two star systems in one",
		"desc": "A second star orbits far out, near the edge of the system, with its own corona and heat band. Worlds circle the main star; the second star splits the system into two neighbourhoods.",
		"star": Color("ffe8c8"), "light": 1.0,
		"body": {"r": 800.0, "kill": 1.15, "heat": 2.4, "dps": 60.0, "harvest": {"volatiles_ore": 0.5}, "kind": "star"},
		"pockets": [20, 28], "mats": {"ferrite": 5, "volatiles": 3, "lumen": 1},
		"rocks": {"plain": 2, "iron": 3, "carbon": 1},
		"planets": [2, 3], "pkinds": {"rock": 3, "gas": 1, "ice": 1},
		"features": {"companion": [1, 1]}, "effects": [], "traders": 0.6, "haulers": 2, "pirates": 0.6},
	"boson": {"name": "Boson-star system", "group": "odd", "real": "hypothetical: a transparent star made of a dark-matter-like field (a boson star)", "weight": 1, "home": false, "mood": "derelict",
		"tldr": "Fly into an invisible star for power",
		"desc": "Hypothetical: the centre is a boson star, a clump of an axion-like dark-matter field. It gives no light and has no surface: you can fly straight into it, and its pull grows weaker toward its middle. Inside, a raised shield turns the field into power (axions become photons in a strong magnetic field): shields and batteries fill for free. But the star sits near its critical mass: now and then it collapses and explodes outward (a bosenova), with a short warning, and anything inside is torn apart.",
		"star": Color("9aa8c8"), "light": 0.35,
		"body": {"r": 0.0, "kill": 0.0, "heat": 0.0, "dps": 0.0, "harvest": {}, "kind": "none"},
		"pockets": [14, 20], "mats": {"ferrite": 4, "exotics": 1, "volatiles": 2},
		"rocks": {"plain": 2, "iron": 2, "geode": 1},
		"planets": [2, 3], "pkinds": {"rock": 2, "ice": 2, "moon": 1},
		"features": {"dark_knot": [0, 1]}, "effects": ["boson", "bosenova"], "traders": 0.2, "haulers": 1, "pirates": 0.7, "sensor": 0.8},
	"tangle": {"name": "Tangled space", "group": "odd", "real": "theoretical: a region where space is multiply connected (closed topology, like a 3-torus universe) and threaded by short traversable wormholes", "weight": 1, "home": false, "mood": "tangle",
		"tldr": "Space folds back on itself; radar lies. Follow the gold-lit throats",
		"desc": "Space here is knotted. The system is a set of fog-filled hollows that do not touch: fly out of a hollow's edge and you come back in through the opposite edge. Glowing throats join the hollows, but where a throat leads has nothing to do with where it sits, and a small throat can open into a huge hollow. The rules never change during a match: each throat always leads to the same place, and in every hollow the throat on the shortest way to each jump gate burns gold. Follow the gold light and you get out. Thorn vines block flight and shots; the fog hides ships beyond a few hundred metres, but sensors pick up every ship in the tangle, each shown 0 to 8 times: radar lies here (the gate hollows stay honest). Some hollows are curved: you crawl near the rim of one, race near the rim of another. Some throats come in bundles that spread a group out, and their exits are one-way: fly back in and you come straight out again. A hidden hollow behind a tiny throat holds rich rock.",
		"star": Color("d8c8a0"), "light": 0.3,
		"body": {"r": 0.0, "kill": 0.0, "heat": 0.0, "dps": 0.0, "harvest": {}, "kind": "none"},
		"pockets": [0, 0], "mats": {"ferrite": 4, "lumen": 2, "exotics": 2},
		"rocks": {"plain": 2, "iron": 2, "crystal": 2, "geode": 2},
		"planets": [0, 0], "pkinds": {},
		"features": {}, "effects": ["tangle"], "traders": 0.0, "haulers": 0, "pirates": 0.4, "sensor": 0.2},
	"tzo": {"name": "Thorne-Zytkow object", "group": "hostile", "real": "hypothetical: a red supergiant with a neutron star at its centre (candidate HV 11417)", "weight": 1, "home": true, "mood": "shattered",
		"tldr": "Supergiant with a neutron star inside",
		"desc": "A red supergiant so large its system spans over 100 km, with a neutron star hidden at its centre. The centre makes elements no normal star does. The heat band is wide; the corona kills as any star's does.",
		"star": Color("ff9a6a"), "light": 1.0,
		"body": {"r": 7000.0, "kill": 1.1, "heat": 1.8, "dps": 50.0, "harvest": {"volatiles_ore": 1.2, "lumen_ore": 0.6}, "kind": "star", "g": 3.0},
		"pockets": [22, 30], "mats": {"ferrite": 4, "lumen": 3, "volatiles": 3, "heavy_metals": 1},
		"rocks": {"plain": 2, "iron": 2, "crystal": 1, "heavy": 1},
		"planets": [1, 3], "pkinds": {"gas": 2, "rock": 1, "lava": 1},
		"features": {"dust": [1, 2]}, "effects": [], "traders": 0.4, "haulers": 1, "pirates": 0.9},
	"black_widow": {"name": "Black widow pulsar", "group": "hostile", "real": "a millisecond pulsar whose wind is boiling away its small companion (e.g. PSR J0952-0607)", "weight": 1, "home": false, "mood": "pulsar", "rare": true,
		"tldr": "One long tail of gas goes round",
		"desc": "A fast-spinning pulsar whose wind is boiling away a small companion over millions of years. The wind pushes every ship outward; the companion drags a long tail of glowing gas once round the star. It hides whoever is in it, slows cruise and turns with the companion, so the short way across moves. Crust fragments here hold neutronium.",
		"star": Color("e0e8ff"), "light": 0.75,
		"body": {"r": 60.0, "kill": 5.0, "heat": 18.0, "dps": 120.0, "harvest": {"volatiles_ore": 0.6}, "kind": "star", "g": 120.0},
		"pockets": [12, 18], "mats": {"ferrite": 4, "exotics": 1, "neutronium": 1},
		"rocks": {"plain": 2, "iron": 2, "neutronium": 1},
		"planets": [0, 1], "pkinds": {"rock": 1},
		"features": {"companion": [1, 1]}, "effects": ["wind", "radiation"], "traders": 0.0, "haulers": 0, "pirates": 0.8},
	"devourer": {"name": "Devouring black hole", "group": "hostile", "real": "a black hole tearing apart the stars and worlds around it (tidal disruption, e.g. AT2019qiz)", "weight": 1, "home": false, "mood": "black_hole", "rare": true,
		"tldr": "Eats its whole system this match",
		"desc": "A black hole that is eating its system right now. Its companion star, worlds and moons spiral inward during the match and are torn apart (tidal disruption): about half of each falls in, half is flung outward as rock and free material. The hole grows with every meal. When nothing is left, only the hole remains and the system becomes a lone black hole (level 5); it keeps growing until it swallows the system's jump points. Near the hole time runs slow.",
		"star": Color("ffc890"), "light": 0.8,
		"body": {"r": 180.0, "kill": 3.9, "heat": 12.0, "dps": 90.0, "harvest": {"volatiles_ore": 0.6, "ferrite_ore": 0.6}, "kind": "hole"},
		"pockets": [14, 20], "mats": {"exotics": 1, "ferrite": 3, "volatiles": 1},
		"rocks": {"plain": 2, "iron": 2, "geode": 2},
		"planets": [4, 7], "pkinds": {"rock": 2, "moon": 2, "gas": 1},
		"features": {}, "effects": ["pull", "dilation"], "traders": 0.0, "haulers": 0, "pirates": 0.5},
	"binary_bh": {"name": "Binary black hole", "group": "hostile", "real": "two black holes orbiting each other, like the pairs LIGO saw merge (GW150914)", "weight": 1, "home": false, "mood": "black_hole", "rare": true,
		"tldr": "Two holes: flares, slingshots",
		"desc": "Two black holes circle each other at the centre, wrapped in one shared gas disc (a circumbinary disc). Gas falls from it onto each hole in turn, so the pair flares on a beat: warned flares you can hide from behind a world. Their pull moves as they turn: a fast pass close to one hole flings you out at speed (a gravity assist), a slow one pulls you in. Worlds orbit far out around both.",
		"star": Color("ffc890"), "light": 0.7,
		"body": {"r": 140.0, "kill": 3.9, "heat": 10.0, "dps": 90.0, "harvest": {"volatiles_ore": 0.5}, "kind": "hole", "binary": 1400.0},
		"pockets": [12, 18], "mats": {"exotics": 2, "ferrite": 3},
		"rocks": {"plain": 2, "iron": 2, "geode": 2},
		"planets": [1, 2], "pkinds": {"rock": 1, "gas": 1},
		"features": {}, "effects": ["pull", "dilation", "flares"], "traders": 0.0, "haulers": 0, "pirates": 0.4},
	"merging_bh": {"name": "Merging black holes", "group": "extreme", "real": "two black holes spiralling together, as LIGO heard in GW150914", "weight": 1, "home": false, "mood": "black_hole", "rare": true,
		"tldr": "Two holes merge this match",
		"desc": "Two black holes are spiralling into each other and will merge during this match. As they close in they circle faster and faster (the chirp). The merger sends out a burst of gravitational waves that stretches and squeezes everything in the system, wrecking hulls (shields do not help; distance does). The new hole is kicked by the blast (recoil) and drifts across the system, eating what is in its path.",
		"star": Color("ffc890"), "light": 0.6,
		"body": {"r": 140.0, "kill": 3.9, "heat": 10.0, "dps": 90.0, "harvest": {"volatiles_ore": 0.5}, "kind": "hole", "binary": 1800.0},
		"pockets": [12, 18], "mats": {"exotics": 3, "ferrite": 2},
		"rocks": {"plain": 2, "iron": 2, "geode": 2},
		"planets": [0, 1], "pkinds": {"rock": 1, "gas": 1},
		"features": {}, "effects": ["pull", "dilation", "inspiral"], "traders": 0.0, "haulers": 0, "pirates": 0.0},
	"colliding_wind": {"name": "Colliding-wind binary", "group": "extreme", "real": "two Wolf-Rayet stars whose winds collide into a spiral of dust (e.g. WR 104, Apep)", "weight": 1, "home": false, "mood": "wind_pair", "rare": true,
		"tldr": "Two star winds: lethal everywhere",
		"desc": "Two of the most violent stars there are orbit each other, and where their winds collide they forge a pinwheel of hot dust. Hard radiation fills the whole system and drains shields everywhere; when they are down it burns the crew. The wind blows every ship outward. Rich in dust-forged ore for whoever can stand it. Real astronomers watch WR 104 because one day it may fire a gamma-ray burst.",
		"star": Color("cdb8ff"), "light": 1.5,
		"body": {"r": 800.0, "kill": 1.2, "heat": 3.2, "dps": 130.0, "harvest": {"volatiles_ore": 1.0}, "kind": "star", "binary": 2400.0},
		"pockets": [14, 20], "mats": {"lumen": 3, "exotics": 2, "volatiles": 3},
		"rocks": {"carbon": 3, "crystal": 2, "geode": 2},
		"planets": [0, 0], "pkinds": {"gas": 1},
		"features": {}, "effects": ["wind", "hot_radiation"], "traders": 0.0, "haulers": 0, "pirates": 0.0},
	"lone_bh": {"name": "Lone black hole", "group": "extreme", "real": "an isolated black hole with nothing left around it (e.g. OGLE-2011-BLG-0462)", "weight": 1, "home": false, "mood": "black_hole", "rare": true,
		"tldr": "Nothing left but the hole",
		"desc": "A black hole that has eaten everything around it. Its pull reaches across the whole system and there is nothing to shelter behind or hold on to. Ships that come here rarely leave.",
		"star": Color("ffc890"), "light": 0.5,
		"body": {"r": 400.0, "kill": 6.0, "heat": 16.0, "dps": 140.0, "harvest": {"volatiles_ore": 0.4}, "kind": "hole"},
		"pockets": [2, 4], "mats": {"exotics": 2, "ferrite": 1},
		"rocks": {"plain": 3, "geode": 1},
		"planets": [0, 0], "pkinds": {"rock": 1},
		"features": {}, "effects": ["pull", "deep_pull", "dilation"], "traders": 0.0, "haulers": 0, "pirates": 0.0},
}

## Asteroid kinds: what is inside, how it looks (shape + brightness + pattern;
## colour is never the only cue, G is colourblind), how it breaks.
##   mat      material it holds ("" = nothing, cover only)
##   amount   multiplier on the normal amount
##   shape    "round" | "slab" | "shard" | "lumpy" | "spire"
##   bright   albedo lift (icy bright, carbon dark)
##   tint     muted colour
##   crystals sculpted crystals on the model
## G's review (2026-12-10): hostility 1..5 (1-3 may be homes), a rarity per
## type, and a system radius per type (bigger stars = bigger systems).
## type -> [level, rarity, radius_km]
const META := {
	"common": [1, "common", 20], "rich": [1, "common", 20], "red_dwarf": [1, "common", 12],
	"quiet_nebula": [1, "uncommon", 16], "binary": [1, "common", 24], "red_giant": [1, "common", 34],
	"brown_dwarf": [2, "common", 16], "wide_binary": [2, "uncommon", 28], "dwarf": [2, "uncommon", 14],
	"shattered": [2, "uncommon", 20], "cepheid": [2, "uncommon", 30], "carbon_star": [2, "uncommon", 32],
	"protoplanetary": [2, "uncommon", 22], "rogue": [2, "uncommon", 18],
	"flare": [3, "common", 14], "wolf_rayet": [3, "uncommon", 24], "nebula": [3, "uncommon", 22],
	"planetary_nebula": [3, "uncommon", 22], "blue_giant": [3, "uncommon", 34], "tzo": [3, "very_rare", 55],
	"boson": [3, "very_rare", 18], "cataclysmic": [3, "uncommon", 18], "tangle": [3, "uncommon", 22],
	"pulsar": [4, "uncommon", 18], "magnetar": [4, "uncommon", 18], "blackhole": [3, "uncommon", 34],
	"white_hole": [4, "legendary", 18], "lbv": [4, "rare", 45], "microquasar": [4, "rare", 34],
	"black_widow": [4, "rare", 18], "devourer": [4, "rare", 30], "binary_bh": [4, "very_rare", 22],
	"strange": [5, "very_rare", 14], "merging_bh": [5, "very_rare", 22], "colliding_wind": [5, "rare", 30],
	"lone_bh": [5, "never", 16],
}
const RARITY_WEIGHT := {"common": 10.0, "uncommon": 5.0, "rare": 2.0, "very_rare": 0.7, "legendary": 0.25, "never": 0.0}
const RARITY_WORD := {"common": "Common", "uncommon": "Uncommon", "rare": "Rare", "very_rare": "Very rare", "legendary": "Legendary", "never": "Only made in a match"}
## The one way to say how bad a system is: "HOSTILITY 1 · VERY SAFE".
static func level_words(type: String) -> String:
	var l := clampi(hostility(type), 0, 5)
	return "HOSTILITY %d · %s" % [l, LEVEL_WORD[l]]


const LEVEL_WORD := ["", "VERY SAFE", "AVERAGE", "RISKY", "VERY DANGEROUS", "LETHAL"]


## Start help for teams whose home is a rougher system (G, 2026-12-10):
## [extra starting money share, extra spare ships, neighbours scouted].
## Money alone does not fix every home: a dark or empty home gets spares
## or scouting too. Lobby knob "home_boost" scales all of it. G (third
## review): rather more than less; flagged for playtesting.
const HOME_HELP := {
	"common": [0.0, 0, false], "rich": [0.0, 0, false], "red_dwarf": [0.15, 0, false],
	"quiet_nebula": [0.5, 0, true], "binary": [0.1, 0, false], "red_giant": [0.15, 0, false],
	"brown_dwarf": [0.45, 0, false], "wide_binary": [0.2, 0, false], "dwarf": [0.5, 1, false],
	"shattered": [0.4, 1, false], "cepheid": [0.45, 0, false], "carbon_star": [0.45, 0, true],
	"protoplanetary": [0.3, 1, false], "rogue": [0.7, 0, true],
	"flare": [0.75, 1, false], "wolf_rayet": [0.75, 1, false], "nebula": [0.7, 0, true],
	"planetary_nebula": [0.8, 1, false], "blue_giant": [0.9, 1, false], "tzo": [0.9, 1, true],
	"boson": [0.75, 0, true], "cataclysmic": [1.0, 1, false],
}


## G (third review): fewer things to name and read. Look-alike types share
## one family name and a short note until a team has scouted the system;
## the exact kind and its full notes show once explored.
const FAMILIES := {
	"black_hole": {"name": "Black hole", "types": ["blackhole", "microquasar", "devourer", "lone_bh"],
		"tldr": {3: "Pull and slow time; scout to learn more", 4: "A black hole up to something worse: scout it", 5: "Nothing escapes: never enter"},
		"desc": "A black hole: gravity pulls you in, time runs slow near it and past its pale ring nothing comes back. What else it is doing shows once a ship of yours has scouted it."},
	"neutron_star": {"name": "Neutron star", "types": ["pulsar", "magnetar", "black_widow"],
		"tldr": {4: "Dead star, deadly tricks: scout it"},
		"desc": "What is left of a dead star, crushed to a city-sized ball of neutrons. They sweep beams, shake ships with quakes or blow winds; which one this is shows once scouted."},
	"white_dwarf": {"name": "White dwarf", "types": ["dwarf", "cataclysmic"],
		"tldr": {2: "Cold dim star; scout to learn more", 3: "Dim star with a partner: scout it"},
		"desc": "The cooling rest of a sun-like star. Some sit quietly; some feed on a partner and erupt. Scout it to know which."},
	"nebula": {"name": "Nebula", "types": ["quiet_nebula", "nebula", "planetary_nebula"],
		"tldr": {1: "Calm glowing gas", 3: "Glowing gas, dangerous inside: scout it"},
		"desc": "A cloud of glowing gas. Some are empty and calm; some hide a newborn or dying star. Scout it to know which."},
}


static func family_of(type: String) -> String:
	for f in FAMILIES:
		if type in FAMILIES[f].types:
			return f
	return ""


static func home_help(type: String) -> Array:
	return HOME_HELP.get(type, [0.0, 0, false])


static func hostility(type: String) -> int:
	return int(META.get(type, [2])[0])


static func rarity(type: String) -> String:
	return str(META.get(type, [2, "common"])[1])


static func roll_weight(type: String) -> float:
	return float(RARITY_WEIGHT.get(rarity(type), 1.0))


## Typical system radius in metres (each system varies +-20% around it).
static func radius_m(type: String) -> float:
	return float(META.get(type, [2, "common", 20])[2]) * 1000.0 * Space.of(type)


## May a team start here? Levels 1-3, not the rarest kinds, not the ruins.
## `now`: by today's rules; galaxies saved before 29 Dec 2026 may start at a flare star.
static func home_ok(type: String, now := true) -> bool:
	return (type != "flare" or not now) and hostility(type) <= 3 and rarity(type) in ["common", "uncommon", "rare"] and str(T[type].body.kind) != "hole" and not "tangle" in T[type].effects


## The homes of one galaxy are of one size (vision 29 Dec 2026): a trip to a gate
## takes about 40 s in a small one, 60 in a middle one and 90 in a giant one.
const SMALL_HOMES := ["red_dwarf", "dwarf", "flare", "quiet_nebula", "rogue"]                    # 54 to 95 km
const GIANT_HOMES := ["red_giant", "blue_giant", "brown_dwarf", "carbon_star", "cepheid"]   # 320 km
## Every kind that fills the largest system there is, homes or not (tools/alike_count.gd checks it).
const GIANTS := GIANT_HOMES + ["tzo", "lbv"]
static func home_size(type: String) -> String:
	return "small" if type in SMALL_HOMES else "giant" if type in GIANT_HOMES else "middle"


const ROCK_KINDS := {
	"plain":   {"name": "Plain rock",       "mat": "",          "amount": 0.0, "shape": "lumpy", "bright": 0.0,  "tint": Color("6f6860"), "crystals": false},
	"iron":    {"name": "Iron-nickel",      "mat": "ferrite",   "amount": 1.0, "shape": "round", "bright": 0.08, "tint": Color("8a8e92"), "crystals": false},
	"carbon":  {"name": "Carbonaceous",     "mat": "volatiles", "amount": 0.9, "shape": "lumpy", "bright": -0.2, "tint": Color("4a4038"), "crystals": false},
	"ice":     {"name": "Icy",              "mat": "volatiles", "amount": 1.1, "shape": "round", "bright": 0.35, "tint": Color("c8d4dc"), "crystals": false},
	"crystal": {"name": "Crystal spire",    "mat": "lumen",     "amount": 1.0, "shape": "spire", "bright": 0.15, "tint": Color("b8d4e0"), "crystals": true},
	"veined":  {"name": "Ore-veined",       "mat": "ferrite",   "amount": 1.6, "shape": "slab",  "bright": 0.0,  "tint": Color("7a6a58"), "crystals": true},
	"geode":   {"name": "Geode",            "mat": "exotics",   "amount": 0.5, "shape": "round", "bright": -0.1, "tint": Color("5e5a56"), "crystals": false},
	"strange": {"name": "Strange matter",   "mat": "strange_matter", "amount": 1.5, "shape": "shard", "bright": 0.1,  "tint": Color("cc79a7"), "crystals": true},
	"biomass": {"name": "Biomass reef",     "mat": "biomass",   "amount": 1.0, "shape": "slab",  "bright": 0.0,  "tint": Color("9c9a6a"), "crystals": false},
	"heavy":   {"name": "r-process nugget", "mat": "heavy_metals", "amount": 0.6, "shape": "round", "bright": 0.3, "tint": Color("d8c890"), "crystals": false},
	"neutronium": {"name": "Neutron-star crust", "mat": "neutronium", "amount": 0.3, "shape": "shard", "bright": 0.2, "tint": Color("a8b0c0"), "crystals": true},
}

## Rare matter (G: resources that unlock broken or cheap parts, or sell for big
## money). Today it sells; the fabricator comes next (specs/rare-matter-plan.md).
## The prices are Merchants' before its demand moves (econ_test checks them).
const RARE_MATTER := {
	"heavy_metals": {"name": "Heavy metals", "line": "Gold and platinum. Mine it, sell it at an Exchange: about 16 Scrip a piece."},
	"neutronium": {"name": "Neutronium", "line": "Neutron-star crust. Mine it, sell it at an Exchange: about 27 Scrip a piece."},
	"exotics": {"name": "Exotic matter", "line": "Grown in geodes. Mine it, sell it at an Exchange: about 40 Scrip a piece."},
	"axion_condensate": {"name": "Axion condensate", "line": "Found in caches. Sells at an Exchange: about 60 Scrip a piece."},
	"antimatter": {"name": "Antimatter", "line": "Found in caches. Sells at an Exchange: about 80 Scrip a piece."},
	"strange_matter": {"name": "Strange matter", "line": "Quark matter: about 108 Scrip a piece at an Exchange. Only carry it with a shield up: unshielded it eats the hold."},
}
## Material -> rock kinds that can hold it (pocket picks one).
const KINDS_FOR := {"ferrite": ["iron", "veined"], "volatiles": ["carbon", "ice"], "lumen": ["crystal"],
	"exotics": ["geode"], "biomass": ["biomass"], "heavy_metals": ["heavy"], "neutronium": ["neutronium"],
	"strange_matter": ["strange"]}

## Feature kinds (rolled per system from the type's "features", some added
## by other rules). Each: name, tldr, what it does (tooltip line).
const FEATURES := {
	"nebula_emission": {"name": "Emission nebula", "line": "Nobody sees past 600 m in it: fleets hide here."},
	"nebula_dark":     {"name": "Dark nebula (Bok globule)", "line": "Nobody sees past 300 m in it: ambush or escape."},
	"nebula_ion":      {"name": "Ion nebula (H II region)", "line": "Ionised hydrogen: shields recharge slower inside."},
	"ion_storm":       {"name": "Ion storm", "line": "Drifting magnetised plasma: discharges switch parts off, drain shields."},
	"soot":            {"name": "Soot", "line": "Slow, harmless, and nobody sees past 450 m in it."},
	"dust":            {"name": "Dust cloud", "line": "Drag: top speed 40 % lower; grit hurts above 40 m/s."},
	"world_tail":      {"name": "Chain of worlds", "line": "Seven worlds between two gates, each with a tail of its own air. Cruise through one tail after the other: each slings you on faster. Close to a world or in its tail you are hard to see."},
	"comet":           {"name": "Comet", "line": "Fast icy body: the nucleus kills, the tail gives Volatiles."},
	"radiation":       {"name": "Radiation", "line": "Drains shields, then hurts crew."},
	"antimatter":      {"name": "Antimatter trap", "line": "A derelict containment holding antihydrogen: one shot and it annihilates in a huge blast."},
	"dark_knot":       {"name": "Dark matter lens", "line": "Hypothetical dark matter subhalo that bends the light behind it. Hold still in its middle: you see every ship in the system, and everyone sees you.",
		"note": "Hold still in its middle: you see every ship in the system, and everyone sees you."},
	"cosmic_string":   {"name": "Cosmic string", "line": "Hypothetical crack in spacetime from the early universe. Cruise along it from gate to gate: 1.5x faster, and no cloud slows you. Touching it cuts through a ship.",
		"note": "Cruise along it from gate to gate: 1.5x faster. Touching it cuts through a ship."},
	"derelict":        {"name": "Derelict wrecks", "line": "Salvage; some hold sleeping drones."},
	"strangelet":      {"name": "Strangelet cloud", "line": "Thicker than the wind: shields facing your flight path drain twice as fast; parts without a shield rot, tile by tile.",
		"note": "Shields facing your flight path drain twice as fast; parts without a shield rot."},
	"lagrange":        {"name": "Trojan asteroids", "line": "Rich fields gathered in a calm Lagrange point."},
	"dyson_plates":    {"name": "Dyson swarm plates", "line": "Huge shell plates: safe cover and salvage. Builder unknown."},
	"gas_flash":       {"name": "Accretion outbursts", "line": "The protostar flares (FU Orionis events) and heats a gas cloud until it ignites ships inside."},
	"wandering_bh":    {"name": "Wandering black hole", "line": "A star-mass black hole drifting through on its own (real: OGLE-2011-BLG-0462): strong pull, lost within 450 m.",
		"note": "Strong pull, lost within 450 m."},
	"giant_asteroid":  {"name": "Giant asteroid", "line": "One rock over a kilometre long: cover from every side, too big to mine or break."},
	"rogue_planet":    {"name": "Rogue planet", "line": "A world thrown out of its own system, crossing this one in a straight line: it pulls, and it crashes into what it meets.",
		"note": "It pulls, and it crashes into what it meets."},
	"primordial_bh":   {"name": "Primordial black hole", "line": "Hypothetical asteroid-mass black hole from the Big Bang, wandering through: pulls hard, kills at 150 m.",
		"note": "Pulls hard, kills at 150 m."},
	"companion":       {"name": "Companion star", "line": "A star being eaten: its gas streams into the compact star; rich skimming, lethal close in."},
	"consumed":        {"name": "Doomed world", "line": "Spiralling into the hole; it will be torn apart during the match and scatter debris."},
	"wormhole":        {"name": "Wormhole", "line": "Unstable shortcut to another system; closes and reopens."},
	"meteor_field":    {"name": "Meteor field", "line": "Constant bombardment: light ships die here."},
	"radiation_belt":  {"name": "Radiation belt", "line": "Around a gas giant: crew hurt, shields drain; rich ore inside."},
	"jet_lobe":        {"name": "Jet lobe", "line": "Hot gas blown up by a microquasar's jets: drains shields, slows cruise."},
	"boson_cloud":     {"name": "Boson cloud", "line": "A lump of a boson star's field: slows cruise, fills shields and batteries. A bosenova empties them for a minute.",
		"note": "Slows cruise, fills shields and batteries. A bosenova empties them for a minute."},
	"mag_field":       {"name": "Magnetic field", "line": "Round a magnetar: shields, lasers and beams are off inside, cannons and rockets work, cruise is slow.",
		"note": "Shields, lasers and beams are off inside, cannons and rockets work, cruise is slow."},
	"charged_belt":    {"name": "Charged belt", "line": "Aurora round a brown dwarf: fills batteries, drains shields."},
	"rings":           {"name": "Planet rings", "line": "Icy ring belt: Volatiles, crowded flying."},
	"belt":            {"name": "Asteroid belt", "line": "A wide band of rock round the star: mining fields along it."},
	"burn_ring":       {"name": "Burning disc", "line": "The hole's outer disc of hot gas: it burns and slows cruise; the infall streams are clear ways through.",
		"note": "It burns and slows cruise; the infall streams are clear ways through."},
}

## What a pilot needs of it, for the map's note: the line itself, or where that
## is long its own "note", which says nothing the line does not (vision, 25 Dec).
static func feature_note(kind: String) -> String:
	var f: Dictionary = FEATURES.get(kind, {})
	return str(f.get("note", f.get("line", "")))


## Things on the system map that are no region: the map's note and the long card
## both take their words from here.
const PLACES := {
	"derelict":  {"name": "Derelict", "line": "Salvage it for Ferrite and Volatiles."},
	"cache":     {"name": "Cache", "line": "Goods adrift: fly through them."},
	"half_ship": {"name": "Abandoned ship", "line": "No crew. Go aboard, take the cockpit, and it is yours."},
	"suns":      {"name": "Suns swing here", "line": "Two suns circle each other and sweep this whole ring: flying in kills."},
	"holes":     {"name": "The holes turn", "line": "Two black holes circle each other: their pull moves, and the safe side with it."},
	"shade":     {"name": "Shade", "line": "Hide here from the blast: what stands between you and the star takes it."},
	"landing":   {"name": "Landing site", "line": "Level ground: a base can stand here."},
}
const LONE_HOLE_LINE := "DO NOT JUMP HERE: nothing escapes its pull and no jump opens inside."

## Planet kinds: solid ones are crashed into (catastrophic), gas ones are
## flown into (drag, then crushing damage).
const PLANETS := {
	"rock":  {"name": "Rocky world", "solid": true, "r": [900.0, 2200.0], "art": 1},
	"ocean": {"name": "Ocean world", "solid": true, "r": [1100.0, 2400.0], "art": 1},
	"ice":   {"name": "Ice world", "solid": true, "r": [800.0, 1900.0], "art": 2},
	"lava":  {"name": "Lava world", "solid": true, "r": [800.0, 1800.0], "art": 3, "heat": true},
	"gas":   {"name": "Gas giant", "solid": false, "r": [2400.0, 4200.0], "art": 0},
	"moon":  {"name": "Moon", "solid": true, "r": [250.0, 520.0], "art": 6},
	"dwarf": {"name": "Dwarf planet", "solid": true, "r": [450.0, 600.0], "art": 6},   # only landing_sites.gd puts one
	"ice_giant": {"name": "Ice giant", "solid": false, "r": [1800.0, 2800.0], "art": 0},
	"iron":  {"name": "Iron world", "solid": true, "r": [700.0, 1500.0], "art": 1},
	"strange_planet": {"name": "Strange planet", "solid": true, "r": [150.0, 320.0], "art": 4, "strange": true},
	"carbon": {"name": "Carbon world", "solid": true, "r": [900.0, 1900.0], "art": 3},
}

## System-wide rules: tooltip name and line.
const EFFECTS := {
	"cold":      {"name": "Deep cold", "line": "Thrusters push 20 % less."},
	"nebula":    {"name": "Thick gas", "line": "Sensors reach 400 m anywhere."},
	"dark":      {"name": "Starless dark", "line": "Cruise is seen by all, slow ships by nobody past 300 m. A shot shows you for 5 s."},
	"strangelets": {"name": "Strangelet wind", "line": "To a little over half way to the gates: the star-facing shield drains slowly; no shield there = parts rot."},
	"strange_bursts": {"name": "Strangelet bursts", "line": "Warned bursts from the star: a strong star-facing shield or a planet's shadow, or parts convert."},
	"radiation": {"name": "Star glare", "line": "Within 10 km of the star shields drain slowly. It never hurts crew."},
	"radiation_zone": {"name": "Radiation", "line": "Wide round the star: drains shields, faster toward it, then hurts crew."},
	"flares":    {"name": "Stellar flares", "line": "Random flares (60 s warning) hit the side facing the star: a strong shield there takes it, else parts switch off and burn. Hide in a planet's or big rock's shadow."},
	"wind":      {"name": "Stellar wind", "line": "Constant push outward, stronger near the star."},
	"pulsar":    {"name": "Pulsar beam", "line": "Every 20 s a beam comes round that strips shields and power and stops cruise for 8 s. Climb over it, or fly round behind it."},
	"quakes":    {"name": "Starquakes", "line": "Random quakes (10 s warning) switch parts off for a few seconds, weapons and shields first."},
	"pull":      {"name": "Gravity pull", "line": "Everything is pulled inward; past the pale ring a ship is lost."},
	"dilation":  {"name": "Slow time", "line": "Near the hole ships thrust, reload and recharge at 70 %."},
	"push":      {"name": "Outflow", "line": "Everything is pushed outward from the centre."},
	"ejecta":    {"name": "Eruptions", "line": "Random eruptions throw rocks outward and scatter free material."},
	"shell":     {"name": "Shock shell", "line": "An expanding shock front tears at hulls it crosses."},
	"pulsating": {"name": "Pulsation", "line": "The star swells and shrinks on a steady beat: corona and heat band grow by a quarter, then pull back. At every beat a ring of light runs out through the soot and shows who hides there."},
	"soot":      {"name": "Soot", "line": "Sensors reach 60 % as far everywhere. In the soot nobody sees past 450 m."},
	"disc":      {"name": "Dusty disc", "line": "The plane is crowded with dust and rock; above and below it is clear."},
	"novae":     {"name": "Novae", "line": "Random novae (60 s warning): a system-wide blast five times a flare. Hide in a planet's or big rock's shadow."},
	"lbv":       {"name": "Giant eruptions", "line": "Random eruptions (60 s warning): a heat wall and flying rock through the whole system."},
	"jets":      {"name": "Relativistic jets", "line": "Two jets sweep slowly around the poles: touching one is instant death."},
	"hot_radiation": {"name": "Radiation everywhere", "line": "In the whole system: drains shields, then hurts crew."},
	"retrograde": {"name": "Retrograde worlds", "line": "Worlds orbit backwards during the match (captured long ago): moving obstacles."},
	"boson": {"name": "Boson star", "line": "An invisible, transparent mass at the centre: you can fly into it; its pull weakens toward the middle."},
	"bosenova": {"name": "Bosenova", "line": "Now and then the boson star collapses and blasts outward (warned): be outside it."},
	"inspiral": {"name": "Inspiral", "line": "The two holes merge this match: a warned gravitational-wave burst wrecks hulls system-wide, then the new hole drifts."},
	"tangle": {"name": "Folded space", "line": "Hollows wrap: leave one edge, come back in at the other. Throats join hollows; the gold-lit throat is the shortest way to a jump gate."},
	"deep_pull": {"name": "Deep pull", "line": "The pull reaches across the whole system and grows fast near the hole."},
	"gravity": {"name": "Gravity", "line": "Every star, world and moon pulls; idle ships drift in."},
}

## Roll pool for one extra surprise feature in neutral systems (overload).
const EXTRA_POOL := {"wandering_bh": 0.5, "rogue_planet": 1, "dyson_plates": 1, "derelict": 2, "ion_storm": 6, "dust": 3, "comet": 3, "antimatter": 3, "dark_knot": 2, "radiation": 2, "nebula_dark": 2, "nebula_ion": 2, "cosmic_string": 1}


## Words for the tooltip.
static func level(v: float, words: Array) -> String:
	return words[clampi(int(roundf(v)), 0, words.size() - 1)]
