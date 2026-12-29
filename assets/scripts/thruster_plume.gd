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
var _ember: MeshInstance3D
var _ember_mat: StandardMaterial3D
var _t := 0.0
var _dark := 0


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


## The ship changed hands: the flame burns in the new team's colour.
func set_team(t: int) -> void:
	team = t
	_tint0 = null
	if _mesh:
		var fresh := ArtFx.plume(t, 0.15)
		_mat = fresh.material_override
		_mesh.material_override = _mat
		fresh.free()


const CRUISE_BURN := 0.7   # of a full flame at the ship's own full speed
const CRUISE_LONG := 1.4   # times as long as an idle one then
const BOOST_LONG := 2.2

## m/s the ship's own thrusters take it to, as it was built.
static func top_speed(ship: Node) -> float:
	if not ship.has_meta("plume_top"):
		var push := 0.0
		if ship.has_method("_thruster_list"):
			for e in ship._thruster_list():
				if e[2] == Vector3i(0, 0, -1):
					push += e[1]
		ship.set_meta("plume_top", clampf(push * 6.0 / maxf(float(ship.types.size() if ship.get("total_cells") == null else ship.total_cells), 1.0) / Defs.DAMPING, 4.0, 40.0))
	return ship.get_meta("plume_top")


func _process(delta: float) -> void:
	if _ship == null or delta <= 0.0 or not is_instance_valid(_ship):
		return
	if _ship.has_method("seen") and not _ship.seen() and _ship.get("boosting") != true:   # nobody sees it burn (a boost leaves a trail that may be seen)
		_dark = 2
		return
	if _dark == 2:   # seen again: how the ship flies is known from the next frame on
		_dark = 1
		_prev_pos = _ship.global_position
		_prev_vel = _ship.get("velocity") if _ship.get("velocity") != null else Vector3.ZERO
		return
	var vel := (_ship.global_position - _prev_pos) / delta
	_prev_pos = _ship.global_position
	var acc := (vel - _prev_vel) / delta
	_prev_vel = vel
	# Thrust pushes the ship toward -Z of the nozzle direction.
	var push := -global_basis.z.normalized()
	# Cruising along the nozzle's push keeps a steady burn (vision r4: ships
	# moving with dark engines read as sliding, not flying). Measured against
	# what this ship can do: 6 m/s is all a frigate has (vision, 28 Dec).
	var top := top_speed(_ship)
	var ahead := clampf(vel.dot(push) / top, 0.0, 1.0)
	var want := clampf(acc.dot(push) / (top * Defs.DAMPING), 0.0, 1.0) * 0.45 + ahead * CRUISE_BURN + 0.12
	var boosting: bool = _ship.get("boosting") == true
	var rest: float = float(_ship.get("boost_rest")) if _ship.get("boost_rest") != null else 0.0
	_t += delta
	if boosting and (booster or _boosts()):
		want = 1.0
		BoostTrail.for_ship(_ship).add_source(_mesh)
	elif booster:
		want = 0.0
	_rest_ember(rest if (booster or (_boost_known == 1)) and not boosting else 0.0)
	_throttle = lerpf(_throttle, clampf(want, 0.0 if booster else 0.12, 1.0), 1.0 if _dark == 1 else clampf(delta * (9.0 if boosting else 5.0), 0.0, 1.0))
	_dark = 0
	_mat.set_shader_parameter("throttle", _throttle)
	if booster:
		if _tint0 == null:
			_tint0 = _mat.get_shader_parameter("tint")
		_mat.set_shader_parameter("tint", _tint0)
	_mesh.visible = _throttle > 0.02
	# From behind a flame is seen along its length: a longer one is what shows.
	var k := BOOST_LONG if boosting and (booster or _boosts()) else lerpf(1.0, CRUISE_LONG, ahead)
	_mesh.scale = _mesh.scale.lerp(Vector3(0.7 * (1.0 + (k - 1.0) * 0.3), 1.6 * k, 0.7 * (1.0 + (k - 1.0) * 0.3)), clampf(delta * 6.0, 0.0, 1.0))
	_mesh.position.z = _mesh.scale.y * 0.5   # its root stays at the nozzle, however long it is


## Resting boosters (boost_rest 1 = just used .. 0 = ready): the nozzle
## glows like hot metal cooling, a big soft ember that breathes slowly and
## shrinks as it recharges; gone when ready. Brightness and size carry it
## (no hue-only cue), and it is sized in pixels so it reads at range.
func _rest_ember(rest: float) -> void:
	if rest <= 0.02:
		if _ember:
			_ember.visible = false
		return
	if _ember == null:
		_ember = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(2, 2)
		_ember.mesh = q
		_ember_mat = StandardMaterial3D.new()
		_ember_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ember_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ember_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_ember_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_ember_mat.albedo_texture = _ember_tex()
		_ember_mat.no_depth_test = false
		_ember_mat.disable_fog = true
		_ember.material_override = _ember_mat
		_ember.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ember.position = Vector3(0, 0, 0.9)
		add_child(_ember)
	_ember.visible = true
	var breathe := 0.75 + 0.25 * sin(_t * TAU * 0.6)
	var c := Color(1.0, 0.42, 0.16).lerp(Color(1.0, 0.8, 0.55), 0.35 * rest)
	_ember_mat.albedo_color = Color(c.r, c.g, c.b, clampf(rest * 1.4, 0.0, 1.0) * breathe)
	var px := 1.0
	var mv := PhenomenaArt.main_view(self)
	var cam: Camera3D = mv.cam if not mv.is_empty() and mv.get("cam") else get_viewport().get_camera_3d()
	if cam:
		# Keep it at least ~7 px across on this camera.
		var d := cam.global_position.distance_to(global_position)
		px = d * 2.0 * tan(deg_to_rad(cam.fov) * 0.5) / maxf(cam.get_viewport().get_visible_rect().size.y, 1.0)
	_ember.scale = Vector3.ONE * maxf(1.1 * (0.6 + 0.4 * rest), 3.5 * px)


static var _etex: Texture2D
static func _ember_tex() -> Texture2D:
	if _etex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.55))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_etex = t
	return _etex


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
