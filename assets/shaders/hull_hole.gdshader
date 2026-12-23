shader_type spatial;
// A torn hole in the plating: black inside, a ragged bright edge of bare metal.
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

uniform float seed = 0.0;

float h(float x) { return fract(sin(x * 57.3 + seed) * 43758.5453); }

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a = (atan(p.y, p.x) / 6.2831853 + 0.5) * 11.0;
	float i = floor(a), f = fract(a);
	float rag = mix(h(i), h(mod(i + 1.0, 11.0)), f);
	float r = length(p) / (0.62 + 0.36 * rag);
	if (r > 1.0) discard;
	ALBEDO = mix(vec3(0.004), vec3(0.55, 0.56, 0.6), smoothstep(0.8, 0.95, r));
}
