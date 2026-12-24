shader_type spatial;
// Tractor beam (art thread; QA round 20: the enemy's solid bar hid what the
// gunner aimed at and looked like the own beam array). A thin line of small
// arrowheads in the shooter's colour that move the way it pulls or pushes: a
// hold, not a cut. A ribbon that faces the camera, like beam.gdshader.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 from;               // the ship that holds
uniform vec3 to;
uniform vec3 tint = vec3(0.3, 0.7, 1.0);
uniform float width = 0.7;       // metres
uniform float cell = 4.0;        // metres from head to head (CutBeams.tether_cell), so that they keep their shape
uniform float min_px = 12.0;     // least width on a screen 720 lines high
uniform float max_px = 16.0;     // and most: near the eye it never grows into a bar
uniform float push = 0.0;        // 0 = pulls to `from`, 1 = pushes away
uniform float strength = 1.0;
varying float along;             // in widths, so the heads keep their shape at any distance
varying float across;

void vertex() {
	float s = clamp(UV.x / 3.0, 0.0, 1.0);
	vec3 p = mix(from, to, s);
	vec3 v = CAMERA_POSITION_WORLD - p;
	vec3 side = normalize(cross(to - from, v) + vec3(1e-5));
	float d = max(-(VIEW_MATRIX * vec4(p, 1.0)).z, 0.1);
	float px = d / 360.0 / abs(PROJECTION_MATRIX[1][1]);
	float w = clamp(width, min_px * px, max_px * px);
	along = s * length(to - from);
	across = UV.y;
	VERTEX = p + side * UV.y * w * 0.5;
	MODELVIEW_MATRIX = VIEW_MATRIX;
}

void fragment() {
	float x = abs(across);
	float dir = push > 0.5 ? -1.0 : 1.0;
	// Arrowheads, the point first: 1.75 heads a second.
	float u = fract(dir * along / cell + TIME * 1.75 - x * 0.3);
	float soft = clamp(fwidth(along) / cell, 0.02, 0.2);
	float head = smoothstep(0.0, soft, u) * smoothstep(0.4 + soft, 0.4, u) * smoothstep(1.0, 0.8, x);
	float thread = smoothstep(0.22, 0.08, x) * 0.3;
	float near = mix(0.12, 1.0, smoothstep(5.0, 45.0, -VERTEX.z));
	ALBEDO = tint * max(head, thread) * 0.7 * strength * near;
}
