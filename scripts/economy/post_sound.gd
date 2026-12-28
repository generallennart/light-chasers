class_name PostSound
extends RefCounted
## A field post is built, by ear (specs/sound-posts-fabricator-plan.md, 2 to 6):
##   - it unfolds: a hydraulic motor, and a steel stop when a part stands (not
##     for each: they would run together)
##   - the work stops (the carrier is too far, no material): the motor runs down
##   - the last part stands: the heaviest stop, then nothing
## An addition is the same, softer. Heard aboard the post and aboard ships of its
## team beside it, through the hull; by others within HEAR who see it, outside.

const TEAM_HEAR := 160.0     # m from hull to hull; the kit works to 100
const LEAVING := 400.0       # m: a ship that runs off still hears the motor run down
const HEAR := 200.0
const OUT := -6.0            # dB, from outside
const ADDITION := -6.0       # dB, an addition against the kit
const PART_GAP := 3.0        # s between two stops
const BESIDE := 20.0         # m the hull between counts for, aboard a ship beside it
const RUN_DOWN := 2.0

static var _posts := {}      # ship_id -> {"p": player or null, "parts": still to build, "part_t": s, "in": heard aboard}


static func step(arena: Node, econ: Node, now: float, duck: float) -> void:
	var at: Dictionary = econ.view.snap.get("posts", {})
	for id in _posts.keys():
		if not at.has(id) or not arena.ships.has(id):
			_end(_posts[id])
			_posts.erase(id)
	for id: int in at:
		var s = arena.ships.get(id)
		if s != null and is_instance_valid(s):
			_step_post(arena, s, at[id], now, duck)


static func _step_post(arena: Node, s: Node, e: Dictionary, now: float, duck: float) -> void:
	var left := int(e.parts)
	var y: Dictionary = _posts.get_or_add(s.ship_id, {"p": null, "parts": left, "part_t": -100.0, "in": false})
	var had := int(y.parts)
	y.parts = left
	if left == 0 and had == 0:
		return
	var running: bool = is_instance_valid(y.p)
	var how := _heard(arena, s, running)
	if how == "":
		_end(y)
		return
	var inside := how == "in"
	if running and y["in"] != inside:
		_end(y)
	y["in"] = inside
	var dist: float = arena._ear_in(s).length() if arena._aboard() == s.ship_id else BESIDE
	var db := duck + (0.0 if e.kit or left == 0 and y.get("kit", false) else ADDITION)
	y["kit"] = bool(e.kit)
	if left == 0:
		_end(y)
		_once("post_stands", s, inside, dist, db)
		return
	if e.stopped:
		if is_instance_valid(y.p):
			Sfx.run_down(y.p, RUN_DOWN)
			y.p = null
		return
	if left < had and now - float(y.part_t) > PART_GAP:
		y.part_t = now
		_once("post_part", s, inside, dist, db)
	if not is_instance_valid(y.p):
		y.p = Sfx.loop("post_unfold_loop", s)
		if y.p == null:
			return
		if inside:
			y.p.bus = Sfx.cat_bus("crew", Sfx.BUS_IN)
	if inside:
		Sfx.set_hull(y.p, Sfx.level("post_unfold_loop") + db, dist)
	else:
		y.p.volume_db = Sfx.level("post_unfold_loop") + OUT + db


static func _once(snd: String, s: Node, inside: bool, dist: float, db: float) -> void:
	if inside:
		Sfx.through_hull(snd, s.global_position, dist, s, db)
	else:
		Sfx.play(snd, s.global_position, OUT + db, 0.0, s)


static func _end(y: Dictionary) -> void:
	if is_instance_valid(y.p):
		Sfx._fade_out(y.p, 0.15)
	y.p = null


## "in" = aboard the post or a ship of its team beside it, "out" = outside, "" = not at all.
static func _heard(arena: Node, s: Node, running: bool) -> String:
	if not s.alive:
		return ""
	if arena._aboard() == s.ship_id:
		return "in"
	var mine = arena.ships.get(arena._aboard())
	if mine != null and mine.alive and mine.team == s.team and arena.same_system(mine, s) \
			and mine.global_position.distance_to(s.global_position) < mine.radius + s.radius + (LEAVING if running else TEAM_HEAR):
		return "in"
	var ear = Ear.at(arena)
	return "out" if ear != null and (ear as Vector3).distance_to(s.global_position) < HEAR + s.radius \
		and arena.in_view_system(int(s.system)) and Clarity.fog_sees(ear, s) else ""
