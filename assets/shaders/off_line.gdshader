shader_type spatial;
// The thin cold line round a part that was switched off from outside. Every
// face of the part's box carries the same clock: the line starts whole and
// runs down with the time left. Steady, never blinking. A hacked part has the
// same line in dashes that crawl along the edges.
render_mode unshaded, cull_back, shadows_disabled, fog_disabled;

uniform vec3 tint = vec3(0.90, 0.93, 0.97);
varying float left;              // 0 .. 1 of the time that is left
varying float hacked;

void vertex() { left = INSTANCE_CUSTOM.x; hacked = INSTANCE_CUSTOM.y; }

void fragment() {
	vec2 c = abs(UV2 * 2.0 - 1.0);
	vec2 px = fwidth(UV2) * 2.0;
	vec2 w = max(vec2(0.035), px * 1.2);
	if (left <= 0.0 || (c.x < 1.0 - w.x && c.y < 1.0 - w.y)) discard;
	vec2 p = UV2 * 2.0 - 1.0;
	float round_trip = atan(p.x, -p.y) / 6.2831853 + 0.5;
	if (round_trip > left) discard;
	if (hacked > 0.5) {
		// Metres of edge, all the way round the face: 0..8.
		float edge = c.x > c.y ? (p.x > 0.0 ? 1.0 + p.y : 5.0 - p.y) : (p.y > 0.0 ? 3.0 - p.x : 7.0 + p.x);
		if (fract(edge * 0.75 - TIME * 0.5) > 0.55) discard;
	}
	// Far away the line would fill the part and make it the brightest thing on
	// the ship: it dims, so the part still reads as dark.
	ALBEDO = tint * mix(0.22, 0.95, smoothstep(4.0, 11.0, 2.0 / max(px.x, px.y)));
}
