class_name TelePad
extends Node3D
## The teleporter's room, the same shape as the part outside: you stand on a
## round lit pad in the middle, four pylons lean in over it from the corners.
## The big one has a second ring above your head. Dark without power.

const R := 0.66
const HIGH := 1.95        # m, the big one's upper ring
const CORNER := 0.82      # m from the middle, the pylons' feet
const LIT := Color("8fe9f5")   # the part's own light blue

static var _bright: StandardMaterial3D
static var _off: StandardMaterial3D

var _lamps: MeshInstance3D
var _shown := -1


static func make(team: int, big: bool) -> TelePad:
	var r := TelePad.new()
	r.name = "TelePad"
	if _bright == null:
		_bright = StandardMaterial3D.new()
		_bright.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bright.albedo_color = LIT
		_off = FabArt._metal(Color(0.10, 0.11, 0.13), 0.7)
	var b := {"root": r, "metal": null}
	var dark := FabArt._metal(Color(0.07, 0.08, 0.10), 0.5)
	var steel := FabArt._metal(Color(0.36, 0.38, 0.42), 0.5)
	var paint := FabArt._metal(Clarity.hull(team), 0.5)
	RoomArt._cyl(b, Vector3(0, 0.012, 0), R + 0.05, 0.024, steel, Vector3.ZERO, -1.0, 28)
	RoomArt._cyl(b, Vector3(0, 0.016, 0), R - 0.03, 0.024, dark, Vector3.ZERO, -1.0, 28)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var foot := Vector3(x, 0, z) * CORNER
			var a := atan2(x, z)
			var head := foot * 0.72 + Vector3(0, 1.36, 0)
			RoomArt._box(b, foot + Vector3(0, 0.07, 0), Vector3(0.24, 0.14, 0.24), paint, Vector3(0, a, 0))
			RoomArt._box(b, (foot + head) * 0.5, Vector3(0.10, 1.40, 0.10), steel, Vector3(-0.235, a, 0))
			RoomArt._box(b, head, Vector3(0.15, 0.10, 0.15), paint, Vector3(-0.235, a, 0))
			if big:
				RoomArt._box(b, (head + Vector3(x, 0, z) * 0.36 + Vector3(0, HIGH, 0)) * 0.5, Vector3(0.05, HIGH - 1.30, 0.05), steel, Vector3(-0.45, a, 0))
	var lamps := [[R * 0.88, 0.032, 0.03], [R * 0.52, 0.022, 0.03]]
	if big:
		lamps.append([0.50, 0.045, HIGH])
	for q: Array in lamps:
		var ring := TorusMesh.new()
		ring.inner_radius = q[0] - q[1]
		ring.outer_radius = q[0] + q[1]
		ring.rings = 36
		ring.ring_segments = 6
		var m := RoomArt._mesh(b, ring, Vector3(0, q[2], 0), _bright)
		if q[2] < 1.0:
			m.scale.y = 0.3
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var bead := SphereMesh.new()
			bead.radius = 0.075
			bead.height = 0.15
			bead.radial_segments = 12
			bead.rings = 6
			RoomArt._mesh(b, bead, Vector3(x, 0, z) * CORNER * 0.62 + Vector3(0, 1.40, 0), _bright)
	RoomWorks._merge(r, [])
	for m: MeshInstance3D in r.find_children("*", "MeshInstance3D", true, false):
		if m.material_override == _bright:
			r._lamps = m   # all of them in one draw
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return r


func follow(on: bool) -> void:
	if int(on) == _shown:
		return
	_shown = int(on)
	_lamps.material_override = _bright if on else _off
