class_name Ear
extends AudioListener3D
## Where this player hears from: always the view they look through. The pilot's
## split view draws with its own cameras in sub-viewports, which are never
## listeners, while the controller's camera stands still behind it. Without this
## the pilot hears the fight from wherever that camera was left.

static var node: Ear = null

var controller: Node


func _ready() -> void:
	process_priority = 90   # after every camera has been placed this frame
	node = self
	_follow()
	make_current()


func _exit_tree() -> void:
	if node == self:
		node = null


func _process(_delta: float) -> void:
	_follow()


## The camera the player looks through (null = none).
func view() -> Camera3D:
	if controller and is_instance_valid(controller) and controller._split_on() and not controller._split._cams.is_empty():
		return controller._split._cams[0]
	return get_viewport().get_camera_3d()


func _follow() -> void:
	var cam := view()
	# The killcam shows your last moments: stay with your wreck until it is over,
	# although the camera behind the replay already looks at an ally.
	var replay: bool = controller != null and controller._kc_rect != null and controller._kc_rect.visible
	if cam and not replay:
		global_transform = cam.global_transform
	if not is_current():
		make_current()


## The position to measure "how near is it to me" from, for sounds. The same
## place Godot mixes from (null = no camera yet).
static func at(from: Node) -> Variant:
	if node != null and is_instance_valid(node) and node.is_inside_tree():
		return node.global_position
	var vp := from.get_viewport() if from else null
	var cam := vp.get_camera_3d() if vp else null
	return cam.global_position if cam else null
