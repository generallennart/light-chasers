// The star's light on natural things (rocks). Ships take only a quarter of the
// star's colour (WorldArt.paint_light), so the light itself is pale; here the
// star gets its full colour back. lc_star = full colour / pale colour.
// The star is the one directional light with full specular; the rim and the
// side fills have less.
global uniform vec3 lc_star;

// Light on stone quite without shine (roughness 1), spread as the engine's own
// (Burley). gloss = the faint highlight the engine gives such stone: add it to
// SPECULAR_LIGHT, or leave it where a shader has specular_disabled.
vec3 starlit(vec3 n, vec3 l, vec3 v, float att, vec3 col, float spec, bool directional, out vec3 gloss) {
	gloss = vec3(0.0);
	float nl = dot(n, l);
	if (nl <= 0.0) {
		return vec3(0.0);
	}
	float nv = max(dot(n, v), 1e-4);
	float lh = clamp(dot(l, normalize(v + l)), 0.0, 1.0);
	vec3 m = 1.0 - vec3(nl, nv, lh);
	vec3 m2 = m * m;
	vec3 f = m2 * m2 * m;   // Fresnel's fifth powers
	float k = 2.0 * lh * lh - 0.5;
	vec3 lit = (directional && spec > 0.99 ? lc_star : vec3(1.0)) * col * (nl * att / PI);
	gloss = lit * ((0.04 + 0.96 * f.z) * 0.5 / (nl + nv) * spec);
	return lit * ((1.0 + k * f.x) * (1.0 + k * f.y));
}
