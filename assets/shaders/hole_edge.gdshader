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

void vertex() {
	born = INSTANCE_CUSTOM.x;
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float len = length(MODEL_MATRIX[2].xyz);
	float want = clamp(tip_px * max(-at.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * 360.0), 0.0, reach);
	near = 1.0 - smoothstep(teeth_to * 0.8, teeth_to, -at.z);
	VERTEX.z *= near * max(1.0, want / (0.5 * len));   // 0.5 = the mean tooth, m
}

void fragment() {
	float steel = smoothstep(0.02, 0.3, UV.x + (UV.y - 0.5) * 0.15) * near;
	float heat = pow(clamp(1.0 - (now - born) / cool, 0.0, 1.0), 2.0);
	vec3 bare = vec3(0.74, 0.77, 0.80);
	ALBEDO = mix(vec3(0.05, 0.046, 0.044) * near, bare, steel);
	METALLIC = 0.0;
	ROUGHNESS = 0.6;
	SPECULAR = 0.3 * near;
	EMISSION = bare * steel * 0.12 + vec3(1.0, 0.36, 0.08) * heat * (0.05 * near + 1.5 * steel);
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
