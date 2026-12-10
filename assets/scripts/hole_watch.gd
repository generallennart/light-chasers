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
## Devourers grow as they eat (G 19:03; galaxy: Phenomena.hole_growth(s)).
## galaxy.gd sets growth_fn = phenomena.hole_growth; the hole's look (its
## lensing quad) scales with it: horizon, lens and disc together.
static var growth_fn: Callable
var sys: Dictionary = {}
var look: MeshInstance3D = null
var mass0 := 1.0
var reach := 30.0
var kill0 := 0.0
var _grown := 1.0


static func make(kill: float, spin_chi: float) -> HoleWatch:
	var w := HoleWatch.new()
	w.name = "HoleWatch"
	w.horizon = kill
	w.kill0 = kill
	w.chi = spin_chi
	return w


func _process(_d: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not sys.is_empty() and growth_fn.is_valid() and look != null:
		var gr: float = growth_fn.call(sys)
		if absf(gr - _grown) > 0.002:
			_grown = gr
			horizon = kill0 * gr
			var mat := look.material_override as ShaderMaterial
			mat.set_shader_parameter("rs", mass0 * gr)
			look.scale = Vector3.ONE * reach * mass0 * gr
			look.extra_cull_margin = reach * mass0 * gr
	var mv := PhenomenaArt.main_view(self)
	var cam: Camera3D = mv.get("cam", get_viewport().get_camera_3d())
	if cam == null:
		return
	var near := horizon * APPROACH
	var d := cam.global_position.distance_to(global_position)
	var inside := not get_tree().get_nodes_in_group("infall_inside").is_empty()
	if d < near and view == null and not inside:
		var host: Node = get_tree().current_scene if get_tree().current_scene else get_parent()
		view = InfallView.start(host, null, global_position, horizon, 15.0, chi, global_basis.y.normalized())
		view.approach_from = near
	elif view != null and is_instance_valid(view):
		view.hole = global_position
		view.horizon = horizon
		view.approach_from = near
		if d > near * 1.05:
			view.queue_free()
			view = null
	elif view != null:
		view = null
