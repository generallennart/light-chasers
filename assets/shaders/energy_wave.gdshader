shader_type spatial;
// Ship breakup shockwave (G 2026-12-10: "a wave of energy tearing out").
// Not a clean circle (G: "just circles"): a torn, turbulent front that is
// broken into ragged fragments, white-blue at the leading edge burning to
// orange behind, with radial streaks of debris-light dragged out after it.
// Lies flat in the ship's plane (quad, local Y up). Additive, Compatibility.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float progress = 0.0;     // 0..1 over the life
uniform float strength = 1.0;
uniform vec3 edge_col = vec3(0.85, 0.92, 1.0);
uniform vec3 hot_col = vec3(1.0, 0.55, 0.2);
uniform float seed = 0.0;

float h1(float x) { return fract(sin(x * 91.7 + seed * 13.1) * 43758.5453); }
float vn(float x) { float i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h1(i), h1(i + 1.0), f); }

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) discard;
	float a = atan(p.y, p.x) / 6.2832 + 0.5;
	float e = 1.0 - pow(1.0 - progress, 2.2);            // fast out, slowing
	float front = e * 0.97;
	// Ragged front: noisy radius along the circle, two scales.
	float wob = (vn(a * 23.0) - 0.5) * 0.06 + (vn(a * 71.0 + 5.0) - 0.5) * 0.025;
	float d = r - (front + wob * (0.4 + e));
	float w = 0.025 + 0.05 * e;
	float band = exp(-(d * d) / (w * w));
	// Torn: the band breaks into fragments that widen as it travels.
	float tear = smoothstep(0.25 + 0.35 * e, 0.6 + 0.25 * e, vn(a * 40.0 + seed));
	band *= mix(1.0, tear, 0.85);
	// Streaks dragged out behind the front.
	float lane = floor(a * 160.0);
	float on = step(0.86, h1(lane + 3.0));
	float trail = on * smoothstep(-0.16, 0.0, d) * (1.0 - step(0.0, d)) * (0.4 + 0.6 * h1(lane + 7.0));
	float fade = (1.0 - progress) * smoothstep(0.0, 0.04, progress);
	vec3 c = mix(hot_col, edge_col, clamp(band * 1.3, 0.0, 1.0)) * band * 2.2 + hot_col * trail * 0.35;
	// Edge-on the disc collapses to a hard line across the screen: fade it.
	float face = smoothstep(0.05, 0.4, abs(dot(normalize(NORMAL), normalize(VIEW))));
	ALBEDO = c * fade * strength * face;
}
