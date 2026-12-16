shader_type spatial;
// Wormhole transit v3 (vision r2): the fold lives BEHIND the real things.
// A huge inside-out sphere round the camera, depth-tested, so your ship and
// everything near (echoes, passing copies of the scenery) stays sharp and
// unfolded; only far space is replaced by nested, turning copies of the
// view (a Droste spiral round a drifting, off-axis point). No mirror
// wedges, no drawn lines, no lifted darks: real sky at full strength.
render_mode unshaded, cull_front, depth_draw_never, fog_disabled, shadows_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float fold = 0.0;       // 0 = plain view .. 1 = fully folded
uniform float fall = 0.0;       // how far we have fallen inward (rings)
uniform float twist = 0.0;      // slow turn of the whole fold (rad)
uniform vec2 centre = vec2(0.5);
uniform float aspect = 1.777;
// The departure view, saved just before the swap: for half a second copies
// of both skies show at once (the old one receding), never a cut.
uniform sampler2D old_tex : filter_linear, repeat_disable;
uniform float old_mix = 0.0;

const float L = 0.5;            // one copy = scale x e^0.5 (~1.65x)
// Copies are taken from an OUTER ring of the view and shrunk inward, so no
// copy is ever magnified (sharp at any resolution); outside the ring the
// real view stays.
uniform float RA = 0.46;      // set per frame: wider early in the ride          // copies are taken from this ring of the view
const float TURN = 0.7;         // each nested copy turns this much more (rad)

vec3 view_at(vec2 uv, vec3 plain, float old) {
	vec2 cu = clamp(uv, vec2(0.0), vec2(1.0));
	vec3 c = textureLod(screen_tex, cu, 0.0).rgb;
	if (old > 0.0) {
		c = mix(c, textureLod(old_tex, cu, 0.0).rgb, old);
	}
	float off = max(max(-uv.x, uv.x - 1.0), max(-uv.y, uv.y - 1.0));
	return mix(c, plain, smoothstep(-0.02, 0.12, off));
}

// Copy n of the view at screen point c (centre-relative, aspect units).
vec2 copy_uv(vec2 c, float n) {
	float s = exp(-n * L);   // n <= 0: s >= 1 maps inner points outward = the view shrunk
	float a = n * TURN + twist + 0.4 * log(max(length(c), 1e-4));
	vec2 q = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * (c * s);
	q.x /= aspect;
	return centre + q;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 plain = textureLod(screen_tex, uv, 0.0).rgb;
	vec3 live = plain;
	if (old_mix > 0.0) {
		plain = mix(plain, textureLod(old_tex, uv, 0.0).rgb, old_mix * 0.85);
	}
	vec2 c = uv - centre;
	c.x *= aspect;
	float r = max(length(c), 1e-4);
	// Which copy: the one whose ring of the view lands here. Two copies
	// cross-fade over the ring edge (no hard circle).
	// Rings are counted inward from RA; ring k shows the view shrunk by
	// e^(kL) (k >= 0 only: shrinking, never magnifying).
	float t = (log(RA) - log(r)) / L + fract(fall);
	float n = floor(t);
	float f = t - n;
	float k = n - fract(fall);
	// Every other ring keeps the departure sky a while after the swap.
	float pa = mod(n + floor(fall), 2.0) < 0.5 ? old_mix : old_mix * 0.3;
	float pb = mod(n + floor(fall), 2.0) < 0.5 ? old_mix * 0.3 : old_mix;
	vec3 a = view_at(copy_uv(c, -max(k, 0.0)), plain, pa);
	vec3 b = view_at(copy_uv(c, -max(k + 1.0, 0.0)), plain, pb);
	vec3 folded = mix(a, b, smoothstep(0.7, 1.0, f));
	// Only inside the ring (soft edge), and the way ahead (the drifting
	// centre) stays plain: where you go; keeps the middle calm.
	float w = fold * smoothstep(0.1, 0.2, r) * (1.0 - smoothstep(RA * 0.92, RA * 1.08, r));
	ALBEDO = mix(mix(live, plain, fold), folded, w);
}
