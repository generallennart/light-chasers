class_name TeamBot
## The commander of a team with no human aboard (workstream 6): plays the
## macro loop the way a sensible team would, so bot teams farm, build and
## grow instead of sitting on their starting bank.
##
##   1. Farm first: keep FARMERS farming ships (Gleaner, then Prospector).
##   2. Then warships, bigger as the match goes on (S, M, L by minute),
##      only when the team can pay the whole ship.
##   3. A paid print that has been waiting for parts too long launches with
##      ghosts (the dock fills them in), like a player would.
## Ships it orders are flown by seat bots (not parked). Pirate and NPC teams
## are not touched. Combat and raids stay with Bot / match_rules.

const THINK_EVERY := 5.0
const FARMERS := 2
const FARMERS_RICH := 3          # with lots of rocks and no threat: more farmers
const WAR_TIERS := [[0.0, 0], [9.0, 1], [22.0, 2]]   # [minute, size index S/M/L]
const WAR_CATEGORIES := ["Offensive", "Allrounder", "Defensive", "Offensive", "Boarding"]
const LAUNCH_AFTER := 75.0       # seconds a stalled print waits before launching with ghosts
const FLEET_CAP_BASE := 3        # warships at minute 0 ...
const FLEET_CAP_PER_10MIN := 1   # ... plus one per 10 minutes


static func step(econ: Node, delta: float) -> void:
	econ.team_bot_clock += delta
	if econ.team_bot_clock < THINK_EVERY:
		return
	econ.team_bot_clock = 0.0
	var arena: Node = econ.arena
	var teams: int = arena.team_count() if arena.has_method("team_count") else 2
	for t in teams:
		if _is_bot_team(arena, t):
			_think(econ, t)


static func _is_bot_team(arena: Node, t: int) -> bool:
	if not arena._bots_allowed(t):
		return false
	var rules = arena.get("match_rules")
	if rules != null and rules.out.has(t):
		return false
	for p in arena.crew:
		if arena.crew[p].team == t:
			return false
	return true


static func _think(econ: Node, t: int) -> void:
	if econ.yard_of(t) == null:
		return
	# One paid print at a time; a stalled one launches with ghosts.
	for j in econ.prints:
		if j.team != t or j.free:
			continue
		if j.started and j.next >= j.get("core", 0) and not j.get("launch", false):
			if econ.time - float(j.get("bot_since", econ.time)) > LAUNCH_AFTER:
				econ.launch_now(t, j.design)
		return
	var farmers := 0
	var war := 0
	for id in econ.arena.ships:
		var s = econ.arena.ships[id]
		if not s.alive or s.team != t or econ.is_base(s):
			continue
		if FarmBot.wants(s, econ):
			farmers += 1
		else:
			war += 1
	var minute: float = econ.time / 60.0
	if farmers < FARMERS:
		_order_best(econ, t, Designs.CATEGORIES.get("Farming", []), false)
		return
	var tier := 0
	for wt in WAR_TIERS:
		if minute >= wt[0]:
			tier = wt[1]
	var cap: int = FLEET_CAP_BASE + int(minute / 10.0) * FLEET_CAP_PER_10MIN
	if war >= cap:
		# Fleet is full: one more farmer when rich, else bank for bigger ships.
		if farmers < FARMERS_RICH:
			_order_best(econ, t, Designs.CATEGORIES.get("Farming", []), true)
		return
	var cat: String = WAR_CATEGORIES[(war + t) % WAR_CATEGORIES.size()]
	var list: Array = Designs.CATEGORIES.get(cat, [])
	if list.is_empty():
		return
	# The tier's ship if it is fully affordable, else the next size down.
	for k in range(mini(tier, list.size() - 1), -1, -1):
		if _try(econ, t, list[k], true):
			return


## Farming: the biggest farmer the team can pay in full, else the smallest
## whose flying core it can pay (prints grow as income arrives).
static func _order_best(econ: Node, t: int, list: Array, full_only: bool) -> void:
	for k in range(list.size() - 1, -1, -1):
		if _try(econ, t, list[k], true):
			return
	if not full_only and not list.is_empty():
		_try(econ, t, list[0], false)


static func _try(econ: Node, t: int, design: String, need_full: bool) -> bool:
	if not DesignLib.names().has(design):
		return false
	var q: Dictionary = econ.quote(t, design)
	if not q.ok or (need_full and not q.full):
		return false
	if econ.order_print(t, design, -1):
		econ.prints[-1]["bot"] = true
		econ.prints[-1]["bot_since"] = econ.time
		return true
	return false
