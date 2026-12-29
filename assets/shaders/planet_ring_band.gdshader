shader_type spatial;
// A gas giant's ring band (G v0.15: "planet with rings looks odd"): a thin
// flat annulus of many fine ringlets with gaps, lit by the star, with the
// planet's shadow cut across the far side. Drawn where the galaxy puts the
// ring's ice rocks (galaxy_gen _planet_extras: rings in the planet's XZ plane).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

global uniform vec3 lc_day;   // as in planet.gdshader
uniform float inner = 1.35;     // in planet radii
uniform float outer = 2.1;
uniform vec3 tint = vec3(0.82, 0.78, 0.7);
uniform vec3 to_star = vec3(0.0, 0.0, 1.0);   // local, normalised
uniform float seed = 0.0;
uniform float opacity = 0.7;

varying vec3 lp;

void vertex() { lp = VERTEX; }

float h11(float x) { return fract(sin(x * 127.1 + seed * 3.7) * 43758.5453); }
float n1(float x) { float i = floor(x); float f = fract(x); f = f * f * (3.0 - 2.0 * f); return mix(h11(i), h11(i + 1.0), f); }

void fragment() {
	// lp in planet radii (the mesh is a unit plane scaled to outer * 2).
	float r = length(lp.xz);
	if (r < inner || r > outer) { discard; }
	float u = (r - inner) / (outer - inner);
	// Ringlets: fine bands + broad density swells + two clear gaps.
	float fine = n1(u * 140.0) * 0.5 + n1(u * 47.0) * 0.5;
	float broad = 0.55 + 0.45 * n1(u * 6.0 + 2.0);
	float gap = smoothstep(0.0, 0.015, abs(u - 0.62)) * smoothstep(0.0, 0.008, abs(u - 0.83));
	float dens = broad * (0.45 + 0.55 * fine) * gap;
	dens *= smoothstep(0.0, 0.06, u) * smoothstep(1.0, 0.9, u);   // soft edges
	// Planet shadow: points whose line to the star passes through the planet.
	vec3 p = vec3(lp.x, 0.0, lp.z);
	float along = dot(p, to_star);
	float miss = length(p - to_star * along);
	float shadow = (along < 0.0) ? smoothstep(0.92, 1.04, miss) : 1.0;
	// Lit from the star's side, faintly from behind (forward scatter).
	float lit = 0.35 + 0.65 * clamp(abs(to_star.y) * 1.5 + 0.35, 0.0, 1.0);
	vec3 col = tint * (0.75 + 0.35 * fine) * lit * mix(0.12, 1.0, shadow);
	ALBEDO = col * lc_day;
	ALPHA = clamp(dens * opacity, 0.0, 0.92);
}
