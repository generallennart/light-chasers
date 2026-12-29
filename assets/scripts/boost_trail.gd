class_name BoostTrail
extends MeshInstance3D
## One per ship (art, weapons' boost): while the ship boosts, a bright
## ribbon streams from its boosting nozzles along the path just flown; when
## the boosters rest it is gone within LIFE seconds. Made by ThrusterPlume
## (for_ship) on the first boosting plume; plumes add themselves as sources.

const SH := preload("res://assets/shaders/boost_trail.gdshader")
const LIFE := 1.6          # s a point of the trail lives
const STEP := 1.0 / 30.0   # s between points
const MAX_PTS := 48

var ship: Node3D
var _sources: Array = []   # Node3D nozzles
var _pts: Array = []       # [pos: Vector3, t: float]
var _t := 0.0
var _last := -1.0
var _drawn := false
var _im := ImmediateMesh.new()
var _mat := ShaderMaterial.new()


static func for_ship(s: Node3D) -> BoostTrail:
	if s.has_meta("boost_trail") and is_instance_valid(s.get_meta("boost_trail")):
		return s.get_meta("boost_trail")
	var b := BoostTrail.new()
	b.ship = s
	s.add_child(b)
	s.set_meta("boost_trail", b)
	return b


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	mesh = _im
	_mat.shader = SH
	var team: int = int(ship.get("team")) if ship and ship.get("team") != null else 0
	_mat.set_shader_parameter("edge", Clarity.glow(team))
	var r: float = float(ship.get("radius")) if ship and ship.get("radius") != null else 10.0
	_mat.set_shader_parameter("width_m", clampf(r * 0.3, 1.2, 6.0))
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 4000.0


func add_source(n: Node3D) -> void:
	if not _sources.has(n):
		_sources.append(n)


func _head() -> Vector3:
	var sum := Vector3.ZERO
	var k := 0
	for n in _sources:
		if is_instance_valid(n) and n.is_visible_in_tree():
			sum += n.global_position
			k += 1
	return sum / k if k > 0 else ship.global_position


func _process(delta: float) -> void:
	if ship == null or not is_instance_valid(ship):
		queue_free()
		return
	_t += delta
	var on: bool = ship.get("boosting") == true and ship.get("alive") != false
	global_transform = Transform3D.IDENTITY
	if not _pts.is_empty() and _head().distance_to(_pts[0][0]) > 600.0:
		_pts.clear()   # it jumped: no ribbon across the whole sky
	if on and _t - _last >= STEP:
		_pts.push_front([_head(), _t])
		_last = _t
		if _pts.size() > MAX_PTS:
			_pts.pop_back()
	while not _pts.is_empty() and _t - float(_pts[-1][1]) > LIFE:
		_pts.pop_back()
	if not _pts.is_empty() or _drawn:
		_im.clear_surfaces()
		_drawn = false
	if not on and _pts.is_empty() or not is_visible_in_tree():
		return
	var pts: Array = []
	if on:
		pts.append([_head(), _t])   # the live head stays on the nozzles
	pts.append_array(_pts)
	if pts.size() < 2:
		return
	_drawn = true
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, _mat)
	for i in pts.size():
		var p: Vector3 = pts[i][0]
		var a := 1.0 - clampf((_t - float(pts[i][1])) / LIFE, 0.0, 1.0)
		var tg := (pts[maxi(i - 1, 0)][0] as Vector3) - (pts[mini(i + 1, pts.size() - 1)][0] as Vector3)
		if tg.length_squared() < 1e-6:
			tg = Vector3.FORWARD
		for sd in [-1.0, 1.0]:
			_im.surface_set_normal(tg.normalized())
			_im.surface_set_uv(Vector2(float(i) / pts.size(), sd))
			_im.surface_set_color(Color(1, 1, 1, a))
			_im.surface_add_vertex(p)
	_im.surface_end()
