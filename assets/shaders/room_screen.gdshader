// Station / console display (crew thread, rooms-allin). Unshaded, no UVs:
// patterns come from the object-space position. Quiet on purpose (vision:
// never busier than FTL): a dim field, a few slow data bars, a soft scan
// line. power 0 = dead screen, ~1 = on; damaged screens flicker (set by code).
shader_type spatial;
render_mode unshaded, fog_disabled;

uniform vec3 color : source_color = vec3(0.35, 0.68, 0.86);
uniform float power = 1.0;
uniform float seed = 0.0;
uniform float level = 0.75;   // Compatibility clips early: keep it low

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

float hash(float n) { return fract(sin(n * 91.345 + seed * 7.13) * 43758.55); }

void fragment() {
	vec2 p = vec2(lp.x, lp.y + lp.z) * 11.0;
	float t = TIME * 0.6 + seed * 3.0;
	float row = floor(p.y);
	float len = 0.25 + 0.6 * hash(row + floor(t * 0.25 + hash(row) * 4.0));
	float bar = step(fract(p.x * 0.18 + hash(row * 1.7)), len) * step(0.25, fract(p.y));
	float scan = smoothstep(0.0, 0.35, abs(fract(lp.y * 1.6 + lp.z * 1.6 - t * 0.35) - 0.5));
	float v = 0.22 + 0.38 * bar * (0.7 + 0.3 * hash(row + 3.0));
	v *= 0.8 + 0.2 * scan;
	ALBEDO = color * v * level * power + vec3(0.02, 0.03, 0.04);
}
