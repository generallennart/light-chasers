// Star heat on a shield arc (sun-shield, vision 12-18). A next_pass over
// clarity's additive arc veil. MIX blend on purpose: added light vanishes
// against a bright star, so the arc reads by dark hex seams + a dark rim line
// (darker than the star) and a pale hot sheen (lighter than orange, and than
// black space). Readable in grey, no hue needed.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform float heat = 0.0;     // ship.shield_heat: 0 none, 1+ the arc is losing
uniform float fill = 1.0;     // arc hp / arc max
uniform float half_ang = 1.0; // cap half angle (rad)
uniform float seed = 0.0;
uniform float failing = 0.0; // Clarity.sun_heat_state == 2

varying vec3 v_d;

void vertex() {
	v_d = normalize(VERTEX);
}

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

// Hex cell: returns (edge distance 0 at seam .. 0.5 centre, cell id hash).
vec2 hex(vec2 p) {
	const vec2 s = vec2(1.0, 1.7320508);
	vec4 c = floor(vec4(p, p - vec2(0.5, 1.0)) / s.xyxy) + 0.5;
	vec4 h = vec4(p - c.xy * s, p - (c.zw + 0.5) * s);
	vec4 g = dot(h.xy, h.xy) < dot(h.zw, h.zw) ? vec4(h.xy, c.xy) : vec4(h.zw, c.zw + 0.5);
	vec2 a = abs(g.xy);
	float e = 0.5 - max(dot(a, s * 0.5), a.x);
	return vec2(e, h21(g.zw));
}

void fragment() {
	float k = smoothstep(0.03, 1.15, heat);           // brighter as the drain rises
	if (k <= 0.001) discard;
	float th = acos(clamp(v_d.z, -1.0, 1.0)) / max(half_ang, 0.01);  // 0 facing .. 1 rim
	vec2 p = v_d.xy / max(sin(min(half_ang, 1.5)), 0.2);
	// failing (clarity's one definition) -> stutter, harder as it empties; cells drop out
	float danger = failing * (0.55 + 0.45 * smoothstep(0.5, 0.1, fill));
	vec2 hx = hex(p * 5.0);
	float shim = vnoise(p * 3.2 + vec2(0.0, -TIME * 0.55)) * 0.6 + vnoise(p * 7.0 + vec2(TIME * 0.2, -TIME * 1.1)) * 0.4;
	float seam = 1.0 - smoothstep(0.025, 0.085, hx.x);
	float rim = smoothstep(0.80, 0.97, th);
	float rim_dark = smoothstep(0.9, 0.97, th);
	float fres = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.0);
	// hot sheen: strongest facing the heat (centre), shimmering upward
	// a slow bright band sweeps up the cap (heat rising off it), ~3 s per pass
	float by = p.y - (fract(TIME * 0.32 + seed * 0.13) * 2.8 - 1.4);
	float band = exp(-by * by * 9.0);
	float hot = (0.16 + 0.34 * shim) * (1.0 - 0.45 * th) + 0.32 * band * (1.0 - th) + 0.3 * rim * (1.0 - rim_dark) + 0.15 * fres;
	// failing: cells go dark one by one as fill drops, whole arc stutters
	float gone = danger * step(hx.y, clamp(1.0 - fill / 0.5, 0.0, 1.0) * 0.9);
	float flick = mix(1.0, 0.25 + 1.0 * step(0.45, h21(vec2(floor(TIME * 11.0), seed))), danger);
	vec3 hot_c = vec3(1.0, 0.92, 0.76);
	vec3 dark_c = vec3(0.14, 0.06, 0.03);
	float a_hot = clamp(hot * k * flick * (1.0 - gone), 0.0, 0.78);
	float a_dark = clamp((seam * (0.4 + 0.25 * danger) + rim_dark * 0.7 + gone * 0.35) * k, 0.0, 0.75);
	ALBEDO = mix(hot_c, dark_c, a_dark / max(a_hot + a_dark, 0.001));
	ALPHA = clamp(a_hot + a_dark, 0.0, 0.85);
}
