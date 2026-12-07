extends Node3D
## Phase 0 placeholder ship: free 6-axis flight, owned by its player.
## Phase 1 replaces this with host-authoritative, crewed modular ships.

const THRUST := 30.0
const MAX_SPEED := 60.0
const DAMPING := 0.6
const MOUSE_SENS := 0.0025
const ROLL_SPEED := 1.8

var peer_id := 1
var velocity := Vector3.ZERO
var _camera: Camera3D


func setup(id: int, display_name: String, tint: Color) -> void:
	peer_id = id
	name = "Ship%d" % id
	set_multiplayer_authority(id)

	var hull := MeshInstance3D.new()
	var mesh := PrismMesh.new()
	mesh.size = Vector3(2.0, 4.0, 1.0)
	hull.mesh = mesh
	hull.rotation_degrees = Vector3(-90, 0, 0)  # nose points -Z
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.emission_enabled = true
	mat.emission = tint * 0.4
	hull.material_override = mat
	add_child(hull)

	var tag := Label3D.new()
	tag.text = display_name
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position = Vector3(0, 2.2, 0)
	tag.font_size = 48
	add_child(tag)

	var sync := MultiplayerSynchronizer.new()
	var cfg := SceneReplicationConfig.new()
	cfg.add_property(NodePath(".:position"))
	cfg.add_property(NodePath(".:quaternion"))
	sync.replication_config = cfg
	add_child(sync)
	sync.set_multiplayer_authority(id)


func _ready() -> void:
	if is_multiplayer_authority() and DisplayServer.get_name() != "headless":
		_camera = Camera3D.new()
		_camera.position = Vector3(0, 3, 10)
		_camera.far = 20000
		add_child(_camera)
		_camera.make_current()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_object_local(Vector3.UP, -event.relative.x * MOUSE_SENS)
		rotate_object_local(Vector3.RIGHT, -event.relative.y * MOUSE_SENS)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED


func _physics_process(delta: float) -> void:
	if not is_multiplayer_authority():
		return
	var roll := 0.0
	if Input.is_physical_key_pressed(KEY_Q):
		roll += 1.0
	if Input.is_physical_key_pressed(KEY_E):
		roll -= 1.0
	rotate_object_local(Vector3.FORWARD, -roll * ROLL_SPEED * delta)

	var input := Vector3(
		Input.get_axis("move_left", "move_right"),
		Input.get_axis("move_down", "move_up"),
		Input.get_axis("move_forward", "move_back"))
	velocity += basis * input * THRUST * delta
	velocity = velocity.limit_length(MAX_SPEED)
	velocity = velocity.move_toward(Vector3.ZERO, DAMPING * delta * velocity.length())
	position += velocity * delta
	quaternion = quaternion.normalized()
