// The lamps at an Outpost's guns (GunLamps): short pale bars, all level with the
// base's decks, steady, never smaller than a few pixels, so that they can be told
// from stars and counted from where a raider flies. (Not along the barrel: a live
// gun's barrel points at whoever looks, and a bar seen end on is a dot again.)
shader_type spatial;
render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

uniform float pull = 1.2;
const vec3 PALE = vec3(0.80, 0.87, 0.92);
const vec2 LAMP = vec2(0.45, 0.12);   // m, half its length and height
const vec2 LEAST = vec2(3.6, 1.3);   // pixels, the same

varying flat float ratio;   // length by height
varying flat float soft;    // a pixel, in heights
varying vec2 at;            // in heights

void vertex() {
	float on = step(0.5, length(MODEL_MATRIX[0].xyz));
	vec3 p = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	// A flat view (a portrait) has no distance: [3][3] is 1 there.
	float px = mix(length(p), 1.0, PROJECTION_MATRIX[3][3]) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	vec2 r = max(LAMP, LEAST * px);
	vec3 to = normalize(p);
	vec3 up = mat3(VIEW_MATRIX) * MODEL_MATRIX[1].xyz;
	vec3 side = cross(to, up);
	// From straight above or below no line is level: the base's own width.
	side = length(side) > 0.05 ? side : cross(to, mat3(VIEW_MATRIX) * MODEL_MATRIX[2].xyz);
	side = normalize(side + vec3(1e-5, 0.0, 0.0));
	vec2 wide = r + px;   // room for its soft edge
	p += (side * VERTEX.x * wide.x + normalize(cross(side, to)) * VERTEX.y * wide.y) * on;
	p -= to * (pull + r.x);   // out of the hull it stands on
	at = VERTEX.xy * wide / r.y;
	ratio = r.x / r.y;
	soft = px / r.y;
	VERTEX = p;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float d = length(vec2(max(abs(at.x) - ratio + 1.0, 0.0), at.y));
	ALBEDO = mix(PALE * 0.8, vec3(1.0), 1.0 - smoothstep(0.2, 0.8, d));
	ALPHA = 1.0 - smoothstep(1.0 - soft * 0.5, 1.0 + soft * 0.5, d);
}
