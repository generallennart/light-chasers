class_name ZoneEdge
extends Node3D
## A giant's heat / radiation zone drawn in the world (vision 20 Dec): a
## graded glow you fly into (zone_edge.gdshader). Outside: the sphere's front
## faces (ships in front stay clear); inside: its back faces round you.
## Child of the star's root (system centre).

const SHADER := preload("res://assets/shaders/zone_edge.gdshader")
static var _inside_shader: Shader

var zone := 1.0
var _out: MeshInstance3D
var _in: MeshInstance3D


## The same glow seen from inside. Made in code, so FxWarm (section 6) draws it
## once while loading: no compile when you first fly into a zone.
static func inside_shader() -> Shader:
	if _inside_shader == null:
		_inside_shader = Shader.new()
		_inside_shader.code = SHADER.code.replace("cull_back;", "cull_front;")
	return _inside_shader


## kind 0 = heat (red giant, TZO), 1 = radiation (blue giant), 2 = strange wind.
static func make(zone_r: float, kill_r: float, body_r: float, kind: int, seed: int) -> ZoneEdge:
	var z := ZoneEdge.new()
	z.name = "ZoneEdge"
	z.zone = zone_r
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 64
	sm.rings = 32
	for k in 2:
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		var m := ShaderMaterial.new()
		m.shader = SHADER if k == 0 else inside_shader()
		m.set_shader_parameter("zone", zone_r)
		m.set_shader_parameter("kill", kill_r)
		m.set_shader_parameter("body", body_r)
		m.set_shader_parameter("kind", float(mini(kind, 1)))
		m.set_shader_parameter("seed", float(seed % 89) * 0.037)
		if kind == 1:
			m.set_shader_parameter("col_edge", Color(0.5, 0.55, 0.85))
			m.set_shader_parameter("col_deep", Color(0.52, 0.38, 0.85))
		if kind == 2:
			m.set_shader_parameter("col_edge", Color(0.85, 0.45, 0.68))
			m.set_shader_parameter("col_deep", Color(0.8, 0.3, 0.62))
		m.set_shader_parameter("samples", 6 if Quality.low() else 10)
		mi.material_override = m
		mi.scale = Vector3.ONE * zone_r * 1.002
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = Clarity.LAYER_FAR
		z.add_child(mi)
		if k == 0:
			z._out = mi
		else:
			z._in = mi
	z._in.visible = false
	return z


func _process(_dt: float) -> void:
	var mv := PhenomenaArt.main_view(self)
	var cam: Camera3D = mv.get("cam", get_viewport().get_camera_3d())
	if cam == null:
		return
	var inside := to_local(cam.global_position).length() < zone
	_out.visible = not inside
	_in.visible = inside
