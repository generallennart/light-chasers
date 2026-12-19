shader_type spatial;
// Protoplanetary rock ring (vision): its faces drawn as a wall of packed rock,
// standing to the ring's half height, open only at the openings (arcs). Two
// faces (inner, outer cylinders) and end caps at each opening, all opaque
// (depth-tested: ships in front stay in front), lit by the star at the centre.
// Rock = packed boulders at three sizes (cells: domes + dark cracks), the small
// ones fading out with distance so the wall never shimmers; top and opening
// edges ragged. Lightness held low (vision: marks keep 3:1 against it).
render_mode unshaded, cull_disabled, depth_draw_opaque, fog_disabled;

uniform float inner = 20000.0;
uniform float outer = 30000.0;
uniform float half_h = 20000.0;
uniform float seed = 0.0;
uniform float cap = 0.0;          // 1 = end cap at an opening (lies in a radial plane)
uniform float face = 0.0;         // walls: 0 inner face (lit side), 1 outer face (star behind)
uniform int arc_n = 0;
uniform vec4 arc_data[8];         // start angle, length (rad)
uniform vec3 tint : source_color = vec3(0.5, 0.46, 0.41);
uniform int octaves = 3;

varying vec3 lp;
varying vec3 wpos;

void vertex() {
	lp = VERTEX;
	if (cap < 0.5) {
		// cylinder mesh is unit radius: place on its face
		float r = mix(inner, outer, face);
		lp = vec3(VERTEX.x * r, VERTEX.y * half_h, VERTEX.z * r);
		VERTEX = lp;
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

vec2 h2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p + seed) * 43758.5453);
}

// Packed boulders: xy = offset from the rock's middle (cell units), z = distance,
// w = crack (1 in the gap between two rocks), plus the rock's id hash.
vec4 cells(vec2 p, out float id) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	vec2 off = vec2(0.0);
	id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = h2(i + g) * 0.85 + 0.075;
			vec2 v = f - (g + o);
			float d = length(v);
			if (d < d1) { d2 = d1; d1 = d; off = v; id = fract(o.x * 7.31 + o.y * 3.17); } else if (d < d2) { d2 = d; }
		}
	}
	return vec4(off, d1, 1.0 - smoothstep(0.015, 0.1, d2 - d1));
}

float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	float a = h2(i).x, b = h2(i + vec2(1, 0)).x, c = h2(i + vec2(0, 1)).x, d = h2(i + vec2(1, 1)).x;
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	float ang = atan(lp.z, lp.x);
	float rho = length(lp.xz);
	// Surface coordinates in metres: along the face and up it.
	vec2 uv = cap > 0.5 ? vec2(rho, lp.y) : vec2(ang * rho, lp.y);
	// Openings: the wall is only on the arcs (ragged ends reach a little past).
	if (cap < 0.5 && arc_n > 0) {
		float a = mod(ang, 6.2831853);
		float on = 0.0;
		float rag = (vn(vec2(lp.y / 900.0, seed * 3.0)) - 0.2) * 700.0 / rho;
		for (int k = 0; k < 8; k++) {
			if (k >= arc_n) break;
			float into = mod(a - arc_data[k].x + rag, 6.2831853);
			if (into <= arc_data[k].y + 2.0 * rag) on = 1.0;
		}
		if (on < 0.5) discard;
	}
	// Ragged top and bottom: the ring does not end in a ruler line.
	float top = half_h * (0.86 + 0.14 * vn(vec2(uv.x / 2600.0, seed)));
	if (abs(lp.y) > top) discard;
	float px = length(fwidth(uv));
	// Rubble relief: rocks at 3 sizes (40, 150, 600 m) as domes, each with its
	// own tone; the gaps between them are dark voids. Normals from the domes
	// (no extra taps), lit from a slant so the rock has relief, not tiles.
	vec3 n = vec3(0.0, 0.0, 1.0);
	float alb = 1.0;
	float voids = 0.0;
	float sizes[3] = float[](600.0, 150.0, 40.0);
	float wts[3] = float[](0.55, 0.75, 1.0);
	// Patches: here big blocks stand out of the rubble, there it is all gravel
	// (a uniform honeycomb read as reptile skin).
	float patch = smoothstep(0.3, 0.7, vn(uv / 2400.0 + 9.0));
	float wsz[3] = float[](patch, 0.35 + 0.65 * (1.0 - patch), 1.0);
	for (int o = 0; o < 3; o++) {
		if (o >= octaves) break;
		float sz = sizes[o];
		float fade = (1.0 - smoothstep(sz * 0.08, sz * 0.3, px)) * wsz[o];   // gone before it shimmers
		if (fade <= 0.0) continue;
		float id;
		vec2 q = uv / sz + vec2(float(o) * 17.3, float(o) * 5.1);
		q.x += (vn(q * 0.5) - 0.5) * 0.6;   // rocks not in rows
		vec4 c = cells(q, id);
		float r = clamp(c.z / 0.62, 0.0, 1.0);
		vec2 slope = c.xy / 0.62 * (0.7 + 0.6 * id);      // lumpier rocks tilt more
		n.xy += slope * wts[o] * fade * 1.4;
		alb *= mix(1.0, 0.72 + 0.5 * id, fade * 0.8);
		voids = max(voids, max(c.w, smoothstep(0.75, 1.0, r) * 0.7) * fade * wts[o]);
	}
	// Big swells (km): the wall bulges and sags.
	vec2 bq = uv / 5200.0;
	float b0 = vn(bq), bx = vn(bq + vec2(0.07, 0.0)), by = vn(bq + vec2(0.0, 0.07));
	n.xy += vec2(b0 - bx, b0 - by) * 9.0;
	n = normalize(n);
	// Light: the inner face looks at the star, lit from a slant (low, from one
	// side); the outer face only gets light scattered by the disc's dust.
	vec3 L = normalize(vec3(0.55, 0.45, 0.7));
	float dif = max(dot(n, L), 0.0);
	float lit = cap > 0.5 ? 0.58 : mix(0.72, 0.5, face);   // lit face held for 3:1 of amber marks
	float shade = (0.14 + 0.72 * dif) * lit * alb * (1.0 - 0.82 * voids);
	// Near the top and bottom the rock thins into darker rubble.
	shade *= mix(0.55, 1.0, smoothstep(top, top * 0.8, abs(lp.y)));
	vec3 col = tint * shade;
	// Dust between you and far rock: the wall fades into the disc's haze with
	// distance, which gives it its size.
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	col = mix(col, tint * vec3(0.36, 0.33, 0.31) * lit, smoothstep(4000.0, 70000.0, dist) * 0.8);
	ALBEDO = col;
}
