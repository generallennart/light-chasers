class_name ChargeTube
extends Node3D
## The Halberd's long beam, seen from inside: a glass tube high on the wall down
## the whole room, which fills from the stern end to the muzzle with the
## weapon's real charge (CombatShip.charges). It hangs over the doors and the
## wall units, so it stands in nobody's way.

const R := 0.11
const HIGH := 1.22      # m, its middle
const STEEL := Color(0.40, 0.42, 0.46)
const DARK := Color(0.09, 0.10, 0.12)

var _glass: ShaderMaterial
var _lamp: StandardMaterial3D


## length in m; the muzzle lies at -Z of this node.
static func make(length: float) -> ChargeTube:
	var r := ChargeTube.new()
	r.name = "ChargeTube"
	var b := {"root": r, "metal": null}
	var along := Vector3(-PI / 2.0, 0, 0)       # the cylinder's +y to -z
	var half := length * 0.5
	var glass := RoomArt._cyl(b, Vector3(0, HIGH, 0), R, length - 0.5, null, along, -1.0, 16)
	r._glass = ShaderMaterial.new()
	r._glass.shader = preload("res://assets/shaders/charge_tube.gdshader")
	r._glass.set_shader_parameter("half_len", half - 0.25)
	glass.material_override = r._glass
	var steel := FabArt._metal(STEEL, 0.5)
	var dark := FabArt._metal(DARK, 0.6)
	r._lamp = StandardMaterial3D.new()
	r._lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	RoomArt._cyl(b, Vector3(0, HIGH, half - 0.20), R + 0.07, 0.30, steel, along, -1.0, 12)        # what charges it
	RoomArt._cyl(b, Vector3(0, HIGH, -half + 0.20), R + 0.07, 0.30, steel, along, R + 0.02, 12)   # muzzle end
	RoomArt._cyl(b, Vector3(0, HIGH, -half + 0.36), R + 0.045, 0.06, r._lamp, along, -1.0, 12)    # lit when it is full
	var n := maxi(1, roundi(length / 2.0))
	for k in n + 1:
		var z := lerpf(half - 0.45, -half + 0.5, float(k) / n)
		RoomArt._cyl(b, Vector3(0, HIGH, z), R + 0.03, 0.05, dark, along, -1.0, 12)
		RoomArt._box(b, Vector3(0.12, HIGH, z), Vector3(0.24, 0.07, 0.07), dark)
	for m: MeshInstance3D in r.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	r.follow(0.0)
	return r


func follow(charge: float) -> void:
	_glass.set_shader_parameter("charge", clampf(charge, 0.0, 1.0))
	_lamp.albedo_color = Color(1.0, 0.95, 0.90) if charge >= 0.999 else Color(0.16, 0.16, 0.17)
