shader_type spatial;
// Torn steel round the hole a lost part left (hole_edge.gd). UV.x = 0 at the
// wall it hangs on .. 1 at the tip. Charred at the wall, bare bright steel at
// the tip: light on dark, so it reads in grey too. Brightness is the sign,
// the ember on the teeth is extra and cools down.
render_mode cull_disabled, shadows_disabled, diffuse_burley;

uniform float now = 0.0;       // the ship's own clock (s), stands still once all is cold
uniform float cool = 14.0;     // s until an edge is cold
uniform float tip_px = 2.2;    // a tooth is at least this long on a 720 line screen ..
uniform float reach = 0.95;    // .. but never longer than this (m): the hole stays open

uniform float teeth_to = 1.0e6;   // m: further off the teeth are gone and the walls plain black

varying float born;
varying float near;
varying flat int rim;      // which edges of this wall are torn (one bit each)
varying vec2 spot;         // place on the wall, -0.5 .. 0.5
varying float tooth;
varying flat int ends;     // at which edges it ends: there broken beams stick out
varying flat float luck;   // each cell its own: which beams are gone
varying vec3 seen;         // from the eye to the wall, in the wall's own axes (cells)

void vertex() {
	born = INSTANCE_CUSTOM.x;
	rim = int(INSTANCE_CUSTOM.y + 0.5);
	spot = VERTEX.xy;
	luck = INSTANCE_CUSTOM.z;
	ends = int(INSTANCE_CUSTOM.w + 0.5);
	tooth = step(-0.5, UV2.x);
	vec3 eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	seen = (VERTEX - eye) * vec3(1.0, 1.0, length(MODEL_MATRIX[2].xyz) / length(MODEL_MATRIX[0].xyz));
	if (UV2.x > -0.5 && (rim & (1 << int(UV2.x + 0.5))) == 0) {
		VERTEX = vec3(0.0);   // no tooth where the wall goes on
	}
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float len = length(MODEL_MATRIX[2].xyz);
	float want = clamp(tip_px * max(-at.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * 360.0), 0.0, reach);
	near = 1.0 - smoothstep(teeth_to * 0.8, teeth_to, -at.z);
	VERTEX.z *= near * max(1.0, want / (0.5 * len));   // 0.5 = the mean tooth, m
}

// Stumps of the ship's burnt frame: they stick out of the hole's rim and end
// after a hand's breadth or an arm's length, at a slant. The middle is open.
float stumps(vec2 p, float n, float px) {
	float beam = 0.0;
	for (int e = 0; e < 4; e++) {
		if ((ends & (1 << e)) == 0) {
			continue;
		}
		float away = 0.5 + (e == 0 ? p.y : (e == 1 ? -p.x : (e == 2 ? -p.y : p.x)));
		float along = (e == 0 || e == 2) ? p.x : p.y;
		for (int k = 0; k < 2; k++) {
			float l = fract(n * 7.31 + float(e) * 0.37 + float(k) * 0.53);
			float at = (float(k) - 0.5) * 0.5 + (l - 0.5) * 0.3;
			float off = along - at - (l - 0.5) * 0.5 * away;   // a little askew
			float far = 0.2 + 0.3 * fract(l * 5.7) + off * (l > 0.5 ? 0.9 : -0.9);
			beam = max(beam, (1.0 - smoothstep(0.06 - px, 0.06 + px, abs(off))) * (1.0 - smoothstep(far - px, far + px, away)));
		}
	}
	return beam;
}

void fragment() {
	float steel = smoothstep(0.02, 0.3, UV.x + (UV.y - 0.5) * 0.15) * near;
	float heat = pow(clamp(1.0 - (now - born) / cool, 0.0, 1.0), 2.0);
	vec3 bare = vec3(0.74, 0.77, 0.80);
	float px = max(fwidth(spot.x), fwidth(spot.y)) + 0.0001;
	float beam = tooth > 0.5 ? 0.0 : stumps(spot, luck, px) * near;
	// A second row lies deeper: it moves against the first as you pass.
	vec2 deep = spot + seen.xy / max(-seen.z, 0.25) * 0.4;
	float below = tooth > 0.5 ? 0.0 : stumps(deep, fract(luck * 3.7 + 0.21), px) * near * (1.0 - beam);
	ALBEDO = mix(mix(vec3(0.018, 0.016, 0.016) * near, vec3(0.42, 0.40, 0.385), beam) + vec3(0.12, 0.112, 0.108) * below, bare, steel);
	METALLIC = 0.0;
	ROUGHNESS = 0.6;
	SPECULAR = 0.3 * near * max(steel, beam);   // the dark between the beams never shines
	EMISSION = bare * steel * 0.12 + vec3(1.0, 0.36, 0.08) * heat * (0.05 * near + 0.35 * beam + 0.6 * below + 1.5 * steel);
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
