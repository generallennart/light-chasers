shader_type spatial;
// Bare rock that keeps its star's full colour (see starlight.gdshaderinc).
#include "res://assets/shaders/starlight.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.43, 0.41, 0.38);
uniform vec3 glow : source_color = vec3(0.0);
uniform float shades = 1.0;   // 1 = the mesh carries its own shading

void fragment() {
	ALBEDO = tint * mix(vec3(1.0), COLOR.rgb, shades);
	ROUGHNESS = 1.0;
	EMISSION = glow;
}

void light() {
	vec3 gloss;
	DIFFUSE_LIGHT += starlit(NORMAL, LIGHT, VIEW, ATTENUATION, LIGHT_COLOR, SPECULAR_AMOUNT, LIGHT_IS_DIRECTIONAL, gloss);
	SPECULAR_LIGHT += gloss;
}
