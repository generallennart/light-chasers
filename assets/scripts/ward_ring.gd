class_name WardRing
extends Node3D
## The bomb ward: one ring over the middle of its room, open in the centre and
## above everybody's head, held by an arm from each of two opposite corners. It
## is lit all round when it can stop a bomb, fills like a clock after one (the
## ship bar's own number), and is dark without power.

const HIGH := 1.95       # m over the floor
const R := 0.56
const THICK := 0.042
const CORNER := 0.84     # m from the middle, the arms' posts

var _ring: ShaderMaterial


static func make(team: int) -> WardRing:
	var r := WardRing.new()
	r.name = "WardRing"
	var b := {"root": r, "metal": null}
	var steel := FabArt._metal(Color(0.36, 0.38, 0.42), 0.5)
	var paint := FabArt._metal(Clarity.hull(team), 0.5)
	for s: float in [-1.0, 1.0]:
		var foot: Vector3 = Vector3(CORNER, 0, CORNER) * s
		RoomArt._box(b, foot + Vector3(0, 0.06, 0), Vector3(0.26, 0.12, 0.26), paint, Vector3(0, PI / 4.0, 0))
		RoomArt._box(b, foot + Vector3(0, HIGH * 0.5, 0), Vector3(0.10, HIGH, 0.10), steel, Vector3(0, PI / 4.0, 0))
		var long := CORNER * sqrt(2.0) - R
		RoomArt._box(b, foot.normalized() * (R + long * 0.5) + Vector3(0, HIGH, 0), Vector3(0.07, 0.07, long + 0.08), steel, Vector3(0, PI / 4.0, 0))
		RoomArt._box(b, foot.normalized() * R + Vector3(0, HIGH, 0), Vector3(0.16, 0.15, 0.10), paint, Vector3(0, PI / 4.0, 0))
	RoomWorks._merge(r, [])
	var t := TorusMesh.new()
	t.inner_radius = R - THICK
	t.outer_radius = R + THICK
	t.rings = 40
	t.ring_segments = 8
	r._ring = ShaderMaterial.new()
	r._ring.shader = preload("res://assets/shaders/ward_ring.gdshader")
	RoomArt._mesh(b, t, Vector3(0, HIGH, 0), r._ring)
	for m: MeshInstance3D in r.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return r


## charge = 0 to 1, 1 = ready; on = it has power and stands.
func follow(on: bool, charge: float) -> void:
	_ring.set_shader_parameter("on", 1.0 if on else 0.0)
	_ring.set_shader_parameter("charge", clampf(charge, 0.0, 1.0))
