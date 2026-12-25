shader_type spatial;
// Asteroid belt up close (vision r5/r6): lit gravel (<= 2.5 m) round the camera, in a
// box that wraps with it, kept only where the belt is (same profile and
// clumps as belt_band), so beside or inside the band you see stones of every
// size drift past. Visual only, like the far specks (the belt is scenery and
// mining ground; the mining pockets' rocks are the galaxy's real ones).
render_mode world_vertex_coords, cull_back;
#include "res://assets/shaders/starlight.gdshaderinc"

uniform vec3 centre;              // star (belt centre), world
uniform float inner = 20000.0;
uniform float outer = 30000.0;
uniform float box = 4000.0;       // wrap box edge, m
uniform float seed = 0.0;
uniform vec3 tint : source_color = vec3(0.62, 0.56, 0.5);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	vec3 cam = INV_VIEW_MATRIX[3].xyz;
	vec3 ip = MODEL_MATRIX[3].xyz;
	vec3 wp = cam + mod(ip - cam + box * 0.5, vec3(box)) - box * 0.5;
	vec3 rel = wp - centre;
	float w = outer - inner;
	float u = (length(rel.xz) - inner) / w;
	vec2 q = rel.xz / w + vec2(seed * 7.0, seed * 3.0);
	float prof = smoothstep(0.0, 0.25, u) * (1.0 - smoothstep(0.7, 1.0, u));
	float thick = 1.0 - smoothstep(w * 0.03, w * 0.07, abs(rel.y));
	float clumps = smoothstep(0.3, 0.75, vnoise(q * 1.4) * 0.7 + vnoise(q * 5.0) * 0.3);
	float keep = prof * thick * mix(0.25, 1.0, clumps);
	float pick = hash(ip.xz * 0.013 + ip.y * 0.007);
	// Shrink in (not pop) at the box edge and where the belt thins.
	float edge = 1.0 - smoothstep(box * 0.32, box * 0.48, length(wp - cam));
	float s = step(pick, keep) * edge * smoothstep(0.0, 0.25, keep - pick + 0.25);
	VERTEX = wp + (VERTEX - ip) * s;
}

void fragment() {
	// Dim, soft gravel: reads as grit drifting past, never as a solid rock.
	ALBEDO = COLOR.rgb * tint * 0.6;
	ROUGHNESS = 1.0;
}

void light() {
	vec3 gloss;
	DIFFUSE_LIGHT += starlit(NORMAL, LIGHT, VIEW, ATTENUATION, LIGHT_COLOR, SPECULAR_AMOUNT, LIGHT_IS_DIRECTIONAL, gloss);
	SPECULAR_LIGHT += gloss;
}
