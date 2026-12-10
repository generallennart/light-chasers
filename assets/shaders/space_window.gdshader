shader_type spatial;
// Open space seen through a hole in the ship (severed corridor, G: pathways
// are targets). Stars come from the world-space view direction, so they sit
// still at infinity while the camera moves: it reads as looking out, not at
// a painted plate. Compatibility-safe, no textures.
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec3 deep = vec3(0.004, 0.006, 0.014);
uniform float density = 140.0;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 d = normalize(wp - CAMERA_POSITION_WORLD);
	vec3 col = deep;
	for (int layer = 0; layer < 2; layer++) {
		float s = density * (layer == 0 ? 1.0 : 2.3);
		vec3 g = d * s;
		vec3 cell = floor(g);
		float h = hash(cell + float(layer) * 31.0);
		if (h > 0.985) {
			vec3 c = cell + 0.5 + (vec3(hash(cell + 1.7), hash(cell + 3.1), hash(cell + 5.3)) - 0.5) * 0.6;
			float r = length(g - c);
			float b = smoothstep(0.32, 0.0, r) * (0.5 + 2.0 * (h - 0.985) / 0.015);
			vec3 tint = mix(vec3(0.75, 0.85, 1.0), vec3(1.0, 0.9, 0.75), hash(cell + 9.0));
			col += tint * b * (layer == 0 ? 1.0 : 0.55);
		}
	}
	ALBEDO = col;
}
