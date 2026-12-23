shader_type spatial;
// Air rushing out of a hole in the hull: pale streaks racing away from the
// ship and thinning out. The mesh is an open cone, UV.y = 0 at the hole.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(0.86, 0.93, 1.0);
uniform float amount = 1.0;      // 0 .. 1: how hard the air still blows
uniform float seed = 0.0;

float h(float x) { return fract(sin(x * 91.7 + seed) * 43758.5453); }

void fragment() {
	float along = UV.y;
	float lane = floor(UV.x * 22.0);
	float run = fract(along * 0.9 - TIME * (1.6 + h(lane)) + h(lane + 5.0));
	float streak = smoothstep(0.0, 0.25, run) * smoothstep(1.0, 0.45, run);
	float across = 1.0 - abs(fract(UV.x * 22.0) * 2.0 - 1.0);
	float face = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float body = 0.55 * exp(-along * 4.5);
	float k = (body + streak * across * step(0.35, h(lane + 9.0)) * 0.7) * pow(1.0 - along, 1.6) * smoothstep(0.0, 0.5, face);
	ALBEDO = tint * k * amount * smoothstep(1.0, 5.0, -VERTEX.z);
}
