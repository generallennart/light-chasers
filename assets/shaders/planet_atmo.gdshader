shader_type spatial;
// Planet atmosphere: a thin additive limb glow, brightest on the day side,
// so a planet reads as a world with air, not a ball. Also used for clouds
// (cloud > 0): soft drifting cloud cover on a slightly larger shell.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(0.5, 0.7, 1.0);
uniform vec3 light_dir = vec3(0.0, 0.0, 1.0);   // world, towards the star
uniform float strength = 1.0;

varying vec3 wn;
void vertex() { wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz); }

void fragment() {
	float f = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float limb = pow(f, 3.0);
	float day = clamp(dot(wn, normalize(light_dir)) * 0.8 + 0.35, 0.0, 1.0);
	ALBEDO = tint * limb * day * 1.6 * strength;
}
