extends Control
## What a load was good for (vision, 30 Dec): under the line UNLOADED stands the ship the
## team saves for, solid as far as its price is paid, an outline beyond. What this load
## paid turns solid in one sweep. It stands and goes with that line, so whatever is more
## urgent takes both away, and a fight never shows it.

const SIDE := 120.0
const SWEEP := 1.4     # s
const BEFORE := 0.5    # s it first stands as it was
const FS := 14

var econ: Node
var what := []         # [ship, share before, share now]
var shown := 0.0       # how far it is solid now, 0 = it does not stand (guard)
var _pic: Texture2D
var _t := 0.0
var _mat := ShaderMaterial.new()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size = Vector2(SIDE, SIDE)
	visible = false
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;
uniform float solid = 0.0;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float in_it = step(UV.x, solid);
	float near_by = 0.0;
	float all = 1.0;
	for (int k = 0; k < 8; k++) {
		float a = texture(TEXTURE, UV + vec2(cos(float(k) * 0.785), sin(float(k) * 0.785)) * 0.013).a;
		near_by = max(near_by, a);
		all = min(all, a);
	}
	float line = clamp(near_by - all, 0.0, 1.0);
	vec4 off = vec4(vec3(0.72), line * 0.8 + c.a * 0.12);
	vec4 on = vec4(c.rgb * 1.25, c.a);
	COLOR = mix(off, on, in_it);
}"
	_mat.shader = sh
	material = _mat


func show_load(told: Array) -> void:
	what = told
	_pic = null
	_t = 0.0


func _process(dt: float) -> void:
	var ctl = econ.arena.controller
	var stands: bool = not what.is_empty() and ctl != null and not ctl.notice_idle() and str(ctl._notice.text).begins_with(Economy.UNLOADED) \
		and not (Clarity.fight_now or Clarity.map_open)
	if not stands:
		if visible:   # the line has gone: once is enough
			what = []
		visible = false
		shown = 0.0
		return
	if _pic == null:
		var d: Dictionary = DesignLib.get_design(what[0])
		if not econ.team_designs.get(what[0], {}).is_empty():
			d = econ.team_designs[what[0]]
		_pic = ShipPortrait.of(d, int(ctl.my().get("team", 0)))
		if _pic == null:
			return
	visible = true
	_t += dt
	var box: Rect2 = ctl._notice_block
	position = Vector2(box.get_center().x - SIDE * 0.5, box.end.y + 4.0)
	shown = lerpf(what[1], what[2], smoothstep(0.0, 1.0, (_t - BEFORE) / SWEEP))
	_mat.set_shader_parameter("solid", shown)
	modulate.a = ctl._notice.modulate.a
	queue_redraw()


func _draw() -> void:
	if _pic != null:
		draw_texture_rect(_pic, Rect2(Vector2.ZERO, size), false)
