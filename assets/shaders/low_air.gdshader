// Low air (vision r1, G prefers darken): the 3D view greys and darkens in
// steps from the edges only (QA r11: the centre stays clear), breathing slowly below 30 %. Drawn on a canvas
// layer below the HUD so only the world is affected.
shader_type canvas_item;
uniform sampler2D scr : hint_screen_texture, filter_linear_mipmap;
uniform float dark = 0.0;
uniform float breathe = 1.0;

void fragment() {
	vec3 c = textureLod(scr, SCREEN_UV, 0.0).rgb;
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	// Signals stay bright (vision r2: darken the room, not the signals):
	// fire, door lights, ladder marks, labels and lit suits are the bright or
	// strongly coloured pixels; they keep most of their light and colour.
	float mx = max(c.r, max(c.g, c.b));
	float sat = mx - min(c.r, min(c.g, c.b));
	float keep = clamp(smoothstep(0.84, 0.97, mx) + smoothstep(0.3, 0.55, sat) * smoothstep(0.35, 0.6, mx), 0.0, 1.0);
	float k = dark * (1.0 - keep * 0.85);
	// QA r11 (vision): the room you stand in must stay clear. The screen
	// only closes in from the edges (grey + dark ring); the centre is left
	// alone. The room itself says NO AIR (stripes, dim lamp, chip).
	vec2 d = (SCREEN_UV - 0.5) * vec2(1.0, 0.75);
	float v = smoothstep(0.26, 0.6, length(d));
	vec3 col = mix(c, vec3(g), clamp(v * k * 0.8, 0.0, 0.7));
	col *= (1.0 - v * k * 0.6) * mix(1.0, mix(breathe, 1.0, keep), v);
	COLOR = vec4(col, 1.0);
}
