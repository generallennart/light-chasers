// Fire can jump through this open doorway (lift 1, vision 18 Dec): a slow
// pale-warm creep of tapered dashes moving from the burning room through the
// doorway. Never orange/amber, never a flame shape, no flicker: steady
// motion only. Each dash has a wide head and a thin tail with a dark edge, so
// the direction reads in grey on a pale floor. UV.y runs from the fire side
// (0) to the far side (1); UV.x across the doorway.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float amount = 1.0;          // 0..1 fades the whole creep
uniform float phase = 0.0;           // game clock x speed, set from GDScript (UV along the spread)
uniform vec4 core : source_color = vec4(0.97, 0.90, 0.76, 1.0);
uniform vec4 edge : source_color = vec4(0.16, 0.13, 0.11, 1.0);

void fragment() {
	float lanes = 3.0;
	float lx = UV.x * lanes;
	float lane = floor(lx);
	float cx = fract(lx) - 0.5;                       // -0.5..0.5 across a lane
	float y = UV.y * 3.0 - phase * 3.0 + lane * 0.37;
	float f = fract(y);                               // 0 tail .. 1 head
	float head = smoothstep(0.0, 0.85, f) * (1.0 - smoothstep(0.9, 1.0, f));
	float w = mix(0.03, 0.2, head);                   // half width: thin tail, wide head
	float d = abs(cx);
	float body = 1.0 - smoothstep(w, w + 0.04, d);
	float inner = 1.0 - smoothstep(w * 0.5, w * 0.5 + 0.03, d);
	float on = body * step(0.12, f);
	// fade in from the fire side, out past the doorway
	float ends = smoothstep(0.0, 0.2, UV.y) * (1.0 - smoothstep(0.75, 1.0, UV.y));
	ALBEDO = mix(edge.rgb, core.rgb, inner);
	ALPHA = on * ends * amount * mix(0.6, 0.92, inner);
}
