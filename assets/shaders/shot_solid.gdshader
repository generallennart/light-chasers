shader_type spatial;
// Slow shots you can still shoot down, and the ion pulse (art thread): a dark
// solid body with glowing hoops in the shooter's colour. The whole shape grows
// when far away, so its outline stays readable at 300 m.
// Vertex colour: r = how much it glows, g = how white-hot the glow is.
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.3, 0.2, 1.0);
uniform float energy = 1.5;
uniform float reach = 1.0;       // the shape's own radius, metres
uniform float min_px = 12.0;     // smallest width on a screen 720 pixels high
uniform float spin = 0.0;        // turns per second round the flight line
uniform float tumble = 0.0;      // turns per second end over end

void vertex() {
	float a = TIME * spin * 6.2831853;
	mat2 turn = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
	VERTEX.xz = turn * VERTEX.xz;
	NORMAL.xz = turn * NORMAL.xz;
	float b = TIME * tumble * 6.2831853;
	mat2 roll = mat2(vec2(cos(b), sin(b)), vec2(-sin(b), cos(b)));
	VERTEX.xy = roll * VERTEX.xy;
	NORMAL.xy = roll * NORMAL.xy;
	float d = max(-(MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).z, 0.1);
	// A share of the view, not of its pixels: the same at any render scale.
	VERTEX *= max(1.0, min_px / 720.0 * d / abs(PROJECTION_MATRIX[1][1]) / reach);
}

void fragment() {
	// Near the lens it thins out like the other shots, never filling the view.
	if (-VERTEX.z < 7.0 && fract(dot(floor(FRAGCOORD.xy), vec2(0.5, 0.25))) > (-VERTEX.z - 1.5) / 5.5) discard;
	vec3 n = normalize(NORMAL);
	float face = clamp(dot(n, normalize(VIEW)), 0.0, 1.0);
	float lit = clamp(dot(n, normalize(vec3(-0.4, 0.8, 0.45))), 0.0, 1.0);
	vec3 body = vec3(0.10, 0.11, 0.13) * (0.5 + 2.2 * lit) + color.rgb * 0.35 * pow(1.0 - face, 2.5);
	vec3 glow = mix(color.rgb, vec3(1.0), COLOR.g * pow(face, 3.0) * 0.45) * energy;
	ALBEDO = mix(body, glow, COLOR.r);
}
