shader_type spatial;
// Rings switch things off (art thread). A camera-facing ring round a point:
// EMP: it grows to exactly the reach of the switch-off, stands, then goes out.
// Ion: it closes in on the part that was hit. Additive, no fire, no fill.
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec3 tint = vec3(0.72, 0.88, 1.0);
uniform float t = 0.0;           // 0 .. 1 over its life
uniform float closing = 0.0;     // 1 = shrinks onto the middle
uniform float energy = 1.5;
varying float px;                // one screen pixel in quad units

const float ROOM = 1.25;         // the quad is this much wider than the ring

void vertex() {
	float r = length(MODEL_MATRIX[0].xyz);
	float d = max(-(VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).z, 0.1);
	px = 2.0 * d / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px)) / r;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(r * ROOM, 0, 0, 0), vec4(0, r * ROOM, 0, 0), vec4(0, 0, r, 0), vec4(0, 0, 0, 1));
}

void fragment() {
	float r = length(UV * 2.0 - 1.0) * ROOM;
	float grown = 1.0 - pow(1.0 - clamp(t / 0.28, 0.0, 1.0), 2.5);
	float at = mix(grown, 1.0 - t * t, closing);
	float w = max(0.045, 1.1 * px);
	float line = smoothstep(w, w * 0.35, abs(r - at));
	// A soft wake on the side it came from.
	float behind = mix(at - r, r - at, closing);
	float wake = step(0.0, behind) * exp(-behind * 9.0) * 0.3 * (1.0 - t);
	float fade = mix(1.0 - smoothstep(0.6, 1.0, t), 1.0 - smoothstep(0.85, 1.0, t), closing) * smoothstep(0.0, 0.05, t);
	ALBEDO = mix(tint, vec3(1.0), line * 0.5) * (line + wake) * energy * fade;
}
