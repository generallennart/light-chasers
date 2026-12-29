class_name FriendMark
extends RefCounted
## Which of these ships is my friend? One rule at every seat (vision, 29 Dec,
## specs/friend-in-the-fight-plan.md): in a fight a friend near you has thin round
## corners, quieter than any enemy's square ones, and its name only when it helps.
## In peace nothing changes: a team colour at the helm, name and corners at a gun.

const REACH := 1200.0
const AIM := 6.0        # degrees from where you aim: near the line of fire, a name helps
const THIN := 1.3
const DARK := 3.2
const QUIET := 0.72     # of the team colour


## Its corners stand: from `eye`, my ship.
static func shows(s: Node, eye: Vector3) -> bool:
	return Clarity.fight_seen and s.alive and (Clarity.informed or s.global_position.distance_to(eye) <= REACH)


static func named(s: Node, eye: Vector3, aim: Vector3) -> bool:
	return Clarity.informed or NearEnd.weak(s) or aim.length() > 0.0 and rad_to_deg(aim.angle_to(s.global_position - eye)) <= AIM


## Whose it is, always: "BEN'S Ranger" with a person of ours at the helm, else "OUR
## Ranger 1". An enemy has the same names, and in grey nothing else told them apart (vision).
static func whose(s: Node) -> String:
	if s.has_method("left_behind") and s.left_behind():
		return s.mark_name()
	var by := 0
	var arena: Node = s.arena_node
	for q in arena.crew if arena != null else {}:
		var c: Dictionary = arena.crew[q]
		if Net.players.has(q) and int(c.ship) == s.ship_id and c.seat == "helm" and float(c.get("dead", 0.0)) <= 0.0:
			by = q
	return "OUR " + s.mark_name() if by == 0 else "%s'S %s" % [str(Net.players[by]).to_upper(), s.design.name]


## Its words: in a fight metres only with TAB.
static func words(s: Node, metres: String) -> String:
	return "%s · %s" % [whose(s), metres] if Clarity.informed or not Clarity.fight_seen else whose(s)


## An arc that would lie on an enemy's frame gives way (vision). How many were drawn.
static func corners(ci: CanvasItem, p: Vector2, r: float, col: Color, foes: Array = []) -> int:
	var drawn := 0
	var k := r * 0.4
	for cx in [-1, 1]:
		for cy in [-1, 1]:
			var cc := p + Vector2(cx * (r - k), cy * (r - k))
			var box := Rect2(p + Vector2(cx, cy) * r, Vector2.ZERO).expand(cc).grow(2.0)
			if foes.any(func(f: Rect2) -> bool: return f.grow(2.0).intersects(box)):
				continue
			drawn += 1
			var a := Vector2(cx, cy).angle()
			ci.draw_arc(cc, k, a - PI * 0.25, a + PI * 0.25, 8, Color(0, 0, 0, 0.7 * col.a), DARK, true)
			ci.draw_arc(cc, k, a - PI * 0.25, a + PI * 0.25, 8, Color(col, QUIET * col.a), THIN, true)
	return drawn
