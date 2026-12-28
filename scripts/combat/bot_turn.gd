class_name BotTurn
## A big ship's bot turns to whoever hurts it more (vision 28 Dec,
## specs/big-ship-target-plan.md). Before, a bot kept its first target until
## that was dead: the second of two attackers shot in peace.
## Frigates and bigger, never with a person aboard. PROVISIONAL knobs.

const Bot := preload("res://scripts/combat/bot.gd")
const CLASSES := ["Frigate", "Juggernaut", "Behemoth"]
const HALF := 8.0    # s after which a hit counts half
const LOOK := 5.0    # s between two looks round
const MORE := 1.5    # times the present target's harm that turns it
const STAY := 10.0   # s it keeps its new choice at least
const FLOOR := 60.0  # harm that is worth a turn at all, about one volley

static var on := not "--no-bot-turn" in OS.get_cmdline_user_args()


## A hit of `amount` (hull or shield) by the ship `by`.
static func book(s: Node, by: int, amount: float) -> void:
	if by == 0 or by == s.ship_id or amount <= 0.0 or not str(s.design.get("class", "")) in CLASSES:
		return
	var led: Dictionary = s.get_meta("harm_by", {})
	led[by] = [harm(s, by) + amount, Defs.game_time()]
	s.set_meta("harm_by", led)
	if not s.has_meta("turn_look"):
		s.set_meta("turn_look", Defs.game_time() + LOOK)   # no turn at the first shot


## What this ship did lately.
static func harm(s: Node, by: int) -> float:
	var e: Array = s.get_meta("harm_by", {}).get(by, [0.0, 0.0])
	return e[0] * pow(0.5, (Defs.game_time() - e[1]) / HALF)


## Still with the attacker it turned to: nothing else picks a target for it.
static func stays(s: Node) -> bool:
	return Defs.game_time() < float(s.get_meta("turn_until", -1.0))


## The pilot looks round: the attacker to turn to, or null.
static func look(s: Node, target: Node, arena: Node) -> Node:
	if not on or not s.has_meta("harm_by") or arena._has_human(s.ship_id):
		return null
	var now := Defs.game_time()
	if stays(s) or now < float(s.get_meta("turn_look", -1.0)):
		return null
	s.set_meta("turn_look", now + LOOK)
	var rules = arena.get("match_rules")
	if rules and (rules.carried_core(target.ship_id) >= 0 or rules._bot_state.get(s.ship_id, {}).get("goal", "") in ["escort", "carry", "mend"]):
		return null   # a thief is not let go; an escort shoots at who stops its carrier
	var best: Node = null
	var most := maxf(FLOOR, harm(s, target.ship_id) * MORE)
	for id: int in s.get_meta("harm_by"):
		var o = arena.ships.get(id)
		if o == null or o == target or not o.alive or o.team == s.team or o.stowed or not arena.same_space(s, o) or not Bot.sees(s, o, arena):
			continue
		if Bot.dist_to(s, o) > maxf(Bot.ENGAGE_RANGE, Bot.engage_range(s, "helm")):
			continue
		var h := harm(s, id)
		if h >= most:
			most = h
			best = o
	if best:
		s.set_meta("turn_until", now + STAY)
	return best
