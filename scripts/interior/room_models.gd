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
const GLOW_LEVEL := 1.1
## Per-model lamp level: the shield emitter's core stays a coloured glow
## so the spinning ring is what the eye takes (vision r3).
const LAMP_LEVEL := {"emitter": 0.42, "respawn_arch": 0.95, "respawn_bed": 0.9, "queue_mark": 0.95}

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
static func make(name: String, paint: Color, accent: Color, screen := SCREEN_COL) -> Node3D:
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
	# Perf (GL Compatibility, one draw per surface): body, paint and dark
	# parts are baked into ONE vertex-coloured mesh per (model, paint).
	var solid := _solid(name, d, paint)
	if solid != null:
		var smi := MeshInstance3D.new()
		smi.mesh = solid
		smi.material_override = _solid_mat()
		smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(smi)
	for suf in d:
		if suf in ["", "__p", "__k"]:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = d[suf]
		match suf:
			"__g":
				if name == "reactor":
					var cm := ShaderMaterial.new()
					cm.shader = CORE
					cm.set_shader_parameter("color", accent)
					mi.material_override = cm
					screens.append(cm)
				elif name == "veil":   # five lamps that go out and come back one by one
					var vm := ShaderMaterial.new()
					vm.shader = preload("res://assets/shaders/cloak_lamps.gdshader")
					vm.set_shader_parameter("tint", Vector3(accent.r, accent.g, accent.b))
					vm.set_shader_parameter("gain", 0.95)
					mi.material_override = vm
					screens.append(vm)
					root.set_meta("veil", vm)
				else:
					# Own lamp material: it goes dark when the part breaks.
					var lv: float = LAMP_LEVEL.get(name, GLOW_LEVEL)
					var gm := CrewArt.glow_mat(accent, lv)
					gm.set_meta("lamp", lv)
					mi.material_override = gm
					screens.append(gm)
			"__s":
				var sm := ShaderMaterial.new()
				sm.shader = SCREEN
				sm.set_shader_parameter("color", screen)
				_seed += 1.37
				sm.set_shader_parameter("seed", fmod(_seed, 17.0))
				mi.material_override = sm
				screens.append(sm)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	root.set_meta("screens", screens)
	if has(name + "_worn"):   # a landmark: it stands there hurt or broken, not only dark (set_state)
		var looks := [root.get_children()]
		for st in ["_worn", "_broken"]:
			var n := make(name + st, paint, accent, screen)
			n.visible = false
			root.add_child(n)
			screens.append_array(n.get_meta("screens"))
			looks.append([n])
		root.set_meta("looks", looks)
	return root


## Whole, worn below half its strength, broken: which of its forms stands there.
static func set_state(node: Node, frac: float) -> void:
	if not node.has_meta("looks"):
		return
	var st := 2 if frac <= 0.0 else (1 if frac < 0.5 else 0)
	if int(node.get_meta("look", 0)) == st:
		return
	node.set_meta("look", st)
	var looks: Array = node.get_meta("looks")
	for k in looks.size():
		for n: Node3D in looks[k]:
			n.visible = k == st


static var _solids: Dictionary = {}
static var _solid_m: StandardMaterial3D


static func _solid_mat() -> StandardMaterial3D:
	if _solid_m == null:
		_solid_m = StandardMaterial3D.new()
		_solid_m.vertex_color_use_as_albedo = true
		_solid_m.metallic = 0.4
		_solid_m.roughness = 0.5
	return _solid_m


## Body (steel), paint (team / accent) and dark parts of a model in one
## mesh: their shade vertex colours times the part's colour.
static func _solid(name: String, d: Dictionary, paint: Color) -> Mesh:
	var key := name + ":" + paint.to_html()
	if _solids.has(key):
		return _solids[key]
	var tints := {"": Color(0.6, 0.62, 0.66), "__p": paint, "__k": Color(0.07, 0.08, 0.1)}
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for suf in tints:
		if not d.has(suf):
			continue
		var m: Mesh = d[suf]
		for si in m.get_surface_count():
			var arr := m.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var cols = arr[Mesh.ARRAY_COLOR]
			var idx = arr[Mesh.ARRAY_INDEX]
			var tint: Color = tints[suf]
			var order: PackedInt32Array = idx if idx != null else PackedInt32Array(range(verts.size()))
			for vi in order:
				var c: Color = (cols[vi] as Color) if cols != null and cols.size() > vi else Color.WHITE
				st.set_color(Color(c.r * tint.r, c.g * tint.g, c.b * tint.b))
				if norms.size() > vi:
					st.set_normal(norms[vi])
				st.add_vertex(verts[vi])
				any = true
	var mesh: Mesh = st.commit() if any else null
	_solids[key] = mesh
	return mesh


## Screens and cores: 1 on, 0 dark (broken / no power), in between dim.
static func set_power(node: Node, p: float) -> void:
	p *= float(node.get_meta("dim", 1.0))
	if float(node.get_meta("set_to", NAN)) == p:   # asked every frame for every machine aboard
		return
	node.set_meta("set_to", p)
	for m in node.get_meta("screens", []):
		if (m as ShaderMaterial).has_meta("lamp"):
			(m as ShaderMaterial).set_shader_parameter("level", float((m as ShaderMaterial).get_meta("lamp")) * (0.08 + 0.92 * p))
		else:
			(m as ShaderMaterial).set_shader_parameter("power", p * float(node.get_meta("dim_screen", 1.0)))
