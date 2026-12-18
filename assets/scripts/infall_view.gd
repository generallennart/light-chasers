class_name InfallView
extends CanvasLayer
## The view of a ship falling past a black hole's horizon (art thread;
## Phenomena _fx kind 9 -> PhenomenaArt.event). Runs while that ship lives:
## progress comes from how far the ship still is from the singularity, so a
## burn that shortens the fall shows at once. Removes itself after.

const SH := preload("res://assets/shaders/infall.gdshader")

var ship: Node3D = null
var hole := Vector3.ZERO
var horizon := 1.0
var chi := 0.7
var spin := Vector3.UP
var total := 24.0
var age := 0.0
var rect: ColorRect
var mat: ShaderMaterial
var fixed_u := -1.0   # tools: drive progress directly
## > horizon: approach mode, from this distance in to the horizon (u -1..0);
## it hands over to the fall's own view once the ship crosses.
var approach_from := 0.0
## What lies outside, for the inside view: a Callable returning
## {"jet": Vector3 world dir or ZERO, "points": [[world pos, Color, angular size]]}.
var outside: Callable


static func start(host: Node, at_ship: Node3D, hole_pos: Vector3, horizon_r: float, seconds: float, spin_chi := 0.7, spin_axis := Vector3.UP) -> InfallView:
	var v := InfallView.new()
	v.name = "InfallView"
	v.ship = at_ship
	v.hole = hole_pos
	v.horizon = horizon_r
	v.total = seconds
	v.chi = spin_chi
	v.spin = spin_axis
	host.add_child(v)
	return v


func _ready() -> void:
	layer = 0
	rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mat = ShaderMaterial.new()
	mat.shader = SH
	rect.material = mat
	add_child(rect)
	tree_exiting.connect(func(): if is_instance_valid(rect): rect.queue_free())


func _process(delta: float) -> void:
	age += delta
	var cam: Camera3D = PhenomenaArt.place_over_view(rect, self)
	if cam == null or (fixed_u < 0.0 and approach_from <= 0.0 and (ship == null or not is_instance_valid(ship) or age > total + 2.0)):
		queue_free()
		return
	var u := fixed_u
	if approach_from > horizon and fixed_u < 0.0:
		# Approach: driven by how close the view is (anyone near a hole).
		if not get_tree().get_nodes_in_group("infall_inside").is_empty():
			queue_free()
			return
		var at: Vector3 = ship.global_position if ship != null and is_instance_valid(ship) else cam.global_position
		u = -clampf((at.distance_to(hole) - horizon) / (approach_from - horizon), 0.0, 1.0)
	elif u < 0.0:
		var r := ship.global_position.distance_to(hole)
		u = maxf(1.0 - r / maxf(horizon, 1.0), age / maxf(total, 0.1))
	if approach_from <= horizon and fixed_u < 0.0 and not is_in_group("infall_inside"):
		add_to_group("infall_inside")
	var view := cam.get_camera_transform().affine_inverse()
	var hd := (view.basis * (hole - cam.global_position)).normalized()
	if (hole - cam.global_position).length() < 1.0:
		hd = Vector3(0, 0, -1)
	# The way out is what you look at (G: "the outside kind of like a circle
	# portal you look out at"): as the fall deepens, the portal settles in
	# the middle of the picture wherever the camera points.
	var settle := smoothstep(-0.25, 0.3, u)
	if settle > 0.0:
		hd = hd.slerp(Vector3(0, 0, 1), settle) if hd.dot(Vector3(0, 0, 1)) > -0.999 else Vector3(0, 0, 1)
	mat.set_shader_parameter("hole_dir", hd)
	mat.set_shader_parameter("spin_dir", (view.basis * spin).normalized())
	mat.set_shader_parameter("u", u)
	if u >= 0.0:
		SpaceSound.infall(self, u)   # sound thread: pressure, a stretching whine, then silence
	var info: Dictionary = outside.call() if outside.is_valid() else {}
	var jd: Vector3 = info.get("jet", Vector3.ZERO)
	mat.set_shader_parameter("jets", 1.0 if jd != Vector3.ZERO else 0.0)
	if jd != Vector3.ZERO:
		mat.set_shader_parameter("jet_dir", (view.basis * jd).normalized())
	var dirs := []
	var cols := []
	var pts: Array = info.get("points", [])
	for k in 4:
		if k < pts.size():
			dirs.append((view.basis * ((pts[k][0] as Vector3) - hole)).normalized())
			var c: Color = pts[k][1]
			cols.append(Vector4(c.r, c.g, c.b, float(pts[k][2])))
		else:
			dirs.append(Vector3.UP)
			cols.append(Vector4.ZERO)
	mat.set_shader_parameter("pt_dir", PackedVector3Array(dirs))
	mat.set_shader_parameter("pt_col", cols)
	mat.set_shader_parameter("chi", chi)
	mat.set_shader_parameter("fade_in", clampf(age / 0.6, 0.0, 1.0) if fixed_u < 0.0 and approach_from <= 0.0 else 1.0)
	var p := cam.get_camera_projection()
	mat.set_shader_parameter("proj", p)
	mat.set_shader_parameter("inv_proj", p.inverse())
