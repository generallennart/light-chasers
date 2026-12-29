shader_type spatial;
// The team's shape on a ship's side (HullSign). Its own steady light, below the
// lamps and engines: it reads on the dark side and is no lamp. Too small on
// this screen to tell the shapes apart it turns into plain plate: a pale dot
// there would read as a lamp or a hit.
render_mode unshaded, shadows_disabled;   // a cloud veils it as it veils the ship

uniform sampler2D shapes : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float cell_m = 2.0;
uniform vec2 fade_px = vec2(5.0, 7.0);   // drawn pixels: gone below x, whole from y
uniform float level = 0.82;
uniform float dark = 0.0;          // 1 inside a dark cloud
uniform vec2 fade_m = vec2(215.0, 262.0); // m from the camera, about 30 m more than from the own ship
varying float seen;

void vertex() {
	// A flat view (a ship's portrait) has no distance: [3][3] is 1 there.
	float far = mix(max(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z, 0.1), 1.0, PROJECTION_MATRIX[3][3]);
	seen = smoothstep(fade_px.x, fade_px.y, UV2.x * cell_m * VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]) * 0.5 / far) * (1.0 - smoothstep(fade_m.x, fade_m.y, far));
}

void fragment() {
	// UV2.x = the shape's height in cells; COLOR = the plate behind the shape, a = the ship's power.
	ALBEDO = mix(COLOR.rgb, texture(shapes, UV).rgb, seen) * level * mix(1.0, 0.36, dark) * COLOR.a;
}
