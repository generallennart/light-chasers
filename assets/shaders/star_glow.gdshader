shader_type spatial;
// A star's glow (art thread): a camera-facing quad, soft radial light that
// falls off with distance from the disc, broken into faint streamers. No
// rim, no ring (G: "just circles"). Additive; the body draws over it.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(1.0, 0.85, 0.6);
uniform float body = 0.3;       // star radius as a fraction of the quad radius
uniform float strength = 1.0;
uniform float rays = 1.0;       // streamer contrast
uniform float seed = 0.0;

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
}

float h(float x) { return fract(sin(x * 91.17 + seed) * 43758.5453); }
float n1(float x) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h(i), h(i + 1.0), f); }

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	if (r > 1.0) discard;
	float ang = atan(c.y, c.x);
	float x = max(r - body, 0.0) / max(1.0 - body, 0.01);   // 0 at the surface, 1 at the edge
	float glow = exp(-x * 5.0) * 0.9 + exp(-x * 14.0) * 0.8;
	float st = n1(ang * 7.0 + TIME * 0.02) * 0.6 + n1(ang * 19.0 - TIME * 0.035) * 0.4;
	glow *= 1.0 + rays * (st - 0.5) * 1.2 * smoothstep(0.0, 0.25, x);
	glow *= 1.0 - smoothstep(0.75, 1.0, r);
	ALBEDO = tint * glow * strength;
}
