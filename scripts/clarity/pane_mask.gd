class_name PaneMask
extends RefCounted
## A mark in the world may pass behind a panel, never over one (vision, 25 Dec).
## One mask for every layer that draws marks: what lies under a panel, a target
## window or the globe is not drawn at all, so nothing shows through their glass.
## (Clarity.behind_panels cuts single shapes, for a layer that also draws panels.)

const MOST := 24
const CODE := """shader_type canvas_item;
uniform vec4 panes[24];   // position, end
uniform int count = 0;
uniform vec4 keep[4];     // target windows this layer draws itself: never cut
uniform vec3 ball;        // the globe is round: centre, radius
varying vec2 at;
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy; }
void fragment() {
	bool own = false;
	for (int i = 0; i < 4; i++) {
		own = own || (all(greaterThan(at, keep[i].xy)) && all(lessThan(at, keep[i].zw)));
	}
	if (!own) {
		if (distance(at, ball.xy) < ball.z) { discard; }
		for (int i = 0; i < count; i++) {
			if (all(greaterThan(at, panes[i].xy)) && all(lessThan(at, panes[i].zw))) { discard; }
		}
	}
}
"""

static var _mats: Array[ShaderMaterial] = [null, null]   # behind panels; behind panels and target windows


## The layer `ctl` draws marks: they pass behind every panel, and behind the
## target windows too unless it draws those itself (`windows` false).
static func put_on(ctl: CanvasItem, windows := true) -> void:
	if _mats[0] == null:
		var sh := Shader.new()
		sh.code = CODE
		for k in 2:
			_mats[k] = ShaderMaterial.new()
			_mats[k].shader = sh
	ctl.material = _mats[int(windows)]


## This frame's panels and target windows. The globe is a ball, not its box.
static func lay(panels: Array[Rect2], windows: Array[Rect2], globe: Rect2) -> void:
	if _mats[0] == null:
		return
	var c := globe.get_center()
	for k in 2:
		var out := PackedVector4Array()
		for b in panels + (windows if k == 1 else ([] as Array[Rect2])):
			if b.has_area() and b != globe and out.size() < MOST:
				out.append(Vector4(b.position.x, b.position.y, b.end.x, b.end.y))
		_mats[k].set_shader_parameter("count", out.size())
		out.resize(MOST)
		_mats[k].set_shader_parameter("panes", out)
		var own := PackedVector4Array()
		for w in windows if k == 0 else ([] as Array[Rect2]):
			if own.size() < 4:
				var g := w.grow(4.0)   # its frame lies half outside
				own.append(Vector4(g.position.x, g.position.y, g.end.x, g.end.y))
		own.resize(4)
		_mats[k].set_shader_parameter("keep", own)
		_mats[k].set_shader_parameter("ball", Vector3(c.x, c.y, minf(globe.size.x, globe.size.y) * 0.5) if globe.has_area() else Vector3.ZERO)
