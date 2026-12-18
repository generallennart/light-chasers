class_name StormShape
## Meteor fields are lobed like clouds (G v0.15: "too perfectly spherical"):
## one CloudShape for the rocks drawn (Galaxy._storm_node, WorldArt
## .meteor_field) and the bombardment (Galaxy._step_storm / storm_at). The
## swarm turns slowly (spin rad/s on the match clock), and the shape with it.


static func shape(f: Dictionary) -> Dictionary:
	return {"kind": "storm", "pos": f.pos, "radius": f.radius, "drift": float(f.get("drift", 0.0))}


static func spin(f: Dictionary) -> float:
	return 0.01 + 0.01 * fmod(float(f.radius), 3.0)


## Is a system-local point inside meteor field f (as drawn, at clock now)?
static func inside(f: Dictionary, local: Vector3, now: float) -> bool:
	var rel: Vector3 = local - (f.pos as Vector3)
	if rel.length() > float(f.radius):
		return false
	return CloudShape.inside(shape(f), rel.rotated(Vector3.UP, -spin(f) * now))
