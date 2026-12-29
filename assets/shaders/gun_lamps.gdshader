// The lamps at an Outpost's guns (GunLamps): round, steady, never smaller than a
// few pixels, so that they can be counted from where a raider flies.
shader_type spatial;
render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

uniform float pull = 1.6;
const float LAMP = 0.6;   // m
const float LEAST = 2.5;  // pixels, its radius

const vec3 PALE = vec3(0.80, 0.87, 0.92);
varying flat float soft;

void vertex() {
	float on = step(0.5, length(MODEL_MATRIX[0].xyz));
	vec3 p = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	float px = length(p) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float r = max(LAMP, LEAST * px) * on;
	p += vec3(VERTEX.xy * r, 0.0);
	p -= normalize(p) * (pull + r);   // out of the hull it stands on
	soft = clamp(px / max(r, 0.001), 0.05, 0.5);
	VERTEX = p;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float d = length(UV * 2.0 - 1.0);
	float heart = 1.0 - smoothstep(0.2, 0.65, d);
	ALBEDO = mix(PALE * 0.72, vec3(1.0), heart);
	ALPHA = 1.0 - smoothstep(1.0 - soft, 1.0, d);
}
