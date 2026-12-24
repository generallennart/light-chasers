shader_type spatial;
// Where two stars' winds hit (scripts/galaxy/wind_pair.gd): a thin sheet of
// glowing gas bent round the smaller star. It is light, not a wall: a sheet
// seen edge-on is bright, seen flat it is faint. It fades out long before the
// mesh ends, so it is an open bowl and never a closed ring, from any side.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 core : source_color = vec3(0.86, 0.92, 1.0);
uniform vec3 edge : source_color = vec3(0.36, 0.5, 1.0);
uniform float hot_r = 1.2;       // the smaller star's heat band, in tip distances
uniform float strength = 1.0;
uniform sampler3D noise_tex : repeat_enable, filter_linear;

varying vec3 obj;
void vertex() { obj = VERTEX; }

void fragment() {
	float th = UV.x * 2.15;
	float r = length(obj);
	// Bright inside the heat band, then a long fall to nothing.
	float fall = exp(-pow(max(r / hot_r - 0.8, 0.0) * 2.4, 1.5)) * (1.0 - smoothstep(0.36, 0.74, UV.x));
	// Streaks: the wind sliding off along the bowl, slowly.
	vec2 rd = vec2(cos(UV.y * 6.2831853), sin(UV.y * 6.2831853));
	float s1 = texture(noise_tex, vec3(rd * 0.17, th * 0.07 - TIME * 0.0016)).r;
	float s2 = texture(noise_tex, vec3(rd * 0.43 + 0.3, th * 0.12 - TIME * 0.0028)).g;
	float streak = mix(1.0, 0.55 + 0.9 * smoothstep(0.35, 0.75, s1 * 0.6 + s2 * 0.4), smoothstep(0.1, 0.6, th));
	float nv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	// How much of the sheet the ray passes. Only the tip has a bright outline:
	// further round it would draw the ring of a bubble or a shield.
	float path = min(0.16 / max(nv, 0.05), mix(1.7, 0.2, smoothstep(0.55, 1.35, th)));
	// Looking along the axis the outline would close into a ring: let it go.
	vec3 ax = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	float along = smoothstep(0.55, 0.95, abs(dot(ax, normalize(VIEW))));
	path *= mix(1.0, smoothstep(0.0, 0.75, nv), along);
	float lum = fall * streak * path * strength;
	ALBEDO = mix(edge, core, clamp(lum * 1.1, 0.0, 1.0)) * lum;
}
