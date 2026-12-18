shader_type spatial;
// Rubble spiralling into a black hole (art thread, vision: "debris
// spiralling in" on the approach clip). Each MultiMesh instance is one lump;
// its whole orbit is computed here from INSTANCE_CUSTOM (start, phase,
// height, size), so the swarm costs one draw call and no script time.
// Instances live in the hole quad's local space: +Y = spin axis, XZ = disc.
// Lumps fall from the disc's edge to its inner edge in Kepler orbits (inner
// ones whip round), stretch along their path as tides take them, heat to a
// glow and vanish at the inner edge; then a new one starts outside.
render_mode unshaded, cull_back, shadows_disabled, fog_disabled;

uniform float r_in = 0.1;      // inner edge (local units)
uniform float r_out = 0.8;     // outer edge (local units)
uniform float spin_k = 1.5;    // angular speed at r_in (rad/s)
uniform float rate = 0.02;     // falls per second (1/rate = seconds to fall)
uniform vec3 hot = vec3(1.0, 0.55, 0.2);

varying float v_heat;

void vertex() {
	vec4 cu = INSTANCE_CUSTOM;
	float life = fract(TIME * rate + cu.x);
	float R = mix(r_out, r_in, life);
	// Angle = integral of w(R) dt with w = spin_k (r_in/R)^1.5 along the fall.
	float span = max(r_out - r_in, 1e-4);
	float ang = cu.y * 6.2831853 + (spin_k / rate) * 2.0 * pow(r_in, 1.5) / span * (inversesqrt(R) - inversesqrt(r_out));
	vec3 pos = vec3(cos(ang) * R, cu.z * R, sin(ang) * R);
	vec3 tang = normalize(vec3(-sin(ang), 0.0, cos(ang)));
	float grow = smoothstep(0.0, 0.08, life) * (1.0 - smoothstep(0.86, 1.0, life));
	// Never a giant lump across the lens: shrink away near the camera.
	vec3 wpos = (MODEL_MATRIX * vec4(pos, 1.0)).xyz;
	grow *= smoothstep(250.0, 1400.0, distance(wpos, CAMERA_POSITION_WORLD));
	vec3 v = VERTEX * cu.w * grow;
	// Tidal stretch along the orbit, thinning across it.
	float st = 1.0 + 1.6 * life * life;
	v = v + tang * dot(v, tang) * (st - 1.0);
	v *= mix(1.0, 0.55, life * life);
	VERTEX = v + pos;
	v_heat = smoothstep(0.45, 1.0, life);
}

void fragment() {
	float rim = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 2.0);
	vec3 rock = vec3(0.05, 0.04, 0.035) + hot * 0.16 * rim;
	// Heats from the rim inward as it nears the inner edge.
	float h = v_heat * v_heat;
	ALBEDO = mix(rock, hot * (0.5 + 1.2 * rim), h * (0.35 + 0.65 * rim));
}
