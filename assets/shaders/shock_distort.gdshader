shader_type spatial;
// Blast shockwave (G 2026-12-10: deaths need oomph, "distortions and
// shockwaves"): an expanding sphere with a hot, thin rim that sweeps out
// through the smoke. Additive only: a screen-copy refraction cut dark,
// blocky bands through the smoke in Compatibility (the copy is taken
// before transparent fx are drawn), so the "distortion" is sold by the
// rim plus camera shake instead.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

uniform float progress = 0.0;    // 0..1 over the wave's life
uniform float strength = 1.0;
uniform vec3 edge_col = vec3(1.0, 0.8, 0.55);

void fragment() {
	float f = 1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float rim = smoothstep(0.55, 0.97, f) * (1.0 - smoothstep(0.97, 1.0, f));
	float life = (1.0 - progress) * (1.0 - progress) * smoothstep(0.0, 0.05, progress);
	// Faint fill so the bubble reads as a pressure front, rim does the rest.
	float fill = 0.04 * (1.0 - f);
	ALBEDO = edge_col * (rim * rim * 1.1 + fill) * life * strength;
}
