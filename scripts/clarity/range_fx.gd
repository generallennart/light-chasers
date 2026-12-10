extends Node
## Combat cue timers (hit confirm, got hit) and the main view's camera.
## Bolt and flash minimum on-screen sizes live in the art (bolt_glow min_px,
## ArtFx.impact_flash); this node only runs the clarity beats around them.

var arena: Node
var controller: Node


func main_cam() -> Camera3D:
	if controller and controller._split_on() and controller._split and not controller._split._cams.is_empty():
		return controller._split._cams[0]
	return get_viewport().get_camera_3d()


func _process(delta: float) -> void:
	Clarity.hit_confirm = maxf(0.0, Clarity.hit_confirm - delta)
	Clarity.got_hit = maxf(0.0, Clarity.got_hit - delta)
	for m in Clarity.misses:
		m[2] = float(m[2]) - delta
	Clarity.misses = Clarity.misses.filter(func(m): return float(m[2]) > 0.0)
