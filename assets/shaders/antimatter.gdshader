// The antimatter an old magnetic trap still holds: a ball of violet threads
// round a white heart, turning slowly inside its magnets. Smooth all through
// (the plain cloud's cell pattern showed as square blocks up close) and it
// never flickers. A short march through the ball, the same at every quality.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_front, shadows_disabled, fog_disabled;

uniform vec4 thread : source_color = vec4(0.74, 0.5, 1.0, 1.0);
uniform vec4 deep : source_color = vec4(0.1, 0.05, 0.2, 1.0);
const int STEPS = 14;

varying vec3 obj;
varying vec3 eye;

void vertex() {
	obj = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float h(vec3 p) { p = fract(p * vec3(0.1031, 0.1030, 0.0973)); p += dot(p, p.yzx + 33.33); return fract((p.x + p.y) * p.z); }
float n3(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(mix(h(i), h(i + vec3(1, 0, 0)), f.x), mix(h(i + vec3(0, 1, 0)), h(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(h(i + vec3(0, 0, 1)), h(i + vec3(1, 0, 1)), f.x), mix(h(i + vec3(0, 1, 1)), h(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	vec3 rd = normalize(obj - eye);
	float b = dot(eye, rd);
	float q = b * b - dot(eye, eye) + 1.0;
	if (q <= 0.0) discard;
	q = sqrt(q);
	float t0 = max(-b - q, 0.0);
	float dt = (-b + q - t0) / float(STEPS);
	vec3 col = vec3(0.0);
	float cover = 0.0;
	for (int i = 0; i < STEPS; i++) {
		vec3 p = eye + rd * (t0 + (float(i) + 0.5) * dt);
		float r = length(p);
		// The inside turns faster than the outside: threads wind up.
		float a = TIME * 0.12 + (1.0 - r) * 2.5;
		vec3 s = vec3(p.x * cos(a) - p.z * sin(a), p.y, p.x * sin(a) + p.z * cos(a));
		vec3 w = vec3(n3(s * 2.3 + 11.0), n3(s * 2.3 + 37.0), n3(s * 2.3 + 71.0 + TIME * 0.05)) - 0.5;
		float big = 1.0 - abs(2.0 * n3(s * 3.4 + 20.0 + w * 2.6) - 1.0);
		float fine = 1.0 - abs(2.0 * n3(s * 8.0 + 50.0 + w * 5.0) - 1.0);
		float rim = 1.0 - smoothstep(0.72, 1.0, r);
		float line = (pow(big, 9.0) * 1.5 + pow(fine, 12.0) * 0.5) * rim;
		float heart = exp(-r * r * 26.0);
		float d = (0.5 * rim + 2.2 * line + 9.0 * heart) * dt;
		float al = 1.0 - exp(-d * 1.6);
		vec3 c = mix(deep.rgb, thread.rgb * 1.25, clamp(line * 1.3, 0.0, 1.0));
		c = mix(c, vec3(1.0, 0.96, 1.0) * 1.2, clamp(heart * 1.6 + line * line * 0.25, 0.0, 1.0));
		col += (1.0 - cover) * al * c;
		cover += (1.0 - cover) * al;
	}
	ALBEDO = col / max(cover, 0.001);
	ALPHA = cover;
}
