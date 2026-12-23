shader_type spatial;
// A dome keeps them out: the bomb ward catching a bomb. Short lines light up
// on a dome over the hull, spreading from the spot the bomb met.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(0.7, 0.9, 1.0);
uniform float t = 0.0;           // 0 .. 1 over its life
uniform float min_px = 24.0;     // least radius at 720 lines: the shooter must see it work
varying vec3 at;

void vertex() {
	at = normalize(VERTEX);
	// A share of the view, not of its pixels (as shot_solid does).
	float d = length((VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz);
	float reach = length(MODEL_MATRIX[0].xyz);
	VERTEX *= max(1.0, min_px / 360.0 * d / abs(PROJECTION_MATRIX[1][1]) / reach);
}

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
	// Too small for its lines: a plain bright cap with a hard rim instead.
	float tiny = smoothstep(0.12, 0.4, fwidth(ring));
	float cap = 0.16 + 1.5 * smoothstep(0.95, 1.2, down);
	ALBEDO = tint * mix(line * 1.5 + 0.10, cap, tiny) * lit * fade * smoothstep(1.55, 1.3, down);
}
