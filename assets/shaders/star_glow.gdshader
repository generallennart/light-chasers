shader_type spatial;
// A star's glow (art thread): a camera-facing quad, soft radial light that
// falls off with distance from the disc, broken into faint streamers. No
// rim, no ring (G: "just circles"). Additive; the body draws over it.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(1.0, 0.85, 0.6);
uniform float body = 0.3;       // star radius as a fraction of the quad radius
uniform float strength = 1.0;
uniform float rays = 1.0;       // streamer contrast
uniform float seed = 0.0;
// Metres: closer than this the glow fades away (0 = never). A far beacon's
// halo must not white out the screen once you are at the light.
uniform float near_fade = 0.0;
// > 0: not the halo but the star's own light on its face, before the disc. A
// star deep in its dust would else be a dull ball in a bright ring, because the
// halo is drawn over the dust and the disc under it. Only from afar.
uniform float face = 0.0;
// How thick the murk round the camera is (NebulaFog.star_faces), 0..1: from inside
// it the star's face shows at any distance, else it is a black ball in a bright ring.
uniform float murk = 0.0;
// The halo of a solid ball gives no light where the ball hides it anyway. From
// afar depth is too coarse to tell the two apart, and the halo would show
// through the disc in hard patches.
uniform bool solid = false;
uniform bool whole = false;   // for measuring: draw it also where it has faded to nothing
varying float cam_d;
varying float size;   // metres, the star's radius

void vertex() {
	cam_d = distance(INV_VIEW_MATRIX[3].xyz, MODEL_MATRIX[3].xyz);
	float s = length(MODEL_MATRIX[0].xyz);
	size = s * body;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
	if (!whole && face <= 0.0 && near_fade > 0.0 && cam_d <= near_fade * 0.35) {   // faded to nothing: no pixels
		MODELVIEW_MATRIX[0] = vec4(0.0);
		MODELVIEW_MATRIX[1] = vec4(0.0);
	}
	if (!whole && face > 0.0 && murk <= 0.0 && cam_d <= size * 4.0) {
		MODELVIEW_MATRIX[0] = vec4(0.0);
		MODELVIEW_MATRIX[1] = vec4(0.0);
	}
	if (face > 0.0) {   // towards the camera, well off the surface, and as large as the disc looks
		float off = max(s * body * 1.7, cam_d * 0.3);   // from afar depth is too coarse for less: the two would show in patches
		vec3 c = (MODELVIEW_MATRIX * vec4(0, 0, 0, 1)).xyz;
		float k = max(cam_d - off, 0.01) / max(cam_d, 0.01);
		MODELVIEW_MATRIX[3].xyz = c * k;
		MODELVIEW_MATRIX[0] *= k; MODELVIEW_MATRIX[1] *= k;
	}
}

float h(float x) { return fract(sin(x * 91.17 + seed) * 43758.5453); }
float n1(float x) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h(i), h(i + 1.0), f); }

// Periodic in x (period `per` cells): no seam where atan wraps.
float n1p(float x, float per) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h(mod(i, per)), h(mod(i + 1.0, per)), f); }
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float n2(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y);
}
float n2p(vec2 p, float per) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float x0 = mod(i.x, per); float x1 = mod(i.x + 1.0, per);
	return mix(mix(h2(vec2(x0, i.y)), h2(vec2(x1, i.y)), f.x), mix(h2(vec2(x0, i.y + 1.0)), h2(vec2(x1, i.y + 1.0)), f.x), f.y);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	if (r > 1.0) discard;
	if (solid && face <= 0.0 && r < body * 0.985) discard;
	if (face > 0.0) {
		float far = smoothstep(4.0, 14.0, cam_d / max(size, 1.0));
		ALPHA = max(face * far, 0.85 * murk) * (1.0 - smoothstep(body * 0.92, body * 1.1, r));   // covers instead of adding: a disc nothing hides keeps its brightness
		float e = min(r / body, 1.0);
		ALBEDO = tint * ALPHA * (0.92 + 0.3 * (1.0 - e * e) + 0.45 * pow(e, 7.0));   // glaring middle, burning rim: never a matt ball
	} else {
		float ang = atan(c.y, c.x);
		float x = max(r - body, 0.0) / max(1.0 - body, 0.01);   // 0 at the surface, 1 at the edge
		float glow = exp(-x * 5.0) * 0.9 + exp(-x * 14.0) * 0.8;
		float u = ang / 6.2831853 + 0.5;
		float st = n1p(u * 44.0 + TIME * 0.02, 44.0) * 0.6 + n1p(u * 119.0 - TIME * 0.035, 119.0) * 0.4;
		// Tongues of corona licking outward: long angular streaks whose
		// brightness drifts away from the star (stretched 2D noise, no bands).
		// Two offset lattices averaged so no cell grid shows up close.
		vec2 q1 = vec2(u * 150.0, x * 2.5 - TIME * 0.12);
		vec2 q2 = vec2(u * 358.0, x * 5.0 - TIME * 0.2 + 9.0);
		float lick = (n2p(q1, 150.0) + n2p(q1 + vec2(75.0, 0.5), 150.0)) * 0.3 + (n2p(q2, 358.0) + n2p(q2 + vec2(179.0, 0.5), 358.0)) * 0.2;
		st = st * 0.55 + lick * 0.6;
		glow *= 1.0 + rays * (st - 0.5) * 1.2 * smoothstep(0.0, 0.25, x);
		glow *= 1.0 - smoothstep(0.75, 1.0, r);
		if (near_fade > 0.0) glow *= smoothstep(near_fade * 0.35, near_fade, cam_d);
		ALBEDO = tint * glow * strength;
		ALPHA = 0.0;   // light that only adds
	}
}
