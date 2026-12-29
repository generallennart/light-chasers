shader_type spatial;
// Hit flash (art thread): a camera-facing burst of light, white-hot in the
// middle, the shooter's colour around it, with a few short spikes that
// shoot out and die. Additive, no edge anywhere (G: "just circles").
// Clarity: HDR <= ~3, gone in <= 0.4 s. min_px keeps it a few pixels wide
// at range so a far hit still registers; min_px_per_m makes that smallest
// size grow with the hit, so far away a rocket still beats a laser.
render_mode unshaded, blend_premul_alpha, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec3 tint = vec3(1.0, 0.6, 0.25);
uniform float t = 0.0;          // 0 .. 1 over the flash
uniform float seed = 0.0;
uniform float energy = 2.2;
uniform float spikes = 1.0;     // 0 = soft bloom only (shield, miss)
uniform float min_px = 3.0;     // smallest on-screen radius, pixels
uniform float min_px_per_m = 0.9;   // added to it per metre of true radius
uniform float min_px_max = 8.0;     // and never more than this
// Never a white-out (QA r11, flash rule): ArtFx.impact_flash sets this from
// how much of the view the burst covers (own ship's jump arrival, a hit at the
// camera): a burst filling the screen becomes a soft glow, not white.
uniform float near_dim = 1.0;

varying float grow;
varying float far;

void vertex() {
	// Billboard, then keep at least min_px pixels of radius.
	float s = length(MODEL_MATRIX[0].xyz);
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec4 vc = VIEW_MATRIX * vec4(centre, 1.0);
	float d = max(-vc.z, 0.1);
	float px = 2.0 * d / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float r = max(s, min(min_px + min_px_per_m * s, min_px_max) * px);
	grow = r / max(s, 0.001);
	far = smoothstep(80.0, 200.0, d) * (1.0 - smoothstep(14.0, 28.0, r / px));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(r, 0, 0, 0), vec4(0, r, 0, 0), vec4(0, 0, r, 0), vec4(0, 0, 0, 1));
	// Pull it toward the camera a little so the hull doesn't cut it in half.
	MODELVIEW_MATRIX[3].z += min(r * 0.6, d * 0.5);
}

float h(float x) { return fract(sin(x * 78.233 + seed * 13.7) * 43758.5453); }

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	if (r > 1.0) discard;
	float rise = smoothstep(0.0, 0.08, t);
	float fade = 1.0 - smoothstep(0.1, 1.0, t);
	// Core: hot and small, swells a touch then sinks.
	float cr = mix(0.18, 0.3, sqrt(t));
	float core = exp(-pow(r / cr, 2.0) * 2.2);
	float bloom = exp(-r * 4.5) * 0.6;
	// Spikes: 7 thin rays at random angles, shooting out early.
	float a = atan(c.y, c.x);
	float sp = 0.0;
	for (int i = 0; i < 7; i++) {
		float fi = float(i);
		float ang = h(fi) * 6.2831853;
		float len = mix(0.45, 1.0, h(fi + 9.0)) * smoothstep(0.0, 0.35, t + 0.05);
		float da = abs(mod(a - ang + 3.14159265, 6.2831853) - 3.14159265);
		float w = 0.012 + 0.03 * (1.0 - r);
		sp += smoothstep(w, 0.0, da * r + 0.002) * smoothstep(len, len * 0.3, r) * (1.0 - smoothstep(0.05, 0.5, t));
	}
	sp *= spikes;
	vec3 hot = mix(tint, vec3(1.0), 0.8);
	vec3 col = hot * core * 1.4 + tint * (bloom + sp * 0.9);
	// Keep the far-away version (grown to min_px) softer: it marks, not blinds.
	col /= mix(1.0, grow, 0.35);
	float rag = 0.6 + 0.4 * sin(atan(c.y, c.x) * 5.0 + seed) * sin(atan(c.y, c.x) * 3.0 - seed * 2.0);   // torn, never a drawn circle
	// Far away and small, a dark ring lies round the light, or it is lost before a pale world.
	ALPHA = 0.8 * rag * smoothstep(0.4, 0.7, r) * (1.0 - smoothstep(0.85, 1.0, r)) * rise * sqrt(fade) * far;
	ALBEDO = min(col * energy * rise * fade, vec3(3.0)) * near_dim;
}
