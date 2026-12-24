class_name BatteryPost
extends Node3D
## The post a machine takes one battery from: the battery itself while it is in,
## its bare outline while it is not. The sockets' amber ring calls only when you
## carry one it would take. Its back is -z. (Drone bays, the pod room.)

const HIGH := 0.50

var _cell: Node3D
var _hollow: Node3D
var _ring: MeshInstance3D


static func make() -> BatteryPost:
	var r := BatteryPost.new()
	r.name = "BatteryPost"
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.07, 0.075, 0.09)
	dark.roughness = 0.6
	var pale := StandardMaterial3D.new()
	pale.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pale.albedo_color = Color(0.55, 0.60, 0.66)
	_slab(r, Vector3(0, HIGH * 0.5, 0), Vector3(0.12, HIGH, 0.12), dark)
	_slab(r, Vector3(0, HIGH, 0), Vector3(0.30, 0.05, 0.24), dark)
	_slab(r, Vector3(0, HIGH + 0.26, -0.10), Vector3(0.30, 0.52, 0.03), dark)
	r._hollow = Node3D.new()
	r._hollow.position = Vector3(0, HIGH + 0.25, -0.08)
	r.add_child(r._hollow)
	for q: Array in [[Vector3(-0.085, -0.02, 0), Vector3(0.022, 0.34, 0.01)], [Vector3(0.085, -0.02, 0), Vector3(0.022, 0.34, 0.01)], [Vector3(0, -0.19, 0), Vector3(0.192, 0.022, 0.01)],
			[Vector3(0, 0.15, 0), Vector3(0.192, 0.022, 0.01)], [Vector3(0, 0.185, 0), Vector3(0.08, 0.05, 0.01)]]:
		_slab(r._hollow, q[0], q[1], pale)
	r._cell = CrewProps.make("battery")
	r._cell.position = Vector3(0, HIGH + 0.175, 0.01)
	r.add_child(r._cell)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.20
	ring.outer_radius = 0.235
	ring.rings = 20
	ring.ring_segments = 6
	r._ring = MeshInstance3D.new()
	r._ring.mesh = ring
	r._ring.position = Vector3(0, HIGH + 0.03, 0)
	r._ring.material_override = CrewArt.glow_mat(CrewArt.WANT, 2.0, 1.0)
	r._ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	r.add_child(r._ring)
	r.follow(false, false)
	return r


static func _slab(to: Node3D, at: Vector3, size: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	to.add_child(mi)


## full = a battery is in it, wants = you carry one for it.
func follow(full: bool, wants: bool) -> void:
	_cell.visible = full
	_hollow.visible = not full
	_ring.visible = wants
