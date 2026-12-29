shader_type spatial;
// Protoplanetary rock ring, far part (vision r2): a deep field of separate
// boulders seen past the real ones. Drawn on a sphere round the camera at
// `start` (where BeltBoulders' real rocks end), so nothing nearer than that is
// painted: ships and real boulders in front stay in front. Each pixel marches
// its ray through the ring: boulders in cells (same sizes as BeltField's real
// ones, real density x `dens_k`), round with lumpy edges, lit by the star at
// the centre; dust between them thickens with depth until, kilometres in,
// nothing behind can be seen. Openings (arcs) hold no rock and no dust.
render_mode unshaded, cull_front, depth_draw_never, blend_mix, fog_disabled;

uniform vec3 ring_origin;         // the ring's centre (star) in world space
uniform float inner = 60000.0;
uniform float outer = 90000.0;
uniform float half_h = 20000.0;
uniform float start = 3000.0;     // m from the camera: real boulders end here
uniform float cell = 300.0;       // m, one candidate rock per cell
uniform float occ = 0.6;          // chance a cell holds a rock
uniform float r_min = 3.0;
uniform float r_max = 60.0;
uniform float dust_k = 0.0002;   // dust optical depth per m inside the ring
uniform int steps = 48;           // rock cells visited
uniform int dust_steps = 14;
uniform int fine = 1;            // 0 on Low: fewer noise taps
uniform float seed = 0.0;
uniform int arc_n = 0;
uniform float shift_max = 0.0;
uniform float free_r = 0.0;       // m from the middle: nearer than this no rock and no dust can be (RingField.free_of), 0: not known
uniform float haze_max = 0.36;    // the most a belt's far rubble covers
uniform float arc_soft = 0.02;    // rad, a belt's torn ends (BeltField.ARC_SOFT)
uniform float core_h = 0.2;       // of half_h: where a belt is thick (BeltField.CORE_H)
uniform float edge_k = 0.1;       // what is left of it at the limit (BeltField.EDGE_K)
uniform int body_n = 0;           // bright bodies seen through a belt
uniform vec4 body[6];             // centre from ring_origin, radius of the glare
uniform vec4 arc_data[8];         // start angle, length (rad), radial shift (m), its end's share of the width (0: no taper)
uniform float split = 0.0;        // 1 = a bank from rim to rim, no ring (BeltField.split_across)
uniform vec4 split_way;           // the way through (x, z), offset, bow
uniform float split_funnel = 0.7; // BeltField.SPLIT_FUNNEL
uniform vec4 split_gap;           // where along the bank it opens, half the gap, half the halves' depth, the opening's place on the way
uniform vec4 trio = vec4(0.0);    // an orange dwarf's three clusters (BeltField.trio_line): the first one's angle, how far out, radius (0 = none), half a band's width
uniform vec3 trio_dip = vec3(0.0); // how far out the middle of each band between them runs
uniform float loose = 0.0;        // 0 = rock ring (faces, dust that closes the view); 1 = asteroid belt (thins out to its edges, clumps, seen through)
uniform vec3 fill : source_color = vec3(0.0);   // starlight on the dark sides of a belt's rocks
uniform vec3 tint : source_color = vec3(0.5, 0.46, 0.41);
uniform vec3 dust_col : source_color = vec3(0.145, 0.13, 0.115);
uniform vec3 glow : source_color = vec3(0.0);   // the star's light in a thick ring's dust: where it stands, seen or not
uniform float px_rad = 0.0009;    // one pixel in radians (set per frame)

varying vec3 wdir;

void vertex() {
	wdir = (MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz;
}

float h1(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973) + seed);
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
vec3 h3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973) + seed);
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}
float vn3(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h1(i), h1(i + vec3(1, 0, 0)), f.x), mix(h1(i + vec3(0, 1, 0)), h1(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(h1(i + vec3(0, 0, 1)), h1(i + vec3(1, 0, 1)), f.x), mix(h1(i + vec3(0, 1, 1)), h1(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

// The flat clumps need only the four corners.
float vn2(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h1(vec3(i, 3.0)), h1(vec3(i + vec2(1, 0), 3.0)), f.x), mix(h1(vec3(i + vec2(0, 1), 3.0)), h1(vec3(i + 1.0, 3.0)), f.x), f.y);
}

// Rocks: the same test without the ragged top (cheap, per cell).
// Returns how much of the full rock density stands here (BeltField.keep_at).
// `to_end`: rad to the nearer end of the arc it is on.
float in_ring_fast(vec3 q, out float to_end) {
	to_end = 1e3;
	float rho = length(q.xz);
	if (abs(q.y) > half_h * (loose > 0.5 ? 0.985 : 0.93)) return 0.0;
	float k0 = 1.0;
	float post = 0.0;   // an arc's end stands full, like a gatepost
	if (split > 0.5) {
		float t = dot(q.xz, vec2(-split_way.y, split_way.x));
		float s = dot(q.xz, split_way.xy);
		rho = 0.5 * (inner + outer) + s - (split_way.z - split_way.w * t * t);
		float past = abs(t - split_gap.x) - split_gap.y - max(0.0, abs(s - split_gap.w) - split_gap.z) * split_funnel;
		k0 = smoothstep(0.0, 500.0, past);
		post = 1.0 - smoothstep(1500.0, 6000.0, past);
		to_end = max(past, 0.0) / 20000.0;
	} else if (arc_n > 0) {
		float a = atan(q.z, q.x);
		k0 = 0.0;
		for (int k = 0; k < 8; k++) {
			if (k >= arc_n) break;
			float into = mod(a - arc_data[k].x, 6.2831853);
			if (into <= arc_data[k].y) {
				rho -= arc_data[k].z;
				if (arc_data[k].w > 0.0) rho = 0.5 * (inner + outer) + (rho - 0.5 * (inner + outer)) / mix(1.0, arc_data[k].w, into / arc_data[k].y);   // BeltField.arc_wide
				to_end = min(into, arc_data[k].y - into);
				post = 1.0 - smoothstep(0.03, 0.12, min(into, arc_data[k].y - into));
				k0 = loose > 0.5 ? smoothstep(0.0, arc_soft, into) * smoothstep(0.0, arc_soft, arc_data[k].y - into) : 1.0;
				break;
			}
		}
	}
	if (trio.z > 0.0) {
		float on = mod(atan(q.z, q.x) - trio.x, 6.2831853) / 2.0943951;
		float part = fract(on);
		float off = min(part, 1.0 - part) * 2.0943951;
		float across = trio.y * sin(off);
		float dip = on < 1.0 ? trio_dip.x : on < 2.0 ? trio_dip.y : trio_dip.z;
		float line = mix(trio.y, dip, smoothstep(0.0, 1.0, off / 1.0471976));
		rho = 0.5 * (inner + outer) + (rho - line) * 0.5 * (outer - inner) / max(sqrt(max(0.0, trio.z * trio.z - across * across)), trio.w);
	}
	if (k0 <= 0.0 || rho < inner || rho > outer) return 0.0;
	if (loose < 0.5) return 1.0;
	float w = outer - inner;
	float u = (rho - inner) / w;
	float cl = vn2(q.xz / w * 1.4 + 3.0) * 0.7 + (fine > 0 ? vn2(q.xz / w * 5.0) : 0.5) * 0.3;
	// Thick round the plane, thin toward the top and bottom: a body with a shape.
	float yk = q.y / (half_h * core_h);
	k0 *= mix(edge_k, 1.0, exp(-yk * yk));
	return k0 * smoothstep(0.0, 0.25, u) * (1.0 - smoothstep(0.7, 1.0, u)) * max(post, mix(0.35, 1.0, smoothstep(0.3, 0.7, cl)));
}

// Round dots, one at most in each cell, big ones rare.
float specks(vec3 p) {
	vec3 i = floor(p);
	vec3 r = h3(i);
	float rad = mix(0.12, 0.42, r.x * r.x);
	vec3 off = p - i - mix(vec3(rad), vec3(1.0 - rad), h3(i + 17.0));
	return (1.0 - smoothstep(rad * 0.65, rad, length(off))) * (0.45 + 0.55 * r.y);
}

// A thick ring runs in lanes: long along it, some km wide and less high, bright
// dust and dark dust. Only their light differs: what they hide stays the same.
float lane_at(vec3 q) {
	float rho = length(q.xz);
	float a = atan(q.z, q.x);
	float n = vn3(vec3(rho / 5200.0, q.y / 2100.0, a * 5.0));
	// Where the angle wraps, both sides fade into each other: it stood there as an
	// upright edge straight before a ship coming from the west gate.
	float k = smoothstep(2.6, 3.1415927, abs(a));
	if (k > 0.0) n = mix(n, vn3(vec3(rho / 5200.0, q.y / 2100.0, (a - sign(a) * 6.2831853) * 5.0)), 0.5 * k);
	return mix(0.35, 1.65, smoothstep(0.28, 0.72, n));
}

// Ray against the ring's bounding slab + outer cylinder: [t0, t1] or none.
vec2 ring_span(vec3 o, vec3 d) {
	float a = dot(d.xz, d.xz);
	float b = dot(o.xz, d.xz);
	float ro = outer + shift_max;
	float c = dot(o.xz, o.xz) - ro * ro;
	float disc = b * b - a * c;
	if (disc < 0.0 || a < 1e-8) return vec2(1.0, -1.0);
	float s = sqrt(disc);
	vec2 tc = vec2(-b - s, -b + s) / a;
	vec2 ty = abs(d.y) < 1e-6 ? vec2(-1e9, 1e9) : vec2((-half_h - o.y) / d.y, (half_h - o.y) / d.y);
	if (ty.x > ty.y) ty = ty.yx;
	return vec2(max(tc.x, ty.x), min(tc.y, ty.y));
}

void fragment() {
	vec3 d = normalize(wdir);
	vec3 o = CAMERA_POSITION_WORLD - ring_origin;
	vec2 sp = ring_span(o, d);
	float t0 = max(sp.x, start);
	// 60 km of a rock ring, counted from where the ray meets it: counted from
	// the camera, a ring seen from outside was cut to a square patch. A belt's
	// thin haze ends 60 km from the camera, so it fades out with distance.
	float t1 = min(sp.y, (loose > 0.5 ? start : t0) + 60000.0);
	if (t1 <= t0 && trio.z <= 0.0) discard;
	// The empty middle, from `ea` to `eb` along the ray: nothing to look for there.
	float ea = 1e9;
	float eb = -1e9;
	{
		float a = dot(d.xz, d.xz);
		float b = dot(o.xz, d.xz);
		float disc = b * b - a * (dot(o.xz, o.xz) - free_r * free_r);
		if (free_r > 0.0 && disc > 0.0 && a > 1e-8) {
			ea = (-b - sqrt(disc)) / a;
			eb = (-b + sqrt(disc)) / a;
		}
	}
	if (ea <= t0 && eb >= t1) discard;
	// Rocks in front of a bright body drown in its glare, but for a few.
	float glare = 0.0;
	float face = 0.0;      // the body's own disc: no haze over it, all of it beside it
	for (int i = 0; i < 6; i++) {
		if (i >= body_n) break;
		vec3 to = body[i].xyz - o;
		float al = dot(to, d);
		if (al > 0.0) {
			float off = length(to - d * al) / body[i].w;
			glare = max(glare, 1.0 - smoothstep(0.45, 1.0, off));
			face = max(face, 1.0 - smoothstep(0.36, 0.42, off));
		}
	}
	// Dust along the ray (only where the ray is inside the ring): with a
	// clumped density, so the far wall reads as rubble lit unevenly.
	float tau = 0.0;
	float dlen = (t1 - t0) / float(dust_steps);
	float jit = loose > 0.5 ? 0.35 + 0.3 * h1(vec3(FRAGCOORD.xy, 1.0)) : h1(vec3(FRAGCOORD.xy, 1.0));
	vec3 dsum = vec3(0.0);
	float trans = 1.0;
	// Boulders: march cells front to back; the first hit ends the ray.
	vec3 p0 = o + d * t0;
	vec3 cpos = floor(p0 / cell);
	vec3 stp = sign(d);
	vec3 tdel = abs(cell / d);
	vec3 tmax = ((cpos + max(stp, 0.0)) * cell - p0) / d + t0;
	float hit_t = 1e9;
	vec3 hit_n = vec3(0.0);
	vec3 hit_c = vec3(0.0);
	float hit_id = 0.0;
	float skip;
	float cover = 0.0;     // sub-pixel rocks: their summed coverage
	// As many cells as it may visit reach no farther than this along the ray.
	int looks = ea <= t0 && eb >= t0 + float(steps + 3) * cell ? 0 : steps;
	for (int i = 0; i < 64; i++) {
		if (i >= looks) break;
		float tc = min(tmax.x, min(tmax.y, tmax.z));
		vec3 cc = (cpos + 0.5) * cell;
		float hv = tc > ea && tc < eb ? 1.0 : h1(cpos);
		if (hv < occ) {
			vec3 j = h3(cpos + 7.0);
			float r = mix(r_min, r_max, pow(fract(hv * 13.7 + j.x), 2.4));
			float in_c = loose > 0.5 ? r / cell : 0.15;   // anywhere its body fits the cell: no rows
			vec3 c = (cpos + in_c + (1.0 - 2.0 * in_c) * j) * cell;
			{
				// A squashed boulder (ellipsoid, own proportions): ray in its
				// unit-sphere space.
				vec3 sc = r * vec3(1.0, 0.55 + 0.45 * j.z, 0.65 + 0.35 * fract(j.y * 5.3));
				sc = j.x > 0.5 ? sc.zxy : sc.yzx;
				vec3 oc = (o - c) / sc;
				vec3 dl = d / sc;
				float a2 = dot(dl, dl);
				float b = dot(oc, dl);
				float h = b * b - a2 * (dot(oc, oc) - 1.0);
				float tn = -b / a2;
				float rad_px = r / max(tn, 1.0) / px_rad;
				// The density test last: most rays pass most rocks by.
				float kd = h > 0.0 && tn > t0 ? in_ring_fast(c, skip) : 0.0;
				if (kd > 0.0 && (loose < 0.5 || (fract(hv * 57.3 + j.y) < kd && (glare <= 0.0 || fract(hv * 91.7 + j.z) > glare * 0.995)))) {
					float th = (-b - sqrt(h)) / a2;
					if (rad_px > 1.2) {
						// Nearer than `start` stand the real rocks.
						if (th < hit_t && th > start) { hit_t = th; hit_n = normalize((oc + dl * th) / sc); hit_c = c; hit_id = j.y; }
					} else {
						cover += 0.35;   // a speck: a little of the pixel
					}
				}
			}
		}
		if (hit_t < tc) break;
		if (tc > t1) break;
		vec3 m = step(tmax.xyz, vec3(tc));
		cpos += m * stp;
		tmax += m * tdel;
	}
	// A rock still fading in just past `start` is part see-through: the haze
	// behind it must be there, or it is a black hole punched in the belt.
	bool fresh = hit_t < start + 700.0;
	float tend = fresh ? t1 : min(hit_t, t1);
	// Dust in front of the hit (or along the whole ray if none).
	for (int k = 0; k < 24; k++) {
		if (k >= dust_steps) break;
		// The last stretch counts only as far as the rock (no pepper on rocks
		// nearer than one step).
		float seg = t0 + float(k) * dlen;
		if (seg >= tend) break;
		float share = min((tend - seg) / dlen, 1.0);
		float tt = seg + jit * share * dlen;
		if (tt > ea && tt < eb) continue;
		vec3 q = o + d * tt;
		float to_end;
		float inr = in_ring_fast(q, to_end);
		if (inr <= 0.0) continue;
		float nz = loose > 0.5 && fine == 0 ? 0.5 : vn3(q / 2000.0);
		float clump = 0.45 + 1.1 * nz * (fine > 0 ? vn3(q / 650.0 + 5.0) : 0.6);
		// Thin at the faces, ragged: the ring has no painted skin.
		float rq = length(q.xz);
		float depth_in = min(min(rq - inner, outer - rq), half_h * 0.93 - abs(q.y)) + (nz - 0.5) * 1800.0;
		if (loose < 0.5) {
			// The sides of a way through are torn like the faces: long tongues of
			// dust, not a cut by a knife. The rocks still stand to the very end.
			float tongue = vn3(vec3(rq / 14000.0, q.y / 8000.0, to_end * 3.0)) * 5000.0 + vn3(vec3(rq / 5000.0, q.y / 1700.0, to_end * 9.0)) * 2500.0 - 1800.0;
			depth_in = min(depth_in, to_end * rq - tongue);
		}
		clump *= loose > 0.5 ? inr : smoothstep(0.0, 2500.0, depth_in);
		if (loose > 0.5) {
			// The haze of a tall belt thins out in torn wisps before its limit and
			// its ends. It used to stop at once and stood there like a pane of
			// glass. The rocks still reach the limit and show it.
			float torn = (vn3(q / (half_h * 0.35) + 9.0) - 0.5) * 0.7;
			clump *= 1.0 - smoothstep(0.15, 0.85, abs(q.y) / half_h + torn);
			clump *= smoothstep(0.02, 0.5, to_end + torn * 0.7);
		}
		float dt = dust_k * clump * dlen * share;
		// Lit dust from the star side, a little brighter still backlit.
		float lit = 0.85 + 0.3 * clamp(-dot(normalize(q), d), 0.0, 1.0);
		dsum += trans * (1.0 - exp(-dt)) * dust_col * lit * (fine > 0 ? (loose > 0.5 ? 0.7 + 0.6 * vn3(q / 260.0) : 0.8 + 0.4 * vn3(q / 300.0)) : 1.0) * (loose > 0.5 ? 1.0 : lane_at(q));
		trans *= exp(-dt);
	}
	if (loose > 0.5) {
		// Never a slab of fog, however long the look along the belt.
		float held = 1.0 - trans;
		float cap = haze_max * (1.0 - exp(-held * 2.2));
		dsum *= cap / max(held, 1e-3);
		// It lights the dark behind it, but never greys a star or a giant.
		dsum *= 1.0 - face;
		trans = 1.0 - cap * (1.0 - face);
	}
	// Each cluster of an orange dwarf is a heap of rubble from any distance: from
	// the gate you see where the three stand (the march above ends 60 km off).
	for (int k = 0; k < 3; k++) {
		if (trio.z <= 0.0) break;
		float ca = trio.x + float(k) * 2.0943951;
		vec3 sc = trio.z * vec3(1.0, 0.36, 1.0);
		vec3 oc = (o - vec3(cos(ca), 0.0, sin(ca)) * trio.y) / sc;
		vec3 dl = d / sc;
		float a2 = dot(dl, dl);
		float b = dot(oc, dl);
		float h = b * b - a2 * (dot(oc, oc) - 1.0);
		if (h <= 0.0) continue;
		float ta = max((-b - sqrt(h)) / a2, start);
		float tb = min((-b + sqrt(h)) / a2, hit_t);
		if (tb <= ta) continue;
		vec3 q = o + d * mix(ta, tb, 0.35);
		float lump = vn3(q / 5200.0 + 2.0) * 0.6 + vn3(q / 1700.0 + 4.0) * 0.4;
		float far_k = smoothstep(0.85, 1.5, length(oc));   // seen from outside; from within the real rocks do it
		// Its rim is ragged: lumps stand out of it.
		float deep = smoothstep(0.12, 0.5, clamp((tb - ta) / (2.0 * trio.z), 0.0, 1.0) + (lump - 0.5) * 0.5);
		// Its rocks, on the plane through its middle that faces you: round dots
		// some pixels wide, finer ones as you come near (two sizes, faded over).
		vec3 to_c = (o - vec3(cos(ca), 0.0, sin(ca)) * trio.y);
		vec3 pp = to_c - d * dot(to_c, d);
		float lod = log2(max(length(to_c) * px_rad * 9.0, 60.0));
		float s0 = exp2(floor(lod));
		float grain = mix(specks(pp / s0), specks(pp / (s0 * 2.0)), fract(lod));
		if (fine > 0) grain = max(grain, 0.6 * mix(specks(pp / (s0 * 0.5) + 31.0), specks(pp / s0 + 31.0), fract(lod)));
		grain *= far_k;
		float cov = deep * min(0.42 + 0.5 * lump, 0.85) * mix(0.25, 1.0, far_k) * (1.0 - face);
		dsum += trans * cov * vec3(0.40, 0.375, 0.335) * (0.22 + 0.6 * lump + 1.5 * grain);
		trans *= 1.0 - cov;
	}
	vec3 shine = vec3(0.0);
	if (loose < 0.5) {
		// The star shines through as a soft glow, a wide one and a small bright
		// one, so an arrival knows where the middle is. No less dust for it.
		float mu = max(dot(normalize(-o), d), 0.0);
		float m8 = mu * mu * mu * mu; m8 *= m8;
		float m64 = m8 * m8; m64 *= m64; m64 *= m64;
		shine = glow * (0.22 * m8 + 0.5 * m64 * m64);
		dsum += shine * (1.0 - trans) * dsum / max(dot(dsum, vec3(0.333)), 1e-3);
	}
	// Specks (rocks too small to draw) dim what is behind them.
	float spk = min(cover, 0.6);
	vec3 col = dsum;
	float alpha = 1.0 - trans;
	if (hit_t < 1e8) {
		// Round-edged boulder: lumpy normal, lit by the star at the centre;
		// never black (dust scatter), never lighter than the lit face rule.
		vec3 q = o + d * hit_t;
		// Gentle facets (big lumps only; no fizz at a few pixels).
		vec3 nb = normalize(hit_n + 0.38 * (vec3(vn3(q / 14.0 + hit_id * 40.0), vn3(q / 14.0 + 11.0), vn3(q / 14.0 + 23.0)) - 0.5));
		vec3 L = normalize(-hit_c);
		float dif = max(dot(nb, L), 0.0);
		float tone = loose > 0.5 ? 0.65 + 0.5 * hit_id * hit_id : 0.55 + 0.65 * hit_id * hit_id;   // mostly darker stones, a few pale ones
		// Backlit (outer side): the dust round it lights its face a little and
		// a thin rim catches the star, so it is a rock, not a hole.
		float rim = pow(1.0 - max(dot(nb, -d), 0.0), 3.0) * max(dot(d, L), 0.0);
		// Bodies, not pebbles: the limb turns away (rounded), and a side light
		// from the disc's dust gives even star-facing rocks a shaded side.
		float limb = mix(0.45, 1.0, pow(max(dot(nb, -d), 0.0), 0.6));
		float side = 0.75 + 0.25 * dot(nb, normalize(cross(L, vec3(0.0, 1.0, 0.0)) + vec3(0.0, 0.6, 0.0)));
		dif *= side;
		vec3 rock = tint * tone * (0.1 + 0.75 * dif) * limb + (loose > 0.5 ? vec3(0.073) : dust_col) * (0.55 + 0.3 * tone) + tint * rim * 0.3 + fill * tone * limb * side * 1.35;
		// Near rocks stand out from the rubble behind them, far ones are part of it.
		if (loose > 0.5) rock *= mix(2.0, 0.9, smoothstep(3500.0, 9000.0, hit_t)) * mix(1.0, 0.28, smoothstep(0.0, 0.7, dif));   // marks and amber words keep 3:1 on the lightest of them
		if (loose > 0.5) rock /= 1.0 + dot(rock, vec3(0.2126, 0.7152, 0.0722)) / 1.0;   // the palest one still carries an amber word
		// Fade in past `start` (dust takes it in, no pop at the seam).
		float fin = smoothstep(start, start + 700.0, hit_t);
		col = fresh ? rock : dsum + trans * rock;
		if (loose > 0.5) {
			// Near ones stand out, far ones sink into the haze and get finer.
			float rp = 60.0 * (0.3 + 0.7 * hit_id) / hit_t / px_rad;
			fin *= mix(0.75, 1.0, clamp(rp / 4.0, 0.0, 1.0)) * mix(1.0, 0.75, smoothstep(5000.0, 25000.0, hit_t));
		}
		// Lit dust stands between: a boulder kilometres off is a soft shape in
		// the haze, only those just past the real ones are dark and sharp.
		if (loose < 0.5) col = mix(col, dust_col * lane_at(q) + shine * dust_col / dot(dust_col, vec3(0.333)), 0.85 * (1.0 - exp(-(hit_t - start) / 6000.0)));
		alpha = mix(1.0 - trans, 1.0, fin);
		col = mix(dsum, col, fin);
	} else {
		col += trans * spk * ((loose > 0.5 ? vec3(0.073) : dust_col) * 0.6 + fill * 0.8);
		alpha = 1.0 - trans * (1.0 - spk);
	}
	if (alpha < 0.004) discard;
	ALBEDO = col / max(alpha, 1e-3);
	ALPHA = alpha;
}
