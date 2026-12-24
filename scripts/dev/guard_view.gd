extends Node
## Dev: a guard that measures words and boxes needs the HUD, not the world
## behind it. The 3D picture is off in every viewport except while a still is
## taken, so a software-drawn screen (GitHub) runs in game time.

var on := true   # false while a still is taken


func _process(_d: float) -> void:
	_set_all()


func _set_all() -> void:
	Clarity.knob_killcam = not on   # the replay films the world a second time, ten times a second
	get_tree().root.disable_3d = on
	for w: WeakRef in preload("res://scripts/ui/quality.gd")._viewports:
		var vp: Viewport = w.get_ref()
		if vp != null and vp.is_inside_tree():
			vp.disable_3d = on


## Two drawn frames, and the still when `path` is given.
func still(path := "") -> void:
	if path != "":
		on = false
		_set_all()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if path != "":
		get_viewport().get_texture().get_image().save_png(path)
		on = true
