shader_type spatial;
// The light of an antimatter warhead: white in the middle, violet round it,
// and never smaller than min_px pixels. A quad of side 2 that faces the eye.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;

uniform vec4 color : source_color = vec4(0.62, 0.30, 1.0, 1.0);
uniform float size = 3.0;      // m, its radius
uniform float min_px = 10.0;   // pixels across
uniform float flies = 0.0;     // 1 = a warhead under way along its own y: end on, its nose must not hide the white
uniform float power : hint_range(0.0, 1.0) = 1.0;

varying float far;   // 0 where the thing itself is big enough to see, 1 where this mark stands for it

void vertex() {
	vec3 c = (VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float px = 2.0 * max(-c.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	far = smoothstep(0.5, 1.0, min_px * px / size);
	float end_on = flies * smoothstep(0.45, 0.70, abs(dot(normalize(c), normalize((VIEW_MATRIX * MODEL_MATRIX[1]).xyz))));
	far = max(far, end_on);
	c.xy += (UV - 0.5) * 2.0 * vec2(1.0, -1.0) * max(size, min_px * px);
	c.z += min(mix(1.5, 2.6, end_on), -c.z * 0.3) * far;   // in front of the casing it shines out of
	POSITION = PROJECTION_MATRIX * vec4(c, 1.0);
	VERTEX = c;
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float glow = pow(max(1.0 - r, 0.0), mix(2.2, 1.3, far));
	float heart = 1.0 - smoothstep(0.14, 0.32, r);
	ALBEDO = (color.rgb * glow + vec3(0.85, 0.8, 0.95) * heart * far) * mix(0.75, 1.0, far) * power * smoothstep(1.0, 8.0, -VERTEX.z);
}
