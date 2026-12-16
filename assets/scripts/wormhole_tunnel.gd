class_name WormholeTunnel
extends Node3D
## Wormhole transit look (art, G v0.15 "an animation through impossible
## spaces"; vision: not a hyperspace tunnel). Space folds over on itself:
## the view is mirrored into wedges and tiled inward in rings (worm_fold
## shader, the Tangled-space look), so you fall through endless copies of
## the same space, and echoes of your own ship hang ahead of you. After the
## swap (galaxy, p = 0.5) the copies are the destination, seen many times
## at once, until space unfolds round you. No flash, no shake, no strobing.
##
## Galaxy owns the timing (knob, ~6.5 s): add one with
## PhenomenaArt.wormhole_tunnel(host), call set_ship(ship) once and
## set_progress(p) every frame with p 0..1; it frees itself at p = 1.
##   0.00-0.22  space folds in (wedges + rings ease in, fall starts)
##   0.22-0.80  inside the fold: falling inward, slow turn, ship echoes ahead
##   0.80-1.00  space unfolds round the destination

const SH := preload("res://assets/shaders/worm_fold.gdshader")
const ECHOES := 3
const MAX_MESHES := 400

var progress := 0.0
var camera: Camera3D = null      # optional: force a camera (tools)
var ship: Node3D = null
var _layer: CanvasLayer
var _rect: ColorRect
var _mat: ShaderMaterial
var _fall := 0.0
var _echoes: Array = []          # Node3D copies of the ship's look
var _hidden: Array = []          # [node, was_visible]
var _span := 20.0                # m: the ship's length (echo spacing)


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 0
	add_child(_layer)
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SH
	_rect.material = _mat
	_layer.add_child(_rect)
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	set_progress(progress)


## The traveller's ship: echoes of it are placed ahead in the folded space.
func set_ship(s: Node3D) -> void:
	ship = s
	for e in _echoes:
		if is_instance_valid(e):
			e.queue_free()
	_echoes.clear()
	if ship == null or not is_instance_valid(ship):
		return
	var meshes: Array = []
	for mi in ship.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh and m.is_visible_in_tree():
			meshes.append(m)
			if meshes.size() >= MAX_MESHES:
				break
	if meshes.is_empty():
		return   # not built yet: _process tries again
	var inv := ship.global_transform.affine_inverse()
	var box := AABB()
	for i in meshes.size():
		var m: MeshInstance3D = meshes[i]
		var b: AABB = (inv * m.global_transform) * m.get_aabb()
		box = b if i == 0 else box.merge(b)
	_span = clampf(box.get_longest_axis_size(), 6.0, 400.0)
	for k in ECHOES:
		var root := Node3D.new()
		root.name = "Echo%d" % k
		add_child(root)
		root.top_level = true
		for m in meshes:
			var c := MeshInstance3D.new()
			c.mesh = m.mesh
			c.material_override = m.material_override
			for si in m.get_surface_override_material_count():
				c.set_surface_override_material(si, m.get_surface_override_material(si))
			c.transform = inv * m.global_transform
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(c)
		_echoes.append(root)


## Nodes on the path (the wormhole mouths): hidden while space is folded.
func hide_while_inside(nodes: Array) -> void:
	for n in nodes:
		if n is Node3D and is_instance_valid(n):
			_hidden.append([n, (n as Node3D).visible])


func set_progress(p: float) -> void:
	progress = clampf(p, 0.0, 1.0)


func _process(delta: float) -> void:
	var cam := camera
	if cam == null:
		cam = PhenomenaArt.place_over_view(_rect, _layer)
	var vp: Viewport = cam.get_viewport() if cam and is_instance_valid(cam) else null
	if vp is SubViewport:
		_mat.set_shader_parameter("view_tex", vp.get_texture())
		_mat.set_shader_parameter("use_view", true)
	else:
		_mat.set_shader_parameter("use_view", false)
	if _rect.get_parent() == _layer:   # no split view (tools): cover the window
		_layer.layer = 5
		_rect.position = Vector2.ZERO
		_rect.size = get_viewport().get_visible_rect().size
	var p := progress
	var fold := smoothstep(0.0, 0.22, p) * (1.0 - smoothstep(0.8, 1.0, p))
	# Fall inward: slow at the ends, fastest mid-trip; never strobing
	# (a ring takes >= 0.7 s to pass even at the peak).
	_fall += delta * (0.25 + 1.0 * sin(PI * p))
	_mat.set_shader_parameter("fold", fold)
	_mat.set_shader_parameter("fall", _fall)
	_mat.set_shader_parameter("twist", 0.9 * (p - 0.5))
	_mat.set_shader_parameter("aspect", _rect.size.x / maxf(_rect.size.y, 1.0))
	_rect.visible = fold > 0.001
	if _echoes.is_empty() and ship != null and is_instance_valid(ship) and Engine.get_process_frames() % 10 == 0:
		set_ship(ship)
	_place_echoes(fold)
	for h in _hidden:
		if is_instance_valid(h[0]):
			(h[0] as Node3D).visible = bool(h[1]) and fold < 0.5
	if p >= 1.0:
		queue_free()


## Echoes ahead along the ship's nose, each a little turned (space here
## does not sit straight) and fainter with distance.
func _place_echoes(fold: float) -> void:
	if ship == null or not is_instance_valid(ship) or _echoes.is_empty():
		return
	var gt := ship.global_transform
	var fwd := -gt.basis.z.normalized()
	var span := _span
	for k in _echoes.size():
		var e: Node3D = _echoes[k]
		var d := span * (1.5 + 1.4 * k)
		var turn := Basis(fwd, 0.35 * (k + 1) * (1.0 if k % 2 == 0 else -1.0) * fold)
		e.global_transform = Transform3D(turn * gt.basis, gt.origin + fwd * d)
		# Echoes grow in as space folds and shrink away as it unfolds (size,
		# not alpha: they stay solid, unmistakably your ship).
		var a := smoothstep(0.25, 0.8, fold) * (1.0 - 0.15 * k)
		e.visible = a > 0.05
		e.scale = Vector3.ONE * maxf(a, 0.01)


func _exit_tree() -> void:
	for h in _hidden:
		if is_instance_valid(h[0]):
			(h[0] as Node3D).visible = bool(h[1])
	if is_instance_valid(_rect) and not _rect.is_queued_for_deletion():
		_rect.queue_free()
