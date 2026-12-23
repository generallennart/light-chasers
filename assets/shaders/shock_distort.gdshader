shader_type spatial;
// Blast shockwave (G 2026-12-10: deaths need oomph, "distortions and
// shockwaves"): an expanding sphere with a hot, thin rim that sweeps out
// through the smoke. Additive only: a screen-copy refraction cut dark,
// blocky bands through the smoke in Compatibility (the copy is taken
// before transparent fx are drawn), so the "distortion" is sold by the
// rim plus camera shake instead.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform float progress = 0.0;    // 0..1 over the wave's life
uniform float strength = 1.0;
uniform vec3 edge_col = vec3(1.0, 0.8, 0.55);

varying flat float clear_of;   // fades out before the sphere swallows the camera (its front faces would vanish in one frame)

void vertex() {
	float radius = length(MODEL_MATRIX[0].xyz);
	clear_of = smoothstep(1.0, 2.0, distance(INV_VIEW_MATRIX[3].xyz, MODEL_MATRIX[3].xyz) / max(radius, 0.001));
}

void fragment() {
	float f = 1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float life = (1.0 - progress) * (1.0 - progress) * smoothstep(0.0, 0.05, progress);
	// No visible rim: any edge on a sphere reads as a drawn circle (G: "just
	// circles"). A soft expanding flash of heat, brightest in the middle,
	// sells the push; the camera shake does the rest.
	float core = (1.0 - f) * (1.0 - f);
	ALBEDO = edge_col * core * 0.22 * life * strength * clear_of;
}
