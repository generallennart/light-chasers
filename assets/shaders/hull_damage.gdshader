shader_type spatial;
// Hull damage: hit soot (per ship) + escalating part damage (G 2026-12-10: read who is winning from "red or
// smoking or cracked tiles"). Overlay on a damaged part: 3D Voronoi crack
// lines in the part's own space, so they wrap over every face. Shape first
// (dark cracks, deutan/protan safe), heat second: at high damage the crack
// cores glow and pulse (brightness, not hue). Premultiplied: dark lines
// over the hull plus additive glow in one pass. Compatibility-safe.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

// Per damage step (one cached material per step, HullDamage.material):
uniform float amount = 0.0;   // 0..1 how far the cracking has spread
uniform float heat = 0.0;     // 0..1 glow in the cracks
// Per ship (HullDamage): recent hits in world space (xyz, radius) and how
// hot each still is. Every hit leaves soot that darkens the plates around
// it (G 2026-12-10: "darken or redden the tiles around where they hit";
// G is colourblind, so darkness carries it, the ember red is extra).
uniform vec4 hits[12];
uniform float hit_heat[12];
uniform vec4 holes[16];      // lost cells: soot on the plates round them, for as long as the hole is there
uniform int hole_n = 0;
uniform float coarse = 0.0;   // 1 on Low: plain plates and no teeth, so the rim of a hole is a solid dark band (from a fighting distance on: beside it, on your own ship, the hole itself must stay the darkest)
const float RING = 5.0;
const float EMBER = 14.0;
uniform float density = 2.2;     // cells per part unit
uniform vec3 hot_col = vec3(1.0, 0.42, 0.1);

varying vec3 lp;
varying vec3 wp;
varying vec3 seed;

vec3 h3(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)), dot(p, vec3(269.5, 183.3, 246.1)), dot(p, vec3(113.5, 271.9, 124.6)));
	return fract(sin(p) * 43758.5453);
}

void vertex() {
	lp = VERTEX;
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	seed = floor(NODE_POSITION_WORLD * 0.37);
}

float vn(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = h3(i).x, b = h3(i + vec3(1, 0, 0)).x, c = h3(i + vec3(0, 1, 0)).x, d = h3(i + vec3(1, 1, 0)).x;
	float e = h3(i + vec3(0, 0, 1)).x, g = h3(i + vec3(1, 0, 1)).x, k = h3(i + vec3(0, 1, 1)).x, l = h3(i + vec3(1, 1, 1)).x;
	return mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y), mix(mix(e, g, f.x), mix(k, l, f.x), f.y), f.z);
}

void fragment() {
	float soot = 0.0;
	float line = 0.0;
	vec3 glow = vec3(0.0);
	if (amount > 0.0) {   // whole, only sooted: no cracks to look for, half the price
		vec3 s0 = h3(seed);
		// One or two impact spots per part: soot and cracks gather round them
		// (a voronoi net all over read as dried mud, not battle damage).
		vec3 c1 = (h3(seed + 1.7) - 0.5) * 0.8;
		vec3 c2 = (h3(seed + 5.3) - 0.5) * 0.8;
		float d = min(length(lp - c1), length(lp - c2) + (1.0 - amount) * 0.6);
		float reach = 0.22 + 0.45 * amount;
		soot = (1.0 - smoothstep(0.05, reach, d + (vn(lp * 9.0 + s0 * 7.0) - 0.5) * 0.18));
		// Jagged cracks: warped voronoi edges, only near the impact spots.
		vec3 p = lp * density + s0 * 17.0;
		p += (vec3(vn(p * 2.3), vn(p * 2.3 + 4.1), vn(p * 2.3 + 8.7)) - 0.5) * 0.7;
		vec3 c = floor(p);
		float f1 = 9.0, f2 = 9.0;
		for (int x = -1; x <= 1; x++)
		for (int y = -1; y <= 1; y++)
		for (int z = -1; z <= 1; z++) {
			vec3 g = c + vec3(float(x), float(y), float(z));
			vec3 o = g + h3(g);
			float dd = length(p - o);
			if (dd < f1) { f2 = f1; f1 = dd; }
			else if (dd < f2) { f2 = dd; }
		}
		float e = f2 - f1;
		// Fade fine lines out where they would shimmer (far away / grazing).
		float px = length(fwidth(p));
		float aa = max(fwidth(e), 0.004) * 1.5;
		float w = 0.03 + 0.05 * amount;
		float near_spot = 1.0 - smoothstep(reach * 0.5, reach * 1.25, d);
		line = (1.0 - smoothstep(w, w + aa, e)) * near_spot * (1.0 - smoothstep(0.25, 0.6, px));
		float core = (1.0 - smoothstep(w * 0.3, w * 0.6 + aa, e)) * near_spot;
		float pulse = 0.7 + 0.3 * sin(TIME * 5.0 + dot(seed, vec3(1.3, 2.1, 0.7)));
		// Heat: glowing crack cores plus an ember blush at the impact spot, so
		// "about to go" still reads when the lines are too small to see.
		glow = hot_col * heat * pulse * (core * 1.6 + soot * 0.35);
	}
	// Hit soot: ragged dark blotches round every hit, ember-hot while fresh.
	float m_px = -VERTEX.z / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px) * 0.5);   // metres in one layout pixel here
	float hs = 0.0;
	float ember = 0.0;
	for (int k = 0; k < 12; k++) {
		vec4 hk = hits[k];
		if (hk.w <= 0.0) continue;
		float dd = length(wp - hk.xyz) / hk.w;
		float rag = (vn(wp * 1.7 + float(k) * 3.1) - 0.5) * 0.55;
		float f = 1.0 - smoothstep(0.35, 1.0, dd + rag);
		hs = max(hs, f);
		// The struck plate itself glows, and stays big enough to see from a
		// fighting distance: EMBER pixels across, up to twice its size.
		if (hit_heat[k] > 0.004) {
			float de = dd * hk.w / clamp(EMBER * m_px, hk.w, 2.0 * hk.w);
			ember = max(ember, (1.0 - smoothstep(0.05, 0.55, de + rag * 0.7)) * hit_heat[k]);
		}
	}
	if (hole_n > 0) {
		// The ring stays RING pixels of the drawn picture wide, up to half as
		// wide again: Low draws a coarser one (vision 24 Dec).
		float low = coarse * smoothstep(0.08, 0.14, m_px);
		float far = max(low, smoothstep(0.25, 0.6, m_px));
		for (int k = 0; k < hole_n; k++) {
			float w0 = holes[k].w;
			float dd = length(wp - holes[k].xyz) / clamp(0.55 * w0 + RING * m_px, w0 * (1.0 + 0.35 * low), 1.5 * w0);
			if (dd > 1.3) continue;
			float rag = (vn(wp * 1.9 + float(k) * 2.7) - 0.5) * 0.5 * (1.0 - 0.7 * far);
			hs = max(hs, (1.0 - smoothstep(mix(0.55, 0.85, far), 1.0, dd + rag)) * (1.0 + 0.1 * far));
		}
	}
	float has = step(0.001, amount);
	// From white through orange to dull red, as the metal cools.
	vec3 hot = mix(vec3(0.9, 0.13, 0.02), vec3(1.0, 0.55, 0.12), smoothstep(0.12, 0.45, ember));
	hot = mix(hot, vec3(1.0, 0.93, 0.78), smoothstep(0.5, 0.95, ember));
	glow += hot * smoothstep(0.0, 0.35, ember) * (0.5 + 1.3 * ember);
	ALPHA = clamp(max(max(line * 0.9 * has, soot * has * (0.55 + 0.3 * amount)), hs * 0.85), 0.0, 0.92);
	ALBEDO = glow;
}
