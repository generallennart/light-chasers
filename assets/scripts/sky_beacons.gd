class_name SkyBeacons
extends Node3D
## Other systems in the sky (space-local, vision must 2): after the stack
## every system sits at the origin and only the viewed one is drawn, so the
## rest show as named bright points in their real direction (galaxy map
## light-year layout). Galaxy gives Galaxy.sky_beacons(viewed_sys) ->
## [{sys, name, dir, brightness}]; call set_beacons() with it on every
## system change. Points ride with the main camera (never reachable),
## main view only (Clarity.LAYER_FAR).

const DIST_FRAC := 0.5        # of the camera's far plane
const DIST_MAX := 20000.0     # m: stays in front of the sky sphere
const LABEL_PX := 0.0009

static var _shader: Shader
var _items: Array = []        # [{node, glow, label, dir}]


## One per scene: added under parent (the galaxy root) on first use.
static func for_scene(parent: Node) -> SkyBeacons:
	for c in parent.get_children():
		if c is SkyBeacons:
			return c
	var b := SkyBeacons.new()
	b.name = "SkyBeacons"
	parent.add_child(b)
	return b


func set_beacons(list: Array) -> void:
	for it in _items:
		(it.node as Node).queue_free()
	_items.clear()
	if _shader == null:
		_shader = load("res://assets/shaders/sky_beacon.gdshader")
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	for b in list:
		var n := Node3D.new()
		n.name = "Beacon%d" % int(b.get("sys", 0))
		var mi := MeshInstance3D.new()
		mi.mesh = q
		var m := ShaderMaterial.new()
		m.shader = _shader
		var br := clampf(float(b.get("brightness", 0.5)), 0.0, 1.0)
		m.set_shader_parameter("px", lerpf(4.0, 9.0, br))
		m.set_shader_parameter("energy", lerpf(0.5, 1.3, br))
		m.render_priority = 10
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.extra_cull_margin = 100.0
		mi.layers = Clarity.LAYER_FAR
		n.add_child(mi)
		var l := Label3D.new()
		l.text = str(b.get("name", "")).to_upper()
		l.fixed_size = true
		l.pixel_size = LABEL_PX
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.modulate = Color(0.86, 0.84, 0.8, 0.75)
		l.offset = Vector2(0, -22)   # under the point
		l.layers = Clarity.LAYER_FAR
		Clarity.style_world_label(l)
		n.add_child(l)
		add_child(n)
		_items.append({"node": n, "dir": (b.get("dir", Vector3.FORWARD) as Vector3).normalized()})


func _process(_dt: float) -> void:
	if _items.is_empty():
		return
	var cam: Camera3D = null
	var mv := PhenomenaArt.main_view(self)
	if not mv.is_empty():
		cam = mv.cam
	if cam == null:
		cam = get_viewport().get_camera_3d()
	if cam == null:
		return
	var d := minf(cam.far * DIST_FRAC, DIST_MAX)
	var at := cam.global_position
	for it in _items:
		(it.node as Node3D).global_position = at + (it.dir as Vector3) * d
