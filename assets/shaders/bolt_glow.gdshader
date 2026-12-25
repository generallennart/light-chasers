shader_type spatial;
// Laser bolt glow: additive, soft edges (bright along the axis, fading to
// nothing at the silhouette) and soft ends (vertex colour alpha), so a bolt
// reads as a streak of light, not a solid tube. Compatibility-safe.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)
global uniform float lc_calm; // 1 when frames come slowly (ArtFx.pace)

uniform vec4 color : source_color = vec4(1.0, 0.3, 0.2, 1.0);
uniform float energy = 1.5;
uniform float falloff = 1.6;
// Far away a true-size bolt is under a pixel: widen it to at least min_px
// pixels across (radius = the mesh's own radius in metres; 0 = off).
uniform float radius = 0.0;
uniform float min_px = 0.0;
varying float thin;
varying float calm;

// Width is sized to read at 300 m; up close (gun POV) that is a wall of
// light, so the glow narrows toward its core within ~25 m of the lens.
void vertex() {
	vec4 vv = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float k = clamp(-vv.z / 40.0, 0.22, 1.0);
	thin = 1.0;
	if (radius > 0.0 && min_px > 0.0) {
		float px = 2.0 * max(-vv.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
		float w = max(1.0, min_px * 0.5 * px / radius);
		k *= w;
		thin = 1.0 / w;   // the widened bolt is dimmer, the same light spread wider
	}
	// On a slow computer a near streak jumps a long way from frame to frame:
	// it is narrower and dimmer there.
	calm = lc_calm * (1.0 - smoothstep(120.0, 250.0, -vv.z));
	VERTEX.xz *= k * (1.0 - 0.3 * calm);
}

void fragment() {
	float f = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	// Fades within ~30 m of the lens (a bolt passing right by the target
	// window's camera filled it with a white plank) (gun POV: a bolt leaving your own barrel is a streak, not a wall of light).
	ALBEDO = color.rgb * energy * pow(f, falloff) * COLOR.a * smoothstep(3.0, 32.0, -VERTEX.z) * mix(1.0, thin, 0.6)
		* (1.0 - 0.7 * calm);
}
