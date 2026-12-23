shader_type spatial;
render_mode cull_disabled;
// The Crystal's wall (CrystalWall): every spike keeps its thickness and only
// changes how far along itself it reaches. CUSTOM0 = foot of the spike,
// CUSTOM1 = the way from foot to tip, UV.x = place along it (0..1),
// UV.y = its own number (0..1).
uniform float up : hint_range(0.0, 1.0) = 0.0;     // out of the frame
uniform float wear : hint_range(0.0, 1.0) = 0.0;   // last seconds: 1 = all broken off
uniform vec3 pale : source_color = vec3(0.8, 0.94, 1.0);
uniform vec3 team : source_color = vec3(0.4, 0.6, 1.0);
varying float along;
varying float id;
varying float broken;

void vertex() {
	vec3 foot = CUSTOM0.xyz;
	vec3 way = CUSTOM1.xyz;
	float grow = clamp(up * 1.35 - UV.y * 0.35, 0.0, 1.0);
	// Pieces snap off, they do not melt: three breaks per spike, each its own time.
	float w = floor(clamp(wear * 1.5 - fract(UV.y * 7.3) * 0.5, 0.0, 1.0) * 3.0 + 0.001) / 3.0;
	float keep = 1.0 - 0.55 * w;
	float reach = min(UV.x, keep) * grow;
	VERTEX = mix(foot, VERTEX - way * UV.x, smoothstep(0.0, 0.25, grow)) * 1.0;
	VERTEX += way * reach;
	along = UV.x * 1.0;
	id = UV.y;
	broken = step(keep, UV.x) * step(0.01, w);
}

void fragment() {
	vec3 col = mix(pale * 0.62, pale, smoothstep(0.0, 0.9, along));
	// The foot says whose Crystal it was, the tip stays pale.
	col = mix(col, team, mix(0.85, 0.12, smoothstep(0.05, 0.75, along)));
	col *= 0.86 + 0.14 * fract(id * 5.7);
	ALBEDO = mix(col, vec3(1.0), broken * 0.35);
	ROUGHNESS = 0.25;
	SPECULAR = 0.6;
	EMISSION = col * 0.16;
}
