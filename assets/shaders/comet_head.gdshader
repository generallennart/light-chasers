shader_type spatial;
// Comet head far read (space-big): one bright steady point of fixed pixel
// size, depth-tested (planets hide it). Fades out close by, where the rock and
// its coma read on their own. No twinkle. Compatibility-safe.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform float px = 7.0;
uniform float energy = 1.4;
uniform vec3 tint = vec3(0.88, 0.95, 1.0);
uniform float near_from = 1500.0;   // m: gone closer than this
uniform float near_to = 5000.0;     // m: full from here

varying float v_k;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float z = -(MODELVIEW_MATRIX * vec4(0, 0, 0, 1)).z;
	float mpp = 2.0 * max(z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float s = px * 4.0 * mpp;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
	v_k = smoothstep(near_from, near_to, z);
}

void fragment() {
	float r = length(UV - 0.5) * 4.0;
	float core = 1.0 - smoothstep(0.55, 1.0, r);
	float halo = exp(-r * 1.6) * 0.4;
	ALBEDO = tint * (core + halo) * energy * v_k;
}
