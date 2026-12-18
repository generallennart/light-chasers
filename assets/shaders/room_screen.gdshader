// Station / console display (crew thread, rooms-allin). Unshaded, no UVs:
// patterns come from the object-space position. Screens are the room's
// light sources (vision r1): a lit field in the room's screen colour, slow
// data bars, a soft scan line. power 0 = dead screen, 1 = on; damaged
// screens stutter and show static (set by code: power 0.3..0.6).
shader_type spatial;
render_mode unshaded, fog_disabled;

uniform vec3 color : source_color = vec3(0.35, 0.68, 0.86);
uniform float power = 1.0;
uniform float seed = 0.0;
uniform float level = 1.15;   // Compatibility clips early: keep it modest

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

float hash(float n) { return fract(sin(n * 91.345 + seed * 7.13) * 43758.55); }

void fragment() {
	vec2 p = vec2(lp.x, lp.y - lp.z) * 11.0;
	float t = TIME * 0.6 + seed * 3.0;
	float row = floor(p.y);
	float len = 0.25 + 0.6 * hash(row + floor(t * 0.25 + hash(row) * 4.0));
	// Bar period ~0.12 m so even a small terminal shows several bars.
	float bar = step(fract(p.x * 0.75 + hash(row * 1.7)), len) * step(0.25, fract(p.y));
	float scan = smoothstep(0.0, 0.35, abs(fract(lp.y * 1.6 - lp.z * 1.6 - t * 0.35) - 0.5));
	float v = 0.3 + 0.7 * bar * (0.7 + 0.3 * hash(row + 3.0));
	v *= 0.82 + 0.18 * scan;
	// A bright trace line (a readout graph) across every ~0.25 m of screen.
	float ty = fract((lp.y - lp.z) * 4.0);
	float wave = 0.5 + 0.28 * sin(lp.x * 26.0 + t * 2.2 + seed) * sin(lp.x * 7.0 - t * 0.7);
	float trace = smoothstep(0.07, 0.0, abs(ty - wave)) * step(0.5, hash(seed + 11.0) + 0.3);
	v = max(v * (1.0 - 0.5 * trace), trace * 1.25);
	// Damaged (power between 0.2 and 0.7): snow and a rolling tear.
	float hurt = step(0.2, power) * step(power, 0.7);
	float snow = fract(sin(dot(floor(lp.xy * 60.0) + floor(TIME * 18.0), vec2(12.9898, 78.233))) * 43758.5453);
	v = mix(v, 0.15 + 0.6 * snow * snow, hurt * 0.7);
	ALBEDO = color * v * level * min(power * 1.4, 1.0) + vec3(0.015, 0.02, 0.025);
}
