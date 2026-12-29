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


## Its words: metres only with TAB.
static func words(s: Node, metres: String) -> String:
	return "%s · %s" % [s.mark_name(), metres] if Clarity.informed else s.mark_name()


static func corners(ci: CanvasItem, p: Vector2, r: float, col: Color) -> void:
	var k := r * 0.4
	for cx in [-1, 1]:
		for cy in [-1, 1]:
			var cc := p + Vector2(cx * (r - k), cy * (r - k))
			var a := Vector2(cx, cy).angle()
			ci.draw_arc(cc, k, a - PI * 0.25, a + PI * 0.25, 8, Color(0, 0, 0, 0.7 * col.a), DARK, true)
			ci.draw_arc(cc, k, a - PI * 0.25, a + PI * 0.25, 8, Color(col, QUIET * col.a), THIN, true)
