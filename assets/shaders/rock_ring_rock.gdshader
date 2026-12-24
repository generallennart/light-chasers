shader_type spatial;
// The boulders of a white hole's thrown ring (scripts/galaxy/rock_ring_art.gd).
// INSTANCE_CUSTOM: angle, depth in the ring, height, tumble. Lit by the hole
// behind them: the pilot in front sees dark rock with a burning rim. Never
// smaller than a point, so the ring is seen coming from every gate.
render_mode unshaded, cull_back, fog_disabled;
global uniform float lc_px;

uniform float radius = 1000.0;
uniform float high = 1000.0;
uniform float deep = 1500.0;
uniform float t = 0.0;
uniform float life = 1.0;
uniform vec3 gaps;
uniform float gap = 0.24;
uniform vec3 rock : source_color = vec3(0.34, 0.31, 0.3);
uniform vec3 hot : source_color = vec3(0.9, 0.95, 1.0);

varying vec3 v_n;
varying vec3 v_out;
varying float v_far;

void vertex() {
	float a = INSTANCE_CUSTOM.x * 6.2831853;
	vec3 out_ = vec3(cos(a), 0.0, sin(a));
	float s = INSTANCE_CUSTOM.w;
	// Uneven stone: each corner pushed by its own amount.
	vec3 v = VERTEX * (0.78 + 0.44 * fract(sin(dot(floor(VERTEX * 3.0 + s * 17.0), vec3(12.99, 78.23, 37.7))) * 43758.5));
	float w = t * (0.4 + 1.3 * s);
	vec3 ax = normalize(vec3(s - 0.5, 0.6, fract(s * 7.0) - 0.5));
	mat3 rot = mat3(1.0) * cos(w) + (1.0 - cos(w)) * outerProduct(ax, ax) + sin(w) * mat3(vec3(0.0, ax.z, -ax.y), vec3(-ax.z, 0.0, ax.x), vec3(ax.y, -ax.x, 0.0));
	vec3 at = out_ * (radius + (INSTANCE_CUSTOM.y * 2.0 - 1.0) * deep) + vec3(0.0, (INSTANCE_CUSTOM.z * 2.0 - 1.0) * high, 0.0);
	vec3 mid = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz + at;
	float size = length(MODEL_MATRIX[0].xyz);
	float dist = length(mid - CAMERA_POSITION_WORLD);
	float per_px = 2.0 * dist / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y / lc_px);
	float grow = max(1.0, per_px * 1.1 / size);
	v_far = smoothstep(1.0, 3.0, grow);
	vec3 n = rot * NORMAL;
	vec3 world = mid + rot * (mat3(MODEL_MATRIX) * v) * grow * life;
	v_n = n;
	v_out = out_;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec3 n = normalize(v_n);
	float back = max(dot(n, -v_out), 0.0);          // the side the hole lights
	vec3 c = rock * (0.22 + 0.5 * max(n.y, 0.0)) + hot * back * 1.1;
	ALBEDO = mix(c, mix(rock * 1.6, hot, 0.55), v_far);
}
