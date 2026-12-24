shader_type spatial;
// Another system in the sky (space-local, vision must 2): a steady soft point
// of fixed pixel size in that system's direction. Brightness, not hue, says
// how bright (near/big) it is. No twinkle. Compatibility-safe.
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform float px = 7.0;          // core diameter on screen
uniform float energy = 1.0;      // 0.4..1.4
uniform vec3 tint = vec3(1.0, 0.95, 0.86);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float z = -(MODELVIEW_MATRIX * vec4(0, 0, 0, 1)).z;
	// Metres per pixel at that depth; the quad spans 4x the core (halo).
	float mpp = 2.0 * z / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float s = px * 4.0 * mpp;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
}

void fragment() {
	float r = length(UV - 0.5) * 4.0;   // 1 = core edge
	float core = 1.0 - smoothstep(0.55, 1.0, r);
	float halo = exp(-r * 1.6) * 0.35;
	ALBEDO = tint * (core + halo) * energy;
	ALPHA = 1.0;
}
