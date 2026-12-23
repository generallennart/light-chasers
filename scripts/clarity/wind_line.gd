extends Node3D
## A Halberd winding up, in the world: a thin line in the shooter's colour from
## the gun to the spot it points at, and across it the 12 m the cut will take.
## Both keep their width on screen at any range (AIM, CUT), so the pilot far
## behind the ship reads the stroke as well as the gunner beside it; the cut is
## the thicker one and grows until it comes. A dark case round them keeps them
## readable on a bright nebula and in grey (vision 23 Dec).

const AIM := 2.5   # px at 720 lines: gun to hull
const CUT := 5.0   # px at 720 lines: across the hull; GROW times as much at the last moment
const GROW := 1.8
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

var arena: Node
var drawn := 0   # guard: lines on screen
var _pool := []  # [core, case]


func _process(_delta: float) -> void:
	drawn = 0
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
		_line(from, (a + b) * 0.5, col, AIM)
		_line(a, b, col, CUT * grown)
	for k in range(drawn, _pool.size()):
		_pool[k][0].visible = false
		_pool[k][1].visible = false


func _line(a: Vector3, b: Vector3, col: Color, px: float) -> void:
	if drawn >= _pool.size():
		_pool.append([_rod(false), _rod(true)])
	for k in 2:
		var m: MeshInstance3D = _pool[drawn][k]
		ShipSystems.place_beam(m, a, b)
		m.material_override.set_shader_parameter("px", px + CASE * k)
	_pool[drawn][0].material_override.set_shader_parameter("col", col.lerp(Color.WHITE, 0.25))
	drawn += 1


static var _code := {}   # dark -> Shader, shared by all lines


func _rod(dark: bool) -> MeshInstance3D:
	if not _code.has(dark):
		_code[dark] = Shader.new()
		_code[dark].code = CODE % ("cull_front" if dark else "cull_back")   # the case shows round the line only
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 1.0
	c.bottom_radius = 1.0
	c.height = 1.0
	c.radial_segments = 8
	c.rings = 1
	m.mesh = c
	var mat := ShaderMaterial.new()
	mat.shader = _code[dark]
	mat.set_shader_parameter("col", Color.BLACK)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m
