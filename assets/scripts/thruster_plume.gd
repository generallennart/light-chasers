class_name ThrusterPlume
extends Node3D
## Exhaust flame on a thruster part (model space: nozzle at +Z of the cell).
## Brightness and length follow how hard the ship is accelerating, read
## from the ship's own motion, so it works on every client with no extra
## network data. Idle ships keep a small pilot flame.

var team := 0
var _mesh: MeshInstance3D
var _mat: ShaderMaterial
var _ship: Node3D
var _prev_pos := Vector3.ZERO
var _prev_vel := Vector3.ZERO
var _throttle := 0.15


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_mesh = ArtFx.plume(team, 0.15)
	_mesh.rotation.x = -PI / 2.0   # flame tip (-Y) points out of the nozzle (+Z)
	_mesh.scale = Vector3(0.7, 1.6, 0.7)
	_mesh.position = Vector3(0, 0, 0.8)
	add_child(_mesh)
	_mat = _mesh.material_override
	var n: Node = get_parent()
	while n and not ("velocity" in n and "types" in n):
		n = n.get_parent()
	_ship = n
	if _ship:
		_prev_pos = _ship.global_position


func _process(delta: float) -> void:
	if _ship == null or delta <= 0.0 or not is_instance_valid(_ship):
		return
	var vel := (_ship.global_position - _prev_pos) / delta
	_prev_pos = _ship.global_position
	var acc := (vel - _prev_vel) / delta
	_prev_vel = vel
	# Thrust pushes the ship toward -Z of the nozzle direction.
	var push := -global_basis.z.normalized()
	# Cruising along the nozzle's push keeps a steady burn (vision r4: ships
	# moving with dark engines read as sliding, not flying).
	var want := clampf(acc.dot(push) / 6.0, 0.0, 1.0) * 0.8 + clampf(vel.dot(push) / 30.0, 0.0, 0.4) + clampf(vel.length() / 80.0, 0.0, 0.1) + 0.12
	_throttle = lerpf(_throttle, clampf(want, 0.12, 1.0), clampf(delta * 5.0, 0.0, 1.0))
	_mat.set_shader_parameter("throttle", _throttle)
