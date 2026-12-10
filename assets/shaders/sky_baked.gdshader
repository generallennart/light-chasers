shader_type sky;
// Graphics Medium/Low: the space sky's painted layers (band, nebulae, dust,
// distant galaxies, painted planets) baked once per system into a cubemap by
// SkyBaker, so the background costs two texture reads per pixel instead of
// eleven 5-octave noise fields. Stars stay live and sharp (same code as
// space_sky.gdshader, which stays the source of truth); so does the painted
// sun (HDR).

uniform samplerCube baked : source_color, filter_linear;
uniform samplerCube controls : source_color, filter_linear;   // r = star cluster, g = nebula cover
uniform vec3 sun_dir = vec3(0.5, 0.35, -0.8);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.85);
uniform float sun_size = 0.0;
uniform float sun_glow = 1.0;
uniform float accretion = 0.0;
uniform vec3 band_dir = vec3(0.2, 0.9, 0.3);
uniform float star_density = 1.0;
uniform float seed = 7.0;
uniform vec4 planet0 = vec4(0.0);
uniform vec4 planet1 = vec4(0.0);
uniform vec4 planet2 = vec4(0.0);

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
float stars(vec3 d, float scale, float thresh) {
	vec3 p = d * scale + seed;
	vec3 c = floor(p);
	vec3 h = hash33(c);
	if (h.x > thresh * star_density) return 0.0;
	vec3 pos = c + 0.25 + 0.5 * h;
	float dist = length(p - pos);
	float size = 0.06 + 0.1 * h.y;
	return smoothstep(size, 0.0, dist) * (0.4 + 1.2 * h.z * h.z);
}
float covered(vec3 d, vec4 pl) {
	if (pl.w <= 0.0) return 0.0;
	return acos(clamp(dot(d, normalize(pl.xyz)), -1.0, 1.0)) < pl.w ? 1.0 : 0.0;
}

void sky() {
	vec3 d = EYEDIR;
	vec3 col = texture(baked, d).rgb;
	vec2 ctl = texture(controls, d).rg;
	float band = exp(-pow(dot(d, normalize(band_dir)) * 3.2, 2.0));
	float cl = ctl.r;
	float neb = ctl.g;
	float s = stars(d, 120.0, 0.18 + 0.25 * band + cl * 0.4) + stars(d, 260.0, 0.12 + 0.2 * band + cl * 0.5) * 0.7 + stars(d, 520.0, 0.08 + 0.3 * band + cl) * 0.45;
	float s3 = stars(d, 45.0, 0.05);
	vec3 tint = mix(vec3(1.0, 0.92, 0.8), vec3(0.85, 0.9, 1.0), hash13(floor(d * 120.0 + seed)));
	float cover = max(max(covered(d, planet0), covered(d, planet1)), covered(d, planet2));
	col += tint * (s * 1.3 + s3 * 1.6) * (1.0 - neb * 0.5) * (1.0 - cover);
	vec3 sdir = normalize(sun_dir);
	float a = acos(clamp(dot(d, sdir), -1.0, 1.0));
	if (accretion > 0.0 && sun_size > 0.0) {
		float ring = exp(-pow((a - sun_size * 1.6) / (sun_size * 0.35), 2.0));
		col = mix(col, vec3(0.0), smoothstep(sun_size * 1.05, sun_size * 0.95, a));
		col += sun_color * ring * 3.0 * accretion;
		col += sun_color * exp(-a / (sun_size * 6.0)) * 0.2 * accretion;
	} else if (sun_size > 0.0) {
		col += sun_color * smoothstep(sun_size, sun_size * 0.7, a) * 8.0;
		col += sun_color * exp(-a / (sun_size * 3.0)) * 0.6 * sun_glow;
		col += sun_color * exp(-a / 0.35) * 0.08 * sun_glow;
	}
	COLOR = col;
}
