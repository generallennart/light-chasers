class_name StarActivity
extends Node3D
## A star's weather (art thread, G 2026-12-10: suns "aren't just flat with
## no action on the surface"): prominence loops grow out of the surface,
## hang there draining plasma, and now and then erupt: rise, twist into a
## spiral, tear off and fly away. Cosmetic only (not synced); add as a child
## of a node scaled by the star's radius (unit sphere = the surface).

const SH := preload("res://assets/shaders/prominence.gdshader")
const SEG := 40
const RING := 16

static var _mesh: ArrayMesh

var count := 8
var tint := Color(1.0, 0.35, 0.12)
var big := 1.0       # loop size multiplier (giants: bigger, slower)
var erupt_chance := 0.45
var rng := RandomNumberGenerator.new()
var _loops: Array = []   # {mats: [core, halo], t, dur, fate}


static func make(r_count: int, col: Color, size := 1.0, seed := 0) -> StarActivity:
	var a := StarActivity.new()
	a.name = "Activity"
	a.count = r_count
	a.tint = col
	a.big = size
	a.rng.seed = seed
	return a


static func tube_mesh() -> ArrayMesh:
	if _mesh:
		return _mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in SEG + 1:
		for i in RING + 1:
			st.set_uv(Vector2(float(i) / RING, float(j) / SEG))
			st.add_vertex(Vector3(float(i), float(j), 0))
	for j in SEG:
		for i in RING:
			var a := j * (RING + 1) + i
			var b := a + RING + 1
			st.add_index(a); st.add_index(b); st.add_index(a + 1)
			st.add_index(a + 1); st.add_index(b); st.add_index(b + 1)
	_mesh = st.commit()
	_mesh.custom_aabb = AABB(Vector3(-12, -12, -12), Vector3(24, 24, 24))
	return _mesh


func _ready() -> void:
	for k in count:
		var mats := []
		# A bright filamentary core and a wide faint halo round it.
		for halo in [false, true]:
			var mi := MeshInstance3D.new()
			mi.mesh = tube_mesh()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var m := ShaderMaterial.new()
			m.shader = SH
			m.set_shader_parameter("halo", halo)
			mi.material_override = m
			add_child(mi)
			mats.append(m)
		var lp := {"mats": mats}
		_spawn(lp)
		lp.t = rng.randf() * lp.dur   # stagger
		_loops.append(lp)


func _spawn(lp: Dictionary) -> void:
	var a := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1)).normalized()
	# Most loops rise near the limb as seen from the camera, where they show
	# against space (on the disc face they vanish into the glare).
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam and rng.randf() < 0.75:
		var to_cam := (global_transform.affine_inverse() * cam.global_position).normalized()
		a = (a - to_cam * a.dot(to_cam) * rng.randf_range(0.7, 1.0)).normalized()
	var axis := a.cross(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))).normalized()
	var span := rng.randf_range(0.12, 0.38) * big
	var b := a.rotated(axis, span)
	var c := tint.lerp(Color(1.0, 0.6, 0.3), rng.randf() * 0.3)
	var vals := {"a_pt": a, "b_pt": b, "height": rng.randf_range(0.1, 0.32) * big,
		"width": rng.randf_range(0.025, 0.05) * sqrt(big), "writhe": rng.randf_range(0.5, 2.0),
		"tint": Vector3(c.r, c.g, c.b), "seed": rng.randf() * 40.0}
	for m in lp.mats:
		for k in vals:
			m.set_shader_parameter(k, vals[k])
	for m in lp.mats:
		m.set_shader_parameter("flow", rng.randf_range(0.6, 1.6) * (1.0 if rng.randf() < 0.5 else -1.0))
	lp.t = 0.0
	lp.dur = rng.randf_range(8.0, 22.0) * sqrt(big)
	# Fate: 0 rises, rains and settles back down; 1 flux rope kinks and
	# erupts with its legs anchored; 2 a leg tears loose into a spiral arm.
	lp.fate = 0
	lp.cued = false
	lp.top = a.lerp(b, 0.5).normalized() * (1.0 + float(vals.height))
	if rng.randf() < erupt_chance:
		lp.fate = 1 if rng.randf() < 0.6 else 2
	for m in lp.mats:
		m.set_shader_parameter("mode", maxi(lp.fate, 1))


func _process(delta: float) -> void:
	for lp in _loops:
		lp.t += delta
		var p: float = lp.t / lp.dur
		if p >= 1.0:
			_spawn(lp)
			p = 0.0
		var form := smoothstep(0.0, 0.25, p)
		var e := 0.0
		var sink := 0.0
		var rain := 0.3 + 1.2 * smoothstep(0.35, 0.85, p)
		var life := smoothstep(0.0, 0.06, p) * (1.0 - smoothstep(0.88, 1.0, p))
		if lp.fate != 0 and not lp.cued and p >= 0.45:
			lp.cued = true
			SpaceSound.cue("sp_prominence", global_transform * (lp.top as Vector3), global_transform.basis.get_scale().x * 6.0)
		if lp.fate == 0:
			sink = smoothstep(0.7, 1.0, p)
		else:
			form = smoothstep(0.0, 0.2, p)
			e = smoothstep(0.45, 1.0, p)
			rain = 0.3 + 1.6 * smoothstep(0.5, 0.75, p) * (1.0 - smoothstep(0.85, 1.0, p))
			life = smoothstep(0.0, 0.06, p) * (1.0 - smoothstep(0.78, 1.0, p))
		for m in lp.mats:
			m.set_shader_parameter("form", form)
			m.set_shader_parameter("sink", sink)
			m.set_shader_parameter("erupt", e)
			m.set_shader_parameter("rain", rain)
			m.set_shader_parameter("life", life)
