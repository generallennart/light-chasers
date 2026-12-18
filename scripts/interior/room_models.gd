class_name RoomModels
## Blender-made room furniture and hero machines (assets/models/rooms,
## generator assets/src/blender/make_rooms.py). make(name, paint, accent)
## gives a fresh node; materials by object suffix:
##   ""  neutral machinery, "__p" paint, "__g" accent glow, "__s" screen,
##   "__k" dark rubber / glass. Screens and cores take set_power(node, p).

const DIR := "res://assets/models/rooms/"
const SCREEN := preload("res://assets/shaders/room_screen.gdshader")
const CORE := preload("res://assets/shaders/room_core.gdshader")
const SCREEN_COL := Color(0.35, 0.68, 0.86)

static var _meshes: Dictionary = {}   # name -> {suffix: Mesh}
static var _body: StandardMaterial3D
static var _dark: StandardMaterial3D
static var _paint: Dictionary = {}
static var _seed := 0.0


static func has(name: String) -> bool:
	return ResourceLoader.exists(DIR + name + ".glb")


static func _load(name: String) -> Dictionary:
	if _meshes.has(name):
		return _meshes[name]
	var out := {}
	var ps: PackedScene = load(DIR + name + ".glb")
	if ps != null:
		var inst := ps.instantiate()
		for mi in inst.find_children("*", "MeshInstance3D", true, false):
			var n := String(mi.name)
			var suf := ""
			for s in ["__p", "__g", "__s", "__k"]:
				if n.ends_with(s):
					suf = s
			out[suf] = (mi as MeshInstance3D).mesh
		inst.free()
	_meshes[name] = out
	return out


static func _paint_mat(col: Color) -> StandardMaterial3D:
	var key := col.to_html()
	if not _paint.has(key):
		var m := Art.body_material(col)
		m.roughness = 0.55
		_paint[key] = m
	return _paint[key]


## A model: paint = team colour (consoles, chairs) or room accent; accent =
## glow colour; core = the reactor's glow uses the animated core shader.
static func make(name: String, paint: Color, accent: Color) -> Node3D:
	var d := _load(name)
	if _body == null:
		_body = Art.body_material(Color(0.6, 0.62, 0.66))
		_body.metallic = 0.45
		_body.roughness = 0.48
		_dark = StandardMaterial3D.new()
		_dark.albedo_color = Color(0.07, 0.08, 0.1)
		_dark.roughness = 0.35
		_dark.metallic = 0.3
	var root := Node3D.new()
	root.name = name.capitalize()
	var screens: Array = []
	for suf in d:
		var mi := MeshInstance3D.new()
		mi.mesh = d[suf]
		match suf:
			"":
				mi.material_override = _body
			"__p":
				mi.material_override = _paint_mat(paint)
			"__k":
				mi.material_override = _dark
			"__g":
				if name == "reactor":
					var cm := ShaderMaterial.new()
					cm.shader = CORE
					cm.set_shader_parameter("color", accent)
					mi.material_override = cm
					screens.append(cm)
				else:
					mi.material_override = CrewArt.glow_mat(accent, 1.2)
			"__s":
				var sm := ShaderMaterial.new()
				sm.shader = SCREEN
				sm.set_shader_parameter("color", SCREEN_COL)
				_seed += 1.37
				sm.set_shader_parameter("seed", fmod(_seed, 17.0))
				mi.material_override = sm
				screens.append(sm)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	root.set_meta("screens", screens)
	return root


## Screens and cores: 1 on, 0 dark (broken / no power), in between dim.
static func set_power(node: Node, p: float) -> void:
	for m in node.get_meta("screens", []):
		(m as ShaderMaterial).set_shader_parameter("power", p)
