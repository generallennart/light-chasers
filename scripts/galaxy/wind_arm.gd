class_name WindArm
extends RefCounted
## STAND-IN by the art thread until variety's branch wind-arm lands with the
## rule. Same names and numbers; variety's file replaces this one.

const STEP := 40000.0


static func arm_params(s: Dictionary, t: float) -> Dictionary:
	var bp: Vector3 = GalaxyGen.binary_pos(s, t)[1]
	var holes: Array = []
	for k in s.get("jumps", {}):
		var j: Vector3 = s.jumps[k]
		holes.append(Vector4(j.x, j.z, 8000.0, 0.0))
	return {"r0": 38000.0, "r1": 138000.0, "step": STEP, "w0": 2200.0, "w1": 8000.0,
		"half_h": GalaxyGen.radius_of(s) * 0.1, "a2": atan2(bp.z, bp.x), "holes": holes}


static func arm_at(s: Dictionary, local: Vector3, t: float) -> float:
	var p := arm_params(s, t)
	if absf(local.y) > float(p.half_h):
		return 0.0
	var rho := Vector2(local.x, local.z).length()
	var u := (rho - float(p.r0)) / float(p.step) - (float(p.a2) - atan2(local.z, local.x)) / TAU
	var d := (u - maxf(roundf(u), 0.0)) * float(p.step)
	var rc := rho - d
	if rc < float(p.r0) or rc > float(p.r1):
		return 0.0
	var w := lerpf(float(p.w0), float(p.w1), (rc - float(p.r0)) / (float(p.r1) - float(p.r0)))
	var k := 1.0 - smoothstep(0.8 * w, w, absf(d))
	for h in p.holes:
		k *= smoothstep(h.z, h.z * 1.3, Vector2(local.x - h.x, local.z - h.y).length())
	return k
