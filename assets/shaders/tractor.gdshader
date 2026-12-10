// Tractor / collector beam: a pale, calm ribbon of light with soft bands that
// drift toward the ship (pull). Never a combat colour. UV.y runs along the beam.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.72, 0.86, 1.0, 1.0);
uniform float length_m = 40.0;     // beam length, keeps band spacing constant
uniform float speed = 6.0;         // m/s the bands move toward the ship
uniform float strength = 0.4;

void fragment() {
	float along = UV.y * length_m;
	float band = 0.5 + 0.5 * sin((along + TIME * speed) * 0.9);
	float ends = smoothstep(0.0, 0.08, UV.y) * smoothstep(1.0, 0.85, UV.y);
	// soft edge across the beam (view-facing fade)
	float rim = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.5);
	ALBEDO = color.rgb * strength * ends * rim * (0.45 + 0.55 * band);
}
