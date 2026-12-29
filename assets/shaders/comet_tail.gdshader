shader_type spatial;
// Comet tail (space-big, vision: "one long tail pointing away from the star",
// readable from arrival). A camera-facing ribbon from the head (node origin)
// along MODEL_MATRIX x (the whole tail, world): world width where that is
// bigger, never thinner than min_px on screen. The drawn ribbon is the
// Volatiles skim zone (Gen.comet_tail_r). Fades when the camera is inside it
// so it never smears over the view. Compatibility-safe.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform float width_m = 400.0;     // half width at the tail end
uniform float root = 0.3;          // the width at the head, of that at the end
uniform float min_px = 3.0;
uniform vec3 tint = vec3(0.72, 0.86, 1.0);
uniform float energy = 1.7;
uniform float near_clip = 30.0;

varying float v_u;
varying float v_side;
varying float v_k;

void vertex() {
	vec3 h = MODEL_MATRIX[3].xyz;
	vec3 tv = MODEL_MATRIX[0].xyz;
	vec3 a = (VIEW_MATRIX * vec4(h, 1.0)).xyz;
	vec3 b = (VIEW_MATRIX * vec4(h + tv, 1.0)).xyz;
	float nz = -near_clip;
	float t0 = 0.0;
	float t1 = 1.0;
	if (a.z > nz && b.z <= nz) t0 = (nz - a.z) / (b.z - a.z);
	if (b.z > nz && a.z <= nz) t1 = (nz - a.z) / (b.z - a.z);
	float u = mix(t0, t1, VERTEX.x);
	vec3 p = mix(a, b, u);
	vec3 pa = mix(a, b, t0);
	vec3 pb = mix(a, b, t1);
	vec2 half_vp = 0.5 * VIEWPORT_SIZE / lc_px;
	vec4 ca = PROJECTION_MATRIX * vec4(pa, 1.0);
	vec4 cb = PROJECTION_MATRIX * vec4(pb, 1.0);
	vec2 d = (cb.xy / max(cb.w, 1e-3) - ca.xy / max(ca.w, 1e-3)) * half_vp;
	float dl = length(d);
	vec2 dir = dl > 1e-3 ? d / dl : vec2(1.0, 0.0);
	float depth = max(-p.z, 0.1);
	float mpp = 2.0 * depth / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float wm = width_m * mix(root, 1.0, u);
	float wpx = max(wm / mpp, min_px * mix(1.2, 4.5, u));
	vec4 c = PROJECTION_MATRIX * vec4(p, 1.0);
	vec2 sp = c.xy / max(c.w, 1e-3) * half_vp + vec2(-dir.y, dir.x) * VERTEX.y * wpx;
	POSITION = vec4(sp / half_vp * c.w, c.z, c.w);
	if (a.z > nz && b.z > nz) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
	v_u = u;
	v_side = VERTEX.y;
	// Inside the gas: thin it out (no smear), back by 4 widths.
	v_k = smoothstep(wm * 0.6, wm * 4.0, depth);
	// A ribbon thinner than its pixel floor is spread light: dim it so the
	// far tail stays a soft line, not a bright bar.
	v_k *= mix(0.75, 1.0, clamp(wm / mpp / max(min_px * mix(1.2, 4.5, u), 0.1), 0.0, 1.0));
}

float h1(float x) { return fract(sin(x * 127.1) * 43758.5453); }
float n1(float x) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h1(i), h1(i + 1.0), f); }

void fragment() {
	float s = abs(v_side);
	float across = exp(-s * s * 3.2);
	// Bright near the head, fading out to the end; gas streams outward.
	float along = pow(1.0 - v_u, 0.7) * smoothstep(0.0, 0.03, v_u + 0.01);
	float stream = 0.65 + 0.35 * n1(v_u * 18.0 - TIME * 0.25 + v_side * 1.7);
	float core = exp(-s * s * 18.0) * (1.0 - v_u) * 0.6;
	ALBEDO = tint * energy * v_k * (across * along * stream + core);
}
