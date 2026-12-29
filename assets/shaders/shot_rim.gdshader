shader_type spatial;
// A thin dark rim round a flying shot (ShotLook): added light alone is lost in
// front of a pale world, the rim is not; on black it is unseen. A card laid over
// the shot's length on the screen, so the outline is closed from every side, also
// when the shot comes straight at you. The mesh is a quad from -1 to 1.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform float from_y = -1.0;   // the shot's nose and tail on its own Y axis, metres
uniform float to_y = 1.0;
uniform float width = 0.2;     // the light's half width, metres ...
uniform float min_px = 1.8;    // ... and never under this many layout pixels
uniform float rim_px = 1.8;    // how wide the dark is
uniform float dark = 0.75;
varying vec2 at;               // layout pixels: along the shot, across it
varying float len;
varying float inner;
varying float near_fade;

void vertex() {
	vec3 a = (MODELVIEW_MATRIX * vec4(0.0, from_y, 0.0, 1.0)).xyz;
	vec3 b = (MODELVIEW_MATRIX * vec4(0.0, to_y, 0.0, 1.0)).xyz;
	near_fade = smoothstep(15.0, 110.0, -max(a.z, b.z));
	a.z = min(a.z, -0.5);
	b.z = min(b.z, -0.5);
	vec4 ca = PROJECTION_MATRIX * vec4(a, 1.0);
	vec4 cb = PROJECTION_MATRIX * vec4(b, 1.0);
	vec2 half_view = VIEWPORT_SIZE / lc_px * 0.5;
	vec2 sa = ca.xy / ca.w * half_view;
	vec2 sb = cb.xy / cb.w * half_view;
	len = length(sb - sa);
	vec2 way = len > 0.01 ? (sb - sa) / len : vec2(1.0, 0.0);
	float d = min(-a.z, -b.z);
	inner = max(min_px, width * abs(PROJECTION_MATRIX[1][1]) * half_view.y / d);
	near_fade *= mix(1.0, 0.0, smoothstep(1.5, 4.5, inner));   // large on the screen it shows by itself
	float all = inner + rim_px + 1.0;
	at = vec2(VERTEX.x > 0.0 ? len + all : -all, VERTEX.y * all);
	vec2 s = sa + way * at.x + vec2(-way.y, way.x) * at.y;
	float z = VERTEX.x > 0.0 ? cb.z / cb.w : ca.z / ca.w;
	POSITION = vec4(s / half_view, z, 1.0);
}

void fragment() {
	float out_by = length(vec2(at.x - clamp(at.x, 0.0, len), at.y)) - inner;
	ALBEDO = vec3(0.0);
	ALPHA = dark * near_fade * smoothstep(-0.6, 0.4, out_by) * (1.0 - smoothstep(rim_px - 0.8, rim_px + 0.4, out_by));
}
