shader_type spatial;
// The light on the captain's table (ChartTable). A base lies up to 100 km from the
// middle of its system, where a corner can only be placed to 8 mm: too coarse for
// lines of 10 mm. So the corners are laid out round the table, not in the world.
render_mode unshaded, blend_mix, depth_draw_never, skip_vertex_transform, shadows_disabled;

void vertex() {
	vec3 at = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	VERTEX = at + mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * VERTEX);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec3 c = COLOR.rgb;
	if (!OUTPUT_IS_SRGB) {
		c = pow((c + 0.055) / 1.055, vec3(2.4));
	}
	ALBEDO = c;
	ALPHA = 1.0;
}
