shader_type spatial;
// Camera-facing flipbook (8x8 frames, premultiplied alpha): explosions and
// smoke rendered offline by assets/src/fx/make_flipbooks.py. Fire adds light,
// smoke hides what is behind it. Compatibility-safe, one quad per puff.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D sheet : source_color, filter_linear, repeat_disable;
uniform float frame = 0.0;        // 0..1 through the 64 frames
uniform float opacity = 1.0;
uniform float brightness = 1.0;   // fire HDR multiplier (<= ~3, clarity)
uniform float spin = 0.0;         // radians, so puffs don't all look alike
uniform vec3 tint = vec3(1.0);
uniform float soft = 0.0;         // extra fade (0..1) when a ship pushes through

void vertex() {
	// Billboard: keep the model's scale, face the camera.
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
}

vec4 sample_frame(float f, vec2 uv) {
	float i = clamp(floor(f), 0.0, 63.0);
	vec2 cell = vec2(mod(i, 8.0), floor(i / 8.0));
	return texture(sheet, (cell + uv) / 8.0);
}

void fragment() {
	vec2 c = UV - 0.5;
	float cs = cos(spin), sn = sin(spin);
	vec2 uv = vec2(c.x * cs - c.y * sn, c.x * sn + c.y * cs) + 0.5;
	uv = clamp(uv, 0.002, 0.998);
	float f = frame * 63.0;
	vec4 a = sample_frame(f, uv);
	vec4 b = sample_frame(f + 1.0, uv);
	vec4 px = mix(a, b, fract(f));
	float k = opacity * (1.0 - soft);
	// HDR only where it burns (red well above blue); smoke stays matte.
	float fire = clamp((px.r - px.b) * 3.0 / max(px.a, 0.05), 0.0, 1.0);
	ALBEDO = px.rgb * tint * mix(0.8, brightness, fire) * k;
	ALPHA = px.a * k;
}
