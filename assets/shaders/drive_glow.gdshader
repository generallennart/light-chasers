shader_type spatial;
// Jump drive spinning up (art thread): a camera-facing glow on the drive
// that beats faster and grows as the charge fills. Additive, no edge.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec3 tint = vec3(0.78, 0.68, 1.0);
uniform float charge = 0.0;     // 0..1
uniform float strength = 1.0;
uniform float min_px = 8.0;

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	vec4 vc = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	float d = max(-vc.z, 0.1);
	float px = 2.0 * d / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float r = max(s, min_px * px);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(r, 0, 0, 0), vec4(0, r, 0, 0), vec4(0, 0, r, 0), vec4(0, 0, 0, 1));
	// Lift it off the hull toward the camera so the plates don't cut it.
	MODELVIEW_MATRIX[3].z += min(r * 0.5, d * 0.5);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	if (r > 1.0) discard;
	// Beat: slow at first, racing near the end.
	float rate = mix(0.8, 5.0, charge * charge);
	float beat = 0.55 + 0.45 * pow(0.5 + 0.5 * sin(TIME * 6.2831853 * rate), 3.0);
	float core = exp(-r * r * 18.0) * 1.6;
	float halo = exp(-r * 3.2) * 0.55;
	// Thin spokes turning with the drive.
	float a = atan(c.y, c.x);
	float spokes = pow(abs(sin(a * 3.0 + TIME * (1.0 + 6.0 * charge))), 24.0) * smoothstep(1.0, 0.15, r) * 0.6 * charge;
	vec3 col = mix(tint, vec3(1.0), 0.6) * core + tint * (halo + spokes);
	ALBEDO = min(col * strength * beat * (0.35 + 0.65 * charge), vec3(3.0));
}
