shader_type canvas_item;
// How a curved hollow of Tangled space looks from inside (art thread, round
// 3; G 13:15 "make some hyperbolic or the reverse... spaces"). Gameplay:
// Galaxy.tangle_scale (speed 1 -+ 0.6 rho^2). Looks:
//  - HYPERBOLIC (negative curvature, Poincare ball): geodesics spread, so
//    everything away from the centre of view shrinks and crowds outward;
//    straight lines bow. A barrel warp that deepens toward the rim.
//  - SPHERICAL (positive curvature): geodesics meet again, so far things
//    loom LARGER toward the edges and the light that went all the way round
//    shows the antipodal image: a faint upside-down ghost of the view.
// Both breathe slowly. Strength grows with rho (0 centre .. 1 rim).
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform int curve = 0;          // 0 flat, 1 hyperbolic, 2 spherical
uniform float rho = 0.0;
uniform float amount = 1.0;     // fades in/out on entering/leaving
uniform vec3 tint = vec3(0.6, 0.8, 0.7);
uniform float aspect = 1.777;

void fragment() {
	vec2 c = SCREEN_UV - 0.5;
	c.x *= aspect;
	float r = length(c);
	float k = (0.05 + 0.12 * rho * rho) * amount;   // mild: the crosshair stays true
	k *= 1.0 + 0.12 * sin(TIME * 0.6);
	vec2 src = c;
	vec3 col;
	if (curve == 1) {
		// Corners stay put; the middle swells and the rim crowds together
		// (Poincare ball), so the frame edge never shows.
		float rmax2 = 0.25 * aspect * aspect + 0.25;
		src = c * (1.0 + k * (r * r - rmax2) * 2.2);
	} else if (curve == 2) {
		// Pincushion: sample nearer the middle (the edge looms large).
		src = c / (1.0 + k * r * r * 2.2);
	}
	// Slight drift sideways round the middle: space here doesn't sit still.
	float sw = (curve == 0 ? 0.0 : 0.04) * amount * rho * sin(TIME * 0.3 + r * 3.0);
	src = vec2(src.x * cos(sw) - src.y * sin(sw), src.x * sin(sw) + src.y * cos(sw));
	src.x /= aspect;
	vec2 suv = src + 0.5;
	// Chromatic split at the rim (each colour bends a little differently
	// as the warp steepens).
	vec2 dch = (suv - SCREEN_UV) * 0.035;
	col.r = textureLod(screen_tex, clamp(suv + dch, vec2(0.0), vec2(1.0)), 0.0).r;
	col.g = textureLod(screen_tex, clamp(suv, vec2(0.0), vec2(1.0)), 0.0).g;
	col.b = textureLod(screen_tex, clamp(suv - dch, vec2(0.0), vec2(1.0)), 0.0).b;
	// Off the edge (barrel looks past the frame): fade to the hollow's fog.
	float off = max(max(-suv.x, suv.x - 1.0), max(-suv.y, suv.y - 1.0));
	col = mix(col, tint * 0.25, smoothstep(0.0, 0.08, off));
	if (curve == 2) {
		// The antipodal image: the view turned half round, faint and tinted.
		vec3 anti = textureLod(screen_tex, vec2(1.0) - SCREEN_UV, 0.0).rgb;
		col += anti * tint * (0.08 + 0.22 * rho) * amount;
	}
	COLOR = vec4(col, 1.0);
}
