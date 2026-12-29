// The way into a takeable wreck (HulkLook): the opening itself, lit from
// inside by the reactor that still runs. UV 0..1 over one cell face; COLOR.r =
// 1 for a torn breach, 0 for a hatch; COLOR.g = seed. Steady, never blinking.
shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec3 warm_white : source_color = vec3(1.0, 0.965, 0.90);
uniform float lit = 0.0;   // 0..1, swells up when the opening is made

uniform float min_px = 9.0;   // half a cell never shrinks under half of this on screen

// Far away the opening stays a small steady light, so "take it here" still
// reads at the edge of a fight. TANGENT and BINORMAL span the opening.
uniform vec2 fades = vec2(1e7, 2e7);   // m, gone at the second (an abandoned ship's light is no beacon)
varying float near_k;

void vertex() {
	float d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	near_k = 1.0 - smoothstep(fades.x, fades.y, d);
	float px = 2.0 * d / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float grow = max(0.0, px * min_px * 0.5 - 1.0);
	VERTEX += (TANGENT * (UV.x * 2.0 - 1.0) + BINORMAL * (UV.y * 2.0 - 1.0)) * grow + NORMAL * grow * 0.3;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a = atan(p.y, p.x);
	float sd = COLOR.g * 40.0;
	float torn = 0.50 + 0.08 * sin(a * 3.0 + sd) + 0.06 * sin(a * 7.0 - sd * 1.7) + 0.035 * sin(a * 13.0 + sd * 2.3);
	vec2 q = abs(p) - vec2(0.34, 0.44);
	float hatch = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.06;
	float d = mix(hatch, length(p) - torn, step(0.5, COLOR.r));   // < 0 inside
	float w = fwidth(d) + 0.01;
	float hole = 1.0 - smoothstep(-w, w, d);
	float lip = smoothstep(-0.13, -0.05, d) * hole;                 // the bright rim
	float spill = exp(-max(d, 0.0) * 7.0) * 0.55;                    // on the plating around it
	spill *= 1.0 - smoothstep(0.8, 1.0, max(abs(p.x), abs(p.y)));
	ALBEDO = warm_white * mix(0.80, 1.0, lip);
	ALPHA = max(hole, spill) * lit * near_k;
}
