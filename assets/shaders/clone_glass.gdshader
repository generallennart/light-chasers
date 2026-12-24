// Clone tank glass (CloneTank): one opaque draw, no transparency, so it costs
// and sorts like a hull part and reads the same on Low. Cold pale white, never
// a team colour. The state is told by brightness and shape, so it holds in grey:
//   idle     dim empty glass, a steady lit foot (it always draws energy)
//   forming  lit fluid rises foot to top with `progress`, a dark body stands in it
//   no energy  the same picture, almost out, glass whole
//   broken   dead dark glass, pale cracks and a punched black hole; the outline
//            stays whole so it still matches clarity's capsule mark
shader_type spatial;
render_mode unshaded, fog_disabled;

uniform float progress : hint_range(-1.0, 1.0) = -1.0;   // < 0 = nobody forming
uniform bool broken = false;
uniform float lit : hint_range(0.0, 1.0) = 1.0;           // 0 = the cockpit has no energy
uniform bool hollow = false;                             // inside the ship: dark, with the person drawn in it
uniform float height = 2.0;                               // m, foot to top of the glass
uniform float up = 1.0;                                   // -1 = the tank hangs under the hull

const vec3 COLD = vec3(0.90, 0.96, 1.0);

varying vec3 v_p;
varying vec3 v_cam;

void vertex() {
	v_p = VERTEX;
	v_cam = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float ell(vec2 p, vec2 c, vec2 r) {
	return (length((p - c) / r) - 1.0) * min(r.x, r.y);
}

float seg(vec2 p, vec2 a, vec2 b, float r) {
	vec2 ab = b - a;
	return length(p - a - ab * clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0)) - r;
}

// The person in the tank: where the view ray passes the tank's axis, seen flat
// on. Distance to the outline in figure space (0..2 tall), negative inside.
float figure(vec3 p, vec3 rd, float y, out float tall) {
	vec2 rh = normalize(rd.xz + vec2(1e-5));
	float s = -dot(p.xz, rh);
	vec2 q = vec2(p.x * -rh.y + p.z * rh.x, y + up * rd.y / max(length(rd.xz), 0.35) * s);
	q = q / (height * 0.5) + vec2(0.0, 0.06);        // figure space: 0..2 tall
	tall = q.y;
	float d = ell(q, vec2(0.0, 1.58), vec2(0.15, 0.18));
	d = min(d, seg(q, vec2(0.0, 1.20), vec2(0.0, 0.95), 0.21));
	d = min(d, seg(q, vec2(0.26, 1.27), vec2(0.30, 0.84), 0.07));
	d = min(d, seg(q, vec2(-0.26, 1.27), vec2(-0.30, 0.84), 0.07));
	d = min(d, seg(q, vec2(0.11, 0.86), vec2(0.13, 0.26), 0.09));
	d = min(d, seg(q, vec2(-0.11, 0.86), vec2(-0.13, 0.26), 0.09));
	return d;
}

void fragment() {
	vec3 rd = normalize(v_p - v_cam);
	float y = up > 0.0 ? v_p.y : height - v_p.y;   // 0 at the figure's feet side
	float h = clamp(y / height, 0.0, 1.0);
	float face = abs(dot(NORMAL, VIEW));
	float tall;
	float foot = 1.0 - smoothstep(0.0, 0.16, v_p.y / height);

	// idle: dim, hollow in the middle, brighter toward the glass edge
	float lum = mix(0.56, 0.38, face);
	lum = max(lum, foot * 0.74);
	if (hollow) {
		// From inside: a dark tank, a person drawn in it as a pale line. Who comes
		// back fills up white from the feet: more light is more person (QA round 51).
		lum = max(mix(0.26, 0.07, face), foot * 0.60);
		float d = figure(v_p, rd, y, tall);
		float fw = fwidth(d) + 0.01;
		lum = mix(lum, 0.70, 1.0 - smoothstep(0.022, 0.022 + fw, abs(d)));
		if (progress >= 0.0) {
			float lvl = mix(0.10, 1.0, progress);
			float wet = 1.0 - smoothstep(lvl - 0.01, lvl + 0.01, h + 0.006 * sin(TIME * 1.7 + v_p.x * 5.0));
			lum = max(lum, wet * mix(0.36, 0.20, face));
			// The body by its own height (feet 0.17, crown 1.76): half done is half a person, from any side.
			float full = 1.0 - smoothstep(0.0, 0.03, tall - mix(0.3, 1.8, progress));
			lum = mix(lum, 1.0, full * (1.0 - smoothstep(-fw, fw, d - 0.02)));
		}
	} else if (progress >= 0.0) {
		float lvl = mix(0.10, 1.0, progress);
		float aa = fwidth(h) + 0.004;
		float wet = 1.0 - smoothstep(lvl - aa, lvl + aa, h + 0.006 * sin(TIME * 1.7 + v_p.x * 5.0));
		float fluid = mix(0.72, 0.94, face) * (1.0 + 0.03 * sin(TIME * 1.9));
		lum = mix(mix(0.62, 0.50, face), fluid, wet);   // the whole tank is lit while it works
		// Solid below the fluid line, a faint outline of what is still to come.
		float d = figure(v_p, rd, y, tall);
		float fw = fwidth(d) + 0.01;
		float body = 1.0 - smoothstep(-fw, fw, d);
		lum = mix(lum, mix(0.30, 0.06, wet), body);
	}
	vec3 col = COLD * lum * mix(0.30, 1.0, lit);
	// broken: cracks run out from the hit, the middle is gone
	float an = atan(v_p.z, v_p.x);
	vec3 dead = vec3(0.030, 0.034, 0.040) + 0.07 * pow(1.0 - face, 2.0);
	if (broken) {
		float web = 0.0;
		float near = 1.0 - smoothstep(0.05, 0.25, fwidth(h));   // far off: just dark
		for (int k = 0; k < 2; k++) {                       // two hits, front and back
			vec2 c = vec2(an - (k == 0 ? 0.9 : -2.1), (v_p.y / height - (k == 0 ? 0.56 : 0.40)) * 3.1);
			c.x = mod(c.x + PI, TAU) - PI;
			float r = length(c);
			float ph = atan(c.y, c.x) * 9.0 / TAU + 0.35 * sin(r * 7.0);
			float ray = abs(fract(ph) - 0.5) * r * 0.7;       // spokes
			float hole = r - 0.30 - 0.10 * sin(floor(ph + 0.5) * 2.4);
			float aw = fwidth(r) + 0.012;
			web = max(web, (1.0 - smoothstep(0.0, aw, ray - 0.004)) * smoothstep(0.0, 0.05, hole) * (1.0 - smoothstep(0.5, 1.5, r)));
			dead *= smoothstep(-0.02, 0.02, hole);
			web = max(web, 1.0 - smoothstep(0.0, aw, abs(hole)));
		}
		dead += COLD * 0.42 * web * near;
	}
	ALBEDO = broken ? dead : col;
}
