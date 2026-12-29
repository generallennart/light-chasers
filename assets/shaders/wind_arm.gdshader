shader_type spatial;
// The dust arm of two colliding winds (scripts/galaxy/wind_pair.gd): a bank of
// dust standing to the plane limit, wound outward round both stars, with clear
// lanes between its turns. Shape = WindArm.arm_at (what you see is what slows
// you): the dust is solid out to the arm's edge and frays only past it. Each
// pixel marches its ray; empty lanes are skipped in one stride. Hollow like the
// cone it comes from: its two faces are thicker than its middle. Lit by the
// stars: hot and bright near them, darker and torn far out, and always
// brighter on the side that faces them.
render_mode unshaded, cull_front, depth_draw_never, blend_mix, fog_disabled;

uniform float arm_r0 = 38000.0;
uniform float arm_r1 = 138000.0;
uniform float arm_step = 40000.0;
uniform float arm_w0 = 2200.0;
uniform float arm_w1 = 8000.0;
uniform float arm_half_h = 15000.0;
uniform float arm_a2 = 0.0;
uniform float arm_ring = 0.0;     // > 0: a closed ring with its middle here (WindArm.make_ring)
uniform vec2 arm_arc = vec2(0.0);   // > 0: of the ring only a crescent (AshFront): its middle's angle, half its width (rad)
uniform float arm_roll = 0.0;     // m its pattern has rolled back over the crescent's crest (AshFront)
uniform float arm_gas = 0.0;     // 1: glowing gas (WindArm "gas"), its pattern turns with the arm
uniform float arm_n = 1.0;       // arms that wind side by side
uniform float arm_thin = 1.0;     // their thickness now (WindArm.swell); 0: gone, the band stays
uniform vec2 arm_band = vec2(0.0);   // a closed ring round the arms: middle, half width
uniform float clear_fall = 2.2;   // how close round a star the bank thins
uniform vec2 clear_wide = vec2(0.62, 1.0);   // ... how far, and out to how many of its radii fully
uniform float turns = 0.0;        // the pair's turns since the match began
uniform int hole_n = 0;
uniform vec4 holes[6];           // x, z, half width, length toward the centre
uniform vec4 stars[2];           // the pair: place, radius
uniform vec3 hot : source_color = vec3(1.0, 0.66, 0.34);
uniform vec3 cold : source_color = vec3(0.70, 0.42, 0.26);
uniform float thick = 0.00042;   // optical depth per metre of full dust
uniform int steps = 44;
uniform float stride = 1.0;       // longer steps: half the price on Low (WindPair)
uniform vec3 close = vec3(0.0, 1.0, 1.0);   // the gas from near by: from here, to here (m from its middle), this dark (ships show before it)
uniform float full = 0.97;        // this thick, what lies behind no longer shows
uniform int fine = 1;
uniform bool whole = false;       // for measuring: every sample in full, also what holds no dust
uniform float inside_k = 0.0;    // NebulaFog: the camera is inside the dust
uniform float inside_cap = 0.7;
uniform float inside_alpha = 1.0;
uniform float near_from = 900.0;
uniform float near_to = 5000.0;
uniform sampler3D noise_tex : repeat_enable, filter_linear;

const float TAU_ = 6.2831853;
const float FRAY = 1.12;          // the frayed edge ends here (half thicknesses)
const float VEIL = 0.42;         // glowing gas: how far its thin veil hangs out past the bank (half heights)
const float BULGE = 2600.0;      // and its billows (m)
const float TOP = 0.84;          // the highest crests (half heights); ships are turned back at 0.8

varying vec3 wpos;
varying vec3 origin;
void vertex() {
	origin = MODEL_MATRIX[3].xyz;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// The far side of the arm can lie past the camera's far plane: slide such a
	// vertex along its own ray to just inside it (the march uses the ray only).
	float pa = PROJECTION_MATRIX[2][2];
	float pb = PROJECTION_MATRIX[3][2];
	float zfar = max(abs(pb / (pa + 1.0)), abs(pb / (pa - 1.0)));
	vec3 vv = (VIEW_MATRIX * vec4(wpos, 1.0)).xyz;
	float lim = zfar * 0.97;
	if (-vv.z > lim) vv *= lim / -vv.z;
	POSITION = PROJECTION_MATRIX * vec4(vv, 1.0);
}

vec4 tn(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return texture(noise_tex, (i + f + 0.5) * (1.0 / 32.0));
}

// x: signed distance from the arm's middle (m), y: half thickness, z: middle's
// distance from the centre. WindArm.arm_at's formula.
vec3 arm(vec2 q) {
	float rho = length(q);
	float st = arm_step / arm_n;
	float u = (rho - arm_r0) / st - fract((arm_a2 - atan(q.y, q.x)) / TAU_ * arm_n);
	float n = max(floor(u + 0.5), -1.0);   // -1: the torn beginning, just ahead of the star
	float d = arm_ring > 0.0 ? rho - arm_ring : (u - n) * st;
	float rc = rho - d;
	vec3 s = vec3(d, mix(arm_w0, arm_w1, clamp((rc - arm_r0) / (arm_r1 - arm_r0), 0.0, 1.0)), rc);
	s.y *= arm_thin;
	if (arm_arc.y > 0.0) {
		float off = abs(mod(atan(q.y, q.x) - arm_arc.x + 0.5 * TAU_, TAU_) - 0.5 * TAU_);
		s.y *= sqrt(max(1.0 - off * off / (arm_arc.y * arm_arc.y), 0.0));
		s.x = (s.x < 0.0 ? -1.0 : 1.0) * max(abs(s.x), rho * sin(clamp(off - arm_arc.y * 0.97, 0.0, 0.25 * TAU_)));   // past its ends: never farther than it is, or a ray strides over it
		s.y = max(s.y, 1.0);
	}
	if (arm_band.x > 0.0) {
		vec3 b = vec3(rho - arm_band.x, arm_band.y, arm_r1);
		if (arm_thin < 0.02 || rc > arm_r1 || rc < arm_r0 - 6000.0 || abs(b.x) - b.y < abs(s.x) - s.y) return b;
	}
	return s;
}

// How far the crests rise over the solid part: nothing where an arm begins, all
// of it farther out. A closed ring has no beginning: it had stood there with a
// top as flat as a table.
float crests(float rc) {
	return arm_ring > 0.0 ? 1.0 : smoothstep(-2000.0, 9000.0, rc - arm_r0);
}

void fragment() {
	vec3 o = CAMERA_POSITION_WORLD - origin;
	vec3 d = normalize(wpos - CAMERA_POSITION_WORLD);
	// Slab and outer cylinder.
	float top = arm_half_h * TOP;
	if (arm_thin < 0.02 && arm_band.x <= 0.0) discard;
	float veil_w = arm_gas * VEIL * arm_half_h;
	float ro = max(arm_r1 + arm_w1 * max(arm_thin, 1.0) * FRAY, arm_band.x + arm_band.y * FRAY) + BULGE + veil_w;
	float a = dot(d.xz, d.xz);
	float b = dot(o.xz, d.xz);
	float disc = b * b - a * (dot(o.xz, o.xz) - ro * ro);
	if (disc < 0.0 || a < 1e-7) discard;
	disc = sqrt(disc);
	vec2 tc = vec2(-b - disc, -b + disc) / a;
	vec2 ty = abs(d.y) < 1e-6 ? vec2(-1e9, 1e9) : vec2((-top - o.y) / d.y, (top - o.y) / d.y);
	if (ty.x > ty.y) ty = ty.yx;
	float t = max(max(tc.x, ty.x), near_from);
	float t1 = min(tc.y, ty.y);
	if (t1 <= t) discard;
	// The stars are solid: no dust behind them. Dust beside and behind a star
	// lets its glare through (the glare is drawn first).
	vec2 glare = vec2(0.0);
	vec2 at = vec2(1e9);
	for (int k = 0; k < 2; k++) {
		vec3 c = stars[k].xyz - o;
		float tc0 = dot(c, d);
		float miss = sqrt(max(dot(c, c) - tc0 * tc0, 0.0));
		if (tc0 > 0.0) {
			if (miss < stars[k].w) t1 = min(t1, tc0 - sqrt(stars[k].w * stars[k].w - miss * miss));
			at[k] = tc0;
			glare[k] = 0.92 * smoothstep(0.0, stars[k].w * 3.0, tc0) * exp(-max(miss / stars[k].w - 1.0, 0.0) * (clear_fall + 0.4));
		}
	}
	if (arm_arc.y > 0.0) t1 = min(t1, mix(t1, near_from + 5000.0, step(0.5, inside_k)));   // in the ash an even haze: nothing farther in to look for
	if (t1 <= t) discard;
	// Two of the brightest stars there are: dust reddens them, it never puts
	// them out (what kills on touch stays in sight).
	float through = 1.0;
	for (int k = 0; k < 2; k++) {
		vec3 c = stars[k].xyz - o;
		if (at[k] < 1e8) through = min(through, 1.0 - clear_wide.x * smoothstep(0.0, stars[k].w * 3.0, at[k]) * exp(-max(length(c - d * at[k]) / stars[k].w - clear_wide.y, 0.0) * clear_fall));
	}
	float first = -1.0;
	bool solid = false;
	float hz = sqrt(a);
	float acc = 0.0;
	vec3 col = vec3(0.0);
	float jit = tn(d * 31.0).g * 0.5 + tn(d * 11.0).b * 0.5;
	bool fresh = true;
	int taken = 0;   // samples in the dust; strides over clear lanes are nearly free
	for (int i = 0; i < 220; i++) {
		if (taken >= steps || t >= t1 || acc > full) break;
		vec3 p = o + d * t;
		vec3 s = arm(p.xz);
		float out_d = abs(s.x) - s.y * FRAY - BULGE - veil_w;
		// Inside the first turn there is nothing at all: straight to its edge.
		float rho = length(p.xz);
		float core = arm_r0 - 6000.0 - arm_w0 * FRAY - BULGE - veil_w;
		if (arm_band.x > 0.0) core = min(core, arm_band.x - arm_band.y * FRAY - BULGE - veil_w);   // (a sun's disc lies inside its arm)
		if (rho < core) out_d = min(abs(out_d) + 100.0, core - rho + 100.0);
		// Where a turn would be, but the arm has not begun or has ended: empty.
		// No farther at once than its end can be, nor than to where the next turn is
		// the nearer one: leaps of a fixed length went deep into the torn end by one
		// column of pixels and not by the next, which stood there as upright cuts.
		float past = max(arm_r0 - 6000.0 - s.z, s.z - arm_r1 - 8000.0);
		if (past > 0.0) out_d = max(out_d, clamp(min(past, 0.5 * arm_step / arm_n - abs(s.x)), 100.0, 2500.0));
		// The arm's distance changes along the ray no faster than the ray moves
		// in the plane (the winding adds a little): stride over the lane.
		if (out_d > 60.0) {
			// A tightly wound tail runs outward as fast as it runs round, so the
			// distance along the radius is more than the way to it: by that much
			// shorter strides, or a ray leaps into its middle and the next one does
			// not, which stood there as upright cuts.
			if (arm_ring <= 0.0) {
				float wound = arm_step / (TAU_ * max(rho - out_d, max(arm_r0, 1.0) * 0.7));
				out_d /= sqrt(1.0 + wound * wound);
			}
			t += max(out_d * 0.93, 160.0) / hz;   // (600 m drew cuts where a ray grazes the bank)
			fresh = true;
			continue;
		}
		// A ray running along the arm takes longer strides than one across it.
		float across = abs(dot(d.xz, p.xz)) / max(rho, 1.0);
		// The samples lie on shells round the camera that are the same for every ray,
		// 1, 2, 4 or 8 times the shortest step apart. Counted from where a ray came in
		// (it depends on how many strides it took), whole columns of pixels lay
		// deeper in the bank than their neighbours: upright cuts through the gas.
		float dt = clamp(s.y * 0.28 / max(across, 0.4), 450.0, 3600.0) * stride;
		dt = 450.0 * stride * exp2(floor(log2(dt / (450.0 * stride)) + 0.5));
		if (fresh) {
			fresh = false;
			t = (ceil(t / dt - jit) + jit) * dt;
			p = o + d * t;
			s = arm(p.xz);
			rho = length(p.xz);
		}
		float next = (floor(t / dt - jit + 0.01) + 1.0 + jit) * dt;
		dt = next - t;
		float seen = 2.0;   // distance to the nearest opening, in its radii
		for (int k = 0; k < 6; k++) {
			if (k >= hole_n) break;
			vec2 h = p.xz - holes[k].xy;
			vec2 inward = -normalize(holes[k].xy);
			seen = min(seen, length(h - inward * clamp(dot(h, inward), 0.0, holes[k].w)) / holes[k].z);
		}
		// Above the highest crest there is nothing to look up (the same sum as below).
		float over = 0.53 + 0.3 * crests(s.z);
		if (seen > 0.4 && abs(p.y) < over * arm_half_h && s.z > arm_r0 - 6000.0 && s.z < arm_r1 + 8000.0 && abs(s.x) < s.y + BULGE * 1.25 + veil_w) {
			float e = s.x / s.y;                    // -1 inner face, +1 outer face
			float yk = p.y / arm_half_h;
			// The pattern belongs to the dust: along the arm by when it was made,
			// across it, and up. It rides outward with the arm and swells with it.
			float gone = (s.z - arm_r0) / arm_step;
			float grow = mix(1.7, 0.75, clamp(gone * 0.4, 0.0, 1.0));
			vec3 q = vec3(s.x * grow, p.y * grow, (turns - gone) * 420000.0);
			// Glowing gas winds in close to its star, where a turn is short: metres
			// along the arm, or the pattern is squeezed into upright streaks.
			if (arm_gas > 0.0) q.z = -TAU_ * gone * (arm_r0 + 0.5 * gone * arm_step);
			// (the band round the arms is a ring too: it has no way along an arm)
			if (arm_ring > 0.0 || (arm_band.x > 0.0 && s.z == arm_r1)) {   // a ring turns as one body
				float ca = cos(arm_a2);
				float sa = sin(arm_a2);
				q = vec3(p.x * ca + p.z * sa, p.y, p.z * ca - p.x * sa);
				if (arm_arc.y > 0.0) q = vec3(s.x + arm_roll, p.y - arm_roll * 0.5, (mod(atan(p.z, p.x) - arm_arc.x + 0.5 * TAU_, TAU_) - 0.5 * TAU_) * 45000.0);   // the pattern rides outward with it
			}
			vec4 n1 = tn(q / 7600.0);
			// Billows: the faces swell and sink by kilometres, at two sizes, so no
			// side of the bank ever ends in a straight line.
			vec4 bl = tn(q / 13000.0 + 21.0);
			float billow = smoothstep(0.25, 0.75, bl.r * 0.62 + n1.b * 0.38);
			// Past the farthest its frayed face can reach here (rag at most 0.5): nothing.
			// Glowing gas hangs out past it as a thin veil, widest at half its height
			// and torn: seen along its face, a bank as thick below as above stood
			// there with sides as upright as a block's.
			float veil = 0.0;
			if (arm_gas > 0.0) {
				float vr = tn(vec3(q.y / 3600.0, q.z / 26000.0, 3.7 + sign(s.x))).r * 0.75 + n1.r * 0.25;
				veil = veil_w * max(1.0 - yk * yk * 3.2, 0.0) * smoothstep(0.22, 0.75, vr);
			}
			if (abs(s.x) > s.y * 0.91 + BULGE * (billow * 1.15 + 0.055) + 450.0 + veil) {
				t += dt;
				continue;
			}
			vec4 n2 = tn(q / (2900.0 * sqrt(stride)) + n1.xyz * 1.4 / (stride * stride));   // (long steps through a strong swirl drew marble)
			float n3 = fine > 0 ? tn(q / 1150.0 + n2.zyx).a : 0.5;
			float rag = (n1.r - 0.5) * 0.55 + (n2.g - 0.5) * 0.3 + (n3 - 0.5) * 0.12;
			float ae = abs(e);
			// Solid to the edge, frayed past it; the top the same.
			float edge = s.y * (0.86 + 0.1 * rag) + BULGE * (billow * 1.15 - 0.12 + rag * 0.35);
			float body = 1.0 - smoothstep(edge - 350.0, edge + 450.0, abs(s.x));
			if (veil > 0.0) {
				float vk = clamp(1.0 - (abs(s.x) - edge) / (veil + 450.0), 0.0, 1.0);
				body = max(body, 0.55 * vk * vk * smoothstep(0.0, 1500.0, veil));
			}
			if (!whole && body <= 0.0) {   // past the edge: the rest only takes away
				t += dt;
				continue;
			}
			// Top and foot: torn plumes, no ruled line.
			// Solid as high as a ship may fly (half of it), then torn crests.
			float ay = abs(yk);
			vec4 pl = vec4(0.5);   // asked for only where it shows: crests and the arm's end
			if (ay > 0.42 || s.z > arm_r1) pl = tn(vec3(q.x / 5200.0, q.y / 15000.0, q.z / 5200.0) + 7.0);
			// ... highest over its middle: round shoulders where the bank turns away,
			// not the upright cut end of a wall.
			float dome = 1.0 - smoothstep(0.35, 1.05, ae - rag * 0.6);
			float crest = 0.5 + 0.3 * clamp(pl.r * 1.7 - 0.55 + rag * 0.5, 0.0, 1.0) * dome * crests(s.z);
			if (arm_arc.y > 0.0) {   // a crescent's ends sink and come apart
				float thin = s.y / arm_w0;
				crest *= mix(0.25, 1.0, smoothstep(0.1, 0.8, thin + rag * 0.3));
				body *= smoothstep(0.12, 0.5, thin + rag * 0.5);
			}
			body *= 1.0 - smoothstep(crest - 0.07, crest + 0.03, ay);
			if (!whole && body <= 0.0) {
				t += dt;
				continue;
			}
			// Both ends of the arm come apart the same way.
			body *= smoothstep(0.0, 1500.0, s.z - arm_r0 + 5000.0 * n1.b + 1500.0 * (n2.g - 0.5));
			body *= 1.0 - smoothstep(0.0, 8000.0 * (0.25 + 0.75 * pl.b), s.z - arm_r1);   // (gone before the march stops looking, 8 km out)
			float face = arm_gas > 0.0 && ae > 0.78 ? 1.0 : exp(-pow((ae - 0.78) / 0.24, 2.0));   // (the veil is as full as the face)
			float clump = smoothstep(0.32, 0.72, n1.g * 0.45 + n2.r * 0.35 + n3 * 0.2 + rag * 0.25);
			// Openings round gates: torn too, and only ever smaller than the real ones.
			body *= smoothstep(0.0, 0.1, seen - 0.45 - 0.5 * smoothstep(0.25, 0.7, n1.a * 0.65 + n2.b * 0.35) - rag * 0.2);
			float dens = body * mix(0.16, 1.0, face) * (0.22 + 1.5 * clump);
			float al = 1.0 - exp(-dens * thick * dt * 14000.0 / (s.y + 6000.0));
			al *= smoothstep(near_from, near_to, t);
			// Light: from the pair, on the side that faces it, and through the dust.
			float far_k = smoothstep(arm_r0, arm_r1, s.z);
			float side = 0.5 - 0.5 * clamp(e * 1.15 + rag * 0.8, -1.0, 1.0);
			float lit = mix(0.92, 1.0, sqrt(far_k)) * (0.72 + 0.6 * side * side) * (0.42 + 0.7 * clump) * mix(0.6, 1.3, billow);
			if (arm_arc.y > 0.0) {
				// A wall that comes: its face stands dark before the star, its crest and
				// torn foot take the light in one bright line, all along.
				float rim = smoothstep(crest - 0.17, crest - 0.05, ay);
				lit = mix(lit * mix(0.42, 0.8, clump), 0.95 + 0.75 * clump, rim * (0.55 + 0.45 * billow));
			}
			if (al > 0.003) taken++;
			if (t > at.x) al *= 1.0 - glare.x;
			if (t > at.y) al *= 1.0 - glare.y;
			vec3 c = mix(hot, cold, sqrt(far_k)) * lit;
			// (a wisp close by never brings the whole bank behind it in front of a world)
			if (!solid && (al > 0.02 && first < 0.0 || acc + al > 0.15)) {
				first = t;
				solid = acc + al > 0.15;
			}
			col += (1.0 - acc) * al * c;
			acc += (1.0 - acc) * al;
		}
		t += dt;
	}
	if (acc < 0.004) discard;
	vec3 alb = col / max(acc, 1e-3);
	float lum = dot(alb, vec3(0.3, 0.59, 0.11));
	alb *= mix(1.0, min(1.0, inside_cap / max(lum, 1e-3)), inside_k);
	// Depth of the first dust on the ray: it covers what lies behind it and
	// never a ship or a rock in front of it.
	vec4 cp = PROJECTION_MATRIX * VIEW_MATRIX * vec4(CAMERA_POSITION_WORLD + d * max(first, near_from), 1.0);
	DEPTH = cp.z / cp.w * 0.5 + 0.5;
	ALBEDO = alb;
	if (close.x > 0.0) ALBEDO *= mix(close.z, 1.0, smoothstep(close.x, close.y, length(CAMERA_POSITION_WORLD.xz - origin.xz)));
	// (over full: a ray that stopped early ends as solid as its neighbour, or the
	// early stop draws contour lines all over the bank)
	ALPHA = min(acc / full, 1.0) * 0.97 * through * mix(1.0, inside_alpha, inside_k);
}
