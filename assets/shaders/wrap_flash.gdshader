shader_type canvas_item;
// Throat passage flash (art thread): light bursts from the middle of the
// screen in streaks, whites out briefly and clears. No ring: brightness
// falls off smoothly from the centre. Never a full white-out: the world
// stays faintly visible through the peak.
uniform vec3 tint = vec3(1.0, 0.9, 0.65);
uniform float t = 0.0;   // 0 .. 1 over the flash

float h(float x) { return fract(sin(x * 91.7) * 43758.5453); }

void fragment() {
	vec2 c = (UV - 0.5) * vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	float r = length(c);
	float a = atan(c.y, c.x) / 6.2831853 + 0.5;
	float k = floor(a * 90.0);
	float streak = smoothstep(0.4, 1.0, h(k)) * (0.5 + 0.5 * h(k + 7.0));
	float rise = smoothstep(0.0, 0.18, t);
	float fall = 1.0 - smoothstep(0.25, 1.0, t);
	float reach = mix(0.15, 1.4, rise);
	float rays = streak * smoothstep(reach, 0.0, r) * 1.2;
	float wash = exp(-r * mix(6.0, 1.2, rise)) * 1.5;
	float lum = (rays + wash) * rise * fall;
	COLOR = vec4(tint * min(lum, 1.3), clamp(lum, 0.0, 0.72));
}
