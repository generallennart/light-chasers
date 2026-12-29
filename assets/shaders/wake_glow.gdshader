shader_type spatial;
// The light round a woken star: one soft square that faces the eye.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform float heat = 0.0;
varying vec2 q;

void vertex() {
	q = VERTEX.xy;
	vec3 c = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(c, 1.0) + vec4(VERTEX.xy * s, 0.0, 0.0));
}

void fragment() {
	float r = length(q);
	float a = max(0.0, 1.0 - r);
	ALBEDO = vec3(1.0, 0.62, 0.42) * (1.1 * pow(a, 6.0) + 0.14 * a * a) * heat;
}
