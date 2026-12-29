class_name AshFront
extends Node3D
## The flare star's ash front (vision 29 Dec, specs/flare-star-plan.md; real:
## clumps of dust race outward round the flaring red dwarf AU Microscopii).
## Every flare blows a wall of ash off the belt; it rolls outward until it passes
## a gate. In it others see you only within Phenomena.SOOT_SIGHT, a shot or a
## mining laser shows you to all for 5 s (VoidSight, the ore clusters' rule). It
## slows, hurts and carries nobody, and it is NO shade from a flare. The gates
## take turns. The rule is here once, for host, clients, map and labels; the
## node draws it with the dust arm's shader (WindArm).
## Host state per system: s.ash = {"t0": when it blew, "n": how many before it}.

const NAME := "ASH FRONT"
const OUT_S := 180.0          # s from the belt to its gate
const WIDE := 100.0           # degrees
const THICK := 0.15           # system radii (10 km on today's maps)
const BORN_S := 8.0           # s it takes to rise ...
const PAST := [15.0, 55.0]    # ... and to thin out after its middle has reached the gate: gone before the next flare (240 s)
const FROM := 0.5             # where it starts without a belt, system radii
const ROLL := 420.0          # m/s its billows roll back over it: it travels to the eye, too
const TELL_S := 10.0          # the host tells everyone again this often (whoever joins late)
const COL := Color(0.93, 0.7, 0.6)


static func here(s: Dictionary) -> bool:
	return str(s.get("type", "")) == "flare" and not s.get("jumps", {}).is_empty()


## The gate (as the system it leads to) that front number n passes.
static func gate(s: Dictionary, n: int) -> int:
	var to: Array = s.jumps.keys()
	to.sort()
	return int(to[(absi(hash([int(s.get("seed", 0)), "ash"])) % to.size() + n) % to.size()])


static func next_gate(s: Dictionary) -> int:
	return gate(s, int(s.get("ash", {}).get("n", -1)) + 1)


## The front now: {ang: its middle's angle, r, half: half its thickness, gate,
## speed (m/s), left: s until its middle is at the gate, k: 0..1 how full}; {} = none.
static func at_time(s: Dictionary, t: float) -> Dictionary:
	var a: Dictionary = s.get("ash", {})
	if a.is_empty() or t < float(a.t0):
		return {}
	var to := gate(s, int(a.n))
	var p: Vector3 = s.jumps[to]
	var R := GalaxyGen.radius_of(s)
	var r0 := R * FROM
	for f in s.features:
		if str(f.kind) == "belt" and f.has("mid"):
			r0 = float(f.mid)
	var goal := Vector2(p.x, p.z).length()
	r0 = minf(r0, goal * 0.7)
	var speed := (goal - r0) / OUT_S
	var age := t - float(a.t0)
	var half := R * THICK * 0.5
	var k := smoothstep(0.0, BORN_S, age) * (1.0 - smoothstep(PAST[0], PAST[1], age - OUT_S))
	if k <= 0.0:
		return {}
	return {"ang": atan2(p.z, p.x), "r": r0 + speed * age, "half": half * k, "gate": to, "speed": speed, "left": OUT_S - age, "k": k,
		"half_h": R * Galaxy.PLANE_H * Galaxy.EDGE_STOP * 1.25}


## Half its thickness this far round from its middle: a crescent.
static func half_at(f: Dictionary, off: float) -> float:
	var u := off / deg_to_rad(WIDE * 0.5)
	return float(f.half) * sqrt(maxf(0.0, 1.0 - u * u))


## 0..1: how much of it is at a system-local point.
static func at(s: Dictionary, local: Vector3, t: float) -> float:
	if not s.has("ash"):
		return 0.0
	var f := at_time(s, t)
	if f.is_empty() or absf(local.y) > float(f.half_h):
		return 0.0
	var w := half_at(f, absf(angle_difference(float(f.ang), atan2(local.z, local.x))))
	var d := absf(Vector2(local.x, local.z).length() - float(f.r))
	return 1.0 - smoothstep(0.8 * w, w, d) if w > 1.0 else 0.0


static func holds(g, ship: Node) -> bool:
	if g.phenomena == null:
		return false
	var s: Dictionary = g.system(g.ship_system(ship))
	return s.has("ash") and at(s, ship.global_position - s.offset, g.phenomena.clock()) > 0.5


## In the world: whoever is in its path reads when it comes (vision, 29 Dec), the
## others what it is. "me": the ship you are aboard, or null.
static func line(g, s: Dictionary, me: Node = null) -> String:
	var t: float = g.phenomena.clock()
	var f := at_time(s, t)
	if f.is_empty():
		return ""
	if me != null and g.system(g.ship_system(me)) == s:
		var left := reaches_in(s, me.global_position - s.offset, t)
		if left >= 0.0:
			return "%s · reaches you in %d s" % [NAME, int(left)]
	return "%s · others see you only within %s, rolls out to the gate to %s" % [NAME, Clarity.metres(Phenomena.SOOT_SIGHT), g.system(int(f.gate)).name]


## Seconds until it hides a point that it has not reached yet; -1: it never will.
static func reaches_in(s: Dictionary, local: Vector3, t: float) -> float:
	var f := at_time(s, t)
	if f.is_empty() or at(s, local, t) > 0.5:
		return -1.0
	var w := 0.9 * GalaxyGen.radius_of(s) * THICK * 0.5 * half_at(f, absf(angle_difference(float(f.ang), atan2(local.z, local.x)))) / float(f.half)
	var left := (Vector2(local.x, local.z).length() - w - float(f.r)) / float(f.speed)
	# (asked a second later: is it really there then, not past its gate and thin?)
	return left if left >= 0.0 and at(s, local, t + left + 1.0) > 0.5 else -1.0


## The pilot's plate inside it. While a flare is due it must not read as shelter.
static func plate(g, ship: Node) -> String:
	if not holds(g, ship):
		return ""
	var sid: int = g.ship_system(ship)
	if g.phenomena.flare_due(sid) >= 0.0:
		return NAME + " · hides you, no shade from the flare"
	if VoidSight.cruising(ship):
		return "%s · you cruise: others see you within %s" % [NAME, Clarity.metres(VoidSight.CRUISE_SEEN)]
	# It rolls on without you: what a pilot has to know is when to hop after it
	# (flown: two short taps of SHIFT keep any ship hidden all the way).
	var s: Dictionary = g.system(sid)
	var left := passes_in(s, ship.global_position - s.offset, g.phenomena.clock())
	return "%s · rolls past you in %d s%s" % [NAME, int(left), ", [%s] catches up, and shows you while held" % Keybinds.label("cruise").to_upper() if left < 20.0 else ""]


## Seconds until it has rolled past a point that is in it now.
static func passes_in(s: Dictionary, local: Vector3, t: float) -> float:
	var f := at_time(s, t)
	if f.is_empty():
		return 0.0
	var w := 0.9 * half_at(f, absf(angle_difference(float(f.ang), atan2(local.z, local.x))))
	return maxf(0.0, (Vector2(local.x, local.z).length() + w - float(f.r)) / float(f.speed))


# --- the picture -------------------------------------------------------------------

var sys: Dictionary = {}
var galaxy: Node
var _t := 0.0
var _wall: MeshInstance3D
var _mat := ShaderMaterial.new()
var _word: Label3D


static func make(s: Dictionary) -> AshFront:
	var n := AshFront.new()
	n.name = "AshFront"
	n.sys = s
	n._wall = MeshInstance3D.new()
	n._wall.name = "Wall"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 2.0
	cyl.radial_segments = 48
	cyl.rings = 0
	n._wall.mesh = cyl
	n._wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n._wall.layers = Clarity.LAYER_FAR
	n._wall.sorting_offset = -2.0e7   # drawn before the star's glare, as the dust arm is (WindPair)
	n._wall.set_meta("under", true)
	n._wall.set_meta("own_steps", true)
	n._wall.add_to_group("cloud_volumes")
	var m := n._mat
	m.shader = WindPair.ARM
	m.set_shader_parameter("noise_tex", PhenomenaArt.cloud_noise())
	m.set_shader_parameter("hot", Color(0.86, 0.5, 0.4))
	m.set_shader_parameter("cold", Color(0.44, 0.27, 0.23))
	var grade := func(): WindPair._grade(m, s)
	grade.call()
	n._wall.set_meta("grade", grade)
	n._wall.material_override = m
	n._wall.visible = false
	n.add_child(n._wall)
	n._word = PhenomenaArt.label("", Vector3.ZERO, COL)   # there from the start: Galaxy keeps a list of the names
	n._word.set_meta("label_zone", 1.0e7)   # the one thing here that changes: its name goes before the standing ones
	n.add_child(n._word)
	PhenomenaArt._inside_look(n._wall, 0.42, 0.7)
	n.add_child(NebulaFog.make_cap({"kind": "soot", "arm_of": n, "few": true}, Color(0.3, 0.17, 0.14), 0.62))
	return n


## How deep in it a point is (NebulaFog asks).
func depth(local: Vector3) -> float:
	return at(sys, local, _t)


func update(g: Node, t: float) -> void:
	_t = t
	var f := at_time(sys, t)
	_wall.visible = not f.is_empty()
	if f.is_empty():
		_word.text = ""
		return
	var reach := (float(f.r) + float(f.half)) * 1.12 + 4000.0
	_wall.scale = Vector3(reach, float(f.half_h) * 1.2, reach)
	var set := {"arm_ring": f.r, "arm_r0": float(f.r) - 20000.0, "arm_r1": float(f.r) + 20000.0, "arm_step": f.r, "arm_w0": f.half, "arm_w1": f.half,
		"arm_half_h": f.half_h, "arm_a2": 0.0, "arm_gas": 0.0, "arm_thin": 1.0, "arm_n": 1.0, "arm_band": Vector2.ZERO, "hole_n": 0, "turns": 0.0,
		"arm_roll": fmod((t - float(sys.ash.t0)) * ROLL, 1.0e6), "arm_arc": Vector2(f.ang, deg_to_rad(WIDE * 0.5))}
	for k in set:
		_mat.set_shader_parameter(k, set[k])
	var st := float(GalaxyGen.star_of(sys).r)
	_mat.set_shader_parameter("stars", PackedVector4Array([Vector4(0, 0, 0, st), Vector4(0, 0, 0, 1.0)]))
	var on := Vector3(cos(f.ang), 0.0, sin(f.ang)) * float(f.r)
	var mine: Node = Clarity.my_ship(g.arena, g.arena.crew.get(multiplayer.get_unique_id(), {}))
	var first := _word.text == ""
	_word.text = line(g, sys, mine)
	if "reaches you" in _word.text:
		_word.set_meta("label_first", true)
	elif _word.has_meta("label_first"):
		_word.remove_meta("label_first")
	if first:
		# A hole bends the sky without the ash, so it is drawn before it: after it, it
		# cut a dark patch into the wall behind (as in PhenomenaArt.centre).
		for w in get_parent().find_children("HoleWatch", "", true, false):
			for hm in w.get_parent().find_children("*", "MeshInstance3D", true, false):
				hm.sorting_offset = -3.0e7
	_word.position = on + Vector3.UP * float(f.half_h) * 0.12
	_word.set_meta("body_local", on)
