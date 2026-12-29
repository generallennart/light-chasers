shader_type spatial;
// Dust streaming past your own ship in fast travel (art, CruiseLines). Every
// instance is one thin line; the shader wraps them through a box round the ship,
// so nothing is moved on the CPU. Mixed over the picture, never added.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec3 ship;            // world: the box stands round it
uniform vec3 way = vec3(0.0, 0.0, -1.0);   // where the ship truly moves
uniform vec3 shift;           // metres streamed so far, in world axes
uniform vec3 box = vec3(100.0);
uniform float len = 0.0;      // m
uniform float strength = 0.0;
uniform float free_r = 12.0;  // m round the ship's own path that stay empty
varying float fade;

void vertex() {
	vec3 seed = MODEL_MATRIX[3].xyz;                // 0..1 each
	vec3 p = mod(seed * 2.0 * box + shift, 2.0 * box) - box;
	vec3 at = ship + p;
	vec3 end = at - way * len * UV.y;
	vec4 v = VIEW_MATRIX * vec4(end, 1.0);
	vec3 dv = normalize(mat3(VIEW_MATRIX) * way);
	vec3 side = cross(dv, normalize(v.xyz));
	float sl = length(side);
	side = sl > 0.001 ? side / sl : vec3(1.0, 0.0, 0.0);
	float px = 2.0 * max(-v.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	v.xyz += side * (UV.x - 0.5) * max(0.10, 1.9 * px);
	VERTEX = v.xyz;
	// Comes and goes softly at the box's walls, keeps clear of the ship's path
	// and of the camera's nose.
	vec3 w = 1.0 - smoothstep(vec3(0.7), vec3(1.0), abs(p) / box);
	float off = length(p - way * dot(p, way));
	fade = w.x * w.y * w.z * smoothstep(free_r, free_r * 1.5, off) * smoothstep(6.0, 18.0, -v.z);
}

void fragment() {
	// The middle of the view belongs to the sight ring, your ship and the names.
	vec2 c = (SCREEN_UV - vec2(0.5, 0.52)) * vec2(VIEWPORT_SIZE.x / VIEWPORT_SIZE.y, 1.0);
	float clear_mid = smoothstep(0.20, 0.38, length(c));
	float ends = smoothstep(0.0, 0.12, UV.y) * (1.0 - UV.y * 0.8);
	ALBEDO = vec3(0.80, 0.83, 0.88);
	ALPHA = clamp(fade * clear_mid * ends * strength, 0.0, 1.0);
}
