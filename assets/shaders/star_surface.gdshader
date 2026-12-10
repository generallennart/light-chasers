shader_type spatial;
// A star's surface (art thread): boiling granulation, a few dark spots,
// bright faculae, strong limb darkening and an HDR core so the glow blooms.
// Unshaded: the star is the light. Colour = temperature (tint).
render_mode unshaded, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(1.0, 0.9, 0.7);
uniform float brightness = 2.0;   // HDR (clarity: <= ~3)
uniform float spots = 0.5;        // 0 none .. 1 many (cool/active stars)
uniform float boil = 1.0;         // granulation contrast
uniform float seed = 0.0;

varying vec3 o;
void vertex() { o = normalize(VERTEX); }

float h(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
float n3(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1,0,0)), f.x), mix(h(i + vec3(0,1,0)), h(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h(i + vec3(0,0,1)), h(i + vec3(1,0,1)), f.x), mix(h(i + vec3(0,1,1)), h(i + vec3(1,1,1)), f.x), f.y), f.z);
}
// Cellular granulation: distance to the nearest jittered cell centre.
float cells(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p);
	float d = 1.0;
	for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 c = g + vec3(h(i + g), h(i + g + 7.1), h(i + g + 3.3)) - f;
		d = min(d, dot(c, c));
	}
	return sqrt(d);
}

void fragment() {
	float mu = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Limb darkening (Eddington-ish) and a redder rim.
	float limb = 0.32 + 0.68 * pow(mu, 0.55);
	vec3 p = o + vec3(seed);
	float t = TIME * 0.03;
	float g = cells(p * 58.0 + vec3(0.0, t * 3.0, 0.0));
	float gran = 1.0 - smoothstep(0.15, 0.75, g);      // bright cell middles
	float large = n3(p * 5.0 + t) * 0.6 + n3(p * 11.0 - t * 1.4) * 0.4;
	// Spots: a few dark blotches with a lighter penumbra.
	float sp = n3(p * 3.2 + vec3(seed * 1.7)) * 0.65 + n3(p * 7.0) * 0.35;
	float um = smoothstep(0.78 - 0.1 * spots, 0.86 - 0.1 * spots, sp) * spots;
	float pen = smoothstep(0.7 - 0.1 * spots, 0.78 - 0.1 * spots, sp) * spots;
	float fac = smoothstep(0.55, 0.8, large) * (1.0 - mu) * 0.8;   // bright near the limb
	float lum = brightness * limb * (0.84 + 0.14 * boil * gran + 0.18 * (large - 0.5) + fac);
	lum *= 1.0 - 0.45 * pen - 0.4 * um;
	vec3 col = tint * lum;
	col = mix(col, col * vec3(1.0, 0.75, 0.55), (1.0 - mu) * 0.5);   // warmer rim
	ALBEDO = col;
}
