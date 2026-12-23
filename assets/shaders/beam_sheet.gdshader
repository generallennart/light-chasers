shader_type spatial;
// The flat of the Halberd's blade: the sheet of light between where it cuts
// now and where it cut a moment ago. UV.x = along the beam, UV.y = 0 behind .. 1 edge.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 from;
uniform vec3 behind;
uniform vec3 edge;
uniform vec3 tint = vec3(0.3, 0.7, 1.0);
uniform float strength = 1.0;

void vertex() {
	VERTEX = mix(from, mix(behind, edge, UV.y), UV.x);
	MODELVIEW_MATRIX = VIEW_MATRIX;
}

void fragment() {
	// Bright behind the edge, thinning out to where the sweep began.
	ALBEDO = tint * strength * (0.10 + 0.75 * pow(UV.y, 2.5)) * smoothstep(0.0, 0.1, UV.x) * smoothstep(5.0, 45.0, -VERTEX.z);
}
