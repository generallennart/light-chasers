shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)
// A dead hull's starlight edge. The boxes of FarHull, pushed outward by about
// a pixel and set back in depth, so only the outline of the whole wreck shows
// and never the seams between its parts.

uniform vec3 tint : source_color = vec3(0.36, 0.385, 0.42);
uniform float width_px = 0.5;
uniform float set_back = 6.0;                 // m
uniform vec2 near_fade = vec2(70.0, 130.0);    // m: up close the hull itself reads

varying float seen;

void vertex() {
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float d = max(length(v), 0.1);
	float px = 2.0 * d / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	// The engine has already put the box in its place here, so the corner comes
	// in the UVs; the boxes lie along the ship's axes.
	vec3 corner = sign(vec3(UV, UV2.x));
	vec3 out_dir = mat3(MODELVIEW_MATRIX) * corner;
	v += out_dir * px * width_px * clamp(170.0 / d, 0.6, 1.0);
	vec4 at = PROJECTION_MATRIX * vec4(v, 1.0);
	vec4 far = PROJECTION_MATRIX * vec4(v * (1.0 + set_back / d), 1.0);
	at.z = far.z / far.w * at.w;
	POSITION = at;
	seen = smoothstep(near_fade.x, near_fade.y, d);
}

void fragment() {
	if (seen < 0.01) {
		discard;
	}
	ALBEDO = tint;
	ALPHA = seen;
}
