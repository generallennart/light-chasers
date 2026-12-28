class_name FabSound
extends RefCounted
## The fabricator, by ear (specs/sound-posts-fabricator-plan.md, 8 and 9):
##   - it works: one stroke of a press each time the head comes down (FabArt.show
##     calls stroke), in its room and through the next wall
##   - ready: its tray slides out, once, the whole ship long: somebody must fetch it

const HEAR := 15.0
const WALL := 5.0      # m a wall adds

static var _duck := 0.0


## Aboard, on foot, the head of the press at `at` comes down.
static func stroke(s: Node, at: Vector3) -> void:
	var arena: Node = s.arena_node
	if DisplayServer.get_name() == "headless" or arena == null or arena._aboard() != s.ship_id \
			or int(arena.crew.get(arena.multiplayer.get_unique_id(), {}).get("walk", 0)) != s.ship_id:
		return
	var ear: Vector3 = arena._ear_in(s)
	var far := ear.distance_to(at) + (0.0 if ShipInterior.line_of_sight(s, ear, at) else WALL)
	if far < HEAR:
		Sfx.through_hull("fab_press", s.to_global(at), far, s, _duck + linear_to_db(1.0 - smoothstep(HEAR * 0.4, HEAR, far)))


static func step(arena: Node, duck: float) -> void:
	_duck = duck
	var s = arena.ships.get(arena._aboard())
	if s == null or not s.alive:
		return
	for i in s.get_meta("fabs", {}):
		var out := int(Fabricator.state(s, i).get("out", 0))
		var key := "snd_fab_%d" % i
		if out > int(s.get_meta(key, out)):
			var at: Vector3 = s.cell_pos(i)
			Sfx.through_hull("fab_ready", s.to_global(at), arena._ear_in(s).distance_to(at), s, duck)
		s.set_meta(key, out)
