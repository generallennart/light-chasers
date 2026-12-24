// A loaded strange warhead from afar, where the round itself is a few pixels: a
// black heart in white cracks that run out from it, over its cradle. Beside the
// ship you see the round, so the sign fades out there. Told by shape and
// brightness, never by colour. It hides behind hulls like any other thing.
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled, depth_draw_never;

uniform float near = 45.0;    // m: nothing of it nearer than this
uniform float whole = 60.0;   // m: all of it from here on
uniform float least = 0.0;    // pixels on a screen 720 high: never drawn smaller
uniform vec3 tips = vec3(0.96, 0.97, 1.0);   // a round in flight: its cracks end in the colour of who fired it
varying float seen;

float h(float n) { return fract(sin(n * 91.7) * 4375.5); }

void vertex() {
	vec3 mid = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	seen = smoothstep(near, whole, length(mid));
	size = max(size, least / 720.0 * 2.0 * -mid.z / PROJECTION_MATRIX[1][1]);
	mid *= 1.0 - min(size * 0.35 / length(mid), 0.5);   // a little to the eye, clear of its own deck
	POSITION = seen > 0.0 ? PROJECTION_MATRIX * vec4(mid + vec3(VERTEX.xy * size, 0.0), 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float px = fwidth(p.x);
	float turn = atan(p.y, p.x) / TAU + 0.5;
	float k = floor(turn * 7.0);
	float way = (k + 0.5 + 0.44 * (h(k + 1.0) - 0.5)) / 7.0;
	float off = abs(turn - way) * TAU * r;                       // from the middle of this crack
	float reach = 0.66 + 0.34 * h(k + 9.0);
	float wide = 0.13 * (1.0 - r / reach);
	float crack = (1.0 - smoothstep(wide - px, wide + px, off)) * step(r, reach);
	float heart = 1.0 - smoothstep(0.30 - px, 0.30 + px, r);
	float rim = 1.0 - smoothstep(0.42 - px, 0.42 + px, r);
	ALBEDO = mix(mix(vec3(0.96, 0.97, 1.0), tips, smoothstep(0.45, 0.62, r)), vec3(0.01), heart);
	ALPHA = max(crack, rim) * seen;
}
