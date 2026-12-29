// The light over an Outpost's open vault (VaultLid): pale, cool, steady, soft at
// the sides and gone at the top, so it never looks like a thing one could hit.
shader_type spatial;
render_mode unshaded, depth_draw_never, blend_mix, cull_back, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.86, 0.90, 1.0);
uniform float lit = 1.0;
uniform float strength = 0.8;

void fragment() {
	float side = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	ALBEDO = tint;
	ALPHA = lit * strength * smoothstep(0.0, 0.9, side) * pow(1.0 - UV.y, 1.0);
}
