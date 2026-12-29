shader_type spatial;
// Gas racing past in a world's tail: thin strokes in a box round the camera
// that wraps, so they stand in the world and not on the screen. At rest they
// stream away from the world; a fast ship sees them stretched along its own
// way. Each instance: INSTANCE_CUSTOM xyz its place in the box, w brightness.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;

uniform vec3 head;
uniform vec3 axis;
uniform float len = 24000.0;
uniform float w0 = 1500.0;
uniform float w1 = 6000.0;
uniform float box = 2000.0;     // m
uniform float flow = 260.0;     // m/s, the gas
uniform vec3 stroke;            // the way and length of a stroke, set by the ship's speed through the gas
uniform vec3 tint = vec3(0.72, 0.88, 1.0);
uniform float energy = 0.5;

varying float v_u;
varying float v_side;
varying float v_k;

#include "tail_in.gdshaderinc"

void vertex() {
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 p = INSTANCE_CUSTOM.xyz * box + axis * mod(flow * TIME * (0.7 + 0.6 * INSTANCE_CUSTOM.w), box);
	p = cam + mod(p - cam + box * 0.5, box) - box * 0.5;
	float away = distance(p, cam);
	v_k = tail_in(p, head, axis, len, w0, w1) * (0.4 + 0.6 * INSTANCE_CUSTOM.w)
		* smoothstep(90.0, 260.0, away) * (1.0 - smoothstep(box * 0.33, box * 0.5, away));
	vec3 a = (VIEW_MATRIX * vec4(p - stroke * 0.5, 1.0)).xyz;
	vec3 b = (VIEW_MATRIX * vec4(p + stroke * 0.5, 1.0)).xyz;
	vec2 half_vp = 0.5 * VIEWPORT_SIZE / lc_px;
	vec4 ca = PROJECTION_MATRIX * vec4(a, 1.0);
	vec4 cb = PROJECTION_MATRIX * vec4(b, 1.0);
	vec2 sa = ca.xy / max(ca.w, 1e-3) * half_vp;
	vec2 sb = cb.xy / max(cb.w, 1e-3) * half_vp;
	vec2 d = sb - sa;
	float l = length(d);
	vec2 way = l > 1e-3 ? d / l : vec2(1.0, 0.0);
	vec4 c = mix(ca, cb, VERTEX.x);
	vec2 sp = mix(sa, sb, VERTEX.x) + vec2(-way.y, way.x) * VERTEX.y * 1.6;
	POSITION = vec4(sp / half_vp * c.w, c.z, c.w);
	if (v_k <= 0.0 || max(a.z, b.z) > -20.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
	v_u = VERTEX.x;
	v_side = VERTEX.y;
}

void fragment() {
	ALBEDO = tint * energy * v_k * sin(v_u * PI) * (1.0 - abs(v_side));
}
