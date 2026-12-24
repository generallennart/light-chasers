class_name MineArt
extends Node3D
## One mine as you see it (Mines): a ball with horns, a lamp in its team's
## colour and, from Mines.LAMP metres on, the team's sign over it. Dark until it
## is awake, then the lamp blinks; its tick is heard from Mines.TICK metres.

const R := 1.1             # m
const BLINK := 1.2         # s
const LAMP_PX := 0.009     # the lamp's size per metre to the eye: small, never gone
const HALO_PX := 0.05      # its glow while it is lit: what a pilot finds among rocks (vision 24 Dec)
const SIGN_PX := 0.022

var arena: Node
var id := 0
var _lamp: MeshInstance3D
var _halo: Sprite3D
var _sign: Sprite3D
static var _ticked := -10.0   # game time of the last tick of any mine


static func add(on: Node, mine: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var a := MineArt.new()
	a.arena = on
	a.id = mine
	a.name = "Mine%d" % mine
	on._fx_root.add_child(a)
	var m: Dictionary = on.mines[mine]
	if int(m.owner) == on._aboard() and Defs.game_time() - float(m.born) < 1.0:
		Sfx.ui("mine_lay", Sfx.level("mine_lay") + 4.0)   # ui() takes 4 off


static func gone(on: Node, mine: int, how: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var a := on._fx_root.get_node_or_null("Mine%d" % mine) as MineArt
	if a == null:
		return
	if how == Mines.BLAST:
		on._explode(a.position, Mines.NEAR)
	elif how == Mines.DUD and a.visible:
		ArtFx.explosion(on._fx_root, a.position, R * 1.5)
	a.queue_free()


## A shot that did not end it: sparks off its shell.
static func hit(on: Node, mine: int) -> void:
	var a := on._fx_root.get_node_or_null("Mine%d" % mine) as MineArt if DisplayServer.get_name() != "headless" else null
	if a and a.visible:
		on._flash(a.position, Color(1.0, 0.8, 0.45), R * 1.6, 0.18, 0.0)


func _ready() -> void:
	var team := int(arena.mines[id].team)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.2, 0.21, 0.24)
	steel.metallic = 0.6
	steel.roughness = 0.5
	var ball := SphereMesh.new()
	ball.radius = R
	ball.height = R * 2.0
	ball.radial_segments = 16
	ball.rings = 8
	_mesh(ball, steel)
	var horn := CylinderMesh.new()
	horn.top_radius = R * 0.1
	horn.bottom_radius = R * 0.16
	horn.height = R * 0.5
	horn.radial_segments = 6
	for d: Vector3 in [Vector3.UP, Vector3.DOWN, Vector3(1, 0.4, 0), Vector3(-1, 0.4, 0), Vector3(0, 0.4, 1), Vector3(0, 0.4, -1),
			Vector3(1, -0.6, 1), Vector3(-1, -0.6, 1), Vector3(1, -0.6, -1), Vector3(-1, -0.6, -1)]:
		var h := _mesh(horn, steel)
		h.position = d.normalized() * R * 1.15
		h.basis = Basis(Quaternion(Vector3.UP, d.normalized())) if d != Vector3.DOWN else Basis(Vector3.RIGHT, PI)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Clarity.glow(team)
	var bulb := SphereMesh.new()
	bulb.radius = 1.0
	bulb.height = 2.0
	bulb.radial_segments = 12
	bulb.rings = 6
	_lamp = _mesh(bulb, glow)
	_lamp.position.y = R * 1.45
	_halo = Sprite3D.new()
	var soft := Gradient.new()
	soft.set_color(0, Color(1, 1, 1, 0.9))
	soft.set_color(1, Color(1, 1, 1, 0))
	soft.add_point(0.35, Color(1, 1, 1, 0.28))
	var round_ := GradientTexture2D.new()
	round_.gradient = soft
	round_.fill = GradientTexture2D.FILL_RADIAL
	round_.fill_from = Vector2(0.5, 0.5)
	round_.fill_to = Vector2(0.5, 0.0)
	_halo.texture = round_
	_halo.modulate = Clarity.glow(team)
	_halo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_halo.position.y = R * 1.45
	add_child(_halo)
	_sign = Sprite3D.new()
	_sign.texture = TeamSign.picture(team)
	_sign.modulate = Clarity.glow(team)
	_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sign.no_depth_test = false
	# Sized for the pilot's own camera: in the target's window, which looks
	# through a longer lens, they stood three times as large and hid the ship.
	_sign.layers = Clarity.LAYER_FAR
	_halo.layers = Clarity.LAYER_FAR
	add_child(_sign)
	_process(0.0)


func _mesh(m: Mesh, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = m
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	return n


func _process(_delta: float) -> void:
	if not arena.mines.has(id):
		return
	var m: Dictionary = arena.mines[id]
	var now := Defs.game_time()
	position = Mines.at(m, now)
	visible = Clarity.view_sys < 0 or int(m.sys) < 0 or int(m.sys) == Clarity.view_sys
	# The locked-on view flies its own cameras; the viewport's is parked elsewhere then.
	var cam: Camera3D = arena.controller._range.main_cam() if arena.controller and arena.controller.get("_range") else get_viewport().get_camera_3d()
	var far := cam.global_position.distance_to(position) if cam else 0.0
	var on := Mines.awake(m, now) and fposmod(now - float(m.born), BLINK) < BLINK * 0.45
	_lamp.scale = Vector3.ONE * maxf(R * 0.28, far * LAMP_PX * 0.5)
	_lamp.visible = on and far < Mines.LAMP
	_halo.visible = _lamp.visible
	_halo.pixel_size = maxf(R * 1.5, far * HALO_PX) / 64.0
	_sign.visible = _sign.texture != null and far < Mines.LAMP and Mines.awake(m, now)   # pirates have no sign
	if not _sign.visible:
		_sound(m)
		return
	_sign.pixel_size = maxf(1.2, far * SIGN_PX) / maxf(1.0, _sign.texture.get_height())
	_sign.position.y = R * 2.0 + maxf(1.2, far * SIGN_PX) * 0.7
	_sign.modulate.a = clampf((Mines.LAMP - far) / 80.0, 0.0, 1.0)
	_sound(m)


## Quicker the closer it is to our hull. Our own mines are quiet: they do us
## nothing by themselves.
func _sound(m: Dictionary) -> void:
	var s = arena.ships.get(arena._aboard())
	if s == null or not s.alive or not Mines.sets_off(m, s) or not Mines.awake(m, Defs.game_time()):
		return
	var far: float = Mines.gap(s, position) if s.global_position.distance_to(position) < s.radius + Mines.EDGE else s.global_position.distance_to(position) - s.radius
	if far > Mines.TICK:
		return
	# One tick for all mines near you: the nearest one's wait is the shortest, so it sets the pace.
	var gap := lerpf(0.15, 0.8, clampf((far - Mines.NEAR) / (Mines.TICK - Mines.NEAR), 0.0, 1.0))
	var now := Defs.game_time()
	if now - _ticked >= gap or now < _ticked:
		_ticked = now
		Sfx.danger("mine_tick")   # its own: a charge's tick means a bomb on your hull
