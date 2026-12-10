shader_type spatial;
// The tunnel behind a Tangled-space throat (art thread, round 3): the mouth
// leads into a twisting passage whose walls stream away from you, so you
// can see it goes somewhere. Open tube, seen from inside and out. Additive.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 col = vec3(0.9, 0.95, 1.0);
uniform float strength = 0.5;
uniform float twist = 2.0;
uniform float seed = 0.0;

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float vnp(vec2 p, float per) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, per); float x1 = mod(i.x + 1.0, per);
	return mix(mix(h21(vec2(x0, i.y)), h21(vec2(x1, i.y)), f.x), mix(h21(vec2(x0, i.y + 1.0)), h21(vec2(x1, i.y + 1.0)), f.x), f.y);
}

void fragment() {
	float face = abs(dot(NORMAL, VIEW));
	float d = UV.y;   // 0 at the mouth, 1 deep inside
	float a = UV.x * 12.0 + d * twist * 12.0;
	float s1 = vnp(vec2(a + TIME * 0.4, d * 9.0 - TIME * 1.1), 12.0);
	float s2 = vnp(vec2(a * 2.0 - TIME * 0.2, d * 21.0 - TIME * 2.0), 24.0);
	float streak = smoothstep(0.35, 0.9, s1 * 0.65 + s2 * 0.35);
	float depth = smoothstep(0.0, 0.12, d) * (1.0 - smoothstep(0.55, 1.0, d));
	float lum = (0.15 + streak) * depth * (0.35 + 0.65 * (1.0 - face)) * strength;
	ALBEDO = col * lum;
}
