class_name CruiseLines
extends MultiMeshInstance3D
## Fast travel looks fast (art, vision 29 Dec): thin faint lines of dust stream
## past the ship you are aboard, longer and quicker the faster it flies, along
## the way it TRULY moves, so they tell a drift too. Only you see them. One draw
## call; nothing runs outside fast travel.
## No wider lens, no shaking, no tunnel: G gets motion sick.

const MANY := 120
const FEW := 70           # Graphics Low
const ALPHA := 0.85
const SLOW := 60.0        # m/s of real speed where lines begin
const FAST := 6000.0      # m/s where they are at their longest
const STREAM := Vector2(70.0, 230.0)   # m/s they pass with: the real speed would only flicker
const LENGTH := Vector2(8.0, 48.0)     # m
const COME := 0.6         # s
const GO := 0.5           # s to shorten away
const SH := preload("res://assets/shaders/cruise_lines.gdshader")

var arena: Node
var _k := 0.0             # 0..1 how much they are there
var _pace := 0.0          # 0..1 of the way from SLOW to FAST
var _way := Vector3.FORWARD
var _shift := Vector3.ZERO
var _last := Vector3.INF
var _mat := ShaderMaterial.new()


func _ready() -> void:
	top_level = true
	visible = false
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_mat.shader = SH
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = q
	multimesh.instance_count = MANY
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in MANY:
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(rng.randf(), rng.randf(), rng.randf())))
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -1.0e6, Vector3.ONE * 2.0e6)


func _process(delta: float) -> void:
	var me: Dictionary = arena.crew.get(multiplayer.get_unique_id(), {}) if multiplayer.has_multiplayer_peer() else {}
	var s = arena.ships.get(me.get("ship", 0) if me.get("ship", 0) != 0 else me.get("walk", 0))
	var there: bool = s != null and is_instance_valid(s) and s.alive
	var on: bool = there and s.cruise_state in [1, 2] and s.velocity.length() > SLOW
	_k = move_toward(_k, 1.0 if on else 0.0, delta / (COME if on else GO))
	if _k <= 0.0 or not there:
		_k = 0.0
		visible = false
		return
	var v: Vector3 = s.velocity
	if v.length() > 1.0:
		_way = v.normalized()
	if on:
		_pace = clampf(log(maxf(v.length(), SLOW) / SLOW) / log(FAST / SLOW), 0.0, 1.0)
	var r: float = s.radius
	var box := Vector3.ONE * (55.0 + r * 3.0)
	_shift -= _way * lerpf(STREAM.x, STREAM.y, _pace) * (1.0 + r / 40.0) * delta
	_shift = Vector3(fposmod(_shift.x, box.x * 2.0), fposmod(_shift.y, box.y * 2.0), fposmod(_shift.z, box.z * 2.0))
	visible = true
	multimesh.visible_instance_count = FEW if Quality.low() else MANY
	_mat.set_shader_parameter("ship", Smooth.pos(s))
	_mat.set_shader_parameter("way", _way)
	_mat.set_shader_parameter("shift", _shift)
	_mat.set_shader_parameter("box", box)
	_mat.set_shader_parameter("len", lerpf(LENGTH.x, LENGTH.y, _pace) * (1.0 + r / 40.0) * _k)
	_mat.set_shader_parameter("free_r", r * 1.3)
	_mat.set_shader_parameter("strength", ALPHA * _k * lerpf(0.5, 1.0, _pace))
