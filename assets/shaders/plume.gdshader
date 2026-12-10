shader_type spatial;
// Thruster / rocket exhaust: a cone (tip at -Y local, base at +Y) that is
// white-hot at the nozzle and fades along its length. throttle 0..1 sets
// length and brightness; tint is the pale team colour.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform float throttle = 0.5;
uniform vec3 tint : source_color = vec3(0.7, 0.85, 1.0);
varying float along;
void vertex() {
	along = clamp(0.5 - VERTEX.y, 0.0, 1.0);  // 0 at the nozzle (+Y), 1 at the tip
	float flick = 0.85 + 0.15 * sin(TIME * 47.0 + VERTEX.x * 9.0) * sin(TIME * 31.0);
	VERTEX.y = 0.5 - along * (0.25 + 0.75 * throttle) * flick;
}
void fragment() {
	float fres = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 col = mix(vec3(1.0, 0.96, 0.9), tint, smoothstep(0.0, 0.45, along));
	float a = (1.0 - along) * (1.0 - along) * (0.35 + 0.65 * fres) * (0.25 + 0.75 * throttle);
	ALBEDO = col * a * 2.2;
	ALPHA = 1.0;
}
