class_name Scenarios
## Fleets for play-tests. The host picks one in the menu (Net.settings):
##   scenario  index into LIST
##   my_ship, enemy_ship  design names for the "Duel" scenario
##   swap      true = play the other side (team 0 gets the second fleet)
## Ships are design names (presets or saved designs, see DesignLib).

const DUEL := 1
const LIST := [
	{"name": "Classic: Vanguard + Ranger each side", "teams": [["Vanguard", "Ranger"], ["Vanguard", "Ranger"]]},
	{"name": "Duel: pick your ship and the enemy ship", "teams": [[], []]},
	{"name": "4 small ships vs Behemoth Beacon", "teams": [["Dart", "Lancer", "Wasp", "Ranger"], ["Beacon"]]},
	{"name": "Anti-shield swarm: 3 Mallets + Lancer vs Beacon", "teams": [["Mallet", "Mallet", "Mallet", "Lancer"], ["Beacon"]]},
	{"name": "Boarders vs Behemoth: Wasp + 2 Needles + Dart vs Beacon", "teams": [["Wasp", "Needle", "Needle", "Dart"], ["Beacon"]]},
	{"name": "Swarm vs brick: 3 Darts + Needle vs Redoubt", "teams": [["Dart", "Dart", "Dart", "Needle"], ["Redoubt"]]},
	{"name": "Glass vs shields: Ravager vs Redoubt", "teams": [["Ravager"], ["Redoubt"]]},
	{"name": "Boarders: Wasp + Needle vs Vanguard", "teams": [["Wasp", "Needle"], ["Vanguard"]]},
	{"name": "Juggernaut vs two frigates: Citadel vs Vanguard + Ravager", "teams": [["Vanguard", "Ravager"], ["Citadel"]]},
	{"name": "Big vs big: Beacon vs Citadel + Lancer", "teams": [["Citadel", "Lancer"], ["Beacon"]]},
	{"name": "Behemoth vs double the value: Beacon vs 2 Redoubts + 2 Ravagers", "teams": [["Redoubt", "Ravager", "Ravager", "Redoubt"], ["Beacon"]]},
	{"name": "Juggernaut + counter shuttles vs Behemoth (about 1.2x its value)", "teams": [["Citadel", "Ravager", "Mallet", "Dart"], ["Beacon"]]},
	{"name": "Fast vs fast: Mosquito + Dart vs Mosquito + Dart", "teams": [["Mosquito", "Dart"], ["Mosquito", "Dart"]]},
	{"name": "[later parts] Weapons lab: Ionizer + Halberdier + Prism + Tug vs Redoubt + Vanguard", "teams": [["Ionizer", "Halberdier", "Prism", "Tug"], ["Redoubt", "Vanguard"]]},
	{"name": "[later parts] Dirty tricks: Hacker + Firestarter + 2 Bombers vs Beacon", "teams": [["Hacker", "Firestarter", "Bomber", "Bomber"], ["Beacon"]]},
	{"name": "Economy match: mine, print, salvage (thin slice)", "teams": [[], []], "economy": true},
	{"name": "Bible-size Behemoth: Lighthouse (10,000) vs Beacon + Citadel + Ravager + Lancer", "teams": [["Beacon", "Citadel", "Ravager", "Lancer"], ["Lighthouse"]]},
	{"name": "Behemoth vs dedicated counters: Lighthouse vs 2 Siege Barges + Ravager + Lancer + Dart", "teams": [["Siege Barge", "Siege Barge", "Ravager", "Lancer", "Dart"], ["Lighthouse"]]},
]


## Economy matches start with an Outpost per team and a ship per player
## (plus spares) instead of fixed fleets (scripts/economy/). --economy forces it.
static func economy(settings: Dictionary) -> bool:
	if "--economy" in OS.get_cmdline_user_args():
		return true
	var i: int = clampi(int(settings.get("scenario", 0)), 0, LIST.size() - 1)
	return LIST[i].get("economy", false)


static func names() -> Array:
	return LIST.map(func(s): return s.name)


## [team 0 design names, team 1 design names] for the host's settings.
## Dev: --fleets=Wasp,Ranger/Wasp,Lancer puts these ships against each other.
static func fleets(settings: Dictionary) -> Array:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fleets="):
			return Array(a.trim_prefix("--fleets=").split("/")).map(func(t): return Array(t.split(",")))
	var i: int = clampi(int(settings.get("scenario", 0)), 0, LIST.size() - 1)
	var teams: Array = LIST[i].teams.duplicate(true)
	if economy(settings):
		return [[], []]
	if i == DUEL:
		# Test lab may ask for several of each (enemy count 0 = no enemy ships).
		var mine: Array = []
		var theirs: Array = []
		for k in clampi(int(settings.get("lab_my_count", 1)), 1, 4):
			mine.append(str(settings.get("my_ship", "Ranger")))
		for k in clampi(int(settings.get("lab_enemy_count", 1)), 0, 4):
			theirs.append(str(settings.get("enemy_ship", "Ranger")))
		teams = [mine, theirs]
	for t in teams:
		for k in t.size():
			if not DesignLib.has(t[k]):
				t[k] = "Ranger"
	if settings.get("swap", false):
		teams.reverse()
	return teams


## One line per side: ships, crew seats, bible value. For judging fairness.
static func describe(settings: Dictionary) -> String:
	var teams := fleets(settings)
	var lines := []
	for t in 2:
		var value := 0
		var seats := 0
		for n in teams[t]:
			var st := DesignLib.stats(DesignLib.get_design(n))
			value += int(st.value)
			seats += st.seats.size()
		lines.append("%s: %s   (%d seat%s, value %d)" % ["You" if t == 0 else "Enemy", ", ".join(teams[t]), seats, "" if seats == 1 else "s", value])
	return "\n".join(lines)
