shader_type spatial;
// Boson star (art thread): a transparent ball of dark field. You see almost
// nothing: a faint, slowly breathing haze denser toward the middle, and a
// soft lensing glow hugging its edge where starlight is bent round it.
render_mode unshaded, blend_add, depth_draw_never, cull_front, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(0.35, 0.85, 0.7);
uniform float strength = 1.0;
uniform float seed = 0.0;

varying vec3 o;
void vertex() { o = VERTEX; }

float h(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719)) + seed) * 43758.5453); }
float n3(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1,0,0)), f.x), mix(h(i + vec3(0,1,0)), h(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h(i + vec3(0,0,1)), h(i + vec3(1,0,1)), f.x), mix(h(i + vec3(0,1,1)), h(i + vec3(1,1,1)), f.x), f.y), f.z);
}

void fragment() {
	// Back faces: mu = how straight through the middle this pixel looks.
	float mu = abs(dot(NORMAL, VIEW));
	float breathe = 0.75 + 0.25 * sin(TIME * 0.35 + seed);
	float haze = pow(mu, 3.0) * (0.5 + 0.5 * n3(normalize(o) * 3.0 + TIME * 0.03)) * 0.12 * breathe;
	float edge = exp(-pow((mu - 0.12) / 0.07, 2.0)) * 0.22;
	float ripple = 0.5 + 0.5 * sin(mu * 40.0 - TIME * 0.8);
	ALBEDO = tint * (haze + edge * (0.7 + 0.3 * ripple)) * strength;
}
