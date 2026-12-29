class_name ShieldWords
## SHIELD HOLDS in the target window (vision, 29 Dec): your ship shoots at one side
## and that side's shield fills up again between the shots. A fact, never an order
## what to do instead. When it is so is weapons' (ShieldHolds: over the last 20 s
## more than half of the damage ended there). It stands where SHIELD DOWN stands.

const HOLDS := "SHIELD HOLDS: it refills faster than you shoot"
const EVERY := 0.25   # s between two looks
const QUIET := 8.0    # s without a hit of yours: you do not shoot, so it says nothing (longer than the slowest reload)

var said := ""        # guard
var _of := []
var _next := -INF


func of(mine: Node, t: Node, now := Defs.game_time()) -> String:
	var pair := [mine.ship_id, t.ship_id]
	if pair != _of or now >= _next or now < _next - EVERY:
		_of = pair
		_next = now + EVERY
		said = words(mine, t, now)
	return said


static func words(mine: Node, t: Node, now := Defs.game_time()) -> String:
	if t.team == mine.team or not t.alive or t.shield_max <= 0.0 or ShieldHolds.side(mine.ship_id, t) < 0:
		return ""
	return HOLDS if now - float(t.get_meta("shield_holds")[mine.ship_id].last) <= QUIET else ""
