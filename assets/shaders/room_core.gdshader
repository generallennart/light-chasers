// Reactor core glow (crew thread, rooms-allin): energy bands rising slowly
// up the column, a gentle breath. power 0 = dark core (reactor down).
shader_type spatial;
render_mode unshaded, fog_disabled;

uniform vec3 color : source_color = vec3(0.94, 0.89, 0.26);
uniform float power = 1.0;
uniform float level = 1.1;   // Compatibility clips early: keep it low

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

void fragment() {
	float t = TIME;
	float bands = 0.5 + 0.5 * sin(lp.y * 22.0 - t * 2.4);
	float breath = 0.85 + 0.15 * sin(t * 1.3);
	float v = (0.55 + 0.45 * bands) * breath;
	ALBEDO = mix(color * 0.25, color * v * level + vec3(0.12) * bands, power);
}
