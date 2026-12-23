shader_type spatial;
// The lamps of a part that charges or feeds a beam: lit from the back to the
// front as far as `fill` goes, a dim rest ahead of it.
render_mode unshaded, shadows_disabled;
uniform vec3 tint = vec3(0.3, 0.7, 1.0);
uniform float fill = 1.0;
uniform float back = 1.0;     // local z of the first lamp
uniform float front = -1.0;   // and of the last
uniform float boost = 1.0;    // 1 = as bright as any lamp, more while firing
varying float z;
void vertex() { z = VERTEX.z; }
void fragment() {
	float at = (z - back) / (front - back);
	float lit = 1.0 - smoothstep(fill - 0.03, fill + 0.001, at);
	ALBEDO = mix(tint * 0.10, mix(tint, vec3(1.0), 0.25 * boost) * (0.9 + 0.8 * boost), lit);
}
