shader_type spatial;
// A sleeping star of a stellar nursery (WakeArt): a lump of soot with embers in its
// cracks; awake a small, pale young sun. It never stands out past its ball, which
// is what shots and ships meet.
render_mode unshaded, cull_back, depth_draw_always, shadows_disabled, fog_disabled;
uniform float heat = 0.0;    // 0 asleep .. 1 awake
uniform float ember = 1.0;   // less while it is burnt out
uniform sampler3D noise_tex : repeat_enable, filter_linear;
varying vec3 at;

float lumps(vec3 p) {
	return texture(noise_tex, p * 0.045 + 0.31).r * 0.6 + texture(noise_tex, p * 0.11).g * 0.4;
}

void vertex() {
	at = normalize(VERTEX);
	VERTEX *= 1.0 - (1.0 - heat) * 0.34 * smoothstep(0.75, 0.3, lumps(at));
}

void fragment() {
	float n = lumps(at);
	float fine = texture(noise_tex, at * 0.29 + vec3(0.0, TIME * 0.004, 0.0)).b;
	float face = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Asleep: soot, paler on its lumps, glowing only where it is cracked.
	vec3 soot = vec3(0.13, 0.095, 0.085) * (0.35 + 1.5 * n * n + 0.5 * (fine - 0.5)) * (0.45 + 0.55 * face);
	float crack = pow(1.0 - abs(2.0 * fine - 1.0), 7.0) * smoothstep(0.62, 0.36, n);
	float breath = 0.8 + 0.2 * sin(TIME * 0.9);
	soot += vec3(1.0, 0.32, 0.12) * crack * (1.5 * ember * breath + 5.0 * heat);
	// Awake: grains on a pale disc, darker to its rim as every star is.
	float grain = texture(noise_tex, at * 0.42 + vec3(TIME * 0.012, 0.0, -TIME * 0.009)).a;
	vec3 sun = mix(vec3(1.0, 0.42, 0.24), vec3(1.0, 0.97, 0.9), smoothstep(0.05, 0.75, face + (grain - 0.5) * 0.22));
	ALBEDO = mix(soot, sun, smoothstep(0.25, 1.0, heat));
	ALPHA = 1.0;   // drawn after the gas, which knows no depth and lay over it (WakeArt)
}
