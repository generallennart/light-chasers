shader_type spatial;
// Planetary rings: banded, gappy, translucent, lit dimly. Quad in XZ.
render_mode cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 col : source_color = vec3(0.7, 0.65, 0.55);
uniform float inner = 0.55;     // as a fraction of the quad's half size
uniform float seed = 0.0;

float h(float x) { return fract(sin(x * 127.1 + seed) * 43758.5453); }
float n1(float x) { float i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h(i), h(i + 1.0), f); }

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	if (r > 1.0 || r < inner) discard;
	float k = (r - inner) / (1.0 - inner);
	float bands = n1(k * 60.0) * 0.6 + n1(k * 220.0) * 0.4;
	float gap = smoothstep(0.02, 0.0, abs(k - 0.62)) ;
	float a = smoothstep(0.0, 0.05, k) * smoothstep(1.0, 0.9, k) * (0.25 + 0.6 * bands) * (1.0 - gap);
	ALBEDO = col * (0.6 + 0.5 * bands);
	ALPHA = a * 0.8;
}
