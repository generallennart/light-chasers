// The Halberd's glass tube on its room's wall (ChargeTube): it fills from the
// stern end to the muzzle with the weapon's own charge, the number its tile
// shows. Opaque, told by brightness and length, so it holds in grey and on Low.
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

uniform float charge = 0.0;      // 0..1
uniform float half_len = 1.0;    // m, the tube lies along its own y
uniform vec3 hot = vec3(1.0, 0.90, 0.84);
varying float v_y;

void vertex() {
	v_y = VERTEX.y / (half_len * 2.0) + 0.5;
}

void fragment() {
	float face = abs(dot(NORMAL, VIEW));
	float w = fwidth(v_y) + 0.0008;
	float full = 1.0 - smoothstep(charge - w, charge + w, v_y);
	if (charge < 0.003) {
		full = 0.0;
	}
	vec3 glass = mix(vec3(0.20, 0.22, 0.25), vec3(0.055, 0.06, 0.075), face);
	// quarter marks on the empty glass, so that you see how much is missing
	float q = abs(fract(v_y * 4.0 + 0.5) - 0.5) / 4.0;
	glass = mix(glass, vec3(0.42, 0.44, 0.48), 1.0 - smoothstep(0.004, 0.004 + w, q));
	vec3 light = hot * mix(0.62, 0.98, face) * (0.96 + 0.04 * sin(TIME * 2.0 - v_y * 14.0));
	light = mix(light, hot, smoothstep(charge - 0.03, charge, v_y));      // its front edge is brightest
	ALBEDO = mix(glass, light, full);
}
