shader_type canvas_item;
// Falling into a black hole, seen by the one falling (art thread, round 3;
// G 13:15: "visually make entering a black hole the way science said").
// After A. Hamilton's (JILA) relativistic visualisations of a free fall into
// a Schwarzschild hole:
//  - crossing the horizon shows nothing special; the horizon still seems to
//    lie AHEAD, a dark region that keeps growing;
//  - the outside universe is squeezed into a shrinking patch BEHIND you,
//    brighter and bluer toward its rim (aberration + blueshift);
//  - near the singularity the light concentrates into a bright blueshifted
//    band round your waist (perpendicular to the fall) while straight ahead
//    and straight back go dim and red; tides stretch you along the fall;
//  - the hole's spin drags everything round (frame dragging).
// Full-screen remap of what the camera sees; progress u: 0 at the horizon,
// 1 at the singularity.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform mat4 inv_proj;
uniform mat4 proj;
uniform vec3 hole_dir = vec3(0.0, 0.0, -1.0);   // view space: toward the singularity
uniform vec3 spin_dir = vec3(0.0, 1.0, 0.0);    // view space: the hole's spin axis
uniform float u = 0.0;
uniform float chi = 0.7;
uniform float fade_in = 1.0;
// What lies outside, drawn where the inside optics put it even when it is
// off the camera's screen (G: the microquasar's jets "and it applies to
// them all"). Directions are view space, FROM the hole's centre.
uniform vec3 jet_dir = vec3(0.0, 1.0, 0.0);
uniform float jets = 0.0;              // 1 = this hole fires jets
uniform vec3 pt_dir[4];                // companion star, jet lobes, ...
uniform vec4 pt_col[4];                // rgb + angular size (radians)

vec3 rot(vec3 v, vec3 ax, float a) {
	return v * cos(a) + cross(ax, v) * sin(a) + ax * dot(ax, v) * (1.0 - cos(a));
}

void fragment() {
	vec4 vv = inv_proj * vec4(SCREEN_UV * 2.0 - 1.0, 1.0, 1.0);
	vec3 v = normalize(vv.xyz / vv.w);
	v.y = -v.y;   // canvas UV runs downward
	vec3 h = normalize(hole_dir);
	float uu = clamp(u, 0.0, 1.0);
	// Angle from straight BACK (away from the hole).
	float a_back = acos(clamp(dot(v, -h), -1.0, 1.0));
	// u < 0: still outside, closing in (-1 far, 0 at the horizon). The
	// shadow creeps in from every side while the outside gathers into one
	// bright circle behind you: a portal that keeps shrinking as you fall
	// (G 2026-12-10, after Space Engine's "Falling into a black hole").
	float s = clamp(0.5 + 0.5 * u, 0.0, 1.0);
	float a_max = radians(mix(185.0, 9.0, pow(s, 0.62)));
	// Which outside direction this pixel shows: the sky behind you is
	// squeezed into the portal; it holds ~60 degrees of it, so what it shows
	// is still on the camera's own picture.
	float squeeze = mix(1.0, radians(62.0) / a_max, smoothstep(0.0, 0.55, s));
	float a_src = min(a_back * max(squeeze, 1.0), 3.14159265);
	vec3 axis = cross(-h, v);
	vec3 src = length(axis) > 1e-4 ? rot(-h, normalize(axis), a_src) : -h;
	// Frame dragging: the whole sky is swung round the spin axis.
	src = rot(src, normalize(spin_dir), chi * uu * 2.4);
	// Tides: stretched along the fall, squeezed across it.
	float along = dot(src, h);
	src = normalize(src + h * along * 0.8 * uu);
	// Back to the screen (whatever falls off screen shows its nearest edge).
	vec3 sv = src;
	sv.y = -sv.y;
	vec4 c = proj * vec4(sv * 100.0, 1.0);
	vec2 suv = c.w > 0.0 ? c.xy / c.w * 0.5 + 0.5 : vec2(0.5) - normalize(sv.xy + vec2(1e-4)) * 0.5;
	float off = max(max(-suv.x, suv.x - 1.0), max(-suv.y, suv.y - 1.0));
	vec3 sky = textureLod(screen_tex, clamp(suv, vec2(0.002), vec2(0.998)), 0.0).rgb;
	sky = mix(sky, sky * 0.5 + vec3(0.02, 0.025, 0.04), smoothstep(0.0, 0.3, off));
	// The accretion disc, seen from inside: a golden band round the sky
	// in the disc plane, one side brighter (it swings toward you), riding
	// in the squeezed patch like everything else from outside.
	vec3 sp = normalize(spin_dir);
	float dz = dot(src, sp);
	float az = atan(dot(src, cross(sp, h)), dot(src, normalize(h - sp * dot(h, sp) + vec3(1e-4))));
	// Streaks wound round the disc: smooth noise along the azimuth (seamless).
	vec2 ring = vec2(cos(az), sin(az));
	float n1 = fract(sin(dot(floor(ring * 9.0 + uu * 6.0), vec2(12.9898, 78.233))) * 43758.5453);
	float streak = 0.5 + 0.5 * (sin(az * 17.0 + uu * 30.0 + n1 * 6.28) * 0.5 + sin(az * 5.0 - uu * 9.0) * 0.5);
	float discb = (exp(-pow(dz / 0.06, 2.0)) + 0.35 * exp(-pow(dz / 0.18, 2.0))) * streak * (0.6 + 0.5 * sin(az + 1.2));
	sky += vec3(1.0, 0.62, 0.28) * discb * 0.9 * smoothstep(-0.1, 0.1, u);
	// Jets: from deep inside they lie along the spin axis, both ways; light
	// from them is squeezed into the patch like the rest of the sky. A hot
	// core with a corkscrew of knots wound round it (precession), and the
	// faint wide cocoon.
	if (jets > 0.5) {
		for (int k = 0; k < 2; k++) {
			vec3 jd = normalize(jet_dir) * (k == 0 ? 1.0 : -1.0);
			float ang = acos(clamp(dot(src, jd), -1.0, 1.0));
			vec3 side = normalize(cross(jd, src) + vec3(1e-5));
			float twirl = atan(dot(side, normalize(cross(jd, vec3(0.31, 0.9, 0.2)))), dot(side, normalize(cross(jd, cross(jd, vec3(0.31, 0.9, 0.2))))));
			float core = exp(-pow(ang / 0.035, 2.0)) * 2.2;
			float knots = exp(-pow(ang / 0.12, 2.0)) * (0.5 + 0.5 * sin(twirl * 2.0 - ang * 60.0 + uu * 50.0)) * 0.8;
			float cocoon = exp(-pow(ang / 0.3, 2.0)) * 0.25;
			sky += vec3(0.62, 0.78, 1.0) * (core + knots + cocoon);
		}
	}
	// Bright outside things (companion star, lobes): soft sources.
	for (int k = 0; k < 4; k++) {
		if (pt_col[k].a <= 0.0) { continue; }
		float ang = acos(clamp(dot(src, normalize(pt_dir[k])), -1.0, 1.0));
		sky += pt_col[k].rgb * (exp(-pow(ang / pt_col[k].a, 2.0)) * 1.5 + exp(-pow(ang / (pt_col[k].a * 4.0), 2.0)) * 0.3);
	}
	// Blueshift and brightening toward the portal's rim, and the ring of
	// light that skimmed the photon sphere: a thin bright edge.
	float q = a_back / a_max;
	float rim = smoothstep(0.35, 1.0, q);
	float deep = smoothstep(-0.6, 0.4, u);
	float boost = 1.0 + (0.6 + 2.0 * uu) * rim * deep;
	vec3 blue = vec3(0.75, 0.88, 1.25);
	vec3 col = sky * boost * mix(vec3(1.0), blue, rim * (0.4 + 0.6 * uu) * deep);
	float pring = exp(-pow((q - 0.955) / 0.035, 2.0)) * smoothstep(-0.8, -0.2, u);
	col += (vec3(0.55, 0.68, 1.0) * 0.6 + sky * 1.8) * pring;
	// Beyond it: the shadow, black (the horizon that never arrives).
	float inside_patch = 1.0 - smoothstep(a_max * 0.97, a_max * 1.03, a_back);
	col *= inside_patch;
	// Near the end: the waist band (perpendicular to the fall) blazes blue,
	// fore and aft go dim and red.
	float waist = exp(-pow(dot(v, h) / mix(0.6, 0.12, uu), 2.0));
	float late = smoothstep(0.55, 0.95, uu);
	vec3 band = (sky * 2.5 + vec3(0.25, 0.35, 0.6)) * waist;
	col = mix(col, col * vec3(0.7, 0.35, 0.3) * (1.0 - waist) + band, late);
	// The last instant: everything goes to the band, then white, then out.
	col = mix(col, vec3(0.85, 0.92, 1.0) * waist * 2.0, smoothstep(0.93, 0.99, uu));
	col *= 1.0 - smoothstep(0.985, 1.0, uu);
	vec3 orig = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	COLOR = vec4(mix(orig, col, fade_in), 1.0);
}
