shader_type spatial;
// The studs of an ore piece in a cut rock: pale tops (COLOR 1), dark sides. Of one
// brightness for every ore, a little of it their own, so they show on the dark side too.
uniform vec3 colour : source_color = vec3(1.0);

void fragment() {
	vec3 pale = mix(colour / max(dot(colour, vec3(0.2126, 0.7152, 0.0722)), 0.01), vec3(1.0), 0.35) * 0.75;
	ALBEDO = pale * COLOR.r;
	ROUGHNESS = 1.0;
	EMISSION = pale * COLOR.r * 0.16;
}
