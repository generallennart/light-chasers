// Teleport beam-in: a pale cyan column with rising scan lines; it flares,
// then thins from the bottom up as `progress` goes 0 -> 1.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float progress = 0.0;
uniform vec4 color : source_color = vec4(0.6, 0.92, 1.0, 1.0);

void fragment() {
	float v = 1.0 - UV.y;                       // 0 bottom .. 1 top
	float lines = 0.55 + 0.45 * sin((v * 30.0 - TIME * 14.0));
	float flare = smoothstep(0.0, 0.15, progress) * (1.0 - smoothstep(0.55, 1.0, progress));
	float cut = smoothstep(progress * 1.2 - 0.2, progress * 1.2, v);  // thins from the bottom
	float rim = 1.0 - pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
	float top_fade = 1.0 - smoothstep(0.75, 1.0, v);
	ALBEDO = color.rgb * 1.6 * flare * cut * top_fade * (0.35 + 0.65 * rim) * lines;
}
