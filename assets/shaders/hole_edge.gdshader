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
varying flat float luck;   // each cell its own: which beams are gone
varying vec3 seen;         // from the eye to the wall, in the wall's own axes (cells)

void vertex() {
	born = INSTANCE_CUSTOM.x;
	rim = int(INSTANCE_CUSTOM.y + 0.5);
	spot = VERTEX.xy;
	luck = INSTANCE_CUSTOM.z;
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

// The ship's frame laid bare: burnt beams along the cells and across them,
// eaten away here and there. 0 = the dark between them, 1 = on a beam.
float frame(vec2 p, float n) {
	vec2 e = 0.5 - abs(p);
	float px = max(fwidth(p.x), fwidth(p.y)) + 0.0001;
	vec2 on = 1.0 - smoothstep(vec2(0.075 - px), vec2(0.075 + px), e);
	// Each beam ends somewhere in this cell, at a slant.
	vec2 cut = vec2(fract(n * 7.3), fract(n * 13.7)) * 1.5 - 0.5;
	on.x *= smoothstep(-px, px, (cut.x - p.y * sign(n - 0.5)) + e.x * 1.5);
	on.y *= smoothstep(-px, px, (cut.y - p.x * sign(fract(n * 3.1) - 0.5)) + e.y * 1.5);
	float beam = max(on.x, on.y);
	if (fract(n * 5.9) > 0.45) {   // a brace, one way or the other, bitten off
		float side = fract(n * 9.1) > 0.5 ? 1.0 : -1.0;
		float brace = 1.0 - smoothstep(0.04 - px, 0.04 + px, abs(p.x - p.y * side) * 0.707);
		beam = max(beam, brace * step(fract(n * 17.3) - 0.75, p.y));
	}
	return beam;
}

void fragment() {
	float steel = smoothstep(0.02, 0.3, UV.x + (UV.y - 0.5) * 0.15) * near;
	float heat = pow(clamp(1.0 - (now - born) / cool, 0.0, 1.0), 2.0);
	vec3 bare = vec3(0.74, 0.77, 0.80);
	float beam = tooth > 0.5 ? 0.0 : frame(spot, luck) * near;
	// A second row of beams lies deeper: it moves against the first as you pass.
	vec2 deep = spot + seen.xy / max(-seen.z, 0.25) * 0.4;
	float below = tooth > 0.5 ? 0.0 : frame(fract(deep + 0.5) - 0.5, fract(luck * 3.7 + 0.21)) * near * (1.0 - beam);
	ALBEDO = mix(mix(vec3(0.018, 0.016, 0.016) * near, vec3(0.42, 0.40, 0.385), beam) + vec3(0.12, 0.112, 0.108) * below, bare, steel);
	METALLIC = 0.0;
	ROUGHNESS = 0.6;
	SPECULAR = 0.3 * near * max(steel, beam);   // the dark between the beams never shines
	EMISSION = bare * steel * 0.12 + vec3(1.0, 0.36, 0.08) * heat * (0.05 * near + 0.35 * beam + 0.6 * below + 1.5 * steel);
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
