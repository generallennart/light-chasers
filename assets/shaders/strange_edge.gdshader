shader_type spatial;
// The rim of the zone a strange warhead leaves, exactly where it starts to
// hurt: the same cracks that ran over the ship, now standing in empty space.
// A net of light, torn in places, so it is an edge to steer round and neither
// a wall nor a drawn circle. Seen from inside too.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float amount = 0.0;
uniform vec3 tint : source_color = vec3(0.68, 0.50, 1.0);
varying vec3 p;
varying vec3 world;

float h(vec3 q) { return fract(sin(dot(q, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
vec3 h3(vec3 q) { return vec3(h(q), h(q + 17.3), h(q + 41.9)); }

void vertex() { p = normalize(VERTEX); world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec3 q = p * 4.2;
	vec3 c = floor(q), f = fract(q);
	float d1 = 9.0, d2 = 9.0;
	vec3 id = vec3(0.0), id2 = vec3(0.0);
	for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
		vec3 g = vec3(float(x), float(y), float(z));
		float d = length(g + h3(c + g) - f);
		if (d < d1) { d2 = d1; id2 = id; d1 = d; id = c + g; } else if (d < d2) { d2 = d; id2 = c + g; }
	}
	float seam = d2 - d1;
	float w = max(0.035, fwidth(seam) * 1.3);
	float crack = 1.0 - smoothstep(w * 0.35, w, seam);
	float glow = 1.0 - smoothstep(0.0, 0.35, seam);
	float face = abs(dot(normalize(NORMAL), normalize(VIEW)));
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	float r = length(MODEL_MATRIX[0].xyz);
	bool outside = distance(eye, NODE_POSITION_WORLD) > r;
	// Each shard catches the light in its own slow time; some are nearly out.
	float lit = 0.55 + 0.45 * smoothstep(0.2, 0.7, h(id + 5.0) + 0.25 * sin(TIME * 0.4 + h(id) * 40.0));
	// Two in five seams never opened: a torn net, not a football, nor the even
	// cells of a shield under fire.
	crack *= 0.12 + 0.88 * smoothstep(0.36, 0.46, h(id + id2 + 9.0));
	float rim = outside ? pow(1.0 - face, 2.0) : 0.0;
	float k = crack * (0.75 + 0.25 * rim) + glow * 0.10 + rim * 0.16 + 0.015;
	if (outside && !FRONT_FACING) k *= 0.2;                    // the far side stays behind the near one
	if (!outside) k *= 0.85;                                   // you must still see out to aim
	k *= smoothstep(6.0, 40.0, distance(eye, world));          // opens up where you pass through
	ALBEDO = mix(tint, vec3(0.86, 0.80, 1.0), crack * 0.6) * k * lit * amount;
}
