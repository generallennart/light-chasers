// The light round the match Core (CrewProps.core_pack): a soft round halo close
// up; from far away, in the cutaway of a whole ship, a small bright diamond that
// keeps LEAST pixels on screen, so a scanner sees where the Core walks.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, skip_vertex_transform;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec4 lit : source_color = vec4(1.0, 0.95, 0.86, 1.0);
uniform float size = 1.5;     // m across
uniform float least = 13.0;   // px across, 0 = it shrinks like any thing far away, and no diamond
uniform float far_left = 1.0;   // of its light from 700 m on; full up to 60 m
varying float left;
varying float far;          // 0 = halo, 1 = diamond

void vertex() {
	vec4 mid = MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	bool flat_cam = PROJECTION_MATRIX[3][3] > 0.5;
	float px = 2.0 * (flat_cam ? 1.0 : max(-mid.z, 0.1)) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));   // m a pixel
	float wide = max(size, least * px);
	far = least > 0.0 ? smoothstep(0.05, 0.115, px) : 0.0;
	left = mix(1.0, far_left * far_left, smoothstep(60.0, 700.0, length(mid.xyz)));
	VERTEX = mid.xyz + vec3(VERTEX.xy * wide, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float halo = pow(max(1.0 - length(p), 0.0), 2.2) * 0.6;
	float gem = smoothstep(1.0, 0.7, abs(p.x) * 1.7 + abs(p.y));
	ALBEDO = lit.rgb;
	ALPHA = mix(halo, max(gem, halo), far) * left;
}
