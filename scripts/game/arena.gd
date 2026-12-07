extends Node3D
## Phase 0 test arena: a system plane for orientation, a few rocks, one ship
## per player. The host spawns ships; MultiplayerSpawner mirrors them.

const Ship := preload("res://scripts/game/ship.gd")
const TEAM_COLORS := [Color("4fc3f7"), Color("ff8a65"), Color("aed581"), Color("ba68c8")]
const SMOKE_TIMEOUT := 20.0

var _ships: Node3D
var _spawner: MultiplayerSpawner
var _smoke := "--smoke-test" in OS.get_cmdline_user_args()


func _ready() -> void:
	_build_world()
	_ships = Node3D.new()
	_ships.name = "Ships"
	add_child(_ships)
	_spawner = MultiplayerSpawner.new()
	_spawner.name = "ShipSpawner"
	add_child(_spawner)
	_spawner.spawn_path = _spawner.get_path_to(_ships)
	_spawner.spawn_function = _make_ship

	if multiplayer.is_server():
		_spawner.spawn(1)
		multiplayer.peer_connected.connect(func(id): _spawner.spawn(id))
		multiplayer.peer_disconnected.connect(_remove_ship)
	Net.session_failed.connect(func(_r): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))

	if _smoke:
		_run_smoke_test()


func _make_ship(id: int) -> Node:
	var ship := Ship.new()
	var names: Dictionary = Net.players
	ship.setup(id, str(names.get(id, "Pilot %d" % id)), TEAM_COLORS[id % TEAM_COLORS.size()])
	var slot := _ships.get_child_count()
	ship.position = Vector3((slot % 5) * 12.0 - 24.0, 0, 40.0 + (slot / 5) * 12.0)
	return ship


func _remove_ship(id: int) -> void:
	var ship := _ships.get_node_or_null("Ship%d" % id)
	if ship:
		ship.queue_free()


func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("03040a")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("303850")
	e.glow_enabled = true
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 40, 0)
	add_child(sun)

	# The system plane: a faint grid so everyone knows which way is "up".
	var grid := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2000, 2000)
	plane.subdivide_width = 100
	plane.subdivide_depth = 100
	grid.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.5, 1.0, 0.08)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	grid.material_override = gm
	grid.position.y = -20
	add_child(grid)

	var rng := RandomNumberGenerator.new()
	rng.seed = 7  # Same rocks on every machine.
	for i in 40:
		var rock := MeshInstance3D.new()
		var s := SphereMesh.new()
		var r := rng.randf_range(2.0, 9.0)
		s.radius = r
		s.height = r * 2.0 * rng.randf_range(0.6, 1.0)
		rock.mesh = s
		rock.position = Vector3(rng.randf_range(-300, 300), rng.randf_range(-40, 40), rng.randf_range(-300, 0))
		add_child(rock)


## Headless check used by CI: host waits for a second player, client waits
## for its own ship. Exit code 0 = pass.
func _run_smoke_test() -> void:
	var deadline := Time.get_ticks_msec() + int(SMOKE_TIMEOUT * 1000)
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var me := multiplayer.get_unique_id()
		var mine := _ships.get_node_or_null("Ship%d" % me) != null
		if multiplayer.is_server():
			if mine and _ships.get_child_count() >= 2 and Net.players.size() >= 2:
				print("SMOKE PASS host: ", Net.players)
				await get_tree().create_timer(1.0).timeout
				get_tree().quit(0)
				return
		elif mine and _ships.get_child_count() >= 2:
			print("SMOKE PASS client: ", Net.players)
			get_tree().quit(0)
			return
	print("SMOKE FAIL: timed out")
	get_tree().quit(1)
