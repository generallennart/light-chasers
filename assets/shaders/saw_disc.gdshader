shader_type spatial;
// The saw arm's disc (SawArt), lying in its own xz plane, radius 1 = the teeth.
// One painted spiral in the owner's colour: one arm only, so it never passes
// the same spot 3 times a second, and the eye still sees at once that it
// turns, and how fast. The rim glows while it cuts.
uniform vec3 paint : source_color = vec3(0.2, 0.5, 1.0);
uniform float heat = 0.0;     // 0 cold, 1 cutting
varying vec3 at;

void vertex() { at = VERTEX; }

void fragment() {
	float r = length(at.xz);
	float a = atan(at.z, at.x) / TAU;
	float arm = abs(fract(a + r * 1.35) - 0.5) * 2.0;
	float soft = fwidth(r) * 1.5 + 0.02;
	float band = smoothstep(0.42 + soft, 0.42 - soft, arm) * step(r, 0.84);
	float brushed = 0.92 + 0.08 * sin(r * 160.0);
	vec3 steel = vec3(0.66, 0.69, 0.74) * brushed;
	ALBEDO = mix(steel, paint, band * 0.92);
	METALLIC = mix(0.55, 0.1, band);
	ROUGHNESS = 0.45;
	float hot = smoothstep(0.62, 1.0, r) * heat;
	ALBEDO *= 1.0 - 0.7 * hot;
	// lit a little from itself: it must be seen on a ship's dark side too
	EMISSION = mix(steel * 0.10, paint * 0.28, band) + vec3(1.0, 0.34, 0.06) * hot * hot * 1.7;
}
