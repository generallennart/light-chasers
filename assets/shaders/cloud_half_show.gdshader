shader_type spatial;
// A cloud laid onto its place from the half-size sheet (scripts/galaxy/
// cloud_half.gd): the same ball, depth test and blending as cloud_volume.
render_mode unshaded, cull_front, depth_draw_never, blend_mix, fog_disabled;

uniform sampler2D half_sheet : source_color, repeat_disable, filter_linear;
uniform vec2 half_from = vec2(0.0);      // this cloud's corner in the main view, in the sheet's pixels
uniform vec2 half_at = vec2(0.0);        // and on the sheet
uniform vec2 half_size = vec2(0.0);      // 0 = not on the sheet
uniform vec2 half_view = vec2(1.0);      // the whole main view

void vertex() {
	// As in cloud_volume: the far side of a big cloud never leaves the far plane.
	float pa = PROJECTION_MATRIX[2][2];
	float pb = PROJECTION_MATRIX[3][2];
	float zfar = max(abs(pb / (pa + 1.0)), abs(pb / (pa - 1.0)));
	float lim = zfar * 0.97;
	float away = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
	if (away > lim) {
		vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
		VERTEX = eye + (VERTEX - eye) * (lim / away);
	}
}

void fragment() {
	if (half_size.x <= 0.0) discard;
	vec2 at = clamp(SCREEN_UV * half_view - half_from, vec2(0.5), half_size - 0.5) + half_at;
	vec4 got = textureLod(half_sheet, at / vec2(textureSize(half_sheet, 0)), 0.0);
	if (got.a < 0.002) discard;
	ALBEDO = got.rgb / got.a;   // the sheet holds colour times cover
	ALPHA = got.a;
}
