shader_type spatial;
// Cannonball (G: "bullets should look like bullets, like huge cannonballs"):
// rough dark cast iron, lit by the scene, with the leading face glowing hot
// and a thin hot rim so it reads against dark space as well as bright
// nebulae. Projectile space: the nose is local -Y.
render_mode cull_back;

uniform vec3 hot = vec3(1.0, 0.5, 0.18);
uniform vec3 tint = vec3(1.0);
varying vec3 wn;
varying vec3 fwd;

void vertex() {
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	fwd = normalize(-MODEL_MATRIX[1].xyz);
}

void fragment() {
	ALBEDO = vec3(0.075, 0.072, 0.07);
	ROUGHNESS = 0.75;
	METALLIC = 0.4;
	float front = pow(max(dot(wn, fwd), 0.0), 3.0);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = hot * tint * (front * 1.6 + rim * 0.35);
}
