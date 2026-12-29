// Soft shaft of lit dust out of a wreck's opening (HulkLook). VERTEX.y runs
// out along the shaft, UV.y = 0 at the opening .. 1 at the end. Soft at the
// sides (a cone seen side on), even fade to nothing, dust that barely moves:
// a glow, never a flame and never a beam.
shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, blend_mix, cull_back;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec3 warm_white : source_color = vec3(1.0, 0.965, 0.90);
uniform float lit = 0.0;   // 0..1, swells up when the opening is made
uniform float strength = 0.72;
uniform float shaft_len = 6.4;    // m, as built
uniform float min_px = 38.0;      // it never gets shorter than this on screen, seen side on

varying vec3 v_p;
varying float far_k;

uniform vec2 fades = vec2(1e7, 2e7);   // m, gone at the second (an abandoned ship's light is no beacon)
varying float near_k;
uniform float keep = 1.0;   // this much of its length is drawn, and it widens as much less

void vertex() {
	v_p = VERTEX;
	float d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	near_k = 1.0 - smoothstep(fades.x, fades.y, d);
	float px = 2.0 * d / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	VERTEX += NORMAL * px * (1.5 + 3.5 * UV.y * keep) * smoothstep(90.0, 250.0, d);   // never a hairline
	VERTEX -= NORMAL * UV.y * 1.6 * (1.0 - keep);
	VERTEX += TANGENT * UV.y * (max(0.0, px * min_px - shaft_len) - shaft_len * (1.0 - keep));
	far_k = smoothstep(90.0, 250.0, d);
}

float wave(vec3 p) {
	return sin(p.x * 1.3 + sin(p.y * 0.9 + p.z)) * sin(p.z * 1.7 + sin(p.x * 1.1 - p.y * 0.7));
}

void fragment() {
	float side = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float soft = smoothstep(0.0, 0.85, side);
	float along = pow(1.0 - UV.y, mix(1.4, 1.0, far_k)) * smoothstep(0.0, 0.03, UV.y);
	float dust = 0.88 + 0.12 * wave(v_p * 1.1 - vec3(0.0, TIME * 0.12, 0.0));
	ALBEDO = warm_white;
	ALPHA = near_k * lit * mix(strength, 1.0, far_k) * soft * along * dust;
}
