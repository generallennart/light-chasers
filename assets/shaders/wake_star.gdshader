shader_type spatial;
// A sleeping star of a stellar nursery (WakeArt): a young star wound up in dust, its
// heart a dull red that breathes. As it wakes the windings thin out and its light
// comes through between them; awake a small, warm sun. It never stands out past its
// ball, which is what shots and ships meet.
render_mode unshaded, cull_back, depth_draw_always, shadows_disabled, fog_disabled;
uniform float heat = 0.0;    // 0 asleep .. 1 awake (0.35 at the end of the count)
uniform float ember = 1.0;   // less while it is burnt out
uniform sampler3D noise_tex : repeat_enable, filter_linear;
varying vec3 at;

const vec3 AXIS = vec3(0.309, 0.927, 0.211);

// The windings of dust: long round the axis, narrow along it, never even.
float wound(vec3 p) {
	float h = dot(p, AXIS);
	vec3 round_ = p - AXIS * h;
	float slow = texture(noise_tex, p * 0.05 + 0.31).r;
	return texture(noise_tex, round_ * 0.055 + AXIS * (h * 0.34 + slow * 0.14)).r * 0.62
			+ texture(noise_tex, round_ * 0.13 + AXIS * (h * 0.95 + slow * 0.2) + 0.17).g * 0.38;
}

void vertex() {
	at = normalize(VERTEX);
	VERTEX *= 1.0 - (1.0 - smoothstep(0.35, 1.0, heat)) * (0.04 + 0.12 * smoothstep(0.62, 0.38, wound(at)));
}

void fragment() {
	float n = wound(at);
	float face = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// The dust: grey-violet, its ridges paler, its rim lit by the gas around it.
	vec3 dust = mix(vec3(0.045, 0.034, 0.045), vec3(0.27, 0.205, 0.215), smoothstep(0.36, 0.66, n)) * (0.4 + 0.6 * face);
	dust += vec3(0.30, 0.135, 0.14) * pow(1.0 - face, 3.0);
	// Its heart, seen where the dust is thin and only by who looks straight in.
	float breath = 0.75 + 0.25 * sin(TIME * 0.8);
	float thin = smoothstep(0.50 + 0.12 * heat, 0.34, n);
	// It stirs from the count's first seconds, long before the dust gives way.
	float stir = smoothstep(0.0, 0.09, heat);
	dust += vec3(0.34, 0.05, 0.045) * thin * face * face * ember * breath;
	dust += vec3(0.62, 0.20, 0.08) * smoothstep(0.56, 0.36, n) * face * stir * (0.8 + 0.2 * breath);
	// Awake: grains on a warm disc, redder to its rim as every star is.
	float grain = texture(noise_tex, at * 0.42 + vec3(TIME * 0.012, 0.0, -TIME * 0.009)).a;
	float fine = texture(noise_tex, at * 1.1 + vec3(0.0, TIME * 0.01, 0.0)).b;
	float s = face + (grain - 0.5) * 0.45 + (fine - 0.5) * 0.22;
	vec3 sun = mix(vec3(0.86, 0.22, 0.09), vec3(0.93, 0.53, 0.26), smoothstep(0.1, 0.95, s));
	// The dust gives way from its thinnest winding to its thickest.
	float gone = smoothstep(n - 0.05, n + 0.05, heat < 0.35 ? mix(0.1, 0.475, heat / 0.35) : mix(0.475, 0.95, (heat - 0.35) / 0.65));
	vec3 edge = vec3(1.0, 0.62, 0.34) * gone * (1.0 - gone) * 2.0;
	ALBEDO = mix(dust, sun, gone) + edge;
	ALPHA = 1.0;   // drawn after the gas, which knows no depth and lay over it (WakeArt)
}
