shader_type spatial;
// The warning line of an incoming shot (ClarityFx): a thin red line with a dark
// line on each side, so it reads on black and in front of a pale world alike.
// Every corner knows the way of the line (UV, UV2.x) and its own side (UV2.y);
// the width is in pixels and never grows into a beam.
render_mode unshaded, blend_premul_alpha, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform float half_px = 1.9;    // half the width with the dark sides, layout pixels
uniform float core = 0.42;      // the red part of it
varying float side;

void vertex() {
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 way = normalize(mat3(MODELVIEW_MATRIX) * vec3(UV, UV2.x));
	// An end behind the lens slides along the line to just before it.
	if (p.z > -1.0 && abs(way.z) > 0.0001) p += way * ((-1.0 - p.z) / way.z);
	side = UV2.y;
	vec3 across = cross(p, way);
	float px = 2.0 * max(-p.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	p += across / max(length(across), 0.0001) * side * half_px * px;
	POSITION = PROJECTION_MATRIX * vec4(p, 1.0);
}

void fragment() {
	float x = abs(side);
	float red = 1.0 - smoothstep(core * 0.7, core * 1.3, x);
	float dark = smoothstep(core * 0.6, core * 1.2, x) * (1.0 - smoothstep(0.75, 1.0, x));
	ALBEDO = COLOR.rgb * red * COLOR.a;
	ALPHA = clamp(max(red, dark * 0.8) * COLOR.a, 0.0, 1.0);
}
