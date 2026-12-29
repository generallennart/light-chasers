shader_type spatial;
// Where a mining beam bites: a small spot that glows, and cools where it is when
// the beam moves on (EconView). INSTANCE_CUSTOM.x: its heat, 1 under the beam.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform float radius = 1.5;    // metres, hot
varying float heat;

void vertex() {
	heat = clamp(INSTANCE_CUSTOM.x, 0.0, 1.0);
	vec3 mid = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	mid *= 1.0 - min(2.5 / max(length(mid), 5.0), 0.4);   // before the stone it bites into
	POSITION = PROJECTION_MATRIX * vec4(mid + vec3(VERTEX.xy * radius * mix(0.55, 1.0, heat), 0.0), 1.0);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float core = (1.0 - smoothstep(0.1, 0.42, r)) * smoothstep(0.15, 0.8, heat);
	float glow = pow(clamp(1.0 - r, 0.0, 1.0), 1.6);
	// White, then amber, then dull red: brightness alone tells it too.
	vec3 hot = mix(vec3(0.45, 0.10, 0.03), vec3(1.0, 0.62, 0.25), smoothstep(0.1, 0.8, heat));
	ALBEDO = mix(hot, vec3(1.0, 0.96, 0.86), core);
	ALPHA = max(core, glow * 0.75 * heat);
}
