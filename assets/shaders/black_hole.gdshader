shader_type spatial;
// Black hole with a lensed accretion disc (art thread, G 2026-12-10:
// "make it all look sick"). A camera-facing quad; each pixel traces its
// light ray through the hole's bent space, so the far side of the disc shows
// above and below the shadow and a thin photon ring hugs the dark centre.
// Round 3 (G 13:15 "distort space the way it would"): the ray follows the
// SAME law Phenomena.advance_shot moves shots by (units of the mass M):
// a = -3 M_eff h^2 p / r^5, with M_eff between the retrograde and prograde
// photon orbits (Bardeen 1972) by the ray's orbit sense, plus a frame-
// dragging side push. So the shadow is lopsided like a spinning (Kerr)
// hole's, and what you see behind the hole is where your shots go.
// The disc's normal is the spin axis; its inner edge sits at the ISCO.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float rs = 400.0;          // the mass M, in metres (all lengths below in M)
uniform float chi = 0.7;           // spin
uniform float horizon = 1.71;      // r+ = 1 + sqrt(1 - chi^2)
uniform float ph_pro = 2.4;        // prograde photon orbit
uniform float ph_retro = 3.6;      // retrograde photon orbit
uniform float disc_in = 3.4;       // ISCO
uniform float disc_out = 24.0;
uniform float reach = 30.0;        // quad half size
uniform vec3 hot = vec3(1.0, 0.86, 0.62);
uniform vec3 warm = vec3(1.0, 0.42, 0.12);
uniform float brightness = 2.2;    // HDR at the inner edge (clarity <= ~3)
uniform float spin = 0.25;         // disc swirl speed
uniform float seed = 0.0;
uniform vec3 partner = vec3(0.0);   // a pair: the other hole, from this one (world axes, m); 0 = alone
uniform float kill_line = 0.0;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float lens = 1.0;
uniform float tight = 0.0;         // 1 = among gas and dust: only the sky close round the shadow is bent (the screen copy holds no gas, so a wide lens cuts a dark disc into the bank behind)
uniform float lens_reach = 14.0;   // Phenomena.LENS_REACH, in M          // 1 = bend the background (real lensing)
global uniform float lc_step_scale;   // Graphics quality: 1 High, larger = fewer ray steps (Quality.gd)
uniform bool whole = false;        // for measuring: work out every pixel in full, also what adds nothing
uniform bool white = false;        // white hole: the horizon blazes instead of swallowing     // > 0: faint line at this radius (rs)

varying vec3 v_centre;
varying vec3 v_normal;

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	v_centre = MODEL_MATRIX[3].xyz;
	v_normal = normalize(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
}

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

// Value noise that wraps every `per` cells in x (seamless round the disc).
float vnp(vec2 p, float per) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, per);
	float x1 = mod(i.x + 1.0, per);
	return mix(mix(h21(vec2(x0, i.y)), h21(vec2(x1, i.y)), f.x), mix(h21(vec2(x0, i.y + 1.0)), h21(vec2(x1, i.y + 1.0)), f.x), f.y);
}

// Two half-offset lattices averaged: hides the noise's cell grid close up.
float vns(vec2 p, float per) { return 0.5 * (vnp(p, per) + vnp(p + vec2(0.5, 0.5), per)); }

// Linear view depth of the opaque scene at a screen point.
float lin_depth(vec2 uv, mat4 inv_proj) {
	float z = textureLod(depth_tex, uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(uv * 2.0 - 1.0, z * 2.0 - 1.0);
#else
	vec3 ndc = vec3(uv * 2.0 - 1.0, z);
#endif
	vec4 v = inv_proj * vec4(ndc, 1.0);
	return -v.z / v.w;
}

float h31(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7)) + seed) * 43758.5453); }
float vn3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(h31(i), h31(i + vec3(1, 0, 0)), f.x), mix(h31(i + vec3(0, 1, 0)), h31(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(h31(i + vec3(0, 0, 1)), h31(i + vec3(1, 0, 1)), f.x), mix(h31(i + vec3(0, 1, 1)), h31(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}
// Two offset lattices averaged: no visible cell grid when lensing magnifies.
float vn3s(vec3 p) { return 0.5 * (vn3(p) + vn3(p * 1.13 + vec3(0.5, 0.31, 0.77))); }

// White hole outflow (Eardley 1974; Barcelo et al. 2015: white holes are
// violently unstable): matter pours out of the horizon in clumpy, lopsided
// plumes that shift as you watch, cooling from blue-white to deep red as it
// climbs out of the well; now and then a burst throws out a ragged shell.
vec3 outflow(vec3 p, float r, float dt) {
	if (r > disc_out) {
		return vec3(0.0);
	}
	vec3 dir = p / r;
	float age = r - TIME * 1.7;
	float lob = vn3s(dir * 1.6 + vec3(seed, TIME * 0.045, -TIME * 0.03));
	// Clumps live in space and ride outward (no radial spokes): sample a
	// field carried out along the radius, stretched a little as it speeds up.
	// Ragged outer reach: the plumes run out at different radii (no ball edge).
	float reach_here = disc_out * (0.35 + 0.65 * lob);
	float dens = 0.0;
	if (whole || (lob > 0.42 && r < reach_here)) {   // else no plume here: the clumps need not be asked
		vec3 q = p - dir * TIME * 1.7;
		float c1 = vn3s(q * 0.8 + vec3(seed));
		// Clumpier close in (fresh ejecta are knots, not a smooth ball).
		float thr = mix(0.62, 0.5, smoothstep(horizon, horizon * 3.0, r));
		if (whole || c1 * 0.6 + 0.4 > thr) {
			float c2 = vn3s(q * 2.1 - vec3(0.0, seed, 0.0));
			dens = smoothstep(thr, thr + 0.25, c1 * 0.6 + c2 * 0.4) * smoothstep(0.42, 0.72, lob);
			dens *= 1.0 - smoothstep(reach_here * 0.5, reach_here, r);
		}
	}
	// Bursts: a ragged shell every few seconds, in a random direction. It swells
	// up in half a second: at full light from one frame to the next it flashed.
	float burst = 0.0;
	for (int k = 0; k < 2; k++) {
		float per = 7.0 + 4.0 * float(k);
		float te = fract(TIME / per + seed * 0.13 + float(k) * 0.5);
		float n0 = floor(TIME / per + seed * 0.13 + float(k) * 0.5);
		float sr = horizon + te * (disc_out - horizon);
		float off = (r - sr) / (0.5 + te * 2.5);
		if (!whole && off * off > 14.0) continue;   // under a millionth of its light
		vec3 aim = normalize(vec3(h31(vec3(n0, 1.0, float(k))), h31(vec3(n0, 2.0, float(k))), h31(vec3(n0, 3.0, float(k)))) - 0.5);
		float side = smoothstep(-0.3, 0.8, dot(dir, aim));
		if (!whole && side <= 0.0) continue;
		float rag = vn3s(p * 0.7 + vec3(n0 * 3.1, 0.0, 0.0));
		burst += exp(-off * off) * (1.0 - te) * smoothstep(0.0, 0.06, te) * smoothstep(0.45, 0.75, rag) * side * (1.0 - smoothstep(0.6, 1.0, r / disc_out));
	}
	float t = clamp(horizon * 1.6 / r, 0.0, 1.0);
	vec3 col = mix(vec3(0.75, 0.16, 0.06), mix(vec3(1.0, 0.55, 0.25), mix(warm, hot, t), smoothstep(0.35, 0.8, t)), smoothstep(0.1, 0.45, t));
	float fall = pow(clamp(horizon / r, 0.0, 1.0), 1.1);
	return col * (dens * fall * 1.1 + burst * 1.3 * (0.4 + 0.6 * t)) * dt * brightness * 0.3;
}


// Compatibility's screen copy reads back with its darkest tones crushed
// (measured: about 0.03 lost near black, none above ~0.15), which painted a
// dark halo round every hole. Lift the darks back so the lensed sky matches
// the sky round it.
vec3 lift(vec3 c) {
	return c + 0.03 * (1.0 - smoothstep(0.0, 0.16, c));
}

// Disc emission at point q (in rs, disc plane), seen along direction d.
vec4 disc(vec3 q, vec3 n, vec3 d, vec3 camm, float near_k) {
	float r = length(q);
	if (white || r < disc_in || r > disc_out) {
		return vec4(0.0);
	}
	// Angle around the hole in the disc plane.
	vec3 ax = normalize(abs(n.y) < 0.9 ? cross(n, vec3(0, 1, 0)) : cross(n, vec3(1, 0, 0)));
	vec3 ay = cross(n, ax);
	float ang = atan(dot(q, ay), dot(q, ax));
	// Inner parts orbit faster (Kepler): streaks wind up into spirals.
	// Matter moves the way the hole spins (+ about n, as the Doppler side,
	// frame dragging and the companion's stream do): pattern angle grows.
	float rot = ang - TIME * spin * pow(disc_in / r, 1.5) * 6.0;
	float a1 = rot / 6.2831853;
	// A white hole runs backwards: matter pours OUT along unwinding arms.
	float rr = white ? r - TIME * 0.9 : r;
	float fine = white ? 0.5 : vns(vec2(a1 * 70.0, rr * 4.5 - seed), 70.0);
	float streak = vns(vec2(a1 * 28.0, rr * 1.7 + seed), 28.0) * 0.55 + fine * 0.3 + vns(vec2(a1 * 9.0, rr * 0.6), 9.0) * 0.35;
	float arm = 1.0;
	if (white) {
		arm = smoothstep(0.25, 0.85, 0.5 + 0.5 * sin(3.0 * ang + 3.2 * log(r) - TIME * 0.5 + seed));
		arm = mix(arm, 1.0, 0.15 * smoothstep(disc_in * 2.0, disc_in, r));
	}
	// Shallow falloff so a wide disc stays lit far out (G: wide discs).
	float t = pow(disc_in / r, 0.6);
	float tc = pow(disc_in / r, 0.9);   // colour keeps the steep profile: hot core, orange rim
	// Gravitational redshift: the innermost gas climbs out of a deep well,
	// dimmer and redder (why fast-spin discs fade toward their edge).
	float gz = clamp(sqrt(max(1.0 - 2.0 / r, 0.0)) * 1.15, 0.3, 1.0);
	t *= gz * 0.8;
	tc *= gz;
	vec3 col = mix(warm, hot, smoothstep(0.25, 0.9, tc));
	// Doppler beaming: the side swinging toward you burns brighter.
	vec3 vel = normalize(cross(n, q));
	float dop = 1.0 + 0.55 * dot(vel, -d);
	float edge_in = smoothstep(disc_in, disc_in * 1.12, r);
	float edge_out = 1.0 - smoothstep(disc_out * 0.7, disc_out, r);
	float lum = brightness * t * (0.35 + streak) * dop * dop * edge_in;
	float a = clamp((0.35 + 0.65 * streak) * edge_in * edge_out * (0.55 + 0.45 * t) * arm, 0.0, 0.95);
	lum *= 0.4 + 0.6 * arm;
	// Hot clumps: azimuthal knots that orbit with the gas, so the disc is
	// SEEN to turn (lanes alone are circles and look still; vision on the
	// approach clip). Inner knots lap the outer ones.
	if (!white) {
		float clump = smoothstep(0.5, 0.85, vns(vec2(a1 * 12.0, r * 0.7 + seed * 2.3), 12.0));
		float knot = smoothstep(0.62, 0.9, vns(vec2(a1 * 30.0, r * 2.2 - seed), 30.0));
		lum *= 0.78 + 0.75 * clump + 0.45 * knot;
		a = clamp(a * (0.8 + 0.35 * clump), 0.0, 0.95);
	}
	// Cool outer gas is thin and faint: it glows a little but hides little,
	// or the whole outer disc reads as a dark halo over the sky.
	a *= mix(0.12, 1.0, smoothstep(0.08, 0.55, t));
	// Watchable from inside a grown disc (devourer gates, galaxy core-safe):
	// gas right round the camera thins to nothing and the whole disc is
	// dimmer and thinner, so it reads as a lit band with gaps, never a wash
	// over the view; the hole and the ring stay clear.
	float loc = length(q - camm);
	float thin = mix(1.0, smoothstep(disc_in * 0.5, disc_out * 0.35, loc), near_k);
	a *= thin * mix(1.0, 0.5, near_k);
	lum *= thin * mix(1.0, 0.45, near_k);
	if (kill_line > 0.0) {
		float kl = 1.0 - smoothstep(0.0, 0.06, abs(r - kill_line));
		col = mix(col, vec3(1.0), kl * 0.6);
		a = max(a, kl * 0.35);
	}
	return vec4(col * lum, a);
}

void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 d = normalize(w - cam);
	vec3 n = v_normal;
	// Start the trace a quad-radius in front of the hole, or at the lens
	// when the camera is closer than that.
	float back = min(reach, distance(cam, w) / rs);
	vec3 p = (w - v_centre) / rs - d * back;
	if (white) {
		// Jitter where the march starts so its steps don't print as rings.
		p += d * fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) * 0.6;
	}
	// Only rays that come near enough need tracing.
	vec3 acc = vec3(0.0);
	float alpha = 0.0;
	float h2 = dot(cross(p, d), cross(p, d));
	float side = dot(p, n);
	float travelled = 0.0;
	bool swallowed = false;
	// Camera past the horizon: draw space straight (no bending, nothing
	// swallowed); the InfallView overlay does the inside-the-hole optics.
	bool cam_inside = length(cam - v_centre) / rs < horizon * 1.02;
	float rmin = 1e6;
	vec3 d0 = d;
	// Camera in M, and how deep it sits in the disc's extent (0 outside
	// 1.6 disc radii, 1 within 0.6): a grown devourer engulfs its gates.
	vec3 camm = (cam - v_centre) / rs;
	float near_k = 1.0 - smoothstep(disc_out * 0.6, disc_out * 1.6, length(camm));
	// Past this nothing bends, glows or hides: a ray out here that comes no
	// nearer has seen everything.
	float calm = max(disc_out * 1.2, lens_reach) + 0.1;
	for (int i = 0; i < 170; i++) {
		float r = length(p);
		rmin = min(rmin, r);
		if (r < horizon && !cam_inside) {
			if (white) {
				// The horizon itself shows only a faint, flickering deep-blue
				// sheen; the brightness is the matter pouring out above it,
				// piled up most where light circles the photon sphere.
				float flick = 0.6 + 0.4 * vn(vec2(TIME * 5.0, seed)) + 0.6 * pow(vn(vec2(TIME * 0.7, seed + 9.0)), 4.0);
				float sheen = vn3s(normalize(p) * 3.0 + vec3(0.0, TIME * 0.8, seed));
				acc += (1.0 - alpha) * warm * brightness * 0.04 * sheen * flick;
				alpha = 1.0;
				break;
			}
			// Swallowed: the shadow stays BLACK (vision v2: a tinted shadow
			// read as a red curtain). Only its very edge, where rays bent
			// hardest, is lit by the photon ring just outside it; the "where
			// am I" cues are the ring, the disc
			// bending over and under, smeared stars and the infall.
			alpha = 1.0;
			swallowed = true;
			break;
		}
		if (travelled > back + reach * 1.6 || alpha > 0.97) {
			break;
		}
		if (!whole && r > calm) {
			float along = dot(p, d);
			if (along > 0.0 || r * r - along * along > calm * calm) break;
		}
		float dt = clamp(0.1 * r, 0.05, 1.8) * lc_step_scale;
		// Same bending law as the shots (Phenomena.advance_shot).
		vec3 L = cross(p, d);
		float c = dot(normalize(L + vec3(1e-6)), n);
		float m_eff = mix(ph_retro, ph_pro, (c + 1.0) * 0.5) / 3.0;
		float hh = dot(L, L);
		vec3 acc_g = -3.0 * m_eff * hh * p / pow(r, 5.0);
		acc_g += cross(n, p / r) * chi / (r * r * r);
		acc_g *= step(r, lens_reach) * (cam_inside ? 0.0 : 1.0);
		if (white) {
			acc += (1.0 - alpha) * outflow(p, r, dt);
		}
		if (!white) {
			// The disc is not a sheet: a hot haze puffs above and below it,
			// thicker further out (flared), so seen near edge-on it is a
			// broad glowing band with the far side's image bent over the
			// shadow, not a hairline (vision, hole approach v3).
			float hz = dot(p, n);
			float rp = length(p - n * hz);
			float H = 0.1 * rp + 0.2;
			if (rp > disc_in * 0.95 && rp < disc_out * 1.15 && (whole || abs(hz) < 3.5 * H)) {   // (higher up: 5 millionths)
				float v = exp(-(hz * hz) / (H * H));
				float tn = pow(disc_in / rp, 1.1);
				float edge_h = smoothstep(disc_in * 0.95, disc_in * 1.15, rp) * (1.0 - smoothstep(disc_out * 0.75, disc_out * 1.15, rp));
				vec3 tq = p * 0.9 + vec3(0.0, 0.0, TIME * spin * 0.6);
				float lumpy = 0.6 + 0.8 * vn3s(tq + vec3(seed));
				float dens = v * edge_h * tn * lumpy * dt * 0.55;
				dens *= mix(1.0, 0.3 * smoothstep(disc_in * 0.5, disc_out * 0.35, length(p - camm)), near_k);
				acc += (1.0 - alpha) * mix(warm, hot, clamp(tn * 1.2, 0.0, 1.0)) * brightness * dens * 0.35;
				alpha += (1.0 - alpha) * clamp(dens * 0.25, 0.0, 1.0);
			}
		}
		vec3 np = p + d * dt;
		d = normalize(d + acc_g * dt);
		float ns = dot(np, n);
		if (sign(ns) != sign(side)) {
			float k = side / (side - ns);
			vec4 e = disc(mix(p, np, k), n, d, camm, near_k);
			acc += (1.0 - alpha) * e.rgb * e.a;
			alpha += (1.0 - alpha) * e.a;
		}
		side = ns;
		p = np;
		travelled += dt;
	}
	// The disc's haze reaches past this square at its sides: it thins out
	// before the square ends, or the glow stops at an upright line.
	if (!swallowed) {
		vec2 sq = abs(UV * 2.0 - 1.0);
		float rim = 1.0 - smoothstep(0.72, 0.99, max(sq.x, sq.y));
		acc *= rim;
		alpha *= rim;
	}
	// Gravitational lensing: what lies behind (stars, ships, worlds) is seen
	// along the bent ray. Rays swallowed by the hole stay dark.
	vec3 bg = vec3(0.0);
	// Shots only bend within lens_reach (Phenomena.LENS_REACH), so the sky
	// is only seen bent there too: what you see is where shots go.
	float fade = (1.0 - smoothstep(0.55, 0.98, length(UV * 2.0 - 1.0))) * (1.0 - smoothstep(lens_reach * 0.7, lens_reach, sqrt(h2)));
	fade *= mix(1.0, 1.0 - smoothstep(5.4, 7.0, sqrt(h2)), tight);
	if (dot(partner, partner) > 1.0) {
		// Two holes: the screen copy holds no transparent things, so each
		// hole's lensed sky would wipe out the other hole. Each one bends
		// only the sky nearer to itself; its disc and shadow draw in full.
		vec3 q = cam - (v_centre + partner);
		float bp = length(cross(q, d0)) / rs;
		fade *= smoothstep(-1.5, 1.5, bp - sqrt(h2));
	}
	float hole_depth = -(VIEW_MATRIX * vec4(v_centre, 1.0)).z;
	if (lens > 0.0) {
		// Where the bent ray points, on screen. Rays bent out of the frame
		// (or right round behind the camera) show the sky they leave from,
		// so the lensed zone keeps the sky's brightness: no dark halo.
		vec3 vd = (VIEW_MATRIX * vec4(d, 0.0)).xyz;
		vec4 clip = PROJECTION_MATRIX * vec4(vd * 1000.0, 1.0);
		vec2 suv = clip.xy / clip.w * 0.5 + 0.5;
		vec2 off = max(max(-suv, suv - 1.0), vec2(0.0));
		float inside = clip.w > 0.0 ? 1.0 - smoothstep(0.0, 0.08, max(off.x, off.y)) : 0.0;
		suv = clamp(suv, vec2(0.001), vec2(0.999));
		vec3 own = lift(textureLod(screen_tex, SCREEN_UV, 0.0).rgb);
		// Only what lies BEHIND the hole is lensed: a ship or star in front
		// of it is seen straight, and never used as a lensed source.
		if (lin_depth(SCREEN_UV, INV_PROJECTION_MATRIX) < hole_depth) {
			fade = 0.0;
		}
		bool ok = lin_depth(suv, INV_PROJECTION_MATRIX) >= hole_depth;
		vec3 bent = ok ? mix(own, lift(textureLod(screen_tex, suv, 0.0).rgb), inside) : own;
		// Things right behind the hole (a companion star) stay whole:
		// screen-copy lensing can only move what is on screen, and a star
		// cut in half by its lensed copy reads as broken (G 19:03, 05).
		// The far sky is lensed; its light also feeds the photon ring.
		float own_depth = lin_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
		float keep = 1.0 - smoothstep(hole_depth + reach * rs * 0.5, hole_depth + reach * rs * 1.5, own_depth);
		bent = mix(bent, own, keep);
		bg = swallowed ? vec3(0.0) : bent;
		// Background stars seen along the bent ray, only where the bend is
		// strong (round the shadow): they slide along the ring as you move
		// and stretch into arcs, so the lens reads in motion.
		if (!swallowed && !white) {
			float bendw = smoothstep(0.02, 0.25, 1.0 - dot(d, d0)) * (1.0 - smoothstep(0.85, 0.98, length(UV * 2.0 - 1.0)));
			if (bendw > 0.0) {
				vec3 g = d * 70.0;
				vec3 gi = floor(g);
				float hs = h31(gi * 1.37);
				vec3 gc = gi + 0.5 + (vec3(h31(gi + 3.1), h31(gi + 7.7), h31(gi + 1.9)) - 0.5) * 0.6;
				float sd = length(g - gc);
				float star = step(0.9, hs) * (1.0 - smoothstep(0.02, 0.08, sd));
				bg += vec3(1.0, 0.94, 0.86) * star * bendw * (0.6 + 1.6 * fract(hs * 37.0));
			}
		}
	}
	vec3 disc_col = alpha > 0.001 ? acc / alpha : vec3(0.0);
	if (white) {
		// Emission without opacity (the outflow glows; it hides little).
		acc = acc / (1.0 + 0.35 * acc);
	}
	// The photon ring: light that skimmed the photon sphere and escaped
	// piles up in a thin bright ring round the shadow (whatever lies behind,
	// a star most of all, wrapped round it), so the shadow never reads as a
	// flat cut-out (G 19:03: "the visuals of the sun broke").
	float ring = 0.0;
	if (!swallowed && !white && !cam_inside) {
		float rph = 0.5 * (ph_pro + ph_retro);
		ring = exp(-pow((rmin - rph) / (0.1 * rph), 2.0)) + 0.35 * exp(-pow((rmin - rph) / (0.35 * rph), 2.0));
	}
	if (lens > 0.0) {
		float a = clamp(alpha, 0.0, 1.0);
		vec3 ring_c = vec3(1.0, 0.86, 0.68) * 0.4 * brightness + bg * 2.2;
		ALBEDO = bg * (1.0 - a) * (1.0 + 1.2 * ring) + acc + ring_c * ring * (1.0 - a);
		ALPHA = max(max(a, fade * lens), min(ring, 1.0) * 0.9);
	} else {
		ALBEDO = disc_col;
		ALPHA = clamp(alpha, 0.0, 1.0);
	}
}
