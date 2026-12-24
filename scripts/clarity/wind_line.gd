extends Node3D
## A Halberd winding up, in the world: a thin line in the shooter's colour from
## the gun to the hull, and on that hull, part by part, where the blade will cut
## (vision 23 Dec: on the ship, not floating before it). A shield that stops the
## stroke takes the mark: it then lies on the shield.
## Both keep their width on screen at any range (AIM, CUT), so the pilot far
## behind the ship reads the stroke as well as the gunner beside it; the cut is
## the thicker one and grows until it comes. A dark case round them keeps them
## readable on a bright nebula and in grey (vision 23 Dec).
## The aim line is the clock too: a pair of bars slides along it from the hull
## back to the gun, and the blade fires when they arrive. They move evenly on
## the screen, however steep the line is seen, and nothing covers them.

const AIM := 2.5   # px at 720 lines: gun to hull
const CUT := 3.5   # px at 720 lines: across the hull; GROW times as much at the last moment
const GROW := 1.8
const BAR := Vector2(20.0, 5.0)   # px at 720 lines: one bar, across the line and along it
const BAR_GAP := 12.0   # px between the middles of the two
const CASE := 3.0  # px more: the dark case
const CODE := """shader_type spatial;
render_mode unshaded, shadows_disabled, skip_vertex_transform, %s;
uniform vec3 col : source_color;
uniform float px;
void vertex() {
	vec4 mid = MODELVIEW_MATRIX * vec4(0.0, VERTEX.y, 0.0, 1.0);
	vec3 side = normalize(MODELVIEW_MATRIX[0].xyz) * VERTEX.x + normalize(MODELVIEW_MATRIX[2].xyz) * VERTEX.z;
	VERTEX = mid.xyz + side * max(-mid.z, 0.1) * px / (PROJECTION_MATRIX[1][1] * 720.0);
}
void fragment() { ALBEDO = col; }
"""
const BAR_CODE := """shader_type spatial;
render_mode unshaded, shadows_disabled, skip_vertex_transform, cull_disabled, depth_test_disabled;
uniform vec3 col : source_color;
uniform float gone;   // 0 = at the hull, 1 = at the gun
uniform float shift;  // px along the line
uniform vec2 size;    // px
void vertex() {
	vec3 gun = (MODELVIEW_MATRIX * vec4(0.0, -0.5, 0.0, 1.0)).xyz;
	vec3 hull = (MODELVIEW_MATRIX * vec4(0.0, 0.5, 0.0, 1.0)).xyz;
	// Only the part before the camera counts.
	if (gun.z > -1.0 && hull.z < -1.0) gun = mix(gun, hull, (gun.z + 1.0) / (gun.z - hull.z));
	else if (hull.z > -1.0 && gun.z < -1.0) hull = mix(hull, gun, (hull.z + 1.0) / (hull.z - gun.z));
	float t = gone * hull.z / mix(gun.z, hull.z, gone);   // even steps on the screen, not in metres
	vec3 mid = mix(hull, gun, clamp(t, 0.0, 1.0));
	vec2 way = gun.xy / max(-gun.z, 0.1) - hull.xy / max(-hull.z, 0.1);
	way = length(way) > 0.0005 ? normalize(way) : vec2(0.0, 1.0);
	vec2 off = vec2(way.y, -way.x) * VERTEX.x * size.x + way * (VERTEX.y * size.y + shift);
	VERTEX = mid + vec3(off * max(-mid.z, 0.1) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * 720.0), 0.0);
}
void fragment() { ALBEDO = col; }
"""

var arena: Node
var drawn := 0   # guard: 2 for each wind-up, the aim and the cut on the hull
var cut_at := PackedVector3Array()   # guard: where the last cut mark lies
var _used := 0
var _pool := []  # [core, case]
var _bars_used := 0
var _bars := []  # four quads for each clock: two bars, each with its case


func _process(_delta: float) -> void:
	drawn = 0
	_used = 0
	_bars_used = 0
	for id in arena.ships:
		var s = arena.ships[id]
		if not s.alive or s.wind.size() < 6 or s.stowed or not is_instance_valid(s):
			continue
		var gun: int = s.wind[5]
		var col: Color = arena.shot_color(arena.relation(id, s.team, s.seat_of[gun] if gun < s.seat_of.size() else ""), s.team)
		var a: Vector3 = s.wind[2]
		var b: Vector3 = s.wind[3]
		var from: Vector3 = s.global_transform * s.cell_pos(gun)
		var grown := lerpf(GROW, 1.0, clampf(float(s.wind[0]) / Defs.HALBERD_WIND, 0.0, 1.0))
		var cut := cut_marks(arena.ships.get(int(s.wind[4])), s.wind[1], a, b)
		cut_at = cut
		if cut.is_empty():   # it points past everybody
			_line(from, (a + b) * 0.5, col, AIM, false)
			_clock(from, (a + b) * 0.5, col, float(s.wind[0]))
			drawn += 1
			continue
		_line(from, cut[cut.size() / 2], col, AIM, false)
		_clock(from, cut[cut.size() / 2], col, float(s.wind[0]))
		drawn += 2
		for k in cut.size() - 1:
			if cut[k].distance_to(cut[k + 1]) < 5.0:   # a gap between two parts stays a gap
				_line(cut[k], cut[k + 1], col, CUT * grown, true)
	for k in range(_used, _pool.size()):
		_pool[k][0].visible = false
		_pool[k][1].visible = false
	for k in range(_bars_used, _bars.size()):
		for m: MeshInstance3D in _bars[k]:
			m.visible = false


## The two bars on the aim line: `left` seconds until the cut.
func _clock(gun: Vector3, hull: Vector3, col: Color, left: float) -> void:
	if gun.distance_to(hull) < 0.05:
		return
	if _bars_used >= _bars.size():
		_bars.append([_bar(false), _bar(true), _bar(false), _bar(true)])
	for k in 4:
		var m: MeshInstance3D = _bars[_bars_used][k]
		ShipSystems.place_beam(m, gun, hull)
		m.material_override.set_shader_parameter("gone", 1.0 - clampf(left / Defs.HALBERD_WIND, 0.0, 1.0))
		m.material_override.set_shader_parameter("shift", BAR_GAP * (k / 2 - 0.5))
		if k % 2 == 0:
			m.material_override.set_shader_parameter("col", col.lerp(Color.WHITE, 0.5))
	_bars_used += 1


static var _bar_code: Shader

func _bar(dark: bool) -> MeshInstance3D:
	if _bar_code == null:
		_bar_code = Shader.new()
		_bar_code.code = BAR_CODE
	var m := MeshInstance3D.new()
	m.mesh = QuadMesh.new()
	m.custom_aabb = AABB(Vector3(-9, -0.6, -9), Vector3(18, 1.2, 18))
	var mat := ShaderMaterial.new()
	mat.shader = _bar_code
	mat.set_shader_parameter("col", Color.BLACK)
	mat.set_shader_parameter("size", BAR + Vector2.ONE * CASE * 2.0 if dark else BAR)
	mat.render_priority = 5 if dark else 6
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m


## The blade's way over ship t, step by step as the shot will take it.
static func cut_marks(t: Node, from: Vector3, a: Vector3, b: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	if t == null or not t.alive:
		return out
	var dir := ((a + b) * 0.5 - from).normalized()
	for e: Dictionary in ShipSystems.halberd_steps(t, from, a, b):
		if e.part >= 0:
			out.append((e.skin if e.layers >= 2 else e.hull) - dir * 0.2)
	return out


func _line(a: Vector3, b: Vector3, col: Color, px: float, over: bool) -> void:
	if a.distance_to(b) < 0.05:
		return
	if _used >= _pool.size():
		_pool.append([_rod(false), _rod(true)])
	for k in 2:
		var m: MeshInstance3D = _pool[_used][k]
		if m.get_meta("over") != over:
			m.set_meta("over", over)
			m.material_override.shader = _shader(k == 1, over)
			m.material_override.render_priority = 4 - k if over else 0
		ShipSystems.place_beam(m, a, b)
		m.material_override.set_shader_parameter("px", px + CASE * k)
	_pool[_used][0].material_override.set_shader_parameter("col", col.lerp(Color.WHITE, 0.25))
	_used += 1


static var _code := {}   # [dark, over] -> Shader, shared by all lines

## The case shows round the line only; the cut (`over`) shows through your own hull.
static func _shader(dark: bool, over: bool) -> Shader:
	var key := [dark, over]
	if not _code.has(key):
		_code[key] = Shader.new()
		_code[key].code = CODE % (("cull_front" if dark else "cull_back") + (", depth_test_disabled" if over else ""))
	return _code[key]


## Every shader a line can need, for FxWarm: none compiles in the middle of a fight.
static func all_shaders() -> Array:
	return [_shader(false, false), _shader(true, false), _shader(false, true), _shader(true, true)]


func _rod(dark: bool) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 1.0
	c.bottom_radius = 1.0
	c.height = 1.0
	c.radial_segments = 8
	c.rings = 1
	m.mesh = c
	var mat := ShaderMaterial.new()
	mat.shader = _shader(dark, false)
	m.set_meta("over", false)
	mat.set_shader_parameter("col", Color.BLACK)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m
