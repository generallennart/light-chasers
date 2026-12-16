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
}

void fragment() {
	float r = length(v_local.xz);
	float w = outer - inner;
	float u = (r - inner) / w;                  // 0 inner edge .. 1 outer edge
	float ang = atan(v_local.z, v_local.x);
	// Positions on the ring in band widths: noise is the same size all round.
	vec2 q = vec2(ang * r / w, u) + vec2(seed * 7.0, seed * 3.0 + layer * 0.37);
	// Ragged edges: the edges wander with noise.
	float edge = (fbm(q * vec2(1.3, 0.0) + 3.0) - 0.5) * 0.22;
	float prof = smoothstep(-0.02, 0.2, u + edge) * (1.0 - smoothstep(0.75, 1.02, u - edge));
	// Lanes: thin darker gaps and denser bands along the radius.
	float lanes = mix(0.55, 1.0, smoothstep(0.25, 0.7, fbm(vec2(u * 9.0, seed + layer))));
	// Clumps along the ring (the mining pockets read as thicker knots).
	float clumps = mix(0.45, 1.15, smoothstep(0.3, 0.75, fbm(q * vec2(0.9, 2.2))));
	float fine = mix(0.75, 1.0, fbm(q * 7.0));
	float dens = clamp(prof * lanes * clumps * fine, 0.0, 1.2);
	float near = smoothstep(w * 0.04, w * 0.35, length(VERTEX));
	ALBEDO = tint * mix(0.5, 1.15, dens);
	ALPHA = clamp(dens * opacity * near, 0.0, 1.0);
}
