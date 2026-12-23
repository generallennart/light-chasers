shader_type spatial;
// A giant's zone (vision 20 Dec): the heat zone of a red giant / TZO, the
// radiation zone of a blue giant, shown in the world as a graded glow you fly
// into. Each pixel integrates the zone's strength along its ray inside the
// sphere (0 at the edge, 1 at the kill radius: same grading as the damage),
// stopping at the star's surface; a thin lip marks the edge so it can be
// judged from outside and from just inside. Heat = slow warm waves rising
// outward; radiation = fine cold grain drifting outward (never blinking).
// Two copies: cull_back from outside, cull_front from inside (ZoneEdge
// switches them), so ships in front of the zone stay clear of it.
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled, cull_back;

uniform float zone = 50000.0;     // edge radius (m)
uniform float kill = 20000.0;     // full strength here
uniform float body = 15000.0;     // the star's surface
uniform vec3 col_edge : source_color = vec3(0.78, 0.4, 0.17);
uniform vec3 col_deep : source_color = vec3(0.72, 0.2, 0.07);
uniform float kind = 0.0;         // 0 heat, 1 radiation
uniform float strength = 0.45;    // alpha at full depth
uniform float lip = 0.38;         // edge line alpha
uniform int samples = 10;
uniform float seed = 0.0;

varying vec3 lpos;

void vertex() {
	lpos = VERTEX;   // unit sphere, scaled by the node
}

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973) + seed);
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
float vn(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	vec3 c = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 o = CAMERA_POSITION_WORLD - c;
	vec3 d = normalize((MODEL_MATRIX * vec4(lpos, 1.0)).xyz - CAMERA_POSITION_WORLD);
	float b = dot(o, d);
	float cc = dot(o, o) - zone * zone;
	float h = b * b - cc;
	if (h <= 0.0) discard;
	float sh = sqrt(h);
	float t0 = max(-b - sh, 0.0);
	float t1 = -b + sh;
	// Stop at the star's surface.
	float hb = b * b - (dot(o, o) - body * body);
	if (hb > 0.0) {
		float ts = -b - sqrt(hb);
		if (ts > 0.0) t1 = min(t1, ts);
	}
	if (t1 <= t0) discard;
	float dt = (t1 - t0) / float(samples);
	float acc = 0.0;
	float deep = 0.0;
	float jit = hash(vec3(FRAGCOORD.xy, 3.0));
	for (int i = 0; i < 24; i++) {
		if (i >= samples) break;
		vec3 q = o + d * (t0 + (float(i) + jit) * dt);
		float r = length(q);
		float g = clamp(1.0 - (r - kill) / max(zone - kill, 1.0), 0.0, 1.0);   // 0 edge .. 1 kill
		vec3 u = q / max(r, 1.0);
		float n;
		if (kind < 0.5) {
			// Heat: broad waves rising outward (radial drift), soft.
			vec3 qs = q / zone;
			n = vn(qs * 9.0 - u * TIME * 0.05);
			n = 0.6 + 0.8 * n * vn(qs * 23.0 - u * TIME * 0.09 + 4.0);
		} else {
			// Radiation: fine grain streaming outward, a steady sparkle.
			n = vn(q / zone * 70.0 - u * TIME * 0.5);
			n = 0.6 + 0.9 * smoothstep(0.55, 0.95, n);
		}
		float w = g * g * (0.4 + 0.6 * g);       // gentle at the edge, strong deep in
		acc += w * n * dt;
		deep += w * g * dt;
	}
	float L = zone * 0.45;
	float a = 1.0 - exp(-acc / L * 2.2);
	float dk = deep / max(acc, 1e-3);
	vec3 col = mix(col_edge, col_deep, clamp(dk * 1.2, 0.0, 1.0));
	// The edge lip: strongest where the ray grazes the sphere (limb) seen
	// from outside, and as a faint wall when you are near it inside.
	float graze = 1.0 - clamp(sh / (zone * 0.35), 0.0, 1.0);
	float inside_near = clamp(1.0 - abs(length(o) - zone) / (zone * 0.04), 0.0, 1.0);
	float lp = lip * (pow(graze, 3.0) + 0.5 * inside_near * (1.0 - graze));
	lp *= kind < 0.5 ? 0.8 + 0.4 * vn(normalize(o + d * t0) * 30.0 + TIME * 0.1) : 0.75 + 0.5 * vn(normalize(o + d * t0) * 90.0 - TIME * 0.4);
	a = clamp(a * strength + lp * (1.0 - a), 0.0, 0.6);
	if (a < 0.003) discard;
	ALBEDO = mix(col_edge * 1.1, col, clamp(acc / L * 3.0, 0.0, 1.0));
	ALPHA = a;
}
