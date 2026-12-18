// Floor light from a ship window (rooms-alive item 3, r2). One flat quad on
// the floor in front of the window. Local axes: x along the wall, z into the
// room (0 = the wall face), y up. The sun's side is read from sun_dir in
// world space, so the patch is warm and clear only when the system star is
// really on the window's side, and slides as the ship turns. Otherwise a
// faint cool patch (starlight). Never amber; no power needed (it's sunlight).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 sun_dir = vec3(0.0, 0.3, -1.0);
uniform float sun_on = 0.0;
uniform float win_w = 1.1;      // pane width (m)
uniform float sill = 0.3;       // light spill heights (m above floor), soft
uniform float head = 1.5;
uniform vec4 warm : source_color = vec4(1.0, 0.95, 0.86, 1.0);
uniform vec4 cool : source_color = vec4(0.45, 0.58, 0.85, 1.0);
uniform float warm_k = 0.45;
uniform float cool_k = 0.1;

varying vec3 lpos;
varying vec3 lsun;

void vertex() {
	lpos = VERTEX;
	lsun = normalize(inverse(mat3(MODEL_MATRIX)) * sun_dir);
}

float patch(vec2 p, float rx, float rz) {
	// Floor point p is lit if the ray back to the window passes through
	// the opening: height y = p.y / rz, then |x - y*rx| < w/2.
	float y = p.y / rz;
	float inside_y = smoothstep(sill - 0.04, sill + 0.04, y) * (1.0 - smoothstep(head - 0.12, head + 0.2, y));
	float dx = abs(p.x - y * rx) - win_w * 0.5;
	// crisp at the wall, softer toward the far end (light through a slot)
	float soft = 0.02 + 0.1 * clamp(p.y / 1.6, 0.0, 1.0);
	float inside_x = 1.0 - smoothstep(-soft, soft, dx);
	// the centre mullion's shadow, as on the glass outside (art-windows)
	float mull = 1.0 - 0.9 * (1.0 - smoothstep(0.035, 0.06 + soft * 0.5, abs(p.x - y * rx)));
	return inside_y * inside_x * mull;
}

void fragment() {
	vec3 L = -lsun;                         // the way sunlight travels
	float facing = L.z;                     // > 0: sun outside this window
	float k = smoothstep(0.05, 0.35, facing) * sun_on;
	float down = max(abs(L.y), 0.35);
	float rz = clamp(max(L.z, 0.05) / down, 0.6, 1.4);
	float rx = clamp(L.x / max(L.z, 0.2), -0.5, 0.5);
	vec2 p = vec2(lpos.x, lpos.z);
	float sunlit = patch(p, rx, rz);
	float star = patch(p, 0.0, 0.9);
	// brightest near the wall, fading into the room
	float fall = 1.0 - smoothstep(0.2, 1.9, p.y) * 0.55;
	vec3 col = warm.rgb * warm_k * sunlit * k + cool.rgb * cool_k * star * (1.0 - k);
	ALBEDO = col * fall;
}
