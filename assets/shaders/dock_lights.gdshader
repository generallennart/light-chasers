// The lights along a base's edge (DockLights): small steady dots, and one closed
// line where you are docked. A ribbon turned to the camera, never thinner than
// about a pixel and a half, so it does not sparkle far off. Clouds hide it.
shader_type spatial;
render_mode unshaded, cull_disabled, skip_vertex_transform, shadows_disabled;

uniform float on = 0.0;      // 0 dark .. 1 lit: the dots open
uniform float shut = 0.0;    // 0 dots .. 1 one closed line
const float STEP = 2.0;      // m between two dots
const float DOT = 0.28;      // m, half a dot

varying float v_px;   // m one pixel covers here

void vertex() {
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 t = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);   // NORMAL: along the line
	v_px = length(p) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	p += normalize(cross(t, p)) * UV.y * max(0.13, v_px * 0.8);
	p -= normalize(p) * 0.25;
	VERTEX = p;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	// Far off or seen from the side the dots must never run together: that is
	// the sign for "docked". So every second one shrinks away, then every
	// second of the rest, and between two stay at least eight pixels.
	float px = fwidth(UV.x);   // m along the line in one pixel
	float level = log2(max(1.0, 8.0 * px / STEP));
	float gap = STEP * exp2(floor(level));
	float k = floor(UV.x / gap);
	float x = abs(UV.x - (k + 0.5) * gap);
	float odd = mod(k, 2.0);
	float len = max(DOT, px * 0.9) * on * COLOR.r * mix(1.0, 1.0 - fract(level), odd);
	// COLOR.g: the lower row. It goes when the two rows would touch.
	len *= 1.0 - COLOR.g * (1.0 - smoothstep(4.0, 7.0, STEP / v_px));
	// COLOR.r: this stretch carries dots (the uprights and a shot-off corner do not)
	len = mix(len, gap * 0.5 + px, shut);
	if (x >= len) {
		discard;
	}
	ALBEDO = vec3(0.86, 0.93, 1.0);
}
