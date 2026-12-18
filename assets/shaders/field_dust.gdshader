shader_type spatial;
// Meteor field dust (v0.15 pass 2, vision: "a volume, densest in uneven
// clumps inside, thinning to wisps at the edge, no bright outline").
// Camera-facing card, brightness = density: lit grit-dust is lighter where
// it is thicker, so the middle of a clump is its brightest part and the edge
// only thins out (never a lit rim round a dark hole). Noise is per card
// (seed), so overlapping cards build uneven clumps. Compatibility-safe.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(0.95, 0.76, 0.56);
uniform float opacity = 0.3;
uniform float seed = 0.0;
uniform vec2 stretch = vec2(1.0, 1.0);   // wisps: long and thin
uniform float spin = 0.0;
uniform float near_from = 20.0;
uniform float near_to = 120.0;
uniform float field_r = 3000.0;   // far read: the dust body thickens to carry the field

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i), b = hash(i + vec2(1, 0)), c = hash(i + vec2(0, 1)), d = hash(i + vec2(1, 1));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0, w = 0.55;
	for (int i = 0; i < 4; i++) {
		s += vnoise(p) * w;
		p = p * 2.03 + vec2(17.3, 9.1);
		w *= 0.5;
	}
	return s;
}

void vertex() {
	float sx = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(sx, 0, 0, 0), vec4(0, sx, 0, 0), vec4(0, 0, sx, 0), vec4(0, 0, 0, 1));
}

void fragment() {
	vec2 c = (UV - 0.5) * 2.0;
	float cs = cos(spin), sn = sin(spin);
	c = vec2(c.x * cs - c.y * sn, c.x * sn + c.y * cs);
	vec2 q = c / stretch;
	// Ragged outline: the falloff radius wobbles with noise.
	vec2 np = c * 1.6 + vec2(seed * 3.7, seed * 1.9);
	float n = fbm(np);
	float r = length(q) + (n - 0.5) * 0.45;
	float body = 1.0 - smoothstep(0.0, 0.78, r);
	// Never reach the card's edge (a straight cut reads as a box).
	body *= 1.0 - smoothstep(0.7, 0.98, length(c));
	body *= body;
	// Inner clumps: a second noise carves thicker knots and thin gaps.
	float knots = smoothstep(0.25, 0.8, fbm(np * 1.9 + 5.0));
	float dens = body * mix(0.35, 1.0, knots);
	float k = opacity * smoothstep(near_from, near_to, -VERTEX.z) * mix(1.0, 2.3, smoothstep(field_r * 1.5, field_r * 6.0, -VERTEX.z));
	// Thicker = lighter (lit dust), thin edge = darker and fainter.
	ALBEDO = tint * mix(0.55, 1.15, dens);
	ALPHA = clamp(dens * k, 0.0, 1.0);
}
