class_name FoeGhost
## An enemy bot one step away, hidden by a door, a wall or by you: its outline
## shines through in its team's colour (QA round 45: its body was behind the
## door, its name on your own head). Only NEAR, on your deck, aboard the ship
## you walk in. A picture of every peer's own; nothing here decides anything.

const NEAR := 5.0      # m
const THICK := 0.95    # m a thing must stand before it: its own arms do not count
const CODE := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_back, shadows_disabled, fog_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float thick = 0.95;
void fragment() {
	vec4 p = INV_PROJECTION_MATRIX * vec4(vec3(SCREEN_UV, textureLod(depth_tex, SCREEN_UV, 0.0).r) * 2.0 - 1.0, 1.0);
	if (-VERTEX.z < -p.z / p.w + thick) {
		discard;
	}
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = tint.rgb;
	ALPHA = mix(0.5, 0.95, rim);
}
"""

static var _shader: Shader
static var _mats := {}   # team colour -> material


static func shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = CODE
	return _shader


static func _mat(tint: Color) -> ShaderMaterial:
	if not _mats.has(tint):
		var m := ShaderMaterial.new()
		m.shader = shader()
		m.set_shader_parameter("tint", tint)
		m.set_shader_parameter("thick", THICK)
		_mats[tint] = m
	return _mats[tint]


## Near enough to be shown through what hides it. me, it: spots in one ship.
static func shows(me: Vector3, it: Vector3) -> bool:
	return absf(me.y - it.y) < 1.5 and Vector2(me.x - it.x, me.z - it.z).length() < NEAR


static func put(body: Node3D, on: bool, tint: Color) -> void:
	if bool(body.get_meta("ghost", false)) == on:
		return
	body.set_meta("ghost", on)
	for m: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		m.material_overlay = _mat(tint) if on else null
