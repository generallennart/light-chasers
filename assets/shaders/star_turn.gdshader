shader_type spatial;
// The crystal that closes over a star turning to strange matter (StarTurn).
// Dark flat plates of uneven greys, and the star's light shut in behind them: it
// blazes out where plates meet and through a net of cracks. Never a ball of fire
// again, near or far, in colour or without.
render_mode unshaded, depth_draw_always, cull_disabled, shadows_disabled, fog_disabled;

uniform float turned = 0.0;   // 0..1, how much of the star is closed
varying float id;
varying float when;
varying vec3 o;
varying float edge;   // 1 = the broken side of a plate

void vertex() { id = COLOR.r; when = COLOR.g; o = VERTEX; edge = COLOR.b; }

vec3 h3(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}
// How near the next crack is (0 on it), and a number for the piece.
vec2 cracks(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	float d1 = 9.0, d2 = 9.0, n = 0.0;
	for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 r = h3(i + g);
		float d = length(g + r - f);
		if (d < d1) { d2 = d1; d1 = d; n = r.x; } else if (d < d2) { d2 = d; }
	}
	return vec2(d2 - d1, n);
}

void fragment() {
	// A plate grows from its middle until it meets its neighbours.
	float grown = clamp((turned - when * 0.95) / 0.05, 0.0, 1.0);
	if (UV.x > grown + 0.001 || grown <= 0.0 || (edge > 0.5 && grown < 1.0)) discard;
	if (edge < 0.5 && !FRONT_FACING) {   // its inner side, lit by the fire it faces
		ALBEDO = vec3(0.46, 0.38, 0.55) * (0.75 + 0.5 * id);
		ALPHA = 1.0;
	} else {
	float mu = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float flare = pow(0.5 + 0.5 * cos(mu * 5.0 + id * 6.283 + TIME * 0.12), 5.0);
	float light = 0.05 + 0.22 * fract(id * 7.7) + 0.3 * flare;
	float px = length(fwidth(o));
	// Two sizes of cracks, each only while it is wider than a pixel or two.
	vec2 big = cracks(o * 3.2);
	float shine = (1.0 - smoothstep(0.0, 0.045 + px * 3.0, big.x)) * (1.0 - smoothstep(0.03, 0.08, px)) * step(0.35, fract(big.y * 5.0));
	light *= 0.8 + 0.4 * big.y;
	if (px < 0.012) {
		vec2 small = cracks(o * 17.0 + big.y * 7.0);
		float near = 1.0 - smoothstep(0.004, 0.012, px);
		shine += 0.45 * near * (1.0 - smoothstep(0.0, 0.07 + px * 17.0, small.x)) * step(0.5, fract(small.y * 9.0));
		light *= mix(1.0, 0.7 + 0.6 * small.y, near);
	}
	// The light behind breathes, each place in its own time.
	shine *= 0.65 + 0.35 * sin(TIME * 0.7 + big.y * 40.0);
	// Where plates meet it stands open, with a glow on both sides.
	float w = fwidth(UV.x);
	shine = max(shine, smoothstep(0.955 - w * 1.2, 0.985, UV.x) * 1.15);
	float halo = pow(UV.x, 7.0) * 0.4;
	vec3 col = mix(vec3(0.60, 0.50, 0.95), vec3(0.92, 0.90, 1.0), smoothstep(0.1, 0.6, light)) * light;
	col += vec3(0.80, 0.70, 1.0) * halo;
	col = mix(col, vec3(1.15, 1.1, 1.25), clamp(shine, 0.0, 1.0));
	if (edge > 0.5) col = mix(vec3(0.85, 0.78, 1.0), vec3(0.16, 0.12, 0.26), smoothstep(0.55, 0.95, UV.x));   // hot below, dark above
	ALBEDO = col;
	ALPHA = 1.0;   // drawn after the dust and the star's own face light, as that light is
	}
}
