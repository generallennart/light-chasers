class_name WormholeTunnel
extends Node3D
## Wormhole transit look (art, G v0.15). Galaxy owns the timing: add one with
## PhenomenaArt.wormhole_tunnel(host), call set_progress(p) every frame with
## p 0..1, and it frees itself after p reaches 1. It follows the camera that
## draws the game (split view 0 in matches), so the tube surrounds the view
## and the chased ship stays visible inside it.
##   0.00-0.15  walls close round the view (the old system fades out)
##   0.15-0.85  inside the throat: streaks and ribs rush past, squeeze at 0.5
##   0.85-1.00  the exit opens: warm light floods in, a short soft flash
##              (never full white: <= 0.55), walls fall away to the new system

const SH := preload("res://assets/shaders/worm_tunnel.gdshader")
const RADIUS := 140.0     # m: wider than the chase camera's distance
const LENGTH := 6000.0
const BEHIND := 400.0     # m of tube behind the camera

var progress := 0.0
var camera: Camera3D = null   # optional: force a camera (tools)
var _mat: ShaderMaterial
var _tube: MeshInstance3D
var _flash: ColorRect
var _flash_layer: CanvasLayer
var _travel := 0.0
var _hidden: Array = []      # [node, was_visible]: world bits on the axis hidden while covered


func _ready() -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = RADIUS
	cm.bottom_radius = RADIUS
	cm.height = LENGTH
	cm.radial_segments = 48
	cm.rings = 24
	cm.cap_top = false
	cm.cap_bottom = false
	_mat = ShaderMaterial.new()
	_mat.shader = SH
	_mat.render_priority = 2
	_mat.set_shader_parameter("seed", randf() * 10.0)
	_tube = MeshInstance3D.new()
	_tube.mesh = cm
	_tube.material_override = _mat
	_tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tube.extra_cull_margin = 16384.0
	# Cylinder axis is +Y; lay it along -Z (ahead), top end (UV.y 0) far ahead.
	_tube.rotation = Vector3(-PI * 0.5, 0, 0)
	_tube.position = Vector3(0, 0, -(LENGTH * 0.5 - BEHIND))
	add_child(_tube)
	_flash = ColorRect.new()
	_flash.color = Color(1.0, 0.95, 0.88, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_layer = CanvasLayer.new()
	_flash_layer.layer = 1
	add_child(_flash_layer)
	_flash_layer.add_child(_flash)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	set_progress(progress)


## Nodes that sit on the tube's axis (the wormhole mouths): hidden while the
## walls cover the view, shown again as they open.
func hide_while_inside(nodes: Array) -> void:
	for n in nodes:
		if n is Node3D and is_instance_valid(n):
			_hidden.append([n, (n as Node3D).visible])


func set_progress(p: float) -> void:
	progress = clampf(p, 0.0, 1.0)


func _process(delta: float) -> void:
	var cam := camera
	if cam == null:
		cam = PhenomenaArt.place_over_view(_flash, _flash_layer)
	if cam == null or not is_instance_valid(cam):
		return
	global_transform = Transform3D(cam.global_basis.orthonormalized(), cam.global_position)
	var p := progress
	var cover := smoothstep(0.0, 0.15, p) * (1.0 - smoothstep(0.9, 1.0, p))
	var speed := 2.0 + 26.0 * sin(PI * p)          # texture units per second
	_travel += speed * delta
	_mat.set_shader_parameter("progress", p)
	_mat.set_shader_parameter("cover", cover)
	_mat.set_shader_parameter("travel", _travel)
	# Entry and exit: the throat's walls pinch in and open out.
	var pinch := 1.0 + 2.5 * (1.0 - smoothstep(0.0, 0.15, p))   # walls close in; on exit they fade, no widening ring
	_tube.scale = Vector3(pinch, 1.0, pinch)
	_tube.visible = cover > 0.002
	for h in _hidden:
		if is_instance_valid(h[0]):
			(h[0] as Node3D).visible = bool(h[1]) and cover < 0.5
	var fl := smoothstep(0.84, 0.93, p) * (1.0 - smoothstep(0.93, 1.0, p))
	_flash.color.a = 0.55 * fl
	if _flash.get_parent() == _flash_layer:   # no split view (tools): cover the window
		_flash.position = Vector2.ZERO
		_flash.size = get_viewport().get_visible_rect().size
	if p >= 1.0:
		queue_free()


func _exit_tree() -> void:
	for h in _hidden:
		if is_instance_valid(h[0]):
			(h[0] as Node3D).visible = bool(h[1])
	# The flash may have been moved under the split view: take it along.
	if is_instance_valid(_flash) and not _flash.is_queued_for_deletion():
		_flash.queue_free()
