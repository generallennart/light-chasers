shader_type spatial;
// A solar prominence / coronal loop (art thread; G 2026-12-10: loops "have to
// form, fall, erupt and such dynamically"). Modelled on SDO/AIA 304 A and
// 171 A footage of active regions:
//  - FORM: flux emergence. The arch rises out of the surface and its two
//    footpoints drift apart as it grows (form 0 -> 1).
//  - FLOW: plasma siphons along the loop from one foot to the other.
//  - RAIN: coronal rain. Cool blobs condense near the loop top and fall down
//    both legs, speeding up as they go (gravity), splashing at the feet.
//  - SINK: a loop that loses its support drains and settles back down.
//  - ERUPT, mode 1: the flux rope kinks (twists into a helix), its top
//    accelerates outward and swells while the legs stay anchored; plasma
//    drains back down the legs (CME with a filament eruption).
//  - ERUPT, mode 2: one leg tears loose and is flung out into a spiral arm.
// The node is scaled by the star's radius (unit sphere = surface). Additive.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec3 a_pt = vec3(1.0, 0.0, 0.0);   // footpoints, unit vectors
uniform vec3 b_pt = vec3(0.9, 0.3, 0.0);
uniform float height = 0.25;   // full arch height, star radii
uniform float width = 0.02;    // tube radius, star radii
uniform float writhe = 0.0;    // calm twist turns along the tube
uniform float form = 1.0;      // 0 under the surface .. 1 fully risen
uniform float sink = 0.0;      // 0 standing .. 1 settled back down
uniform float erupt = 0.0;     // 0 calm .. 1 gone
uniform int mode = 1;          // 1 flux-rope eruption, 2 torn-leg spiral
uniform float rain = 0.5;      // coronal rain amount
uniform float flow = 1.0;      // siphon flow speed and direction (+ a->b)
uniform float life = 1.0;      // fade in/out
uniform vec3 tint = vec3(1.0, 0.35, 0.12);
uniform float strength = 1.6;
uniform float seed = 0.0;
uniform bool halo = false;     // the wide faint glow round the core tube
uniform float now_t = 0.0;     // the synced match clock x pace: the tube's shape (Phenomena.prominence_point)
uniform float pace = 1.0;      // big stars' loops move slower (Phenomena.prominence_pace)

varying float s_along;
varying float s_around;
varying float v_big;   // 0 normal .. 1 the tube fills much of the screen
varying float v_wm;    // tube radius in metres (near fade per fragment)

// Soft height ceiling (Phenomena.prom_cap): loops under knee are untouched,
// higher points ease toward max_reach and never pass it.
uniform float knee = 0.5;
uniform float max_reach = 0.7;
uniform float kink_h = 0.35;
vec3 cap(vec3 p) {
	float x = length(p) - 1.0;
	if (x <= knee) return p;
	float room = max_reach - knee;
	return normalize(p) * (1.0 + knee + room * (1.0 - exp(-(x - knee) / room)));
}

vec3 curve(float s) {
	vec3 mid = normalize(a_pt + b_pt);
	float fo = form;
	vec3 A = normalize(mix(mid, a_pt, 0.3 + 0.7 * fo));
	vec3 B = normalize(mix(mid, b_pt, 0.3 + 0.7 * fo));
	vec3 base = normalize(mix(A, B, s));
	float arch = sin(3.14159265 * s);
	float e = erupt;
	vec3 chord = normalize(B - A + vec3(1e-4));
	vec3 up = mid;
	vec3 side = normalize(cross(chord, up));
	float h = height * fo * (1.0 - 0.9 * sink);
	float hk = min(h, kink_h);   // the helix stays loop-sized however high the rope swells
	if (mode == 1) h = mix(h, max_reach * 1.3, e * e);   // swells up to the ceiling (Phenomena.prominence_point)
	vec3 p = base * (1.0 + h * pow(max(arch, 0.0), 0.75));
	// Calm writhe, plus the kink: as the rope erupts its twist turns into
	// a helix that bulges sideways out of the loop's plane.
	float kink = mode == 1 ? e : 0.0;
	float ph = s * 6.2831853 * (writhe + 0.75 * kink) + now_t * 0.4 + 2.5 * kink * kink + seed;   // Phenomena.PROM_KINK_TURN: by stage, never x clock
	p += (side * cos(ph) + chord * sin(ph) * 0.5) * arch * hk * (0.08 + 0.22 * kink);
	if (mode == 2) {
		// The B leg tears loose and is flung out and round: a spiral arm.
		float tail = smoothstep(0.35, 1.0, s) * e;
		float fling = tail * tail;   // 0..1: the leg swings out at most ~0.5 rad (Phenomena.prominence_point)
		float sw = fling * 0.5 + now_t * 0.02;
		vec3 r = up * (1.0 + fling * 0.9) + (side * sin(sw) + chord * (cos(sw) - 1.0)) * fling * 0.6;
		p = mix(p, r * length(p), clamp(tail * 1.3, 0.0, 1.0));
	}
	return cap(p);
}

void vertex() {
	float s = UV.y;
	float th = UV.x * 6.2831853;
	vec3 c = curve(s);
	vec3 t = normalize(curve(min(s + 0.01, 1.0)) - curve(max(s - 0.01, 0.0)));
	// Ring frame from the loop's own plane, never the star's Y axis: a
	// leg standing near the pole crossed |t.y| = 0.95 and the rings snapped
	// a quarter turn there, pinching the tube into a dark bow-tie band
	// (vision 2026-12-16). Blends smoothly only where a flung arm swings
	// out of the plane (and the ring only turns as fast as the tube itself turns).
	vec3 midv = normalize(a_pt + b_pt);
	vec3 sidev = normalize(cross(normalize(b_pt - a_pt + vec3(1e-4)), midv));
	vec3 pn = sidev - t * dot(t, sidev);   // the plane normal, squared to the tangent
	vec3 alt = midv - t * dot(t, midv);
	vec3 n = normalize(mix(alt, pn, smoothstep(0.05, 0.35, length(pn))));
	vec3 b = cross(t, n);
	float arch = sin(3.14159265 * s);
	float swell = mode == 1 ? 3.5 * erupt * erupt * arch : 2.5 * erupt * smoothstep(0.4, 1.0, s);
	float w = width * (0.55 + 0.45 * arch + swell) * (0.4 + 0.6 * form) * (halo ? 3.2 : 1.0);
	vec3 dir = n * cos(th) + b * sin(th);
	VERTEX = c + dir * w;
	NORMAL = dir;
	// Vision (meteor v3 clips): an erupting tube swelling past the camera
	// read as a screen-filling flash of shards. Fade a tube down to a faint
	// trace once its thickness on screen gets large or the camera is in it;
	// it stays drawn (drawn = harmful) but never floods the view.
	vec4 cv = MODELVIEW_MATRIX * vec4(c, 1.0);
	vec4 nv = MODELVIEW_MATRIX * vec4(c + n * w, 1.0);
	vec4 bv = MODELVIEW_MATRIX * vec4(c + b * w, 1.0);
	float wm = max(length(nv.xyz - cv.xyz), length(bv.xyz - cv.xyz));   // tube radius, metres
	float depth = max(-cv.z, 0.01);
	float wpx = wm * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y / (2.0 * depth);
	v_big = smoothstep(0.04, 0.16, wpx / VIEWPORT_SIZE.y);
	v_wm = wm;
	s_along = s;
	s_around = UV.x;
}

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float face = abs(dot(NORMAL, VIEW));
	float core = pow(face, 2.0);
	float s = s_along;
	// Siphon flow: threads streaming from one foot to the other.
	float fil = vn(vec2(s * 36.0 - (TIME * pace) * 2.2 * flow, s_around * 5.0 + seed)) * 0.6
		+ vn(vec2(s * 90.0 - (TIME * pace) * 3.5 * flow, s_around * 9.0)) * 0.4;
	fil = smoothstep(0.2, 0.85, fil);
	// Coronal rain: blobs condense near the top and fall down both legs,
	// accelerating; an eruption drains more of them back down.
	float blobs = 0.0;
	for (int k = 0; k < 6; k++) {
		float fk = float(k);
		float ph = fract((TIME * pace) * (0.16 + 0.05 * fract(fk * 0.37 + seed)) + fk * 0.173 + seed * 0.11);
		float d = 0.08 + 0.42 * ph * ph;            // from near the top to the foot
		float sb = (k % 2 == 0) ? 0.5 - d : 0.5 + d;
		float len = 0.012 + 0.03 * ph;              // stretched as they speed up
		float g = exp(-pow((s - sb) / len, 2.0));
		float lane = 0.5 + 0.5 * cos((s_around - fract(fk * 0.61)) * 6.2831853);
		blobs += g * (0.6 + 0.4 * lane) * smoothstep(0.0, 0.15, ph);
	}
	// Splash where the rain lands.
	float feet = exp(-pow(s / 0.04, 2.0)) + exp(-pow((1.0 - s) / 0.04, 2.0));
	// Legs rooted in the surface; a torn end frays into wisps.
	float e2 = mode == 2 ? erupt : 0.0;
	float ends = smoothstep(0.0, 0.03, s) * smoothstep(1.0, 1.0 - 0.03 - 0.5 * e2, s);
	float fray = smoothstep(0.15 + 0.6 * e2 * s, 0.55 + 0.4 * e2 * s, vn(vec2(s * 20.0 - (TIME * pace) * 0.6, s_around * 4.0 + 3.0)));
	ends *= mix(1.0, fray, e2);
	// An erupting rope thins as it swells (same mass, more volume).
	float thin = mode == 1 ? 1.0 - 0.75 * erupt * sin(3.14159265 * s) : 1.0 - 0.5 * erupt;
	float lum = core * (0.25 + 1.0 * fil + 1.6 * blobs * rain + 0.6 * feet * rain) * ends * life * strength * thin;
	vec3 col = mix(tint, vec3(1.0, 0.72, 0.5), clamp(fil * 0.2 + blobs * rain * 0.4, 0.0, 0.6) * (1.0 - erupt));
	if (halo) {
		lum = pow(face, 2.5) * ends * life * strength * 0.22 * thin * (1.0 + 0.5 * blobs * rain);
		col = tint;
	}
	// Soft cap: piled-up filaments + rain stay coloured instead of clipping white.
	lum = lum / (1.0 + 0.35 * lum);
	// Near the camera (within a few tube radii) fade per fragment: no sheet
	// sweeping over the view, whatever the triangle spans.
	float big = max(v_big, 1.0 - smoothstep(v_wm * 0.6, v_wm * 2.5, -VERTEX.z));
	ALBEDO = col * lum * (1.0 - 0.96 * big);
}
