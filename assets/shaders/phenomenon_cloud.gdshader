shader_type spatial;
// Soft volume look for space phenomena on a sphere (nebulae, dust, storms,
// radiation, strangelets, coronae). Thicker toward the middle of the disc it
// covers, broken up by drifting noise; readable from inside (back faces).
// Shape and brightness carry the meaning, never colour alone (G colourblind):
// dark nebulae darken, storms flicker, radiation has rings, strange matter
// shimmers in cells.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform vec4 tint : source_color = vec4(0.5, 0.4, 0.3, 1.0);
uniform float density = 0.35;
uniform float noise_scale = 3.0;
uniform float speed = 0.02;
uniform float flicker = 0.0;     // ion storms: lightning glow pulses
uniform float rings = 0.0;       // radiation: concentric bands
uniform float cells = 0.0;       // strange matter: cellular shimmer
uniform float edge = 0.0;        // >0: only a rim (heat band / corona edge)
uniform float seed = 0.0;
uniform float fill = 0.0;        // clouds (1): dense out to the lobe's effect edge (CloudShape.SOFT 0.92), ragged

float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}
float fbm(vec3 p) {
	float v = 0.0; float a = 0.5;
	for (int k = 0; k < 4; k++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

varying vec3 obj;
void vertex() { obj = VERTEX; }

void fragment() {
	float mu = abs(dot(NORMAL, VIEW));
	// Thin out steeply toward the silhouette, so from outside a cloud reads
	// as a soft blob and never as a flat disc with an edge (QA r6).
	float body = pow(mu, 2.6);
	if (edge > 0.0) body = pow(1.0 - mu, edge) * 0.8;
	vec3 p = normalize(obj) * noise_scale + vec3(seed, seed * 0.7, 0.0) + vec3(TIME * speed);
	float n = fbm(p);
	if (fill > 0.0) {
		// Drawn = real (vision, bigger systems): the effect reaches 0.92 of
		// the lobe, so the look must too. mu 0.39 is 0.92 out on the sphere;
		// a noisy threshold keeps the outline ragged, never a disc edge.
		float lo = 0.05 + 0.3 * fbm(p * 1.7 + 11.0);
		body = mix(body, smoothstep(lo, lo + 0.4, mu), fill);
	}
	float a = density * body * smoothstep(0.25, 0.85, n + 0.2);
	// Filled clouds: thicker knots and thin lanes inside, not a cotton ball.
	if (fill > 0.0) a *= mix(1.0, 0.35 + 1.1 * smoothstep(0.3, 0.75, fbm(p * 2.6 + 5.0)), fill);
	vec3 col = tint.rgb * (0.7 + 0.6 * n);
	if (rings > 0.0) {
		float band = 0.5 + 0.5 * sin((1.0 - mu) * rings * 6.2831 - TIME * 0.6);
		a *= 0.5 + band;
	}
	if (cells > 0.0) {
		vec3 q = normalize(obj) * cells + vec3(TIME * 0.05);
		float c = fract(sin(dot(floor(q), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		col *= 0.6 + 0.8 * step(0.5, fract(c + TIME * 0.3));
	}
	if (flicker > 0.0) {
		float f = step(0.93, noise(vec3(TIME * 7.0, seed, n * 3.0)));
		col += vec3(0.75, 0.85, 1.0) * f * flicker * smoothstep(0.4, 0.8, n);
		a += f * flicker * 0.25 * body;
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 0.85);
}
