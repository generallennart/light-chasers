shader_type spatial;
// Rocks and traffic round a star (scale cues; art thread, vision v2: specks
// read as dust on the lens, some must be recognisable). Unshaded so they stay
// silhouettes on the disc, with a warm rim where the star light wraps them.
// mode 0: tumbling rock (INSTANCE_CUSTOM = tumble axis xyz, speed w).
// mode 1: a hauler on a slow orbit, placed here from INSTANCE_CUSTOM =
//         (radius, phase, height, size) in the node's local metres, nose along
//         its path; vertex COLOR marks engine glow (alpha 1) vs hull.
render_mode unshaded, cull_back, shadows_disabled, fog_disabled;

uniform int mode = 0;
uniform float orbit_w = 0.004;   // rad/s at the given radius (haulers)
uniform vec3 rim_col = vec3(1.0, 0.62, 0.3);

varying float v_glow;
varying vec3 v_base;

vec3 rot(vec3 v, vec3 ax, float a) {
	float c = cos(a), s = sin(a);
	return v * c + cross(ax, v) * s + ax * dot(ax, v) * (1.0 - c);
}

void vertex() {
	v_glow = 0.0;
	v_base = vec3(0.05, 0.04, 0.035);
	vec4 cu = INSTANCE_CUSTOM;
	if (mode == 0) {
		vec3 ax = normalize(cu.xyz + vec3(1e-4));
		VERTEX = rot(VERTEX, ax, TIME * cu.w);
		NORMAL = rot(NORMAL, ax, TIME * cu.w);
	} else {
		float a = cu.y * 6.2831853 + TIME * orbit_w;
		vec3 pos = vec3(cos(a) * cu.x, cu.z, sin(a) * cu.x);
		vec3 fwd = vec3(-sin(a), 0.0, cos(a));
		vec3 side = vec3(cos(a), 0.0, sin(a));
		mat3 b = mat3(side, vec3(0.0, 1.0, 0.0), -fwd);   // local -Z = nose
		VERTEX = b * (VERTEX * cu.w) + pos;
		NORMAL = b * NORMAL;
		v_glow = COLOR.a;
		v_base = COLOR.rgb;
	}
}

void fragment() {
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 3.0);
	vec3 c = v_base + rim_col * 0.35 * rim;
	ALBEDO = mix(c, vec3(0.75, 0.88, 1.0) * 3.0, v_glow);
}
