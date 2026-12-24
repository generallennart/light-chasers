class_name SeedStand
extends Node3D
## The strange seeder's room: the seed in the middle, a near-black ball split by
## white cracks in a cage of three rings (the thing a fabricator makes, FabArt),
## held up by four claws. The cracks have run on into the plate under it. When
## its seed is spent the cage is empty: the rings are its outline. ARMED, the most
## dangerous a room can be: the cracks tear open, light runs out along them, and a
## white ring round the ball fills like a clock until it goes off.

const HIGH := 1.18        # m from the floor to its middle
const BALL := 0.46
const CAGE := 0.60
const DIES := 0.7         # s
const PLATE := 1.62       # radius of the cracked plate on the floor

var _ball: MeshInstance3D
var _plate: ShaderMaterial
var _stone: ShaderMaterial
var _clock: MeshInstance3D
var _face: ShaderMaterial
var _has := -1.0     # how much of the seed is there, 0 to 1; -1 = not looked yet
var _awake := 0.0    # how far it is armed, 0 to 1
var _gone := 0.0


static func make() -> SeedStand:
	var r := SeedStand.new()
	r.name = "SeedStand"
	var b := {"root": r, "metal": null}
	var steel := FabArt._metal(Color(0.40, 0.42, 0.46), 0.45)
	var dark := FabArt._metal(Color(0.09, 0.095, 0.11), 0.6)
	RoomArt._cyl(b, Vector3(0, 0.09, 0), 0.40, 0.18, dark)
	RoomArt._cyl(b, Vector3(0, 0.20, 0), 0.30, 0.05, dark)
	for k in 4:
		var a := PI / 4.0 + k * PI / 2.0
		var out := Vector3(sin(a), 0, cos(a))
		RoomArt._box(b, out * 0.46 + Vector3(0, 0.36, 0), Vector3(0.09, 0.62, 0.09), steel, Vector3(0.42, a, 0))
		RoomArt._box(b, out * (CAGE + 0.02) + Vector3(0, 0.90, 0), Vector3(0.08, 0.56, 0.08), steel, Vector3(0.0, a, 0))
		RoomArt._box(b, out * CAGE + Vector3(0, HIGH, 0), Vector3(0.12, 0.10, 0.12), dark, Vector3(0, a, 0))
	for rot in [Vector3.ZERO, Vector3(PI / 2.0, PI / 4.0, 0), Vector3(PI / 2.0, -PI / 4.0, 0)]:
		var ring := TorusMesh.new()
		ring.inner_radius = CAGE - 0.025
		ring.outer_radius = CAGE + 0.025
		ring.rings = 32
		ring.ring_segments = 6
		RoomArt._mesh(b, ring, Vector3(0, HIGH, 0), steel, rot)
	RoomWorks._merge(r, [])
	var ball := SphereMesh.new()
	ball.radius = BALL
	ball.height = BALL * 2.0
	ball.radial_segments = 28
	ball.rings = 14
	r._stone = stone(3.2)
	r._ball = RoomArt._mesh(b, ball, Vector3(0, HIGH, 0), r._stone)
	var hoop := TorusMesh.new()
	hoop.inner_radius = CAGE + 0.05
	hoop.outer_radius = CAGE + 0.17
	hoop.rings = 40
	hoop.ring_segments = 8
	r._face = ShaderMaterial.new()
	r._face.shader = preload("res://assets/shaders/ward_ring.gdshader")
	r._face.set_shader_parameter("hot", Vector3(0.98, 0.98, 1.0))
	r._clock = RoomArt._mesh(b, hoop, Vector3(0, HIGH, 0), r._face)
	r._clock.visible = false
	var plate := CylinderMesh.new()
	plate.top_radius = PLATE
	plate.bottom_radius = PLATE
	plate.height = 0.012
	plate.radial_segments = 40
	plate.rings = 0
	r._plate = stone(2.6, PLATE)
	RoomArt._mesh(b, plate, Vector3(0, 0.012, 0), r._plate)
	for m: MeshInstance3D in r.find_children("*", "MeshInstance3D", true, false):
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return r


## The seed's own stuff; across > 0 = a round plate on a floor of that radius.
static func stone(grain: float, across := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/strange_seed.gdshader")
	m.set_shader_parameter("grain", grain)
	if across > 0.0:
		m.set_shader_parameter("flat_way", 1.0)
		m.set_shader_parameter("reach", across)
	return m


## seed = it still has one (FabGear.seedless) and the part stands. gone = how much
## of the time to its going off is over, 0 to 1; below 0 = not armed. All of its
## light comes and goes over DIES seconds, never in one frame.
func follow(seed: bool, gone := -1.0) -> void:
	var on := seed and gone >= 0.0
	var has := 1.0 if seed else 0.0
	var up := 1.0 if on else 0.0
	if not on and _has == has and _awake == up:
		return
	var by := 9.0 if _has < 0.0 else get_process_delta_time() / DIES   # as it stands when you first see it
	_has = move_toward(_has, has, by)
	_awake = move_toward(_awake, up, by)
	if on:
		_gone = clampf(gone, 0.0, 1.0)
	_ball.visible = _has > 0.0
	_ball.scale = Vector3.ONE * maxf(_has, 0.01)
	_plate.set_shader_parameter("lit", _has)
	_clock.visible = _awake > 0.0
	_face.set_shader_parameter("charge", _gone * _awake)
	for m: ShaderMaterial in [_stone, _plate]:
		m.set_shader_parameter("awake", _awake)
		m.set_shader_parameter("armed", _gone)
