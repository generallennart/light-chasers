shader_type spatial;
// Meteor field bombardment you can see (vision: "constant bombardment" must
// read as moving danger, even from far). Each instance is one meteor flying a
// chord through a lobe, looping on TIME: a hot bright head with a fading
// tail, never thinner than min_px. Instance transform: origin = chord start,
// basis x = the whole chord (world). INSTANCE_CUSTOM: x phase, y period (s),
// z tail as a share of the chord, w brightness. Compatibility-safe.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float min_px = 3.0;
uniform float width_m = 3.0;
uniform vec3 head_col = vec3(1.0, 0.86, 0.62);
uniform vec3 tail_col = vec3(0.85, 0.55, 0.32);
uniform float near_fade = 80.0;   // m: no streaks smeared over the close camera

varying float v_along;
varying float v_k;

void vertex() {
	vec3 a = MODEL_MATRIX[3].xyz;
	vec3 chord = MODEL_MATRIX[0].xyz;
	float t = fract(TIME / INSTANCE_CUSTOM.y + INSTANCE_CUSTOM.x);
	float tail = INSTANCE_CUSTOM.z;
	// VERTEX.x in -0.5..0.5 along the streak (+ = head), y across.
	float s = clamp(t - (0.5 - VERTEX.x) * tail, 0.0, 1.0);
	vec3 w = a + chord * s;
	vec4 vp = VIEW_MATRIX * vec4(w, 1.0);
	vec4 hp = VIEW_MATRIX * vec4(a + chord * t, 1.0);
	vec4 bp = VIEW_MATRIX * vec4(a + chord * max(t - tail, 0.0), 1.0);
	vec2 dir = hp.xy / max(-hp.z, 0.1) - bp.xy / max(-bp.z, 0.1);
	dir = length(dir) > 1e-6 ? normalize(dir) : vec2(1.0, 0.0);
	vec2 side = vec2(-dir.y, dir.x);
	float mpp = 2.0 * max(-vp.z, 0.1) / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float wd = max(width_m, min_px * mpp) * mix(0.45, 1.0, VERTEX.x + 0.5);
	vp.xy += side * VERTEX.y * wd;
	POSITION = PROJECTION_MATRIX * vp;
	// A streak with an end near or behind the camera would smear across the
	// whole screen: drop it (the near fade hides it anyway).
	if (max(hp.z, bp.z) > -near_fade * 0.5) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
	v_along = VERTEX.x + 0.5;
	// Fade in and out at the chord ends (it enters and leaves the dust).
	v_k = INSTANCE_CUSTOM.w * smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.85, 1.0, t)) * smoothstep(near_fade * 0.5, near_fade, -hp.z);
}

void fragment() {
	float across = 1.0 - abs(UV.y - 0.5) * 2.0;
	float body = pow(v_along, 1.6) * smoothstep(0.0, 0.6, across);
	float head = smoothstep(0.82, 1.0, v_along) * smoothstep(0.2, 0.8, across);
	ALBEDO = (mix(tail_col, head_col, v_along) * body + head_col * head * 1.5) * v_k;
}
