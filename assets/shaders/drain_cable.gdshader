// The cable from the cockpit's battery to the clone tank (TankInside): a dark
// band with arrow dashes in the blue of the battery gauges that crawl towards the tank while it draws energy.
// No energy: the dashes lie still and dark.
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled;

uniform float pace = 1.0;   // dashes a second
uniform float lit = 1.0;
const float STEP = 0.34;    // m from dash to dash

void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;
	float t = fract((UV.y + x * 0.07) / STEP - TIME * pace);   // bent back at the sides: an arrow
	float w = fwidth(UV.y / STEP) + 0.02;
	float dash = smoothstep(0.0, w, t) * (1.0 - smoothstep(0.42, 0.42 + w, t)) * (1.0 - step(0.62, x));
	vec3 band = vec3(0.06, 0.065, 0.075) + 0.05 * step(0.84, x);
	ALBEDO = mix(band, mix(vec3(0.16, 0.17, 0.19), vec3(0.50, 0.80, 1.0), lit), dash);
}
