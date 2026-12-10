shader_type spatial;
// A star being eaten (art thread, G 2026-12-10: "the stuff being eaten
// can't just hop in"): gas torn off the star's near side stretches into a
// thick arm, swings round the hole ahead of the star, thins, breaks into
// clumps and is wound into the disc. Built in the star's local frame.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec3 hole = vec3(-5000.0, 0.0, 0.0);   // hole centre, star-local
uniform vec3 e2 = vec3(0.0, 0.0, 1.0);        // swing direction (the disc's sense)
uniform vec3 disc_n = vec3(0.0, 1.0, 0.0);    // the disc's normal: the stream settles into its plane
uniform float r_star = 500.0;
uniform float r_end = 1500.0;                  // where it joins the disc
uniform float sweep = 3.6;                     // radians it swings round
uniform float thick = 0.45;                    // width at the star, in r_star
uniform vec3 hot = vec3(1.0, 0.9, 0.75);
uniform vec3 warm = vec3(1.0, 0.5, 0.2);
uniform float strength = 2.2;
uniform float seed = 0.0;

varying float s_along;
varying float s_around;

vec3 curve(float s) {
	vec3 e1 = normalize(-hole);           // hole -> star
	float D = length(hole);
	float u = 1.0 - pow(1.0 - s, 2.2);    // falls fast, then winds slowly
	float rho = mix(D - r_star * 0.85, r_end, u);
	float phi = sweep * pow(s, 0.8);
	vec3 p = hole + rho * (e1 * cos(phi) + e2 * sin(phi));
	// Puffs up a little out of the plane, then settles into the disc's own
	// plane (which may be tilted from the orbit) as it reaches the rim.
	p += cross(e1, e2) * sin(s * 3.14159) * r_star * 0.25;
	vec3 q = p - hole;
	p -= disc_n * dot(q, disc_n) * smoothstep(0.35, 1.0, s);
	return p;
}

void vertex() {
	float s = UV.y;
	float th = UV.x * 6.2831853;
	vec3 c = curve(s);
	vec3 t = normalize(curve(min(s + 0.01, 1.0)) - curve(max(s - 0.01, 0.0)));
	vec3 nn = normalize(cross(t, cross(normalize(-hole), e2)));
	vec3 b = cross(t, nn);
	// Fat where it leaves the star, a thin ribbon by the hole, flattening
	// into the disc plane.
	// A neck where gas leaves the star (the tidal point), swelling as it
	// spreads, then thinning to a ribbon by the hole.
	float w = r_star * thick * (0.35 + 0.65 * smoothstep(0.0, 0.12, s)) * (1.0 - 0.7 * smoothstep(0.15, 0.8, s));
	vec3 d = nn * cos(th) + b * sin(th) * (1.0 - 0.6 * s);
	VERTEX = c + d * w;
	NORMAL = normalize(d);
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
	float s = s_along;
	// Gas flowing toward the hole, breaking into clumps as tides pull.
	float f1 = vn(vec2(s * 24.0 - TIME * 0.6, s_around * 4.0));
	float f2 = vn(vec2(s * 70.0 - TIME * 1.4, s_around * 9.0 + 5.0));
	float lumps = f1 * 0.65 + f2 * 0.35;
	float brk = smoothstep(0.25, 0.9, s);
	float mask = mix(1.0, smoothstep(0.35 + 0.2 * brk, 0.7, lumps), brk);
	float ends = smoothstep(0.0, 0.02, s) * (1.0 - smoothstep(0.9, 1.0, s));
	// The hot spot where the stream slams into the disc rim.
	float spot = exp(-pow((s - 0.93) / 0.05, 2.0)) * (0.8 + 0.4 * sin(TIME * 3.0 + seed));
	float heat = smoothstep(0.2, 1.0, s);
	vec3 col = mix(warm, hot, heat);
	float lum = pow(face, 1.3) * (0.4 + 0.9 * lumps) * mask * ends * (0.6 + 0.9 * heat) * strength;
	ALBEDO = col * lum + hot * spot * pow(face, 0.8) * strength * 0.9;
}
