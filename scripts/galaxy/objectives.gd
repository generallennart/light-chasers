class_name Objectives
## The Core cue in a galaxy match: shown ONLY while a Core is out of its
## vault (taken, loose, carried, on foot). G 2026-12-09 (Q37): no goal list
## or waypoints otherwise, "this game should play too dynamically for that".
## Lobby knob "objectives" (true) turns even this off.
##
## A goal: {"kind", "text", "pos" (world Vector3, or null), "col", "mark"}.
## Each line is written for the person reading it: CARRY when your own ship
## has the Core (mark = where it must go), ESCORT when a teammate's has it
## (mark = the carrier), STOP THE THIEF when an enemy has yours.

## How a match is won, in one place: said at its start and kept on Tab.
const WIN := "Bring an enemy Core to your Outpost and hold it there until it breaks. That team is then out."


## A match about Cores that still runs, for a team that is still in it.
static func told(rules: Node, team: int) -> bool:
	return Net.settings.get("objectives", true) and rules.cores.size() > 1 and rules.winner == -2 and rules.cores.has(team) and not rules.out.has(team)


static func compute(arena: Node, galaxy: Node, rules: Node, team: int, me: Node) -> Array:
	var out: Array = []
	if rules.winner != -2 or rules.out.has(team):
		return out
	var tn := func(t: int) -> String: return Clarity.TEAM_NAMES[t % 4]
	var known: Dictionary = rules.cores_for(team)   # an enemy's own-carried Core is hidden
	# Marks: a Core's mark keeps the Core's own colour and sign wherever it is,
	# who has it is said in words ("RED CORE · Vanguard", vision 25 Dec: "RED CORE"
	# stood in blue letters aboard a blue ship). A base has its team's colour.
	var ours := Clarity.glow(team)
	# 1) Our Core.
	var mine: Dictionary = known.get(team, {})
	match str(mine.get("state", "home")):
		"dropped":
			out.append(_g("core", "RETAKE YOUR CORE: it is loose in %s" % _sys(galaxy, mine), mine.pos, ours, Galaxy.core_system(galaxy, mine), "YOUR CORE", team, "loose"))
		"carried":
			var cs = arena.ships.get(mine.carrier)
			if cs and mine.get("from", 0) != 0:
				# Taken out of the vault to hide it: nothing to fetch or bring
				# home. The Core line says where it is; teammates see the ship.
				if cs != me and cs.ship_id != arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("own", 0):
					out.append(_g("core", "GUARD YOUR CORE: aboard %s" % cs.display_name(), cs.global_position, ours, galaxy.ship_system(cs), "YOUR CORE", team, cs.mark_name()))
			elif cs and cs == me:
				# You are the one carrying it (the line used to say "ESCORT ...
				# (carried by <your own ship>)" with the mark on yourself). The
				# words say what YOU do, the mark is where it goes.
				var hb = rules.home_base(team)
				out.append(_g("core", "CARRY YOUR CORE home to your Outpost" if hb else "CARRY YOUR CORE home", hb.global_position if hb else null, ours, galaxy.ship_system(hb) if hb else -1, "YOUR OUTPOST"))
			elif cs and cs.team == team:
				out.append(_g("core", "ESCORT YOUR CORE home (carried by %s)" % cs.display_name(), cs.global_position, ours, galaxy.ship_system(cs), "YOUR CORE", team, cs.mark_name()))
			else:
				out.append(_g("core", "STOP THE THIEF: %s carries your Core" % (tn.call(cs.team) if cs else "?"), mine.pos, ours, Galaxy.core_system(galaxy, mine), "YOUR CORE", team, "with %s" % tn.call(cs.team) if cs else ""))
		"captured":
			out.append(_g("core", "RETAKE YOUR CORE from the %s vault: %d:%02d left" % [tn.call(int(mine.holder)), int(mine.countdown) / 60, int(mine.countdown) % 60], mine.pos, ours, Galaxy.core_system(galaxy, mine), "YOUR CORE", team, "in %s's vault" % tn.call(int(mine.holder))))
		"on_foot":
			out.append(_g("core", "A BOARDER HAS YOUR CORE: stop them inside your base", mine.pos, ours, Galaxy.core_system(galaxy, mine), "YOUR CORE", team, "with a boarder"))
	# 2) Enemy Cores.
	var own := out.size()
	for t in known:
		var c: Dictionary = known[t]
		if int(t) == team:
			continue
		var theirs: String = "%s CORE" % tn.call(int(t))
		if c.state == "dropped":
			out.append(_g("core", "GRAB THE %s CORE: loose in %s" % [tn.call(int(t)), _sys(galaxy, c)], c.pos, Clarity.glow(int(t)), Galaxy.core_system(galaxy, c), theirs, int(t), "loose"))
		elif c.state == "carried":
			var cs = arena.ships.get(c.carrier)
			if cs and cs == me:
				var b = rules.home_base(team)
				# Before the other enemy Cores: what I have aboard is my way now.
				out.insert(own, _g("core", "CARRY THE %s CORE to your Outpost" % tn.call(int(t)), b.global_position if b else null, ours, galaxy.ship_system(b) if b else -1, "YOUR OUTPOST"))
			elif cs and cs.team == team:
				# A teammate has it: you guard the carrier, the mark is on them.
				out.append(_g("core", "ESCORT THE %s CORE to your Outpost (carried by %s)" % [tn.call(int(t)), cs.display_name()], cs.global_position, Clarity.glow(int(t)), galaxy.ship_system(cs), theirs, int(t), cs.mark_name()))
		elif c.state == "captured" and int(c.get("holder", -1)) == team:
			# Docked at the vault it lies in, its mark would stand on your own ship;
			# the Core's line says the rest (vision, 25 Dec).
			var at_it: bool = me != null and arena.economy != null and arena.economy.docked_base(me) != null and arena.economy.docked_base(me).ship_id == int(c.get("base", 0))
			out.append(_g("core", "HOLD THE %s CORE in your vault: %d:%02d to win" % [tn.call(int(t)), int(c.countdown) / 60, int(c.countdown) % 60], null if at_it else c.pos, Clarity.glow(int(t)), Galaxy.core_system(galaxy, c), theirs, int(t), "in your vault"))
	return out


## sys: the system pos lies in (stacked systems share coordinates; the HUD
## points to the gate toward it when it is elsewhere).
## mark: the word on the goal's mark in space ("CORE" when empty).
## core: the team whose Core it is (its sign stands before the name), who: who has it.
static func _g(kind: String, text: String, pos, col: Color, sys := -1, mark := "", core := -1, who := "") -> Dictionary:
	return {"kind": kind, "text": text, "pos": pos, "col": col, "sys": sys, "mark": mark if mark != "" else kind.to_upper(), "core": core, "who": who}


## The system a Core is in: its own id (stacked systems share coordinates).
static func _sys(galaxy: Node, c: Dictionary) -> String:
	return galaxy.system(Galaxy.core_system(galaxy, c)).name
