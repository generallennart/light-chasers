// A calm shield (vision 28 Dec): a curved shell, not a flat disc. Nearly clear
// where you look straight through it, brighter toward its outline, with a soft
// line where the cap ends. clarity_fx._update_arcs sets fill + flash; star heat
// is a next_pass on top (shield_heat.gdshader).
// MIX blend: a pale line with a dark one just inside it stays found in grey
// on black space and in front of a bright world, where added light vanishes.
// Fogged like the hull: a dark nebula must hide it.
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform float fill = 1.0;      // arc hp / arc max
uniform float flash = 0.0;     // 1 just hit .. 0
uniform float half_ang = 1.0;  // cap half angle (rad)

const vec3 PALE = vec3(0.74, 0.72, 1.0);
const vec3 DARK = vec3(0.05, 0.05, 0.14);

varying vec3 v_d;

void vertex() {
	v_d = normalize(VERTEX);   // +Z is the facing, the generator the centre
}

void fragment() {
	// 0 looking straight through .. 1 along the shell
	float edge = 1.0 - abs(dot(normalize(NORMAL), VIEW));
	float th = acos(clamp(v_d.z, -1.0, 1.0)) / max(half_ang, 0.01);   // 0 facing .. 1 rim
	float px = max(fwidth(th), 1e-4);
	// The line where the cap ends: at least about one pixel wide, far away too.
	// Capped: seen from the side it must not fill the whole cap.
	float w = clamp(px * 1.2, 0.035, 0.12);
	float line = 1.0 - smoothstep(0.0, w, abs(1.0 - w - th));
	float inner = 1.0 - smoothstep(0.0, w * 1.3, abs(1.0 - w * 2.9 - th));
	float turn = pow(edge, 3.0);
	// The shell thickens softly toward its end; far away the line alone does it.
	float bowl = pow(min(th, 1.0), 5.0) * (1.0 - smoothstep(0.02, 0.06, px));
	float hold = mix(0.45, 1.0, fill);     // a weak shield is fainter, never gone
	float pale = (0.004 + 0.07 * turn + 0.024 * bowl + mix(0.25, 0.17, smoothstep(0.045, 0.08, px)) * line) * hold + 0.05 * flash;
	// The dark side costs nothing on black space and carries the outline in front of a bright world.
	float dark = (0.42 * inner + 0.05 * bowl + 0.16 * turn) * hold * (1.0 - line);
	ALPHA = clamp(pale + dark, 0.0, 0.6);
	ALBEDO = mix(PALE, DARK, dark / max(pale + dark, 1e-4));
}
