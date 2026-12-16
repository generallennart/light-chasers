class_name ThrusterPlume
extends Node3D
## Exhaust flame on a thruster part (model space: nozzle at +Z of the cell).
## Brightness and length follow how hard the ship is accelerating, read
## from the ship's own motion, so it works on every client with no extra
## network data. Idle ships keep a small pilot flame.

var team := 0
## On a booster (family "booster"): dark until the ship boosts. Any plume
## burns long and full while its ship boosts (stand-in look, art may restyle).
var booster := false
var _tint0 = null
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
	var boosting: bool = _ship.get("boosting") == true
	if boosting and (booster or _boosts()):
		want = 1.0
	elif booster:
		# Resting booster: a dull ember that fades as it recharges.
		var rest: float = float(_ship.get("boost_rest")) if _ship.get("boost_rest") != null else 0.0
		want = 0.18 * rest
	_throttle = lerpf(_throttle, clampf(want, 0.0 if booster else 0.12, 1.0), clampf(delta * (9.0 if boosting else 5.0), 0.0, 1.0))
	_mat.set_shader_parameter("throttle", _throttle)
	if booster:
		if _tint0 == null:
			_tint0 = _mat.get_shader_parameter("tint")
		_mat.set_shader_parameter("tint", _tint0 if boosting else Vector3(1.0, 0.42, 0.15))
	_mesh.visible = _throttle > 0.02
	var k := 1.9 if boosting and (booster or _boosts()) else 1.0
	_mesh.scale = _mesh.scale.lerp(Vector3(0.7 * (1.0 + (k - 1.0) * 0.3), 1.6 * k, 0.7 * (1.0 + (k - 1.0) * 0.3)), clampf(delta * 6.0, 0.0, 1.0))


## Does the thruster this plume sits on have a boost stat?
var _boost_known := -1
func _boosts() -> bool:
	if _boost_known < 0:
		_boost_known = 0
		var n: Node = get_parent()
		while n and n != _ship:
			if n.has_meta("part_type"):
				_boost_known = 1 if float(Defs.MODULES.get(n.get_meta("part_type"), {}).get("boost", 0.0)) > 1.0 else 0
				break
			n = n.get_parent()
		if n == _ship or n == null:
			_boost_known = 1   # unknown part: assume it boosts with the ship
	return _boost_known == 1
