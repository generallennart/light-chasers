class_name HeatEdge
extends CanvasLayer
## Screen-edge heat shimmer while the viewed ship is in (or within
## Clarity.PROM_NEAR of) a solar prominence: the honest cue now that the tube
## surface itself fades near the camera (no white-out). Clarity owns the
## trigger (Clarity.prominence_in) and the HUD line; this is the look.
## HeatEdge.tick(host) from anything that runs every frame near stars.

const PULSE_HZ := 1.0     # the burn's beat
const EASE_S := 0.6

static var _one: WeakRef
var _rect: ColorRect
var _amt := 0.0
var _t := 0.0


static func tick(host: Node) -> void:
	var cur: HeatEdge = _one.get_ref() if _one else null
	if cur != null and is_instance_valid(cur):
		return
	if Clarity.prominence_in <= 0.0 or host == null or not host.is_inside_tree():
		return
	var h := HeatEdge.new()
	h.name = "HeatEdge"
	h.layer = 59
	host.get_tree().root.add_child.call_deferred(h)   # safe from _ready too
	_one = weakref(h)


func _ready() -> void:
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/heat_edge.gdshader")
	_rect.material = m
	add_child(_rect)


func _process(dt: float) -> void:
	var want := clampf(Clarity.prominence_in, 0.0, 1.0)
	_amt = move_toward(_amt, want, dt / EASE_S)
	if _amt <= 0.0 and want <= 0.0:
		queue_free()
		return
	_t += dt
	PhenomenaArt.place_over_view(_rect, self)
	var m := _rect.material as ShaderMaterial
	var s := _rect.size
	m.set_shader_parameter("amount", _amt)
	m.set_shader_parameter("pulse", pow(0.5 + 0.5 * sin(_t * TAU * PULSE_HZ), 2.0) * smoothstep(0.6, 1.0, want))
	m.set_shader_parameter("aspect", s.x / maxf(s.y, 1.0))
