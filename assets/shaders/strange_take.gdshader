shader_type spatial;
// A hull turning to strange matter: cracks race out from the hit, what lies
// behind them is dark, near colourless crystal (as on the strange planet).
// Drawn over a copy of the hull; ahead of the cracks it draws nothing.
render_mode cull_back, shadows_disabled;
uniform vec3 hit;             // in the ship's space
uniform float front = 0.0;    // m the cracks have come
varying vec3 ship_p;
uniform mat4 to_ship;         // world to ship

float h(vec3 q) { return fract(sin(dot(q, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
vec3 h3(vec3 q) { return vec3(h(q), h(q + 17.3), h(q + 41.9)); }

void vertex() { ship_p = (to_ship * MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; VERTEX += NORMAL * 0.004; }

void fragment() {
	// Shards: the nearest and second nearest of scattered points (cell noise).
	vec3 q = ship_p * 0.8;
	vec3 c = floor(q), f = fract(q);
	float d1 = 9.0, d2 = 9.0;
	vec3 id = vec3(0.0);
	for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
		vec3 g = vec3(float(x), float(y), float(z));
		float d = length(g + h3(c + g) - f);
		if (d < d1) { d2 = d1; d1 = d; id = c + g; } else if (d < d2) { d2 = d; }
	}
	float seam = d2 - d1;                                   // 0 on a crack
	// Whole shards turn at a time, so the front is jagged like breaking ice.
	float behind = front - distance(ship_p, hit) - (h(id + 3.0) - 0.5) * 3.0;
	float w = max(0.06, fwidth(seam) * 1.2);
	float crack = 1.0 - smoothstep(w * 0.4, w, seam);
	// The cracks run a little ahead of the crystal.
	float ahead = step(-2.0, behind) * crack;
	if (behind < 0.0 && ahead < 0.5) discard;
	float fresh = clamp(1.0 - behind / 4.0, 0.0, 1.0);
	ALBEDO = vec3(0.30, 0.30, 0.35) * (0.5 + 0.9 * h(id));
	ROUGHNESS = 0.25;
	METALLIC = 0.2;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = vec3(0.85, 0.82, 0.95) * (crack * mix(0.35, 1.1, fresh) + rim * 0.25 + 0.03);
}
