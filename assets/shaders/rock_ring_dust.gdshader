shader_type spatial;
// The sheet of dust a white hole's thrown ring runs in
// (scripts/galaxy/rock_ring_art.gd): a glowing wall on the front the rule
// tests, torn at its top and foot, empty in the gaps, thin once you are in it.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float radius = 1000.0;
uniform float high = 1000.0;
uniform float deep = 1500.0;
uniform float t = 0.0;
uniform float life = 1.0;
uniform vec3 gaps;
uniform float gap = 0.24;
uniform vec3 tint : source_color = vec3(0.62, 0.7, 0.86);

varying vec3 at;
varying float dist;

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return vn(p) * 0.55 + vn(p * 2.1 + 3.7) * 0.3 + vn(p * 4.3 + 9.1) * 0.15; }

void vertex() {
	vec2 d = normalize(VERTEX.xz);
	at = vec3(d.x * radius, VERTEX.y * high, d.y * radius);
	vec3 world = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz + at;
	dist = length(world - CAMERA_POSITION_WORLD);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	float a = atan(at.z, at.x);
	float open = 1.0;
	for (int k = 0; k < 3; k++) {
		float d = abs(mod(a - gaps[k] + 3.14159265, 6.2831853) - 3.14159265);
		open = min(open, smoothstep(gap, gap + 0.05, d));
	}
	float y = at.y / max(high, 1.0);
	// Blown outward in streaks: long along the ring, lumpy over a few km.
	float n = fbm(vec2(a * 26.0, y * 3.0 + t * 0.05));
	float m = fbm(vec2(a * 90.0, y * 9.0 - t * 0.09));
	float edge = 1.0 - smoothstep(0.35 + 0.5 * n, 0.55 + 0.5 * n, abs(y));
	float k = edge * open * (0.12 + 0.75 * smoothstep(0.3, 0.8, n * 0.6 + m * 0.4));
	ALBEDO = tint * k * life * smoothstep(deep * 0.4, deep * 3.0, dist) * 0.45;
}
