shader_type spatial;
// Inside a jump gate: a slow, deep swirl of light being pulled into the
// lane, with streaks of stars racing to the centre. Additive and soft at
// the rim so it never reads as a flat disc. Compatibility-safe.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 col_a = vec3(0.45, 0.75, 1.0);
uniform vec3 col_b = vec3(0.9, 0.95, 1.0);
uniform float intensity = 0.55;
uniform float charge = 0.0;      // 0..1 brighter while someone charges a jump

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r > 1.0) discard;
	float a = atan(p.y, p.x);
	float t = TIME * 0.12;
	// Log-spiral coordinates: arms wind inwards.
	float s = a / 6.2832 + log(r + 0.02) * 0.35 - t;
	float arms = n(vec2(s * 6.0, r * 3.0 - t * 2.0)) * 0.6 + n(vec2(s * 13.0, r * 7.0)) * 0.4;
	arms = smoothstep(0.35, 0.95, arms);
	// Star streaks falling inward.
	float lane = floor(a / 6.2832 * 90.0);
	float fall = fract(r * 1.2 + TIME * (0.25 + h(vec2(lane, 1.0)) * 0.4) + h(vec2(lane, 2.0)));
	float streak = step(0.93, h(vec2(lane, 3.0))) * smoothstep(0.0, 0.08, fall) * (1.0 - smoothstep(0.08, 0.3, fall));
	float edge = smoothstep(1.0, 0.75, r);
	float core = smoothstep(0.35, 0.0, r);
	vec3 c = mix(col_a, col_b, core) * (arms * 0.7 + core * 0.9) + col_b * streak * 0.8;
	ALBEDO = c * edge * intensity * (1.0 + charge * 1.5);
}
