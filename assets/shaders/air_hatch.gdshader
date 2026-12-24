// Airless room floor (QA r11 r2, vision): a dark wash so the room is one
// clear step darker than lit neighbours (lamps from next door spill in),
// with pale cold diagonal stripes on top, readable in colour and grey.
// Machines and prompts stand above it (depth-tested floor plane).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float amount = 0.0;          // 0..1: low air .. none
uniform vec4 stripe : source_color = vec4(0.66, 0.74, 0.86, 1.0);
uniform vec4 wash : source_color = vec4(0.015, 0.02, 0.035, 1.0);
uniform float period = 0.5;          // metres between stripes

varying vec3 lpos;

void vertex() {
	lpos = VERTEX;
}

void fragment() {
	float u = (lpos.x + lpos.z) / period;
	float f = fract(u);
	float line = smoothstep(0.0, 0.04, f) * (1.0 - smoothstep(0.22, 0.26, f));
	float wa = mix(0.3, 0.5, amount);
	float sa = mix(0.25, 0.3, amount);   // faint: you must see the room you work in (vision, 24 Dec)
	ALBEDO = mix(wash.rgb, stripe.rgb, line);
	ALPHA = mix(wa, sa, line);
}
