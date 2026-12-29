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
// 1 = keep the front thin and dim where it is wide on the screen (a ship that
// dies next to you must not throw a white sheet over the view); 0 = your own ship.
uniform float calm = 1.0;

float h1(float x) { return fract(sin(x * 91.7 + seed * 13.1) * 43758.5453); }

// The same noise round a circle: x runs 0..n and meets itself without a seam.
float ring(float a, float n, float off) { float x = a * n, i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h1(mod(i, n) + off), h1(mod(i + 1.0, n) + off), f); }

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float per_view = max(fwidth(r) * VIEWPORT_SIZE.y, 1e-5);   // quad units in one screen height
	if (r > 1.0) discard;
	float a = atan(p.y, p.x) / 6.2832 + 0.5;
	float e = 1.0 - pow(1.0 - progress, 2.2);            // fast out, slowing
	float front = e * 0.97;
	float wide = calm * smoothstep(0.008, 0.045, (0.035 + 0.11 * e) / per_view);
	// Ragged front: noisy radius along the circle, two scales.
	float wob = (ring(a, 23.0, 0.0) - 0.5) * 0.06 + (ring(a, 71.0, 5.0) - 0.5) * 0.025;
	float d = r - (front + wob * (0.4 + e) * (1.0 - 0.45 * wide));   // close up a deep wobble reads as a loose string
	// A thin white leading edge with a soft orange wake behind it. Seen
	// face-on (top-down camera) a thick even band read as a ring of white
	// blocks (vision r4): keep the white a hairline and the body glow soft.
	float wl = 0.012 + 0.02 * e;
	float wt = 0.035 + 0.11 * e;
	wl = mix(wl, min(wl, 0.005 * per_view), wide);
	wt = mix(wt, min(wt, 0.07 * per_view), wide);
	float band = d > 0.0 ? exp(-(d * d) / (wl * wl)) : exp(-(d * d) / (wt * wt));
	float lead = exp(-(d * d) / (wl * wl * 0.8));
	// Torn: the band breaks into fragments that widen as it travels, with
	// long tapered ends (no square-cut ends).
	float tear = smoothstep(0.15 + 0.3 * e, 0.8 + 0.15 * e, ring(a, 26.0, 100.0) * 0.7 + ring(a, 63.0, 200.0) * 0.3);
	band *= mix(1.0, tear, 0.85);
	lead *= mix(1.0, tear, 0.9 + 0.08 * wide);
	// Streaks dragged out behind the front.
	float lane = floor(a * 160.0);
	float on = step(0.86, h1(lane + 3.0));
	float trail = on * smoothstep(-0.16, 0.0, d) * (1.0 - step(0.0, d)) * (0.4 + 0.6 * h1(lane + 7.0));
	float fade = (1.0 - progress) * smoothstep(0.0, 0.04, progress);
	vec3 c = edge_col * lead * 1.7 * (1.0 - 0.84 * wide) + (hot_col * band * 1.15 + hot_col * trail * 0.35) * (1.0 - 0.88 * wide);
	// Edge-on the disc collapses to a hard line across the screen: fade it.
	float face = smoothstep(0.05, 0.4, abs(dot(normalize(NORMAL), normalize(VIEW))));
	ALBEDO = c * fade * strength * face;
}
