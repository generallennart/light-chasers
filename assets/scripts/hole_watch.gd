class_name HoleWatch
extends Node3D
## Rides on every black hole (PhenomenaArt.black_hole). When the view comes
## within APPROACH x the horizon, the shadow closes in round the picture and
## the outside gathers into one bright circle behind you (InfallView in
## approach mode); past the horizon the fall's own view takes over. The same
## for every player in every match (G 2026-12-10 19:16: the game must look
## like the showcase video).

const APPROACH := 1.25
var horizon := 700.0
var chi := 0.6
var view: InfallView = null


static func make(kill: float, spin_chi: float) -> HoleWatch:
	var w := HoleWatch.new()
	w.name = "HoleWatch"
	w.horizon = kill
	w.chi = spin_chi
	return w


func _process(_d: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mv := PhenomenaArt.main_view(self)
	var cam: Camera3D = mv.get("cam", get_viewport().get_camera_3d())
	if cam == null:
		return
	var reach := horizon * APPROACH
	var d := cam.global_position.distance_to(global_position)
	var inside := not get_tree().get_nodes_in_group("infall_inside").is_empty()
	if d < reach and view == null and not inside:
		var host: Node = get_tree().current_scene if get_tree().current_scene else get_parent()
		view = InfallView.start(host, null, global_position, horizon, 15.0, chi, global_basis.y.normalized())
		view.approach_from = reach
	elif view != null and is_instance_valid(view):
		view.hole = global_position
		if d > reach * 1.05:
			view.queue_free()
			view = null
	elif view != null:
		view = null
