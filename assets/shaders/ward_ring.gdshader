// The bomb ward's ring over its room (WardRing): lit all round when it can stop
// a bomb; after one it fills like a clock, from the front mark and to the right,
// with the ward's own charge. Opaque and told by brightness, so it holds in grey
// and on Low.
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;

uniform float charge = 0.0;      // 0..1
uniform float on = 1.0;          // 0 = no power
uniform vec3 hot = vec3(0.66, 1.0, 1.0);
varying vec2 v_at;

void vertex() {
	v_at = VERTEX.xz;
}

void fragment() {
	float face = abs(dot(NORMAL, VIEW));
	float a = atan(v_at.x, -v_at.y) / TAU;            // 0 at -z, a quarter at +x
	a = a < 0.0 ? a + 1.0 : a;
	float full = charge >= 0.999 ? 1.0 : step(a, charge);
	vec3 glass = mix(vec3(0.20, 0.22, 0.25), vec3(0.055, 0.06, 0.075), face);
	float q = abs(fract(a * 4.0 + 0.5) - 0.5) / 4.0;  // quarter marks on the empty part
	glass = mix(glass, vec3(0.42, 0.44, 0.48), 1.0 - step(0.008, q));
	ALBEDO = mix(glass, hot * mix(0.66, 1.0, face), full * on);
}
