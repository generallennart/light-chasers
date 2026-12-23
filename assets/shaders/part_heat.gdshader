shader_type spatial;
// A part glowing with its own heat, laid over its plating: dull red, orange,
// near white. The faces keep their shape, and the seams stay a little darker.
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 tint = vec3(0.5, 0.05, 0.01);
uniform float strength = 0.0;
void vertex() { VERTEX += NORMAL * 0.004; }
void fragment() {
	float f = 0.45 + 0.55 * abs(dot(NORMAL, VIEW));
	ALBEDO = tint * (0.5 + 0.9 * strength) * f;
	ALPHA = clamp(strength * 1.5, 0.0, 0.92);
}
