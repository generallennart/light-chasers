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
var _shells: Array = []   # [mesh, alpha]

const SHELLS := [[0.8, 0.3], [0.97, 0.45], [1.15, 1.0]]   # [x sight, alpha]
static var _shell_shader: Shader

static var _owner: NebulaFog = null
static var _saved: Dictionary = {}
static var _env_ref: WeakRef = null


static func make(f: Dictionary, sight_m: float, col: Color) -> NebulaFog:
	var n := NebulaFog.new()
	n.name = "NebulaFog"
	n.feature = f
	n.sight = sight_m
	n.tint = col
	return n


func _ready() -> void:
	process_priority = 1000   # after the cameras move
	if _shell_shader == null:
		_shell_shader = Shader.new()
		_shell_shader.code = """shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, blend_mix, fog_disabled, shadows_disabled;
uniform vec3 tint = vec3(0.3);
uniform float alpha = 1.0;
float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float vn(vec3 p) { vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z); }
varying vec3 dir;
void vertex() { dir = normalize(VERTEX); }
void fragment() {
	// The murk past the sight limit: never one flat fill (slow banks).
	float n = vn(dir * 3.0 + TIME * 0.01) * 0.6 + vn(dir * 7.0) * 0.4;
	ALBEDO = tint * (0.8 + 0.4 * n);
	ALPHA = alpha;
}
"""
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
	var inside := CloudShape.inside(feature, cam.global_position - parent.global_position)
	var want := 1.0 if inside else 0.0
	k = move_toward(k, want, dt / EASE)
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
	env.fog_light_color = tint
	env.fog_light_energy = 1.0
	env.fog_density = 1.0
	env.fog_sky_affect = e
	# Clear to 0.75 x sight, gone by 1.15 x sight; eased in from far away.
	env.fog_depth_begin = lerpf(sight * 30.0, sight * 0.75, e)
	env.fog_depth_end = lerpf(sight * 45.0, sight * 1.15, e)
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
