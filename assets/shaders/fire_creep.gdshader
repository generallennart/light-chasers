// Fire can jump through this open doorway (lift 1 r2, vision 18 Dec): the
// fire's front reaching for the next room. A low dark soot-and-smoke tongue
// crawls along the floor from the burning side through the doorway, ragged,
// with a thin pale-warm lip at its moving edge. Darker than the floor (reads in
// grey as a moving stain with a lit lip). Not orange, no flames, no flicker:
// the front reaches and eases back slowly on the game clock (phase).
// UV.y runs from the fire side (0) to the far side (1); UV.x across.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float amount = 1.0;
uniform float phase = 0.0;           // game seconds, set from GDScript
uniform vec4 soot : source_color = vec4(0.07, 0.06, 0.055, 1.0);
uniform vec4 lip : source_color = vec4(0.96, 0.86, 0.70, 1.0);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	return 0.6 * noise(p) + 0.3 * noise(p * 2.1 + 3.7) + 0.1 * noise(p * 4.3 + 7.1);
}

void fragment() {
	float x = UV.x - 0.5;                 // -0.5..0.5 across
	float y = UV.y;
	// The front reaches and eases back: a slow swell, never a jump.
	float reach = 0.62 + 0.16 * sin(phase * 0.9) + 0.06 * sin(phase * 2.3 + 1.0);
	// Ragged front and sides, drifting forward with the crawl.
	float rag = fbm(vec2(x * 7.0, y * 3.0 - phase * 0.6)) - 0.5;
	float front = reach + rag * 0.16;
	// Tongue: wide at the fire side, narrowing to the front.
	float t = clamp(y / max(front, 0.05), 0.0, 1.0);
	float half_w = mix(0.46, 0.12, t * t) + rag * 0.08;
	float inside_x = half_w - abs(x);
	float inside_y = front - y;
	float edge = min(inside_x * 1.6, inside_y);  // distance to the nearest edge
	float body = smoothstep(0.0, 0.05, edge);
	// Pale-warm lip only along the leading front (not the sides).
	float lip_band = smoothstep(-0.016, 0.0, inside_y) * (1.0 - smoothstep(0.022, 0.04, inside_y)) * smoothstep(0.0, 0.03, inside_x);
	// Soot thickens toward the fire, with slow smoky mottling.
	float thick = mix(1.0, 0.72, t) * (0.8 + 0.35 * fbm(vec2(x * 4.0 + 5.0, y * 4.0 - phase * 0.35)));
	float a_body = body * thick * smoothstep(0.0, 0.12, y + 0.04);
	ALBEDO = mix(soot.rgb, lip.rgb, lip_band);
	ALPHA = clamp(max(a_body * 0.88, lip_band * 0.95), 0.0, 1.0) * amount;
}
