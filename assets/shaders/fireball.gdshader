shader_type spatial;
// Fireball / smoke puff. age 0..1 over its life: white-hot core, orange fire,
// then brown-grey smoke that thins out. Warm only (clarity rule: no saturated
// blue, red, green or yellow), HDR peak about 3 so glow blooms but never
// hides shot landings for long.
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform float age = 0.0;
uniform float seed = 0.0;
uniform float heat = 1.0;      // 0 = pure smoke puff
uniform float wobble = 0.55;
uniform float opacity = 1.0;
varying float vn;

float h(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float n3(vec3 x) {
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1,0,0)), f.x), mix(h(i + vec3(0,1,0)), h(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h(i + vec3(0,0,1)), h(i + vec3(1,0,1)), f.x), mix(h(i + vec3(0,1,1)), h(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float fbm(vec3 p) { return 0.55 * n3(p) + 0.3 * n3(p * 2.1 + 3.0) + 0.15 * n3(p * 4.3 + 7.0); }

void vertex() {
	float n = fbm(VERTEX * 3.0 + vec3(seed) + vec3(0.0, age * 1.7, 0.0));
	vn = n;
	VERTEX += NORMAL * (n - 0.4) * wobble;
}

void fragment() {
	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float burn = clamp(heat * (1.15 - age * 1.7) + (vn - 0.5) * 0.8 - fres * 0.35, 0.0, 1.0);
	vec3 hot = vec3(1.0, 0.93, 0.78);
	vec3 fire = vec3(1.0, 0.5, 0.13);
	vec3 smoke = vec3(0.16, 0.14, 0.12) * (0.7 + 0.6 * vn);
	vec3 col = mix(smoke, mix(fire, hot, smoothstep(0.55, 0.95, burn)), smoothstep(0.08, 0.45, burn));
	ALBEDO = col * (1.0 + 1.6 * burn * burn);
	float a = (1.0 - smoothstep(0.55, 1.0, age)) * mix(1.0, 0.15, fres * fres);
	a *= smoothstep(0.0, 0.25, vn + 0.2 - age * 0.25);
	ALPHA = clamp(a * opacity, 0.0, 1.0) * smoothstep(1.0, 5.0, -VERTEX.z);   // near-lens fade (gun POV, killcam)
}
