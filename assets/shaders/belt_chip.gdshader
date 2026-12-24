// Far belt debris as small rock chips: one GL point each, irregular faceted
// outline (never a square), lit on one side, warm belt colour a step lighter
// than the band. COLOR.a = per-chip seed (size, shape, shade).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec3 tint = vec3(0.86, 0.76, 0.62);
uniform float px = 4.0;

varying float seed;

float h1(float x) { return fract(sin(x * 91.17 + 7.31) * 43758.5453); }

void vertex() {
	seed = COLOR.a;
	POINT_SIZE = px * lc_px * mix(0.55, 1.6, h1(seed * 13.0) * h1(seed * 13.0 + 1.0) * 1.6);
}

void fragment() {
	vec2 p = POINT_COORD * 2.0 - 1.0;
	float a = atan(p.y, p.x) / 6.2831853 + 0.5;
	float sides = 5.0 + floor(h1(seed * 3.0) * 3.0);
	float k = floor(a * sides);
	float f = fract(a * sides);
	// corner radii of this facet: irregular polygon outline
	float r0 = mix(0.55, 0.98, h1(seed * 17.0 + k));
	float r1 = mix(0.55, 0.98, h1(seed * 17.0 + mod(k + 1.0, sides)));
	// stretch: chips are longer than wide
	float rr = length(p * vec2(1.0, mix(1.0, 1.6, h1(seed * 5.0))));
	if (rr > mix(r0, r1, f)) discard;
	// lit from one side, dark facet opposite: reads as a lump, not a dot
	vec2 L = normalize(vec2(cos(seed * 40.0), sin(seed * 40.0)));
	float lit = 0.62 + 0.38 * dot(normalize(p + 1e-4), L) * smoothstep(0.0, 0.5, rr);
	float shade = mix(0.78, 1.0, h1(seed * 29.0)) * mix(0.85, 1.0, h1(seed * 2.0 + k));
	ALBEDO = tint * lit * shade;
}
