shader_type spatial;
// Lines cut (art thread, hidden weapons wave 2): the Halberd's blade edge and
// the beam array's column. A ribbon between two world points that always faces
// the camera, never thinner than a few pixels, never flickering.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 from;
uniform vec3 to;
uniform vec3 tint = vec3(0.3, 0.7, 1.0);
uniform float width = 0.5;       // metres, whole beam
uniform float split = 1.0;       // share of the way after which it is half as wide (one shield layer passed)
uniform float min_px = 3.0;      // least width on a screen 720 lines high
uniform float strength = 1.0;
uniform float steady = 0.0;      // 1 = the array's column: white core, slow streaks moving outward
varying float along;
varying float across;

void vertex() {
	// Four stations along: start, just before and just after the split, end.
	int st = int(UV.x + 0.5);
	float s = st == 0 ? 0.0 : (st == 3 ? 1.0 : split);
	vec3 p = mix(from, to, s);
	vec3 v = CAMERA_POSITION_WORLD - p;
	vec3 side = normalize(cross(to - from, v) + vec3(1e-5));
	float w = width * (st >= 2 && split < 0.999 ? 0.5 : 1.0);
	float d = max(-(VIEW_MATRIX * vec4(p, 1.0)).z, 0.1);
	w = max(w, min_px / 360.0 * d / abs(PROJECTION_MATRIX[1][1]) * (st >= 2 && split < 0.999 ? 0.6 : 1.0));
	along = s * length(to - from);
	across = UV.y;
	VERTEX = p + side * UV.y * w * 0.5;
	MODELVIEW_MATRIX = VIEW_MATRIX;
}

float h(float x) { return fract(sin(x * 127.1) * 43758.5453); }
float n1(float x) { float i = floor(x); float f = fract(x); return mix(h(i), h(i + 1.0), f * f * (3.0 - 2.0 * f)); }

void fragment() {
	float x = abs(across);
	float soft = max(fwidth(across), 0.02);
	// Blade: hard edges. Column: a white core in a sleeve of the shooter's colour.
	float blade = smoothstep(1.0, 1.0 - soft * 1.5, x);
	float core = smoothstep(0.42, 0.30 - soft, x);
	float sleeve = pow(max(1.0 - x, 0.0), 0.7);
	float streak = 0.55 + 0.9 * n1(along * 0.09 - TIME * 1.6 + 7.0 * floor(across * 2.0 + 2.0));
	vec3 b = mix(tint, vec3(1.0), 0.75 * smoothstep(0.75, 0.2, x)) * blade * 1.6;
	vec3 c = tint * sleeve * streak * 1.1 + vec3(1.0) * core * 1.1;
	// Near the lens it thins out like the other shots: from the gun seat it must
	// never hide what the gunner aims at.
	float near = mix(0.10, 1.0, smoothstep(5.0, 45.0, -VERTEX.z));
	ALBEDO = mix(b, c, steady) * strength * near;
}
