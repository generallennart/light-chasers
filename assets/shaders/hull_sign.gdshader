shader_type spatial;
// The team's shape on a ship's side (HullSign). Its own steady light, below the
// lamps and engines: it reads on the dark side and is no lamp. Too small on
// this screen to tell the shapes apart it turns into plain plate: a pale dot
// there would read as a lamp or a hit.
render_mode unshaded, shadows_disabled, fog_disabled;

uniform sampler2D shapes : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float cell_m = 2.0;
uniform vec2 fade_px = vec2(5.0, 7.0);   // drawn pixels: gone below x, whole from y
uniform float level = 0.82;
varying float seen;

void vertex() {
	float far = max(-(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z, 0.1);
	seen = smoothstep(fade_px.x, fade_px.y, UV2.x * cell_m * VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]) * 0.5 / far);
}

void fragment() {
	// UV2.x = the shape's height in cells; COLOR = the plate behind the shape, a = the ship's power.
	ALBEDO = mix(COLOR.rgb, texture(shapes, UV).rgb, seen) * level * COLOR.a;
}
