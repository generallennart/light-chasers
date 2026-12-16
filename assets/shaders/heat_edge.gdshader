shader_type canvas_item;
// Inside a solar prominence (Clarity.prominence_in): a warm shimmer creeping
// in from the edges of the game view, pulsing with the burn. Brightness and
// moving texture, never a red tint (G is deutan/protan); the centre stays
// clear so the pilot can fly out. Additive, never a full-screen flash.
render_mode blend_add, unshaded;

uniform float amount = 0.0;    // 0..1 (eased Clarity.prominence_in)
uniform float pulse = 0.0;     // 0..1 burn beat
uniform float aspect = 1.777;
uniform vec3 tint = vec3(1.0, 0.8, 0.55);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	vec2 uv = UV;
	// Distance to the nearest edge, in screen heights.
	float dx = min(uv.x, 1.0 - uv.x) * aspect;
	float dy = min(uv.y, 1.0 - uv.y);
	// Soft minimum: rounded corners, no mitred seams.
	float d = -log(exp(-dx * 24.0) + exp(-dy * 24.0)) / 24.0 + 0.029;
	d = max(d, 0.0);
	// Heat haze: rising, wavering flames of light along the border.
	vec2 q = vec2(uv.x * aspect * 9.0, uv.y * 4.0);   // taller wisps: heat rising
	float n = vn(q + vec2(0.0, TIME * 1.6)) * 0.6 + vn(q * 2.3 - vec2(TIME * 0.7, TIME * 2.4)) * 0.4;
	float reach = 0.07 + 0.1 * amount + 0.05 * pulse;
	float band = 1.0 - smoothstep(0.0, reach * (0.7 + 0.6 * n), d);
	float k = band * amount * (0.55 + 0.45 * pulse) * (0.6 + 0.4 * n);
	COLOR = vec4(tint * k * 0.6, 1.0);
}
