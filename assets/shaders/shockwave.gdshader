shader_type spatial;
// Expanding flat ring for big blasts. Put on a QuadMesh; age 0..1.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform float age = 0.0;
uniform vec3 tint : source_color = vec3(1.0, 0.75, 0.45);
uniform float strength = 1.5;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float w = mix(0.04, 0.12, age);
	float ring = smoothstep(1.0 - w * 2.0, 1.0 - w, r) * smoothstep(1.0, 1.0 - w * 0.5, r);
	float inner = smoothstep(1.0, 0.0, r) * 0.12 * (1.0 - age);
	ALBEDO = tint * strength * (ring + inner) * (1.0 - age) * (1.0 - age);
	ALPHA = 1.0;
}
