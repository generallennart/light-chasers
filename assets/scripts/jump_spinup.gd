extends Node3D
class_name JumpSpinup
## A ship's jump drive spinning up, seen on the ship itself (art thread;
## clarity draws the HUD ring and "HIT THE JUMP DRIVE" line). Reads the
## synced ship.jump_charge (0..1) every frame:
##  - every live drive part glows violet and beats, growing and racing
##    with the charge, and lights the hull round it, so enemies can find
##    the drive from 100-200 m;
##  - in the last ~3 s (charge > 0.88) the whole hull draws light in:
##    streaks fall onto the ship from a shell around it and a soft glow
##    swells over it.
## Costs nothing while no jump charges.
const GLOW := preload("res://assets/shaders/drive_glow.gdshader")
const TINT := Color(0.78, 0.68, 1.0)
const LAST := 0.88

var ship: Node3D
var _drives := {}      # part index -> [glow MeshInstance3D, OmniLight3D, ShaderMaterial]
var _pull: CPUParticles3D
var _veil: MeshInstance3D
var _veil_mat: ShaderMaterial
static var _quad: QuadMesh


static func attach(s: Node3D) -> void:
	if DisplayServer.get_name() == "headless" or s.get_node_or_null("JumpSpinup"):
		return
	var j := JumpSpinup.new()
	j.name = "JumpSpinup"
	j.ship = s
	s.add_child(j)


func _process(_d: float) -> void:
	var ch: float = float(ship.get("jump_charge")) if ship.get("jump_charge") != null else 0.0
	if not ship.get("alive") or ch <= 0.0:
		if not _drives.is_empty() or _pull:
			_clear()
		return
	var types: PackedStringArray = ship.get("types")
	var hp = ship.get("hp")
	var live := {}
	for i in types.size():
		var m: Dictionary = Defs.MODULES.get(types[i], {})
		if float(m.get("jump", 0)) > 0.0 and (hp == null or float(hp[i]) > 0.0):
			live[i] = true
	for i in _drives.keys():
		if not live.has(i):
			for n in _drives[i].slice(0, 2):
				n.queue_free()
			_drives.erase(i)
	for i in live:
		if not _drives.has(i):
			_drives[i] = _make_drive(i)
		var e: Array = _drives[i]
		(e[2] as ShaderMaterial).set_shader_parameter("charge", ch)
		(e[0] as Node3D).scale = Vector3.ONE * lerpf(1.6, 5.5, ch) * Unit.CELL / 2.0
		(e[1] as OmniLight3D).light_energy = lerpf(0.6, 3.0, ch) * (0.8 + 0.2 * sin(Time.get_ticks_msec() * 0.001 * lerpf(5.0, 30.0, ch * ch)))
	# Last seconds: the whole hull draws light in.
	var late := clampf((ch - LAST) / (1.0 - LAST), 0.0, 1.0)
	if late > 0.0:
		if _pull == null:
			_make_pull()
		_pull.emitting = true
		_veil.visible = true
		_veil_mat.set_shader_parameter("charge", late)
		_veil_mat.set_shader_parameter("strength", 0.6 * late)
	elif _pull:
		_pull.emitting = false
		_veil.visible = false


func _make_drive(i: int) -> Array:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2(2, 2)
	var at: Vector3 = ship.call("cell_pos", i)
	var g := MeshInstance3D.new()
	g.mesh = _quad
	var m := ShaderMaterial.new()
	m.shader = GLOW
	m.set_shader_parameter("tint", Vector3(TINT.r, TINT.g, TINT.b))
	g.material_override = m
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.position = at + Vector3.UP * Unit.CELL * 0.6
	add_child(g)
	var l := OmniLight3D.new()
	l.light_color = TINT
	l.omni_range = Unit.CELL * 6.0
	l.position = g.position
	add_child(l)
	return [g, l, m]


func _make_pull() -> void:
	var r: float = float(ship.get("radius")) if ship.get("radius") else 10.0
	_pull = CPUParticles3D.new()
	_pull.amount = 90
	_pull.lifetime = 0.7
	_pull.local_coords = true
	_pull.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	_pull.emission_sphere_radius = r * 1.7
	_pull.gravity = Vector3.ZERO
	_pull.radial_accel_min = -r * 9.0
	_pull.radial_accel_max = -r * 6.0
	_pull.initial_velocity_min = 0.0
	_pull.initial_velocity_max = 0.0
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.5, 0.5) * Unit.CELL / 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.disable_fog = true
	var dot := GradientTexture2D.new()
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	var dg := Gradient.new()
	dg.set_color(0, Color(1, 1, 1, 1))
	dg.set_color(1, Color(1, 1, 1, 0))
	dot.gradient = dg
	dot.width = 32
	dot.height = 32
	mat.albedo_texture = dot
	mesh.material = mat
	_pull.mesh = mesh
	var ramp := Gradient.new()
	ramp.set_color(0, Color(TINT, 0.0))
	ramp.add_point(0.4, Color(TINT.lerp(Color.WHITE, 0.4), 0.9))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0.0))
	_pull.color_ramp = ramp
	add_child(_pull)
	_veil = MeshInstance3D.new()
	_veil.mesh = _quad
	_veil_mat = ShaderMaterial.new()
	_veil_mat.shader = GLOW
	_veil_mat.set_shader_parameter("tint", Vector3(TINT.r, TINT.g, TINT.b))
	_veil_mat.set_shader_parameter("min_px", 0.0)
	_veil.material_override = _veil_mat
	_veil.scale = Vector3.ONE * r * 1.4
	_veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_veil)


func _clear() -> void:
	for i in _drives:
		for n in _drives[i].slice(0, 2):
			n.queue_free()
	_drives.clear()
	if _pull:
		_pull.queue_free()
		_veil.queue_free()
		_pull = null
		_veil = null
