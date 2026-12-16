shader_type spatial;
// Wormhole transit (G v0.15: "wormholes need a transit animation"): the
// inside of the throat around the camera. Opaque-ish walls hide the old
// system, rings and streaks rush past, the exit glows ahead and opens.
// UV.x = round the tube, UV.y = along it (0 = far end ahead, 1 = behind).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float progress = 0.0;   // 0..1 through the transit
uniform float cover = 0.0;      // how much the walls hide the world (0..1)
uniform float travel = 0.0;     // distance flown down the tube (texture units)
uniform vec3 deep = vec3(0.02, 0.025, 0.08);
uniform vec3 glow = vec3(0.55, 0.75, 1.0);
uniform vec3 glow2 = vec3(0.62, 0.45, 1.0);   // second hue in the streaks (violet)
uniform vec3 exit_col = vec3(1.0, 0.92, 0.8);
uniform float seed = 0.0;

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float vnp(vec2 p, float per) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, per); float x1 = mod(i.x + 1.0, per);
	return mix(mix(h21(vec2(x0, i.y)), h21(vec2(x1, i.y)), f.x), mix(h21(vec2(x0, i.y + 1.0)), h21(vec2(x1, i.y + 1.0)), f.x), f.y);
}

void fragment() {
	float ahead = 1.0 - UV.y;                       // 1 at the far end
	float a = UV.x * 16.0 + ahead * 5.0 + sin(ahead * 6.0 + progress * 9.0) * 0.6;  // slow twist
	float z = ahead * 160.0 + travel;
	// Long streaks along the wall, rushing back past the camera.
	float s1 = vnp(vec2(a, z * 0.12), 16.0);
	float s2 = vnp(vec2(a * 2.0 + 3.0, z * 0.3), 32.0);
	float streak = smoothstep(0.55, 0.95, s1 * 0.6 + s2 * 0.4);
	float hue = vnp(vec2(a * 0.25 + 7.0, z * 0.03), 4.0);
	// Ring bands: the throat's ribs, sparse and soft.
	float ring = pow(0.5 + 0.5 * cos(z * 0.35), 14.0) * (0.5 + 0.5 * vnp(vec2(a * 0.5, floor(z * 0.9 / 6.283)), 8.0));
	// The squeeze: brightest and fastest-looking at the middle of the trip.
	float squeeze = sin(3.14159 * progress);
	vec3 col = deep * (0.6 + 0.6 * squeeze);
	col += mix(glow, glow2, hue) * streak * (0.45 + 1.1 * squeeze) + glow * ring * 0.55;
	// The exit: the far end glows warmer as you near it.
	float ex = smoothstep(0.55, 1.0, ahead) * smoothstep(0.25, 1.0, progress);
	col = mix(col, exit_col * 1.4, ex * ex * 0.85);
	// Behind the camera the walls fade so the ship never sits in a hard edge.
	float back = smoothstep(0.0, 0.05, ahead);   // only the tube behind the camera
	ALBEDO = col;
	ALPHA = clamp(cover * back * (0.82 + 0.18 * streak) + ex * cover, 0.0, 1.0);
}
