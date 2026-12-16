class_name WormTransitFx
extends CanvasLayer
## The wormhole transit seen by everyone aboard (galaxy._worm_fx): a
## full-screen pass over the real view for Galaxy.WORM_TRANSIT seconds
## (worm_transit.gdshader). Frees itself when done. Under the HUD's top
## cards so "WORMHOLE" notices stay readable.

const SH := preload("res://assets/shaders/worm_transit.gdshader")

var dur := 4.0
var hold := -1.0   # tools: >= 0 shows this progress still
var _t := 0.0
var _mat: ShaderMaterial
var _tunnel: Node3D   # art's 3D tunnel under the camera, when PhenomenaArt has one


static func play(parent: Node, secs: float) -> WormTransitFx:
	for c in parent.get_children():
		if c is WormTransitFx:
			c._t = 0.0
			c.dur = secs
			return c
	var fx := WormTransitFx.new()
	fx.dur = secs
	parent.add_child(fx)
	return fx


func _ready() -> void:
	layer = 40
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SH
	rect.material = _mat
	add_child(rect)
	# Art (art-v15) adds PhenomenaArt.wormhole_tunnel(): a Node3D for under
	# the camera with set_progress(p). Layered under this screen pass.
	var pa: Script = load("res://scripts/galaxy/phenomena_art.gd")
	var cam := get_viewport().get_camera_3d()
	if cam and hold < 0.0:
		for m in pa.get_script_method_list():
			if m.name == "wormhole_tunnel":
				_tunnel = PhenomenaArt.call("wormhole_tunnel", 0.0)
				cam.add_child(_tunnel)
				break


func _process(delta: float) -> void:
	_t += delta
	var vp := get_viewport().get_visible_rect().size
	_mat.set_shader_parameter("aspect", vp.x / maxf(vp.y, 1.0))
	_mat.set_shader_parameter("progress", hold if hold >= 0.0 else _t / dur)
	if is_instance_valid(_tunnel) and _tunnel.has_method("set_progress"):
		_tunnel.set_progress(clampf(_t / dur, 0.0, 1.0))
	if hold < 0.0 and _t >= dur:
		if is_instance_valid(_tunnel):
			_tunnel.queue_free()
		queue_free()
