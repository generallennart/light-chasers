class_name Objectives
## The Core cue in a galaxy match: shown ONLY while a Core is out of its
## vault (taken, loose, carried, on foot). G 2026-12-09 (Q37): no goal list
## or waypoints otherwise, "this game should play too dynamically for that".
## Lobby knob "objectives" (true) turns even this off.
##
## A goal: {"kind", "text", "pos" (world Vector3, or null), "col"}.

const RAID := Color("ffd21f")
const DEFEND := Color("ff8a4a")


static func compute(arena: Node, galaxy: Node, rules: Node, team: int, me: Node) -> Array:
	var out: Array = []
	if rules.winner != -2 or rules.out.has(team):
		return out
	var tn := func(t: int) -> String: return Clarity.TEAM_NAMES[t % 4]
	# 1) Our Core.
	var mine: Dictionary = rules.cores.get(team, {})
	match str(mine.get("state", "home")):
		"dropped":
			out.append(_g("core", "RETAKE YOUR CORE: it is loose in %s" % _sys(galaxy, mine), mine.pos, Clarity.glow(team), Galaxy.core_system(galaxy, mine)))
		"carried":
			var cs = arena.ships.get(mine.carrier)
			if cs and cs.team == team:
				out.append(_g("core", "ESCORT YOUR CORE home (carried by %s)" % cs.display_name(), cs.global_position, Clarity.glow(team), galaxy.ship_system(cs)))
			else:
				out.append(_g("core", "STOP THE THIEF: %s carries your Core" % (tn.call(cs.team) if cs else "?"), mine.pos, DEFEND, Galaxy.core_system(galaxy, mine)))
		"captured":
			out.append(_g("core", "RETAKE YOUR CORE from the %s vault: %d:%02d left" % [tn.call(int(mine.holder)), int(mine.countdown) / 60, int(mine.countdown) % 60], mine.pos, DEFEND, Galaxy.core_system(galaxy, mine)))
		"on_foot":
			out.append(_g("core", "A BOARDER HAS YOUR CORE: stop them inside your base", mine.pos, DEFEND, Galaxy.core_system(galaxy, mine)))
	# 2) Enemy Cores.
	for t in rules.cores:
		var c: Dictionary = rules.cores[t]
		if int(t) == team:
			continue
		if c.state == "dropped":
			out.append(_g("core", "GRAB THE %s CORE: loose in %s" % [tn.call(int(t)), _sys(galaxy, c)], c.pos, Clarity.glow(int(t)), Galaxy.core_system(galaxy, c)))
		elif c.state == "carried":
			var cs = arena.ships.get(c.carrier)
			if cs and cs.team == team:
				var b = rules.home_base(team)
				out.append(_g("core", "DELIVER THE %s CORE to your Outpost" % tn.call(int(t)), b.global_position if b else null, RAID, galaxy.ship_system(b) if b else -1))
		elif c.state == "captured" and int(c.get("holder", -1)) == team:
			out.append(_g("core", "HOLD THE %s CORE in your vault: %d:%02d to win" % [tn.call(int(t)), int(c.countdown) / 60, int(c.countdown) % 60], c.pos, RAID, Galaxy.core_system(galaxy, c)))
	return out


## sys: the system pos lies in (stacked systems share coordinates; the HUD
## points to the gate toward it when it is elsewhere).
static func _g(kind: String, text: String, pos, col: Color, sys := -1) -> Dictionary:
	return {"kind": kind, "text": text, "pos": pos, "col": col, "sys": sys}


## The system a Core is in: its own id (stacked systems share coordinates).
static func _sys(galaxy: Node, c: Dictionary) -> String:
	return galaxy.system(Galaxy.core_system(galaxy, c)).name
