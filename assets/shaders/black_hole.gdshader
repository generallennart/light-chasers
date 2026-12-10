shader_type spatial;
// Black hole with a lensed accretion disc (art thread, G 2026-12-10:
// "make it all look sick"). A camera-facing quad; each pixel traces its
// light ray backwards through the hole's bent space (Schwarzschild photon
// paths, units of the horizon radius rs), so the far side of the disc shows
// above and below the shadow and a thin photon ring hugs the dark centre.
// The disc's inner edge is the point of no return (gameplay kill radius).
// Compatibility-safe: one quad, bounded loop, no screen texture.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float rs = 180.0;          // horizon radius, metres
uniform float disc_in = 3.5;       // in rs
uniform float disc_out = 12.0;     // in rs
uniform float reach = 16.0;        // quad half size, in rs
uniform vec3 hot = vec3(1.0, 0.86, 0.62);
uniform vec3 warm = vec3(1.0, 0.42, 0.12);
uniform float brightness = 2.2;    // HDR at the inner edge (clarity <= ~3)
uniform float spin = 0.25;         // disc swirl speed
uniform float seed = 0.0;
uniform float kill_line = 0.0;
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

// Disc emission at point q (in rs, disc plane), seen along direction d.
vec4 disc(vec3 q, vec3 n, vec3 d) {
	float r = length(q);
	if (r < disc_in || r > disc_out) {
		return vec4(0.0);
	}
	// Angle around the hole in the disc plane.
	vec3 ax = normalize(abs(n.y) < 0.9 ? cross(n, vec3(0, 1, 0)) : cross(n, vec3(1, 0, 0)));
	vec3 ay = cross(n, ax);
	float ang = atan(dot(q, ay), dot(q, ax));
	// Inner parts orbit faster (Kepler): streaks wind up into spirals.
	float rot = ang + TIME * spin * pow(disc_in / r, 1.5) * 3.0;
	float a1 = rot / 6.2831853;
	float streak = vnp(vec2(a1 * 28.0, r * 1.7 + seed), 28.0) * 0.55 + vnp(vec2(a1 * 70.0, r * 4.5 - seed), 70.0) * 0.3 + vnp(vec2(a1 * 9.0, r * 0.6), 9.0) * 0.35;
	float t = pow(disc_in / r, 0.9);
	vec3 col = mix(warm, hot, smoothstep(0.25, 0.9, t));
	// Doppler beaming: the side swinging toward you burns brighter.
	vec3 vel = normalize(cross(n, q));
	float dop = 1.0 + 0.55 * dot(vel, -d);
	float edge_in = smoothstep(disc_in, disc_in * 1.12, r);
	float edge_out = 1.0 - smoothstep(disc_out * 0.55, disc_out, r);
	float lum = brightness * t * (0.35 + streak) * dop * dop * edge_in;
	float a = clamp((0.35 + 0.65 * streak) * edge_in * edge_out * (0.55 + 0.45 * t), 0.0, 0.95);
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
	// Only rays that come near enough need tracing.
	vec3 acc = vec3(0.0);
	float alpha = 0.0;
	float h2 = dot(cross(p, d), cross(p, d));
	float side = dot(p, n);
	float travelled = 0.0;
	for (int i = 0; i < 140; i++) {
		float r = length(p);
		if (r < 1.0) {
			if (white) {
				// The throat: churning blue-white light pouring out.
				float sw = vnp(vec2(atan(p.z, p.x) / 6.2831853 * 24.0 + TIME * 0.2, p.y * 3.0 + seed), 24.0);
				acc += (1.0 - alpha) * mix(warm, hot, sw) * brightness * (0.45 + 0.35 * sw);
			}
			alpha = 1.0;   // swallowed: the shadow
			break;
		}
		if (travelled > back + reach * 1.6 || alpha > 0.97) {
			break;
		}
		float dt = clamp(0.12 * r, 0.03, 0.9);
		// Photon bending: a = -1.5 h^2 p / r^5 (rs = 1).
		vec3 acc_g = -1.5 * h2 * p / pow(r, 5.0);
		vec3 np = p + d * dt;
		d = normalize(d + acc_g * dt);
		float ns = dot(np, n);
		if (sign(ns) != sign(side)) {
			float k = side / (side - ns);
			vec4 e = disc(mix(p, np, k), n, d);
			acc += (1.0 - alpha) * e.rgb * e.a;
			alpha += (1.0 - alpha) * e.a;
		}
		side = ns;
		p = np;
		travelled += dt;
	}
	ALBEDO = alpha > 0.001 ? acc / alpha : vec3(0.0);
	ALPHA = clamp(alpha, 0.0, 1.0);
}
