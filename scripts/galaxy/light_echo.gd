class_name LightEcho
extends RefCounted
## The cepheid's light echo (vision 24 Dec; real: RS Puppis). At its brightest
## the star sends a ring of light outward through the two broken shells of soot
## it once threw off. Soot hides whoever sits in it, until the ring comes by:
## for LIT s everyone in the system sees them. The beat never changes, so it
## can be waited for. The rule is here once, for host, clients, labels and art.

const TYPE := "cepheid"
const CROSS := 70.0      # s from the star to the edge of the system
const LIT := 6.0         # s the soot glows where the ring has passed
const WARN := 30.0       # s before: the line turns amber
const COL := Color(1.0, 0.86, 0.6)


static func here(s: Dictionary) -> bool:
	return str(s.get("type", "")) == TYPE


## s since the star was last at its brightest.
static func since(t: float) -> float:
	return fposmod(t - Phenomena.PULSE_PERIOD * 0.25, Phenomena.PULSE_PERIOD)


## How far out the ring is now (m; past the system's edge: no ring).
static func front(s: Dictionary, t: float) -> float:
	return since(t) / CROSS * GalaxyGen.radius_of(s)


## [s the light still stays on this place (0 = dark), s until it comes].
static func at(s: Dictionary, local: Vector3, t: float) -> Array:
	var due := local.length() / GalaxyGen.radius_of(s) * CROSS
	var now := since(t)
	if now >= due and now < due + LIT:
		return [due + LIT - now, 0.0]
	return [0.0, fposmod(due - now, Phenomena.PULSE_PERIOD)]


## Is this ship in the soot with the light on it?
static func lit(g, ship: Node) -> bool:
	var s: Dictionary = g.system(g.ship_system(ship))
	if not here(s) or g.phenomena == null:
		return false
	var local: Vector3 = ship.global_position - s.offset
	return float(at(s, local, g.phenomena.clock())[0]) > 0.0 and Phenomena.soot_in(s, local, g.phenomena.clock())


## The pilot's line for the plate at the top: only for someone the soot hides
## ("" elsewhere). Words, place and colours agreed with the HUD 24 Dec.
static func line(g, rules, ship: Node) -> String:
	var s: Dictionary = g.system(g.ship_system(ship))
	if not here(s) or g.phenomena == null or ship.design.get("base", false):
		return ""
	var local: Vector3 = ship.global_position - s.offset
	if not Phenomena.soot_in(s, local, g.phenomena.clock()):
		return ""
	if rules != null and rules.has_method("carried_core") and rules.carried_core(ship.ship_id) >= 0:
		return ""   # a carried Core is seen by all anyway
	var a := at(s, local, g.phenomena.clock())
	if float(a[0]) > 0.0:
		return "SEEN BY ALL · the star's light is on you, %d s" % ceili(a[0])
	return "LIGHT IN %d s · you will be seen" % ceili(a[1])


## Is this the line of someone the light reaches soon (amber)?
static func soon(t: String) -> bool:
	return t.begins_with("LIGHT IN ") and t.get_slice(" ", 2).to_int() <= int(WARN)


## Clients: the ring's place for the soot's shader (cloud_volume.gdshader),
## m from the star; negative when there is none.
static func shade(root: Node, s: Dictionary, t: float) -> void:
	var r := front(s, t)
	var w := LIT / CROSS * GalaxyGen.radius_of(s)
	for c in root.get_children():
		if not c.has_meta("echo_cloud"):
			continue
		for v in c.find_children("CloudVolume", "MeshInstance3D", true, false):
			var k := float(c.get_meta("echo_cloud")) * 1.03
			v.material_override.set_shader_parameter("echo_r", r / k)
			v.material_override.set_shader_parameter("echo_w", w / k)
		var fog := c.get_node_or_null("NebulaFog") as NebulaFog
		var cam: Camera3D = fog.seen_from() if fog else null   # the seat's own view, not the window's first camera
		if fog and fog.k > 0.0 and cam:   # and the murk round the camera, as softly
			var d: float = r - (cam.global_position - root.global_position).length()
			var g := 1.0 - (smoothstep(0.0, w, d) if d > 0.0 else smoothstep(0.0, w * 0.5, -d))
			fog.shine(COL * 0.34, g)   # bright enough to know it, dark enough for white marks
