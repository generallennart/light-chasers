shader_type spatial;
// A Dyson swarm collector sheet (art thread): hex cells of dark glassy
// collector under a pale metal frame, half the sheet long dead: missing
// cells, torn edges, scorch where the star cooked it. Lit by the star.
render_mode cull_disabled;

uniform float cells = 26.0;     // hex cells across the sheet
uniform float seed = 0.0;
uniform float live = 0.0;       // 1 = the one plate that still works: its cells glow in slow waves
uniform float tear = 0.35;      // how ragged the edges are

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

// Hex grid: cell id and distance to the cell border (0 at the border).
vec3 hex(vec2 p) {
	const vec2 r = vec2(1.0, 1.7320508);
	vec2 h = r * 0.5;
	vec2 a = mod(p, r) - h;
	vec2 b = mod(p - h, r) - h;
	vec2 g = dot(a, a) < dot(b, b) ? a : b;
	vec2 id = p - g;
	vec2 q = abs(g);
	float edge = 0.5 - max(dot(q, normalize(vec2(1.0, 1.7320508))), q.x);
	return vec3(id, edge);
}

void fragment() {
	vec2 uv = UV;
	// Torn edges and holes: big ragged bites out of the sheet.
	float rag = vn(uv * 6.0 + seed) * 0.6 + vn(uv * 17.0 - seed) * 0.4;
	float border = min(min(uv.x, 1.0 - uv.x), min(uv.y, 1.0 - uv.y));
	if (border < tear * 0.35 * rag * rag) discard;
	if (vn(uv * 3.0 + seed * 1.7) > 0.78 && rag > 0.45) discard;
	vec3 hx = hex(uv * cells * vec2(1.0, 1.15));
	float id = h21(hx.xy);
	// Some cells are gone: the frame still spans the hole.
	float frame = 1.0 - smoothstep(0.03, 0.07, hx.z);
	if (frame < 0.5 && id < 0.12) discard;
	float scorch = smoothstep(0.35, 0.8, vn(uv * 4.0 + 7.0 + seed));
	vec3 glass = mix(vec3(0.035, 0.05, 0.085), vec3(0.06, 0.05, 0.045), id * 0.6);
	glass *= 1.0 - 0.6 * scorch;
	vec3 metal = vec3(0.42, 0.42, 0.4) * (1.0 - 0.55 * scorch);
	ALBEDO = mix(glass, metal, frame);
	METALLIC = mix(0.85, 0.7, frame);
	ROUGHNESS = mix(0.12 + 0.4 * scorch, 0.55, frame);
	// A few cells still trickle a faint warm glow (the swarm isn't quite dead).
	float wave = 0.55 + 0.45 * sin(TIME * 1.1 + id * 5.0 - (hx.x + hx.y) * 0.35);
	EMISSION = vec3(1.0, 0.62, 0.22) * live * (1.0 - frame) * (1.0 - scorch * 0.8) * wave * step(0.25, id) * 0.9 + vec3(1.0, 0.55, 0.2) * step(0.993, id) * (1.0 - frame) * 0.12 * (0.6 + 0.4 * sin(TIME * 1.3 + id * 40.0));
}
