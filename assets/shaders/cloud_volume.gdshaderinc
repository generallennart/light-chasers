// Clouds as real volumes (space-big; vision r2/r3). ONE short ray march per
// cloud through its bounding sphere (f.radius), testing all of its lobes
// (CloudShape.lobes, the same ellipsoids the game tests) at each step, so a
// pixel is marched once however many lobes overlap (cost: vision r3).
// Density lives in cloud space: no seams, no traceable outline; it falls off
// into wisps and filaments, with holes and dark lanes you see stars through
// and bright knots off centre. A veil of haze holds out to the effect edge
// (CloudShape.SOFT) so drawn = real. A clear pocket round the camera keeps
// ships readable inside. form: 0 clumped, 1 torn, 2 sheet, 3 streaked;
// crisp (ion/glowing nebulae): sharper lanes and a fine octave. Brightness =
// density (never hue alone, G). Back faces only: works from inside too.
// Drawn by cloud_volume (whole size), or at half size by cloud_half_march (into
// a sheet that cloud_half_show lays onto its place): scripts/galaxy/cloud_half.gd.
const int MAX_LOBES = 12;

uniform vec4 tint : source_color = vec4(0.5, 0.4, 0.3, 1.0);
uniform float density = 0.35;
uniform float speed = 0.01;
uniform float flicker = 0.0;
uniform float seed = 0.0;
uniform float form = 0.0;
uniform float crisp = 0.0;
// 1 = lit from within (glowing nebula: gas that shines, brightest in its
// dense cores); 0 = dull matter (dust) that only scatters a little light.
uniform float lit = 0.0;
uniform float dull = 0.0;
uniform float inside_k = 0.0;   // camera inside this cloud (NebulaFog), 0..1
// Inside a cloud with no sight limit (ion regions): the cloud steps back so
// ships, shots and marks stay the clearest things on screen (vision, regions).
// Dark clouds with no star to light them (starless void): a faint silver
// rim on their outer layers, as if back-lit by the galaxy, so their walls
// read against black space and a tunnel between them can be flown by sight.
uniform float rim_lit = 0.0;
uniform vec3 rim_col = vec3(0.34, 0.37, 0.44);
uniform float inside_cap = 0.7;    // max luminance of a step while inside
uniform float inside_alpha = 1.0;  // cover while inside
uniform vec3 star_obj = vec3(0.0, 0.0, 0.0);   // the star, in cloud space (radii)
// Planetary nebula shell (vision, provisional): the face toward the core is
// pale muted teal (hot inner gas, smoother), the outer face rose; dark streaks
// run radially from the core; a thin pale lip on the cloud edges (gaps).
uniform float shell = 0.0;
// Wolf-Rayet wind shell: structure combed outward from the star (streaks along
// the radial) and drifting slowly outward, so the gas shows the push.
uniform float wind = 0.0;
// Red giant shed shell: the star's cast-off outer layers, nested thin arcs
// round the star (onion layers), sooty rust, lit on the star side.
uniform float shed = 0.0;
// A cepheid's light echo: a ring of light running out through the soot, its
// front at echo_r from the star (cloud space), fading over echo_w behind it.
uniform float echo_r = -1.0;
uniform float echo_w = 0.1;
uniform vec3 echo_col = vec3(1.0, 0.86, 0.6);
uniform vec3 shell_teal = vec3(0.5, 0.74, 0.69);
uniform int steps = 8;
uniform int lean = 0;                     // Low, soft clouds: two lookups a step instead of four, no lanes
uniform int max_steps = 10;   // far clouds may take more steps (Quality: Low keeps steps)
uniform float ns = 3.4;                  // noise scale in cloud radii
uniform int lobe_n = 1;
uniform vec3 lc[12];                     // lobe centres / cloud radius
uniform vec3 ix[12];                     // inverse lobe basis columns * cloud radius
uniform vec3 iy[12];
uniform vec3 iz[12];
uniform float lw[12];                    // 1 = wisp lobe
// Light of a star that woke in it (WakeStar): the gas is gone within w of xyz
// (cloud space), and what stands round it is lit from there.
const int MAX_HOLES = 5;
uniform int hole_n = 0;
uniform vec4 hole[5];
uniform vec3 hole_col = vec3(1.0, 0.78, 0.6);
// Value noise from a tiling 32^3 RGBA texture (4 channels, one fetch each).
uniform sampler3D noise_tex : repeat_enable, filter_linear;
// Inside: a clear pocket round the camera.
uniform float near_from = 1200.0;
uniform float near_to = 6000.0;
uniform float gone = 0.0;                // a bosenova has swept it away (HaloFade)
uniform float fade = 1.0;                // entry ease (NebulaFog / galaxy), 0..1

varying vec3 obj;
varying vec3 cam_obj;
#ifdef HALF
// At half size (scripts/galaxy/cloud_half.gd): a plate over this cloud's own
// corner of the shared sheet; each pixel looks along the ray it has in the
// main view. All in the sheet's pixels.
uniform vec2 half_from = vec2(0.0);      // the cloud's corner in the main view
uniform vec2 half_at = vec2(0.0);        // and on the sheet
uniform vec2 half_size = vec2(0.0);      // 0 = not on the sheet
uniform vec2 half_view = vec2(1.0);      // the whole main view
uniform float half_tan = 1.0;            // tangent of half the view's height
void vertex() {
	cam_obj = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec2 k = (VERTEX.xy * 0.5 + 0.5) * half_size;
	vec2 n = (half_from + k) / half_view * 2.0 - 1.0;
	vec3 dir = mat3(INV_VIEW_MATRIX) * vec3(n.x * half_tan * half_view.x / half_view.y, -n.y * half_tan, -1.0);
	obj = cam_obj + inverse(mat3(MODEL_MATRIX)) * dir;
	POSITION = vec4((half_at + k) / VIEWPORT_SIZE * 2.0 - 1.0, 0.5, 1.0);
}
#else
void vertex() {
	obj = VERTEX;
	cam_obj = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	// The far side of a big cloud (a 33 km region cloud seen from a map height
	// or across the system) can lie past the camera's far plane: clipped there,
	// rows of sphere triangles dropped out as hard, stepped holes (vision
	// regions r2). The march works from obj (the ray), not from the face, so
	// slide such a vertex along its own view ray to just inside the far plane.
	float pa = PROJECTION_MATRIX[2][2];
	float pb = PROJECTION_MATRIX[3][2];
	float zfar = max(abs(pb / (pa + 1.0)), abs(pb / (pa - 1.0)));
	vec3 vv = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float lim = zfar * 0.97;
	if (-vv.z > lim) {
		VERTEX = cam_obj + (VERTEX - cam_obj) * (lim / -vv.z);
	}
}
#endif

// Smooth (not linear) interpolation from one fetch: snap to the texel and
// move by a smoothstep of the fraction, so the noise has no blocky diamonds.
vec4 tn(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return texture(noise_tex, (i + f + 0.5) * (1.0 / 32.0));
}

// Nearest lobe among those this ray passes through at t: normalised radius
// (1 = lobe surface), its local point, wisp. Lobes the ray misses are never
// evaluated (per-ray intervals, cost: vision r3).
float lobes_at(vec3 c, float t, float ta[MAX_LOBES], float tb[MAX_LOBES], int hit[MAX_LOBES], int hits, out vec3 lq, out float wisp) {
	float best = 99.0;
	lq = vec3(0.0);
	wisp = 0.0;
	for (int i = 0; i < MAX_LOBES; i++) {
		if (i >= hits) break;
		if (t < ta[i] || t > tb[i]) continue;
		int k = hit[i];
		vec3 v = c - lc[k];
		vec3 l = ix[k] * v.x + iy[k] * v.y + iz[k] * v.z;
		float r = length(l);
		if (r < best) { best = r; lq = l; wisp = lw[k]; }
	}
	return best;
}

float dens(vec3 c, float rq, vec3 lq, float wisp, float far_k, out float knot, out float haze) {
	vec3 cw = c;
	vec3 rdw = vec3(0.0);
	if (wind > 0.0) {
		rdw = normalize(c - star_obj);
		float along = dot(c - star_obj, rdw);
		cw = c - rdw * along * 0.93 * wind - rdw * TIME * speed * 6.0 * wind;
	}
	vec3 p = cw * ns * (1.0 + 0.25 * crisp) + vec3(seed, seed * 0.61, seed * 0.37) + vec3(TIME * speed) * (1.0 - wind);
	if (form > 2.5) p *= vec3(0.45, 1.3, 1.3);                       // streaked
	vec4 lo = tn(p * 0.5 + 3.1);
	vec3 w = lo.rgb - 0.5;
	// Past where the body, its strands and the veil all end: no more lookups.
	if (rq + (w.x + w.y) * 0.45 > 1.15 && rq + (w.x - w.z) * 0.4 > 1.1 && (dull <= 0.0 || rq > 0.97)) {
		knot = 0.0;
		haze = 0.0;
		return 0.0;
	}
	// Wind: no warp along the push, or it would knot the streaks back up.
	vec3 pw = p + (w - rdw * dot(w, rdw)) * 1.6;
	vec4 big = tn(pw);
	float n1 = big.r;
	vec4 mid = lean > 0 ? big : tn(pw * 2.1 + 5.0);
	float n2 = mid.g;
	float n3 = lean > 0 ? 0.5 : tn(pw * 4.3 + 9.0).b;
	// Fine octave (crisp types): breaks the soft blobs into lanes and knots.
	// Faded out from afar, where it would only alias into a dot print (vision r4).
	float n4 = crisp * (1.0 - far_k) > 0.0 ? mix(tn(pw * 9.1 + 2.0).r, 0.5, far_k) : 0.5;
	float d = n1 * 0.5 + n2 * 0.28 + n3 * 0.14 + n4 * 0.08 * (1.0 + crisp);
	float ridge = 1.0 - abs(2.0 * n2 - 1.0);                         // filaments
	float r = rq + (w.x + w.y) * 0.45;
	float base = 1.0 - smoothstep(0.4, 1.08, r);
	if (form > 1.5 && form < 2.5) base *= 1.0 - smoothstep(0.35, 0.95, abs(lq.y) + w.z * 0.4);   // sheet
	float torn = max(step(0.5, form) * step(form, 1.5), crisp * 0.6);
	float th = mix(0.5, 0.58, torn * (1.0 - 0.5 * far_k)) - base * 0.12;
	// Softer edges from afar (fewer hard steps for the jitter to catch).
	float win = mix(0.36, 0.1, crisp * (1.0 - 0.75 * far_k));
	float v = smoothstep(th - 0.06, th - 0.06 + win, d + ridge * mix(0.1, 0.24, torn) * (1.0 - base * 0.5));
	knot = smoothstep(0.62, 0.8, lo.a) * base;
	// Haze: holds out to SOFT (0.92), then frays unevenly.
	float hz = 1.0 - smoothstep(0.7, 1.0, rq + (w.x - w.z) * 0.4 - (n3 - 0.5) * 0.2);
	// Dust is drawn out to its measured rim (CloudShape.SOFT 0.92: grit and drag
	// reach that far): the noise may fray the veil only past it, never leave an
	// invisible band you are already inside (vision regions).
	if (dull > 0.0) hz = max(hz, 0.7 * (1.0 - smoothstep(0.88, 0.97, rq)));
	// Dark lanes cut the veil too (vision r3: no cotton), never to nothing,
	// so the region still reads out to its edge.
	float lanes = smoothstep(0.34, 0.62, n1 * 0.6 + n3 * 0.4);
	haze = hz * (0.18 + 0.32 * ridge * n2) * mix(0.1, 1.0, lanes) * mix(1.0, 0.6, wisp);
	float f2 = 1.0 - abs(2.0 * mid.a - 1.0);
	float fil = pow(f2, mix(7.0, 5.0, crisp)) * (1.0 - smoothstep(0.75, 1.15, r)) * (1.0 - base * 0.6);
	float outd = max(v * mix(base, sqrt(base), 0.5), fil * 0.75) * mix(1.0, 0.5, wisp);
	if (shed > 0.0) {
		// Nested layers: density banded by distance from the star, the bands
		// bent a little by the noise (puffs, not rings drawn with a compass).
		float rs = length(c - star_obj) * 4.0 + (n1 - 0.5) * 1.4 + (n2 - 0.5) * 0.5;
		float band = 0.5 + 0.5 * sin(rs * 6.2831853);
		band = smoothstep(0.35, 0.95, band);
		outd *= mix(1.0, 0.12 + 1.5 * band, shed);
		haze *= mix(1.0, 0.35 + 0.9 * band, shed);
	}
	return outd;
}

float h1(float x) { return fract(sin(x * 91.7) * 43758.5453); }
float n_rim(vec3 q) { return tn(q * ns * 0.7 + seed * 0.3).a; }

#ifdef HALF
// The renderer turns every colour it writes into light and back, roughly: dark
// values come out darker (0.05 as 0.03), below 0.027 black. Once is how the
// game looks; the sheet would do it a second time and a cloud's thin rims came
// out too dark. This is the value that comes out as c.
vec3 kept(vec3 c) {
	vec3 l = pow((c + 0.055) / 1.055, vec3(2.4));
	vec3 x = (sqrt(0.000156822 + 2.728684444 * l) - 0.012522878) / 1.364342222;
	for (int i = 0; i < 3; i++) {
		x -= (x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878) - l) / (x * (x * 0.915918033 + 1.364342222) + 0.012522878);
	}
	return x;
}
#endif

void fragment() {
	vec3 ro = cam_obj;
	vec3 rd = normalize(obj - cam_obj);
	float b = dot(ro, rd);
	float cc = dot(ro, ro) - 1.0;
	float h = b * b - cc;
	if (h <= 0.0) discard;
	h = sqrt(h);
	float t0 = max(-b - h, 0.0);
	float wscale = length(mat3(MODEL_MATRIX) * rd);
	float tnear = max(t0, near_from / max(wscale, 1e-3));
	// Where the ray is inside each lobe (grown to 1.15 for the frayed edge);
	// the march covers only the span of the lobes it meets.
	// Only the lobes it meets are listed (of a dozen it is mostly one to three):
	// everything below runs over those.
	float ta[MAX_LOBES];
	float tb[MAX_LOBES];
	int hit[MAX_LOBES];
	int hits = 0;
	float lo_t = 1e9;
	float hi_t = -1e9;
	for (int i = 0; i < MAX_LOBES; i++) {
		if (i >= lobe_n) break;
		vec3 v = ro - lc[i];
		vec3 o = ix[i] * v.x + iy[i] * v.y + iz[i] * v.z;
		vec3 dd = ix[i] * rd.x + iy[i] * rd.y + iz[i] * rd.z;
		float A = dot(dd, dd);
		float B = dot(o, dd);
		float C = dot(o, o) - 1.3225;   // 1.15^2
		float D = B * B - A * C;
		if (D <= 0.0) continue;
		// A ray that just grazes a lobe has a long way through it at once (the
		// chord grows like a root): the few steps leapt over to it, and its
		// outline stood as a hard arc across the lobe behind. So the stretch
		// opens from nothing over the frayed rim (0.93 to 1.15 of the lobe).
		D = sqrt(D) * smoothstep(0.0, 0.35, D / (A * 1.3225));
		float u0 = max((-B - D) / A, tnear);
		float u1 = (-B + D) / A;
		if (u1 <= u0) continue;
		ta[hits] = u0;
		tb[hits] = u1;
		hit[hits] = i;
		hits++;
		lo_t = min(lo_t, u0);
		hi_t = max(hi_t, u1);
	}
	if (hi_t <= lo_t) discard;
	// The stretches inside any lobe, in order, joined where they overlap: the
	// steps are spread over these alone, none is lost between two lobes.
	float ga[MAX_LOBES];
	float gb[MAX_LOBES];
	int gn = 0;
	float at_t = lo_t;
	float inside = 0.0;
	for (int k = 0; k < hits; k++) {
		float s0 = 1e9;
		for (int i = 0; i < hits; i++) {
			if (tb[i] > at_t) s0 = min(s0, max(ta[i], at_t));
		}
		if (s0 > 1e8) break;
		float s1 = s0;
		for (int j = 0; j < hits; j++) {
			float was = s1;
			for (int i = 0; i < hits; i++) {
				if (ta[i] <= s1) s1 = max(s1, tb[i]);
			}
			if (s1 == was) break;
		}
		ga[k] = s0;
		gb[k] = s1;
		gn = k + 1;
		inside += s1 - s0;
		at_t = s1;
	}
	// A woken star's light is cut out of these stretches: no step is spent in it.
	for (int w = 0; w < MAX_HOLES; w++) {
		if (w >= hole_n) break;
		vec3 v = ro - hole[w].xyz;
		float B = dot(v, rd);
		float R = hole[w].w * 0.97;
		float D = B * B - dot(v, v) + R * R;
		if (D <= 0.0) continue;
		D = sqrt(D) * smoothstep(0.0, 0.12, D / (R * R));
		float h0 = -B - D;
		float h1 = -B + D;
		for (int k = 0; k < MAX_LOBES; k++) {
			if (k >= gn) break;
			if (h1 <= ga[k] || h0 >= gb[k]) continue;
			if (h0 > ga[k] && h1 < gb[k] && gn < MAX_LOBES) {   // it lies in the middle: two stretches, in order
				for (int j = gn; j > k; j--) {
					ga[j] = ga[j - 1];
					gb[j] = gb[j - 1];
				}
				gn++;
				gb[k] = h0;
				ga[k + 1] = h1;
				k++;
			} else if (h0 > ga[k]) {
				gb[k] = min(gb[k], h0);
			} else {
				ga[k] = min(h1, gb[k]);
			}
		}
	}
	if (hole_n > 0) {
		inside = 0.0;
		for (int k = 0; k < gn; k++) inside += gb[k] - ga[k];
	}
	if (inside <= 0.0) discard;
	// From afar the cloud covers few pixels, so it can take more steps for the
	// same cost; more steps = no visible step dither (vision r4: no dot print).
	float cdist = length(ro);
	float far_k = smoothstep(1.4, 3.2, cdist);
	int n = int(clamp(float(steps) * max(cdist, 1.0) * 0.6, float(steps), float(max(max_steps, steps))));
	// Low (max_steps == steps): far clouds (gates, arrival) take fewer steps
	// still; their soft far look hides it, and a fill system shows 20 of them.
	if (max_steps <= steps && cdist > 1.6) n = max(2, steps / 2);
	if (lean > 0) n = min(n, 3);
	float dt = inside / float(n);
	// Jitter from the ray direction (white, not a screen-space lattice): no
	// regular dot pattern, and it stays put on the cloud as the view turns.
	// Smooth in the view direction: neighbouring pixels share their step
	// offsets, so no grain and no dot print; slices bend softly instead.
	float jit = tn(rd * 140.0 + seed).g * 0.6 + tn(rd * 37.0 - seed).b * 0.4;
	// Less jitter from afar, where soft features hide the step slices and
	// full jitter would only show as grain (vision r4).
	float jamp = mix(0.35, 0.1, far_k);
	float acc = 0.0;
	float kacc = 0.0;
	float tacc = 0.0;
	vec3 col = vec3(0.0);
	for (int i = 0; i < 16; i++) {
		if (i >= n) break;
		float tq = (float(i) + 0.5 + (jit - 0.5) * jamp) * dt;
		for (int k = 0; k < gn; k++) {
			float len = gb[k] - ga[k];
			if (tq <= len || k == gn - 1) {
				tq += ga[k];
				break;
			}
			tq -= len;
		}
		vec3 q = ro + rd * tq;
		vec3 lq;
		float wisp;
		float rq = lobes_at(q, tq, ta, tb, hit, hits, lq, wisp);
		if (rq > 1.15) continue;                                     // between lobes: nothing
		float wd = length((MODEL_MATRIX * vec4(q, 1.0)).xyz - CAMERA_POSITION_WORLD);
		float pocket = smoothstep(near_from, near_to, wd);
		float glow = 0.0;
		for (int w = 0; w < MAX_HOLES; w++) {
			if (w >= hole_n) break;
			float e = length(q - hole[w].xyz) / hole[w].w;
			if (e < 1.8) {
				e += (tn(q * ns * 0.9 + seed).g - 0.5) * 0.16;   // a torn edge, no ball
				pocket *= smoothstep(0.97, 1.12, e);
				glow = max(glow, 1.0 - smoothstep(1.0, 1.7, e));
			}
		}
		float knot;
		float hz;
		float d = dens(q, rq, lq, wisp, far_k, knot, hz);
		// From afar (gates: 100+ km) thin wisps and the veil fall below a pixel's
		// worth: lift them so the region reads at its true size (vision 1c).
		float a = clamp(((d * d * 2.1 + d * 0.4) * density * dt * 0.7 * (1.0 + 0.8 * far_k) * (1.0 + 1.4 * dull) + hz * density * 1.1 * (1.0 + 1.6 * far_k) / float(n)) * pocket, 0.0, 1.0);
		d = max(d, hz * 0.6);
		// Brightness = density, strongly (emission-like): knots and strands
		// glow, thin parts stay dim, so the structure reads even where the
		// veil is continuous.
		vec3 c = tint.rgb * (mix(0.22, 0.42, lit) + mix(1.5, 2.4, lit) * d * sqrt(d) + mix(1.0, 1.9, lit) * knot) * mix(1.0, 0.75, dull);
		// Lit gas: hot cores run toward white (emission), never dust's flat brown.
		// Lit cores run toward pale rose (saturated, not white).
		c += vec3(1.0, 0.82, 0.78) * lit * knot * d * 0.6;
		if (shell > 0.0) {
			float side = smoothstep(-0.45, 0.5, dot(q, normalize(star_obj)));
			vec3 lw3 = vec3(0.3, 0.59, 0.11);
			vec3 ct = shell_teal * (dot(c, lw3) * 0.92 / dot(shell_teal, lw3));
			c = mix(c, ct, side * shell);
			// Lip: the cloud's own edge (what borders a gap) a little paler, thin.
			float lip = smoothstep(0.78, 0.93, rq) * (1.0 - smoothstep(0.95, 1.08, rq));
			c = mix(c, vec3(0.86, 0.8, 0.78) * max(dot(c, lw3) * 1.35, 0.3), lip * 0.8 * shell);
		}
		// Dust: a dark body that blocks the stars, lit only on its rim toward
		// the star (vision r6: seen from arrival, never glowing).
		if (dull > 0.0) {
			vec3 sd = normalize(star_obj - q);
			float rim = smoothstep(0.45, 1.05, rq) * max(dot(normalize(q), sd) + 0.15, 0.0);
			// From afar (map, gates) the body takes more light so a dust region reads
			// as strongly as an ion or glowing one, in grey too (vision regions r2):
			// light, not more cover. Up close it stays a dark, dull body.
			c = tint.rgb * (0.24 + 0.75 * d) * mix(0.6, 1.25, far_k) + tint.rgb * mix(2.4, 1.3, shed) * rim * rim;
		}
		c += hole_col * glow * (0.1 + 0.55 * d);
		if (echo_r > 0.0) {
			// Soft in front (half as long as the glow behind it): it rolls over
			// a ship in seconds, it never flashes.
			float ed = length(q - star_obj) - echo_r;
			float ek = ed > 0.0 ? 1.0 - smoothstep(0.0, echo_w * 0.5, ed) : 1.0 - smoothstep(0.0, echo_w, -ed);
			c += echo_col * ek * (0.22 + 1.1 * d);
		}
		if (rim_lit > 0.0) {
			float edge = smoothstep(0.62, 0.97, rq + (n_rim(q) - 0.5) * 0.3) * (1.0 - smoothstep(0.98, 1.14, rq));
			c = mix(c, rim_col * (0.7 + 0.6 * knot), edge * rim_lit);
		}
		// Brightest cores capped inside: HUD text with dark outlines never sits on
		// near-white (clarity).
		// Cap by LUMINANCE, not by the brightest channel: rose cores stay
		// bright and saturated (red may reach 1), only near-white is held back.
		// Only while the camera is INSIDE (HUD text sits on the cloud there;
		// NebulaFog sets inside_k): from outside the cores glow full (vision r8).
		float lum = dot(c, vec3(0.3, 0.59, 0.11));
		c *= mix(1.0, min(1.0, inside_cap / max(lum, 1e-3)), inside_k);
		col += (1.0 - acc) * a * c;
		kacc += (1.0 - acc) * a * knot;
		tacc += (1.0 - acc) * a * tq;
		acc += (1.0 - acc) * a;
		if (acc > 0.97) break;
	}
	if (acc < 0.004) discard;
	if (flicker > 0.0) {
		float f = step(0.93, h1(floor(TIME * 7.0) + seed));
		col += vec3(0.75, 0.85, 1.0) * f * flicker * kacc * (1.0 - 0.85 * inside_k);
	}
	vec3 alb = col / max(acc, 1e-3);
	// Total cap (vision, nursery fill white-out): blend_mix never adds, so a
	// stack of clouds is never brighter than its brightest layer. Holding each
	// layer's luminance (hue kept, no channel past 1) caps the whole screen:
	// near clouds that fill the view stay off white, ships and plates read on
	// them; far clouds (gates, map) keep most of their glow.
	float alum = dot(alb, vec3(0.3, 0.59, 0.11));
	// Soft shoulder, not a flat clamp: bright knots stay brighter than their
	// strands, so the structure still reads at the cap.
	// Wind shells sit lower (vision): yellow team marks, yellow key prompts and
	// amber hazard text keep >= 3:1 against the lightest of the amber wall.
	float acap = mix(mix(0.7, 0.95, far_k), 0.34, wind);
	alb *= acap * (1.0 - exp(-alum / acap)) / max(alum, 1e-3);
	alb /= max(1.0, max(alb.r, max(alb.g, alb.b)));
	// Depth inside the cap (vision): near lit walls get dark lanes, never
	// brighter knots. One extra fetch per pixel at the march's mean depth:
	// thin ridged lines where the noise crosses its middle, two sizes.
	float lane_w = max(max(lit, dull), wind);
	if (lean == 0 && lane_w > 0.0 && (far_k < 1.0 || wind > 0.0)) {
		vec3 lp = ro + rd * (tacc / max(acc, 1e-3));
		float lw_k = 1.0;
		if (wind > 0.0) {
			// Wind: the lanes combed outward too (thin dark streaks along the push).
			vec3 rw = normalize(lp - star_obj);
			lp -= rw * dot(lp - star_obj, rw) * 0.93;
			lp *= 2.2;
		}
		if (shell > 0.0) {
			// Shell: lanes stretched along the core's direction = radial streaks
			// (broad and dark, never thin bright lines); the teal inner face smoother.
			vec3 rr = normalize(lp - star_obj);
			lp -= rr * dot(lp - star_obj, rr) * 0.88 * shell;
			lw_k = 1.0 - 0.25 * smoothstep(-0.45, 0.5, dot(lp, normalize(star_obj))) * shell;
		}
		vec4 ln = tn(lp * ns * 0.9 + seed * 0.7);
		float lane = smoothstep(0.0, 0.22, abs(ln.r - 0.5) * 2.0) * mix(0.55, 1.0, smoothstep(0.0, 0.3, abs(ln.b - 0.5) * 2.0));
		alb *= mix(1.0, mix(mix(mix(0.5, 0.32, dull), 0.38, wind), 1.0, lane), lane_w * lw_k * max(1.0 - far_k, 0.6 * wind) * (1.0 - 0.6 * kacc / max(acc, 1e-3)));
	}
	ALBEDO = alb;
	ALPHA = clamp(acc, 0.0, 0.82) * fade * (1.0 - gone) * mix(1.0, inside_alpha, inside_k);
#ifdef HALF
	ALBEDO = kept(ALBEDO * ALPHA);
#endif
}
