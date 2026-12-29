class_name VoidSight
extends MeshInstance3D
## The starless void (vision 24 Dec): in the dark an engine at speed is the
## only light. Whoever flies faster than SLOW, or fired in the last SHOT s, is
## seen by everyone in the system: a streak in the world all the time, a mark on
## the map every MARK s. Whoever is slow shows to nobody beyond UNSEEN m. (A
## Core on board is seen by all at any speed: G's rule, the Core's own mark.)
## The rule is here once, for host, clients, bots and labels; the node draws
## the streaks.

const SLOW := 150.0      # m/s: every ship flies slower than this without cruise or boost
const UNSEEN := 300.0    # m
const SHOT := 5.0        # s a shot gives you away
const MARK := 5.0        # s between marks on the map
const TAIL := 6.0        # s of flight a streak is long
const DASHES := [[0.0, 0.42], [0.52, 0.74], [0.84, 0.96]]   # a broken line: no shot and no comet's tail looks like it
const NEAR := 400.0      # m: closer than this no streak (behind your own ship it was a white road across the view)
const FAR_K := 0.04      # ... and at least this share of its distance, so it reads right across the void
const TYPE := "rogue"
const ORE_SIGHT := 1500.0   # m: how far off a ship in an orange dwarf's ore cluster shows (vision 28 Dec) ...
                            # ... unless it fired or mined in the last SHOT s: then to all, as in the void
const CRUISE_SEEN := 2500.0  # m: whoever cruises shows this far at least, whatever hides it (vision 29 Dec):
                             # who sits there is told while there is still time to leave

var galaxy: Node
var _im := ImmediateMesh.new()
var _mat := ShaderMaterial.new()


static func here(s: Dictionary) -> bool:
	return str(s.get("type", "")) == TYPE


## In one of an orange dwarf's ore clusters (GalaxyGen._make_trio)? Speed does
## not give you away among the rock, a shot or a mining laser does.
static func in_ore(g, ship: Node) -> bool:
	var s: Dictionary = g.system(g.ship_system(ship))
	return BeltField.in_ore(s, ship.global_position - s.get("offset", Vector3.ZERO))


## What gives this ship away: "" (nothing), "cruising", "fast", "fired" or "mined".
static func loud(g, ship: Node) -> String:
	if in_ore(g, ship):
		return "" if shot_left(g, ship) <= 0.0 else "mined" if by_laser(g, ship) else "fired"
	if ship.velocity.length() > SLOW:
		return "cruising" if int(ship.get("cruise_state")) == 2 else "fast"
	return "fired" if shot_left(g, ship) > 0.0 else ""


## s until its last shot is forgotten. The host knows; clients are told.
static func shot_left(g, ship: Node) -> float:
	if g.multiplayer.is_server():
		var last := float(ship.get_meta("last_fire", -100.0))
		if in_ore(g, ship):
			last = maxf(last, float(ship.get_meta("last_mine", -100.0)))
		return maxf(0.0, SHOT - (Defs.game_time() - last))
	return maxf(0.0, absf(float(g.void_shots.get(ship.ship_id, 0.0))) - Defs.game_time())


## Was it a mining laser, not a gun, that shows it last? (Clients: a time below 0.)
static func by_laser(g, ship: Node) -> bool:
	if g.multiplayer.is_server():
		return float(ship.get_meta("last_mine", -100.0)) > float(ship.get_meta("last_fire", -100.0))
	return float(g.void_shots.get(ship.ship_id, 0.0)) < 0.0


## How far off this ship can be seen at most because of the dark.
static func limit(g, ship: Node) -> float:
	if ship.design.get("base", false):
		return INF
	if in_ore(g, ship):
		return ORE_SIGHT if loud(g, ship) == "" else INF
	if not here(g.system(g.ship_system(ship))):
		return INF
	return UNSEEN if loud(g, ship) == "" else INF


static func cruising(ship: Node) -> bool:
	return "cruise_state" in ship and int(ship.cruise_state) == 2


## How far off this ship can be seen at most, all that hides it together: the
## dark, rock and ash (limit) and clouds, soot and tails (Phenomena.sight_limit).
## The one place for sensors, bots, screens and words.
static func reach(g, ship: Node) -> float:
	var r := limit(g, ship)
	if g.phenomena != null and not ship.design.get("base", false):
		r = minf(r, g.phenomena.sight_limit(ship.global_position, g.ship_system(ship)))
	return maxf(r, CRUISE_SEEN) if cruising(ship) else r


## TRIAL, three switches for the bench (vision's three numbers, 29 Dec). All off = the
## game as it is. HEAR_M: a cruising ship is heard this far, only as the closing line,
## no contact and no lock. BY_TIME: the line comes TIME_S before it can shoot. NO_CRUISE:
## none among an ore cluster's rock, SHIFT boosts there.
static var HEAR_M := float(OS.get_environment("HEAR_M"))
static var BY_TIME := OS.get_environment("BY_TIME") == "1"
static var NO_CRUISE := OS.get_environment("NO_CRUISE") == "1"
const TIME_S := 10.0
static func hears(s: Node, e: Node) -> bool:
	return HEAR_M > 0.0 and cruising(e) and s.global_position.distance_to(e.global_position) <= HEAR_M


## The pilot's line for the plate at the top, "" outside the void (words and
## place agreed with the HUD 24 Dec).
static func line(g, rules, ship: Node) -> String:
	if not here(g.system(g.ship_system(ship))) and not in_ore(g, ship):
		return ""
	if rules != null and rules.has_method("carried_core") and rules.carried_core(ship.ship_id) >= 0:
		return "SEEN BY ALL · you carry a Core"
	match loud(g, ship):
		"cruising":
			return "SEEN BY ALL · cruising"
		"fast":
			return "SEEN BY ALL · too fast"
		"fired":
			return "SEEN BY ALL · you fired, %d s" % ceili(shot_left(g, ship))
		"mined":
			return "SEEN BY ALL · your mining laser, %d s" % ceili(shot_left(g, ship))
	return SeenWords.line(g, ship)


func _ready() -> void:
	name = "VoidStreaks"
	mesh = _im
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0
	_mat.shader = BoostTrail.SH
	_mat.set_shader_parameter("core", Color(1.0, 0.97, 0.9))
	_mat.set_shader_parameter("edge", Color(0.75, 0.85, 1.0))   # light only: whose it is, nobody can tell from here
	_mat.set_shader_parameter("width_m", 8.0)
	_mat.set_shader_parameter("min_px", 4.0)


func _process(_delta: float) -> void:
	_im.clear_surfaces()
	global_transform = Transform3D.IDENTITY
	if galaxy == null or not is_instance_valid(galaxy) or not here(galaxy.system(galaxy.view_system)):
		return
	# Seen from your own ship (the views have cameras of their own), else from
	# wherever a spectator looks.
	var own = galaxy.arena.ships.get(int(galaxy.arena.crew.get(multiplayer.get_unique_id(), {}).get("ship", 0)))
	var cam := get_viewport().get_camera_3d()
	if own == null and cam == null:
		return
	var eye: Vector3 = own.global_position if own != null else cam.global_position
	for s in galaxy.arena.ships.values():
		if not s.alive or galaxy.ship_system(s) != galaxy.view_system or s.velocity.length() <= SLOW:
			continue
		var d: float = eye.distance_to(s.global_position)
		if d < NEAR:
			continue
		var back: Vector3 = -s.velocity.normalized() * maxf(s.velocity.length() * TAIL, d * FAR_K)
		for dash: Array in DASHES:
			_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _mat)
			for i in 5:
				var u := lerpf(dash[0], dash[1], i / 4.0)
				for sd in [-1.0, 1.0]:
					_im.surface_set_normal(back.normalized())
					_im.surface_set_uv(Vector2(u, sd))
					_im.surface_set_color(Color(1, 1, 1, 1.0 - u * 0.75))
					_im.surface_add_vertex(s.global_position + back * u)
			_im.surface_end()
