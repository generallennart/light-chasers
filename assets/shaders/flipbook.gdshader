shader_type spatial;
// Camera-facing flipbook (8x8 frames, premultiplied alpha): explosions and
// smoke rendered offline by assets/src/fx/make_flipbooks.py. Fire adds light,
// smoke hides what is behind it. Compatibility-safe, one quad per puff.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D sheet : source_color, filter_linear, repeat_disable;
uniform float frame = 0.0;        // 0..1 through the 64 frames
uniform float opacity = 1.0;
uniform float brightness = 1.0;   // fire HDR multiplier (<= ~3, clarity)
uniform float spin = 0.0;         // radians, so puffs don't all look alike
uniform vec3 tint = vec3(1.0);
uniform float soot = 1.0;         // < 1: thinner dark smoke, the fire itself stays
uniform float soft = 0.0;         // extra fade (0..1) when a ship pushes through
uniform float rim = 0.0;          // a dark ring round a blast in its first moment, seen far away only
varying float small;
uniform float loop_speed = 0.0;   // > 0: plays on its own, looping (fire loops)
uniform float loop_offset = 0.0;
uniform bool upright = false;     // fire: turn only around Y, stay upright
// Near-camera fade (QA r2: puffs right at the close crew camera read as big
// white orbs): invisible closer than near_from metres, full at near_to.
uniform float near_from = 1.5;
uniform float near_to = 6.0;

global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

void vertex() {
	// Billboard: keep the model's scale, face the camera.
	float s = length(MODEL_MATRIX[0].xyz);
	if (upright) {
		vec3 up = normalize(MODEL_MATRIX[1].xyz);
		vec3 to_cam = INV_VIEW_MATRIX[3].xyz - MODEL_MATRIX[3].xyz;
		vec3 side = normalize(cross(up, to_cam));
		vec3 fwd = cross(side, up);
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(side, 0), vec4(up, 0), vec4(fwd, 0), MODEL_MATRIX[3]);
	} else {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	}
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
	float d = max(-MODELVIEW_MATRIX[3].z, 0.1);
	float across = s * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y / lc_px * 0.5 / d;
	small = 1.0 - smoothstep(16.0, 32.0, across);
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
	// Soft frame edges: no hard cut at the border, no bleed from the next cell.
	float edge = smoothstep(0.0, 0.1, uv.x) * smoothstep(1.0, 0.9, uv.x) * smoothstep(0.0, 0.08, uv.y) * smoothstep(1.0, 0.86, uv.y);
	// Late smoke frames fill their whole cell; a round fade keeps the cell's
	// square border from showing (blocky squares on burning pieces' trails).
	edge *= smoothstep(0.5, 0.34, length(c));
	uv = clamp(uv, 0.01, 0.99);
	float f = (loop_speed > 0.0 ? fract(TIME * loop_speed + loop_offset) : frame) * 63.0;
	vec4 a = sample_frame(f, uv);
	vec4 b = sample_frame(loop_speed > 0.0 ? mod(f + 1.0, 64.0) : f + 1.0, uv);
	vec4 px = mix(a, b, fract(f));
	float k = opacity * (1.0 - soft) * edge * smoothstep(near_from, near_to, -VERTEX.z);
	// HDR only where it burns (red well above blue); smoke stays matte.
	float fire = clamp((px.r - px.b) * 3.0 / max(px.a, 0.05), 0.0, 1.0);
	ALBEDO = px.rgb * tint * mix(0.8, brightness, fire) * k;
	ALPHA = px.a * k * mix(soot, 1.0, fire);
	if (rim > 0.0) {
		float r = length(c);
		float ring = smoothstep(0.24, 0.34, r) * (1.0 - smoothstep(0.44, 0.5, r));
		float rag = 0.6 + 0.4 * sin(atan(c.y, c.x) * 5.0 + spin) * sin(atan(c.y, c.x) * 3.0 - spin * 2.0);   // torn, never a drawn circle
		ALPHA = max(ALPHA, rim * rag * ring * (1.0 - smoothstep(0.1, 0.35, frame)) * smoothstep(80.0, 200.0, -VERTEX.z) * small);
	}
}
