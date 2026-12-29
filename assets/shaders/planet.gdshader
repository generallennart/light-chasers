shader_type spatial;
// Planet surface (G 2026-12-10: "planets just being balls is utterly
// unacceptable"). Procedural from the object-space normal: gas giants get
// turbulent latitude bands and a storm, rocky worlds continents, craters
// and seas, ice worlds cracked sheets, lava worlds glowing fissures on the
// night side. Lit by the scene (the star light gives the terminator).
// Lit by hand from light_dir (towards the star): the scene fill lights
// that keep hulls readable would light a planet all round and kill the
// day/night terminator that makes it read as a world.
render_mode cull_back, unshaded, fog_disabled;

uniform int kind = 0;               // 0 gas, 1 rocky, 2 ice, 3 lava, 4 strange matter, 5 rogue (no sun), 6 moon (bare rock), 7 the giant asteroid: no ball, its mesh is its shape (COLOR.r fine dust, COLOR.g open to the sky)
uniform vec4 crack_at[11];           // ice moons: the circles their cracks follow (direction, distance from the middle)
uniform int sort = 0;               // moons: 0 grey rock, 1 ice, 2 sulphur
uniform bool plain_relief = false;   // Graphics Low and Medium: rocky worlds take one chain of mountains with slopes from the neighbour pixels, moons leave out the finest pits and dust
uniform vec4 site_dir = vec4(0.0);   // a landing site: its direction (as the mesh lies) and size, in radii
uniform vec3 col_a : source_color = vec3(0.6, 0.5, 0.4);
uniform vec3 col_b : source_color = vec3(0.3, 0.25, 0.2);
uniform vec3 col_c : source_color = vec3(0.15, 0.2, 0.3);
uniform float seed = 0.0;
uniform float spin = 0.01;
uniform vec3 light_dir = vec3(0.0, 0.0, 1.0);
global uniform vec3 lc_day;   // what is left of the star's daylight (WorldArt.paint_day): 1 = all of it

uniform vec4 lumps[2];     // kind 7: middle and radius of its two lumps, in radii: one takes the light from the other
uniform float unit = 1.0;   // kind 7: metres of its mesh that count as one radius

varying vec3 on;
varying vec3 up;   // kind 7: the ground's own up
varying vec2 lie;
varying vec3 wn;
varying float away;   // camera to surface, in radii

float h(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float n3(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1, 0, 0)), f.x), mix(h(i + vec3(0, 1, 0)), h(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(h(i + vec3(0, 0, 1)), h(i + vec3(1, 0, 1)), f.x), mix(h(i + vec3(0, 1, 1)), h(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec3 p) { float s = 0.0, a = 0.5; for (int i = 0; i < 6; i++) { s += a * n3(p); p = p * 2.02 + 7.3; a *= 0.5; } return s; }

// Cellular noise: x = distance to the nearest cell centre, y = to the
// second nearest, z = the nearest cell's id hash (strange-matter facets).
vec3 cells(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	float d1 = 8.0, d2 = 8.0, id = 0.0;
	for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 o = vec3(h(i + g), h(i + g + 17.1), h(i + g + 31.7));
		float d = length(g + o - f);
		if (d < d1) { d2 = d1; d1 = d; id = h(i + g + 5.3); } else if (d < d2) { d2 = d; }
	}
	return vec3(d1, d2, id);
}

// Rogue planet: height of its frozen crust. Ridges where the ice was pushed
// up, basins between them, craters of three sizes; `fine` 0..1 adds the small
// ones a ship sees from close by.
// The nearest and second nearest pit of the 8 cells round p (not 27: no pit
// reaches further than half a cell).
vec3 pits(vec3 p) {
	vec3 b = floor(p - 0.5);
	float d1 = 8.0, d2 = 8.0, id = 0.0;
	for (int k = 0; k < 8; k++) {
		vec3 c = b + vec3(float(k & 1), float((k >> 1) & 1), float(k >> 2));
		float d = length(c + vec3(h(c), h(c + 17.1), h(c + 31.7)) - p);
		if (d < d1) { d2 = d1; d1 = d; id = h(c + 5.3); } else if (d < d2) { d2 = d; }
	}
	return vec3(d1, d2, id);
}
float crater(vec3 p) {
	vec3 c = pits(p);
	float r = c.x / (0.16 + 0.2 * c.z);
	float own = smoothstep(0.0, 0.18, c.y - c.x);   // a neighbour's rim never cuts it off
	return (smoothstep(1.05, 0.55, r) * -0.7 + exp(-pow((r - 1.05) * 3.5, 2.0)) * 0.4) * own;
}
float crust(vec3 p, float fine) {
	float w = n3(p * 1.7 + 4.0);
	float ridge = 1.0 - abs(2.0 * n3(p * 2.6 + w * 1.8) - 1.0);
	ridge = ridge * ridge * (3.0 - 2.0 * ridge);
	float e = fbm(p * 2.0) * 0.55 + ridge * 0.22;
	e += crater(p * 2.2) * 0.16 + crater(p * 6.0 + 9.0) * 0.06;
	if (fine > 0.01) e += fine * ((1.0 - abs(2.0 * n3(p * 24.0 + w * 3.0) - 1.0)) * 0.035 + crater(p * 22.0 + 3.0) * 0.022 + n3(p * 90.0) * 0.008);
	return e;
}

// Three numbers from one, without a sine.
vec3 h33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}
float h13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}
// n3() with that number: half the price, for the worlds bases stand on.
float n3q(vec3 p) {
	vec3 i = floor(p); vec3 f = p - i; f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h13(i), h13(i + vec3(1,0,0)), f.x), mix(h13(i + vec3(0,1,0)), h13(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h13(i + vec3(0,0,1)), h13(i + vec3(1,0,1)), f.x), mix(h13(i + vec3(0,1,1)), h13(i + vec3(1,1,1)), f.x), f.y), f.z);
}
// How much is left of a slope of waves this many to the unit, seen over st.
float melt(float waves) { float x = 1.57 * waves; return x > 3.14 ? 0.0 : (x < 0.01 ? 1.0 : sin(x) / x); }
// Value noise and its slope.
vec4 n3_slope(vec3 p) {
	vec3 i = floor(p); vec3 f = p - i;
	vec3 u = f * f * (3.0 - 2.0 * f), du = 6.0 * f * (1.0 - f);
	float a = h13(i), b = h13(i + vec3(1,0,0)), c = h13(i + vec3(0,1,0)), d = h13(i + vec3(1,1,0));
	float e = h13(i + vec3(0,0,1)), g = h13(i + vec3(1,0,1)), k = h13(i + vec3(0,1,1)), l = h13(i + vec3(1,1,1));
	float x00 = mix(a, b, u.x), x10 = mix(c, d, u.x), x01 = mix(e, g, u.x), x11 = mix(k, l, u.x);
	float y0 = mix(x00, x10, u.y), y1 = mix(x01, x11, u.y);
	float dx = mix(mix(b - a, d - c, u.y), mix(g - e, l - k, u.y), u.z);
	return vec4(mix(y0, y1, u.z), dx * du.x, mix(x10 - x00, x11 - x01, u.z) * du.y, (y1 - y0) * du.z);
}
// A layer of pits like crater(), so many to the unit, with its slope.
vec4 pit_slope(vec3 at, float many, float shift, float st) {
	float m = melt(many * 2.8 * st);
	if (m < 0.04) return vec4(0.0);
	vec3 p = at * many + shift;
	vec3 b = floor(p - 0.5);
	float d1 = 64.0, d2 = 64.0;
	vec3 v1 = vec3(1.0), v2 = vec3(1.0), who = vec3(0.0);
	for (int k = 0; k < 8; k++) {
		vec3 c = b + vec3(float(k & 1), float((k >> 1) & 1), float(k >> 2));
		vec3 j = h33(c + 60.0);
		vec3 v = p - c - j;
		float d = dot(v, v);
		if (d < d1) { d2 = d1; v2 = v1; d1 = d; v1 = v; who = j; } else if (d < d2) { d2 = d; v2 = v; }
	}
	d1 = max(sqrt(d1), 0.0001); d2 = max(sqrt(d2), 0.0001);
	float size = 0.16 + 0.2 * fract(dot(who, vec3(17.3, 31.7, 11.9)));
	float r = d1 / size;
	if (r > 2.2) return vec4(0.0);
	float t = clamp((1.05 - r) * 2.0, 0.0, 1.0), z = (r - 1.05) * 3.5;
	float rim = exp(-z * z) * 0.4;
	float v = t * t * (3.0 - 2.0 * t) * -0.7 + rim;
	float dv = 6.0 * t * (1.0 - t) * 1.4 - 7.0 * z * rim;
	float g = clamp((d2 - d1) / 0.18, 0.0, 1.0);   // a neighbour's rim never cuts it off
	float own = g * g * (3.0 - 2.0 * g);
	vec3 slope = v1 / d1 * dv / size * own + (v2 / d2 - v1 / d1) * v * 6.0 * g * (1.0 - g) / 0.18;
	return vec4(v * own, slope * many * m);
}

// Ice moon: long cracks that run round it in great arcs, like on Europa.
// p: a point of the unit ball. Gives 0..1, 1 = in the crack.
// px: size of a pixel there; no crack gets thinner than that, or it breaks into dots.
// Then, in yzw, which way and how steeply it deepens.
vec4 arcs(vec3 p, float wide, float px) {
	// Bent widely, jagged finely, and never the same width for long.
	vec3 w = p + (vec3(n3q(p * 3.0 + seed), n3q(p * 3.0 + 9.0 + seed), n3q(p * 3.0 + 19.0)) - 0.5) * 0.16;
	float jag = n3q(p * 13.0 + seed);
	w += (jag - 0.5) * 0.035;
	if (px < 0.003) w += (n3q(p * 47.0) - 0.5) * 0.014;   // from close by the ice is broken, not cut
	float near = smoothstep(wide * 1.2, wide * 0.4, px);
	float reach = wide * 6.0 + px * 2.0;
	vec4 c = vec4(0.0);
	for (int i = 0; i < 11; i++) {
		vec3 d = crack_at[i].xyz;
		float x = dot(w, d) - crack_at[i].w;
		if (abs(x) > reach) continue;
		float wd = wide * (0.35 + 0.65 * fract(crack_at[i].w * 37.0)) * (0.5 + jag);
		float faint = min(1.0, wd / max(px * 0.8, 0.00001));
		wd = max(wd, px * 0.8);
		float ends = smoothstep(0.35, 0.5, n3q(p * 1.6 + float(i) * 3.1 + seed));   // none runs all the way round
		float t = clamp((wd - abs(x)) / (wd * 0.7), 0.0, 1.0);
		float left = ends * (0.35 + 0.65 * faint);
		float crack = max(t * t * (3.0 - 2.0 * t), 0.55 * near * smoothstep(wd * 0.6, 0.0, abs(x - wide * 2.6 * (jag + 0.4)))) * left;   // a finer one runs beside it
		if (crack > c.x) c = vec4(crack, d * (-sign(x) * 6.0 * t * (1.0 - t) / (wd * 0.7) * left));
	}
	return c;
}

// Moon: low hills and pits, no pushed-up ridges like the rogue planet. Some
// ground is old and full of pits, some was smoothed over; ice has cracks
// instead of most pits, sulphur has flows and few pits.
// Gives the height (x) and its slope (yzw) in one go: worked out four times to
// find the slope, a moon cost three times a rocky world. st: what is smaller
// than this melts together.
vec4 regolith(vec3 p, float fine, float st) {
	float old = smoothstep(0.38, 0.62, n3q(p * 1.1 + 21.0));
	float many = sort == 0 ? 0.25 + 0.75 * old : (sort == 1 ? 0.35 * old : 0.2 * old);
	vec4 e = vec4(0.0);
	float a = 0.5 * (sort == 1 ? 0.16 : 0.3);
	float f = 2.0;
	vec3 q = p * 2.0;
	for (int i = 0; i < 6; i++) {
		float m = melt(f * st);
		vec4 n = n3_slope(q);
		e += vec4(n.x, n.yzw * f * m) * a;
		q = q * 2.02 + 7.3; f *= 2.02; a *= 0.5;
		if (m < 0.05 || (plain_relief && i == 3)) break;
	}
	e += pit_slope(p, 1.3, 0.0, st) * 0.2 * (sort == 0 ? 1.0 : 0.45);
	if (many > 0.01) {
		e += pit_slope(p, 3.4, 5.0, st) * many * 0.1 + pit_slope(p, 9.0, 9.0, st) * many * 0.035;
		if (fine > 0.01) e += pit_slope(p, 23.0, 3.0, st) * 0.014 * fine * many;
		if (fine > 0.01 && !plain_relief) e += pit_slope(p, 58.0, 1.0, st) * 0.005 * fine * many;
	}
	if (fine > 0.01) {
		vec4 n = n3_slope(p * 60.0);
		e += vec4(n.x, n.yzw * 60.0 * melt(60.0 * st)) * 0.006 * fine;
		if (!plain_relief) {
			n = n3_slope(p * 150.0);
			e += vec4(n.x, n.yzw * 150.0 * melt(150.0 * st)) * 0.0025 * fine;
		}
	}
	return e;
}

// Rocky world: height of its land above the plain. Chains of mountains, hills
// between them, and small ground a ship sees from close by.
const mat3 TURN = mat3(vec3(0.0, 0.8, 0.6), vec3(-0.8, 0.36, -0.48), vec3(-0.6, -0.48, 0.64));   // each size lies its own way: no grid shows
float ridge(float n) { float r = 1.0 - abs(2.0 * n - 1.0); return r * r * (3.0 - 2.0 * r); }
float hills(vec3 q, float fine) {
	float where = smoothstep(0.35, 0.7, n3(q * 1.3 + 11.0));   // chains here, plains there
	vec3 a = TURN * q * 2.9;
	a += (vec3(n3(a * 1.6), n3(a * 1.6 + 5.0), n3(a * 1.6 + 9.0)) - 0.5) * 0.3;
	vec3 b = TURN * a * 2.1;
	vec3 c = TURN * b * 2.2;
	float e = ridge(n3(a)) * 0.13 * where + ridge(n3(b)) * (0.03 + 0.05 * where) + n3(c) * (0.02 + 0.035 * where);
	vec3 d = TURN * c * 2.3;
	e += n3(d) * (0.003 + 0.013 * where);
	if (fine > 0.01) e += fine * (n3(TURN * d * 2.2) * (0.002 + 0.005 * where) + n3(d * 5.3) * 0.0007);
	return e;
}

void vertex() { on = kind == 7 ? VERTEX / unit : normalize(VERTEX); up = NORMAL; lie = COLOR.rg; wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); away = length((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - CAMERA_POSITION_WORLD) / max(length(MODEL_MATRIX[0].xyz) * unit, 0.001); }

void fragment() {
	float t = TIME * spin;
	vec3 p = on;
	// slow rotation about Y
	float cs = cos(t), sn = sin(t);
	p = vec3(p.x * cs - p.z * sn, p.y, p.x * sn + p.z * cs);
	vec3 sp = p * 2.2 + seed;
	vec3 alb;
	vec3 emit = vec3(0.0);
	vec3 bump = vec3(0.0);
	float rough = 0.9;
	if (kind == 0) {
		// Bands slide past each other (each latitude turns at its own rate)
		// and the turbulence between them churns as it goes.
		float zone = sin(on.y * 9.0 + seed);
		float da = TIME * (0.012 + 0.01 * zone);
		vec3 q = vec3(p.x * cos(da) - p.z * sin(da), p.y, p.x * sin(da) + p.z * cos(da));
		sp = q * 2.2 + seed;
		float warp = fbm(sp * 1.5 + vec3(0.0, 0.0, TIME * 0.015)) * 2.4 + fbm(sp * 5.0 - vec3(TIME * 0.04, 0.0, 0.0)) * 0.5;
		float lat = p.y * 7.0 + warp;
		float bands = 0.5 + 0.5 * sin(lat * 3.1) * 0.7 + 0.3 * sin(lat * 7.3 + 1.0);
		alb = mix(col_b, col_a, clamp(bands, 0.0, 1.0));
		alb = mix(alb, col_c, smoothstep(0.6, 0.9, fbm(sp * 4.0 + vec3(0, lat, 0))) * 0.35);
		// a great storm
		vec3 sc = normalize(vec3(0.7, -0.25, 0.65));
		float sd = length(p - sc);
		// The storm turns on itself.
		vec3 sl = p - sc;
		float sa = TIME * 0.25 * smoothstep(0.25, 0.0, sd);
		vec3 sw = sc + vec3(sl.x * cos(sa) - sl.z * sin(sa), sl.y, sl.x * sin(sa) + sl.z * cos(sa));
		float storm = smoothstep(0.22, 0.0, sd + (fbm(sw * 13.2 + seed) - 0.5) * 0.08);
		alb = mix(alb, col_c * 1.3 + vec3(0.12, 0.05, 0.0), storm * 0.8);
		rough = 0.7;
	} else if (kind == 1) {
		float land = fbm(sp * 1.3);
		float sea = smoothstep(0.47, 0.5, land);
		float detail = fbm(sp * 7.0);
		vec3 ground = mix(col_b, col_a, detail);
		ground = mix(ground, vec3(0.75, 0.72, 0.68), smoothstep(0.62, 0.7, land) * 0.6);   // highlands
		// Shallow water shows the ground below it.
		vec3 water = mix(col_c * 0.6, col_c * 0.75 + col_a * 0.16, smoothstep(0.425, 0.47, land));
		alb = mix(water, ground, sea);
		// Mountains: the light finds their slopes (it replaces lines of equal
		// height that lay over all land like a drawing).
		if (sea > 0.01) {
			vec3 wx = dFdx(sp), wy = dFdy(sp);
			float px = max(length(wx), length(wy));   // what is smaller than a pixel only shimmers
			float fine = (1.0 - smoothstep(0.7, 2.5, away)) * (1.0 - smoothstep(0.006, 0.02, px));
			// Low: one chain of mountains over ground that is known already, so
			// this land costs no more than the old one without relief.
			float e = plain_relief ? ridge(n3(TURN * sp * 5.6)) * 0.065 * smoothstep(0.5, 0.6, land) + (detail - 0.3) * 0.05 : hills(sp, fine);
			vec3 grad;
			if (plain_relief) {
				vec3 r1 = cross(wy, p), r2 = cross(p, wx);
				float det = dot(wx, r1);
				grad = (dFdx(e) * r1 + dFdy(e) * r2) / (abs(det) < 1e-9 ? 1e-9 : det);
				grad *= min(1.0, 3.0 / max(length(grad), 0.001));
			} else {
				float st = max(mix(0.004, 0.02, smoothstep(0.3, 3.0, away)), px);
				grad = (vec3(hills(sp + vec3(st, 0, 0), fine), hills(sp + vec3(0, st, 0), fine), hills(sp + vec3(0, 0, st), fine)) - e) / st;
			}
			grad -= p * dot(grad, p);
			if (site_dir.w > 0.0) grad *= 1.0 - smoothstep(site_dir.w * 1.12, site_dir.w * 0.94, length(p - site_dir.xyz));   // levelled for a base
			bump = normalize(p - grad * mix(0.6, 0.38, smoothstep(2.0, 9.0, away)) * sea);   // calmer from afar, or a dry world looks like crumpled paper
			bump = vec3(bump.x * cs + bump.z * sn, bump.y, -bump.x * sn + bump.z * cs);
			alb = mix(alb, mix(vec3(0.62, 0.59, 0.55), alb, 0.35), smoothstep(0.13, 0.22, e) * 0.8 * sea);   // bare rock on the heights
			alb *= mix(1.0, 0.88 + 1.1 * e, sea);
		}
		// polar caps
		alb = mix(alb, vec3(0.85, 0.88, 0.9), smoothstep(0.78, 0.86, abs(p.y) + (detail - 0.5) * 0.1));
		rough = mix(0.35, 0.95, sea);
		// Weather: cloud bands drift faster than the ground turns and
		// keep changing shape.
		float ca = TIME * 0.02;
		vec3 cq = vec3(p.x * cos(ca) - p.z * sin(ca), p.y, p.x * sin(ca) + p.z * cos(ca));
		float cl = fbm(cq * 3.0 + vec3(0.0, TIME * 0.01, seed) + fbm(cq * 6.0 + TIME * 0.03) * 0.8);
		float cloud = smoothstep(0.52, 0.72, cl);
		alb = mix(alb, vec3(0.88, 0.9, 0.92), cloud * 0.85);
		rough = mix(rough, 0.95, cloud);
		if (dot(bump, bump) > 0.5) bump = normalize(mix(bump, on, max(cloud * 0.95, 0.75 * smoothstep(0.78, 0.86, abs(p.y)))));   // cloud hides the slopes, snow fills them
		// Open water shimmers.
		if (sea < 1.0) alb *= 1.0 + (1.0 - sea) * (n3(sp * 40.0 + TIME * 0.4) - 0.5) * 0.12;
	} else if (kind == 2) {
		float f = fbm(sp * 2.5);
		float cracks = smoothstep(0.03, 0.0, abs(n3(sp * 6.0) - 0.5)) * 0.6;
		alb = mix(col_a, col_b, f) * (1.0 - cracks * 0.5);
		alb = mix(alb, col_c, cracks);
		rough = 0.5;
	} else if (kind == 4) {
		// Strange matter (G 19:03: "way too normal, full redo"): no rock, no
		// air. A dense crystal of quark matter: dark mirror facets, each
		// tilted its own way, seams where the conversion still crawls,
		// glowing pale and creeping.
		vec3 c = cells(sp * 3.2);
		float seam = smoothstep(0.07, 0.0, c.y - c.x);
		vec3 c2 = cells(sp * 9.0 + 3.0);
		float fine = smoothstep(0.05, 0.0, c2.y - c2.x);
		float creep = 0.5 + 0.5 * sin(TIME * 0.9 + c.z * 30.0 + fbm(sp * 4.0) * 6.0);
		alb = mix(col_b * 0.25, col_a * 0.55, c.z) * (1.0 - fine * 0.3);
		rough = 0.08 + 0.2 * c.z;
		emit = col_c * (seam * (0.5 + 1.1 * creep) + fine * 0.25 * creep);
	} else if (kind == 5) {
		// Dark rock under frost. The slope decides: frost lies on the flats.
		float fine = 1.0 - smoothstep(0.7, 2.5, away);
		vec3 q = sp;
		float e = crust(q, fine);
		float st = mix(0.004, 0.03, smoothstep(0.3, 3.0, away));
		vec3 grad = vec3(crust(q + vec3(st, 0, 0), fine), crust(q + vec3(0, st, 0), fine), crust(q + vec3(0, 0, st), fine)) - e;
		grad /= st;
		grad -= p * dot(grad, p);
		bump = normalize(p - grad * 0.55);
		// back from the turned surface to the world
		bump = vec3(bump.x * cs + bump.z * sn, bump.y, -bump.x * sn + bump.z * cs);
		float steep = length(grad);
		float frost = smoothstep(0.42, 0.62, e + (n3(q * 9.0) - 0.5) * 0.12) * (1.0 - smoothstep(0.7, 1.5, steep));
		alb = mix(col_b * (0.7 + 0.6 * n3(q * 13.0)), col_a, frost * 0.85);
		// Its own last heat: a few long cracks deep in the basins.
		float vein = abs(n3(q * 3.1 + 60.0 + n3(q * 7.0) * 0.5) - 0.5);
		float where = smoothstep(0.62, 0.72, n3(q * 1.3 + 90.0)) * smoothstep(0.5, 0.36, e);
		emit = col_c * where * (smoothstep(0.012, 0.0, vein) * 0.9 + smoothstep(0.06, 0.0, vein) * 0.12);
		rough = 0.8;
	} else if (kind >= 6) {
		// A bare moon: grey dust, pits of every size, dark old plains. No sea,
		// no cloud, no air: it reads as the small body it is.
		float fine = 1.0 - smoothstep(0.7, 2.5, away);
		vec3 q = sp;
		vec3 wx = dFdx(q), wy = dFdy(q);
		float px = max(length(wx), length(wy));   // what is smaller than a pixel only shimmers
		fine *= 1.0 - smoothstep(0.008, 0.025, px);
		float st = mix(0.004, 0.03, smoothstep(0.3, 3.0, away));
		vec4 ground = regolith(q, fine, max(st, px));
		float e = ground.x;
		vec3 grad = ground.yzw;
		vec4 crack = sort == 1 ? arcs(p, 0.007, px / 2.2) : vec4(0.0);
		grad -= crack.yzw / 2.2 * 0.006 * fine;
		float flat_ground = site_dir.w > 0.0 ? smoothstep(site_dir.w * 1.12, site_dir.w * 0.94, length(p - site_dir.xyz)) : 0.0;
		grad *= 1.0 - 0.9 * flat_ground;
		grad *= 1.0 - 0.85 * smoothstep(0.03, 0.1, px);
		vec3 out_ = kind == 7 ? normalize(up) : p;
		if (kind == 7) grad *= 1.35 - 1.2 * smoothstep(0.35, 0.75, lie.x);   // dust lies smooth, rubble does not
		grad -= out_ * dot(grad, out_);
		bump = normalize(out_ - grad * 0.6);
		bump = vec3(bump.x * cs + bump.z * sn, bump.y, -bump.x * sn + bump.z * cs);
		float tone = 0.86 + 0.28 * n3q(q * 17.0);
		float plain = smoothstep(0.47, 0.6, n3q(q * 0.9 + 30.0) * 0.5 + n3q(q * 1.8 + 67.0) * 0.27 + n3q(q * 3.7 + 11.0) * 0.23);
		alb = mix(col_a, col_b, plain) * tone;
		if (sort == 1) {   // fine dark cracks in the ice (broad brown ones looked like worms)
			alb = mix(alb, col_c, crack.x * 0.65);
		} else if (sort == 2) {   // dark vents with a stained apron each
			vec3 at = q * 1.6 + 40.0;
			vec3 b = floor(at - 0.5);
			float v = 9.0;   // the nearest vent (not every cell has one)
			for (int k = 0; k < 8; k++) {
				vec3 c = b + vec3(float(k & 1), float((k >> 1) & 1), float(k >> 2));
				vec3 j = h33(c + 60.0);
				if (fract(dot(j, vec3(17.3, 31.7, 11.9))) > 0.3) v = min(v, length(c + j - at));
			}
			// An apron stays under half a cell, or the grid cuts it off straight.
			float r = v + (n3q(q * 8.0) - 0.5) * 0.12;
			alb = mix(alb, col_c, smoothstep(0.43, 0.13, r) * 0.8);
			alb *= 1.0 - 0.75 * smoothstep(0.1, 0.05, r);
		} else {
			alb = mix(alb, col_c, smoothstep(0.55, 0.75, n3q(q * 3.0 + 70.0)) * 0.3);
			if (kind == 7) alb = mix(alb, col_c, smoothstep(0.35, 0.8, lie.x) * 0.4);
		}
		rough = 1.0;
	} else {
		float f = fbm(sp * 2.0);
		float fis = smoothstep(0.05, 0.0, abs(fbm(sp * 3.5) - 0.5));
		alb = mix(col_b * 0.5, col_a * 0.6, f);
		// Lava fissures pulse and crawl.
		float pulse = 0.75 + 0.25 * sin(TIME * 1.3 + fbm(sp * 5.0) * 12.0);
		fis = smoothstep(0.05, 0.0, abs(fbm(sp * 3.5 + vec3(TIME * 0.01)) - 0.5));
		emit = vec3(1.0, 0.35, 0.08) * fis * 1.4 * pulse;
	}
	if (site_dir.w > 0.0) alb = mix(alb, vec3(0.36, 0.37, 0.39), 0.55 * smoothstep(site_dir.w * 1.12, site_dir.w * 0.94, length(p - site_dir.xyz)));   // levelled ground: grey, paler than a dark world and darker than ice
	vec3 L = normalize(light_dir);
	float ndl = dot(normalize(wn), L);
	float day = smoothstep(-0.12, 0.35, ndl);
	// a sharp-ish glint on oceans / ice
	vec3 V = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float spec = pow(max(dot(reflect(-L, normalize(wn)), V), 0.0), 24.0) * (1.0 - rough) * day;
	vec3 night_glow = emit * (1.0 - day * 0.7);
	// Night side keeps its shape (QA r8: it was a flat disc): faint skyglow
	// that falls off toward the far side, and a soft dark limb.
	float mu = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float sky = 0.12 + 0.14 * smoothstep(-1.0, 0.2, ndl);
	float limb = mix(0.45, 1.0, pow(mu, 0.45));
	// Light from the surrounding sky catches the night-side edge softly
	// (wide, faint: never a thin bright ring).
	vec3 back = vec3(0.32, 0.3, 0.34) * pow(1.0 - mu, 2.2) * 0.35 * (1.0 - day);
	if (kind == 1 && dot(bump, bump) > 0.5) {
		float slope = dot(normalize((MODEL_MATRIX * vec4(bump, 0.0)).xyz), L) - ndl;   // towards the star or away from it
		day *= clamp(1.0 + slope * 1.25, 0.4, 1.4);
	}
	ALBEDO = (alb * (sky + 1.05 * day * lc_day) + spec * 0.5 * lc_day) * limb + back + night_glow;
	if (kind == 5) {
		// No sun: two faint lights from the sky, the wider the paler, so relief
		// reads all round and one side is plainly the brighter one.
		vec3 b = normalize((MODEL_MATRIX * vec4(bump, 0.0)).xyz);
		float key = max(dot(b, L), 0.0) * smoothstep(-0.3, 0.3, ndl);
		float other = max(dot(b, normalize(vec3(-L.x, 0.35, -L.z) + cross(L, vec3(0.0, 1.0, 0.0)) * 0.8)), 0.0);
		ALBEDO = alb * (vec3(0.17, 0.18, 0.2) + 0.7 * key + 0.5 * other * vec3(0.72, 0.84, 1.0)) * mix(0.7, 1.0, limb) + back * 0.8 + emit;
	}
	if (kind >= 6) {
		// Star on one side, a faint sky on the other: a hard edge of day.
		vec3 b = normalize((MODEL_MATRIX * vec4(bump, 0.0)).xyz);
		float sun = max(dot(b, L), 0.0) * smoothstep(-0.08, 0.1, ndl);
		float fill = 0.5 + 0.5 * dot(b, normalize(vec3(-L.x, 0.5, -L.z)));
		if (kind == 7) {
			vec3 ol = normalize(L * mat3(MODEL_MATRIX));
			for (int k = 0; k < 2; k++) {
				vec3 c = lumps[k].xyz - on;
				float ahead = dot(c, ol);
				if (ahead > 0.0) sun *= smoothstep(lumps[k].w * 0.93, lumps[k].w * 0.99, length(c - ol * ahead));
			}
			fill *= 0.35 + 0.65 * lie.y;
			// Dark rock on a dark sky: its night side shows by the sky's own light, most at the edge.
			float dim = 1.0 - clamp(sun * 3.0, 0.0, 1.0);
			fill *= 1.0 + 1.5 * dim;
			back = vec3(0.30, 0.31, 0.34) * pow(1.0 - mu, 2.5) * 0.30 * dim;
		}
		ALBEDO = alb * (1.15 * sun * lc_day + vec3(0.22, 0.25, 0.3) * (0.5 + 1.1 * fill)) * mix(0.8, 1.0, limb) + (kind == 7 ? back : vec3(0.0));
	}
}
