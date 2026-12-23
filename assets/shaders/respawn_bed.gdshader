// The respawn bed in the medbay (RespawnBed): the lit trough and the person
// forming on it, in the clone tank's language: cold white light, a dark body.
// Feet to head (+x to -x) up to `cut` the light is full and the body solid;
// ahead of it both are faint. Opaque, so Low draws the same picture.
shader_type spatial;
render_mode fog_disabled, unshaded;

uniform bool body = false;
uniform float cut = 1.0;       // m along the bed; the arch stands there
uniform bool forming = false;
uniform float power = 1.0;

const vec3 COLD = vec3(0.90, 0.96, 1.0);
varying float v_x;
varying float v_up;

void vertex() {
	v_x = VERTEX.x;
	v_up = NORMAL.y;
}

void fragment() {
	float done = forming ? smoothstep(cut - 0.02, cut + 0.02, v_x) : 0.0;
	if (body) {
		// dark suit with a little form from above; ahead of the arch a pale ghost
		vec3 solid = vec3(0.07, 0.085, 0.11) + 0.10 * max(v_up, 0.0);
		ALBEDO = mix(COLD * 0.40, solid, done);
	} else {
		float glow = mix(forming ? 0.52 : 0.40, 0.95, done);
		ALBEDO = mix(vec3(0.06, 0.065, 0.075), COLD * glow, power);
	}
}
