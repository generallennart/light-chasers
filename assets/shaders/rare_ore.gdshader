shader_type spatial;
// Rare ore on a rock and in its cut pieces. Near, its faces take the light and
// its form shows; from afar the form is too small, there it glows so that the
// eye finds the rock among common ones.
uniform vec3 colour = vec3(1.0);
uniform vec3 glow = vec3(1.0);
uniform float cut = 0.0;   // 1 = in a cut piece: small and among broken stone, it glows near too

void fragment() {
	ALBEDO = colour * COLOR.r;
	ROUGHNESS = 1.0;
	// From afar every ore is equally bright, a violet one too: an eye that sees
	// no hue finds them all.
	vec3 far = mix(glow, vec3(1.0), 0.12);
	far *= 0.85 / dot(far, vec3(0.2126, 0.7152, 0.0722));
	EMISSION = mix(mix(glow * 0.4, far * 0.6, cut), far, smoothstep(80.0, 260.0, length(VERTEX))) * COLOR.r;   // COLOR: dark sides of the studs
}
