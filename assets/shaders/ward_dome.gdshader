shader_type spatial;
// A dome keeps them out: the bomb ward catching a bomb. Short lines light up
// on a dome over the hull, spreading from the spot the bomb met.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(0.7, 0.9, 1.0);
uniform float t = 0.0;           // 0 .. 1 over its life
varying vec3 at;

void vertex() { at = normalize(VERTEX); }

void fragment() {
	float down = acos(clamp(at.y, -1.0, 1.0));         // angle from the spot, 0 = the spot
	float round_it = atan(at.z, at.x) / 6.2831853 + 0.5;
	float ring = down * 5.5;
	float row = floor(ring);
	float count = max(4.0, floor(row * 4.0));
	float dash = abs(fract(round_it * count + row * 0.37) * 2.0 - 1.0);
	vec2 soft = vec2(fwidth(ring), fwidth(down) * count);
	float line = smoothstep(0.1 + soft.x, 0.1, abs(fract(ring) - 0.5)) * smoothstep(0.62, 0.55, dash);
	float front = min(t / 0.35, 1.0) * 1.5;
	float lit = smoothstep(front, front - 0.25, down) * mix(1.0, 0.45, smoothstep(0.0, 1.4, down));
	float fade = 1.0 - smoothstep(0.45, 1.0, t);
	ALBEDO = tint * (line * 1.5 + 0.10) * lit * fade * smoothstep(1.55, 1.3, down);
}
