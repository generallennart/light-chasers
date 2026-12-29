shader_type spatial;
// The thin pale ring that opens round a ship as it comes out of a jump, or where
// it left (art, JumpSpinup). Lies flat on a quad of the ring's full size. It is
// mixed over the picture, not added: calm before a bright world too. Fog holds
// for it, so a cloud hides it as it hides the ship.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
global uniform float lc_px;   // drawn pixels in one layout pixel (Quality.view_px)

uniform float grow = 0.0;     // 0 at the hull .. 1 as wide as the quad
uniform float strength = 1.0;
uniform float far = 0.0;      // 1 = looked at from more than 150 m: stronger, it is a sign there
uniform vec3 tint = vec3(0.86, 0.9, 1.0);

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r = length(c);
	float at = mix(0.25, 0.94, grow);
	// Never thinner than a pixel, or it breaks up into dots.
	float w = max(0.008, fwidth(r) * mix(1.2, 2.2, far) * max(lc_px, 1.0));
	float line = 1.0 - smoothstep(0.0, w, abs(r - at));
	float veil = smoothstep(at - 0.22, at, r) * step(r, at) * 0.05;
	ALBEDO = tint;
	ALPHA = clamp((line * mix(0.4, 0.95, far) + veil * (1.0 + 3.0 * far)) * strength, 0.0, 1.0);
}
