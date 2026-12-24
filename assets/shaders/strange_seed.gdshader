// Strange matter in a room (SeedStand): near-black crystal, its shards parted by
// thin white cracks. No colour: violet belongs to antimatter (vision, 24 Dec).
// flat_way = 1 for a plate on the floor, whose cracks run out from the middle and
// die away towards its edge.
shader_type spatial;
render_mode fog_disabled, shadows_disabled;

uniform float grain = 3.2;       // shards per metre
uniform float flat_way = 0.0;
uniform float reach = 1.0;       // m, the plate's edge
uniform float lit = 1.0;         // 0 = its seed is gone: the cracks are dark
uniform float awake = 0.0;       // 1 = armed: the cracks tear open ...
uniform float armed = 0.0;       // ... wider with the time that is gone, 0..1
varying vec3 at;

float h(vec3 q) { return fract(sin(dot(q, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
vec3 h3(vec3 q) { return vec3(h(q), h(q + 17.3), h(q + 41.9)); }

void vertex() { at = VERTEX; }

void fragment() {
	vec3 q = at * grain + 7.0;
	if (flat_way > 0.5) q.y = 7.5;
	vec3 c = floor(q), f = fract(q);
	int tall = flat_way > 0.5 ? 0 : 1;
	float d1 = 9.0, d2 = 9.0;
	vec3 g1 = vec3(0.0), g2 = vec3(0.0);
	for (int x = -1; x <= 1; x++) for (int y = -tall; y <= tall; y++) for (int z = -1; z <= 1; z++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 o = h3(c + g);
		if (tall == 0) o.y = f.y;
		vec3 to = g + o - f;
		if (tall == 0) to.y = 0.0;
		float d = dot(to, to);
		if (d < d1) { d2 = d1; g2 = g1; d1 = d; g1 = to; } else if (d < d2) { d2 = d; g2 = to; }
	}
	float seam = dot(0.5 * (g1 + g2), normalize(g2 - g1));   // true distance to the crack
	float w = flat_way > 0.5 ? 0.075 * (1.0 - length(at.xz) / reach) : 0.05;
	w *= mix(1.0, 1.7 + 1.6 * armed, awake);
	float px = fwidth(length(q)) * 0.8;
	float crack = (1.0 - smoothstep(max(w - px, 0.0), w + px, seam)) * step(0.004, w);
	// Alive: light runs outward along them, a wave every two seconds, never dark.
	float wave = mix(1.0, 0.62 + 0.38 * sin(length(at) * 5.0 - TIME * 3.1), awake);
	float shard = h(floor(q + g1));
	ALBEDO = vec3(0.022, 0.022, 0.026) + 0.022 * shard;
	ROUGHNESS = mix(0.3, 0.95, flat_way);   // a lamp must not whiten the plate
	SPECULAR = mix(0.5, 0.1, flat_way);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0) * (1.0 - flat_way);
	EMISSION = vec3(0.95, 0.96, 1.0) * (crack * mix(0.05, 1.0, lit) * wave + rim * 0.22);
}
