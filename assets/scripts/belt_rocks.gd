class_name BeltRocks
extends MultiMeshInstance3D
## Lit gravel round the camera when it is near or in a belt (belt_rocks
## shader wraps them with the camera); hidden elsewhere (no cost).

var centre_node: Node3D
var inner := 0.0
var outer := 0.0
const BOX := 1400.0
var split := {}      # a broken planet's bank (BeltField.split_across) is no ring


static func make(f: Dictionary, seed: int, centre: Node3D) -> BeltRocks:
	var n := BeltRocks.new()
	n.name = "BeltRocks"
	n.centre_node = centre
	n.inner = float(f.inner)
	n.outer = float(f.radius)
	WorldArt._load_rocks()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = false
	mm.mesh = WorldArt._rock_meshes[posmod(seed, 4)][0]
	var count := 500 if Quality.low() else 1500
	mm.instance_count = count
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 31 + 5
	for i in count:
		var p := Vector3(rng.randf(), rng.randf(), rng.randf()) * BOX
		# Gravel only (vision r6: what looks solid is solid; big rocks are the
		# galaxy's real ones): 0.4-2.5 m, nothing a ship could mistake for a hazard.
		var r := lerpf(0.4, 2.5, pow(rng.randf(), 2.0))
		var b := Basis(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(), rng.randf() * TAU)
		b = b.scaled(Vector3(r, r * rng.randf_range(0.6, 1.0), r * rng.randf_range(0.7, 1.1)))
		mm.set_instance_transform(i, Transform3D(b, p))
	n.multimesh = mm
	StoneRanks.keep_whole(n)   # its shader lays the stones round the camera
	var m := ShaderMaterial.new()
	m.shader = preload("res://assets/shaders/belt_rocks.gdshader")
	if f.has("split"):
		n.split = f
	m.set_shader_parameter("inner", n.inner if n.split.is_empty() else -1e6)
	m.set_shader_parameter("outer", n.outer if n.split.is_empty() else 1e6)
	m.set_shader_parameter("box", BOX)
	m.set_shader_parameter("seed", float(seed % 1000) * 0.013)
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.top_level = true
	n.custom_aabb = AABB(Vector3.ONE * -1e7, Vector3.ONE * 2e7)
	return n


func _process(_d: float) -> void:
	var mv := PhenomenaArt.main_view(self)
	var cam: Camera3D = mv.get("cam", get_viewport().get_camera_3d())
	if cam == null or centre_node == null or not is_instance_valid(centre_node):
		visible = false
		return
	var c := centre_node.global_position
	var rel := cam.global_position - c
	var rr := Vector2(rel.x, rel.z).length()
	var w := outer - inner
	if not split.is_empty():
		visible = absf(BeltField.split_across(split, rel)) < w * 0.5 + BOX and BeltField.split_past(split, rel) > -BOX and absf(rel.y) < w * 0.1 + BOX
	else:
		visible = rr > inner - BOX and rr < outer + BOX and absf(rel.y) < w * 0.1 + BOX
	if visible:
		global_transform = Transform3D.IDENTITY
		(material_override as ShaderMaterial).set_shader_parameter("centre", c)
