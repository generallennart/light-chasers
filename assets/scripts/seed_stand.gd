class_name SeedStand
extends Node3D
## The strange seeder's room: the seed in the middle, a near-black ball split by
## white cracks in a cage of three rings (the thing a fabricator makes, FabArt),
## held up by four claws. The cracks have run on into the plate under it. When
## its seed is spent the cage is empty: the rings are its outline.

const HIGH := 1.18        # m from the floor to its middle
const BALL := 0.46
const CAGE := 0.60
const PLATE := 1.62       # radius of the cracked plate on the floor

var _ball: MeshInstance3D
var _plate: ShaderMaterial
var _shown := -1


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
	r._ball = RoomArt._mesh(b, ball, Vector3(0, HIGH, 0), stone(3.2))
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


## seed = it still has one (FabGear.seedless) and the part stands.
func follow(seed: bool) -> void:
	if int(seed) == _shown:
		return
	_shown = int(seed)
	_ball.visible = seed
	_plate.set_shader_parameter("lit", 1.0 if seed else 0.0)
