shader_type canvas_item;
// Wormhole transit (v0.15, vision: "an animation through impossible
// spaces", not a hyperspace tunnel): space folds over on itself. The real
// view is mirrored into wedges round the middle and tiled inward in
// log-polar rings (a Droste zoom), so you fall through endless copies of the
// same space: the old system, then (after the swap at 0.5) the destination
// seen many times at once, with your own ship repeated ahead of you. Slow
// and smooth: no flash, no strobing. Same visual language as Tangled space.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float fold = 0.0;       // 0 = plain view .. 1 = fully folded
uniform float fall = 0.0;       // how far we have fallen inward (log units)
uniform float twist = 0.0;      // slow turn of the whole fold (rad)
uniform float wedges = 6.0;
uniform float aspect = 1.777;
uniform vec3 tint = vec3(0.6, 0.8, 0.7);

const float L = 0.9;            // one ring = scale x e^0.9 (~2.5x)

vec2 folded(vec2 c, float f) {
	float r = max(length(c), 1e-4);
	float a = atan(c.y, c.x) + twist * f;
	// Mirror wedges (kaleidoscope): every wedge is the same slice of view.
	float w = 6.2831853 / wedges;
	float am = abs(mod(a, w) - 0.5 * w);
	// Pull the wedge back toward the screen's own angle as f falls to 0.
	float a2 = mix(a, am + 0.5 * w, f);
	// Log-polar tiling: rings inward, each a smaller copy, drifting inward.
	float lr = log(r);
	// A spiral, not circles: the angle winds with depth (Droste spiral).
	a2 += f * 0.55 * (lr + fall);
	float lr2 = mix(lr, mod(lr + fall + a2 * L / 6.2831853, L) - L + log(0.62), f);
	float r2 = exp(lr2);
	return vec2(cos(a2), sin(a2)) * r2;
}

void fragment() {
	vec2 c = SCREEN_UV - 0.5;
	c.x *= aspect;
	vec2 s = folded(c, fold);
	s.x /= aspect;
	vec2 uv = s + 0.5;
	vec3 col = textureLod(screen_tex, clamp(uv, vec2(0.0), vec2(1.0)), 0.0).rgb;
	// Seams between rings and wedges: a faint hollow-tinted crease, so the
	// fold reads as space bending, not a broken picture.
	float r = max(length(c), 1e-4);
	float wa = atan(c.y, c.x) + twist * fold;
	float w = 6.2831853 / wedges;
	float wedge = 1.0 - abs(mod(wa, w) / w - 0.5) * 2.0;           // 1 at a wedge edge
	float crease = smoothstep(0.95, 1.0, wedge) * 0.25;   // no ring lines: circles read as targets
	col = mix(col, col * 0.55 + tint * 0.18, crease * fold);
	// Off-frame samples (clamped) would smear: fade them into the hollow's fog.
	float off = max(max(-uv.x, uv.x - 1.0), max(-uv.y, uv.y - 1.0));
	col = mix(col, tint * 0.12, smoothstep(0.0, 0.05, off) * fold);
	COLOR = vec4(col, 1.0);
}
