shader_type canvas_item;
// Wormhole transit (v0.15, vision: "an animation through impossible
// spaces", not a hyperspace tunnel): space folds over on itself. The real
// view is mirrored into wedges round the middle and tiled inward in
// log-polar rings (a Droste zoom), so you fall through endless copies of the
// same space: the old system, then (after the swap at 0.5) the destination
// seen many times at once, with your own ship repeated ahead of you. Slow
// and smooth: no flash, no strobing. Same visual language as Tangled space.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
// In a match the world is drawn into split view 0's SubViewport: read that
// texture directly (no back-buffer copy, which left stale rectangles).
uniform sampler2D view_tex : filter_linear, repeat_disable;
uniform bool use_view = false;
uniform float fold = 0.0;       // 0 = plain view .. 1 = fully folded
uniform float fall = 0.0;       // how far we have fallen inward (log units)
uniform float twist = 0.0;      // slow turn of the whole fold (rad)
uniform float wedges = 6.0;
uniform float aspect = 1.777;
uniform vec3 tint = vec3(0.6, 0.8, 0.7);

const float L = 0.9;            // one ring = scale x e^0.9 (~2.5x)

vec2 folded(vec2 c, float f) {
	// The fully folded point, then a straight blend from the plain view.
	// (Blending ANGLES tore a seam along the atan cut at +-pi.)
	float r = max(length(c), 1e-4);
	float a = atan(c.y, c.x) + twist;
	// Mirror wedges (kaleidoscope): every wedge is the same slice of view.
	float w = 6.2831853 / wedges;
	float a2 = abs(mod(a, w) - 0.5 * w) + 0.5 * w;
	// A spiral, not circles: the angle winds with depth (Droste spiral).
	float lr = log(r);
	a2 += 0.55 * (lr + fall);
	// Log-polar tiling: rings inward, each a smaller copy, drifting inward.
	float lr2 = mod(lr + fall + (abs(mod(a, w) - 0.5 * w)) * L / w, L) - L + log(0.62);
	vec2 full = vec2(cos(a2), sin(a2)) * exp(lr2);
	return mix(c, full, f);
}

void fragment() {
	vec2 base = use_view ? UV : SCREEN_UV;
	vec2 c = base - 0.5;
	c.x *= aspect;
	vec2 s = folded(c, fold);
	s.x /= aspect;
	vec2 uv = s + 0.5;
	vec2 cu = clamp(uv, vec2(0.0), vec2(1.0));
	vec3 col = use_view ? textureLod(view_tex, cu, 0.0).rgb : textureLod(screen_tex, cu, 0.0).rgb;
	// Something to fold: lift the darks so stars, nebula and bodies show in
	// every copy (space here glows faintly with the hollow's tint).
	col = mix(col, 1.0 - pow(1.0 - clamp(col, 0.0, 1.0), vec3(1.8)), fold * 0.8);
	col += tint * 0.05 * fold;
	// Fold lines glow faintly (the hollow's light): wedge edges and the
	// spiral creases, so the fold reads as space bent over, never a seam.
	float r = max(length(c), 1e-4);
	float wa = atan(c.y, c.x) + twist;
	float w = 6.2831853 / wedges;
	float wm = abs(mod(wa, w) - 0.5 * w);
	float wedge = smoothstep(0.5 * w - 0.03, 0.5 * w, wm);
	float sp = fract((log(r) + fall + wm * L / w) / L);
	float spiral = smoothstep(0.93, 1.0, sp) + smoothstep(0.07, 0.0, sp);
	col += tint * (0.22 * wedge + 0.3 * spiral) * fold * smoothstep(0.02, 0.12, r);
	// Off-frame samples (clamped) would smear: fade them into the hollow's fog.
	float off = max(max(-uv.x, uv.x - 1.0), max(-uv.y, uv.y - 1.0));
	col = mix(col, tint * 0.12, smoothstep(0.0, 0.05, off) * fold);
	COLOR = vec4(col, 1.0);
}
