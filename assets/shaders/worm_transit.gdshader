shader_type canvas_item;
// Wormhole transit (G v0.15: "some animation of you moving through these
// impossible spaces"). A full-screen pass over the real view, so the crew on
// the ship see their own world swallowed and the far system come up ahead:
//  0.00-0.30  the mouth closes in: the view pinches toward the centre, rim
//             darkens into a turning throat wall
//  0.30-0.70  the throat: the view is wrapped into a bending tunnel of
//             streaming light (the Tangled-space hollow look: the scene folded
//             onto itself), the far end a small warped window
//  ~0.50      the ship is moved (galaxy): what the window shows is the
//             destination; a bright breath hides the swap
//  0.70-1.00  it opens out: the window widens to the whole view
render_mode unshaded;

uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float progress = 0.0;
uniform float bend = 1.0;      // how far the tunnel snakes
uniform vec3 wall = vec3(0.55, 0.7, 1.0);
uniform float aspect = 1.7778;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

vec2 mirror(vec2 x) { return 1.0 - abs(mod(x, 2.0) - 1.0); }

void fragment() {
	float t = clamp(progress, 0.0, 1.0);
	// How "inside" we are: 0 outside, 1 deep in the throat.
	float deep = smoothstep(0.0, 0.32, t) * (1.0 - smoothstep(0.68, 1.0, t));
	vec2 uv = SCREEN_UV;
	// The tunnel's far end snakes round the screen centre as it bends.
	vec2 bendc = vec2(0.5) + vec2(sin(t * 9.0), cos(t * 7.0)) * 0.08 * bend * deep;
	vec2 d = (uv - bendc) * vec2(aspect, 1.0);
	float r = length(d);
	float a = atan(d.y, d.x);
	// The window: the part of the real view still seen straight ahead.
	float win = mix(1.2, 0.09, deep);
	float inwin = 1.0 - smoothstep(win * 0.85, win, r);
	// Inside the window the view is warped (lensed) and pulled in.
	// The whole view squeezed into the window, rippling (lensed).
	vec2 wv = vec2(0.5) + (uv - bendc) * mix(1.0, 0.75 / win, deep) * (1.0 + deep * 0.03 * sin(r * 40.0 - TIME * 5.0));
	vec3 view = texture(screen, mirror(wv)).rgb;
	// The wall: the scene folded onto a tube (depth = 1/r), streaming past.
	float z = 0.12 / max(r, 0.02) + t * 14.0;
	vec2 tube = vec2(a / 6.2831853 + 0.5 + z * 0.03 * bend, fract(z * 0.25));
	vec3 folded = texture(screen, mirror(tube * 2.0)).rgb;
	float streak = pow(vnoise(normalize(d) * 4.0 + vec2(z * 3.0, z * 1.7)), 3.0) * 2.2;   // no seam where the angle wraps
	float rings = 0.5 + 0.5 * sin(z * 6.2831853);
	vec3 wallc = folded * 0.55 + wall * (0.15 + streak * 0.9 + rings * 0.12);
	// Wall fades to black toward the rim (the throat's depth).
	wallc *= smoothstep(1.4, 0.15, r);
	vec3 col = mix(wallc, view, inwin);
	// Breath of light that hides the swap.
	float breath = exp(-pow((t - 0.5) / 0.03, 2.0));
	col += wall * breath * 0.8;
	// Outside the transit, pass the view through untouched.
	COLOR = vec4(mix(texture(screen, uv).rgb, col, smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.92, 1.0, t))), 1.0);
}
