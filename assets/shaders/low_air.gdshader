// Low air (vision r1, G prefers darken): the 3D view greys and darkens in
// steps around the edges, breathing slowly below 30 %. Drawn on a canvas
// layer below the HUD so only the world is affected.
shader_type canvas_item;
uniform sampler2D scr : hint_screen_texture, filter_linear_mipmap;
uniform float dark = 0.0;
uniform float breathe = 1.0;

void fragment() {
	vec3 c = textureLod(scr, SCREEN_UV, 0.0).rgb;
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 col = mix(c, vec3(g), clamp(dark * 0.7, 0.0, 0.65));
	vec2 d = (SCREEN_UV - 0.5) * vec2(1.0, 0.75);
	float v = smoothstep(0.18, 0.62, length(d));
	col *= (1.0 - dark * 0.35) * (1.0 - v * dark * 0.75) * breathe;
	COLOR = vec4(col, 1.0);
}
