shader_type spatial;
// Laser bolt glow: additive, soft edges (bright along the axis, fading to
// nothing at the silhouette) and soft ends (vertex colour alpha), so a bolt
// reads as a streak of light, not a solid tube. Compatibility-safe.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.3, 0.2, 1.0);
uniform float energy = 1.5;
uniform float falloff = 1.6;

void fragment() {
	float f = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	ALBEDO = color.rgb * energy * pow(f, falloff) * COLOR.a;
}
