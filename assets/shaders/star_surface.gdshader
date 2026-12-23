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
uniform float cell_scale = 58.0;  // granule count (giants: few huge convection cells)
uniform float churn = 1.0;        // how fast the cells boil
uniform float flares = 0.5;       // bright active regions that flash
uniform float hot = 0.0;          // 1 = blue-white star (blue giant): cold ramp, never orange
uniform float blaze = 0.0;        // 1 = Wolf-Rayet: glaring centre and rim, torn uneven cells
global uniform float lc_detail;    // Graphics High = 1: fine second granule layer (perf thread)

varying vec3 o;
varying float rad;
void vertex() { o = normalize(VERTEX); rad = length(MODEL_MATRIX[0].xyz) * length(VERTEX); }

float h(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
float n3(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h(i), h(i + vec3(1,0,0)), f.x), mix(h(i + vec3(0,1,0)), h(i + vec3(1,1,0)), f.x), f.y),
		mix(mix(h(i + vec3(0,0,1)), h(i + vec3(1,0,1)), f.x), mix(h(i + vec3(0,1,1)), h(i + vec3(1,1,1)), f.x), f.y), f.z);
}
// Cellular granulation: distance to the nearest jittered cell centre.
float cells(vec3 p, float sp) {
	vec3 i = floor(p); vec3 f = fract(p);
	float d = 1.0;
	for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
		vec3 g = vec3(float(x), float(y), float(z));
		vec3 hh = vec3(h(i + g), h(i + g + 7.1), h(i + g + 3.3));
		// Each cell centre wanders: the surface boils instead of sliding.
		vec3 c = g + 0.5 + 0.42 * sin(TIME * 1.1 * churn * sp + 6.2831853 * hh) - f;
		d = min(d, dot(c, c));
	}
	return sqrt(d);
}

void fragment() {
	float mu = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Limb darkening (Eddington-ish) and a redder rim.
	float limb = 0.32 + 0.68 * pow(mu, 0.55);
	vec3 p = o + vec3(seed);
	float t = TIME * 0.1 * churn;
	// Warp the cell grid so convection cells come in ragged, uneven sizes.
	vec3 q = p * cell_scale;
	vec3 wq = vec3(n3(q * 0.35 + t), n3(q * 0.35 + 11.3 - t), n3(q * 0.35 + 23.7)) - 0.5;
	float dist0 = length(VERTEX);
	float boil_up = 1.0 + 2.5 * (1.0 - smoothstep(rad * 0.08, rad * 0.7, dist0));   // granules visibly boil up close
	// Wolf-Rayet: the grid is torn much harder, so no two cells match.
	if (blaze > 0.0) wq += (vec3(n3(q * 0.13 - t), n3(q * 0.13 + 31.0), n3(q * 0.13 + 57.0 + t)) - 0.5) * 3.4 * blaze;
	float g = cells(q + wq * 1.6 + vec3(0.0, t * 3.0, 0.0), boil_up);
	// Fine granules: a second 27-cell search on High; Medium/Low use value
	// noise (a close star fills the screen: this halves its cost; perf-star).
	vec3 q2 = p * cell_scale * 2.7 - vec3(t * 2.0);
	float g2 = lc_detail > 0.5 ? cells(q2, boil_up) : n3(q2 * 1.3) * 0.9;
	float gran = 1.0 - smoothstep(0.05, 0.95, g);      // bright cell middles
	gran = gran * 0.75 + (1.0 - smoothstep(0.2, 0.8, g2)) * 0.25;
	float lanes = smoothstep(0.55, 0.85, g);             // dark sinking lanes between cells
	// From far away the granules are finer than a pixel and would pepper the
	// disc with dark dots (they read as rocks in front of it): they fade into
	// their mean brightness first.
	float sharp = 1.0 - smoothstep(0.22, 0.6, length(fwidth(q)));
	gran = mix(0.45, gran, sharp);
	lanes = mix(0.18, lanes, sharp);
	// Whole regions are smooth glare, others are torn into cells.
	float patchy = mix(1.0, smoothstep(0.34, 0.68, n3(p * 7.0 + 5.0 - t * 0.6) * 0.65 + n3(p * 17.0 + t) * 0.35), 0.85 * blaze);
	gran = mix(0.62, gran, patchy);
	lanes *= patchy;
	float large = n3(p * 5.0 + t) * 0.6 + n3(p * 11.0 - t * 1.4) * 0.4;
	// Spots: a few dark blotches with a lighter penumbra.
	float sp = n3(p * 3.2 + vec3(seed * 1.7)) * 0.65 + n3(p * 7.0) * 0.35;
	float um = smoothstep(0.78 - 0.1 * spots, 0.86 - 0.1 * spots, sp) * spots;
	float pen = smoothstep(0.7 - 0.1 * spots, 0.78 - 0.1 * spots, sp) * spots;
	float fac = smoothstep(0.55, 0.8, large) * (1.0 - mu) * 0.8;   // bright near the limb
	// Active regions: patches that flare up and calm down again.
	float act = n3(p * 4.0 + vec3(seed * 3.1));
	float pulse = 0.5 + 0.5 * sin(TIME * 1.4 + act * 23.0);
	float flare = smoothstep(0.72, 0.9, act) * pulse * pulse * flares;
	// Close to the surface (ships beside a 10x star) a finer layer of
	// granules and filaments fades in, so the wall of fire has detail at
	// any distance instead of a few blurry giant cells.
	float dist = length(VERTEX);
	float near = 1.0 - smoothstep(rad * 0.04, rad * 0.9, dist);
	float fine = 0.0;
	if (near > 0.01) {
		float g3 = cells(q * 5.0 + wq * 3.0 - vec3(t * 9.0, t * 4.0, t * 6.0), boil_up * 1.5);
		float g4 = cells(q * 17.0 + vec3(t * 6.0, 0.0, -t * 5.0), boil_up * 2.0);
		float fil = n3(q * 40.0 + vec3(t * 20.0, -t * 14.0, t * 9.0));
		fine = ((1.0 - smoothstep(0.1, 0.9, g3)) * 0.6 + (1.0 - smoothstep(0.2, 0.8, g4)) * 0.4 - 0.5) * 0.9
			- smoothstep(0.6, 0.9, g3) * 0.35 + (fil - 0.5) * 0.25;
		fine *= near;
	}
	// Up close the eye stops down: the wall of fire dims and its contrast
	// rises, so it never blows out to flat white and a ship in front of it
	// (and its markers) still reads (vision: heat-band frames).
	float close = 1.0 - smoothstep(rad * 0.08, rad * 0.7, dist);
	float lum = brightness * limb * (0.74 + 0.24 * boil * gran - 0.28 * boil * lanes + 0.2 * (large - 0.5) + fac + 0.45 * flare + fine * boil * (0.7 + 0.6 * close));
	lum *= 1.0 - 0.12 * close;
	lum *= 1.0 - 0.45 * pen - 0.4 * um;
	vec3 col = tint * lum;
	// Darker plasma is cooler and redder: lanes and spots burn orange, not
	// grey, so even a white star reads as fire up close.
	float dark = clamp(1.0 - lum / max(brightness * 0.95, 0.01), 0.0, 1.0);
	col *= mix(vec3(1.0), mix(vec3(1.0, 0.58, 0.3), vec3(0.62, 0.7, 1.0), hot), dark * 0.95);
	// Up close: an emissive heat ramp, never brown (vision v2: "orange
	// peel / leather"). Cells white-hot to yellow, lanes orange; HDR over 1
	// so the bloom and the limb corona stay.
	float hh = clamp(lum / max(brightness * 1.05, 0.01), 0.0, 1.0);
	// Hot (blue giant): lanes deep blue, cells blue-white to white.
	vec3 lane_c = mix(vec3(1.0, 0.45, 0.1), vec3(0.32, 0.46, 1.0), hot) * 1.05;
	vec3 cell_c = mix(mix(vec3(1.0, 0.82, 0.42), vec3(0.56, 0.72, 1.0), hot), mix(vec3(1.0, 0.97, 0.9), vec3(0.82, 0.9, 1.0), hot), smoothstep(0.62, 0.95, hh));
	vec3 heat = mix(lane_c, cell_c, smoothstep(0.3, 0.78, hh)) * (1.0 + 0.7 * hh) * mix(vec3(1.0), tint, 0.35);
	col = mix(col, heat * limb * mix(1.0, brightness, 0.5), max(close, 0.6 * (1.0 - smoothstep(rad * 2.0, rad * 8.0, dist))));
	col = mix(col, col * mix(vec3(1.0, 0.75, 0.55), vec3(0.75, 0.85, 1.0), hot), (1.0 - mu) * 0.5);   // warmer rim (hot: bluer)
	if (blaze > 0.0) {
		// The hottest stars there are: the disc glares towards its centre and
		// its edge burns (their wind glows), never a matt ball.
		float glare = pow(mu, 1.5);
		col = mix(col, vec3(0.86, 0.93, 1.0) * max(dot(col, vec3(0.3, 0.5, 0.2)), 0.75), blaze * 0.6 * glare);
		col += vec3(0.75, 0.88, 1.0) * blaze * (0.12 * glare + 1.5 * pow(1.0 - mu, 4.0));
	}
	ALBEDO = col;
}
