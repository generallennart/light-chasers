// The reactor of a hot wreck, seen through its hull (HulkLook): plates near it
// glow like iron in a forge, brightest at the seams and cracks, dark again a
// few cells away. Drawn on FarHull's boxes, a little outside the plating, so a
// whole ship costs one draw call. Shape carries it in grey: a bright heart in
// a dark ship. `lit` swells with the clock (Hulk.look), under 3 Hz.
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, depth_draw_never, blend_add;

uniform vec4 heart[4];             // ship space, w = reach of the heat (m); w 0 = none
uniform float lit = 0.0;
uniform vec3 hot : source_color = vec3(1.0, 0.80, 0.55);
uniform vec3 ember : source_color = vec3(1.0, 0.30, 0.07);

varying vec3 at;

void vertex() {
	vec3 corner = sign(vec3(UV, UV2.x));
	VERTEX += corner * 0.06;
	at = VERTEX;                    // MultiMesh: already in ship space
}

float h1(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
float vn(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h1(i), h1(i + vec3(1, 0, 0)), f.x), mix(h1(i + vec3(0, 1, 0)), h1(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(h1(i + vec3(0, 0, 1)), h1(i + vec3(1, 0, 1)), f.x), mix(h1(i + vec3(0, 1, 1)), h1(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	float k = 0.0;
	for (int i = 0; i < 4; i++) {
		if (heart[i].w > 0.0) {
			k = max(k, 1.0 - length(at - heart[i].xyz) / heart[i].w);
		}
	}
	if (k <= 0.0) {
		discard;
	}
	// Cracks fade into an even glow when they get finer than a pixel.
	float px = length(fwidth(at));
	float fine = 1.0 - smoothstep(0.12, 0.6, px);
	float crack = 1.0 - smoothstep(0.0, 0.09, abs(vn(at * 0.75) - 0.5));
	crack = mix(0.38, crack, fine);
	float body = k * k * 1.3;
	float heat = body * 0.75 + crack * smoothstep(0.08, 0.7, k) * 0.9;
	ALBEDO = mix(ember, hot, smoothstep(0.45, 1.1, heat)) * heat * lit;
}
