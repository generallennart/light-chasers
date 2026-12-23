shader_type spatial;
// A demolition charge going off (touch breaks): a solid ball of fire that grows
// to exactly the reach of the rule, stands there a moment, then breaks up from
// the inside into a hollow of smoke. Solid, so charges that go off together
// melt into one bigger ball instead of adding up to a white flash.
render_mode unshaded, cull_disabled, shadows_disabled;
uniform float age = 0.0;      // 0..1 of its life
uniform float size = 4.0;     // m, the full reach
varying vec3 p;              // in the world: balls that touch share one skin
float h(vec3 q) { return fract(sin(dot(q, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float n3(vec3 q) {
	vec3 i = floor(q); vec3 f = fract(q); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1,0,0)), f.x), mix(h(i + vec3(0,1,0)), h(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h(i + vec3(0,0,1)), h(i + vec3(1,0,1)), f.x), mix(h(i + vec3(0,1,1)), h(i + vec3(1,1,1)), f.x), f.y), f.z);
}
void vertex() { p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz / size; }
void fragment() {
	vec3 q = p * 2.6;
	float n = n3(q + vec3(0.0, -age * 1.5, 0.0)) * 0.6 + n3(q * 2.3 + 5.0) * 0.28 + n3(q * 5.1 + 9.0) * 0.12;
	// Holes open from 0.3 on; the skin is gone at 1.
	float hole = smoothstep(0.30, 1.0, age);
	if (n < hole * 0.95) discard;
	float heat = clamp(1.25 - age * 2.4 + (n - 0.5) * 1.5, 0.0, 1.0);
	vec3 smoke = vec3(0.10, 0.095, 0.09) * (0.6 + 0.9 * n);
	vec3 fire = mix(vec3(0.75, 0.13, 0.02), vec3(1.0, 0.55, 0.12), smoothstep(0.2, 0.55, heat));
	fire = mix(fire, vec3(1.0, 0.93, 0.75), smoothstep(0.6, 1.0, heat));
	// The edge of each hole still glows.
	float rim = smoothstep(0.10, 0.0, n - hole * 0.95) * step(0.01, hole) * (1.0 - age);
	ALBEDO = mix(smoke, fire, smoothstep(0.02, 0.25, max(heat, rim)));
}
