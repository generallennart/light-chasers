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
uniform float on = 0.0;      // the arc takes star heat now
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
	if (on < 0.5) discard;
	// strong as soon as the arc takes heat, stronger as the drain rises
	float k = mix(0.7, 1.0, smoothstep(0.0, 1.0, heat));
	float th = acos(clamp(v_d.z, -1.0, 1.0)) / max(half_ang, 0.01);  // 0 facing .. 1 rim
	float ph = atan(v_d.y, v_d.x);
	vec2 p = v_d.xy / max(sin(min(half_ang, 1.5)), 0.2);
	// failing (clarity's one definition): stutter, rim breaks into dashes,
	// cells drop out as the arc empties
	float danger = failing * (0.6 + 0.4 * smoothstep(0.5, 0.1, fill));
	vec2 hx = hex(p * 5.0);
	float shim = vnoise(p * 3.2 + vec2(0.0, -TIME * 0.55)) * 0.6 + vnoise(p * 7.0 + vec2(TIME * 0.2, -TIME * 1.1)) * 0.4;
	// cells under ~8 px alias into speckle: fade seams/drop-outs out, the
	// rim + stutter carry the read from far
	float cell_px = 1.0 / max(length(fwidth(p * 5.0)), 1e-4);
	float near_k = smoothstep(5.0, 11.0, cell_px);
	float seam = (1.0 - smoothstep(0.025, 0.085, hx.x)) * near_k;
	// thick dark cool rim band (stands off the orange star), thin pale line inside it
	float rim_band = smoothstep(0.84, 0.88, th);
	float rim_line = smoothstep(0.78, 0.81, th) * (1.0 - smoothstep(0.82, 0.85, th));
	float dash = mix(1.0, step(0.42, fract(ph * 14.0 / 6.2831853 + TIME * 0.35)), failing);
	float gone = near_k * danger * step(hx.y, clamp(1.0 - fill / 0.5, 0.0, 1.0) * 0.9);
	// uneven "struggling" pulse, <= ~2.5 Hz, eased (no hard 11 Hz strobe:
	// motion comfort). Only the inner sheen/cells breathe; the rim stays.
	float tt = TIME * 2.2 + seed;
	float f0 = h21(vec2(floor(tt), seed)), f1 = h21(vec2(floor(tt) + 1.0, seed));
	float pulse = mix(f0, f1, smoothstep(0.0, 1.0, fract(tt)));
	float flick = mix(1.0, 0.35 + 0.65 * pulse, danger);
	// pale sheen: calm when holding; a slow band sweeps up the cap
	float by = p.y - (fract(TIME * 0.32 + seed * 0.13) * 2.8 - 1.4);
	float band = exp(-by * by * 9.0);
	float hot = (0.05 + 0.13 * shim + 0.2 * band) * (1.0 - rim_band) * (1.0 - 0.4 * th) + 0.75 * rim_line;
	vec3 hot_c = vec3(1.0, 0.95, 0.86);
	vec3 dark_c = vec3(0.04, 0.06, 0.11);   // cool near-black
	float a_hot = clamp(hot * k * flick * (1.0 - gone), 0.0, 0.8);
	float a_dark = clamp((seam * (0.3 + 0.3 * danger) + gone * 0.4) * (1.0 - rim_band) * flick * k + rim_band * 0.92 * dash, 0.0, 0.92);  // rim: full dark always
	ALBEDO = mix(hot_c, dark_c, a_dark / max(a_hot + a_dark, 0.001));
	ALPHA = clamp(a_hot + a_dark, 0.0, 0.92);
}
