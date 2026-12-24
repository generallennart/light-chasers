shader_type spatial;
// The way an antimatter warhead will take (WarheadArt): dashes that creep
// towards the target, the same width at any distance, dark on both sides so
// they stand out before a bright world too. NORMAL = the way's direction,
// UV.x = metres still to go, UV.y = side (0 or 1).
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec4 color : source_color = vec4(1.0, 0.3, 0.2, 1.0);
uniform float width_px = 3.0;
uniform float dash = 20.0;    // m from one dash to the next; they move one of these a second
varying float px_across;

void vertex() {
	vec3 p = (VIEW_MATRIX * MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 t = (VIEW_MATRIX * MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	vec3 side = cross(t, p);
	side = length(side) > 0.0001 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	float px = 2.0 * max(-p.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	px_across = width_px + 2.0;
	p += side * (UV.y - 0.5) * px_across * px;
	POSITION = PROJECTION_MATRIX * vec4(p, 1.0);
	VERTEX = p;
}

void fragment() {
	float f = fract(-UV.x / dash - TIME);
	float edge = max(fwidth(UV.x) / dash, 0.0001);
	float on = smoothstep(0.0, edge, f) * (1.0 - smoothstep(0.62, 0.62 + edge, f));
	// Seen end on or far away the dashes run together: an even line then.
	on = mix(on, 0.62, smoothstep(0.25, 0.5, edge));
	float core = 1.0 - smoothstep(width_px * 0.5 - 0.5, width_px * 0.5 + 0.5, abs(UV.y - 0.5) * px_across);
	ALBEDO = mix(vec3(0.01, 0.012, 0.02), color.rgb, core);
	ALPHA = on * mix(0.65, 1.0, core) * smoothstep(3.0, 14.0, -VERTEX.z);
}
