shader_type spatial;
// Colliding-wind dust pinwheel (WR 104 / Apep, art thread): where two stars'
// winds collide, dust condenses and the orbit winds it into a spiral that
// turns with the pair. A flat disc in local XZ, additive warm glow.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(1.0, 0.55, 0.22);
uniform float strength = 0.6;
uniform float turns = 3.0;       // arm turns across the disc
uniform float period = 60.0;     // seconds per turn (the binary's)
uniform float inner = 0.06;      // hole in the middle (fraction of radius)
uniform float seed = 0.0;

float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	if (r > 1.0) discard;
	float ang = atan(c.y, c.x) / 6.2831853;
	// Archimedean spiral: arm where (angle - r*turns + t) is a whole number.
	float ph = fract(ang - r * turns + TIME / period);
	float arm = exp(-pow((ph - 0.5) / 0.09, 2.0));
	float clump = vn(vec2(r * 30.0, ph * 12.0)) * 0.6 + vn(vec2(r * 80.0, ph * 30.0)) * 0.4;
	float fade = smoothstep(inner, inner * 2.5, r) * (1.0 - smoothstep(0.35, 1.0, r));
	float lum = arm * (0.5 + clump) * fade * strength;
	ALBEDO = tint * lum * mix(1.4, 0.6, r);
}
