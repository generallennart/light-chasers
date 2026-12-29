shader_type spatial;
// The mining laser's beam (EconView): steady and muted, a thin bright core with a
// soft edge, grains of ore running along it to the ship; and a thin dark line on
// each side, or it is lost in front of a pale world; on black the sides are unseen.
// The mesh is a cylinder of radius 1 round its own Y axis.
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec4 color : source_color = vec4(1.0, 1.0, 1.0, 0.45);
uniform float radius = 0.3;    // the light's, metres
uniform float side_px = 1.6;   // how wide each dark side is, layout pixels
uniform float dark = 0.6;
uniform float len = 40.0;      // metres
const float GAP = 6.0;         // metres from one grain to the next
const float PACE = 10.0;       // metres a second, towards the ship
varying vec3 axis;
varying float along;           // metres from the ship
varying float thick;           // the drawn light's radius, metres
varying float lit;             // the light's share of the drawn width

void vertex() {
	vec4 v = MODELVIEW_MATRIX * vec4(0.0, VERTEX.y, 0.0, 1.0);
	float px = 2.0 * max(-v.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float light = max(radius, 0.6 * px);
	float all = light + min(side_px * px, radius * 2.0 + 0.6 * px);
	lit = light / all;
	along = (VERTEX.y + 0.5) * len;
	thick = light;
	VERTEX.xz *= all;
	axis = mat3(MODELVIEW_MATRIX) * vec3(0.0, 1.0, 0.0);
}

void fragment() {
	// How far from the axis this spot lies on the screen, 1 = the outer edge.
	float s = max(length(cross(normalize(axis), normalize(VIEW))), 0.05);
	float f = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))) / s, 0.0, 1.0);
	float x = sqrt(1.0 - f * f);
	float light = 1.0 - smoothstep(lit * 0.75, min(lit * 1.15, 1.0), x);
	float at = x / lit;            // 0 on the axis, 1 at the light's edge
	float core = 1.0 - smoothstep(0.18, 0.5, at);
	// A grain is a short thick bead, round at both ends.
	float g = (fract((along + TIME * PACE) / GAP) - 0.5) * GAP;
	float bead = 1.0 - smoothstep(0.75, 1.0, length(vec2(g / max(1.3, thick * 2.0), at * 0.95)));
	vec3 col = mix(color.rgb * 0.62, mix(color.rgb, vec3(1.0), 0.55), max(core * 0.75, bead));
	ALBEDO = col * light;
	float a = mix(color.a * mix(1.0, 0.55, smoothstep(0.3, 1.0, at)), 0.95, max(core * 0.7, bead));
	ALPHA = mix(dark * (1.0 - smoothstep(0.85, 1.0, x)), a, light);
}
