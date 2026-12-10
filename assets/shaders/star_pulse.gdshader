shader_type spatial;
// A pulse leaving a star (G 2026-12-10 19:03: "if a magnetar or any other
// star pulses and sends stuff out make it also visually pulse from the star
// and outward"). A camera-facing quad drawing one expanding shell of the
// star's light as seen from outside: brightest at the shell's limb, torn
// into filaments and streaks so it never reads as a clean circle, a faint
// wake behind the front. phase 0 = leaving the surface, 1 = gone.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float phase = 0.0;
uniform float body = 0.1;           // star radius / quad radius
uniform vec3 tint = vec3(1.0, 0.8, 0.6);
uniform float strength = 1.0;
uniform float seed = 0.0;

varying vec3 v_centre;
void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	v_centre = MODEL_MATRIX[3].xyz;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
}

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// Value noise that wraps every `per` cells in x (seamless round the ring).
float vnp(vec2 p, float per) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, per);
	float x1 = mod(i.x + 1.0, per);
	return mix(mix(h21(vec2(x0, i.y)), h21(vec2(x1, i.y)), f.x), mix(h21(vec2(x0, i.y + 1.0)), h21(vec2(x1, i.y + 1.0)), f.x), f.y);
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float b = length(c);
	if (b > 1.0) discard;
	float a = atan(c.y, c.x) / 6.2831853 + 0.5;
	float p = clamp(phase, 0.0, 1.0);
	// The front eases out: fast off the surface, slowing as it thins.
	float R = mix(body, 0.97, 1.0 - pow(1.0 - p, 2.2));
	// Filaments: the front is ragged, pushed further out in some directions.
	float rag = vnp(vec2(a * 28.0, seed + p * 1.5), 28.0) * 0.6 + vnp(vec2(a * 9.0, seed * 1.7), 9.0) * 0.4;
	float Rf = R * (1.0 + (rag - 0.5) * 0.12 * (0.3 + p));
	// Seen through the shell: brightest at its limb (a thin sphere).
	float x = b / max(Rf, 1e-3);
	float limb = x < 1.0 ? 1.0 / sqrt(max(1.0 - x * x, 0.04)) * 0.18 : 0.0;
	float front = exp(-pow((b - Rf) / (0.018 + 0.05 * p), 2.0));
	// A wake of streaks behind the front, radial, fading inward.
	float streak = vnp(vec2(a * 64.0, seed * 3.1), 64.0);
	float wake = smoothstep(Rf * 0.55, Rf, b) * step(b, Rf) * (0.25 + 0.75 * streak) * 0.35;
	// Torn: the front breaks into arcs and knots, never a whole ring.
	float gap = smoothstep(0.3, 0.7, vnp(vec2(a * 13.0, seed * 2.3 + p * 0.8), 13.0));
	float knots = pow(vnp(vec2(a * 40.0, seed * 0.7 + p * 2.0), 40.0), 3.0) * 1.5;
	float e = front * (0.15 + 0.85 * gap) * (0.4 + 0.6 * rag + knots) + limb * 0.22 * (0.3 + 0.7 * gap) + wake * 0.7;
	// Thins and fades as it goes; never inside the star itself.
	e *= (1.0 - smoothstep(0.55, 1.0, p)) * smoothstep(body * 0.95, body * 1.15, b);
	e *= 1.0 - smoothstep(0.85, 1.0, b);
	ALBEDO = tint * e * strength * 0.7;
}
