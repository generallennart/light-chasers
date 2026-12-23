shader_type spatial;
// Crystal dust in that haze: slow, tumbling, each one a pale glint. Never
// smaller than a dot, so the space reads as full of something from far away.
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
uniform float amount = 0.0;
uniform vec3 tint : source_color = vec3(0.68, 0.50, 1.0);
varying float lit;
void vertex() {
	float s = INSTANCE_CUSTOM.x;
	float a = TIME * (0.3 + 0.5 * s) + s * 60.0;
	vec3 at = MODEL_MATRIX[3].xyz + vec3(sin(a * 0.31 + s * 9.0), sin(a * 0.23 + s * 5.0), cos(a * 0.27)) * 2.0;
	float dist = distance(at, INV_VIEW_MATRIX[3].xyz);
	float grow = max(1.0, 0.0020 * dist / (0.35 * abs(PROJECTION_MATRIX[1][1]) * 0.5));
	mat3 spin = mat3(vec3(cos(a), 0, sin(a)), vec3(0, 1, 0), vec3(-sin(a), 0, cos(a)));
	VERTEX = (VIEW_MATRIX * vec4(at + spin * VERTEX * max(grow, 2.0) * smoothstep(0.0, 1.0, amount * 1.6 - 0.6 * s), 1.0)).xyz;
	MODELVIEW_MATRIX = mat4(1.0);
	lit = (0.35 + 0.65 * pow(abs(sin(a)), 3.0)) * smoothstep(3.0, 12.0, dist);
	NORMAL = vec3(0, 0, 1);
}
void fragment() { if (lit < 0.05) discard; ALBEDO = tint * lit; }
