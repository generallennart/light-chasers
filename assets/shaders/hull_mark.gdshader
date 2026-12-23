shader_type spatial;
// Cuts and burnt patches a beam leaves on the plating: they cool from white
// through orange to black and stay black.
// Custom: r = heat 0..1, g = 1 for a round burnt patch, b = seed.
// Color: where the patch's middle is and how far the box reaches, in patch radii.
render_mode unshaded, cull_back, shadows_disabled, fog_disabled;
varying vec4 cd;
varying vec2 lp;
void vertex() { cd = INSTANCE_CUSTOM; lp = VERTEX.xz * 2.0 * COLOR.zw - COLOR.xy; }
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	float r = 0.0;
	if (cd.g > 0.5) {
		// A ragged round burn, not a square.
		float a = atan(lp.y, lp.x);
		r = length(lp) + 0.10 * sin(a * 5.0 + cd.b * 20.0) + 0.07 * sin(a * 11.0 + cd.b * 9.0);
		if (r > 0.95) discard;
	}
	float t = cd.r * mix(1.0, smoothstep(1.0, 0.2, r), cd.g);   // a burn is hottest in the middle
	vec3 hot = mix(vec3(0.9, 0.13, 0.02), vec3(1.0, 0.55, 0.12), smoothstep(0.25, 0.6, t));
	hot = mix(hot, vec3(1.0, 0.95, 0.85), smoothstep(0.65, 0.95, t));
	ALBEDO = vec3(0.018, 0.016, 0.017) + hot * smoothstep(0.02, 0.5, t) * (0.6 + 1.6 * t);
}
