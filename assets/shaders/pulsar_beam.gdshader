shader_type spatial;
// A pulsar's sweeping beam (art thread): a flattened tube of light along
// local +X whose bright core is exactly the deadly strip (half width w,
// half height h); a faint wider halo round it. Starts inside the star,
// fades out slowly far away (no cut ends), pulses race outward.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform float len = 20000.0;
uniform float w = 40.0;
uniform float h = 200.0;
uniform vec2 share = vec2(0.0);   // the fan: half width and height per metre of way out
uniform float top = 1.0e9;         // half height at most
uniform float inside = 0.2;      // from within or right beside it: a dim veil, no flash
uniform float grow = 1.0;      // cross-section scale (halo > 1)
uniform float spread = 0.6;    // how much wider the far end gets (halo only)
uniform vec3 tint = vec3(0.85, 0.9, 1.0);
uniform float strength = 1.0;
uniform float seed = 0.0;

varying float s_along;
varying float s_around;
varying vec3 v_local;
varying vec3 v_cam;

void vertex() {
	float s = UV.y;
	float th = UV.x * 6.2831853;
	float g = grow * (1.0 + spread * s);
	float hs = clamp(s * len * share.y, h, top);
	float ws = max(w, s * len * share.x);
	VERTEX = vec3(s * len, sin(th) * hs * g, cos(th) * ws * g);
	NORMAL = normalize(vec3(0.0, sin(th) / hs, cos(th) / ws));
	s_along = s;
	s_around = UV.x;
	v_local = VERTEX;
	v_cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float h11(float x) { return fract(sin(x * 78.233 + seed) * 43758.5453); }
float n1(float x) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h11(i), h11(i + 1.0), f); }

void fragment() {
	float s = s_along;
	// Soft like a glowing gas: how close does this view ray pass to the
	// beam's axis (in units of the beam's own half size)? No hard edges
	// from any side.
	float g = grow * (1.0 + spread * s);
	vec2 sc = vec2(clamp(s * len * share.y, h, top), max(w, s * len * share.x)) * g;
	vec2 P = v_local.yz / sc;
	vec2 D = (v_local.yz - v_cam.yz) / sc;
	float dl = length(D);
	float dmin = dl > 1e-4 ? abs(P.x * D.y - P.y * D.x) / dl : length(P);
	float core = pow(max(1.0 - dmin * dmin, 0.0), 2.0);
	// Radio pulses: soft brighter stretches flowing outward.
	float p = n1(s * 26.0 - TIME * 2.2) * 0.6 + n1(s * 71.0 - TIME * 5.0) * 0.4;
	float ends = smoothstep(0.0, 0.03, s) * (1.0 - smoothstep(0.35, 1.0, s));
	float fall = 0.45 + 0.55 * exp(-s * 2.5);
	float cx = max(v_cam.x, 0.0);
	float near = length(v_cam.yz / vec2(clamp(cx * share.y, h, top), max(w, cx * share.x)));
	core *= mix(inside, 1.0, smoothstep(1.5, 7.0, near));
	ALBEDO = tint * core * (0.6 + 0.8 * p) * ends * fall * strength;
}
