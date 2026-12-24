shader_type sky;
// Graphics Medium/Low: the space sky's painted layers (band, nebulae, dust,
// distant galaxies, painted planets) baked once per system into six face
// pictures by SkyBaker (SubViewport textures: no read-back, no hitch), so the background costs two texture reads per pixel instead of
// eleven 5-octave noise fields. Stars stay live and sharp (same code as
// space_sky.gdshader, which stays the source of truth); so does the painted
// sun (HDR).

// Faces +X -X +Y -Y +Z -Z; f = painted layers, c = r star cluster, g nebula cover.
uniform sampler2D f0 : source_color, filter_linear, repeat_disable;
uniform sampler2D f1 : source_color, filter_linear, repeat_disable;
uniform sampler2D f2 : source_color, filter_linear, repeat_disable;
uniform sampler2D f3 : source_color, filter_linear, repeat_disable;
uniform sampler2D f4 : source_color, filter_linear, repeat_disable;
uniform sampler2D f5 : source_color, filter_linear, repeat_disable;
uniform sampler2D c0 : source_color, filter_linear, repeat_disable;
uniform sampler2D c1 : source_color, filter_linear, repeat_disable;
uniform sampler2D c2 : source_color, filter_linear, repeat_disable;
uniform sampler2D c3 : source_color, filter_linear, repeat_disable;
uniform sampler2D c4 : source_color, filter_linear, repeat_disable;
uniform sampler2D c5 : source_color, filter_linear, repeat_disable;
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
float covered(vec3 d, vec4 pl) {
	if (pl.w <= 0.0) return 0.0;
	return acos(clamp(dot(d, normalize(pl.xyz)), -1.0, 1.0)) < pl.w ? 1.0 : 0.0;
}

// Same cameras as SkyBaker.FACES: [forward, right, up], fov 90.
vec2 face_uv(vec3 d, vec3 fwd, vec3 right, vec3 up) {
	float z = dot(d, fwd);
	return vec2(dot(d, right) / z * 0.5 + 0.5, 0.5 - dot(d, up) / z * 0.5);
}

void sky() {
	vec3 d = EYEDIR;
	vec3 ad = abs(d);
	vec3 col;
	vec2 ctl;
	vec2 uv;
	if (ad.x >= ad.y && ad.x >= ad.z) {
		if (d.x > 0.0) { uv = face_uv(d, vec3(1, 0, 0), vec3(0, 0, 1), vec3(0, 1, 0)); col = texture(f0, uv).rgb; ctl = texture(c0, uv).rg; }
		else { uv = face_uv(d, vec3(-1, 0, 0), vec3(0, 0, -1), vec3(0, 1, 0)); col = texture(f1, uv).rgb; ctl = texture(c1, uv).rg; }
	} else if (ad.y >= ad.z) {
		if (d.y > 0.0) { uv = face_uv(d, vec3(0, 1, 0), vec3(-1, 0, 0), vec3(0, 0, -1)); col = texture(f2, uv).rgb; ctl = texture(c2, uv).rg; }
		else { uv = face_uv(d, vec3(0, -1, 0), vec3(-1, 0, 0), vec3(0, 0, 1)); col = texture(f3, uv).rgb; ctl = texture(c3, uv).rg; }
	} else {
		if (d.z > 0.0) { uv = face_uv(d, vec3(0, 0, 1), vec3(-1, 0, 0), vec3(0, 1, 0)); col = texture(f4, uv).rgb; ctl = texture(c4, uv).rg; }
		else { uv = face_uv(d, vec3(0, 0, -1), vec3(1, 0, 0), vec3(0, 1, 0)); col = texture(f5, uv).rgb; ctl = texture(c5, uv).rg; }
	}
	float band = exp(-pow(dot(d, normalize(band_dir)) * 3.2, 2.0));
	float cl = ctl.r;
	float neb = ctl.g;
	float px = max(length(dFdx(d)), length(dFdy(d)));
	float s = stars(d, px, 120.0, 0.18 + 0.25 * band + cl * 0.4, 0.0) + stars(d, px, 105.0, 0.12 + 0.2 * band + cl * 0.5, 31.4) * 0.7 + stars(d, px, 90.0, 0.08 + 0.3 * band + cl, 57.3) * 0.45;
	float s3 = stars(d, px, 45.0, 0.05, 0.0);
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
