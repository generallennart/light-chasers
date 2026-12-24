shader_type spatial;
// The lamps on the cloak generator's five blades: `lit` of them burn, counted
// from the stern, the last one as far as it has come. Which lamp a point belongs
// to stands in its shade (make_parts.py p_cloak: 1.0, 0.9 ... 0.6).
render_mode unshaded, shadows_disabled;
uniform vec3 tint = vec3(0.3, 0.7, 1.0);
uniform float lit = 5.0;
uniform float gain = 1.4;
uniform float power = 1.0;   // the room's: 0 = dark
varying float on;
void vertex() { on = clamp(lit - round((1.0 - COLOR.r) * 10.0), 0.0, 1.0); }
void fragment() { ALBEDO = mix(tint * 0.10 * (0.3 + 0.7 * power), mix(tint, vec3(1.0), 0.25) * gain * power, on * on * (3.0 - 2.0 * on)); }
