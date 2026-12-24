shader_type spatial;
// Meteor field bombardment you can see (vision: "constant bombardment" must
// read as moving danger, even from far). Each instance is one meteor flying a
// chord through a lobe, looping on TIME: a hot bright head with a fading
// tail, never thinner than min_px. Instance transform: origin = chord start,
// basis x = the whole chord (world). INSTANCE_CUSTOM: x phase, y period (s),
// z tail as a share of the chord, w brightness. Compatibility-safe.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform float min_px = 3.0;
uniform float width_m = 3.0;
uniform vec3 head_col = vec3(1.0, 0.86, 0.62);
uniform vec3 tail_col = vec3(0.85, 0.55, 0.32);
uniform float near_fade = 80.0;   // m: no streaks smeared over the close camera
uniform float field_r = 3000.0;   // far read: thinner, shorter, dimmer streaks

varying float v_along;
varying float v_k;

void vertex() {
	vec3 a = MODEL_MATRIX[3].xyz;
	vec3 chord = MODEL_MATRIX[0].xyz;
	float t = fract(TIME / max(INSTANCE_CUSTOM.y, 0.5) + INSTANCE_CUSTOM.x);
	float tail = INSTANCE_CUSTOM.z;
	float hero = step(1.05, INSTANCE_CUSTOM.w);   // the few long bright ones
	vec4 hp = VIEW_MATRIX * vec4(a + chord * t, 1.0);
	vec4 bp = VIEW_MATRIX * vec4(a + chord * max(t - tail, 0.0), 1.0);
	// Everything below is in screen pixels, so no streak can ever cover
	// more than a thin line of the screen (vision: no flashes, no shards).
	vec2 half_vp = 0.5 * VIEWPORT_SIZE / lc_px;
	vec4 ch = PROJECTION_MATRIX * hp;
	vec4 cb = PROJECTION_MATRIX * bp;
	vec2 sh = ch.xy / max(ch.w, 1e-3) * half_vp;
	vec2 sb = cb.xy / max(cb.w, 1e-3) * half_vp;
	vec2 d = sh - sb;
	float len = length(d);
	vec2 dir = len > 1e-3 ? d / len : vec2(1.0, 0.0);
	// Length: at least a readable dash from far, at most a short stroke.
	float far = smoothstep(field_r * 2.5, field_r * 7.0, -hp.z);
	float lmin = mix(10.0, 34.0, hero) * smoothstep(0.0, 0.1, t) * mix(1.0, 0.45, far);
	float lmax = (VIEWPORT_SIZE.y / lc_px) * mix(0.09, 0.2, hero) * mix(1.0, 0.5, far);
	len = clamp(len, lmin, lmax);
	sb = sh - dir * len;
	float mpp = 2.0 * max(-hp.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float wpx = clamp(width_m / mpp, (min_px + hero * 1.5) * mix(1.0, 0.6, far), 7.0) * mix(0.45, 1.0, VERTEX.x + 0.5);
	vec2 sp = mix(sb, sh, VERTEX.x + 0.5) + vec2(-dir.y, dir.x) * VERTEX.y * wpx;
	POSITION = vec4(sp / half_vp * ch.w, ch.z, ch.w);
	// Ends near or behind the camera: drop it (never smeared over the view).
	if (max(hp.z, bp.z) > -near_fade * 0.5) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
	v_along = VERTEX.x + 0.5;
	// Fade in and out at the chord ends (it enters and leaves the dust).
	v_k = min(INSTANCE_CUSTOM.w, 1.6) * smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(0.85, 1.0, t)) * smoothstep(near_fade * 0.5, near_fade, -hp.z) * mix(1.0, 0.5, far);
}

void fragment() {
	float across = 1.0 - abs(UV.y - 0.5) * 2.0;
	float body = pow(v_along, 1.6) * smoothstep(0.0, 0.6, across);
	float head = smoothstep(0.82, 1.0, v_along) * smoothstep(0.2, 0.8, across);
	ALBEDO = (mix(tail_col, head_col, v_along) * body + head_col * head * 1.5) * v_k;
}
