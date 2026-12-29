// Outside of a room window (WindowSlots). COLOR.r = room powered. Pale warm
// white, low and steady (never orange, never flickering: not fire); dark glass
// when unpowered; the glow fades out by distance (no "lit ship" tell at 300 m;
// a base may show its windows further, WindowSlots). Clouds hide them as they hide the hull.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float glow_near = 40.0;
uniform float glow_far = 160.0;

varying float v_pow;

void vertex() {
	v_pow = COLOR.r;
}

void fragment() {
	float dist = length(VERTEX);
	float fade = 1.0 - smoothstep(glow_near, glow_far, dist);
	// a soft vertical gradient (lit ceiling inside) so it reads as a room, not a bar
	vec3 dark = vec3(0.05, 0.06, 0.075);
	// glass, not a sticker: lit ceiling falloff top -> bottom, a thin centre
	// mullion, a faint diagonal sheen band
	vec3 lit = vec3(0.92, 0.86, 0.74) * mix(0.62, 1.0, 1.0 - UV.y);
	float mull = 1.0 - smoothstep(0.006, 0.012, abs(UV.x - 0.5));
	lit = mix(lit, dark, mull * 0.85);
	float diag = smoothstep(0.06, 0.0, abs(fract(UV.x * 1.6 + UV.y * 0.5) - 0.3));
	lit += vec3(0.06) * diag;
	// unlit: a faint cool sheen so the slot still reads as glass, not a hole
	float sheen = pow(1.0 - abs(dot(normalize(NORMAL), VIEW)), 3.0) * 0.12;
	ALBEDO = mix(dark + sheen, lit, v_pow * fade);
}
