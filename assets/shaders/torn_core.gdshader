shader_type spatial;
// What is left of a planet torn apart (GalaxyGen._tear_planet): dark crust
// outside, and where it broke, its glowing inside. The mesh carries how deep
// each point lies below the old surface (UV2.x, 0..1 of the radius).
render_mode diffuse_burley, specular_disabled;
#include "res://assets/shaders/starlight.gdshaderinc"

uniform vec3 crust : source_color = vec3(0.30, 0.26, 0.23);
uniform vec3 mantle : source_color = vec3(0.95, 0.30, 0.07);
uniform vec3 heart : source_color = vec3(1.0, 0.78, 0.38);
uniform float glow = 1.6;
varying vec3 lp;

float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float vn(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

void vertex() {
	lp = VERTEX;
}

void fragment() {
	float n = vn(lp * 5.0) * 0.6 + vn(lp * 13.0) * 0.4;
	float deep = clamp(UV2.x + (n - 0.5) * 0.1, 0.0, 1.0);
	float open = smoothstep(0.05, 0.13, deep);
	// Cooled plates float on the melt; cracks run a little way into the crust.
	float vein = 1.0 - smoothstep(0.0, 0.09, abs(vn(lp * 4.0 + 9.0) - 0.5));
	// (Mostly plates: before a whole face of open melt no shot, ship or word shows.)
	float seam = max(1.0 - smoothstep(0.0, 0.075, abs(vn(lp * 6.0 + 2.0) - 0.5)), 0.6 - 0.6 * smoothstep(0.0, 0.06, abs(vn(lp * 17.0 + 5.0) - 0.5)));
	float hot = open * (0.13 + 0.12 * smoothstep(0.35, 0.62, n) + 0.75 * seam) + (1.0 - open) * vein * 0.35 * smoothstep(0.0, 0.06, deep + 0.03);
	ALBEDO = crust * (0.55 + 0.7 * n) * mix(1.0, 0.5, open);
	ROUGHNESS = 1.0;
	EMISSION = mix(mantle, heart, smoothstep(0.25, 0.9, deep) * seam * 0.6) * hot * glow * mix(1.0, 2.6, smoothstep(20000.0, 90000.0, length(VERTEX)));   // far off its seams are thinner than a pixel: seen from the gates it must still glow
}

void light() {
	vec3 gloss;
	DIFFUSE_LIGHT += starlit(NORMAL, LIGHT, VIEW, ATTENUATION, LIGHT_COLOR, SPECULAR_AMOUNT, LIGHT_IS_DIRECTIONAL, gloss);
}
