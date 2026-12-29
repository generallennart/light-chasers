// The lights along a base's edge (DockLights): small steady lamps, loose while
// you come in, a tight closed row round the side where you are docked. Lamps,
// never a drawn line: a white frame on the screen means "click here".
// A ribbon turned to the camera, never thinner than about a pixel and a half,
// so it does not sparkle far off. Clouds hide it.
shader_type spatial;
render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled;

uniform float on = 0.0;      // 0 dark .. 1 lit: the lamps open
uniform float shut = 0.0;    // 0 loose .. 1 the closed row
const float LAMP = 0.28;     // m, half a lamp. There is room for one every metre

varying float v_px;   // m one pixel covers here

void vertex() {
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 t = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);   // NORMAL: along the line
	v_px = length(p) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	p += normalize(cross(t, p)) * UV.y * max(0.18, v_px * 0.8);
	p -= normalize(p) * 0.25;
	VERTEX = p;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	// Every 2^level-th lamp burns: loose every second and eight pixels apart at
	// least, closed every one and five pixels apart at least. So far off or seen
	// from the side the loose ones never look like the closed row.
	float px = fwidth(UV.x);   // m along the line in one pixel
	float level = mix(max(1.0, log2(8.0 * px)), max(0.0, log2(5.0 * px)), shut);
	float gap = exp2(floor(level));
	float k = floor((UV.x - 0.5) / gap + 0.5);
	float x = abs(UV.x - 0.5 - k * gap);
	float len = max(LAMP, px * 0.9) * on * mix(1.0, 1.0 - fract(level), mod(k, 2.0));
	// COLOR.r: lamps that burn while loose too (not the uprights, not a shot-off
	// corner). COLOR.g: the lower row, dark while the two rows would touch.
	len *= mix(COLOR.r * (1.0 - COLOR.g * (1.0 - smoothstep(4.0, 7.0, 2.0 / v_px))), 1.0, shut);
	if (x >= len) {
		discard;
	}
	ALBEDO = vec3(0.86, 0.93, 1.0);
}
