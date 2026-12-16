shader_type spatial;
// Cloud lobes as real volumes (space-big, vision r2: at this size the shell
// look read as solid eggs). A short ray march through the lobe's unit sphere;
// the density lives in CLOUD space (shared by all lobes of one cloud), so
// overlapping lobes have no seams and there is no traceable outline: density
// falls off into wisps and filaments, with holes and dark lanes you see stars
// through and bright knots off centre. The core stays dense: the effect
// (CloudShape.inside, 0.92 of each lobe) is honest where it counts.
// form: 0 clumped, 1 torn, 2 sheet, 3 streaked. Brightness = density
// (never hue alone, G). Back faces only: one march per pixel, also inside.
render_mode unshaded, cull_front, depth_draw_never, blend_mix, fog_disabled;

uniform vec4 tint : source_color = vec4(0.5, 0.4, 0.3, 1.0);
uniform float density = 0.35;
uniform float speed = 0.01;
uniform float flicker = 0.0;
uniform float seed = 0.0;
uniform float form = 0.0;
uniform float wisp = 0.0;        // thin streamer lobe
uniform int steps = 8;
uniform vec3 lobe_c = vec3(0.0); // lobe centre in cloud space / cloud radius
uniform vec3 lobe_x = vec3(1.0, 0.0, 0.0);   // lobe basis columns / cloud radius
uniform vec3 lobe_y = vec3(0.0, 1.0, 0.0);
uniform vec3 lobe_z = vec3(0.0, 0.0, 1.0);
uniform float ns = 3.4;
// Value noise from a tiling 32^3 RGBA texture (4 independent channels, one
// fetch each): far cheaper than hashed noise (vision r2 asked the cost).
uniform sampler3D noise_tex : repeat_enable, filter_linear;
// Inside (vision r2): a clear pocket round the camera, so a pilot inside sees
// ships and shots near him and the cloud as walls and banks further out.
uniform float near_from = 1200.0;
uniform float near_to = 6000.0;          // noise scale in cloud radii

float hash(vec3 p) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float noise(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1,0,0)), f.x), mix(hash(i + vec3(0,1,0)), hash(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(hash(i + vec3(0,0,1)), hash(i + vec3(1,0,1)), f.x), mix(hash(i + vec3(0,1,1)), hash(i + vec3(1,1,1)), f.x), f.y), f.z);
}

varying vec3 obj;
varying vec3 cam_obj;
void vertex() {
	obj = VERTEX;
	cam_obj = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

// Density at lobe point q (|q| <= 1).
vec4 tn(vec3 p) { return texture(noise_tex, p * (1.0 / 32.0)); }

float dens(vec3 q, out float knot, out float haze) {
	vec3 c = lobe_c + lobe_x * q.x + lobe_y * q.y + lobe_z * q.z;   // cloud space
	vec3 p = c * ns + vec3(seed, seed * 0.61, seed * 0.37) + vec3(TIME * speed);
	if (form > 2.5) p *= vec3(0.45, 1.3, 1.3);                       // streaked
	vec4 lo = tn(p * 0.5 + 3.1);
	vec3 w = lo.rgb - 0.5;
	vec3 pw = p + w * 1.6;
	float n1 = tn(pw).r;
	vec4 mid = tn(pw * 2.1 + 5.0);
	float n2 = mid.g;
	float n3 = tn(pw * 4.3 + 9.0).b;
	float d = n1 * 0.55 + n2 * 0.3 + n3 * 0.15;
	float ridge = 1.0 - abs(2.0 * n2 - 1.0);                         // filaments
	float r = length(q) + (w.x + w.y) * 0.45;
	// Falls off into wisps; nothing reaches a clean edge.
	float base = 1.0 - smoothstep(0.4, 1.08, r);
	if (form > 1.5 && form < 2.5) base *= 1.0 - smoothstep(0.35, 0.95, abs(q.y) + w.z * 0.4);   // sheet
	float torn = step(0.5, form) * step(form, 1.5);
	// Holes and lanes everywhere, fewer in the core (the effect is honest
	// there); the outer half breaks into filaments.
	float th = mix(0.5, 0.56, torn) - base * 0.14;
	float v = smoothstep(th - 0.06, th + 0.3, d + ridge * mix(0.1, 0.22, torn) * (1.0 - base * 0.5));
	knot = smoothstep(0.62, 0.8, lo.a) * base;
	// Haze (vision r2: the edge must be honest): a faint veil that holds out
	// to the effect edge (SOFT 0.92) and only then frays, with an uneven
	// frayed rim (noise) so no clean outline shows.
	float hz = 1.0 - smoothstep(0.8, 1.0, length(q) + (w.x - w.z) * 0.22 - (n3 - 0.5) * 0.12);
	haze = hz * (0.18 + 0.32 * ridge * n2) * mix(1.0, 0.6, wisp);
	// Filaments: thin bright strands, strongest in the outer half.
	float f2 = 1.0 - abs(2.0 * mid.a - 1.0);
	float fil = pow(f2, 7.0) * (1.0 - smoothstep(0.75, 1.15, r)) * (1.0 - base * 0.6);
	return max(v * mix(base, sqrt(base), 0.5), fil * 0.75) * mix(1.0, 0.5, wisp);
}

void fragment() {
	vec3 ro = cam_obj;
	vec3 rd = normalize(obj - cam_obj);
	float b = dot(ro, rd);
	float cc = dot(ro, ro) - 1.0;
	float h = b * b - cc;
	if (h <= 0.0) discard;
	h = sqrt(h);
	float t0 = max(-b - h, 0.0);
	float t1 = -b + h;
	if (t1 <= t0) discard;
	// Skip the clear pocket round the camera (inside: all steps go where
	// there is something to see).
	float wscale = length(mat3(MODEL_MATRIX) * rd);
	t0 = max(t0, near_from / max(wscale, 1e-3));
	if (t1 <= t0) discard;
	// Inside a lobe every pixel marches it: fewer steps there (cost, vision r2).
	int n = cc < 0.0 ? max(steps * 3 / 5, 4) : steps;
	float dt = (t1 - t0) / float(n);
	float jit = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float acc = 0.0;
	float kacc = 0.0;
	vec3 col = vec3(0.0);
	// Optical depth per unit of lobe radius, so big and small lobes match.
	for (int i = 0; i < 16; i++) {
		if (i >= n) break;
		vec3 q = ro + rd * (t0 + (float(i) + jit) * dt);
		float wd = length((MODEL_MATRIX * vec4(q, 1.0)).xyz - CAMERA_POSITION_WORLD);
		float pocket = smoothstep(near_from, near_to, wd);
		float knot;
		float hz;
		float d = dens(q, knot, hz);
		// Haze opacity per step, not per metre: as visible at the rim of the
		// region as across its middle (the edge reads where the effect ends).
		float a = clamp(((d * d * 2.1 + d * 0.4) * density * dt + hz * density * 1.6 / float(n)) * pocket, 0.0, 1.0);
		d = max(d, hz * 0.6);
		vec3 c = tint.rgb * (0.35 + 1.0 * d + 0.9 * knot);
		col += (1.0 - acc) * a * c;
		kacc += (1.0 - acc) * a * knot;
		acc += (1.0 - acc) * a;
		if (acc > 0.97) break;
	}
	if (flicker > 0.0) {
		// Lightning: the bright knots flash now and then (whole cloud clock).
		float f = step(0.93, noise(vec3(TIME * 7.0, seed, 0.5)));
		col += vec3(0.75, 0.85, 1.0) * f * flicker * kacc;
	}
	ALBEDO = col / max(acc, 1e-3);
	ALPHA = clamp(acc, 0.0, 0.82);
}
