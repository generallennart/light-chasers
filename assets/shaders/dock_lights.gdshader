// The lights along a base's edge (DockLights): small steady round lamps, loose
// while you come in; docked, one tight row along the edge you lie at. Lamps,
// never a drawn frame: a white box on the screen means "click here". So no
// closed ends, no second row, and no brighter than the words on the plates.
// A ribbon turned to the camera, a lamp never smaller than about two pixels,
// so it does not sparkle far off. Clouds hide it.
shader_type spatial;
render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled, depth_draw_never;

// One number for each of the four sides (COLOR.g tells which), so it is one draw.
uniform vec4 lit = vec4(0.0);     // 0 dark .. 1 lit: the lamps open
uniform vec4 tight = vec4(0.0);   // 0 loose .. 1 the tight row
uniform float low = 0.0;     // the tight row runs along: 0 the upper edge, 1 the lower
const float LAMP = 0.24;     // m, a lamp's radius, in the tight row a third more. There is room for one every metre

varying float v_px;   // m one pixel covers here
varying float v_r;
varying float v_off;  // m from the line
varying flat float on;
varying flat float shut;

void vertex() {
	int side = int(COLOR.g * 3.0 + 0.5);
	on = lit[side];
	shut = tight[side];
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 t = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);   // NORMAL: along the line
	v_px = length(p) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	v_r = max(LAMP, v_px) * (1.0 + shut / 3.0);
	v_off = UV.y * (v_r + v_px * 0.5) * step(0.001, on);   // a dark side covers nothing
	p += normalize(cross(t, p)) * v_off;
	p -= normalize(p) * 0.25;
	VERTEX = p;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	// Every 2^level-th lamp burns: loose every second and eight pixels apart at
	// least, tight every one and five pixels apart at least. So far off or seen
	// from the side the loose ones never look like the tight row.
	float px = fwidth(UV.x);   // m along the line in one pixel
	float level = mix(max(1.0, log2(8.0 * px)), max(0.0, log2(5.0 * px)), shut);
	float gap = exp2(floor(level));
	float k = floor((UV.x - 0.5) / gap + 0.5);
	// in lamps: 1 = its rim. A lamp seen from the side stays as wide as a pixel
	float x = abs(UV.x - 0.5 - k * gap) / (max(LAMP, px) * (1.0 + shut / 3.0));
	float y = v_off / v_r;
	// COLOR.r: the lower row, dark while the two would touch.
	float size = on * mix(1.0, 1.0 - fract(level), mod(k, 2.0));
	float far = 1.0 - COLOR.r * (1.0 - smoothstep(4.0, 7.0, 2.0 / v_px));
	size *= mix(far, 1.0 - abs(COLOR.r - low), shut);
	float d = length(vec2(x, y)) / max(size, 0.001);
	float soft = clamp(v_px / v_r, 0.15, 0.7);
	ALPHA = (1.0 - smoothstep(1.0 - soft, 1.0 + soft * 0.4, d)) * step(0.02, size);
	ALBEDO = vec3(0.72, 0.79, 0.85);
}
