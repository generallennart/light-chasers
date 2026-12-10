shader_type spatial;
// Laser bolt glow: additive, soft edges (bright along the axis, fading to
// nothing at the silhouette) and soft ends (vertex colour alpha), so a bolt
// reads as a streak of light, not a solid tube. Compatibility-safe.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.3, 0.2, 1.0);
uniform float energy = 1.5;
uniform float falloff = 1.6;

// Width is sized to read at 300 m; up close (gun POV) that is a wall of
// light, so the glow narrows toward its core within ~25 m of the lens.
void vertex() {
	vec4 vv = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float k = clamp(-vv.z / 25.0, 0.22, 1.0);
	VERTEX.xz *= k;
}

void fragment() {
	float f = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	// Fades at the lens (gun POV: a bolt leaving your own barrel is a streak, not a wall of light).
	ALBEDO = color.rgb * energy * pow(f, falloff) * COLOR.a * smoothstep(1.5, 9.0, -VERTEX.z);
}
