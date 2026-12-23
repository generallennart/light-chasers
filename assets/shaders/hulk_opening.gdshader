// The way into a takeable wreck (HulkLook): the opening itself, lit from
// inside by the reactor that still runs. UV 0..1 over one cell face; COLOR.r =
// 1 for a torn breach, 0 for a hatch; COLOR.g = seed. Steady, never blinking.
shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;

uniform vec3 warm_white : source_color = vec3(1.0, 0.965, 0.90);
uniform float lit = 0.0;   // 0..1, swells up when the opening is made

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
	ALPHA = max(hole, spill) * lit;
}
