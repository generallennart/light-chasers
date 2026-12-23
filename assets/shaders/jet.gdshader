shader_type spatial;
// A microquasar's relativistic jet (art thread; reference SS 433). Built
// from the precession: matter leaves along the jet direction of the moment
// it was fired, so the far part of the jet lags behind and the jet traces
// a corkscrew on the precession cone. Core tube = the deadly radius; a
// faint wider sheath round it. Additive.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 axis = vec3(1.0, 0.0, 0.0);   // precession axis (unit)
uniform vec3 side = vec3(0.0, 0.0, 1.0);
uniform vec3 upv = vec3(0.0, 1.0, 0.0);
uniform float cone = 0.6;      // precession half-angle
uniform float phase = 0.0;     // precession angle now
uniform float lag = 0.9;       // radians the far end lags behind
uniform float sgn = 1.0;       // +1 / -1: the two opposite jets
uniform float len = 20000.0;   // metres
uniform float radius = 90.0;   // metres: the deadly core
uniform bool sheath = false;
uniform vec3 tint = vec3(0.55, 0.72, 1.0);
uniform float strength = 1.4;
uniform float seed = 0.0;
// 1 = this jet kills on touch (microquasar): solid light at its true width,
// along its whole length, never thinner than a few pixels from far away, and
// its cocoon still glows when you are inside it. 0 = harmless streamers.
uniform float deadly = 0.0;
uniform float hole_rs = 0.0;   // > 0: hide what lies behind the hole's shadow

varying vec3 v_world;
varying vec3 v_hole;

varying float s_along;
varying float s_around;

vec3 dir_at(float s) {
	float a = phase - lag * s;
	return sgn * normalize(axis * cos(cone) + (side * cos(a) + upv * sin(a)) * sin(cone));
}
vec3 centre(float s) { return dir_at(s) * s * len; }

void vertex() {
	float s = UV.y * UV.y;   // finer near the source
	float th = UV.x * 6.2831853;
	vec3 c = centre(s);
	vec3 t = dir_at(s);
	t = normalize(centre(s + 0.002) - centre(max(s - 0.002, 0.0)) + t * 1e-3);
	vec3 n = normalize(cross(t, abs(dot(t, upv)) < 0.95 ? upv : side));
	vec3 b = cross(t, n);
	// Both tubes grow out of a point at the hole (no cut-off tube end).
	// Sheath = the hot cocoon (Phenomena.JET_SHEATH x the core, where
	// shields burn), rippling with Kelvin-Helmholtz waves where the fast jet
	// shears against the gas it drills through.
	float kh = 1.0 + 0.22 * sin(s * 90.0 - TIME * 2.0 + th * 2.0 + seed) + 0.12 * sin(s * 37.0 - TIME * 1.1 + seed * 2.0);
	float w = sheath ? radius * 4.0 * (0.8 + 0.6 * s) * kh * smoothstep(0.0, 0.05, s) : radius * (0.25 + 0.75 * smoothstep(0.0, 0.03, s));
	if (deadly > 0.0) {
		// Least half width as a share of the half view height (core 2 px, cocoon
		// 7 px at 720 lines): only from about 25 km on, closer it is true size.
		float far = length((MODELVIEW_MATRIX * vec4(c, 1.0)).xyz) / abs(PROJECTION_MATRIX[1][1]);
		w = max(w, far * (sheath ? 0.02 : 0.0055) * smoothstep(0.0, 0.03, s));
	}
	vec3 d = n * cos(th) + b * sin(th);
	VERTEX = c + d * w;
	NORMAL = d;
	s_along = s;
	s_around = UV.x;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_hole = MODEL_MATRIX[3].xyz;
}

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	if (!FRONT_FACING && !(sheath && deadly > 0.0)) {
		discard;   // only the deadly cocoon shows its inside
	}
	float vis = 1.0;
	if (hole_rs > 0.0) {
		// Behind the black hole: the shadow (about 2.6 rs wide) hides it.
		vec3 cam = INV_VIEW_MATRIX[3].xyz;
		vec3 ray = normalize(v_world - cam);
		vec3 hc = v_hole - cam;
		float t = dot(hc, ray);
		float hide = (distance(v_world, cam) > t) ? 1.0 - smoothstep(hole_rs * 2.3, hole_rs * 2.9, length(hc - ray * t)) : 0.0;
		if (hide > 0.995) {
			discard;
		}
		vis = 1.0 - hide;
	}
	float face = abs(dot(NORMAL, VIEW));
	float s = s_along;
	// Knots: blobs of plasma racing outward, plus fine streaks.
	float k = vn(vec2(s * 60.0 - TIME * 1.2, 0.5)) * 0.65 + vn(vec2(s * 220.0 - TIME * 3.0, s_around * 6.0)) * 0.35;
	// Internal shocks: bright bullets fired out now and then (SS 433's jets
	// are strings of such "bullets"), riding out and fading.
	float bullets = 0.0;
	for (int i = 0; i < 5; i++) {
		float fi = float(i);
		float ph = fract(TIME * 0.045 + fi * 0.2 + seed * 0.07);
		bullets += exp(-pow((s - ph * 0.9) / (0.006 + 0.02 * ph), 2.0)) * (1.0 - ph);
	}
	k += bullets * 1.4;
	float fall = 0.3 + 0.7 * exp(-s * 3.5);
	float ends = smoothstep(0.0, 0.004, s) * (1.0 - smoothstep(0.55, 1.0, s));
	float lum;
	vec3 col;
	if (sheath) {
		float churn = vn(vec2(s * 40.0 - TIME * 0.6, s_around * 7.0 + seed)) * 0.6 + vn(vec2(s * 110.0 + TIME * 0.3, s_around * 13.0)) * 0.4;
		lum = pow(face, 2.6) * 0.22 * (0.4 + 1.0 * churn + 0.3 * bullets) * fall * ends * smoothstep(0.0, 0.06, s);
		col = mix(tint, vec3(0.55, 0.45, 1.0), s);
	} else {
		lum = pow(face, 1.8) * (0.35 + 0.9 * k) * fall * ends * 0.75;
		col = mix(vec3(1.0, 0.97, 0.95), tint, smoothstep(0.0, 0.15, s));
	}
	if (deadly > 0.0) {
		float on = smoothstep(0.0, 0.004, s);
		if (sheath) {
			// Blue haze round the beam, torn into streaks; both walls add up.
			float churn = vn(vec2(s * 90.0 - TIME * 1.2, s_around * 7.0 + seed));
			lum = pow(face, 1.6) * (0.13 + 0.2 * churn + 0.12 * min(bullets, 1.0)) * on * smoothstep(0.0, 0.03, s);
			col = vec3(0.3, 0.5, 1.0);
		} else {
			// The beam: white-hot, sharp edged, plasma racing outward in it.
			lum = smoothstep(0.0, 0.3, face) * (0.5 + 0.6 * min(k, 1.5)) * on;
			col = mix(vec3(0.55, 0.75, 1.0), vec3(1.0, 0.99, 0.97), smoothstep(0.1, 0.75, face));
			// The eye stops down as it passes close by: still the brightest thing
			// there, never a white sheet over half the view.
			lum *= mix(0.42, 1.0, smoothstep(250.0, 1400.0, length(VERTEX)));
		}
	}
	ALBEDO = col * lum * strength * vis;
}
