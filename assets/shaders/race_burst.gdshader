shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// The light of a dying Zoltan (RaceBurst): `flat` = the line on the floor,
// else the thin ball, pressed flat under the ceiling. Both stop where a wall
// stops the harm (`reach`, m, one number per direction).
const int WAYS = 96;
uniform float reach[96];
uniform float radius = 0.0;    // m, now
uniform float fade = 1.0;
uniform bool flat_ring = false;
uniform vec3 col : source_color = vec3(0.5, 0.7, 1.0);
varying vec3 at;

float limit(vec2 p) {
	return reach[int(floor((atan(p.y, p.x) / 6.2831853 + 0.5) * float(WAYS))) % WAYS];
}

void vertex() {
	if (!flat_ring) {
		VERTEX *= vec3(radius, min(radius, 0.75), radius);
	}
	at = VERTEX;
}

void fragment() {
	ALBEDO = col;
	if (flat_ring) {
		float r = length(at.xz);
		float edge = r - radius;
		float line = smoothstep(-0.2, -0.05, edge) * (1.0 - smoothstep(-0.01, 0.02, edge));
		float wake = smoothstep(-1.1, 0.0, edge) * step(edge, 0.0) * 0.22;
		ALPHA = (line + wake) * fade * step(r, limit(at.xz));
	} else {
		if (length(at.xz) > limit(at.xz)) discard;
		float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
		ALPHA = (0.05 + 0.5 * pow(rim, 3.0)) * fade;
	}
}
