shader_type sky;
// Light Chasers space backdrop: stars, a faint galaxy band, nebula wisps, the
// system's star and up to three planets, all analytic (no textures, no
// clipping). Kept dark and low in saturation: ships own the strong colours.

uniform vec3 sun_dir = vec3(0.5, 0.35, -0.8);   // towards the star
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.85);
uniform float sun_size = 0.012;                 // angular radius (radians)
uniform float sun_glow = 1.0;
uniform vec3 band_dir = vec3(0.2, 0.9, 0.3);    // normal of the galaxy band plane
uniform vec3 band_color : source_color = vec3(0.30, 0.32, 0.38);
uniform float band_strength = 0.35;
uniform vec3 neb_color_a : source_color = vec3(0.35, 0.26, 0.16);
uniform vec3 neb_color_b : source_color = vec3(0.18, 0.18, 0.2);
uniform float neb_strength = 0.35;
uniform vec3 neb_color_c : source_color = vec3(0.0);   // bright accent (emission filaments)
uniform float neb_warp = 0.0;    // 0 = old soft wisps; 1 = warped clouds with filaments and dark knots
uniform vec3 neb_dir = vec3(0.0, 0.0, -1.0);           // where the big cloud sits
uniform float neb_spread = 0.0;  // 0 = everywhere; >0 = concentrated round neb_dir
uniform float star_density = 1.0;
uniform float seed = 7.0;
uniform vec3 base_color : source_color = vec3(0.004, 0.005, 0.01);
// planets: xyz = direction, w = angular radius
uniform vec4 planet0 = vec4(0.0, -0.2, -1.0, 0.0);
uniform vec4 planet1 = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec4 planet2 = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec3 planet0_col : source_color = vec3(0.5, 0.45, 0.38);
uniform vec3 planet1_col : source_color = vec3(0.4, 0.42, 0.45);
uniform vec3 planet2_col : source_color = vec3(0.45, 0.4, 0.3);
// distant galaxies (G 2026-12-10): xyz = direction, w = angular radius;
// galN_shape: x = tilt (0 face-on .. 0.9 edge-on), y = spin angle, z = arm
// count (0 = elliptical), w = brightness.
uniform vec4 gal0 = vec4(0.0);
uniform vec4 gal1 = vec4(0.0);
uniform vec4 gal2 = vec4(0.0);
uniform vec4 gal0_shape = vec4(0.4, 0.0, 2.0, 1.0);
uniform vec4 gal1_shape = vec4(0.4, 0.0, 2.0, 1.0);
uniform vec4 gal2_shape = vec4(0.4, 0.0, 2.0, 1.0);
uniform float planet_ring = 0.0;               // planet0 gets a ring when > 0
uniform float accretion = 0.0;
// Graphics Medium/Low (scripts/ui/sky_baker.gd) bakes the painted sky into
// cubemaps: 1 = everything but the stars, 2 = the star-field controls
// (cluster, nebula cover). 0 = the live sky (High).
uniform int bake_mode = 0;                 // black hole: sun becomes black disc + bright ring

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}
vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}
float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
				mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
				mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec3 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 5; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + 17.1;
		a *= 0.5;
	}
	return s;
}

// A star is never drawn smaller than STAR_PX pixels from its middle: the
// smallest ones fell between the pixels and flickered at every turn of the camera
// (vision 24 Dec). Of the stars that grow by this only so many stay that the sky
// is as bright and as full as before. px = the angle of one pixel. The grid must
// stay coarse enough (scale 120 or less) for a star to fit into its cell.
const float STAR_PX = 1.5;
float stars(vec3 d, float px, float scale, float thresh, float field) {
	vec3 p = d * scale + seed + field;
	vec3 c = floor(p);
	vec3 h = hash33(c);
	if (h.x > thresh * star_density) return 0.0;
	vec3 pos = c + 0.25 + 0.5 * h;
	float dist = length(p - pos);
	float size = 0.06 + 0.1 * h.y;
	float r = clamp(STAR_PX * px * scale, size, 0.3);
	float stay = size / r;   // cubed: how much more light the grown star would give
	stay *= stay * stay;
	if (stay < 1.0) stay = min(stay * 1.5, 0.99);   // a few more: steady points look fewer than flickering ones
	float kept = stay >= 1.0 ? 1.0 : smoothstep(stay * 1.2, stay * 0.8, hash13(c + 7.7));
	return smoothstep(r, 0.0, dist) * (0.4 + 1.2 * h.z * h.z) * kept;
}

vec3 planet(vec3 d, vec4 pl, vec3 col, float idx, vec3 sdir, inout float cover) {
	if (pl.w <= 0.0) return vec3(0.0);
	vec3 c = normalize(pl.xyz);
	float ang = acos(clamp(dot(d, c), -1.0, 1.0));
	float edge = pl.w;
	if (ang > edge * 1.12) return vec3(0.0);
	// local frame on the disc
	vec3 t1 = normalize(cross(c, vec3(0.0, 1.0, 0.0) + vec3(0.001)));
	vec3 t2 = cross(c, t1);
	vec2 uv = vec2(dot(d - c, t1), dot(d - c, t2)) / sin(edge);
	float r2 = dot(uv, uv);
	vec3 outc = vec3(0.0);
	if (r2 < 1.0) {
		vec3 n = normalize(t1 * uv.x + t2 * uv.y - c * sqrt(1.0 - r2));
		float lit = clamp(dot(n, sdir), 0.0, 1.0);
		float bands = fbm(vec3(n.x * 2.0, n.y * 9.0, n.z * 2.0) + idx * 13.0);
		float spots = fbm(n * 5.0 + idx * 7.0);
		vec3 surf = col * (0.55 + 0.6 * bands) * (0.8 + 0.3 * spots);
		outc = surf * (0.03 + 1.1 * lit);
		cover = 1.0;
	}
	// atmosphere rim, lit side only
	float rim = smoothstep(1.12, 1.0, sqrt(r2)) * smoothstep(0.85, 1.0, sqrt(r2));
	vec3 n2 = normalize(t1 * uv.x + t2 * uv.y);
	float rlit = clamp(dot(n2, sdir) + 0.3, 0.0, 1.0);
	outc += col * 1.2 * rim * rlit * 0.6;
	return outc;
}

vec3 galaxy(vec3 d, vec4 g, vec4 sh, float idx) {
	if (g.w <= 0.0) return vec3(0.0);
	vec3 c = normalize(g.xyz);
	float cd = dot(d, c);
	if (cd < cos(g.w * 1.3)) return vec3(0.0);
	vec3 t1 = normalize(cross(c, vec3(0.0, 1.0, 0.0) + vec3(0.001)));
	vec3 t2 = cross(c, t1);
	vec2 uv = vec2(dot(d, t1), dot(d, t2)) / sin(g.w);
	float ca = cos(sh.y), sa = sin(sh.y);
	uv = vec2(uv.x * ca - uv.y * sa, uv.x * sa + uv.y * ca);
	uv.y /= max(1.0 - sh.x, 0.12);          // tilt squashes the disc
	float r = length(uv);
	if (r > 1.25) return vec3(0.0);
	float core = exp(-r * r * 22.0);
	float disc = exp(-r * 3.2);
	float arms = 1.0;
	if (sh.z > 0.5) {
		float a = atan(uv.y, uv.x);
		float sp = sin(a * sh.z - log(r + 0.03) * 5.5 + idx * 2.0);
		arms = 0.25 + 0.75 * smoothstep(-0.2, 0.9, sp);
		arms *= 0.75 + 0.5 * fbm(vec3(uv * 6.0, idx * 9.0));
	}
	// dust lane on tilted spirals
	float lane = 1.0 - 0.6 * sh.x * exp(-pow(uv.y * max(1.0 - sh.x, 0.12) * 14.0, 2.0)) * step(0.5, sh.z) * smoothstep(0.05, 0.25, r);
	vec3 warm = vec3(1.0, 0.86, 0.66);
	vec3 cool = vec3(0.62, 0.72, 1.0);
	vec3 outc = warm * core * 1.6 + mix(warm, cool, smoothstep(0.1, 0.7, r)) * disc * arms * 0.55;
	return outc * lane * sh.w * 0.5 * smoothstep(1.25, 0.9, r);
}

void sky() {
	vec3 d = EYEDIR;
	vec3 sdir = normalize(sun_dir);
	vec3 col = base_color;

	// galaxy band and nebula wisps
	float band = exp(-pow(dot(d, normalize(band_dir)) * 3.2, 2.0));
	float n1 = fbm(d * 2.2 + seed);
	float n2 = fbm(d * 5.0 - seed * 0.7);
	col += band_color * band * band_strength * (0.4 + 0.9 * n1);
	float neb = smoothstep(0.45, 0.85, n1 + 0.25 * n2);
	col += mix(neb_color_b, neb_color_a, n2) * neb * neb_strength * 0.35 * (1.0 - 0.75 * neb_warp);
	if (neb_warp > 0.0) {
		// Big painted nebula: domain-warped clouds, a bright rim of filaments
		// where gas is lit, dark dust knots in front (Cosmoteer-like backdrops).
		vec3 q = d * 1.6 + seed * 0.37;
		vec3 w = vec3(fbm(q), fbm(q + 5.2), fbm(q + 9.7));
		float c = fbm(q + neb_warp * 1.6 * w);
		float focus = neb_spread > 0.0 ? pow(clamp(dot(d, normalize(neb_dir)) * 0.5 + 0.5, 0.0, 1.0), neb_spread) : 1.0;
		float cloud = smoothstep(0.38, 0.8, c) * focus;
		float fil = pow(clamp(1.0 - abs(c - 0.56) * 5.0, 0.0, 1.0), 2.0) * focus * smoothstep(0.45, 0.75, fbm(d * 3.1 - w * 1.5 + seed));
		float knot = smoothstep(0.6, 0.85, fbm(d * 6.0 + w * 2.0 - seed)) * cloud;
		vec3 ncol = mix(neb_color_b, neb_color_a, smoothstep(0.3, 0.75, w.x));
		col += ncol * cloud * neb_strength * 0.55;
		col += neb_color_c * fil * neb_strength * 0.25;
		col *= 1.0 - 0.7 * knot;
	}

	// dark dust lanes through the band: depth instead of a flat smear
	float dust = smoothstep(0.55, 0.8, fbm(d * 7.0 + seed * 1.3)) * band;
	col *= 1.0 - 0.55 * dust;
	// distant galaxies
	col += galaxy(d, gal0, gal0_shape, 0.0) + galaxy(d, gal1, gal1_shape, 1.0) + galaxy(d, gal2, gal2_shape, 2.0);
	// a few dense star clusters
	float cl = smoothstep(0.78, 0.95, fbm(d * 3.0 - seed * 0.3)) * 0.8;

	// stars, denser in the band
	float px = max(length(dFdx(d)), length(dFdy(d)));
	float s = stars(d, px, 120.0, 0.18 + 0.25 * band + cl * 0.4, 0.0) + stars(d, px, 105.0, 0.12 + 0.2 * band + cl * 0.5, 31.4) * 0.7 + stars(d, px, 90.0, 0.08 + 0.3 * band + cl, 57.3) * 0.45;
	float s3 = stars(d, px, 45.0, 0.05, 0.0);
	vec3 tint = mix(vec3(1.0, 0.92, 0.8), vec3(0.85, 0.9, 1.0), hash13(floor(d * 120.0 + seed)));
	if (bake_mode == 0) {
		col += tint * (s * 1.3 + s3 * 1.6) * (1.0 - neb * 0.5);
	}

	// planets in front of stars
	float cover = 0.0;
	vec3 pc = planet(d, planet0, planet0_col, 0.0, sdir, cover);
	pc += planet(d, planet1, planet1_col, 1.0, sdir, cover);
	pc += planet(d, planet2, planet2_col, 2.0, sdir, cover);
	col = mix(col, vec3(0.0), cover) + pc;
	if (planet_ring > 0.0 && planet0.w > 0.0) {
		vec3 c = normalize(planet0.xyz);
		vec3 rn = normalize(vec3(0.3, 1.0, 0.2));
		// ring: points near the ring plane through the planet, between radii
		float h = dot(d - c * dot(d, c), rn);
		float rr = length(d - c * dot(d, c));
		float rad = rr / sin(planet0.w);
		float inring = smoothstep(0.02, 0.0, abs(h) / sin(planet0.w) - 0.0) ;
		float band_r = smoothstep(1.3, 1.4, rad) * smoothstep(2.3, 2.1, rad);
		float behind = (dot(d, c) > cos(planet0.w) && h < 0.0) ? 0.0 : 1.0;
		col += planet0_col * 0.5 * band_r * (0.6 + 0.4 * sin(rad * 40.0)) * smoothstep(0.25, 0.0, abs(h) / sin(planet0.w)) * behind * planet_ring;
	}

	// the star
	float a = acos(clamp(dot(d, sdir), -1.0, 1.0));
	if (accretion > 0.0 && sun_size > 0.0) {
		float ring = exp(-pow((a - sun_size * 1.6) / (sun_size * 0.35), 2.0));
		col = mix(col, vec3(0.0), smoothstep(sun_size * 1.05, sun_size * 0.95, a));
		col += sun_color * ring * 3.0 * accretion;
		col += sun_color * exp(-a / (sun_size * 6.0)) * 0.2 * accretion;
	} else if (sun_size > 0.0) {   // smoothstep(0, 0, a) is undefined: no sun, no term
		col += sun_color * smoothstep(sun_size, sun_size * 0.7, a) * 8.0;
		col += sun_color * exp(-a / (sun_size * 3.0)) * 0.6 * sun_glow;
		col += sun_color * exp(-a / 0.35) * 0.08 * sun_glow;
	}
	COLOR = bake_mode == 2 ? vec3(cl, neb, 0.0) : col;
}
