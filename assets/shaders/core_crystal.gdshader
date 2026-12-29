// The match Core's crystal: its own light, a shade per facet (vertex colour) so
// it stays a cut stone and not a white blob. Breathes slowly, never flashes.
shader_type spatial;
render_mode unshaded, cull_back;

uniform vec4 lit : source_color = vec4(1.0, 0.97, 0.9, 1.0);
uniform vec4 deep : source_color = vec4(0.42, 0.36, 0.62, 1.0);
uniform float far_left = 1.0;   // of its light from 700 m on; full up to 60 m

void fragment() {
	float k = smoothstep(0.35, 1.0, COLOR.r);
	ALBEDO = mix(deep.rgb, lit.rgb, k) * (0.96 + 0.04 * sin(TIME * 1.6)) * mix(1.0, far_left, smoothstep(60.0, 700.0, length(VERTEX)));
}
