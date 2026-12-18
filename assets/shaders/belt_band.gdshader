shader_type spatial;
// System asteroid belt (space-big, galaxy "belt" feature): a wide flat band of
// lit grit round the star, readable from arrival (gates look down 15-25 deg).
// Brightness = density (thicker dust is lighter), lanes along the radius,
// uneven clumps along the ring, soft ragged edges. Thins out near the camera
// so flying through it never paints a sheet over the view (the real rocks
// and the speck layer take over there). Compatibility-safe.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float inner = 20000.0;   // m (plane mesh in metres, centred on the star)
uniform float outer = 30000.0;
uniform vec3 tint = vec3(0.74, 0.66, 0.56);
uniform float opacity = 0.5;
uniform float seed = 0.0;
uniform float layer = 0.0;       // -1..1: stacked sheets differ a little
// Shattered belt (QA r11, variety's BeltField arcs): 0 = an ordinary ring.
// arc_data[i] = (start angle atan2(z, x), length rad, radial shift m, 0).
uniform int arc_n = 0;
uniform vec4 arc_data[4];

varying vec3 v_local;
varying vec3 v_cam;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float s = 0.0, w = 0.55;
	for (int i = 0; i < 4; i++) { s += vnoise(p) * w; p = p * 2.07 + vec2(13.1, 7.7); w *= 0.5; }
	return s;
}

void vertex() {
	v_local = VERTEX;
	v_cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

// Which arc this angle is on: x = mask (ragged broken ends), y = radial
// shift, z = how near a broken end (1 at the end, 0 mid-arc).
vec3 arc_at(vec2 xz, float u_raw) {
	float ang = mod(atan(xz.y, xz.x), 6.2831853);
	vec3 best = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		if (i >= arc_n) break;
		vec4 a = arc_data[i];
		float into = mod(ang - a.x + 0.25, 6.2831853) - 0.25;   // radians past the start (negative just before it)
		// Jagged ends: the break wanders with the radius and in chunks, so it
		// is a torn edge, not a clean cut.
		float j0 = (fbm(vec2(u_raw * 5.0, float(i) * 3.1 + 1.0)) - 0.5) * 0.16 + (vnoise(vec2(u_raw * 23.0, float(i) * 7.0)) - 0.5) * 0.05;
		float j1 = (fbm(vec2(u_raw * 5.0, float(i) * 3.1 + 9.0)) - 0.5) * 0.16 + (vnoise(vec2(u_raw * 23.0, float(i) * 7.0 + 4.0)) - 0.5) * 0.05;
		j0 *= 2.2; j1 *= 2.2;
		float m = smoothstep(-0.01, 0.012, into + j0) * smoothstep(-0.01, 0.012, a.y - into + j1);
		float end_d = min(into + j0, a.y - into + j1);
		float endness = 1.0 - smoothstep(0.0, 0.3, end_d);
		// Near a break the band comes apart into separate chunks with dark
		// cracks between them (torn, not tapered).
		float chunk = smoothstep(0.42, 0.5, vnoise(vec2(u_raw * 7.0 + float(i) * 5.0, (into + float(i)) * 16.0)));
		m *= mix(1.0, chunk, endness * 0.95);
		if (m > best.x) {
			best = vec3(m, a.z, endness);
		}
	}
	return best;
}

void fragment() {
	float w = outer - inner;
	vec3 arc = vec3(1.0, 0.0, 0.0);
	if (arc_n > 0) {
		arc = arc_at(v_local.xz, (length(v_local.xz) - inner) / w);
		if (arc.x <= 0.001) discard;
	}
	float r = length(v_local.xz) - arc.y;
	float u = (r - inner) / w;                  // 0 inner edge .. 1 outer edge
	// Positions on the ring in band widths: noise is the same size all round.
	// Noise on the plane itself (in band widths): no seam where the angle wraps.
	vec2 q = v_local.xz / w + vec2(seed * 7.0, seed * 3.0 + layer * 0.37);
	// Ragged edges that wander a lot along the ring (no clean ellipse).
	float edge_i = (fbm(q * 1.1 + 3.0 + layer) - 0.5) * 0.5 + (fbm(q * 4.0 + 9.0) - 0.5) * 0.2;
	float edge_o = (fbm(q * 0.9 + 17.0 - layer) - 0.5) * 0.5 + (fbm(q * 3.7 + 4.0) - 0.5) * 0.2;
	float prof = smoothstep(0.0, 0.28, u - edge_i) * (1.0 - smoothstep(0.68, 1.0, u + edge_o));
	// Lanes that wobble with the angle (gaps are not perfect circles).
	float uw = u + (fbm(q * 0.6 + 21.0) - 0.5) * 0.25;
	float lanes = mix(0.3, 1.0, smoothstep(0.3, 0.68, fbm(vec2(uw * 8.0, seed + layer * 0.5))));
	// Arcs: long stretches of the ring thin out and fade, others are thick.
	float arcs = mix(arc_n > 0 ? 0.55 : 0.06, 1.15, smoothstep(0.32, 0.68, fbm(q * 0.16 + vec2(seed * 3.0, layer * 0.2))));
	// Clumps along the ring (the mining pockets read as thicker knots).
	float clumps = mix(0.4, 1.25, smoothstep(0.35, 0.78, fbm(q * 1.4)));
	float fine = mix(0.65, 1.0, fbm(q * 7.0));
	// Shattered: torn ends are thick with broken rock (lighter), the gaps empty.
	float ends = 1.0 + 0.6 * arc.z * smoothstep(0.4, 0.7, fbm(q * 3.0 + 5.0));
	float dens = clamp(prof * lanes * arcs * clumps * fine * 1.9 * ends, 0.0, 1.3) * arc.x;
	// Thins only right round the camera, so beside the belt the band still
	// shows above or below you (vision r5); the rocks take over there.
	float near = smoothstep(w * 0.005, w * 0.06, length(VERTEX));
	// Seen along the ring (low gates, match views) the three sheets would
	// stack into one smooth bright band: thin the sheets at grazing angles
	// and keep the detail (vision step 1c: same look as from above).
	float ndv = abs(dot(normalize(VERTEX), normalize(NORMAL)));
	float graze = mix(0.4, 1.0, smoothstep(0.02, 0.35, ndv));
	ALBEDO = tint * mix(0.4, 0.95, dens) * mix(0.75, 1.0, graze);
	// Near the band's own plane the sheet would read as a floor or ceiling
	// with a straight edge (vision step 1 final): fade it out there; the
	// boulders and gravel carry the belt. From afar it is unchanged.
	float cr = length(v_cam.xz);
	float off_band = max(max(inner - cr, cr - outer), 0.0);
	float near_band = 1.0 - smoothstep(w * 0.5, w * 1.5, off_band);
	float plane_k = smoothstep(w * 0.1, w * 0.45, abs(v_cam.y));
	ALPHA = clamp(dens * opacity * near * graze * mix(1.0, plane_k, near_band), 0.0, 0.85);
}
