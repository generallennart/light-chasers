// How far inside a world's tail a point is: 0 outside .. 1 well within
// (the same cone as Gen.comet_tail_r).
float tail_in(vec3 at_p, vec3 from_p, vec3 way, float long_m, float r0, float r1) {
	vec3 off_p = at_p - from_p;
	float along = dot(off_p, way);
	float wide = mix(r0, r1, clamp(along / long_m, 0.0, 1.0));
	float share = length(off_p - way * along) / wide;
	return (1.0 - smoothstep(0.75, 1.0, share)) * smoothstep(0.0, 0.04, along / long_m) * (1.0 - smoothstep(0.88, 1.0, along / long_m));
}
