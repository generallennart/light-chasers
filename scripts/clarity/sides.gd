class_name Sides
## Whose ship it is, in one word and one sign (specs/pirate-trader-plan.md):
## the four teams, pirates (they shoot at you) and traders (unarmed, their ships
## carry goods). Three sides can fly a "Mosquito 1" at once, so wherever a line
## names somebody else's ship it says the side first; beside a mark TeamSign
## draws the sign.

const PIRATE := 8
const TRADER := 9
const AIM := 9.0           # degrees off your aim a trader still counts as aimed at
const TRADER_PICK := 40.0  # degrees further off the nose a trader counts for the lock, as a wreck


static func is_trader(s: Node) -> bool:
	return s != null and s.alive and int(s.team) == TRADER


## Nobody owns it and nobody flies it: a ship found in space, or one of a team that is
## out. No enemy: nobody's grey, no corners, no bar; a click still fires at it (vision, 29 Dec).
static func is_free(s: Node) -> bool:
	return s != null and s.alive and (int(s.team) == Finds.TEAM or s.has_method("left_behind") and s.left_behind())


## No threat: no corners, and every foe comes before it, in the lock and the window.
static func harmless(s: Node) -> bool:
	return is_trader(s) or is_free(s)


## A mark's words: "RED Ranger", and for a ship nobody owns "ABANDONED Pathfinder · free to take".
static func mark(s: Node) -> String:
	return s.mark_name() + (" · free to take" if is_free(s) else "")


## "RED", "pirate", "trader"; "" for a ship that belongs to nobody.
static func word(team: int) -> String:
	if team >= 0 and team < Clarity.TEAM_NAMES.size():
		return Clarity.TEAM_NAMES[team]
	return {PIRATE: "pirate", TRADER: "trader"}.get(team, "")


## A name in a line of text: "RED Mosquito 1", "pirate Mosquito 2".
static func named(s: Node, name := "") -> String:
	return ("%s %s" % [word(int(s.team)), s.mark_name() if name == "" else name]).strip_edges()


## The same where a line begins with it: "Pirate Shuttle Dart 1 IS A WRECK".
static func opens(s: Node, name := "") -> String:
	var t := named(s, name)
	return t.left(1).to_upper() + t.substr(1)


## A title: teams show by their sign and colour, pirates and traders in words
## too: "PIRATE Shuttle Mosquito 2".
static func titled(s: Node) -> String:
	if is_free(s):   # the title begins with ABANDONED (Clarity.target_word)
		return ("%s %s" % [str(s.design.get("class", "")), s.mark_name().trim_prefix("ABANDONED ")]).strip_edges()
	return ("%s %s" % ["" if int(s.team) < 4 else word(int(s.team)).to_upper(), s.mark_title()]).strip_edges()


## The trader you aim at: nobody is nearer to your aim. 0 = none. Its name and
## sign show even in the heaviest fight, to be read before the shot.
static func aimed_trader(from: Vector3, aim: Vector3, ships: Array) -> int:
	var best := 0
	var best_off := deg_to_rad(AIM)
	for s: Node in ships:
		var off: float = (s.global_position - from).angle_to(aim)
		if off < best_off:
			best_off = off
			best = s.ship_id if is_trader(s) else 0
	return best


## In a fight a trader has no name either, unless you want it.
static func steps_back(s: Node, target_id: int, aimed: int) -> bool:
	return is_trader(s) and Clarity.fight_now and not Clarity.informed and s.ship_id != target_id and s.ship_id != aimed


## [[metres, ship id], ...]: every foe before the first trader or free ship, near before far.
static func foes_first(list: Array, ships: Dictionary) -> void:
	list.sort_custom(func(a: Array, b: Array) -> bool:
		var ta := harmless(ships[a[1]])
		return a[0] < b[0] if ta == harmless(ships[b[1]]) else not ta)
