shader_type spatial;
// A magnetar's field (MagField): sheets of field lines from pole to pole. Light
// that only adds. Lines keep their width on the screen, near and far; pulses of
// light run along them, slowly.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(0.86, 0.62, 1.0);
uniform float strength = 1.0;
uniform float lines = 36.0;
uniform float reach = 37000.0;     // the edge in the plane, m
uniform float within = 0.38;       // strength from inside: a fight reads in front of it
uniform float quake = -1.0;        // a starquake's front, 0 at the poles to 1 past the plane (MagField.ring)
uniform float near_from = 400.0;   // clear air round the camera
uniform float near_to = 5000.0;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Past the camera's far plane: slid along its own ray to just inside it
	// (as in charged_belt.gdshader).
	float pa = PROJECTION_MATRIX[2][2];
	float pb = PROJECTION_MATRIX[3][2];
	float zfar = max(abs(pb / (pa + 1.0)), abs(pb / (pa - 1.0)));
	vec3 vv = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	float lim = zfar * 0.97;
	if (-vv.z > lim) vv *= lim / -vv.z;
	POSITION = PROJECTION_MATRIX * vec4(vv, 1.0);
}

void fragment() {
	float x = UV.x * lines;
	float off = abs(fract(x) - 0.5);
	float px = max(fwidth(UV.x * lines), 0.0001);
	float line = 1.0 - smoothstep(0.7 * px, 2.0 * px, 0.5 - off);
	line *= clamp(0.35 / px, 0.0, 1.0);   // too close together to tell apart: fade, no moire
	float id = floor(x + 0.5);
	float own = fract(sin(mod(id, lines) * 12.9898) * 43758.5453);
	float run = 0.55 + 0.45 * sin((UV.y * 3.0 - TIME * 0.05 + own) * 6.2832);
	float ends = smoothstep(0.0, 0.12, UV.y) * smoothstep(0.0, 0.12, 1.0 - UV.y);
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 3.0);
	float d = distance(world, CAMERA_POSITION_WORLD);
	float light = (line * (0.25 + 0.75 * run) * 0.75 + rim * 0.22 + 0.018) * ends * smoothstep(near_from, near_to, d);
	if (quake >= 0.0) {
		// How far the front has come along this line; soft before it, longer behind.
		float ago = quake * 1.7 - (1.0 - abs(UV.y - 0.5) * 2.0);
		float lit = ago < 0.0 ? 1.0 - smoothstep(0.0, 0.15, -ago) : 1.0 - smoothstep(0.0, 0.6, ago);
		light += (line * 1.3 + rim * 0.25) * lit * (1.0 - quake) * ends * smoothstep(near_from, near_to, d);
	}
	vec3 cam = CAMERA_POSITION_WORLD - NODE_POSITION_WORLD;
	float rr = max(dot(cam, cam), 1.0);
	float edge = sqrt(rr) * rr / (reach * max(dot(cam.xz, cam.xz), 1.0));   // under 1: the camera is inside
	ALBEDO = tint * light * strength * mix(within, 1.0, smoothstep(0.97, 1.08, edge));
}
