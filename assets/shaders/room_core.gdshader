// Reactor core glow (crew thread, rooms-allin): the brightest thing in the
// room. Energy bands rise up the column and a slow heartbeat swells it.
// power 0 = dead core (reactor down); 0.2..0.7 = damaged, it stutters.
shader_type spatial;
render_mode unshaded, fog_disabled;

uniform vec3 color : source_color = vec3(0.94, 0.89, 0.26);
uniform float power = 1.0;
uniform float level = 1.7;

varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

void fragment() {
	float t = TIME;
	float bands = 0.5 + 0.5 * sin(lp.y * 22.0 - t * 2.4);
	float beat = 0.8 + 0.2 * sin(t * 1.6);
	float v = (0.7 + 0.3 * bands) * beat;
	float hurt = step(0.2, power) * step(power, 0.7);
	v *= mix(1.0, step(0.35, fract(sin(floor(t * 9.0) * 43.1) * 917.3)) * 0.8 + 0.2, hurt);
	vec3 hot = color * v * level + vec3(0.25) * bands * v;
	ALBEDO = mix(color * 0.06, hot, clamp(power * 1.4, 0.0, 1.0));
}
