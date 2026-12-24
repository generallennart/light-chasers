shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, fog_disabled, depth_draw_always, blend_mix;
// A cloaked ship's glass: its parts as see-through boxes. It writes depth, so
// the rim behind it shows only at the ship's outline, never between two parts.
// The bright edge that runs over the hull stands at `front` (ship z, m).

uniform vec3 tint : source_color = vec3(0.6, 0.78, 0.9);
uniform float glass = 0.05;       // how much of the hull still shows
uniform float edge = 0.25;        // a little more where a side turns away
uniform float front = 1000.0;     // glass towards the bow of it, hull behind it
uniform float band = 1.3;         // m, half the width of the bright edge
uniform float band_light = 0.0;

varying float z;

void vertex() {
	z = INSTANCE_CUSTOM.x + VERTEX.z * INSTANCE_CUSTOM.y;
}

void fragment() {
	float line = band_light * (1.0 - smoothstep(0.0, band, abs(z - front)));
	float gone = step(z, front);
	float side = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	ALBEDO = mix(tint, vec3(0.93, 0.98, 1.0), line);
	ALPHA = clamp(gone * (glass + edge * side) + line, 0.0, 1.0);
}
