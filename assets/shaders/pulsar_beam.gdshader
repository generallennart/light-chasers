shader_type spatial;
// A pulsar's sweeping beam (art thread): a flattened tube of light along
// local +X whose bright core is exactly the deadly strip (half width w,
// half height h); a faint wider halo round it. Starts inside the star,
// fades out slowly far away (no cut ends), pulses race outward.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform float len = 20000.0;
uniform float w = 40.0;
uniform float h = 200.0;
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
	VERTEX = vec3(s * len, sin(th) * h * g, cos(th) * w * g);
	NORMAL = normalize(vec3(0.0, sin(th) / h, cos(th) / w));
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
	vec2 sc = vec2(h * g, w * g);
	vec2 P = v_local.yz / sc;
	vec2 D = (v_local.yz - v_cam.yz) / sc;
	float dl = length(D);
	float dmin = dl > 1e-4 ? abs(P.x * D.y - P.y * D.x) / dl : length(P);
	float core = pow(max(1.0 - dmin * dmin, 0.0), 2.0);
	// Radio pulses: soft brighter stretches flowing outward.
	float p = n1(s * 26.0 - TIME * 2.2) * 0.6 + n1(s * 71.0 - TIME * 5.0) * 0.4;
	float ends = smoothstep(0.0, 0.03, s) * (1.0 - smoothstep(0.35, 1.0, s));
	float fall = 0.45 + 0.55 * exp(-s * 2.5);
	ALBEDO = tint * core * (0.6 + 0.8 * p) * ends * fall * strength;
}
