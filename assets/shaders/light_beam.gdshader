shader_type spatial;
// A beam of light or plasma (pulsar beams, quasar jets): a cone, brightest
// along its axis, soft at the sides (no hard edge), fading with length,
// with knots streaming outward. Additive.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(0.85, 0.9, 1.0);
uniform float strength = 1.0;
uniform float flow = 0.6;      // knots streaming outward (per second, in lengths)
uniform float knots = 1.0;
uniform float seed = 0.0;
uniform bool sheet = false;    // flattened along local X: fade toward the sheet's edges

varying float along;
varying float across;
void vertex() {
	along = 1.0 - UV.y;
	across = abs(VERTEX.x) / max(length(VERTEX.xz), 0.0001);
}   // 0 at the source, 1 at the far end

float h(float x) { return fract(sin(x * 78.233 + seed) * 43758.5453); }
float n1(float x) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h(i), h(i + 1.0), f); }

void fragment() {
	float face = abs(dot(NORMAL, VIEW));
	float core = sheet ? pow(1.0 - across * across, 1.6) * (0.4 + 0.6 * face) : pow(face, 2.2);
	float k = n1(along * 18.0 - TIME * flow * 18.0) * 0.6 + n1(along * 47.0 - TIME * flow * 40.0) * 0.4;
	float fade = (1.0 - smoothstep(0.35, 1.0, along)) * smoothstep(0.0, 0.03, along);
	float lum = core * fade * (1.0 + knots * (k - 0.5) * 1.4) * strength;
	ALBEDO = tint * lum;
}
