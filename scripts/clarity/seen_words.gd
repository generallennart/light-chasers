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
	return DARK % Clarity.metres(VoidSight.UNSEEN) if VoidSight.limit(g, s) < INF else ""


static func stands(line: String, fight: bool) -> bool:
	return line != "" and not (fight and (line.begins_with("SEEN by ") or line.begins_with(DARK.get_slice("%", 0))))
