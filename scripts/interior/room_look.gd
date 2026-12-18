class_name RoomLook
## Room surfaces for ship interiors (crew thread, rooms-allin, G 18 Dec "go
## way more all in on rooms"). Quiet detail only (vision: clarity outranks
## beauty; never busier than FTL's rooms): textured deck plate, panelled
## walls, greebled lids over hull/armour blocks, and soft contact shadows
## where floor meets wall (GL Compatibility has no SSAO: faked with strips).
## Textures come from assets/src/textures/make_room_textures.py.

const DIR := "res://assets/textures/rooms/"
const AO_W := 0.42          # contact shadow strip width (m, interior units)
const AO_ALPHA := 0.42      # how dark it gets right at the wall

static var _tex: Dictionary = {}
static var _ao_batches: Dictionary = {}
static var _ao_mat: StandardMaterial3D


static func tex(name: String) -> Texture2D:
	if not _tex.has(name):
		_tex[name] = load(DIR + name + ".png") if ResourceLoader.exists(DIR + name + ".png") else null
	return _tex[name]


## Deck detail on a room/corridor floor material (one texture repeat per
## 2 m tile, object-space triplanar: the tile meshes carry no UVs).
static func deck(m: StandardMaterial3D, tile: float) -> void:
	m.albedo_texture = tex("deck")
	m.normal_enabled = tex("deck_n") != null
	m.normal_texture = tex("deck_n")
	m.normal_scale = 0.6
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / tile
	m.uv1_offset = Vector3(0.5, 0.5, 0.5)


## Inner walls: panels, a rail, vents; repeat = one 2 m x 1.5 m panel.
static func wall(m: StandardMaterial3D, tile: float, h: float) -> void:
	m.albedo_texture = tex("wall")
	m.normal_enabled = tex("wall_n") != null
	m.normal_texture = tex("wall_n")
	m.normal_scale = 0.8
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(1.0 / tile, -1.0 / h, 1.0 / tile)
	m.uv1_offset = Vector3(0.5, 0.0, 0.5)


## Lids: the tops of hull/armour blocks the camera looks down on.
static func lid(m: StandardMaterial3D, tile: float) -> void:
	m.albedo_texture = tex("lid")
	m.normal_enabled = tex("lid_n") != null
	m.normal_texture = tex("lid_n")
	m.normal_scale = 0.8
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE / tile
	m.uv1_offset = Vector3(0.5, 0.5, 0.5)


## A contact-shadow strip on the floor along a wall: dark at the wall,
## clear AO_W in. `c` = tile centre, `d` = direction to the wall.
static func ao_strip(parent: Node3D, c: Vector3, d: Vector3i, tile: float) -> void:
	# Perf: strips are only collected here; ao_flush() turns each parent's
	# strips into ONE mesh (one draw call per deck, not one per wall).
	var yaw := 0.0
	if d.x > 0:
		yaw = -PI / 2.0
	elif d.x < 0:
		yaw = PI / 2.0
	elif d.z > 0:
		yaw = PI
	var b := Basis(Vector3.UP, yaw)
	var at := c + Vector3(d.x, 0, d.z) * (tile / 2.0 - 0.06 - AO_W / 2.0) + Vector3(0, 0.006, 0)
	var key := parent.get_instance_id()
	if not _ao_batches.has(key):
		_ao_batches[key] = [parent, PackedVector3Array(), PackedVector2Array()]
	var batch: Array = _ao_batches[key]
	# Quad: width along the wall (tile), depth AO_W; v=0 edge toward the wall (-z before the turn).
	var corners := [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]
	for q: Vector2 in corners:
		(batch[1] as PackedVector3Array).append(at + b * Vector3(q.x * tile, 0, q.y * AO_W))
		(batch[2] as PackedVector2Array).append(Vector2(q.x + 0.5, q.y + 0.5))


## Build the collected contact-shadow strips (see ao_strip).
static func ao_flush() -> void:
	if _ao_mat == null:
		_ao_mat = StandardMaterial3D.new()
		_ao_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ao_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ao_mat.albedo_color = Color(0, 0, 0, AO_ALPHA)
		_ao_mat.albedo_texture = tex("ao_edge")
		_ao_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_ao_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_ao_mat.render_priority = -1
	for key in _ao_batches:
		var batch: Array = _ao_batches[key]
		var parent = batch[0]
		if not is_instance_valid(parent):
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = batch[1]
		arr[Mesh.ARRAY_TEX_UV] = batch[2]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.name = "WallShade"
		mi.mesh = mesh
		mi.material_override = _ao_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(parent as Node3D).add_child(mi)
	_ao_batches.clear()
