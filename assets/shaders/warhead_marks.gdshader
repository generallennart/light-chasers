shader_type spatial;
// Four short arcs on the edge of the ball an antimatter warhead will make: how
// far it reaches from where it will go off (WarheadArt). They lie on the
// ball's outline as this eye sees it, so they are never a ring and never the
// square corners of a lock. UV 0..1 on a quad of side 2, scaled by `reach`.
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;

uniform vec4 color : source_color = vec4(1.0, 0.3, 0.2, 1.0);
uniform float reach = 40.0;
uniform float width_px = 3.0;
uniform float half_arc = 0.24;   // rad
varying float px;     // m in one pixel at its place
varying float big;    // the outline's radius there
varying float seen;

void vertex() {
	vec3 c = (VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float d = length(c);
	big = reach * d / sqrt(max(d * d - reach * reach, reach * reach * 0.05));
	px = 2.0 * max(-c.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	seen = smoothstep(reach * 1.04, reach * 1.25, d);   // from inside the ball there is no edge to see
	vec3 f = c / max(d, 0.001);
	vec3 r = normalize(cross(f, vec3(0.0, 1.0, 0.0)));
	vec3 u = cross(r, f);
	vec2 q = (UV - 0.5) * 2.0;
	vec3 p = c + (r * q.x - u * q.y) * (big + px * 8.0);
	POSITION = PROJECTION_MATRIX * vec4(p, 1.0);
	VERTEX = p;
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0 * (big + px * 8.0);
	float r = length(q);
	float a = abs(mod(atan(q.y, q.x), PI * 0.5) - PI * 0.25);
	float off = max(abs(r - big), (a - half_arc) * big) / px;
	float body = 1.0 - smoothstep(width_px * 0.5 - 0.5, width_px * 0.5 + 0.5, off);
	float dark = 1.0 - smoothstep(width_px * 0.5 + 0.7, width_px * 0.5 + 1.7, off);
	if (dark <= 0.01) discard;
	ALBEDO = mix(vec3(0.01, 0.012, 0.02), color.rgb, body);
	ALPHA = max(body, dark * 0.65) * seen;
}
