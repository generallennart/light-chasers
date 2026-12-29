shader_type spatial;
// The mining laser's beam (EconView): steady and muted, with a thin dark line on
// each side, or it is lost in front of a pale world; on black the sides are unseen.
// The mesh is a cylinder of radius 1 round its own Y axis.
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec4 color : source_color = vec4(1.0, 1.0, 1.0, 0.45);
uniform float radius = 0.3;    // the light's, metres
uniform float side_px = 1.6;   // how wide each dark side is, layout pixels
uniform float dark = 0.6;
varying vec3 axis;
varying float lit;             // the light's share of the drawn width

void vertex() {
	vec4 v = MODELVIEW_MATRIX * vec4(0.0, VERTEX.y, 0.0, 1.0);
	float px = 2.0 * max(-v.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float light = max(radius, 0.6 * px);
	float all = light + min(side_px * px, radius * 2.0 + 0.6 * px);
	lit = light / all;
	VERTEX.xz *= all;
	axis = mat3(MODELVIEW_MATRIX) * vec3(0.0, 1.0, 0.0);
}

void fragment() {
	// How far from the axis this spot lies on the screen, 1 = the outer edge.
	float s = max(length(cross(normalize(axis), normalize(VIEW))), 0.05);
	float f = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))) / s, 0.0, 1.0);
	float x = sqrt(1.0 - f * f);
	float light = 1.0 - smoothstep(lit * 0.85, min(lit * 1.15, 1.0), x);
	ALBEDO = color.rgb * light;
	ALPHA = mix(dark * (1.0 - smoothstep(0.85, 1.0, x)), color.a, light);
}
