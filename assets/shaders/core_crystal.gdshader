// The match Core's crystal: its own light, a shade per facet (vertex colour) so
// it stays a cut stone and not a white blob. Breathes slowly, never flashes.
shader_type spatial;
render_mode unshaded, cull_back;

uniform vec4 lit : source_color = vec4(1.0, 0.97, 0.9, 1.0);
uniform vec4 deep : source_color = vec4(0.42, 0.36, 0.62, 1.0);
uniform float far_left = 1.0;   // of its light from 700 m on; full up to 60 m

void fragment() {
	// Far off it is one steady point: it neither breathes nor glitters as its facets
	// turn (vision, 30 Dec; guard: tools/core_far_check.gd).
	float off = smoothstep(60.0, 700.0, length(VERTEX));
	float k = mix(smoothstep(0.35, 1.0, COLOR.r), 0.7, off);
	float breath = 1.0 - 0.04 * (1.0 - off) * (1.0 - sin(TIME * 1.6));
	ALBEDO = mix(deep.rgb, lit.rgb, k) * breath * mix(1.0, far_left, off);
}
