shader_type spatial;
// Where a microquasar's jet rams the surrounding gas (art thread, round 3;
// G 13:15 "Do the jets really look that way? Nothing on top or around?").
// Reference: W50 round SS 433, and radio galaxies: the jet ends in a bright
// terminal HOTSPOT (the shock), and the gas it has blown back forms a lumpy,
// filamentary LOBE swept back along the jet, longer than it is wide.
// A camera-facing quad; the shape is stretched along the jet as seen on
// screen, so it never reads as a disc. Additive, soft edges, no rims.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 jet_dir = vec3(1.0, 0.0, 0.0);  // world: the way the jet runs here
uniform vec3 tint = vec3(0.5, 0.42, 1.0);
uniform vec3 hot = vec3(0.85, 0.92, 1.0);
uniform float strength = 0.9;
uniform float seed = 0.0;

varying vec2 v_axis;   // the jet, in view space (on screen)
varying float v_fore;  // how end-on the jet is (1 = pointing at the camera)

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
	vec3 va = (VIEW_MATRIX * vec4(jet_dir, 0.0)).xyz;
	v_axis = length(va.xy) > 1e-3 ? normalize(va.xy) : vec2(1.0, 0.0);
	v_fore = abs(va.z);
}

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
float vns(vec2 p) { return 0.5 * (vn(p) + vn(p * 1.13 + vec2(0.5, 0.37))); }
float fbm(vec2 p) {
	float a = 0.0, w = 0.5;
	for (int i = 0; i < 4; i++) { a += w * vns(p); p = p * 2.03 + vec2(1.7, 9.2); w *= 0.5; }
	return a;
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	uv.y = -uv.y;
	// along: + toward where the jet is heading; across: sideways.
	float along = dot(uv, v_axis);
	float across = dot(uv, vec2(-v_axis.y, v_axis.x));
	// Seen end-on the lobe is rounder; side-on it is a swept-back plume.
	float stretch = mix(1.9, 1.0, v_fore);
	vec2 q = vec2(along * 1.0, across * stretch);
	// Warp the outline with slow turbulence so the edge is ragged.
	float t = TIME * 0.03;
	vec2 w = vec2(fbm(q * 1.6 + vec2(seed, t)), fbm(q * 1.6 + vec2(t, seed + 3.0))) - 0.5;
	vec2 qw = q + w * 0.55;
	// Body: swept back from the head (along > 0) toward the hole.
	float head = 0.55;
	float body = exp(-pow(max(length(vec2((qw.x - 0.0) * 0.7, qw.y)), 0.0) / 0.55, 2.0));
	float back = smoothstep(-1.0, 0.2, qw.x) * (1.0 - smoothstep(head - 0.05, head + 0.35, qw.x));
	float fil = fbm(qw * 4.0 + vec2(-t * 4.0, seed)) ;
	fil = smoothstep(0.35, 0.8, fil);
	float lobe = body * back * (0.25 + 0.95 * fil);
	// Hotspot: the terminal shock at the head, small and bright, flickering.
	vec2 hp = vec2(qw.x - head, qw.y * 1.4);
	float spot = exp(-dot(hp, hp) / 0.012) * (0.8 + 0.2 * sin(TIME * 2.3 + seed));
	float bow = exp(-pow((length(vec2((qw.x - head + 0.12) * 1.6, qw.y)) - 0.22) / 0.07, 2.0)) * smoothstep(head - 0.35, head, qw.x);
	float edge = 1.0 - smoothstep(0.7, 1.0, length(uv));
	vec3 col = tint * lobe + hot * (spot * 2.2 + bow * 0.35 * fil);
	ALBEDO = col * strength * edge;
}
