extends Node
## Flight School (G 2026-12-09: "a small scenario where you start somewhere,
## have to build or fix a ship, do some quest, trade and mock fight ... a 5-10
## minute minigame-like tutorial that then branches over into free play").
##
## One offline galaxy match. The director runs the acts in order in the same
## world; each act is a list of steps. A step says one thing, shows its key,
## points at the thing and notices by itself when you did it. After the last
## act the markers fade and the match simply goes on (free play), or you leave.
## Start: menu FLIGHT SCHOOL, or `-- --offline --tutorial=0`.
## Test: add `--tutorial-autoplay [--tutorial-shots=/tmp/t] [--tutorial-act=N]`:
## plays every step with real input, prints the time per step and quits 0/1.

const Hud := preload("res://scripts/tutorial/tutor_hud.gd")
const HazardMap := preload("res://scripts/tutorial/hazard_map.gd")
const FirstMap := preload("res://scripts/tutorial/first_map.gd")
const SAVE := "user://tutorial.cfg"
const SEED := 4242
## Lobby settings the galaxy generator reads (a course with its own seed drops them).
const GEN_KNOBS := ["avoid_cool", "extra_features", "home_boost", "home_type", "hostility", "lab_start", "lethal_systems",
	"merchants", "meteor_fields", "meteor_rate", "players_scale", "retrograde_chance", "separate_starts", "system_bans",
	"system_pick", "system_pick_types", "system_weights", "varied_homes", "wormhole_kind", "wormholes"]

## The acts, in story order.
const ACTS := [
	{"id": "wake", "title": "DAMAGE CONTROL", "script": "res://scripts/tutorial/act_wake.gd"},
	{"id": "mine", "title": "THE JOB", "script": "res://scripts/tutorial/act_mine.gd"},
	{"id": "trade", "title": "THE EXCHANGE", "script": "res://scripts/tutorial/act_trade.gd"},
	{"id": "build", "title": "A GUN", "script": "res://scripts/tutorial/act_build.gd"},
	{"id": "fight", "title": "PIRATES", "script": "res://scripts/tutorial/act_fight.gd"},
]
## TRAINING (G 2026-12-18: "extra tutorials specifically catered to certain
## aspects of the game which people can then play"): one short drill per
## aspect. A course runs Flight School's acts silently up to `prefix` (their
## skip_to_here sets the world up: your Gleaner, seated, laser built), then
## its own drill acts. Net.settings.tutorial = 1 + course index (0 = Flight
## School). Aspects agreed with vision 2026-12-18.
## The one respawn sentence every lesson uses (vision: it changes when the
## respawn stations / medbay are built; keep it only here).
const RESPAWN_LINE := "Shot down? You respawn in a medbay, a clone cockpit or at your Outpost."

## "length": game minutes a first read takes, rounded up, measured by the
## reading-pace autoplay (--tutorial-autoplay --tutorial-reading prints it;
## QA r15: the list must not promise less than a drill takes).
const COURSES := [
	{"id": "flying", "title": "FLYING AND FIGHTING", "prefix": 4,
		"blurb": "Steer with the mouse, speed and stop, lock on, circle a target, fire, boost, strike when a lone pirate leaves its helm, and leave a fight you are losing.",
		"done": "You can steer, stop, lock on, circle a target to its weak side, boost, fire, and leave in time.",
		"acts": [{"id": "drill_flying", "title": "FLYING AND FIGHTING", "script": "res://scripts/tutorial/drill_flying.gd"}],
		"length": "4 min",
		"sheet": {"sub": "everything about flying your ship and fighting from the cockpit",
			"foot": "Losing? Leave when your first system breaks, with fuel in the tank: hold {jump}, lock on and back away with {S} and {cruise}. Inside 300 m their tractor stops the jump. Two ships against a bigger one: whoever reads FIRING AT YOU backs off and does not stop until the jump. The other keeps shooting.",
			"cards": [
				["SPEED AND STOP", "{W} flies you where your nose points, {S} brakes. Ships drift on when you let go: brake with {S} to stop.", "speed"],
				["STEER", "Move the {MOUSE} the way you want to turn and hold it there. Back to the middle stops the turn. To climb, point the nose up and fly; {Q} {E} only drift up / down slowly.", "turn"],
				["LOCK ON", "Lock on to choose what you hit: {RIGHT CLICK} on a ship, and your nose stays on it. {RIGHT CLICK} again lets go. Every ship that fires at you says FIRING AT YOU, your target too.", "lock"],
				["CIRCLE", "Locked on, {A} {D} fly you round it, {W} {S} closer / farther. Shields and guns often face one way: go for the back.", "circle"],
				["BOOST", "In a fight, hold {cruise} to boost: dodge or close in fast. It burns thruster power. Outside a fight the same key cruises.", "boost"],
				["FIRE", "Point your nose and fire: {CLICK}, or hold it to keep firing. The bar at the bottom fills until the next volley is ready.", "fire"],
			]}},
	{"id": "travel", "title": "TRAVEL", "prefix": 4,
		"blurb": "Cruise across a system, slow down at a jump gate, jump to the next system, start and cancel an emergency jump.",
		"done": "You can cruise, stop at a gate, jump, and start or cancel an emergency jump.",
		"acts": [{"id": "drill_travel", "title": "TRAVEL", "script": "res://scripts/tutorial/drill_travel.gd"}],
		"length": "4 min",
		"sheet": {"sub": "getting across a system and on to the next",
			"cards": [
				["CRUISE", "Point your nose first, then hold {cruise}: fast travel inside a system. Cruise turns wide and won't start in a fight.", "cruise"],
				["SLOW DOWN", "Let go of {cruise} early: cruise ends a few seconds later. {S} brakes.", "arrive"],
				["JUMP GATES", "Near a gate, tap {jump} to jump to the next system. It charges a few seconds; tap again to cancel.", "jump"],
				["EMERGENCY JUMP", "Anywhere else, hold {jump}: it goes toward the gate your nose points at. With jump fuel it takes 25 s, without 60 s. Tap {jump} to cancel; a hit on your jump drive stops it too. Near a bigger ship, lock on and back away with {S} and {cruise} while it charges: a tractor within 300 m stops the jump.", "cancel"],
			]}},
	{"id": "power", "title": "POWER AND SUPPLY", "prefix": 4,
		"blurb": "Run a battery flat, fetch a new one from the reactor, plug it in, carry shells from storage to the cannon.",
		"done": "You can keep a ship fed: batteries from the reactor, shells from storage.",
		"acts": [{"id": "drill_power", "title": "POWER AND SUPPLY", "script": "res://scripts/tutorial/drill_power.gd"}],
		"length": "2 min",
		"sheet": {"sub": "batteries, magazines and who carries them",
			"cards": [
				["BATTERY BARS", "Every gun, shield and thruster has its own battery: each block is one shot. Nothing refills by itself.", "drain"],
				["TAKE A BATTERY", "At the reactor, hold {use}: you pick up a battery. It makes a new one every few seconds.", "take"],
				["PLUG IT IN", "Carry it to the empty system and hold {use}. One battery fills it completely.", "plug"],
				["SHELLS", "Cannons and rocket launchers fire rounds from storage. Hold {use} in the storage room to pick some up.", "shells"],
				["LOAD", "Carry them to the gun and hold {use} to load its magazine.", "load"],
			]}},
	{"id": "shields", "title": "SHIELDS AND DAMAGE", "prefix": 4,
		"blurb": "Break a shield, watch it come back, see parts glow red, smoke and crack, then break a cockpit. Broken or lost.",
		"done": "You can read a ship's damage: shield, red, smoke, cracks, broken, lost.",
		"acts": [{"id": "drill_shields", "title": "SHIELDS AND DAMAGE", "script": "res://scripts/tutorial/drill_shields.gd"}],
		"length": "3 min",
		"sheet": {"sub": "how ships take hits, and how to read the damage",
			"cards": [
				["SHIELDS", "A shield bubble catches shots on its side first. It draws on its own battery; once broken it comes back after a few seconds.", "shield"],
				["RED, SMOKE, FIRE", "Hurt parts glow red, then smoke, then crack and burn. Burning means close to breaking.", "hull"],
				["THE COCKPIT", "A ship is out of the fight when its cockpit or its power source breaks (reactor; on shuttles the power core). Aim there.", "break"],
				["BROKEN OR LOST", "BROKEN: stops working, stays, the crew fixes it with {fix}. LOST: breaks off and leaves a hole; rebuild it after the fight (costs parts) or dock at your base.", "lost"],
			]}},
	{"id": "hazards", "title": "HAZARDS", "prefix": 4,
		# A saved galaxy that holds them all (hazard_map.gd): system 3 has the
		# rock ring, systems 1 and 4 the five hazards.
		"galaxy": HazardMap.RECIPE,
		"blurb": "Take a rock ring by its opening, meet a dust edge, then in and out of a nebula, an ion storm, radiation, rocks and a star's heat.",
		"done": "You can read space: the label, the map, the way round and the way out.",
		"acts": [{"id": "drill_hazards", "title": "HAZARDS", "script": "res://scripts/tutorial/drill_hazards.gd"}],
		"length": "7 min",
		"sheet": {"sub": "what's out there, and how the game tells you",
			"cards": [
				["READ THE MAP", "{M} shows every hazard by name. Big regions have openings: plan your way through those.", "map"],
				["DUST", "Cruise stops at its edge. Go round: grit hurts at speed.", "dust"],
				["ION STORMS", "Lightning switches parts off: OFF 6 s. Get out and they come back. In an ION NEBULA shields only recharge slower.", "ion"],
				["RADIATION", "Drains shields, then hurts crew: cross it fast. STAR GLARE near a hot star drains shields, never hurts crew.", "radiation"],
				["ROCKS", "Asteroid belts: cruise crawls, use an opening. Meteor fields: rocks keep coming, cruise out.", "rocks"],
				["WHAT KILLS YOU", "Stars burn you, black holes pull you in. JET, PULSAR BEAM: follow the arrow. FLARE: SHADE leads you behind a planet.", "away"],
			]}},
	{"id": "eva", "title": "BOARDING AND EVA", "prefix": 4,
		"blurb": "Out through the hatch in a suit, fly to a wreck, gather scrap, back in. How boarding an enemy works.",
		"done": "You can go outside, gather scrap and get back in.",
		"acts": [{"id": "drill_eva", "title": "BOARDING AND EVA", "script": "res://scripts/tutorial/drill_eva.gd"}],
		"length": "2 min",
		"sheet": {"sub": "going outside, and getting into other ships",
			"cards": [
				["THE HATCH", "Stand on a hatch and press {use}: you step outside. Hatches are airlocks, no air is lost.", "hatch"],
				["THE SUIT", "It flies where you look: {W}{A}{S}{D}, {ladder_up} up, {ladder_down} down. 90 s of air, and one shot kills.", "fly"],
				["SCRAP", "Hold {use} by it: its materials go into your hands. Carry them home.", "scrap"],
				["GETTING IN", "{use} near a hatch or a hole lets you in. An enemy's hatch takes 10 s to force; inside, hold {fix} to break things.", "back"],
				["DOORS", "The small signs are how a ship plan shows them. Boarders break a closed door in 3 s, a LOCKED one in 10 s. Hold {use} at your own door to lock it.", "doors"],
			]}},
	{"id": "take", "title": "TAKE A SHIP", "prefix": 4,
		"blurb": "Cross to a pirate ship, break in, clear it and hold its cockpit until it is yours.",
		"done": "You can take a ship with nobody left aboard.",
		"acts": [{"id": "drill_take", "title": "TAKE A SHIP", "script": "res://scripts/tutorial/drill_take.gd"}],
		"length": "5 min",
		"sheet": {"sub": "getting into an enemy ship, and making it yours",
			"foot": "Faster than a suit: GETTING ACROSS.",
			"cards": [
				["FORCE THE HATCH", "Press {use} at an enemy's hatch: 10 s, and you can't shoot meanwhile. A hole in the hull lets you in at once.", "force"],
				["DOORS", "Hold {fix} to break one: 3 s, a LOCKED one 10 s. You leave the hatch open, so its room loses its air.", "doors"],
				["THEIR CREW", "They sit at the stations and shoot at you. Click one, 2 hits. Shots stop at walls and shut doors.", "drones"],
				["THE COCKPIT", "Nobody of theirs left alive aboard: press {man} in the cockpit and hold it 20 s.", "sit"],
				["THEIR MEDBAY", "While it works, their dead wake in it, one every 30 s, and stop you. Hold {fix} to break it.", "medbay"],
				["YOURS", "It comes with its cargo, its ammo and its damage. Nobody comes with it: its guns need people.", "fly"],
			]}},
	{"id": "across", "title": "GETTING ACROSS", "needs": ["pod"], "whole": true, "prefix": 4,
		"blurb": "Into an enemy ship by boarding pod: see where it lands, steer it, and break the point defence that shoots it.",
		"done": "You can cross in a pod, and you know what kills it.",
		"acts": [{"id": "drill_pod", "title": "GETTING ACROSS", "script": "res://scripts/tutorial/drill_pod.gd"}],
		"length": "3 min",
		"sheet": {"sub": "three rooms that put you aboard an enemy ship",
			"cards": [
				["BOARDING POD", "In the pod room, look at the enemy until the window says LANDS ABOARD. Then {use} fires, and you ride in it.", "pod"],
				["IN FLIGHT", "You steer with the mouse, for 8 s. The line at the top says where you will hit. Miss the ship and you die.", "flight"],
				["WHAT STOPS A POD", "A shield or a rock: aim round it. Point defence: break it first, or launch the pod and fire missiles right after it. They draw its fire.", "guard"],
				["TELEPORTER", "Your pilot locks on, you stand on the pad and press {use}: up to 350 m, the big one 500 m. It lands you beside the part your ship has marked; with no part marked, anywhere aboard.", "beam"],
				["WHAT STOPS THE BEAM", "A shield between you and that part. The big teleporter gets through one small shield. Each trip takes one bar of its battery.", "blocked"],
				["DOCKING SPIKE", "Within 45 m, your nose to the enemy: {use} at the spike joins both ships. The hole is open both ways for 3 s: press {use} again and you cross.", "spike"],
			],
			"foot": "A pod or a beam takes you there, not back: take the ship, or leave by its hatch in your suit."}},
	{"id": "wreck", "title": "TAKE A WRECK", "prefix": 4,
		"blurb": "Break a ship's cockpit, spare its reactor, shut it down in time, rebuild it and fly it home.",
		"done": "You can turn a wreck into your ship.",
		"acts": [{"id": "drill_wreck", "title": "TAKE A WRECK", "script": "res://scripts/tutorial/drill_wreck.gd"}],
		"length": "3 min",
		"sheet": {"sub": "a dead ship with a live reactor can be yours",
			"cards": [
				["AIM FOR THE COCKPIT", "Without its cockpit a ship is dead. Armour before it has to go first. Spare its reactor: no reactor left means scrap only.", "kill"],
				["60 SECONDS", "Nobody controls the reactor now, so it blows in 60 s. The light shows a way in.", "hot"],
				["SHUT IT DOWN", "Hold {use} at the reactor for 5 s. Then the wreck is safe and there is no hurry.", "down"],
				["WHAT IS MISSING", "One line names the next part: hold {fix} at it. Material comes from its hold, then from your ships and base within 100 m.", "mend"],
				["YOURS", "Press {man} in the cockpit and stay 20 s. Its builders can do the same, so bring a friend.", "fly"],
			]}},
	{"id": "finding", "title": "FINDING THINGS", "prefix": 4,
		"blurb": "The globe, the system map and the galaxy map: find what's near and what's far.",
		"done": "You can find your way: globe, maps, labels.",
		"acts": [{"id": "drill_finding", "title": "FINDING THINGS", "script": "res://scripts/tutorial/drill_finding.gd"}],
		"length": "2 min",
		"sheet": {"sub": "where things are, near and far",
			"cards": [
				["THE GLOBE", "Top left: you're the white dart. Ahead is the far side, behind the near side. Spiky = enemy, ball = friend.", "globe"],
				["SYSTEM MAP", "{M}: the star, worlds, stations, hazards and you. Hold {TAB} and point at a mark: what it is and what your team last saw there.", "note"],
				["GALAXY MAP", "{M} again: every system and the gates between them. {M} once more closes it.", "galmap"],
				["NEBULAE", "Nobody sees far in one, you neither: ships fade out. Scanners don't reach in. A good place to hide.", "nebula"],
				["SCANNERS", "A scanner part shows the inside of ships close by: rooms, crew, damage.", "scanners"],
				["THE CORE", "If your Core is lost, a marker shows where it is, through gates too.", "core"],
			]}},
	{"id": "mining", "title": "MINING AND TRADE", "prefix": 1,
		"blurb": "Take a contract at the Exchange, mine ore from a rock, swap a battery on the way, sell and buy.",
		"done": "You can earn: mine, carry, sell and buy.[?field_post Your team can also put up a forward base, a FIELD POST: see its sheet.]",
		"acts": [{"id": "mine", "title": "THE JOB", "script": "res://scripts/tutorial/act_mine.gd"},
			{"id": "trade", "title": "THE EXCHANGE", "script": "res://scripts/tutorial/act_trade.gd"}],
		"length": "4 min",
		"sheet": {"sub": "earning materials and money",
			"foot": "Raiders come while you mine? Hold {jump} at once, lock one on ({RIGHT CLICK}) and back away with {S} and {cruise} while it charges: a tractor within 300 m stops the jump. No distance is safe standing still.",
			"cards": [
				["THE ROCK", "Fly close to a rock and stop: the mining laser reaches 150 m.", "stop"],
				["THE LASER", "Nose on the rock and it cuts by itself; {N} switches mining off and on. Loose ore floats free. Aimed by hand from a control room it cuts faster.", "laser"],
				["THE COLLECTOR", "Ore near your ship is pulled aboard into storage: one kind per room.", "collect"],
				["ARRIVE", "Stop in the Exchange's ring: a contract whose goods you carry pays out, and you can trade. Docked at your own base, the hold unloads by itself.", "dock"],
				["TRADING", "{Y} opens the station panel: sell ore, buy what's cheap here. CONTRACTS pay a delivery about %d times its goods, to the first team that brings them. Your yard at home lists them too." % int(Merchants.DELIVER_PAY), "trade"],
				["MONEY AT HOME", "Your base earns Scrip by itself, %d a minute, and %d more for each of you who is at home. {Y} there also buys and sells materials, always at a worse price than an Exchange." % [int(HomeMarket.TEAM_PER_MIN), int(HomeMarket.HOME_PER_MIN)], "home", {"needs": "passive_money"}],
			]}},
	{"id": "match", "title": "THE MATCH", "prefix": 4,
		"blurb": "Your Outpost, the Core in its vault, and how a team goes out. Carry your own Core home.",
		"done": "You know what a match is about: keep your Core, take theirs.",
		"acts": [{"id": "drill_match", "title": "THE MATCH", "script": "res://scripts/tutorial/drill_match.gd"}],
		"length": "5 min",
		"sheet": {"sub": "what you play for",
			"cards": [
				["YOUR OUTPOST", "Your team's base: repairs ships close by, keeps spare ships, and holds your Core in its vault.[?lookout Docked there, {Y}, page Your base, sells a Lookout: it tells you of raiders when they come through a gate.]", "outpost"],
				["THE CORE", "A loose Core is marked in space and on every map. Touch it to take it aboard and fly it to your Outpost. It slows the ship carrying it.", "loose"],
				["THE VAULT", "Every Outpost keeps its Core in a vault. Break an enemy vault: their Core drops loose. Bring a frigate and it shuts, hits count about a third: corvettes alone find it open. Or board, hold {use} at it for 5 s and carry it off.", "vault"],
				["TAKING THEIRS", "Bring their Core to your Outpost: they get 5 minutes to take it back, or they're out. " + RESPAWN_LINE, "steal"],
				["HOW IT ENDS", "A team is out when an enemy holds its Core at home for 5 minutes, or after 5 minutes with no ship and no Outpost with a working yard. Last team standing wins.", "end"],
				["WHO DOES WHAT", "One flies. Others man the guns: one seat can fire several. Somebody carries batteries and shells and mends. Alone in a ship for two? Lock on, stand up: the autopilot holds the distance while you fire the big gun yourself.", "who"],
			]}},
	{"id": "vault", "title": "THE VAULT", "prefix": 4,
		"blurb": "Take your own Core out of your vault, then theirs out of theirs, on foot.",
		"done": "You can take a Core out by hand, yours or theirs.",
		"acts": [{"id": "drill_vault", "title": "THE VAULT", "script": "res://scripts/tutorial/drill_vault.gd"}],
		"length": "3 min",
		"sheet": {"sub": "taking a Core out by hand",
			"cards": [
				["WALK IN", "Docked at your Outpost, press {Y} and pick Walk into the Outpost.", "walk"],
				["YOUR CORE ABOARD", "Hold {use} at your vault for 5 s: the Core goes aboard your ship and enemies can't see it there. A choice, never a must.", "own"],
				["THEIR VAULT", "Get in by a hole or a hatch, hold {use} at their vault for 5 s. The whole match is told.", "grab"],
				["CARRY IT OUT", "Walk to an outer room or a hole with your ship within 150 m: the Core goes aboard. Then home.", "carry"],
				["BACK IT GOES", "If the carrier falls, or leaves with no ship near, their Core is back in the vault.", "back"],
			]}},
	{"id": "hold", "title": "HOLD YOUR OUTPOST", "prefix": 4,
		"blurb": "Two raiders come while you are home alone: the guns, the reactor, the mending.",
		"done": "You can hold your Outpost until friends are home.",
		"acts": [{"id": "drill_hold", "title": "HOLD YOUR OUTPOST", "script": "res://scripts/tutorial/drill_hold.gd"}],
		"length": "4 min",
		"sheet": {"sub": "raiders come and you are home alone",
			"cards": [
				["GET IN", "Docked at your Outpost, press {Y} and pick Walk into the Outpost. A lone ship at the dock is lost within a minute.", "walk"],
				["A GUN FIRST", "Follow the arrow: it leads to a gun that reaches a raider now. No arrow? No gun reaches them: wait near one. Command deck lost: shields and most guns go off. A gun you sit at still fires.", "gun"],
				["THE REACTOR", "What burns or has no air where you stand comes first, then the reactor: the guns need it. The rest waits until they are gone.", "reactor"],
				["HELP MUST COME", "You gain time, no more. Your friends read YOUR OUTPOST UNDER ATTACK wherever they are: they must come home. If your Core is taken, you have 5 minutes from when it lies in their Outpost.", "home"],
			]}},
	{"id": "first", "title": "FIRST MATCH", "prefix": 4, "whole": true, "galaxy": FirstMap.RECIPE,
		"blurb": "A short whole match, one goal after another, to its win. Best after FLYING, TRAVEL, MINING and THE VAULT.",
		"done": "You played a whole match and won it. Next: a real one, with friends or alone.",
		"acts": [{"id": "drill_first", "title": "FIRST MATCH", "script": "res://scripts/tutorial/drill_first.gd"}],
		"length": "20 min"},
	{"id": "gunnery", "title": "GUNNERY", "prefix": 4,
		"blurb": "Man a cannon turret: aim, fire, lock a moving target and lead it, zoom, gun view and target window.",
		"done": "You can aim a turret, fire, lock a target and lead it.",
		"acts": [{"id": "drill_gunnery", "title": "GUNNERY", "script": "res://scripts/tutorial/drill_gunnery.gd"}],
		"length": "2 min",
		"sheet": {"sub": "manning a gun station: everything the gunner does",
			"cards": [
				["AIM", "Move the {MOUSE}: the gun turns with it. The dashed edge is as far as it turns; past it the sight says OUT OF ARC and which way the pilot should turn.", "aim"],
				["FIRE", "{CLICK}, or hold it to fire each volley as soon as it's charged. The bar shows the charge.", "fire"],
				["LEAD", "{T} locks the nearest enemy and marks where to aim: shells take time to fly.", "lock"],
				["ZOOM", "Hold {RIGHT CLICK} to zoom in on far targets.", "zoom"],
				["TWO VIEWS", "{Z} swaps gun view (aim where the gun points) and target window (the enemy up close). Shots go to the part you point at. {RIGHT CLICK} in the window marks one: they all go to it.", "view"],
				["BREAK IT", "Hold {CLICK} with the crosshair on the lead mark until the drone breaks apart.", "kill"],
			]}},
	{"id": "beams", "title": "BEAMS", "prefix": 4,
		"blurb": "Fire a Halberd and see what a shield does to it, turn your own shield to one, then run a beam array without cooking it.",
		"done": "You can fire a Halberd, take a cut on your shield, and keep a beam array cool.",
		"acts": [{"id": "drill_beams", "title": "BEAMS", "script": "res://scripts/tutorial/drill_beams.gd"}],
		"length": "4 min",
		"sheet": {"sub": "the Halberd cuts once, the beam array burns on",
			"cards": [
				["HALBERD", "One cut through a line of rooms, at most %d %% of a room. {CLICK} winds it up for 3 s, then it goes where the gun points." % roundi(Defs.HALBERD_CUT * 100.0), "stroke"],
				["SEE IT COMING", "Aimed at you, its line shows for 3 s. Turn your shield to it: one layer halves the cut, two layers stop it.", "aimed"],
				["BEAM ARRAY", "Emitters (sun) make the beam, prisms (triangle) make it stronger, the beam muzzle (arrow) is where it leaves.", "pieces"],
				["TOUCHING, OR NOTHING", "Pieces work only while they touch. NOT JOINED marks one that touches no part of the array.", "joined"],
				["STRONGER, BUT HOTTER", "Two emitters and one prism: 60 damage a second for 20 s. Two prisms: 80 for 10 s. Then it shuts down until someone holds {fix} at it.", "hotter"],
				["WHAT BLOWS IT UP", "Losing the muzzle, or any piece while it is hot. It hurts the rooms beside it: keep the cockpit away.", "blast"],
			]}},
	{"id": "bombs", "title": "BOMBS", "prefix": 4, "needs": ["firebomb", "breachbomb", "ward"], "whole": true,
		"blurb": "Throw a fire bomb, break out of the way of one, seal the hole a breach bomb tears, and see what a bomb ward does.",
		"done": "You know when to throw a bomb, how to dodge one and what to do when it hits.",
		"acts": [{"id": "drill_bombs", "title": "BOMBS", "script": "res://scripts/tutorial/drill_bombs.gd"}],
		"length": "4 min",
		"sheet": {"sub": "slow, and they go through any shield",
			"cards": [
				["FIRE BOMB", "Lights the room it hits, straight through any shield. It burns on until the crew puts it out.", "fire"],
				["BREACH BOMB", "Tears a hole in the room it hits, straight through any shield. The air streams out until it is sealed.", "breach"],
				["WHEN TO THROW", "A bomb only turns to a ship the thrower locked, so lock on first. Throw when that ship sits still or is busy.", "away"],
				["BREAK SIDEWAYS", "The warning shows from the throw. Locked on, hold {A} or {D} at once: a bomb turns only a little.", "dodge"],
				["PUT IT OUT, SEAL IT", "Hold {fix} at the fire or at the hole. A shut door keeps both in one room.", "seal"],
				["BOMB WARD", "Stops one bomb every %d s, anywhere on your ship. Point defence shoots them down too." % int(Defs.WARD_RECHARGE), "ward"],
			]}},
	{"id": "ram", "title": "RAM AND CHARGES", "prefix": 4, "needs": ["ram", "charge"], "whole": true,
		"blurb": "Fly a Bomber into a hull, break sideways when one runs at you, tear a hole with explosive charges, and stop a blast as a boarder.",
		"done": "You know what a ram breaks, how to dodge one, and what a charge costs.",
		"acts": [{"id": "drill_ram", "title": "RAM AND CHARGES", "script": "res://scripts/tutorial/drill_ram.gd"}],
		"length": "4 min",
		"sheet": {"sub": "ships that are weapons themselves",
			"cards": [
				["RAM", "At the very front of the ship. Hold {W} and {cruise} straight at them: over %d m/s it hurts them, not you." % int(Defs.RAM_MIN_SPEED), "ram"],
				["BREAK SIDEWAYS", "INCOMING RAM shows about 5 s ahead. Locked on, hold {A} or {D}: a ship on its run can hardly turn.", "dodge"],
				["TWO ROOMS DEEP", "A ram breaks the first two rooms it meets, no more. Keep the cockpit and the reactor out of there.[?spikes Spike plates in front give half of the blow back to the one who rams.]", "deep"],
				["CHARGES", "Hold {K} for %d s on the way in to arm them; let go before that and it stops. Armed, they go off at the touch, or the moment you let go: a hole in their ship, and your own bow gone." % int(Defs.DETONATE_HOLD), "blow"],
				["STOP IT", "Aboard, hold {fix} at one charge for %d s and the whole blast is off. Their doors stand open while they hold {K}." % int(Defs.DEFUSE_TIME), "stop"],
				["THE BOMBER", "It carries both: arm the charges on the way in, then hit them with the bow. A shot at one of its charges sets it off early.", "gone"],
			]}},
	{"id": "mines", "title": "MINES", "prefix": 4, "needs": ["mines"], "whole": true,
		"blurb": "Lay mines, see one work, then get past three of theirs.",
		"done": "You know how to hold a place with mines and how to get past them.",
		"acts": [{"id": "drill_mines", "title": "MINES", "script": "res://scripts/tutorial/drill_mines.gd"}],
		"length": "2 min",
		"sheet": {"sub": "holding a place while you are gone",
			"cards": [
				["LAY A MINE", "Press {mine}: it stays behind you and wakes after %d s. The next one takes %d s. %d per ship at most, one more takes the oldest away." % [int(Mines.WAKE), int(Mines.COOLDOWN), Mines.MAX_OUT], "lay"],
				["WHAT IT DOES", "Goes off %d m from an enemy hull and breaks one room. A raised shield takes the blow and loses a layer." % int(Mines.NEAR), "works"],
				["MINE AHEAD", "No map shows mines. Fly round, shoot them, or go slowly: point defence clears them from %d m." % int(Mines.PD_REACH), "ahead"],
			]}},
	{"id": "saw", "title": "SAW", "prefix": 4, "needs": ["saw"], "whole": true,
		"blurb": "Grapple a hull and saw a room out of it, then tear free of an enemy saw.",
		"done": "You know how to use a saw and how to shake one off.",
		"acts": [{"id": "drill_saw", "title": "SAW", "script": "res://scripts/tutorial/drill_saw.gd"}],
		"length": "2 min",
		"sheet": {"sub": "eating what you touch",
			"cards": [
				["GET CLOSE", "A saw arm reaches %d m. Hold a slow ship with the grapple first, %d m far. A raised shield stops the grapple." % [Saws.REACH * 2, int(Defs.WEAPONS.hook.range)], "hook"],
				["SAW", "Touch them with the arm and hold {saw}. It eats one part after the other, through shields and armour. A Sawfish without its arm rarely gets away: pull out before you lose it.", "saw"],
				["SAW IN YOUR SHIP", "Boost away from the arm within a second or two of the warning and you are free. When it is ahead of you, that is {S} and {cruise}. You lose the part it is in and the part behind.", "onyou"],
			]}},
	{"id": "crew", "title": "CREW AND REPAIRS", "prefix": 4,
		"blurb": "Walk your ship: mend a broken part, put out a fire, seal a hull breach, climb ladders, peek at other decks, man a station.",
		"done": "You can fix, fight fires, seal breaches, climb and man stations.",
		"acts": [{"id": "drill_crew", "title": "CREW AND REPAIRS", "script": "res://scripts/tutorial/drill_crew.gd"}],
		"length": "2 min",
		"sheet": {"sub": "walking your ship and keeping it running",
			"cards": [
				["BROKEN", "A BROKEN part stops working. Walk to it and hold {fix} until the bar is full.", "broken"],
				["FIRE", "Fire burns the parts and crew in its room. Hold {fix} in it; an extinguisher ({use} at the red cabinet) is three times faster.", "fire"],
				["HULL BREACH", "A breach lets the air out. Hold {fix} at the hole to seal it.", "breach"],
				["LADDERS", "{ladder_up} climbs to the deck above, {ladder_down} climbs down.", "ladder"],
				["PEEK", "Hold {peek_deck} or {peek_up} to see the deck below or above without climbing.", "peek"],
				["MAN A STATION", "{man} mans the station you stand at; {man} again stands you up. An empty gun does not fire. Ask a friend for a seat; your base also hires out crewmates, dear and worse than a friend.", "man"],
			]}},
	{"id": "bays", "title": "DRONE BAYS", "prefix": 4, "needs": ["drones_watch"], "whole": true,
		"blurb": "Carry a battery to the bay, start a watch drone, let it meet a boarder, then beat an enemy one.",
		"done": "You know how to start a drone, what it does for you and how to beat one.",
		"acts": [{"id": "drill_bays", "title": "DRONE BAYS", "script": "res://scripts/tutorial/drill_bays.gd"}],
		"length": "3 min",
		"sheet": {"sub": "a drone that hunts boarders, once you have started it",
			"cards": [
				["THE BAY", "Holds %d drones on racks, one works at a time. A destroyed one stays gone; a dock fills the racks again." % BayDrones.BODIES, "bay"],
				["START IT", "Carry a battery to the bay and hold {use} for %d s. A person does this, a hired crewmate never. Hold {use} again to call the drone back." % int(BayDrones.START), "start"],
				["WATCH DRONE", "Rolls to boarders and shoots them. Guards your ship until the drone is destroyed.", "watch"],
				["IT TURNS TO YOU", "Aboard their ship: it needs 1 s to take aim, then it shoots. Running past does not work, it is faster.", "turn"],
				["WHAT BEATS IT", "Shoot it, 6 hits, two people do it easily. Or break its bay, or cut the ship's power.", "beat"],
			]}},
	{"id": "hive", "title": "DRONES OUTSIDE", "prefix": 4, "needs": ["drones_guard", "drones_fight"], "whole": true,
		"blurb": "Fly the Hive: its guard drone shoots missiles, your lock sends its fighting drone, then you shoot an enemy one down.",
		"done": "You know who a fighting drone goes for, how far, and how to shoot one down.",
		"acts": [{"id": "drill_hive", "title": "DRONES OUTSIDE", "script": "res://scripts/tutorial/drill_hive.gd"}],
		"length": "3 min",
		"sheet": {"sub": "drones that fly out to protect you, or to attack",
			"cards": [
				["THE WAY OUT", "The bay's open side needs a clear line out to space. A wall in front of it keeps the drone inside.", "way"],
				["START IT", "Carry a battery to the bay and hold {use} for %d s. One drone per bay flies at a time." % int(BayDrones.START), "start"],
				["GUARD DRONE", "Flies round your ship and shoots missiles, bombs, pods and enemy drones. It never shoots at ships.", "guard"],
				["FIGHTING DRONE", "Goes for the ship your pilot locks on to. Without a lock: the nearest enemy that fired at you, never a neutral.", "fight"],
				["%d M" % int(OutDrones.REACH), "Farther away it waits at your ship and says so. Fly closer: it goes by itself.", "far"],
				["WHAT BEATS IT", "Any gun, or point defence. A new one costs %d Ferrite and %d Volatiles at a dock." % [BayDrones.COST.ferrite, BayDrones.COST.volatiles], "beat"],
			]}},
	{"id": "disrupt", "title": "DISRUPT", "prefix": 4, "needs": ["ion", "emp", "stunner"],
		"blurb": "Take a shield layer and switch parts off with the ion pulser, put a ring of a ship out with an EMP, and get hit by one yourself.",
		"done": "You know how to stop a ship without breaking it, and that what goes dark on yours comes back by itself.",
		"acts": [{"id": "drill_disrupt", "title": "DISRUPT", "script": "res://scripts/tutorial/drill_disrupt.gd"}],
		"length": "4 min",
		"sheet": {"sub": "guns that don't break a ship but stop it from working",
			"cards": [
				["ION PULSER", "Each of its 2 shots takes one shield layer, or switches one part off for 5 s: dark, with a white edge. Then that part holds out for 8 s: aim at another.", "ion", "STOPS IT: a Shield L with its 7 layers. Point defence can't."],
				["EMP LAUNCHER", "Takes all layers of the shield it hits, or switches off everything in the ring for 4 s. No damage.", "emp", "STOPS IT: point defence shoots it down."],
				["STUN EMP", "Switches off everything in the ring for 4 s and stuns everyone in it for 3 s, your own boarders too: fire first, then board.", "stun", "STOPS IT: point defence shoots it down."],
			]}},
	{"id": "hacker", "title": "HACKER", "prefix": 4, "needs": ["probe"], "whole": true,
		"blurb": "Switch off the enemy gun you choose with a probe, then tear one off your own reactor.",
		"done": "You can choose what a probe goes for, land it, and tear one off your own ship.",
		"acts": [{"id": "drill_hacker", "title": "HACKER", "script": "res://scripts/tutorial/drill_hacker.gd"}],
		"length": "2 min",
		"sheet": {"sub": "a probe that switches off the part you choose",
			"cards": [
				["CHOOSE", "At the launcher's seat, lock on ({RIGHT CLICK}), then {shells} chooses what the probe goes for: cockpit, reactor, best gun, thrusters or shield.", "choose"],
				["IT STICKS", "The part goes off for 10 s when the probe lands. Click again: 10 s more each time, 20 s apart, 3 times in all. Then it drops off.", "sticks"],
				["WHAT STOPS IT", "A standing shield throws it off. Point defence shoots it down.", "shield"],
				["ONE ON YOU", "Go to the marked part and hold {fix} for 3 s: it comes off.", "yours"],
			],
			"foot": "Alone on a Hacker? Use those 10 s to fetch batteries: your guns run dry if you stay seated."}},
	{"id": "post", "title": "FIELD POST", "needs": ["field_post"], "whole": true, "prefix": 4,
		"blurb": "A small base you build yourself: unfold the kit, add a storage, then take a silent one from an enemy.",
		"done": "You can put up a field post, add to it and take an enemy one.",
		"acts": [{"id": "drill_post", "title": "FIELD POST", "script": "res://scripts/tutorial/drill_post.gd"}],
		"length": "4 min",
		"sheet": {"sub": "a small base you build yourself",
			"cards": [
				["BUY THE KIT", "At your yard ({Y}), for 576 Ferrite and 192 Volatiles. It fills one storage room: docked, tap {kit} to load it. If your ship dies, the kit floats free and anyone can take it.", "buy"],
				["PICK A PLACE", "Near a fight, or beside ore too far from home. Not near a gate or an enemy base: the line at the top says how far. Two for each team.", "place"],
				["UNFOLD IT", "Slow down, hold {kit} for 1 s, then stay within 100 m for 60 s. Until then it can't shoot back.", "unfold"],
				["USE IT", "Dock to rearm, mend and unload your ore: the post refines it, and your yard at home can print with it. {Y} there adds guns, a shield, storage or a medbay.", "use"],
				["LANDING SITE", "Marked ground on a moon or world. Unfold on it as anywhere. The ground covers one end of the post, so nobody can attack from below.", "site"],
				["TAKE ONE", "It has guns of its own; a frigate breaks it. Once it is silent, go aboard and rebuild its reactor: alone two minutes, two people half that. Then stay 20 s. Or shoot it apart. A lost post pays nothing back.", "take"],
			]}},
	{"id": "fabricator", "title": "FABRICATOR", "needs": ["fabricator"], "whole": true, "prefix": 4,
		"blurb": "A room that turns rare matter into armour plates, dense shells and warheads.",
		"done": "You can make dense shells and plates, load and bolt them on.",
		"acts": [{"id": "drill_fab", "title": "FABRICATOR", "script": "res://scripts/tutorial/drill_fab.gd"}],
		"length": "4 min",
		"sheet": {"sub": "a room that makes gear out of rare matter",
			"cards": [
				["WHAT IT MAKES", "No menu: what you bring decides. Heavy metals make %d dense shells, which armour doesn't stop. Neutronium makes a plate for an armour block, strange matter a warhead." % int(Fabricator.RECIPES.heavy_metals.n), "makes"],
				["FEED IT", "Carry the rare matter to it and hold {use}. Ferrite comes by itself when a storage room touches the machine.", "feed"],
				["TAKE IT OUT", "%d s later it lies in the tray: hold {use} to take it. Shells go to a cannon, a warhead to its launcher. A plate makes an armour block twice as strong. %s to a ship: bolt them at the front, where you get hit first." % [int(Fabricator.JOB_TIME), ["None", "One", "Two", "Three", "Four", "Five", "Six"][FabGear.MAX_PLATES]], "ready"],
				["A HIT HURTS", "A hit on the room loses what is in the machine. What lies finished stays. Strange matter needs a raised shield around it.", "hit"],
			]}},
	{"id": "thresher", "title": "THRESHER", "needs": ["grinder"], "whole": true, "prefix": 4,
		"blurb": "A ship that eats wrecks: how to feed it, what it cannot do, and how to get off its hook.",
		"done": "You know what a Thresher eats, what it can't, and how to cut its line.",
		"acts": [{"id": "drill_thresher", "title": "THRESHER", "script": "res://scripts/tutorial/drill_thresher.gd"}],
		"length": "2 min",
		"sheet": {"sub": "a ship that eats wrecks, and people who float outside",
			"cards": [
				["GRIND A WRECK", "After a fight, hold the bow against a wreck: its scrap runs into your hold. Loose pieces near the mouth go in too.", "grind"],
				["WHAT IT CANNOT DO", "It does nothing to a ship that is whole. A wreck whose reactor is about to blow is TOO HOT: wait.", "hot"],
				["CATCH SOMEBODY", "A harpoon that passes close to an enemy in a suit takes hold and pulls them in. A lucky catch, no plan.", "catch"],
				["ON THE HOOK", "If it is you on the line: the rollers kill at a touch. Hold {fix} for 1 s to cut it.", "hooked"],
			]}},
	# BUILDING is the builder's own: Build School (guided) and its sheet
	# BuildGlance (builder thread, scripts/builder/build_glance.gd).
	{"id": "building", "title": "BUILDING", "builder": "school",
		"blurb": "Build School: parts, decks, rooms and doors, checks, crew and Command Points, then a test flight. Plays in the builder.",
		"length": "3 min"},
	{"id": "fixship", "title": "FIX THIS SHIP", "builder": "fix",
		"blurb": "Repair a broken Ranger with the checks list, then fly it. Plays in the builder.",
		"length": "3 min"},
	# A sheet without a drill: goal 3 of FIRST MATCH opens it.
	{"id": "yard", "title": "THE YARD",
		"blurb": "Your Outpost prints ships for the whole team, paid with your ore.",
		"sheet": {"sub": "how your team gets another ship",
			"cards": [
				["AT YOUR OUTPOST", "Stop beside it: you dock, and your ore goes into the team's store. Printing is paid from there.", "dock"],
				["PICK AND PRINT", "{Y} opens the yard. Pick a ship: at the right stands what it costs. Then press PRINT.", "pick"],
				["WAIT", "The yard builds while you fly. A line under the globe says how long it still takes.", "wait"],
				["TAKE IT", "{Y} again, then \"Ranger · take the helm\": you sit in its cockpit.", "take"],
				["CHANGE YOUR SHIP", "Docked at home, out of a fight: {Y}, CHANGE MY SHIP. Swap rooms, then FIT IT TO MY SHIP. Only new parts cost; old ones bring nothing back. The yard builds alone. Hold {fix} in a room not built yet and it is done sooner.", "change"],
			]}},
	# No drill either: a sleeping star is part of a system's map, not of a lesson.
	{"id": "stars", "title": "SLEEPING STARS",
		"blurb": "Dark balls in a stellar nursery. Shots wake one: a few minutes of light, in the middle of the fog.",
		"sheet": {"sub": "a light in the fog that anybody can switch on",
			"cards": [
				["SHOOT IT AWAKE", "It hides in a STELLAR NURSERY, dark and solid. Hold your guns on it: STAR WARMS counts the seconds.", "wake"],
				["GET OFF IT", "From then on it takes %d s until it burns. Awake it kills on touch: be gone by then." % int(WakeStar.COUNT), "off"],
				["ITS LIGHT", "For %d minutes the fog is gone around it, and ore is cut twice as fast there. But every team sees who is in the light." % int(WakeStar.BURN / 60.0), "light"],
				["WHO IS ALONE", "Waking it takes a ship with guns. Until that ship is back, the miner works alone in the light. An armed enemy is called at first sight: a miner who leaves then mostly gets home.", "call"],
				["HOW LONG", "The map shows how long the light still lasts. Burnt out, it can't be woken for %d minutes." % int(WakeStar.REST / 60.0), "sleep"],
			]}},
]

## Kept for the menu card (one entry: the scenario).
const CHAPTERS := [{"id": "school", "title": "FLIGHT SCHOOL", "script": "res://scripts/tutorial/tutorial.gd",
	"blurb": "Fix your ship, do a job, trade, build a gun, beat a pirate. Then keep playing."}]

const STUCK_HINT := 12.0     # seconds before the hint grows
const DONE_PAUSE := 0.9      # the green tick stays this long

var arena: Node
## The acts this run plays: Flight School's, or a training course's
## (prefix acts skipped silently, then the drill).
var acts: Array = ACTS
var course: Dictionary = {}
## A drill that teaches the emergency jump sets this (Flight School never
## lets SPACE throw you out of the lesson).
var ejump_ok := false
var act := -1
var lesson: Node
var lessons: Array = []
var steps: Array = []
var step_i := -1
var hud: Control
var autoplay := false
## --tutorial-reading (vision, QA r15): the autoplay reads every card and step
## line at a first-timer's pace before acting, and prints the drill's time in
## game minutes, rounded up: the number the TRAINING list promises.
var reading := false
const READ_WPS := 2.5        # words a second, a first read of a game card
const READ_MIN := 3.0        # seconds: even a short line gets a look
const READ_ACT := 2.0        # seconds to find the key and start doing it
## --tutorial-clumsy: autoplay first does what a first-timer might (runs to
## the fire and beats it out bare-handed before the card asks), the guard
## test for G's v0.15 "can't extinguish the fire sometimes".
var clumsy := false
var shots := ""
## --sheet-shots=DIR: clean stills (no tutor card) for the one-screen sheet,
## taken `sheet` game seconds into every step that has a "sheet" key.
var sheet_shots := ""
var free_play := false
## Shared by the acts: role -> ship id ("me" = the player's ship).
var ids := {}
var _start_act := 0
var _stop_act := 99   # test runs: --tutorial-stop=N ends after act N-1
var _t_step := 0.0
var _done_t := -1.0
var _card_ok := false
var _entered := false
var _log: Array = []
var _t0 := 0.0


static func available(i: int) -> bool:
	return i == 0


static func done_chapters() -> Array:
	var cf := ConfigFile.new()
	if cf.load(SAVE) != OK:
		return []
	return cf.get_value("progress", "done", [])


static func mark_done(id: String) -> void:
	var cf := ConfigFile.new()
	cf.load(SAVE)
	var d: Array = cf.get_value("progress", "done", [])
	if not id in d:
		d.append(id)
	cf.set_value("progress", "done", d)
	cf.save(SAVE)


static func next_chapter() -> int:
	return 0


## Before the world is built: an offline galaxy match shaped for the lesson.
func configure(settings: Dictionary) -> void:
	var c := int(settings.get("tutorial", 0)) - 1
	if c >= 0 and c < COURSES.size() and COURSES[c].has("acts"):
		course = COURSES[c]
		acts = ACTS.slice(0, int(course.prefix)) + (course.acts as Array)
		_start_act = int(course.prefix)
	for a in OS.get_cmdline_user_args():
		if a == "--tutorial-autoplay":
			autoplay = true
		elif a == "--tutorial-clumsy":
			clumsy = true
		elif a == "--tutorial-reading":
			reading = true
		elif a.begins_with("--tutorial-shots="):
			shots = a.trim_prefix("--tutorial-shots=")
		elif a.begins_with("--sheet-shots="):
			sheet_shots = a.trim_prefix("--sheet-shots=")
		elif a.begins_with("--tutorial-stop="):
			_stop_act = int(a.trim_prefix("--tutorial-stop="))
		elif a.begins_with("--tutorial-act="):
			_start_act = clampi(int(a.trim_prefix("--tutorial-act=")), 0, acts.size() - 1)
	settings.mode = "galaxy"
	if not settings.has("recipe_before"):   # the menu puts the host's own galaxy and bots back
		settings["recipe_before"] = settings.get("recipe", {})
		settings["bots_before"] = settings.get("bots", 0)
	settings.erase("recipe")
	settings.teams = 2
	settings.systems = 3
	settings.galaxy_seed = SEED
	if course.has("galaxy"):
		settings.galaxy_seed = int(course.galaxy.seed)
		settings.systems = (course.galaxy.systems as Array).size()
		settings.recipe = GalaxyLib.clean(course.galaxy)[0]
		# The map only comes out the same with the generator's own defaults:
		# a lobby choice from an earlier match must not change it.
		for k in settings.keys():
			if str(k).begins_with("abundance_") or k in GEN_KNOBS:
				settings.erase(k)
	settings.economy = true
	settings.pirates = 1
	settings.bots = 1               # the other team plays (far away) once you're free
	settings.friendly_fire = true
	settings.bot_raid_minute = 25.0  # no raid on a newcomer's first minutes


## The home system is shaped for the story: you start 1.3 km out from your
## Outpost (beyond its repair range), a small Ferrite field 500 m away, an
## Exchange (merchant station) about a kilometre further. System-local metres.
var home_sys := 0
var ship_local := Vector3.ZERO
var field_local := Vector3.ZERO
var station_local := Vector3.ZERO


func shape_galaxy(g: Dictionary) -> void:
	for s in g.systems:
		if not 0 in s.homes:
			continue
		home_sys = int(s.id)
		# Flight School happens at a calm sun: no flares, quakes or storms
		# (nothing may hurt you before the mock fight). Homes roll their type
		# now, and a hostile one would wreck the lesson.
		var st: Dictionary = load("res://scripts/galaxy/system_types.gd").T
		if not (st.get(str(s.get("type", "")), {}).get("effects", []) as Array).is_empty():
			print("[tutorial] home system type %s has hazards; Flight School uses a calm yellow star" % s.type)
			s["type"] = "common"
		var op: Vector3 = s.outposts.get(0, Vector3.ZERO)
		var out := Vector3(op.x, 0, op.z).normalized()
		var side := out.cross(Vector3.UP).normalized()
		# Story places sit OUTSIDE the Outpost (away from the star): stars are
		# ~10x bigger since the space rescale and their heat reaches near it.
		ship_local = op + out * 1300.0
		# The field goes on the side away from the jump points, so their
		# labels never sit on top of the rock you fly to.
		var worst := func(sd: Vector3) -> float:
			var d0: Vector3 = (-sd * 480.0 + out * 120.0).normalized()
			var m := PI
			for to in s.get("jumps", {}):
				m = minf(m, d0.angle_to(((s.jumps[to] as Vector3) - ship_local).normalized()))
			return m
		if float(worst.call(-side)) > float(worst.call(side)):
			side = -side
		field_local = ship_local - side * 480.0 + out * 120.0
		station_local = ship_local + side * 700.0 + out * 600.0
		s["merchant"] = true
		s["station"] = station_local
		var c := field_local
		s.rocks.append([c, 14.0, "ferrite", 900.0, "medium", -1])
		s.rocks.append([c + Vector3(40, 8, 25), 5.0, "ferrite", 260.0, "small", -1])
		s.rocks.append([c + Vector3(-30, -6, 40), 4.0, "ferrite", 220.0, "small", -1])
		# No slowing cloud (dust, nebula, radiation) over the story's places:
		# the bigger space puts them near the Outpost now.
		s.features = s.features.filter(func(f):
			if not f.has("pos") or not f.has("radius"):
				return true
			for p in [op, ship_local, station_local, field_local]:
				if (f.pos as Vector3).distance_to(p) < float(f.radius) + 500.0:
					return false
			return true)
		# Nothing else in the way of the story's places.
		var n_story: int = s.rocks.size() - 3
		for k in n_story:
			var r: Array = s.rocks[k]
			if r[4] == "large":
				continue
			for p in [op, ship_local, station_local, field_local]:
				if (r[0] as Vector3).distance_to(p) < 260.0 + float(r[1]):
					r[0] = p + ((r[0] as Vector3) - p).normalized() * (260.0 + float(r[1]))


func world(local: Vector3) -> Vector3:
	return arena.galaxy.to_world(home_sys, local)


## After the match spawned its fleets: the acts set up their ships.
func setup_host() -> void:
	for a in acts:
		var l: Node = load(a.script).new()
		l.name = "Act_" + a.id
		l.arena = arena
		l.tut = self
		add_child(l)
		lessons.append(l)
	lessons[0].setup_host()   # the player's ship exists before the player is seated


func _ready() -> void:
	hud = Hud.new()
	hud.tut = self
	var layer := CanvasLayer.new()
	_layer = layer
	layer.layer = 45   # above the game HUD (markers never hide under panels), below the trade panel
	add_child(layer)
	layer.add_child(hud)
	_begin.call_deferred()


var _layer: CanvasLayer


func _begin() -> void:
	# Let the arena seat the player and build its HUD first.
	await get_tree().create_timer(0.8).timeout
	_t0 = Time.get_ticks_msec() / 1000.0
	_gt0 = Defs.game_time()
	if _start_act > 0:
		for k in _start_act:
			if k > 0:
				act = k
				lessons[k].setup_host()
				lessons[k].set_meta("set_up", true)
			lessons[k].skip_to_here()
	_next_act(_start_act)
	if autoplay:
		_autoplay()


func _next_act(i: int) -> void:
	act = i
	if act >= acts.size() or act >= _stop_act:
		_finish()
		return
	lesson = lessons[act]
	if act > 0 and not lesson.get_meta("set_up", false):
		lesson.setup_host()
	lesson.set_meta("set_up", true)
	_drop_old_news()
	steps = lesson.steps()
	step_i = -1
	if act == _start_act:
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--tutorial-step="):   # dev: open the drill at this step id
				var at: int = steps.map(func(st): return str(st.get("id", ""))).find(a.trim_prefix("--tutorial-step="))
				step_i = maxi(at, 0) - 1
	hud.set_chapter(act, acts[act].title, steps.size())
	_next()


## Safe = nothing of yours dies (always, until free play).
func safe() -> bool:
	return not free_play and not (lesson != null and lesson.has_method("real_danger") and lesson.real_danger())


## A drill about respawning or boarding runs the match's own stations.
func real_respawns() -> bool:
	return lesson != null and lesson.has_method("real_respawns") and lesson.real_respawns()


func seat_input(s: Node, seat: String) -> bool:
	# While you learn, the other team's ships wait at home (they start playing
	# with free play); pirates (team 8) are the lesson's own.
	if lesson != null and lesson.has_method("lets_fly") and lesson.lets_fly(s):
		return false
	if not free_play and s.team != 0 and s.team < 8 and not s.design.get("base", false):
		s.inputs[seat] = {}
		return true
	for l in lessons:
		if l.seat_input(s, seat):
			return true
	return false


func before_simulate(s: Node) -> void:
	for l in lessons:
		l.before_simulate(s)


func step() -> Dictionary:
	return steps[step_i] if step_i >= 0 and step_i < steps.size() else {}


func _next() -> void:
	step_i += 1
	_t_step = 0.0
	_done_t = -1.0
	_card_ok = false
	_entered = false
	if step_i >= steps.size():
		_next_act(act + 1)
		return
	var st := step()
	if st.get("over") is bool:   # the card stands over the match's own end page (layer 80)
		_layer.layer = 81
	if st.has("enter"):
		(st.enter as Callable).call()
	_entered = true
	hud.show_step(step_i, st)


## A drill skips Flight School's first acts: their notices ("CONTRACT DONE")
## are not this lesson's news.
func _drop_prefix_notices() -> void:
	var v = arena.economy.view if arena.economy else null
	if v and is_instance_valid(v) and v.hud:
		v.hud._notices.clear()


## News the last act let in (an open panel makes it wait) is not the next one's.
func _drop_old_news() -> void:
	var v = arena.economy.view if arena.economy else null
	if v and is_instance_valid(v) and v.hud:
		v.hud._notices = v.hud._notices.filter(func(n): return not quiet(str(n[0])))
	var ctl = lesson.ctl()
	if ctl != null:
		ctl.plates.waiting = ctl.plates.waiting.filter(func(w): return not quiet(str(w.text)))
		if quiet(str(ctl.plates.now.get("text", ""))):
			ctl._notice.modulate.a = 0.0


## Match news stays out of a lesson (vision, 24 Dec): only the card and the
## hazards' own plates speak. In free play it is all there again; a lesson
## that teaches one of them names it in `news`.
const NEWS := ["SCOUTING", "FOUND in", "CONTRACT DONE"]
var news_held := 0   # test: lines held back


func holds_back(text: String) -> bool:
	if not quiet(text):
		return false
	news_held += 1
	return true


func quiet(text: String) -> bool:
	if free_play or not NEWS.any(func(n): return text.begins_with(n)):
		return false
	return not (lesson and (lesson.news as Array).any(func(n): return text.begins_with(n)))


## Test: match news that got onto the screen during a lesson.
var _news_seen := ""

func _watch_news() -> void:
	var said: Array = [lesson.ctl().notice_now()] if lesson and lesson.ctl() else []
	var v = arena.economy.view if arena.economy else null
	if v and is_instance_valid(v) and v.hud:
		said.append_array(v.hud._notices.map(func(n): return str(n[0])))
	for text in said:
		if NEWS.any(func(n): return text.begins_with(n)) and not lesson.news.any(func(n): return text.begins_with(n)):
			_news_seen = text


func card_continue() -> void:
	if step().get("card", false):
		_card_ok = true


func skip_step() -> void:
	if not free_play and step_i < steps.size() and _done_t < 0.0:
		_log.append({"act": act, "step": step_i, "skipped": true})
		if step().has("skip"):
			(step().skip as Callable).call()
		_done_t = 0.0
		hud.step_done()


func restart_chapter() -> void:
	_start(course)


## The next drill of the TRAINING list, straight from the last one's end.
func next_drill() -> void:
	var c := GlanceSheet.next_of(course)
	if c.has("builder"):
		to_builder()
	else:
		_start(c)


func _start(c: Dictionary) -> void:
	Net.settings.tutorial = 0 if c.is_empty() else 1 + COURSES.find(c)
	LoadingScreen.go(get_tree(), get_tree().current_scene.scene_file_path)


func goto_chapter(_i: int) -> void:
	restart_chapter()


func to_menu() -> void:
	Net.settings.erase("tutorial")
	Net.leave()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


## Flight School goes on in the builder: Build School, ending in a test
## flight of the ship you built (vision 2026-12-10, G's one-scenario rule).
func to_builder() -> void:
	Net.settings.erase("tutorial")
	Net.settings.erase("builder_design")
	Net.settings["builder_guide"] = true
	Net.leave()
	get_tree().change_scene_to_file("res://scenes/ship_builder.tscn")


func keep_playing() -> void:
	hud.hide_all()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	for l in lessons:
		l.tick(delta)
	ClearWay.lesson_words = ""
	if free_play or act < 0 or step_i < 0 or step_i >= steps.size() or not _entered:
		return
	# (The skipped acts' contract pays out a moment after the drill begins.)
	if not course.is_empty() and act == _start_act and step_i <= 1:
		_drop_prefix_notices()
	var st := step()
	if autoplay:
		_watch_news()
	_t_step += delta
	if _done_t >= 0.0:
		_done_t += delta
		if _done_t >= DONE_PAUSE:
			_next()
		return
	var p := -1.0
	if st.has("progress"):
		p = clampf(float((st.progress as Callable).call()), 0.0, 1.0)
	var ok: bool = _card_ok if st.get("card", false) else bool((st.check as Callable).call())
	var where = (st.marker as Callable).call() if st.has("marker") else null
	if hud.on_locked_ship(where):
		where = null   # its bracket and its name are there already
	# "way": [words, spot]: the way out of a hazard is the game's own CLEAR
	# WAY arrow, not the tutor's marker (vision 23 Dec: one family).
	if st.has("way"):
		var spot = (st.way[1] as Callable).call()
		if spot is Vector3:
			ClearWay.lesson_words = str(st.way[0])
			ClearWay.lesson_point = spot
	hud.update_step(p, where, _t_step >= STUCK_HINT)
	if ok and _t_step >= float(st.get("min_time", 0.4)):
		_log.append({"act": act, "step": step_i, "id": st.get("id", ""), "seconds": snappedf(_t_step, 0.1)})
		_done_t = 0.0
		hud.step_done()
		Clarity.sound("ui_volley_ready")


## The practice enemies of a drill are nobody's: once it is over the bots took
## them, and they shot at you while you read the last page (BOMBS, 30 Dec).
func _send_enemies_home() -> void:
	if course.is_empty() or str(course.get("id", "")) == "first":
		return
	var mine: Dictionary = lesson.me() if lesson else {}
	for s in arena.ships.values():
		if s == null or not is_instance_valid(s) or not s.alive or s.team == 0 or s.design.get("base", false):
			continue
		if (s.has_meta("tutorial_pirate") or s.has_meta("lesson_target")) and int(mine.get("ship", -1)) != s.ship_id and int(mine.get("walk", 0)) != s.ship_id:
			arena.ships.erase(s.ship_id)
			s.queue_free()


func _finish() -> void:
	free_play = true
	_send_enemies_home()
	mark_done(str(course.get("id", "school")))
	var total := Time.get_ticks_msec() / 1000.0 - _t0
	if course.is_empty():
		hud.show_free_play()
	else:
		hud.show_drill_done(course)
	print("[tutorial] done in %.0f s: %s" % [total, JSON.stringify(_log)])


# --- Autoplay: the tutorial plays itself with real input (test) ----------------------

func _autoplay() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var fails := []
	# Guard: no plate sends you to the cockpit while the lesson keeps you on foot.
	get_tree().process_frame.connect(func():
		# Guard: at a gun, the lesson holds the ship still: no NOBODY FLIES over it.
		if step_i >= 0 and step_i < steps.size() and safe() and not lessons.is_empty() and lessons[0].ctl() != null and lessons[0].ctl().walk_hud.nobody:
			var plate := "%s/%s NOBODY FLIES at a gun" % [acts[act].id, step().get("id", "?")]
			if lessons[0].seated() and not plate in fails:
				print("[tutorial] FAIL " + plate)
				fails.append(plate)
		if step_i < 0 or step_i >= steps.size() or not "job_seat" in step().get("quiet", []) or lessons.is_empty() or lessons[0].ctl() == null:
			return
		var said := "%s/%s told to go to the cockpit" % [acts[act].id, step().get("id", "?")]
		if lessons[0].ctl().walk_hud.nobody and not said in fails:
			print("[tutorial] FAIL " + said)
			fails.append(said)
		# Guard: a gun you only have to sit down at is not short of a pilot.
		var ship = lessons[0].my_ship()
		if is_instance_valid(ship) and lessons[0].walking():
			var off: String = lessons[0].ctl()._off_line(ship)
			said = "%s/%s an empty station reads '%s'" % [acts[act].id, step().get("id", "?"), off]
			if off.ends_with(": NO PILOT") and ship.seat_of[ShipInterior.tiles(ship)[ShipInterior.tile_of(lessons[0].ctl()._walk_pos)][0]] != "" and not said in fails:
				print("[tutorial] FAIL " + said)
				fails.append(said))
	while not free_play:
		if step_i < 0 or step_i >= steps.size():
			await get_tree().process_frame
			continue
		var a := act
		var i := step_i
		var st := step()
		await get_tree().create_timer(0.5).timeout
		# Guard (clarity): the tutor marker steps off key rows and HUD blocks.
		if hud and hud.has_method("marker_on_hud") and hud.marker_on_hud():
			print("[tutorial] marker on HUD at %s %s" % [acts[a].id, st.get("id", "?")])
			if str(course.get("id", "")) == "crew":
				fails.append("%s/%s marker on HUD" % [acts[a].id, st.get("id", "?")])
		if hud and hud.has_method("marker_doubled") and hud.marker_doubled():
			print("[tutorial] two arrows at %s %s" % [acts[a].id, st.get("id", "?")])
			if str(course.get("id", "")) in ["crew", "eva"]:
				fails.append("%s/%s two arrows" % [acts[a].id, st.get("id", "?")])
		# Guard (vision 28 Dec): an arrow never lies on its own words, nor the
		# words on your ship.
		if hud and hud.words_fault() != "":
			print("[tutorial] marker words %s at %s %s" % [hud.words_fault(), acts[a].id, st.get("id", "?")])
			if str(course.get("id", "")) == "first":
				fails.append("%s/%s marker words covered" % [acts[a].id, st.get("id", "?")])
		# Guard: the instruction card covers nothing. (Looked at twice: on the
		# frame it moves, the HUD still knows its old place.)
		if hud and hud.card_fault() != "":
			await get_tree().create_timer(0.3).timeout
			for _k in 24:   # it fits itself over some pictures (TutorHud._to_side), and a test machine draws few
				if hud.card_fault() == "":
					break
				await get_tree().process_frame
			if hud.card_fault() != "":
				print("[tutorial] card %s at %s %s" % [hud.card_fault(), acts[a].id, st.get("id", "?")])
				fails.append("%s/%s card covers" % [acts[a].id, st.get("id", "?")])
		# Guard (vision 23 Dec): the way out is the CLEAR WAY arrow.
		# (Up to 3 s: a drill opened at this step is still behind the cover.)
		if st.has("way") and step_i == i and not await lessons[0].until(func(): return ClearWay.plate() == "CLEAR WAY · " + str(st.way[0]), 3.0):
			fails.append("%s/%s no CLEAR WAY arrow" % [acts[a].id, st.get("id", "?")])
		await _shot("%d_%02d_%s" % [a, i, str(st.get("id", "step"))])
		if sheet_shots != "" and st.has("sheet"):
			_sheet_shot(a, i, st)
		if reading:
			await _read_pause(st)
		if st.get("card", false):
			card_continue()
		elif st.has("solve"):
			await (st.solve as Callable).call()
		var limit := float(st.get("limit", 40.0))
		var t := 0.0
		while act == a and step_i == i and t < limit and not free_play:
			await get_tree().process_frame
			t += get_process_delta_time()
		if act == a and step_i == i and not free_play:
			fails.append("%s/%s" % [acts[a].id, st.get("id", "?")])
			print("[tutorial] FAIL %s %s" % [acts[a].id, st.get("id", "?")])
			await _shot("%d_%02d_FAIL" % [a, i])
			skip_step()
			await get_tree().create_timer(DONE_PAUSE + 0.3).timeout
		else:
			print("[tutorial] ok %s %s (%.1f s after solve)" % [acts[a].id, st.get("id", "?"), t])
		# Guard: no cargo ship may cross a lesson (one rammed the SAW learner).
		if not free_play and arena.ships.values().any(func(x): return x.team == Haulers.TRADER_TEAM and str(x.design.get("name", "")) == Haulers.DESIGN):
			fails.append("%s/%s a cargo ship flies in the lesson" % [acts[a].id, st.get("id", "?")])
	await get_tree().create_timer(1.0).timeout
	await _shot("9_free_play")
	# Vision (QA r15): a drill hands the ship back with every fire out.
	# Guard: a fire lit under the done panel must be gone a moment later.
	var me = lessons[0].my_ship() if not lessons.is_empty() else null
	if not course.is_empty() and me and is_instance_valid(me):
		if not me.fires.is_empty():
			fails.append("end/ship on fire")
		if lesson and lesson.has_method("hazard_now") and lesson.hazard_now() != "":
			fails.append("end/ship left in %s" % lesson.hazard_now())
		if str(course.get("id", "")) == "hazards" and not me.cells.is_empty():
			me.fires = {me.cells[0]: 1.0}   # what the star's heat does
			var hit := -1
			for i in me.types.size():
				if not me.ghost[i] and me.max_hp[i] > 0.0:
					hit = i
					break
			if hit >= 0:
				me.set_module_hp(hit, me.max_hp[hit] * 0.5)   # what a rock does
			await get_tree().create_timer(0.5).timeout
			if not me.fires.is_empty():
				fails.append("end/fire relit under the done panel")
			if hit >= 0 and me.hp[hit] < me.max_hp[hit]:
				fails.append("end/damage under the done panel")
		print("[tutorial] end state: fires %d, hurt parts %d" % [me.fires.size(), range(me.types.size()).filter(func(i): return not me.ghost[i] and me.max_hp[i] > 0.0 and me.hp[i] < me.max_hp[i]).size()])
	if _news_seen != "":
		fails.append("end/match news over the lesson: '%s'" % _news_seen)
	if lesson and lesson.has_method("end_faults"):
		fails.append_array(lesson.end_faults())
	if reading and not course.is_empty():
		var gt := Defs.game_time() - _gt0
		print("[tutorial] READING PACE %s: %.0f s game time = %d min (rounded up); the list says %s" % [str(course.get("id", "")), gt, ceili(gt / 60.0), str(course.get("length", "?"))])
	print("[tutorial] AUTOPLAY %s in %.0f s: %s" % ["PASS" if fails.is_empty() else "FAIL",
		Time.get_ticks_msec() / 1000.0 - _t0, ", ".join(fails)])
	# --tutorial-chain: presses "Next drill" as a person does, drill after drill.
	if "--tutorial-chain" in OS.get_cmdline_user_args() and not course.is_empty() and GlanceSheet.next_of(course).has("acts"):
		print("[tutorial] CHAIN: %s, then %s" % [course.id, GlanceSheet.next_of(course).id])
		await get_tree().create_timer(hud.DONE_REST + 1.0).timeout
		hud.press_next()
		return
	get_tree().quit(0 if fails.is_empty() else 1)


var _gt0 := 0.0


## Reading pace: the step's words at READ_WPS (cards and lines), plus a beat
## to act; counted in game time, like the drill's own clock.
func _read_pause(st: Dictionary) -> void:
	var words: int = (str(st.get("title", "")) + " " + str(st.get("text", ""))).split(" ", false).size()
	var secs := maxf(READ_MIN, words / READ_WPS) + (0.0 if st.get("card", false) else READ_ACT)
	# A reader's hands rest: keys held by the last step are let go (a cruise
	# held through a long card overshot the station by kilometres).
	if not lessons.is_empty():
		var l = lessons[0]
		for k in [KEY_W, KEY_S, Keybinds.key("cruise")]:
			l.key(k, false)
	var end := Defs.game_time() + secs
	while Defs.game_time() < end:
		await get_tree().physics_frame


## A clean still for the step's sheet picture: the tutor card is hidden for
## that one frame so the picture shows only the game's own screen.
func _sheet_shot(a: int, i: int, st: Dictionary) -> void:
	await get_tree().create_timer(float(st.sheet)).timeout
	if act != a or step_i != i or DisplayServer.get_name() == "headless":
		print("[tutorial] sheet shot missed: %s" % st.get("id", "?"))
		return
	# "sheet_pre": set the scene up for the still (a gun turned past its
	# arc, a key held); "sheet_post" puts it back.
	if st.has("sheet_pre"):
		await (st.sheet_pre as Callable).call()
		if act != a or step_i != i:
			print("[tutorial] sheet shot missed: %s" % st.get("id", "?"))
			if st.has("sheet_post"):
				(st.sheet_post as Callable).call()
			return
	hud.visible = false
	# Key rows and prompts step aside unless the picture is about them
	# (vision: no cut text, so what is not the subject is not drawn).
	# "sheet_keep": any of keys, volley, window, labels, notice.
	var keep: Array = st.get("sheet_keep", [])
	var ctl = lessons[0].ctl() if not lessons.is_empty() else null
	var hide: Array = []
	if not keep.has("volley") and ctl:
		hide.append(ctl.get("_volley_bar"))
		hide.append(ctl.get("_volley_label"))
	if not keep.has("notice") and ctl:
		hide.append(ctl.get("_notice"))
	var gal = arena.get("galaxy") if arena else null
	if not keep.has("labels") and gal:
		hide.append(gal.get("_flat_ctl"))
	Clarity.sheet_bare = not keep.has("window")
	Clarity.sheet_no_aim = "aim" in st.get("sheet_hide", [])
	Clarity.sheet_no_marks = "marks" in st.get("sheet_hide", [])
	Clarity.sheet_no_clock = "clock" in st.get("sheet_hide", [])
	for k in 5:
		if not keep.has("keys"):
			Clarity.dialog_up()
		for n in hide:
			if n is CanvasItem and is_instance_valid(n):
				(n as CanvasItem).modulate.a = 0.0
				(n as CanvasItem).self_modulate.a = 0.0   # owners reset modulate each frame
		await get_tree().process_frame
	if not keep.has("keys"):
		Clarity.dialog_up()
	# "sheet_moment": awaited with the screen already bare, right before the
	# still (a hit flash lasts a few frames: the shield picture waits here).
	if st.has("sheet_moment"):
		await (st.sheet_moment as Callable).call()
		if not keep.has("keys"):
			Clarity.dialog_up()
		for n in hide:
			if n is CanvasItem and is_instance_valid(n):
				(n as CanvasItem).modulate.a = 0.0
				(n as CanvasItem).self_modulate.a = 0.0
	await RenderingServer.frame_post_draw
	var base := "%s/%s" % [sheet_shots, st.get("id", "step")]
	get_viewport().get_texture().get_image().save_png(base + ".png")
	var avoid := _hud_rects()
	for n in hide:
		if n is CanvasItem and is_instance_valid(n):
			(n as CanvasItem).modulate.a = 1.0
			(n as CanvasItem).self_modulate.a = 1.0
	Clarity.sheet_bare = false
	Clarity.sheet_no_aim = false
	Clarity.sheet_no_marks = false
	Clarity.sheet_no_clock = false
	hud.visible = true
	# What the picture is about (vision: crop tight on it, ring it): the
	# step's "sheet_focus" gives points; the first is the crop centre, each
	# one gets a callout ring. tools/guides/sheet_shots.sh reads the json.
	if st.has("sheet_focus") or st.has("sheet_out"):
		var pts: Array = (st.sheet_focus as Callable).call() if st.has("sheet_focus") else []
		var out := []
		for p in pts:
			var px = _screen_px(p)
			if px != null:
				out.append(px)
		var f := FileAccess.open(base + ".json", FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify({"size": [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y], "points": out,
				"scale": float(st.get("sheet_scale", 1.0)), "avoid": avoid, "fixed": _fixed_rects()}.merged({"out": _sheet_out(st)} if st.has("sheet_out") else {})))
	if st.has("sheet_post"):
		(st.sheet_post as Callable).call()


## "sheet_out" is a list of picture boxes, or a Callable that returns one
## at shot time (a box that follows a live HUD rect, such as the travel row).
func _sheet_out(st: Dictionary) -> Array:
	var o = st.sheet_out
	return (o as Callable).call() if o is Callable else o


## The screen-fixed HUD (panels, windows, key rows) as [x, y, w, h]: the
## sheet's HUD signature. Marks that follow ships move with the picture's
## subject and would flag every rebuild (vision: no crying wolf).
func _fixed_rects() -> Array:
	var out := []
	var rs: Array[Rect2] = []
	rs.append_array(Clarity.hud_blocks)
	rs.append_array(Clarity.card_windows)
	rs.append_array(Clarity._extra)
	for r in rs:
		var a := [r.position.x, r.position.y, r.size.x, r.size.y]
		if r.size.x > 2.0 and r.size.y > 2.0 and not out.has(a):
			out.append(a)
	return out


## Every HUD element on screen as [x, y, w, h]: the crop tool holds each
## one whole or leaves it out (vision 19 Dec: never a cut word).
func _hud_rects() -> Array:
	var vs := get_viewport().get_visible_rect().size
	var screen := Rect2(Vector2.ZERO, vs)
	var rs: Array[Rect2] = []
	rs.append_array(Clarity.hud_blocks)
	rs.append_array(Clarity.card_windows)
	rs.append_array(Clarity._marks)
	rs.append_array(Clarity._marks_prev)
	rs.append_array(Clarity._extra)
	rs.append_array(Clarity._extra_prev)
	rs.append(Clarity.target_label_rect)
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == hud:
			continue
		if n is CanvasItem and not (n as CanvasItem).visible:
			continue
		if n is CanvasItem and minf((n as CanvasItem).modulate.a, (n as CanvasItem).self_modulate.a) < 0.05:
			continue
		if n is Label or n is RichTextLabel or n is PanelContainer or n is Button:
			var r: Rect2 = (n as Control).get_global_rect()
			if r.get_area() < vs.x * vs.y * 0.3:
				rs.append(r)
		for c in n.get_children():
			stack.append(c)
	var out := []
	var card := Clarity.top_card   # the tutor card: hidden in the still
	for r in rs:
		if card.size.x > 0.0 and r.is_equal_approx(card):
			continue
		if r.size.x > 2.0 and r.size.y > 2.0 and screen.intersects(r):
			out.append([r.position.x, r.position.y, r.size.x, r.size.y])
	return out


## A sheet focus point in screen pixels [x, y, radius] (or [x, y, 0, w, h]
## for a box): a world Vector3 (radius 30), a screen Vector2 in pixels or in fractions (<= 1), a Rect2
## (its centre, radius from its size), or [point, radius].
func _screen_px(p: Variant) -> Variant:
	# {"path": [Vector3, ...]}: a drawn path (an orbit round a target), as
	# screen points; the crop tool draws it dashed with an arrow at its end.
	if p is Dictionary and (p as Dictionary).has("path"):
		var line := []
		for q in p.path:
			var v = _screen_px([q, 1.0])
			if v != null:
				line.append([v[0], v[1]])
		return {"path": line} if line.size() >= 2 else null
	var r := 30.0
	if p is Array and (p as Array).size() == 2:
		r = float(p[1])
		p = p[0]
	var vs := get_viewport().get_visible_rect().size
	if p is Vector3:
		# The main view may be a split-view sub-viewport (pilot_hud._view).
		var c = lessons[0].ctl() if not lessons.is_empty() else null
		var cam: Camera3D = get_viewport().get_camera_3d()
		var rect := Rect2(Vector2.ZERO, vs)
		var sub := vs
		if c and c._split_on() and c._split and not c._split._cams.is_empty():
			cam = c._split._cams[0]
			rect = c._split._rects[0]
			sub = c._split._subs[0].get_visible_rect().size
		elif c and c._camera:
			cam = c._camera
		if cam == null or cam.is_position_behind(p):
			return null
		var v: Vector2 = rect.position + cam.unproject_position(p) * (rect.size / sub)
		return [v.x, v.y, r]
	if p is Rect2:
		# A panel: [centre x, centre y, 0, w, h] -> a box, not a ring.
		var rr: Rect2 = (p as Rect2).grow(5.0)
		if rr.size.x < 12.0:
			return null
		var c: Vector2 = rr.get_center()
		# [Rect2, -1]: crop on it, no box (a target window is its own frame).
		return [c.x, c.y, -1.0 if r < 0.0 else 0.0, rr.size.x, rr.size.y]
	if p is Vector2:
		var v: Vector2 = p
		if v.x <= 1.0 and v.y <= 1.0:
			v *= vs
		return [v.x, v.y, r]
	return null


func _shot(tag: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless":
		return
	for k in 3:   # the names step aside for a new marker one frame later
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s_%s.png" % [shots, tag])
