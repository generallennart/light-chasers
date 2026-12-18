// Ship window, seen from inside (rooms-alive item 3). A true view: the ray
// from the camera through the pane, in world space, so the stars turn as
// the ship turns and the nearest star glows on the side it really is.
// Cheap: one quad, no texture, no extra camera.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, fog_disabled;

uniform vec3 sun_dir = vec3(0.0, 0.3, -1.0);
uniform vec4 sun_col : source_color = vec4(1.0, 0.86, 0.62, 1.0);
uniform float sun_on = 0.0;
uniform vec4 deep : source_color = vec4(0.03, 0.05, 0.11, 1.0);
// r2: the strip in the wall cap must read in grey from the play camera:
// lit glass clearly lighter than the dark cap, inside a pale frame.
uniform float glass = 0.0;      // 0 = wall pane, 1 = wall-top strip
uniform vec4 frame_col : source_color = vec4(0.8, 0.82, 0.84, 1.0);
uniform vec2 frame_w = vec2(0.03, 0.12);   // frame width in UV (x, y)

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float stars(vec3 d, float cells) {
	vec3 a = abs(d);
	vec2 uv;
	float face;
	if (a.x >= a.y && a.x >= a.z) { uv = d.yz / a.x; face = sign(d.x); }
	else if (a.y >= a.z) { uv = d.xz / a.y; face = 2.0 * sign(d.y); }
	else { uv = d.xy / a.z; face = 3.0 * sign(d.z); }
	vec2 g = uv * cells;
	vec2 id = floor(g);
	vec2 f = fract(g) - 0.5;
	float h = hash(vec3(id, face));
	if (h < 0.93) return 0.0;
	vec2 off = vec2(hash(vec3(id, face + 7.0)), hash(vec3(id + 3.0, face))) - 0.5;
	float r = length(f - off * 0.6);
	return smoothstep(0.16, 0.0, r) * (h - 0.93) / 0.07;
}

void fragment() {
	vec3 d = normalize(wpos - CAMERA_POSITION_WORLD);
	vec3 col = deep.rgb + vec3(0.02, 0.025, 0.05) * (0.5 + 0.5 * d.y);
	col += vec3(0.9, 0.95, 1.0) * stars(d, 30.0) * 1.3;
	col += vec3(0.7, 0.8, 1.0) * stars(d.zxy, 60.0) * 0.7;
	float s = max(dot(d, normalize(sun_dir)), 0.0);
	col += sun_col.rgb * sun_on * (pow(s, 60.0) * 1.6 + pow(s, 6.0) * 0.18);
	// Inner shadow of the recess: darker toward the frame.
	vec2 e = min(UV, 1.0 - UV);
	col *= 0.55 + 0.45 * smoothstep(0.0, 0.18, min(e.x * 0.35, e.y));
	// Glass: a faint cool sheen along one edge, so the pane reads as glass
	// and not as a hole.
	col += vec3(0.25, 0.32, 0.4) * smoothstep(0.12, 0.0, abs(UV.y - 0.12)) * 0.35;
	// Glass you can find from above: a pale cool tint over the view (stars
	// still show through it); the sun's side is told by the floor light.
	col = mix(col, vec3(0.38, 0.47, 0.57), glass * 0.55);
	// Pale frame (both kinds): the window's outline in colour and grey.
	float fr = max(step(min(UV.x, 1.0 - UV.x), frame_w.x), step(min(UV.y, 1.0 - UV.y), frame_w.y));
	col = mix(col, frame_col.rgb, fr);
	// centre mullion (art-windows has one outside): dark, so pane and
	// floor patch read as one window
	col *= 1.0 - 0.8 * step(abs(UV.x - 0.5), 0.012);
	ALBEDO = col;
}
