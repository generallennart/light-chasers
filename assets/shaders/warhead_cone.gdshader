shader_type spatial;
// Light that stands up out of the open launcher. UV.y 0 at the top.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform vec4 color : source_color = vec4(0.62, 0.30, 1.0, 1.0);
uniform float power : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float side = abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = color.rgb * pow(UV.y, 2.0) * side * side * 0.9 * power;
}
