class_name WindPair
extends Node3D
## What lies between and around two stars whose winds collide (look plan
## specs/wind-pair-look-plan.md): the SHOCK, a thin bright bowl where the two
## winds meet, bent round the smaller star, and the ARM, the dust that forms
## there and is wound outward round both as they turn. Everything runs on the
## pair's own clock (GalaxyGen.binary_pos), so the arm never slips off the stars.
## Child of the system's centre node (PhenomenaArt.centre).

const SHOCK := preload("res://assets/shaders/wind_shock.gdshader")
const ARM := preload("res://assets/shaders/wind_arm.gdshader")
const SMALL := 1            # index of the smaller star in binary_pos / Phenomena.stars
const HOLE_RIM := 2.7      # a hole's bright rim, in its horizons
const APEX := 1.5           # the bowl's tip, in radii of the smaller star from its middle
const OPEN := 2.15          # how far round the bowl reaches (rad from its tip)

var sys: Dictionary = {}
var _t := 0.0
var _shock: MeshInstance3D
var _arm: MeshInstance3D
var _second: MeshInstance3D   # a wide binary: the second sun's disc


static func make(s: Dictionary) -> WindPair:
	var n := WindPair.new()
	n.name = "WindPair"
	n.sys = s
	if s.type != "colliding_wind":   # an ordinary pair has the ring alone
		n._dust()
		return n
	var small := GalaxyGen.pair_star(s, SMALL)
	var r0 := float(small.r) * APEX
	n._shock = MeshInstance3D.new()
	n._shock.name = "Shock"
	n._shock.mesh = _bowl()
	n._shock.scale = Vector3.ONE * r0
	n._shock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n._shock.layers = Clarity.LAYER_FAR
	var m := ShaderMaterial.new()
	m.shader = SHOCK
	# Bright only where the smaller star burns you anyway (its heat band).
	m.set_shader_parameter("hot_r", float(small.heat) / r0)
	m.set_shader_parameter("noise_tex", PhenomenaArt.cloud_noise())
	m.render_priority = 1
	n._shock.material_override = m
	n.add_child(n._shock)
	n._dust()
	return n


func _dust() -> void:
	var n := self
	n._arm = MeshInstance3D.new()
	n._arm.name = "Arm"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 2.0
	cyl.radial_segments = 48
	cyl.rings = 0
	n._arm.mesh = cyl
	n._arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n._arm.layers = Clarity.LAYER_FAR
	# Always drawn first: by distance its place against the stars' glare flipped
	# as you flew past, and the glare jumped on and off.
	n._arm.sorting_offset = -2.0e7
	n._arm.set_meta("under", true)   # stays there (NebulaFog moves the others)
	n._arm.add_to_group("cloud_volumes")
	var am := ShaderMaterial.new()
	am.shader = ARM
	am.set_shader_parameter("noise_tex", PhenomenaArt.cloud_noise())
	n._arm.set_meta("own_steps", true)
	var grade := func(): _grade(am, sys)
	grade.call()
	n._arm.set_meta("grade", grade)
	if sys.has("merge_at"):
		# Two holes are big: thinned as round a star, the ring had a black hole of
		# its own. They are what the system is named after, so each shows through
		# whole, out to its bright rim, and the gas closes at once behind that.
		var st := GalaxyGen.star_of(sys)
		am.set_shader_parameter("clear_fall", 1.1)
		am.set_shader_parameter("clear_wide", Vector2(0.93, HOLE_RIM * float(st.kill) / float(st.r)))
	n._arm.material_override = am
	n.add_child(n._arm)
	if sys.has("twin"):
		_twin(am)
		return
	if _gas():
		# A companion's boiled-off gas: glowing nebula, not dust.
		am.set_shader_parameter("hot", Color(1.0, 0.66, 0.6))
		am.set_shader_parameter("cold", Color(0.66, 0.34, 0.4))
		PhenomenaArt._inside_look(n._arm, 0.42, 0.7)
		n.add_child(NebulaFog.make_cap({"kind": "nebula_emission", "arm_of": n}, Color(0.5, 0.28, 0.27), 0.62))
		n.update(0.0)
		return
	# Inside: the same tan cast and grit sheets as any dust cloud.
	PhenomenaArt._inside_look(n._arm, 0.42, 0.7)
	n.add_child(NebulaFog.make_cap({"kind": "dust", "arm_of": n}, Color(0.36, 0.28, 0.19), 0.62))
	n.update(0.0)


## A wide binary: the bank round each sun and, tilted in it, the bright sheet with
## the pattern that tells the two apart in grey: arms here, broken rings there.
const SHEET := preload("res://assets/shaders/twin_sheet.gdshader")
const TWIN_HOT := [Color(1.0, 0.76, 0.5), Color(0.74, 0.92, 1.0)]
const TWIN_COLD := [Color(0.7, 0.36, 0.26), Color(0.26, 0.5, 0.68)]
const TWIN_TILT := 0.5       # rad
## Before gas this near and bright an enemy's red bracket was gone, in grey too:
## from the street it is this dark, and as bright as from the gates from here on (m).
const TWIN_CLOSE := 0.36
const TWIN_CLOSE_M := Vector2(12000.0, 38000.0)   # past the disc's edge
func _twin(am: ShaderMaterial) -> void:
	var a: Dictionary = WindArm.of(sys).arm
	_second = _arm.duplicate()
	_second.name = "Second"
	_second.position = sys.twin
	var bm: ShaderMaterial = am.duplicate()
	_second.material_override = bm
	_second.set_meta("grade", func(): _grade(bm, sys))
	add_child(_second)
	for k in 2:
		var m: ShaderMaterial = [am, bm][k]
		m.set_shader_parameter("hot", TWIN_HOT[k])
		m.set_shader_parameter("cold", TWIN_COLD[k])
		PhenomenaArt._inside_look([_arm, _second][k], 0.42, 0.7)
		var sheet := MeshInstance3D.new()
		sheet.name = "Sheet%d" % k
		var ball := SphereMesh.new()
		ball.radial_segments = 32
		ball.rings = 12
		ball.radius = 1.0
		ball.height = 2.0
		sheet.mesh = ball
		var span := Vector2(a.disc[0], a.disc[1]) if k == 0 else Vector2(a.second.z, a.second.w)
		sheet.scale = Vector3.ONE * span.y * 1.05
		sheet.position = Vector3.ZERO if k == 0 else sys.twin
		sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sheet.layers = Clarity.LAYER_FAR
		sheet.sorting_offset = -1.9e7 + k
		var sm := ShaderMaterial.new()
		sm.shader = SHEET
		sm.set_shader_parameter("noise_tex", PhenomenaArt.cloud_noise())
		sm.set_shader_parameter("span", span * Vector2(1.0, 0.98))
		sm.set_shader_parameter("up", _leaning(sheet.position))
		sm.set_shader_parameter("ringed", float(k))
		for q in [m, sm]:
			q.set_shader_parameter("close", Vector3(span.y + TWIN_CLOSE_M.x, span.y + TWIN_CLOSE_M.y, TWIN_CLOSE))
		sm.set_shader_parameter("hot", TWIN_HOT[k])
		sm.set_shader_parameter("cold", (TWIN_COLD[k] as Color).lightened(0.15))
		sm.set_shader_parameter("seed", fmod(float(sys.get("id", 0)) * 0.37 + k * 0.21, 1.0))
		sheet.material_override = sm
		add_child(sheet)
	add_child(NebulaFog.make_cap({"kind": "nebula_emission", "arm_of": self}, Color(0.42, 0.32, 0.3), 0.62))
	update(0.0)


## How finely the banks are drawn. On Low coarser: they fill the view from the
## gates on, and that is what Low is for (vision, 24 Dec: under 30 % on top).
static func _grade(am: ShaderMaterial, sys: Dictionary) -> void:
	var low := Quality.low()
	var pair := sys.has("merge_at")   # their ring is thin on the screen
	am.set_shader_parameter("steps", (12 if pair else 6) if low else 44)
	am.set_shader_parameter("fine", 0 if low else 1)
	am.set_shader_parameter("stride", (2.2 if pair else 3.4) if low else 1.0)
	am.set_shader_parameter("full", (0.9 if pair else 0.82) if low else 0.97)


func _gas() -> bool:
	return WindArm.of(sys).get("arm", {}).has("gas")


func _tail() -> bool:
	return _gas() and not WindArm.of(sys).arm.has("band")


## The two bodies: [[place, radius], ...].
func _bodies(t: float) -> Array:
	if sys.type == "devourer":
		return [[Vector3.ZERO, float(GalaxyGen.star_of(sys).r)], [Vector3.ZERO, 1.0]]
	if sys.has("twin"):
		return [[Vector3.ZERO, float(GalaxyGen.star_of(sys).r)], [sys.twin, GalaxyGen.TWIN_SUN]]
	if _tail():
		var c: Dictionary = sys.features.filter(func(f): return str(f.kind) == "companion")[0]
		return [[Vector3.ZERO, float(GalaxyGen.star_of(sys).r)], [GalaxyGen.feature_pos(c, t), float(c.radius)]]
	var bp: Array = GalaxyGen.binary_pos(sys, t)
	var grown := lerpf(1.0, GalaxyGen.MERGED_K, clampf((t - float(sys.get("merge_at", INF))) / 3.0, 0.0, 1.0)) if sys.has("merge_at") else 1.0
	return [[bp[0], float(GalaxyGen.pair_star(sys, 0).r) * grown], [bp[1], float(GalaxyGen.pair_star(sys, 1).r) * grown]]


## How deep in the dust a point of the system is (0 outside, 1 in the middle).
func depth(local: Vector3) -> float:
	return WindArm.arm_at(sys, local, _t)


## The pair's clock now: places the bowl and turns the arm.
func update(t: float) -> void:
	_t = t
	var bodies := _bodies(t)
	var b: Vector3 = bodies[SMALL][0]
	var to_big: Vector3 = ((bodies[1 - SMALL][0] as Vector3) - b).normalized()
	if _shock:
		_shock.transform = Transform3D(Basis(to_big, Vector3.UP, to_big.cross(Vector3.UP)).scaled(Vector3.ONE * _shock.scale.x), b)
	var p := WindArm.arm_params(sys, t)
	_arm.visible = not p.is_empty()   # (a shown-off system without its map has no arm)
	if p.is_empty():
		return
	var m := _arm.material_override as ShaderMaterial
	var reach := maxf(float(p.r1) + float(p.w1) * maxf(float(p.swell), 1.0) * 1.3, float(p.get("band", 0.0)) + float(p.get("band_w", 0.0)) * 1.3)
	if p.has("gas"):
		reach += float(p.half_h) * 0.42   # its veil (wind_arm.gdshader VEIL)
	_arm.scale = Vector3(reach * 1.01, float(p.half_h) * 1.2, reach * 1.01)
	for k in ["r0", "r1", "step", "w0", "w1", "half_h", "a2"]:
		m.set_shader_parameter("arm_" + k, float(p[k]))
	m.set_shader_parameter("arm_ring", float(p.get("ring", 0.0)))
	m.set_shader_parameter("arm_n", float(p.get("arms", 1)))
	m.set_shader_parameter("arm_gas", 1.0 if p.has("gas") else 0.0)
	m.set_shader_parameter("arm_thin", float(p.swell))
	var band := Vector2(float(p.get("band", 0.0)), float(p.get("band_w", 0.0)))
	if p.has("disc"):
		band = Vector2(float(p.disc[0]) + float(p.disc[1]), float(p.disc[1]) - float(p.disc[0])) * 0.5
	m.set_shader_parameter("arm_band", band)
	m.set_shader_parameter("turns", float(p.turned))
	var hs := PackedVector4Array()
	for h in p.get("holes", []):
		hs.append(h)
	m.set_shader_parameter("hole_n", hs.size())
	while hs.size() < 6:
		hs.append(Vector4.ZERO)
	m.set_shader_parameter("holes", hs)
	var stars := PackedVector4Array()
	for k in 2:
		var c: Vector3 = bodies[k][0]
		stars.append(Vector4(c.x, c.y, c.z, float(bodies[k][1])))
	m.set_shader_parameter("stars", stars)
	if _second:
		_lay_second(p, bodies)
	if _shock:
		_dim_shock(b + to_big * _shock.scale.x)


## Which way a sun's sheet leans, so that nobody looks along its edge: not from
## a gate, not from either end of the street.
func _leaning(at: Vector3) -> Vector3:
	var c: Vector3 = (sys.twin as Vector3).normalized()
	var along := c.cross(Vector3.UP) * GalaxyGen.radius_of(sys) * 0.35
	var street := (sys.twin as Vector3) * 0.57
	var from: Array = sys.jumps.values() + [street + along, street - along]
	var best := Vector3.UP
	var most := -1.0
	for k in 72:
		var up := Vector3.UP.rotated(Vector3.RIGHT.rotated(Vector3.UP, TAU * k / 72.0), TWIN_TILT)
		var least: float = from.map(func(p): return absf(((p as Vector3) - at).normalized().dot(up))).min()
		if least > most + 0.001:
			most = least
			best = up
	return best


## The second sun's disc: a closed ring of the same gas round itself.
func _lay_second(p: Dictionary, bodies: Array) -> void:
	var m := _second.material_override as ShaderMaterial
	var mid: float = (p.second.z + p.second.w) * 0.5
	var half: float = (p.second.w - p.second.z) * 0.5
	var out: float = p.second.w * 1.1 + float(p.half_h) * 0.42 + 3000.0
	_second.scale = Vector3(out, float(p.half_h) * 1.2, out)
	var set := {"arm_ring": mid, "arm_r0": mid - 20000.0, "arm_r1": mid + 20000.0, "arm_step": mid, "arm_w0": half, "arm_w1": half, "arm_half_h": float(p.half_h),
		"arm_a2": 0.0, "arm_gas": 1.0, "arm_thin": 1.0, "arm_band": Vector2.ZERO, "hole_n": 0, "turns": 0.0}
	for k in set:
		m.set_shader_parameter(k, set[k])
	var stars := PackedVector4Array()
	for k in 2:
		var c: Vector3 = bodies[k][0] - (sys.twin as Vector3)
		stars.append(Vector4(c.x, c.y, c.z, float(bodies[k][1])))
	m.set_shader_parameter("stars", stars)


## The bowl is light drawn over everything: a turn of dust between it and you
## has to dim it, as it hides the star behind.
func _dim_shock(tip: Vector3) -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if is_inside_tree() and PhenomenaArt.main_view(self).get("cam") != null:
		cam = PhenomenaArt.main_view(self).cam
	if cam == null:
		return
	var eye := cam.global_position - global_position
	var run := eye.distance_to(tip)
	var dust := 0.0
	for i in 32:
		dust += WindArm.arm_at(sys, eye.lerp(tip, (i + 0.5) / 32.0), _t)
	(_shock.material_override as ShaderMaterial).set_shader_parameter("strength", exp(-dust * run / 32.0 / 5000.0))


## Where a thin sheet between two steady winds settles (Wilkin's bow shock):
## distance from the smaller star at `th` from the line to the bigger one,
## in units of the tip's distance.
static func bowl_r(th: float) -> float:
	if th < 0.02:
		return 1.0
	return sqrt(3.0 * (1.0 - th / tan(th))) / sin(th)


## The bowl as a mesh: tip on +X, open toward -X. UV.x = angle from the tip
## (0..1 of OPEN), UV.y = round the axis.
static func _bowl() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const A := 40
	const B := 64
	for i in A + 1:
		var th := OPEN * float(i) / A
		var r := bowl_r(th)
		for j in B + 1:
			var ph := TAU * float(j) / B
			var v := Vector3(cos(th) * r, sin(th) * r * cos(ph), sin(th) * r * sin(ph))
			# Slope of the curve for the normal.
			var r2 := bowl_r(th + 0.01)
			var tan2 := Vector2(cos(th + 0.01) * r2 - cos(th) * r, sin(th + 0.01) * r2 - sin(th) * r).normalized()
			st.set_normal(Vector3(tan2.y, -tan2.x * cos(ph), -tan2.x * sin(ph)))
			st.set_uv(Vector2(float(i) / A, float(j) / B))
			st.add_vertex(v)
	for i in A:
		for j in B:
			var a := i * (B + 1) + j
			for q in [a, a + 1, a + B + 1, a + 1, a + B + 2, a + B + 1]:
				st.add_index(q)
	return st.commit()
