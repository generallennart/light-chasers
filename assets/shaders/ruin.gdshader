shader_type spatial;
// The dead ground works of a fallen field post. Nobody's: the star lights
// them, but never tints them, or a warm star makes them look like team yellow.
render_mode ambient_light_disabled, specular_disabled;

uniform float grey = 0.2;

void fragment() {
	ALBEDO = vec3(grey);
	EMISSION = vec3(0.98, 1.0, 1.04) * grey * 0.25;
	ROUGHNESS = 1.0;
}

void light() {
	DIFFUSE_LIGHT += vec3(dot(LIGHT_COLOR, vec3(0.3, 0.59, 0.11))) * vec3(0.98, 1.0, 1.04) * ATTENUATION * max(dot(NORMAL, LIGHT), 0.0) / PI;
}
