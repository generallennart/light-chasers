class_name SeenWords
## Who has you where something hides you: the starless void, a nebula, soot, a
## comet's tail, the cloak (specs/seen-plan.md, vision 28 Dec). SEEN means one
## thing everywhere: a ship named here has you in its sight now. A foe your own
## team does not see is never named: the line must give no hidden ship away.
## With nobody in sight the line says the rule, which is always true.

const DARK := "SLOW AND DARK · seen only within %s"


## "SEEN by RED Dart, 240 m".
static func by(s: Node, o: Node) -> String:
	return "SEEN by %s, %s" % [Sides.named(o), Clarity.metres(s.global_position.distance_to(o.global_position))]


## How far off s can be seen at most where it is; INF = nothing hides it.
static func reach(g: Node, s: Node) -> float:
	var r := VoidSight.limit(g, s)
	if g.phenomena != null and not s.design.get("base", false):
		r = minf(r, g.phenomena.sight_limit(s.global_position, g.ship_system(s)))
	return r


## The nearest foe that has s in its sight and that s's own team sees; null = none.
static func watcher(g: Node, s: Node) -> Node:
	var far := reach(g, s)
	if far == INF:
		return null
	var best: Node = null
	for id: int in g.contacts.get(s.team, []):
		var o: Node = g.arena.ships.get(id)
		if o == null or not o.alive or not ShipSystems.fight_foe(s, o) or Cloak.hides(o, s.team) or Cloak.hides(s, o.team) or not g.arena.same_space(s, o):
			continue
		var d: float = s.global_position.distance_to(o.global_position)
		# Its sensors reach here too: the list of its team, for a crew without one their range.
		var has: bool = s.ship_id in g.contacts[o.team] if g.contacts.has(o.team) else d <= g.sensor_range(o)
		if d <= far and has:
			far = d
			best = o
	return best


## The pilot's line where something hides the ship; "" = nothing to say.
## In a fight neither stands: who shoots at you is on the screen already.
static func line(g: Node, s: Node) -> String:
	var o := watcher(g, s)
	if o != null:
		return by(s, o)
	return DARK % Clarity.metres(VoidSight.UNSEEN) if VoidSight.limit(g, s) == VoidSight.UNSEEN else ""


## SLOW AND DARK is news for NEWS seconds; then it rests in small letters on the crew
## line, "IN SENNIRI · slow and dark", and with Tab in the rows at the top. Docked it
## is not said at all: only that somebody sees you (vision, 28 Dec).
const NEWS := 6.0
static var _ship := 0
static var _since := 0.0
static var _last := -1.0
static var _full := ""


## The line for the plate, given the one that is true now. Asked every frame.
static func news(line: String, s: Node, docked: bool) -> String:
	if not is_dark(line):
		_full = ""
		return line
	if s == null:   # a team that is out watches: no ship of its own to be dark
		_full = ""
		return ""
	var now := Defs.game_time()
	if _full == "" or _ship != s.ship_id or now - _last > 1.0:
		_since = now
	_ship = s.ship_id
	_last = now
	_full = line
	if docked:
		_since = now - NEWS
		_full = ""
		return ""
	return line if now - _since < NEWS and not Clarity.informed else ""


static func is_dark(line: String) -> bool:
	return line.begins_with(DARK.get_slice("%", 0))


## " · slow and dark" behind the place of ship s once it is no news.
static func rests(s: Node) -> String:
	return " · slow and dark" if tab_row(s) != "" and Defs.game_time() - _since >= NEWS else ""


## The whole line, for Tab; "" = not dark.
static func tab_row(s: Node) -> String:
	return _full if s != null and _ship == s.ship_id and Defs.game_time() - _last < 1.0 else ""


static func stands(line: String, fight: bool) -> bool:
	return line != "" and not (fight and (line.begins_with("SEEN by ") or line.begins_with(DARK.get_slice("%", 0))))
