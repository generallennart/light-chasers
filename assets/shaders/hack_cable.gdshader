shader_type spatial;
// Cables from hacking probes over the plating. Dark while the probe waits;
// while the hack is on, light runs along them from the probe to the parts.
// UV.x = metres from the probe, UV.y = across, UV2.x = which probe.
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
uniform vec3 tint[4];
uniform float on[4];
varying flat int who;
void vertex() { who = int(UV2.x + 0.5); }
void fragment() {
	float r = 1.0 - abs(UV.y);
	vec3 dark = vec3(0.035, 0.037, 0.042) + vec3(0.16, 0.17, 0.19) * smoothstep(0.55, 0.9, r);
	// Pale steel along both edges, or it is lost on dark plating.
	dark = mix(vec3(0.62, 0.64, 0.68), dark, smoothstep(0.22, 0.34, r));
	// Runs of light 1.4 m long, 3 m apart, one passing any point every 1.5 s.
	float run = fract(UV.x / 3.0 - TIME * 0.65);
	float lit = smoothstep(0.0, 0.08, run) * (1.0 - smoothstep(0.35, 0.5, run)) * on[who];
	ALBEDO = mix(dark, mix(tint[who], vec3(1.0), 0.35 * r) * 1.2, clamp(lit + 0.18 * on[who], 0.0, 1.0));
}
