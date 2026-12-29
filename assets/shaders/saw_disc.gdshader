shader_type spatial;
// The saw arm's disc (SawArt), lying in its own xz plane, radius 1 = the teeth.
// One painted spiral in the owner's colour: one arm only, so it never passes
// the same spot 3 times a second, and the eye still sees at once that it
// turns, and how fast. It is darker than the steel, so it shows in grey too.
// A steady pale line inside the teeth = this saw cuts now. The rim glows while
// it eats.
uniform vec3 paint : source_color = vec3(0.2, 0.5, 1.0);
uniform float heat = 0.0;     // 0 cold, 1 cutting
uniform float on = 0.0;       // 1 = it turns with power: what it touches is eaten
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
	vec3 dark = paint * 0.3;
	ALBEDO = mix(steel, dark, band * 0.95);
	METALLIC = mix(0.55, 0.1, band);
	ROUGHNESS = 0.45;
	float hot = smoothstep(0.62, 1.0, r) * heat;
	ALBEDO *= 1.0 - 0.7 * hot;
	// lit a little from itself: it must be seen on a ship's dark side too
	EMISSION = mix(steel * 0.10, paint * 0.10, band) + vec3(1.0, 0.34, 0.06) * hot * hot * 1.7;
	// At least about a pixel and a half wide, far away too.
	float w = max(0.045, fwidth(r) * 0.9);
	float line = (1.0 - smoothstep(w * 0.7, w * 1.3, abs(r - 0.76))) * on;
	ALBEDO *= 1.0 - line;
	EMISSION = mix(EMISSION, vec3(1.0, 0.96, 0.88) * 1.1, line);
}
