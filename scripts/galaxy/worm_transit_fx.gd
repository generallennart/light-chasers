class_name WormTransitFx
extends CanvasLayer
## The wormhole transit seen by everyone aboard (galaxy._worm_fx) for
## Galaxy.WORM_TRANSIT seconds. The look is art's 3D throat round the camera
## (PhenomenaArt.wormhole_tunnel, art-v15); world labels hide while inside
## (art: they smear across the walls). The older full-screen pass
## (worm_transit.gdshader) stays behind the knob SCREEN_PASS for comparison.

const SH := preload("res://assets/shaders/worm_transit.gdshader")
const SCREEN_PASS := false

var dur := 4.0
var hold := -1.0   # tools: >= 0 shows this progress still
var ship: Node3D   # the ship in transit (for art's echoes of it)
var _t := 0.0
var _mat: ShaderMaterial
var _tunnel: Node
var _snd: AudioStreamPlayer   # the pull, timed to the swap at half way
var _hidden: Array = []   # Label3D nodes hidden for the transit
var _swapped := false
var _before := false


static func play(parent: Node, secs: float, ship: Node3D = null) -> WormTransitFx:
	for c in parent.get_children():
		if c is WormTransitFx:
			c._t = 0.0
			c.dur = secs
			return c
	var fx := WormTransitFx.new()
	fx.dur = secs
	fx.ship = ship
	parent.add_child(fx)
	return fx


func _ready() -> void:
	layer = 40
	if SCREEN_PASS or hold >= 0.0:
		var rect := ColorRect.new()
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mat = ShaderMaterial.new()
		_mat.shader = SH
		rect.material = _mat
		add_child(rect)
	if hold < 0.0:
		_snd = Sfx.ui("sp_worm_transit", -10.0)
		_tunnel = PhenomenaArt.wormhole_tunnel(get_parent())
		# Art draws echoes of your own ship in the folded space when it can.
		if ship != null and _tunnel.has_method("set_ship"):
			_tunnel.set_ship(ship)
		var g = get_parent().get("galaxy")
		if g and ship != null:
			if _tunnel.has_method("echo_scenery"):
				_tunnel.echo_scenery(g.worm_scenery(ship.global_position, g.ship_system(ship)))
			if _tunnel.has_method("hide_while_inside"):
				_tunnel.hide_while_inside(g.worm_mouths())
		for l in get_tree().root.find_children("*", "Label3D", true, false):
			if (l as Label3D).visible:
				l.visible = false
				_hidden.append(l)


func _process(delta: float) -> void:
	_t += delta
	# Left the ship (died, respawned, swapped seats): the ride ends for you.
	if hold < 0.0 and ship != null:
		var arena = get_parent()
		var me: Dictionary = arena.controller.my() if arena.get("controller") else {}
		if not is_instance_valid(ship) or (me.get("ship", 0) != ship.get("ship_id") and me.get("walk", 0) != ship.get("ship_id")):
			_finish()
			return
	var p: float = hold if hold >= 0.0 else clampf(_t / dur, 0.0, 1.0)
	if _mat:
		var vp := get_viewport().get_visible_rect().size
		_mat.set_shader_parameter("aspect", vp.x / maxf(vp.y, 1.0))
		_mat.set_shader_parameter("progress", p)
	if is_instance_valid(_tunnel):
		_tunnel.set_progress(p)
		# Past the swap: the destination's scenery echoes now (art: at p ~0.5
		# the view is fully folded, so the change cannot be seen).
		if not _before and p >= 0.46 and _tunnel.has_method("before_swap"):
			_before = true
			_tunnel.before_swap()   # host moves the ship at 0.5: art keeps the departure view to blend
		if not _swapped and p >= 0.52 and ship != null and is_instance_valid(ship) and _tunnel.has_method("echo_scenery"):
			_swapped = true
			var g = get_parent().get("galaxy")
			if g:
				_tunnel.echo_scenery(g.worm_scenery(ship.global_position, g.ship_system(ship)))
	if hold < 0.0 and _t >= dur:
		_finish()


func _finish() -> void:
	if is_instance_valid(_snd) and _t < dur:   # you left the ship on the way
		_snd.stop()
		_snd.queue_free()
	for l in _hidden:
		if is_instance_valid(l):
			l.visible = true
	_hidden.clear()
	if is_instance_valid(_tunnel):
		_tunnel.queue_free()
	queue_free()


func _exit_tree() -> void:
	for l in _hidden:
		if is_instance_valid(l):
			l.visible = true
