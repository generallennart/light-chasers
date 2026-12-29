shader_type spatial;
// The gas of a world's tail seen from inside it (QA 29 Dec: "black sky, as a
// place it is nothing yet"). A ball round whatever camera looks (each view has
// its own); per pixel the way to the tail's wall gives how much gas lies
// there, combed into strands that stream away from the world. Behind every
// ship, and dark enough that a red bracket stays the brightest thing.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 head;              // the world, in the scene
uniform vec3 axis;              // the way the tail points
uniform float len = 24000.0;
uniform float w0 = 1500.0;      // half its width at the world ...
uniform float w1 = 6000.0;      // ... and at the end
uniform vec3 tint = vec3(0.62, 0.82, 1.0);
uniform float energy = 0.26;
uniform float far = 30000.0;

varying vec3 v_way;
varying flat float v_k;

#include "tail_in.gdshaderinc"

void vertex() {
	vec3 cam = CAMERA_POSITION_WORLD;
	v_way = VERTEX;
	v_k = tail_in(cam, head, axis, len, w0, w1);
	POSITION = v_k <= 0.0 ? vec4(2.0, 2.0, 2.0, 1.0) : PROJECTION_MATRIX * VIEW_MATRIX * vec4(cam + VERTEX * far, 1.0);
}

float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// Value noise that closes round the tail after `wrap` cells of x.
float n2(vec2 p, float wrap) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	float x0 = mod(i.x, wrap);
	float x1 = mod(i.x + 1.0, wrap);
	return mix(mix(h2(vec2(x0, i.y)), h2(vec2(x1, i.y)), f.x), mix(h2(vec2(x0, i.y + 1.0)), h2(vec2(x1, i.y + 1.0)), f.x), f.y);
}

void fragment() {
	vec3 d = normalize(v_way);
	vec3 rel = CAMERA_POSITION_WORLD - head;
	float z = dot(rel, axis);
	float w = mix(w0, w1, clamp(z / len, 0.0, 1.0));
	vec3 e1 = normalize(cross(axis, abs(axis.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 e2 = cross(axis, e1);
	vec2 o = vec2(dot(rel, e1), dot(rel, e2)) / w;
	vec2 q = vec2(dot(d, e1), dot(d, e2));
	float dz = dot(d, axis);
	float a = max(dot(q, q), 1e-4);
	float b = dot(o, q);
	float t = (-b + sqrt(max(b * b - a * (dot(o, o) - 1.0), 0.0))) / a;   // to the wall, in widths
	t = min(t, 9.0);
	vec2 hit = o + q * t;
	float at = (z + dz * t * w) / w;
	float turn = atan(hit.y, hit.x) / TAU + 0.5;
	float fine = n2(vec2(turn * 48.0, at * 0.7 - TIME * 0.35), 48.0);
	float broad = n2(vec2(turn * 13.0, at * 0.35 - TIME * 0.16), 13.0);
	float strands = smoothstep(0.35, 0.95, fine * 0.5 + broad * 0.6);
	// More gas the longer one looks through it; brightest back to the world.
	float gas = clamp(0.42 + t * 0.16, 0.0, 1.0) * mix(1.0, 0.6, smoothstep(-0.6, 0.8, dz));
	float ends = 1.0 - smoothstep(6.0, 9.0, t) * 0.6;
	ALBEDO = tint * energy * v_k * gas * ends * (0.28 + 1.1 * strands);
}
