shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, fog_disabled, blend_mix;

global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)
// The outline of a cloaked ship: the same boxes pushed outward by width_px
// pixels of the picture that is really drawn, set back behind the glass.

uniform vec3 tint : source_color = vec3(0.75, 0.93, 1.0);
uniform float width_px = 2.2;
uniform float strength = 0.75;
uniform float front = 1000.0;
uniform float set_back = 0.6;     // m
uniform float shimmer = 0.0;      // 0 = steady, 1 = light runs along it

varying float z;

void vertex() {
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = max(length(v), 0.1);
	float px = 2.0 * d / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	vec3 corner = sign(vec3(UV, UV2.x));
	v += normalize(mat3(MODELVIEW_MATRIX) * corner) * px * width_px * 1.4;
	vec4 at = PROJECTION_MATRIX * vec4(v, 1.0);
	vec4 far = PROJECTION_MATRIX * vec4(v * (1.0 + set_back / d), 1.0);
	at.z = far.z / far.w * at.w;
	POSITION = at;
	z = INSTANCE_CUSTOM.x + corner.z * 0.5 * INSTANCE_CUSTOM.y;
}

void fragment() {
	float run = 0.5 + 0.5 * sin(z * 0.55 - TIME * 2.2);
	ALBEDO = tint;
	ALPHA = step(z, front) * strength * mix(1.0, 0.72 + 0.28 * run, shimmer);
}
