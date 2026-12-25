shader_type spatial;
// A solid flat mark that never gets smaller than min_px pixels across, so its
// SHAPE still reads far away (the fins of a dense shell: a cross at 150 m).
// Near by it has its true size. The mesh lies around its own Y axis.
render_mode unshaded, shadows_disabled, fog_disabled, cull_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec4 color : source_color = vec4(1.0);
uniform float span = 2.0;      // metres across
uniform float min_px = 16.0;

void vertex() {
	float z = max(-(MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).z, 0.1);
	float px = 2.0 * z / (PROJECTION_MATRIX[1][1] * (VIEWPORT_SIZE.y / lc_px));
	VERTEX.xz *= max(1.0, min_px * px / span);
}

void fragment() {
	ALBEDO = color.rgb;
}
