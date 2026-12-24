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

// Outline of the person who would lie here, head at -x (the body's own sizes).
float figure(vec2 p) {
	p.y = abs(p.y);
	float d = length(p - vec2(-0.63, 0.0)) - 0.135;
	d = min(d, seg(p, vec2(-0.32, 0.0), vec2(-0.02, 0.0), 0.185));
	d = min(d, seg(p, vec2(-0.38, 0.235), vec2(0.10, 0.265), 0.055));
	return min(d, seg(p, vec2(0.08, 0.095), vec2(0.74, 0.11), 0.08));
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
			float fw = fwidth(d) + 0.002;
			float line = 1.0 - smoothstep(0.014, 0.014 + fw, abs(d));
			ALBEDO = mix(ALBEDO, mix(vec3(0.17, 0.18, 0.20), vec3(0.05, 0.055, 0.065), power), line);
		}
	}
}
