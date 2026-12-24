shader_type spatial;
// Boost trail (art, weapons' boost): a camera-facing ribbon of light along
// the path the ship just boosted. At least min_px wide on every camera, so
// a boosting ship reads at 200 m (ship ~30 px). Hot white core, team-glow
// edge; brightness, not hue, says "boost" (deutan/protan safe).
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec4 core : source_color = vec4(1.0, 0.96, 0.88, 1.0);
uniform vec4 edge : source_color = vec4(0.4, 0.7, 1.0, 1.0);
uniform float width_m = 1.6;
uniform float min_px = 5.0;
uniform float energy = 1.6;
varying float side;
varying float near_fade;

void vertex() {
	// World-space ribbon points (mesh at the origin); NORMAL = path tangent,
	// UV.y = -1 / +1 edge, COLOR.a = 1 at the ship .. 0 at the old end.
	vec3 vp = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 tv = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	vec3 s = cross(normalize(tv + vec3(1e-5)), normalize(vp));
	s = length(s) > 1e-4 ? normalize(s) : vec3(1.0, 0.0, 0.0);
	float px = 2.0 * max(-vp.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float w = max(width_m, min_px * px) * 0.5 * mix(0.3, 1.0, COLOR.a);
	vp += s * UV.y * w;
	side = UV.y;
	// Close to the lens (your own trail from the pilot seat) it fades.
	near_fade = smoothstep(4.0, 30.0, -vp.z);
	POSITION = PROJECTION_MATRIX * vec4(vp, 1.0);
}

void fragment() {
	float c = 1.0 - abs(side);
	vec3 col = mix(edge.rgb, core.rgb, c * c);
	ALBEDO = col * energy * COLOR.a * COLOR.a * smoothstep(0.0, 0.5, c) * near_fade;
}
