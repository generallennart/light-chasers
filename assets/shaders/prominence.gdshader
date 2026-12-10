shader_type spatial;
// A solar prominence (art thread, G 2026-12-10: "liquid red stuff going out
// in spirals and bursting outward"): a tube of glowing plasma arching between
// two footpoints on a star (unit sphere, the node is scaled by the star's
// radius). The tube's shape is built here from uniforms, so StarActivity can
// grow it, hold it and let it erupt: the arch rises, writhes into a spiral,
// tears off its legs and flies out. Additive; the star body hides the far side.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec3 a_pt = vec3(1.0, 0.0, 0.0);   // footpoints, unit vectors
uniform vec3 b_pt = vec3(0.9, 0.3, 0.0);
uniform float height = 0.25;   // arch height, star radii
uniform float width = 0.02;    // tube radius, star radii
uniform float writhe = 0.0;    // spiral turns along the tube
uniform float erupt = 0.0;     // 0 calm .. 1 torn off and gone
uniform float life = 1.0;      // fade in/out
uniform vec3 tint = vec3(1.0, 0.35, 0.12);
uniform float strength = 1.6;
uniform float seed = 0.0;
uniform bool halo = false;     // the wide faint glow round the core tube

varying float s_along;
varying float s_around;

vec3 curve(float s) {
	vec3 base = normalize(mix(a_pt, b_pt, s));
	float arch = sin(3.14159265 * s);
	float e = erupt;
	float h = height * (1.0 + e * 2.5);
	vec3 p = base * (1.0 + h * pow(max(arch, 0.0), 0.75));
	vec3 chord = normalize(b_pt - a_pt + vec3(1e-4));
	vec3 up = normalize(a_pt + b_pt);
	vec3 side = normalize(cross(chord, up));
	// Calm: a gentle twist along the arch.
	float ph = s * 6.2831853 * writhe + TIME * 0.4 + seed;
	p += (side * cos(ph) + chord * sin(ph) * 0.5) * arch * h * 0.08;
	// Eruption: the B leg tears loose and is flung out and round, so the
	// plasma streams away from the star in a widening spiral arm.
	float tail = smoothstep(0.35, 1.0, s) * e;
	float fling = tail * tail * (1.0 + 7.0 * e);
	float sw = fling * 1.4 + TIME * 0.05;
	vec3 r = up * (1.0 + fling * 2.2) + (side * sin(sw) + chord * (cos(sw) - 1.0)) * fling * 0.9;
	p = mix(p, r * length(p) / max(length(up), 1e-3), clamp(tail * 1.3, 0.0, 1.0)) ;
	return p;
}

void vertex() {
	float s = UV.y;
	float th = UV.x * 6.2831853;
	vec3 c = curve(s);
	vec3 t = normalize(curve(min(s + 0.01, 1.0)) - curve(max(s - 0.01, 0.0)));
	vec3 n = normalize(cross(t, abs(t.y) < 0.95 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 b = cross(t, n);
	float arch = sin(3.14159265 * s);
	float w = width * (0.55 + 0.45 * arch + 2.5 * erupt * smoothstep(0.4, 1.0, s)) * (halo ? 3.2 : 1.0);
	vec3 dir = n * cos(th) + b * sin(th);
	VERTEX = c + dir * w;
	NORMAL = dir;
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
	// Threads of plasma draining down the legs and boiling along the arch.
	float flow = s_along < 0.5 ? s_along : 1.0 - s_along;
	float fil = vn(vec2(flow * 34.0 + TIME * 0.35, s_around * 5.0 + seed)) * 0.6
		+ vn(vec2(s_along * 90.0 - TIME * 0.5, s_around * 9.0)) * 0.4;
	fil = smoothstep(0.2, 0.85, fil);
	// Legs: rooted in the surface; the torn end frays into wisps.
	float ends = smoothstep(0.0, 0.03, s_along) * smoothstep(1.0, 1.0 - 0.03 - 0.5 * erupt, s_along);
	float fray = smoothstep(0.15 + 0.6 * erupt * s_along, 0.55 + 0.4 * erupt * s_along, vn(vec2(s_along * 20.0 - TIME * 0.6, s_around * 4.0 + 3.0)));
	ends *= mix(1.0, fray, erupt);
	float lum = core * (0.25 + 1.1 * fil) * ends * life * strength * (1.0 - 0.5 * erupt);
	vec3 col = mix(tint, vec3(1.0, 0.85, 0.6), fil * 0.35 * (1.0 - erupt));
	if (halo) {
		lum = pow(face, 2.5) * ends * life * strength * 0.22 * (1.0 - 0.6 * erupt);
		col = tint;
	}
	ALBEDO = col * lum;
}
