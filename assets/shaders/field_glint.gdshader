shader_type spatial;
// Meteor field glints (art, galaxy's lobed fields): sunlit grit and small
// stones as steady specks, at least min_px across on any camera, so the
// field's ragged lobes read as a PLACE from far away. Steady: no twinkle
// (G: nothing jittery). MultiMesh of quads; instance scale = world size.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform vec3 tint = vec3(1.0, 0.86, 0.68);
uniform float energy = 2.6;
uniform float min_px = 3.2;
uniform float near_fade = 60.0;   // m: specks fade out up close (real rocks take over)
// Far read (space-big, vision: "a tan body, never a bare white burst"):
// beyond a few field radii the specks shrink below the floor and dim, so the
// dust body carries the field and the specks only sparkle inside it.
uniform float field_r = 3000.0;
varying float k;

void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	vec4 c = MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	float px = 2.0 * max(-c.z, 0.1) / (abs(PROJECTION_MATRIX[1][1]) * (VIEWPORT_SIZE.y / lc_px));
	float far = smoothstep(field_r * 2.5, field_r * 7.0, -c.z);
	float w = max(s, mix(min_px, 1.4, far) * px);
	// Spread wider than its true size = dimmer, so far grit stays faint.
	k = clamp(s / w, 0.6, 1.0) * smoothstep(near_fade * 0.3, near_fade, -c.z) * mix(1.0, 0.25, far);
	c.xy += VERTEX.xy * w;
	POSITION = PROJECTION_MATRIX * c;
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float a = smoothstep(1.0, 0.0, r);
	ALBEDO = tint * energy * a * a * k;
}
