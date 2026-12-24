// The light a hot wreck's reactor throws round the hull: a soft round glow at
// the reactor, turned to the camera. It never gets smaller than min_px on
// screen, so a wreck about to blow is told at 300 m and more. Drawn in front
// of its own ship only: rocks and ships nearer than that still cover it.
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, depth_draw_never, blend_add, cull_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform float lit = 0.0;
uniform float size = 6.0;          // m, radius
uniform float ship_r = 10.0;       // m, brought this far toward the camera
uniform float min_px = 26.0;       // radius on screen
uniform vec3 hot : source_color = vec3(1.0, 0.80, 0.55);
uniform vec3 ember : source_color = vec3(1.0, 0.30, 0.07);

void vertex() {
	vec3 c = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float d = max(length(c), 0.1);
	float px = 2.0 * d / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float r = max(size, px * min_px);
	float near = min(ship_r, d * 0.5);
	vec3 v = c * (1.0 - near / d) + vec3(VERTEX.xy * r * (1.0 - near / d), 0.0);
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float soft = pow(max(0.0, 1.0 - r), 2.2);
	float core = exp(-r * r * 40.0);
	ALBEDO = (ember * soft * 0.8 + hot * core * 0.6) * lit;
}
