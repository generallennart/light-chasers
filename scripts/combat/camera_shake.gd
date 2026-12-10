extends Node
## Applies ArtFx camera shake (blasts, reactor deaths) to whatever camera is
## live, without disturbing camera code: a late node adds the offset after
## every camera has moved, an early node takes it off again next frame.

var late := true
var partner: Node
var _cam: Camera3D
var _off := Vector3.ZERO


func _process(delta: float) -> void:
	if late:
		_cam = get_viewport().get_camera_3d()
		if _cam == null:
			_off = Vector3.ZERO
			return
		_off = _cam.global_basis * ArtFx.shake_offset(_cam.global_position, delta)
		_cam.global_position += _off
	elif partner and partner._cam and is_instance_valid(partner._cam):
		partner._cam.global_position -= partner._off
		partner._off = Vector3.ZERO
