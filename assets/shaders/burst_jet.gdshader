shader_type spatial;
// A jet out of a broken part (PartBurst): an engine's flame shooting sideways or a
// room's air. The mesh is a cone 1 m high along +Y.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec3 col : source_color = vec3(1.0, 0.6, 0.25);
uniform float power = 1.0;    // 0 = gone
uniform float seed = 0.0;
uniform float rough = 1.0;    // how torn: a flame 1, air 0.4

varying float along;   // 0 at the hull, 1 at the tip

void vertex() {
	along = VERTEX.y + 0.5;
}

float h(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5); }
float n(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float rim = abs(dot(normalize(NORMAL), normalize(VIEW)));   // soft edges of the cone
	float t = n(vec2(UV.x * 9.0 + seed, along * 5.0 - TIME * 14.0));
	float body = pow(smoothstep(0.0, 0.95, rim), 1.6) * (1.0 - smoothstep(0.15, 0.95, along + (t - 0.5) * 0.7 * rough));
	ALBEDO = mix(col, vec3(1.0, 0.96, 0.9), clamp(1.0 - along * 2.2, 0.0, 1.0)) * (1.0 + 1.4 * (1.0 - along));
	ALPHA = clamp(body * power, 0.0, 1.0);
}
