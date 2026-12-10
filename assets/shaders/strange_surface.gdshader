shader_type spatial;
// A strange quark star's bare surface (G 2026-12-10 19:03: strange matter
// "looks way too normal, full redo"). No gas, no corona, no boiling: a
// hard, perfectly round crystal of quark matter, its facets blazing white,
// each catching the view at its own tilt (thin-film sheen shifting with
// the angle), dark seams between them where the crust slowly re-sets, and
// a razor-sharp limb. Pattern and brightness carry it, not hue.
render_mode unshaded, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(0.95, 0.85, 1.0);
uniform float brightness = 1.6;
uniform float seed = 0.0;

varying vec3 on;

float h(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
vec3 cells(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	float d1 = 8.0, d2 = 8.0, id = 0.0;
	for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 o = vec3(h(i + g), h(i + g + 17.1), h(i + g + 31.7));
		float d = length(g + o - f);
		if (d < d1) { d2 = d1; d1 = d; id = h(i + g + 5.3); } else if (d < d2) { d2 = d; }
	}
	return vec3(d1, d2, id);
}

void vertex() { on = normalize(VERTEX); }

void fragment() {
	float t = TIME * 0.02;
	vec3 p = on;
	float cs = cos(t), sn = sin(t);
	p = vec3(p.x * cs - p.z * sn, p.y, p.x * sn + p.z * cs);
	vec3 c = cells(p * 4.5 + seed);
	vec3 c2 = cells(p * 13.0 + seed + 9.0);
	float seam = smoothstep(0.09, 0.0, c.y - c.x);
	float fine = smoothstep(0.06, 0.0, c2.y - c2.x);
	float mu = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	// Each facet's tilt: its id shifts which angle makes it flare.
	float flare = pow(0.5 + 0.5 * cos(mu * 9.0 + c.z * 6.283 + TIME * 0.35), 6.0);
	// Thin-film sheen: a pale wash that walks across the facet with angle.
	vec3 film = 0.5 + 0.5 * cos(6.283 * (mu * 1.3 + c.z + vec3(0.0, 0.33, 0.67)));
	vec3 col = tint * (0.55 + 0.45 * c.z) + film * 0.18 + vec3(1.0) * flare * 0.9;
	col *= 1.0 - seam * 0.85;
	col *= 1.0 - fine * 0.25;
	// Razor limb: an electrosphere a hair above the crystal, bright at the edge.
	col += vec3(0.85, 0.88, 1.0) * pow(1.0 - mu, 6.0) * 1.2;
	ALBEDO = col * brightness;
}
