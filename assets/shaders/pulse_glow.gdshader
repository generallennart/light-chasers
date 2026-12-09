// Indicator lamp: flat glow colour * level, optional slow pulse (supply lamps,
// "wants a cell" rings). Unshaded so it reads in any room light.
shader_type spatial;
render_mode unshaded, cull_back;

uniform vec4 color : source_color = vec4(0.55, 0.8, 1.0, 1.0);
uniform float level = 1.0;
uniform float pulse = 0.0;      // 0 = steady, 1 = full pulse
uniform float speed = 4.0;

void fragment() {
	float wave = 0.4 + 0.6 * (0.5 + 0.5 * sin(TIME * speed));
	ALBEDO = color.rgb * level * mix(1.0, wave, pulse);
}
