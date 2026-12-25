shader_type spatial;
// Weak gravitational lensing round a massive body (art thread, G: "make
// sure space warps a bit too"): a camera-facing quad that shows the
// background as a point-mass lens would, source = image * (1 - rE^2/b^2).
// The body itself (opaque, drawn before) covers the middle.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float einstein = 0.3;   // Einstein radius as a fraction of the quad radius
uniform float body = 0.2;       // the body's radius, same units
uniform float core = 0.0;       // > 0: spread-out mass (dark matter), a glass with no black middle: size of its soft heart

varying vec3 v_centre;
varying float v_size;
void vertex() {
	float s = length(MODEL_MATRIX[0].xyz);
	v_size = s;
	v_centre = MODEL_MATRIX[3].xyz;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float b = length(c);
	// Seen from close, a sphere's limb lies OUTSIDE its radius on this
	// centre-plane quad (tan(asin(r/D)) > r/D): use the apparent limb, or the
	// bend grabs the star's own edge and draws a second, offset limb
	// (vision, space-scale approach clip). Fade the bend out up close.
	float dcam = distance(INV_VIEW_MATRIX[3].xyz, v_centre) / v_size;
	float limb = body * dcam / sqrt(max(dcam * dcam - body * body, 1e-4));
	float far_k = smoothstep(body * 1.8, body * 4.0, dcam);
	if (b > 1.0 || (core <= 0.0 && b < limb * 0.98) || dcam < body * 1.05) discard;
	vec4 cc = PROJECTION_MATRIX * VIEW_MATRIX * vec4(v_centre, 1.0);
	vec2 cuv = cc.xy / cc.w * 0.5 + 0.5;
	float k = 1.0 - einstein * einstein / max(b * b + core * core, 1e-4);
	// Fade the bend to nothing at the quad's edge so no seam shows.
	// Start the bend a little off the limb, so the body itself is never
	// sampled and smeared, and fade it to nothing at the quad's edge.
	k = mix(1.0, k, (core > 0.0 ? 1.0 : smoothstep(limb * 1.12, limb * 1.5, b)) * (1.0 - smoothstep(0.55, 1.0, b)) * far_k);
	vec2 suv = cuv + (SCREEN_UV - cuv) * k;
	if (core > 0.0) {
		// Only what lies behind the glass is bent: your own ship in front of it
		// must not show up in it a second time.
		float z = textureLod(depth_tex, clamp(suv, vec2(0.001), vec2(0.999)), 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec4 at = INV_PROJECTION_MATRIX * vec4(suv * 2.0 - 1.0, z * 2.0 - 1.0, 1.0);
#else
		vec4 at = INV_PROJECTION_MATRIX * vec4(suv * 2.0 - 1.0, z, 1.0);
#endif
		if (-at.z / at.w < dcam * v_size * 0.5) suv = SCREEN_UV;
	}
	vec3 col = textureLod(screen_tex, clamp(suv, vec2(0.001), vec2(0.999)), 0.0).rgb;
	// The screen copy reads back with crushed darks (see black_hole.gdshader lift()).
	col += 0.03 * (1.0 - smoothstep(0.0, 0.16, col));
	if (core > 0.0) {   // the rim of the glass: a thin line of gathered light
		float r0 = sqrt(max(einstein * einstein - core * core, 0.0));
		col += vec3(0.55, 0.6, 1.0) * (0.75 * exp(-pow((b - r0) / 0.014, 2.0)) + 0.24 * exp(-pow((b - einstein) / 0.05, 2.0)));
	}
	ALBEDO = col;
	ALPHA = (1.0 - smoothstep(0.5, 0.95, b)) * far_k;
}
