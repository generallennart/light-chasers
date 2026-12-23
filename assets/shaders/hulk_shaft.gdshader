// Soft shaft of lit dust out of a wreck's opening (HulkLook). VERTEX.y runs
// out along the shaft, UV.y = 0 at the opening .. 1 at the end. Soft at the
// sides (a cone seen side on), even fade to nothing, dust that barely moves:
// a glow, never a flame and never a beam.
shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, blend_mix, cull_back;

uniform vec3 warm_white : source_color = vec3(1.0, 0.965, 0.90);
uniform float lit = 0.0;   // 0..1, swells up when the opening is made
uniform float strength = 0.72;

varying vec3 v_p;

void vertex() {
	v_p = VERTEX;
}

float wave(vec3 p) {
	return sin(p.x * 1.3 + sin(p.y * 0.9 + p.z)) * sin(p.z * 1.7 + sin(p.x * 1.1 - p.y * 0.7));
}

void fragment() {
	float side = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float soft = smoothstep(0.0, 0.85, side);
	float along = pow(1.0 - UV.y, 1.4) * smoothstep(0.0, 0.03, UV.y);
	float dust = 0.88 + 0.12 * wave(v_p * 1.1 - vec3(0.0, TIME * 0.12, 0.0));
	ALBEDO = warm_white;
	ALPHA = lit * strength * soft * along * dust;
}
