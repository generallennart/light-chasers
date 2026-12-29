class_name CloudHalf
extends Node
## Clouds at half size, on Graphics Low and Medium (--whole-clouds: never).
##
## Marching through clouds is most of what a system costs to draw. Here every
## cloud the main view sees is marched at half the picture's width and height
## into its own corner of one sheet, and its old mesh lays that corner onto its
## place. The mesh keeps its depth test and its turn among the see-through
## things: what stood before, behind or between clouds stays there, and nothing
## but the clouds themselves gets softer. Other cameras (a window, the last
## seconds) march as ever: they see the layer WHOLE.

const SHOW := preload("res://assets/shaders/cloud_half_show.gdshader")
const MARCH := preload("res://assets/shaders/cloud_half_march.gdshader")
# Layers past the twenty a camera draws by itself:
const LAYER := 1 << 20        # the plates that fill the sheet
const LAID := 1 << 21         # the cloud from the sheet: the main view alone
const WHOLE := 1 << 22        # the cloud marched at full size, while the main view has it from the sheet
static var PART := _try_part()       # of the picture's width and height
const PAD := 2.0              # sheet pixels round a cloud, for the smoothing
const MOST_ROWS := 12.0       # the sheet holds at most so many rows of two half-size views; what finds no room is marched at full size
## Set on the clouds while they are flown through; copied to the half each frame.
const LIVE: Array[StringName] = [&"inside_k", &"inside_cap", &"inside_alpha", &"fade", &"gone", &"echo_r", &"echo_w", &"echo_col", &"steps", &"max_steps", &"lean"]

static var hold := false   # dev: whole size for now (pairs of pictures)
static var _one: CloudHalf

var _sheet: SubViewport
var _cam: Camera3D
var _halves: Dictionary = {}   # cloud mesh -> [plate for the sheet, ball in the main view]
var _plate := QuadMesh.new()


static func on() -> bool:
	return not "--whole-clouds" in OS.get_cmdline_user_args()


static func wanted() -> bool:
	return on() and (Quality.level < Quality.HIGH or _tried()) and not hold


## dev: --clouds-on-high=0.5 (or 0.7) tries them on High too, at that size.
static func _tried() -> bool:
	return Array(OS.get_cmdline_user_args()).any(func(x: String): return x.begins_with("--clouds-on-high"))


static func _try_part() -> float:
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--clouds-on-high="):
			return clampf(float(x.trim_prefix("--clouds-on-high=")), 0.25, 1.0)
	return 0.5


## Every cloud calls this when it is built.
static func watch(tree: SceneTree) -> void:
	if on() and _one == null and tree:
		_one = CloudHalf.new()
		_one.name = "CloudHalf"
		tree.root.add_child.call_deferred(_one)


## What a camera other than the main view's should see.
static func other_view(mask: int) -> int:
	return (mask & ~LAID) | WHOLE


func _ready() -> void:
	_plate.size = Vector2(2, 2)
	_make_sheet()
	RenderingServer.frame_pre_draw.connect(_place)


## The sheet lives in the match's view and goes with it: every match gets its own.
func _make_sheet() -> void:
	_sheet = SubViewport.new()
	_sheet.transparent_bg = true
	_sheet.msaa_3d = Viewport.MSAA_DISABLED
	_sheet.positional_shadow_atlas_size = 0
	_sheet.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sheet.size = Vector2i(8, 8)
	add_child(_sheet)
	_cam = Camera3D.new()
	_cam.cull_mask = LAYER
	var env := Environment.new()   # plain: the main view does the toning
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	_cam.environment = env
	_sheet.add_child(_cam)


func _exit_tree() -> void:
	if _one == self:
		_one = null
	if is_instance_valid(_sheet):
		_sheet.queue_free()


func _place() -> void:
	var mv := PhenomenaArt.main_view(self) if wanted() else {}
	var main: Camera3D = mv.get("cam")
	for c in _halves.keys():
		if not is_instance_valid(c):
			_halves.erase(c)
	if not is_instance_valid(_sheet) or _sheet.is_queued_for_deletion():
		for c in _halves.keys():   # laid from the lost sheet
			_whole(c)
		_make_sheet()
	if main == null or not main.is_inside_tree():
		for c in _halves.keys():   # _whole takes them out as it goes
			_whole(c)
		_sheet.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	var vp := main.get_viewport() as SubViewport
	if _sheet.get_parent() != vp:
		_sheet.reparent(vp)   # a view inside another is drawn before it: the sheet is of this frame, not the last
	var view := Vector2(vp.size) * vp.scaling_3d_scale * PART
	var eye := main.get_camera_transform()
	var spots: Array = []   # [cloud, Rect2 in the half-size view]
	for c in get_tree().get_nodes_in_group("cloud_volumes"):
		var mi := c as MeshInstance3D
		if mi == null or (mi.material_override as ShaderMaterial).shader != PhenomenaArt.CLOUD_VOLUME:
			continue
		if not mi.is_visible_in_tree():
			continue
		var r := _seen(eye.affine_inverse() * mi.global_position, mi.global_transform.basis.x.length(), main, view)
		if r.size.x > 0.0:
			spots.append([mi, r])
		elif _halves.has(mi):
			_set_place(mi, Rect2(), Vector2.ZERO, view, main.fov)
	# Shelves, tallest first.
	spots.sort_custom(func(a, b): return a[1].size.y > b[1].size.y or (a[1].size.y == b[1].size.y and a[0].get_instance_id() < b[0].get_instance_id()))
	var wide := (ceilf(view.x) + 8.0) * 2.0
	var x := 0.0
	var y := 0.0
	var shelf := 0.0
	var laid: Array = []
	for s in spots:
		var sz: Vector2 = s[1].size
		var nx := x
		var ny := y
		var ns := shelf
		if x + sz.x > wide:
			nx = 0.0
			ny = y + shelf
			ns = 0.0
		if ny + sz.y > view.y * MOST_ROWS + 8.0:
			_whole(s[0])
			continue
		x = nx + sz.x
		y = ny
		shelf = maxf(ns, sz.y)
		laid.append([s[0], s[1], Vector2(nx, ny)])
	if laid.is_empty():
		_sheet.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	# The sheet grows in steps of half a view, and never shrinks in a match.
	var step := ceilf(view.y * 0.5)
	var want := Vector2i(int(wide), int(ceilf((y + shelf) / step) * step))
	if _sheet.size.x != want.x:
		_sheet.size = want
	elif _sheet.size.y < want.y:
		_sheet.size.y = want.y
	main.cull_mask |= LAID
	_sheet.world_3d = vp.world_3d
	_sheet.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_cam.fov = main.fov
	_cam.near = main.near
	_cam.far = main.far
	RenderingServer.camera_set_transform(_cam.get_camera_rid(), eye)
	for l in laid:
		if not _halves.has(l[0]):
			_halve(l[0])
		_set_place(l[0], l[1], l[2], view, main.fov)


## Where a ball lies in the view, in whole sheet pixels with a rim; empty = out of it.
func _seen(at: Vector3, r: float, main: Camera3D, view: Vector2) -> Rect2:
	var ty := tan(deg_to_rad(main.fov) * 0.5)
	var h := _span(at.x, -at.z, r, ty * view.x / view.y)
	var v := _span(-at.y, -at.z, r, ty)
	if h.x >= h.y or v.x >= v.y:
		return Rect2()
	var a := (Vector2(h.x, v.x) * view).floor() - Vector2.ONE * PAD
	var b := (Vector2(h.y, v.y) * view).ceil() + Vector2.ONE * PAD
	return Rect2(a, b - a)


## From, to (0..1 across the picture) of a ball of radius r at side x, depth d.
func _span(x: float, d: float, r: float, half: float) -> Vector2:
	var far := Vector2(x, d).length()
	if far <= r * 1.01:
		return Vector2(0.0, 1.0)
	var mid := atan2(x, d)
	var open := asin(r / far)
	if mid - open >= PI * 0.5 or mid + open <= -PI * 0.5:
		return Vector2.ZERO
	var a := -INF if mid - open <= -1.55 else tan(mid - open)
	var b := INF if mid + open >= 1.55 else tan(mid + open)
	return Vector2(clampf(a / half * 0.5 + 0.5, 0.0, 1.0), clampf(b / half * 0.5 + 0.5, 0.0, 1.0))


func _halve(c: MeshInstance3D) -> void:
	var m := c.material_override as ShaderMaterial
	var pm := ShaderMaterial.new()
	pm.shader = MARCH
	for u in PhenomenaArt.CLOUD_VOLUME.get_shader_uniform_list():
		var v: Variant = m.get_shader_parameter(u.name)
		if v != null:
			pm.set_shader_parameter(u.name, v)
	var bm := ShaderMaterial.new()
	bm.shader = SHOW
	bm.set_shader_parameter("half_sheet", _sheet.get_texture())
	var plate := _part(c, _plate, pm, LAYER)
	plate.custom_aabb = AABB(Vector3.ONE * -1.0e4, Vector3.ONE * 2.0e4)   # it goes where the sheet wants it: never culled
	_halves[c] = [plate, _part(c, c.mesh, bm, LAID)]
	c.layers = WHOLE


func _part(c: MeshInstance3D, mesh: Mesh, mat: ShaderMaterial, layer: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.layers = layer
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.add_child(mi)
	return mi


func _set_place(c: MeshInstance3D, r: Rect2, at: Vector2, view: Vector2, fov: float) -> void:
	var m := c.material_override as ShaderMaterial
	var plate: MeshInstance3D = _halves[c][0]
	var ball: MeshInstance3D = _halves[c][1]
	ball.sorting_offset = c.sorting_offset
	plate.visible = r.size.x > 0.0
	for q: ShaderMaterial in [plate.material_override, ball.material_override]:
		q.set_shader_parameter("half_from", r.position)
		q.set_shader_parameter("half_at", at)
		q.set_shader_parameter("half_size", r.size)
		q.set_shader_parameter("half_view", view)
	var pm := plate.material_override as ShaderMaterial
	pm.set_shader_parameter("half_tan", tan(deg_to_rad(fov) * 0.5))
	for k in LIVE:
		var v: Variant = m.get_shader_parameter(k)
		if v != null:
			pm.set_shader_parameter(k, v)


## Back to marching at full size.
func _whole(c: MeshInstance3D) -> void:
	if not _halves.has(c):
		return
	for part: Node in _halves[c]:
		part.queue_free()
	_halves.erase(c)
	c.layers = Clarity.LAYER_FAR
