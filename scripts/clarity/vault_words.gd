class_name VaultWords
extends RefCounted
## An Outpost's vault that shuts (vision, 29 Dec, specs/vault-shut-plan.md): while an
## enemy frigate or bigger is near, a hit on it counts about a third (BattleStations).
## Facts, never an order; told to who sees that Outpost. A ship they cannot see is
## never named as the reason.

const COUNTS := "hits count about a third"
const AGAIN := 60.0   # s open: the next time it shuts is another raid

var _shut := {}       # base id -> game time I last saw it shut


static func has(s: Node, part: int) -> bool:
	return part >= 0 and part < s.types.size() and s.types[part] == "vault" and s.hp[part] > 0.0 and BattleStations.has(s)


## A part's name, the vault's with its state: "VAULT · SHUT".
static func part_name(s: Node, part: int, arena: Node) -> String:
	var n := Clarity.part_name(s.types[part]).to_upper()
	return n + (" · SHUT" if BattleStations.on(s, arena) else " · OPEN") if has(s, part) else n


static func is_shut(s: Node, part: int, arena: Node) -> bool:
	return has(s, part) and BattleStations.on(s, arena)


## Three bars over the vault's sign while it is shut: told by form.
static func bars(ci: CanvasItem, r: Rect2) -> void:
	for k in 3:
		var bar := Rect2(r.position.x, r.position.y + r.size.y * (0.12 + 0.3 * k), r.size.x, maxf(2.0, r.size.y * 0.16))
		ci.draw_rect(bar.grow(1.0), Color(0.02, 0.03, 0.06, 0.9))
		ci.draw_rect(bar, Color.WHITE)


## The line about the aimed part, "" = nothing to say.
static func line(s: Node, part: int, arena: Node, team: int) -> String:
	if s.team == team or not has(s, part) or not BattleStations.on(s, arena):
		return ""
	var by := why(s, arena, team)
	return "SHUT: %s" % COUNTS if by == null else "SHUT: %s is near, %s" % [kind(by), COUNTS]


## The big ship nearest to the base that `team` knows of, null = none in sight.
static func why(base: Node, arena: Node, team: int) -> Node:
	var best: Node = null
	for s: Node in BattleStations.big_near(base, arena):
		if not Cloak.hides(s, team) and (best == null or s.global_position.distance_squared_to(base.global_position) < best.global_position.distance_squared_to(base.global_position)):
			best = s
	return best


static func kind(s: Node) -> String:
	return "a " + str(s.design.get("class", "frigate")).to_lower()


## "Ben's Vanguard", "your Vanguard" for those aboard it.
static func whose(s: Node, mine: Node) -> String:
	if s == mine:
		return "your " + s.mark_name()
	var by := int(s.get_meta("flew", 0))
	return s.mark_name() if by == 0 or not Net.players.has(by) else "%s's %s" % [Net.players[by], s.mark_name()]


## News as a vault shuts, once per raid, "" = none now. `mine` = the ship or base I am
## aboard: a raider with that Outpost as the target reads "RED VAULT SHUT: Ben's
## Vanguard is near", who is inside it "VAULT SHUT: a frigate is near, the big guns fire".
func news(arena: Node, mine: Node, now := Defs.game_time()) -> String:
	if mine == null or not mine.alive:
		return ""
	var base: Node = mine if BattleStations.has(mine) else arena.ships.get(mine.target_id)
	if base == null or not base.alive or base != mine and base.team == mine.team or not has(base, base.types.find("vault")) or not BattleStations.on(base, arena):
		return ""
	var before: float = _shut.get(base.ship_id, -INF)
	_shut[base.ship_id] = now
	if now - before <= AGAIN:
		return ""
	var by := why(base, arena, mine.team)
	if base == mine:
		return "VAULT SHUT: %sthe big guns fire" % ("" if by == null else kind(by) + " is near, ")
	var side: String = Clarity.TEAM_NAMES[base.team % Clarity.TEAM_NAMES.size()]
	return "%s VAULT SHUT: %s" % [side, COUNTS if by == null else whose(by, mine) + " is near"]
