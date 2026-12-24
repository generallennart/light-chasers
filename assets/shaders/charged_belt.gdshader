shader_type spatial;
// The charged belt of a brown dwarf (Phenomena.CHARGE_FILL): curtains of aurora
// standing in rings round the dim star, one behind the other. Light that only
// adds, so nothing behind it is lost; rays climb and the folds wander round.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 foot : source_color = vec3(0.42, 1.0, 0.86);
uniform vec3 crown : source_color = vec3(0.55, 0.36, 1.0);
uniform float strength = 0.6;
uniform float seed = 0.0;
uniform float folds = 40.0;      // rays round the whole ring, in tens
uniform float near_from = 300.0;  // clear air round the camera
uniform float near_to = 4000.0;
varying vec3 world;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

// Noise that closes on itself after `wide` cells round the ring.
float vn(vec2 p, float wide) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mod(i.x, wide);
	float b = mod(i.x + 1.0, wide);
	return mix(mix(hash(vec2(a, i.y)), hash(vec2(b, i.y)), f.x), mix(hash(vec2(a, i.y + 1.0)), hash(vec2(b, i.y + 1.0)), f.x), f.y);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// The far side can lie past the camera's far plane: slid along its own ray
	// to just inside it (as in wind_arm.gdshader).
	float pa = PROJECTION_MATRIX[2][2];
	float pb = PROJECTION_MATRIX[3][2];
	float zfar = max(abs(pb / (pa + 1.0)), abs(pb / (pa - 1.0)));
	vec3 vv = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	float lim = zfar * 0.97;
	if (-vv.z > lim) vv *= lim / -vv.z;
	POSITION = PROJECTION_MATRIX * vec4(vv, 1.0);
}

void fragment() {
	float x = UV.x;
	float y = 1.0 - UV.y;      // 0 foot, 1 crown
	float t = TIME;
	float big = vn(vec2(x * 12.0 + seed, t * 0.03 + seed), 12.0);
	float sway = vn(vec2(x * folds + 7.0, t * 0.12 + seed * 3.0), folds);
	float rays = vn(vec2(x * folds * 10.0 + sway * 6.0, t * 0.35 + y * 0.6), folds * 10.0);
	float fine = vn(vec2(x * folds * 40.0 + sway * 14.0, t * 0.8 + y), folds * 40.0);
	float top = 0.45 + 0.55 * sway;
	float body = smoothstep(0.0, 0.07 + 0.05 * rays, y - 0.12 * big) * (1.0 - smoothstep(top * 0.25, top, y));
	float light = body * (0.3 + 0.9 * rays * rays + 0.5 * fine * rays) * smoothstep(0.15, 0.6, big);
	float d = distance(world, CAMERA_POSITION_WORLD);
	light *= smoothstep(near_from, near_to, d);
	// Seen along its face a curtain would add up to a wall of white.
	light *= smoothstep(0.02, 0.3, abs(dot(normalize(NORMAL), normalize(VIEW))));
	ALBEDO = mix(foot, crown, smoothstep(0.08, 0.6, y)) * light * strength;
}
