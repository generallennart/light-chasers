class_name NebulaFog
extends Node
## Sight drop drawn (vision r3: drawn = real): while the game camera is inside
## a glowing (600 m) or dark (300 m) nebula, depth fog in the nebula's colour
## hides everything past the sight limit, the same limit the game uses
## (Phenomena.EMISSION_SIGHT / DARK_SIGHT): a ship at 400 m stays clear, one
## at 800 m is gone. Eases in and out over ~1.5 s (no flash on the way in).
## Child of the nebula's feature node (PhenomenaArt.feature).

const EASE := 1.5

var feature: Dictionary
var sight := 600.0
var tint := Color(0.3, 0.24, 0.18)
var k := 0.0
var _shells: Array = []
var _vols: Array = []   # this nebula's cloud volumes (inside_k)

# Shells round the camera, depth tested, each a world-anchored layer: near
# BANKS (glowing sheets with clear gaps, at different radii so they part and
# slide past each other as you move: depth, not a filter) and the WALL at the
# sight limit (lit, with darker lanes: a wall you sense; vision r4).
# [x sight, alpha, kind 0 bank / 1 wall]
const SHELLS := [[0.22, 0.26, 0.0], [0.42, 0.34, 0.0], [0.64, 0.42, 0.0], [0.86, 0.7, 1.0], [1.0, 1.0, 1.0]]
static var _shell_shader: Shader
const SHELL_CODE := """shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
uniform vec3 tint = vec3(0.3);
uniform float alpha = 1.0;
uniform float kind = 0.0;      // 0 bank, 1 wall
uniform float glow = 1.0;
uniform float scale = 200.0;   // bank size, m
uniform float layer = 0.0;
float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float vn(vec3 p) { vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z); }
float fbm(vec3 p) { return vn(p) * 0.55 + vn(p * 2.03 + 7.1) * 0.3 + vn(p * 4.1 + 3.3) * 0.15; }
varying vec3 wpos;
varying vec3 dir;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; dir = normalize(VERTEX); }
void fragment() {
	// World-anchored: the layers slide at different rates as the camera
	// moves (parallax), each layer its own pattern.
	vec3 p = wpos / scale + vec3(layer * 17.3, layer * 5.1, layer * 11.7) + TIME * 0.004;
	float w = vn(p * 0.5 + 2.0);
	float n = fbm(p + (w - 0.5) * 1.5);
	float r = 1.0 - abs(2.0 * vn(p * 1.7 + 9.0) - 1.0);       // ridges
	if (kind < 0.5) {
		// Banks: thin glowing sheets and strands with clear gaps; dense
		// cores glow brightest (brightness = density).
		float b = smoothstep(0.5, 0.7, n + r * 0.16);
		float strand = pow(r, 6.0) * smoothstep(0.35, 0.55, n);
		float core = smoothstep(0.64, 0.82, n + r * 0.1);
		ALBEDO = tint * (1.1 + (1.9 * core + 1.0 * strand) * (0.4 + glow)) + vec3(0.25, 0.2, 0.18) * glow * core;
		ALPHA = alpha * max(b * (0.5 + 0.5 * core), strand * 0.7);
	} else {
		// Wall: glowing banks and darker (not black) lanes, never one flat fill.
		float lane = smoothstep(0.28, 0.46, n);
		float lit = smoothstep(0.52, 0.8, n + r * 0.15);
		ALBEDO = tint * mix(mix(0.55, 0.78, glow), 0.95 + 1.4 * glow * lit, lane);
		ALPHA = alpha;
	}
}
"""
var glow := 1.0           # emission nebula glows; dark nebula 0.2

static var _owner: NebulaFog = null
static var _saved: Dictionary = {}
static var _env_ref: WeakRef = null
static var _region_in: Dictionary = {}   # region key -> [frame, prev max inside, max inside]


static func make(f: Dictionary, sight_m: float, col: Color) -> NebulaFog:
	var n := NebulaFog.new()
	n.name = "NebulaFog"
	n.feature = f
	n.sight = sight_m
	n.tint = col
	n.glow = 1.0 if sight_m >= 500.0 else 0.2
	return n


## Inside-only restraint for clouds you can see through (ion regions): no fog,
## no shells, only the cloud's inside_k (its cap and cover while inside).
static func make_cap(f: Dictionary) -> NebulaFog:
	var n := NebulaFog.new()
	n.name = "CloudInside"
	n.feature = f
	n.sight = 0.0
	return n


## The shell shader (shared; FxWarm draws it once behind the loading screen,
## so entering the first nebula does not compile it mid-flight: perf, a
## 4-10 s frame on the software renderer).
static func shell_shader() -> Shader:
	if _shell_shader == null:
		_shell_shader = Shader.new()
		_shell_shader.code = SHELL_CODE
	return _shell_shader


func _ready() -> void:
	process_priority = 1000   # after the cameras move
	if sight <= 0.0:
		return
	shell_shader()
	for sh in SHELLS:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 1.0
		sm.height = 2.0
		sm.radial_segments = 32
		sm.rings = 16
		mi.mesh = sm
		var m := ShaderMaterial.new()
		m.shader = _shell_shader
		m.render_priority = 120
		m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		m.set_shader_parameter("kind", float(sh[2]))
		m.set_shader_parameter("glow", glow)
		m.set_shader_parameter("scale", sight * 0.24)
		m.set_shader_parameter("layer", float(_shells.size()))
		mi.material_override = m
		mi.scale = Vector3.ONE * sight * float(sh[0])
		mi.layers = Clarity.LAYER_FAR
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		mi.top_level = true
		add_child(mi)
		_shells.append([mi, m, float(sh[1])])


func _camera() -> Camera3D:
	var mv: Dictionary = PhenomenaArt.main_view(self)
	if mv.get("cam") != null:
		return mv.cam
	return get_viewport().get_camera_3d()


static func _env(from: Node) -> Environment:
	if _env_ref != null and _env_ref.get_ref() != null:
		return (_env_ref.get_ref() as WorldEnvironment).environment
	var list := from.get_tree().root.find_children("*", "WorldEnvironment", true, false)
	if list.is_empty():
		return null
	_env_ref = weakref(list[0])
	return (list[0] as WorldEnvironment).environment


func _process(dt: float) -> void:
	var cam := _camera()
	var parent := get_parent() as Node3D
	if cam == null or parent == null:
		return
	# Stacked systems share coordinates: only the shown system's nebula may
	# fog the view (a hidden one would otherwise "contain" your camera too).
	var inside := parent.is_visible_in_tree() and CloudShape.inside(feature, cam.global_position - parent.global_position)
	var want := 1.0 if inside else 0.0
	# A region (many clouds of one kind, region "lane") steps back as ONE: inside
	# any of its clouds, all of them are restrained (else the next cloud along
	# the lane fills the view at full glow).
	var rkey := ""
	if sight <= 0.0 and str(feature.get("region", "")) != "":
		rkey = "%d:%s" % [parent.get_parent().get_instance_id() if parent.get_parent() else 0, str(feature.get("kind", ""))]
		var fr := Engine.get_process_frames()
		var e: Array = _region_in.get(rkey, [0, 0.0, 0.0])
		if int(e[0]) != fr:
			e = [fr, float(e[2]), 0.0]   # [frame, last frame's max, this frame's max]
		e[2] = maxf(float(e[2]), want)
		_region_in[rkey] = e
		want = maxf(want, float(e[1]))
	k = move_toward(k, want, dt / EASE)
	# The cloud caps its brightest cores only while you are inside it.
	for c in get_tree().get_nodes_in_group("cloud_volumes") if _vols.is_empty() else []:
		if parent.is_ancestor_of(c):
			_vols.append(c)
	for v in _vols:
		if is_instance_valid(v):
			((v as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("inside_k", k)
	if sight <= 0.0:
		return
	# Shells round the camera: everything past the sight limit is murk,
	# also additive things (stars, glows) that ignore depth fog.
	for sh in _shells:
		var mi: MeshInstance3D = sh[0]
		mi.visible = k > 0.0
		if mi.visible:
			mi.global_position = cam.global_position
			(sh[1] as ShaderMaterial).set_shader_parameter("alpha", float(sh[2]) * smoothstep(0.0, 1.0, k))
	if k <= 0.0 and _owner != self:
		return
	var env := _env(self)
	if env == null:
		return
	if _owner != self:
		if _owner != null and is_instance_valid(_owner) and _owner.k > k:
			return
		if _owner == null or not is_instance_valid(_owner):
			_saved = {"on": env.fog_enabled, "mode": env.fog_mode, "density": env.fog_density, "col": env.fog_light_color,
				"energy": env.fog_light_energy, "sky": env.fog_sky_affect, "begin": env.fog_depth_begin, "end": env.fog_depth_end, "curve": env.fog_depth_curve}
		_owner = self
	if k <= 0.0:
		env.fog_enabled = _saved.get("on", false)
		env.fog_mode = _saved.get("mode", Environment.FOG_MODE_EXPONENTIAL)
		env.fog_density = _saved.get("density", 0.0)
		env.fog_light_color = _saved.get("col", Color.BLACK)
		env.fog_light_energy = _saved.get("energy", 1.0)
		env.fog_sky_affect = _saved.get("sky", 1.0)
		env.fog_depth_begin = _saved.get("begin", 10.0)
		env.fog_depth_end = _saved.get("end", 100.0)
		env.fog_depth_curve = _saved.get("curve", 1.0)
		_owner = null
		return
	var e := smoothstep(0.0, 1.0, k)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = tint * 1.1
	env.fog_light_energy = 1.0
	env.fog_density = 1.0
	env.fog_sky_affect = e
	# Clear to 0.68 x sight, gone by the sight limit itself (clarity hides
	# every mark there: picture and HUD agree; vision); eased in from far away.
	env.fog_depth_begin = lerpf(sight * 30.0, sight * 0.68, e)
	env.fog_depth_end = lerpf(sight * 45.0, sight * 0.98, e)
	env.fog_depth_curve = 1.0


func _exit_tree() -> void:
	if _owner == self:
		k = 0.0
		var env := _env(self)
		if env:
			env.fog_enabled = _saved.get("on", false)
			env.fog_mode = _saved.get("mode", Environment.FOG_MODE_EXPONENTIAL)
			env.fog_density = _saved.get("density", 0.0)
			env.fog_light_color = _saved.get("col", Color.BLACK)
			env.fog_sky_affect = _saved.get("sky", 1.0)
		_owner = null
