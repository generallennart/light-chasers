shader_type spatial;
// The bright middle sheet of a sun's gas disc in a wide binary (TwinDiscs): the
// pattern that tells the two suns apart from anywhere on the map, without
// colour: two long winding arms, or broken rings with dark gaps. It lies tilted,
// so that a ship in the plane sees its face. A picture only: what slows and
// hides is the gas bank round it (WindArm.make_twin, wind_arm.gdshader).
// Drawn on a ball round it; each pixel meets the sheet once.
render_mode unshaded, cull_front, depth_draw_never, blend_mix, fog_disabled;

uniform vec2 span = vec2(15000.0, 42000.0);   // inner and outer radius, m
uniform vec3 up = vec3(0.0, 1.0, 0.0);        // the sheet's normal
uniform vec3 close = vec3(0.0, 1.0, 1.0);   // the gas from near by: from here, to here (m from its middle), this dark (ships show before it)
uniform float ringed = 0.0;                   // 0: two arms, 1: broken rings
uniform vec3 hot : source_color = vec3(1.0, 0.8, 0.55);
uniform vec3 cold : source_color = vec3(0.75, 0.38, 0.26);
uniform float seed = 0.0;
uniform sampler3D noise_tex : repeat_enable, filter_linear;

varying vec3 wpos;
varying vec3 origin;
void vertex() {
	origin = MODEL_MATRIX[3].xyz;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// (Past the far plane a vertex slides along its own ray, as in wind_arm.gdshader.)
	float pa = PROJECTION_MATRIX[2][2];
	float pb = PROJECTION_MATRIX[3][2];
	float zfar = max(abs(pb / (pa + 1.0)), abs(pb / (pa - 1.0)));
	vec3 vv = (VIEW_MATRIX * vec4(wpos, 1.0)).xyz;
	float lim = zfar * 0.97;
	if (-vv.z > lim) vv *= lim / -vv.z;
	POSITION = PROJECTION_MATRIX * vec4(vv, 1.0);
}

void fragment() {
	vec3 o = CAMERA_POSITION_WORLD - origin;
	vec3 d = normalize(wpos - CAMERA_POSITION_WORLD);
	float down = dot(d, up);
	if (abs(down) < 1e-4) discard;
	float t = -dot(o, up) / down;
	if (t <= 0.0) discard;
	vec3 p = o + d * t;
	float rho = length(p);
	if (rho > span.y || rho < span.x) discard;
	vec3 e1 = normalize(cross(up, vec3(0.31, 0.11, 0.94)));
	vec3 e2 = cross(up, e1);
	vec2 q = vec2(dot(p, e1), dot(p, e2));
	float ang = atan(q.y, q.x);
	float u = (rho - span.x) / (span.y - span.x);
	vec4 n = texture(noise_tex, vec3(q / 52000.0, seed)) * 0.6 + texture(noise_tex, vec3(q / 17000.0, seed + 0.37)) * 0.4;
	float k;
	if (ringed > 0.5) {
		// Three rings, the gaps between them as wide as they are; each broken twice.
		float w = u * 3.0 - 0.08 + (n.r - 0.5) * 0.16;
		float ring = floor(w);
		float in_ring = abs(fract(w) - 0.36) / 0.30;
		k = 1.0 - smoothstep(0.72, 1.0, in_ring);
		for (int b = 0; b < 2; b++) {
			float at = 1.1 + ring * 2.3 + float(b) * 2.7;
			float off = abs(mod(ang - at + 3.14159, 6.28318) - 3.14159);
			k *= smoothstep(0.2, 0.34, off + (n.g - 0.5) * 0.25);
		}
	} else {
		// Two arms, trailing, wider toward the rim.
		float wind = log(rho / span.x) * 2.5;
		float a = cos((ang + wind) * 2.0 + (n.r - 0.5) * 1.0) * 0.5 + 0.5;
		k = smoothstep(0.45, 0.75, a + (n.g - 0.5) * 0.25);
		k = max(k, 0.12 * smoothstep(0.35, 0.75, n.b));
	}
	k *= smoothstep(0.0, 0.05, u) * (1.0 - smoothstep(0.9, 1.0, u));
	// Clumps, and gone where you come close: there the bank itself is the picture.
	float clump = 0.62 + 0.75 * n.a;
	float al = k * clamp(clump, 0.0, 1.0) * 0.88 * smoothstep(5000.0, 22000.0, t);
	// Seen nearly along its face the sheet is not thicker than anywhere else.
	if (al < 0.004) discard;
	ALBEDO = mix(hot, cold, sqrt(u)) * clump;
	if (close.x > 0.0) ALBEDO *= mix(close.z, 1.0, smoothstep(close.x, close.y, length(CAMERA_POSITION_WORLD.xz - origin.xz)));
	ALPHA = al;
	vec4 cp = PROJECTION_MATRIX * VIEW_MATRIX * vec4(CAMERA_POSITION_WORLD + d * t, 1.0);
	DEPTH = clamp(cp.z / cp.w * 0.5 + 0.5, 0.0, 1.0);
}
