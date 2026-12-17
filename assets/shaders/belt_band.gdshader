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

void fragment() {
	float r = length(v_local.xz);
	float w = outer - inner;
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
	float arcs = mix(0.06, 1.15, smoothstep(0.32, 0.68, fbm(q * 0.16 + vec2(seed * 3.0, layer * 0.2))));
	// Clumps along the ring (the mining pockets read as thicker knots).
	float clumps = mix(0.4, 1.25, smoothstep(0.35, 0.78, fbm(q * 1.4)));
	float fine = mix(0.65, 1.0, fbm(q * 7.0));
	float dens = clamp(prof * lanes * arcs * clumps * fine * 1.9, 0.0, 1.3);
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
