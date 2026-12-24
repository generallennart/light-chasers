shader_type spatial;
// An antimatter warhead goes off: a smooth pale violet ball whose hard edge IS
// how far it reaches. No fire and no ring: it is evenly filled. Threads of
// violet hang in it and fade last. A raised shield cuts it off flat: behind the
// plane `cut` (its place and its direction, in the ball's own space) is nothing.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 pale : source_color = vec4(0.72, 0.60, 0.98, 1.0);
uniform vec4 thread : source_color = vec4(0.66, 0.36, 1.0, 1.0);
uniform float body : hint_range(0.0, 1.0) = 1.0;      // the ball
uniform float threads : hint_range(0.0, 1.0) = 1.0;   // what hangs in it
uniform vec4 cut_a = vec4(0.0, 1.0, 0.0, 9.0);        // direction towards the shielded ship, distance (9 = none)
uniform vec4 cut_b = vec4(0.0, 1.0, 0.0, 9.0);
uniform bool plain = false;   // Low and Medium: threads on the near side only
const int STEPS = 9;

varying vec3 obj;
varying vec3 eye;

void vertex() {
	obj = VERTEX;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float h(vec3 p) { p = fract(p * vec3(0.1031, 0.1030, 0.0973)); p += dot(p, p.yzx + 33.33); return fract((p.x + p.y) * p.z); }
float n3(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1, 0, 0)), f.x), mix(h(i + vec3(0, 1, 0)), h(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(h(i + vec3(0, 0, 1)), h(i + vec3(1, 0, 1)), f.x), mix(h(i + vec3(0, 1, 1)), h(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	// One surface for each eye: the near half from outside, the far one from inside.
	if (dot(eye, eye) > 1.0 ? !FRONT_FACING : FRONT_FACING) discard;
	vec3 rd = normalize(obj - eye);
	float b = dot(eye, rd);
	float q = sqrt(max(b * b - dot(eye, eye) + 1.0, 0.0));
	float t0 = max(-b - q, 0.0);
	float t1 = -b + q;
	for (int k = 0; k < 2; k++) {
		vec4 c = k == 0 ? cut_a : cut_b;
		if (c.w > 1.0) continue;
		float at = dot(eye, c.xyz) - c.w;
		float way = dot(rd, c.xyz);
		if (abs(way) < 0.0001) { if (at > 0.0) discard; continue; }
		float t = -at / way;
		if (way > 0.0) t1 = min(t1, t); else t0 = max(t0, t);
	}
	if (t1 <= t0) discard;
	float deep = (t1 - t0) * 0.5;
	float fill = 0.34 + 0.22 * deep;
	float line = 0.0;
	float dt = (t1 - t0) / float(STEPS);
	if (plain) {
		vec3 p = eye + rd * mix(t0, t1, 0.04);
		float a = 1.0 - abs(2.0 * n3(p * 4.2 + 20.0 + sin(p.yzx * 5.0 + sin(p.zxy * 7.0)) * 0.55) - 1.0);
		a *= a;
		a *= a;
		line = a * a * 0.8;
	} else if (threads > 0.0) {
		for (int i = 0; i < STEPS; i++) {
			vec3 p = eye + rd * (t0 + (float(i) + 0.5) * dt);
			vec3 w = vec3(n3(p * 2.1 + 11.0), n3(p * 2.1 + 37.0), n3(p * 2.1 + 71.0)) - 0.5;
			float a = 1.0 - abs(2.0 * n3(p * 3.2 + 20.0 + w * 2.6) - 1.0);
			line += pow(a, 14.0) * dt * 2.2;
		}
	}
	line = clamp(line, 0.0, 1.0) * threads;
	float cover = fill * body;
	ALBEDO = mix(pale.rgb, thread.rgb, line / max(line + cover, 0.001));
	ALPHA = clamp(cover + line * (1.0 - cover), 0.0, 1.0);
}
