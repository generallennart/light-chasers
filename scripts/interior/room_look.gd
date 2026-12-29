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

static var calm := "--calm-inside" in OS.get_cmdline_user_args()   # v0.25 trial: one calm floor, your room in the light


## People stay as bright as ever where a room lies in shade (ShipInterior._step_shade):
## whatever stands under `n` marks its place in the stencil, the shade leaves it out.
const STENCIL := 1

static func in_shade_too(n: Node) -> void:
	if not calm:
		return
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi.material_override as BaseMaterial3D
		if m == null or m.stencil_mode != BaseMaterial3D.STENCIL_MODE_DISABLED:
			continue
		m.stencil_mode = BaseMaterial3D.STENCIL_MODE_CUSTOM
		m.stencil_flags = BaseMaterial3D.STENCIL_FLAG_WRITE
		m.stencil_compare = BaseMaterial3D.STENCIL_COMPARE_ALWAYS
		m.stencil_reference = STENCIL
		m.render_priority = 1   # after the walls, else somebody behind one would show in its shade


static var _signs := {}   # icon -> material
static var _sign_quad: QuadMesh
const SIGN := 0.48   # m, a room's sign on its door post

## The room's sign on a small dark plate, lying on the wall beside its door.
static func door_sign(type: String) -> MeshInstance3D:
	var key := RoomArt.icon_name(type)
	if not _signs.has(key):
		var img := RoomArt.bar_icon(type).get_image().duplicate() as Image
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(104, 104, Image.INTERPOLATE_LANCZOS)
		var plate := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		plate.fill(Color(0.8, 0.79, 0.74))
		plate.fill_rect(Rect2i(5, 5, 118, 118), Color(0.05, 0.055, 0.07))
		plate.blend_rect(img, Rect2i(0, 0, 104, 104), Vector2i(12, 12))
		plate.generate_mipmaps()
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_texture = ImageTexture.create_from_image(plate)
		_signs[key] = m
	if _sign_quad == null:
		_sign_quad = QuadMesh.new()
		_sign_quad.size = Vector2(SIGN, SIGN)
		_sign_quad.orientation = PlaneMesh.FACE_Y
	var mi := MeshInstance3D.new()
	mi.name = "DoorSign"
	mi.mesh = _sign_quad
	mi.material_override = _signs[key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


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
	# Packed arrays held in an Array are copied on write: append to locals,
	# then store them back.
	var vs: PackedVector3Array = batch[1]
	var uvs: PackedVector2Array = batch[2]
	for q: Vector2 in corners:
		vs.append(at + b * Vector3(q.x * tile, 0, q.y * AO_W))
		uvs.append(Vector2(q.x + 0.5, q.y + 0.5))
	batch[1] = vs
	batch[2] = uvs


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
		if not is_instance_valid(parent) or (batch[1] as PackedVector3Array).is_empty():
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


# --- Wear (vision r2: surfaces that tell use; flat, batched, cheap) ---------------
const SCUFF_W := 0.62
const SCUFF_ALPHA := 0.2
static var _scuffs: Dictionary = {}
static var _scuff_mat: StandardMaterial3D
static var _hazard_mat: StandardMaterial3D


## A worn walking path on the floor from a to b (same deck). Collected;
## scuff_flush() makes one mesh per deck.
static func scuff(parent: Node3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	d.y = 0.0
	if d.length() < 0.05:
		return
	var key := parent.get_instance_id()
	if not _scuffs.has(key):
		_scuffs[key] = [parent, PackedVector3Array(), PackedVector2Array()]
	var batch: Array = _scuffs[key]
	var side := Vector3(-d.z, 0, d.x).normalized() * SCUFF_W * 0.5
	var y := Vector3(0, 0.009, 0)
	var u := d.length() / 1.6
	var q := [[a - side, Vector2(0, 0)], [b - side, Vector2(u, 0)], [b + side, Vector2(u, 1)], [a - side, Vector2(0, 0)], [b + side, Vector2(u, 1)], [a + side, Vector2(0, 1)]]
	var vs: PackedVector3Array = batch[1]
	var uvs: PackedVector2Array = batch[2]
	for e in q:
		vs.append((e[0] as Vector3) + y)
		uvs.append(e[1])
	batch[1] = vs
	batch[2] = uvs


static func scuff_flush() -> void:
	if _scuff_mat == null:
		_scuff_mat = StandardMaterial3D.new()
		_scuff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_scuff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_scuff_mat.albedo_color = Color(0.05, 0.05, 0.06, SCUFF_ALPHA)
		_scuff_mat.albedo_texture = tex("scuff")
		_scuff_mat.texture_repeat = true
		_scuff_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_scuff_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_scuff_mat.render_priority = -1
	for key in _scuffs:
		var batch: Array = _scuffs[key]
		if not is_instance_valid(batch[0]) or (batch[1] as PackedVector3Array).is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = batch[1]
		arr[Mesh.ARRAY_TEX_UV] = batch[2]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new()
		mi.name = "Scuffs"
		mi.mesh = mesh
		mi.material_override = _scuff_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(batch[0] as Node3D).add_child(mi)
	_scuffs.clear()


## A flat hazard-striped ring on the floor (r0..r1), e.g. round a reactor.
static func hazard_ring(r0: float, r1: float, segs := 32) -> MeshInstance3D:
	if _hazard_mat == null:
		_hazard_mat = StandardMaterial3D.new()
		_hazard_mat.albedo_texture = tex("hazard")
		_hazard_mat.texture_repeat = true
		_hazard_mat.roughness = 0.75
		_hazard_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var nrm := PackedVector3Array()
	var reps := maxf(4.0, roundf(TAU * r1 / ((r1 - r0) * 4.0)))
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var p := [Vector3(cos(a0) * r0, 0, sin(a0) * r0), Vector3(cos(a0) * r1, 0, sin(a0) * r1), Vector3(cos(a1) * r1, 0, sin(a1) * r1), Vector3(cos(a1) * r0, 0, sin(a1) * r0)]
		var u0 := reps * i / segs
		var u1 := reps * (i + 1) / segs
		var t := [Vector2(u0, 0), Vector2(u0, 1), Vector2(u1, 1), Vector2(u1, 0)]
		for k in [0, 2, 1, 0, 3, 2]:
			v.append(p[k])
			uv.append(t[k])
			nrm.append(Vector3.UP)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_NORMAL] = nrm
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.name = "Hazard"
	mi.mesh = mesh
	mi.material_override = _hazard_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = 0.012
	return mi


# --- Corridors (vision r5: "most of what a crew member sees"; quiet care) ---
static var _conduits: Dictionary = {}
static var _conduit_mat: StandardMaterial3D


## Wall conduits along one corridor wall edge (tile centre c, outward d):
## two pipes and brackets, one coloured service line. Batched per deck.
static func conduit(parent: Node3D, c: Vector3, d: Vector3i, tile: float, hue: Color) -> void:
	var key := parent.get_instance_id()
	if not _conduits.has(key):
		_conduits[key] = [parent, SurfaceTool.new()]
		(_conduits[key][1] as SurfaceTool).begin(Mesh.PRIMITIVE_TRIANGLES)
	var st: SurfaceTool = _conduits[key][1]
	var out := Vector3(d.x, 0, d.z)
	var along := Vector3(-d.z, 0, d.x)
	var wall := c + out * (tile / 2.0 - 0.1)
	var grey := Color(0.42, 0.44, 0.48)
	# Pipes run the whole edge; a bracket every half tile.
	_box_tris(st, wall + Vector3(0, 0.42, 0) - out * 0.04, along * tile * 0.5, Vector3(0, 0.035, 0), out * 0.035, grey)
	_box_tris(st, wall + Vector3(0, 0.55, 0) - out * 0.05, along * tile * 0.5, Vector3(0, 0.045, 0), out * 0.045, hue)
	for k in [-0.25, 0.25]:
		_box_tris(st, wall + along * tile * k + Vector3(0, 0.5, 0), along * 0.03, Vector3(0, 0.12, 0), out * 0.08, Color(0.22, 0.23, 0.26))


## An oriented box: centre p, half-axes a, b, n (any orthogonal set).
static func _box_tris(st: SurfaceTool, p: Vector3, a: Vector3, b: Vector3, n: Vector3, col: Color) -> void:
	var faces := [[n, a, b], [-n, b, a], [a, b, n], [-a, n, b], [b, n, a], [-b, a, n]]
	for f in faces:
		var fn: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var o := p + fn
		var q := [o - u - v, o + u - v, o + u + v, o - u + v]
		var nn := fn.normalized()
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_color(col)
			st.set_normal(nn)
			st.add_vertex(q[i])


static func conduit_flush() -> void:
	if _conduit_mat == null:
		_conduit_mat = StandardMaterial3D.new()
		_conduit_mat.vertex_color_use_as_albedo = true
		_conduit_mat.roughness = 0.5
		_conduit_mat.metallic = 0.35
		_conduit_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for key in _conduits:
		var e: Array = _conduits[key]
		if not is_instance_valid(e[0]):
			continue
		var mesh := (e[1] as SurfaceTool).commit()
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Conduits"
		mi.mesh = mesh
		mi.material_override = _conduit_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(e[0] as Node3D).add_child(mi)
	_conduits.clear()
