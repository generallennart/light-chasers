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
varying vec2 v_at;
varying float v_up;

void vertex() {
	v_x = VERTEX.x;
	v_at = VERTEX.xz;
	v_up = NORMAL.y;
}

float seg(vec2 p, vec2 a, vec2 b, float r) {
	vec2 ab = b - a;
	return length(p - a - ab * clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0)) - r;
}

// The person who would lie here, head at -x: the same suited figure as in the
// clone tank (clone_glass.gdshader), 0..2 tall, negative inside.
float figure(vec2 at) {
	vec2 q = vec2(abs(at.y), 0.97 - at.x / 0.86);
	q.x /= 0.78;      // slimmer: the arms stay clear of the rails
	float d = (length((q - vec2(0.0, 1.58)) / vec2(0.15, 0.18)) - 1.0) * 0.15;
	d = min(d, seg(q, vec2(0.0, 1.20), vec2(0.0, 0.95), 0.21));
	d = min(d, seg(q, vec2(0.26, 1.27), vec2(0.30, 0.84), 0.07));
	return min(d, seg(q, vec2(0.11, 0.86), vec2(0.13, 0.26), 0.09));
}

void fragment() {
	float done = forming ? smoothstep(cut - 0.02, cut + 0.02, v_x) : 0.0;
	if (body) {
		// dark suit with a little form from above; ahead of the arch a pale ghost
		vec3 solid = vec3(0.07, 0.085, 0.11) + 0.10 * max(v_up, 0.0);
		ALBEDO = mix(COLD * 0.40, solid, done);
	} else {
		float glow = mix(0.52, 0.95, done);
		ALBEDO = mix(vec3(0.06, 0.065, 0.075), COLD * glow, power);
		if (!forming) {
			// nobody: the empty place of a person, an unlit line and nothing
			// in it, the same sign as in the clone tank
			float d = figure(v_at);
			float fw = fwidth(d) + 0.01;
			float line = 1.0 - smoothstep(0.024, 0.024 + fw, abs(d));
			ALBEDO = mix(ALBEDO, mix(vec3(0.17, 0.18, 0.20), vec3(0.05, 0.055, 0.065), power), line);
		}
	}
}
