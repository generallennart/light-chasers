shader_type spatial;
// The haze a strange warhead leaves: thickest through the middle, nothing at
// the rim, so it never shows as a circle. Also works from inside.
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;
uniform float amount = 0.0;
uniform vec3 tint : source_color = vec3(0.68, 0.50, 1.0);
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 eye = INV_VIEW_MATRIX[3].xyz, dir = normalize(world - eye), mid = NODE_POSITION_WORLD - eye;
	float r = length(MODEL_MATRIX[0].xyz), along = dot(mid, dir), off = length(mid - dir * along) / r;
	float half_way = sqrt(max(0.0, 1.0 - off * off));
	float seen = clamp((along / r + half_way) / max(2.0 * half_way, 0.001), 0.0, 1.0);   // the part of the way in front of the eye
	ALBEDO = tint * half_way * half_way * half_way * seen * amount;
}
