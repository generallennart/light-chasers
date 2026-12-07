extends Node3D
## Phase 1 combat arena. Two teams, each with a Corvette and a Frigate.
## Players take seats (helm or gunner); empty seats are run by bots.
## The host simulates ships, projectiles, damage and respawns; clients draw
## and send their inputs.

const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const Controller := preload("res://scripts/combat/player_controller.gd")
const Bot := preload("res://scripts/combat/bot.gd")

const TEAM_SPAWNS := [Vector3(0, 0, 160), Vector3(0, 0, -160)]
const TEAM_YAW := [0.0, PI]
const FLEET := ["Vanguard", "Ranger"]
const SMOKE_TIMEOUT := 90.0

var ships: Dictionary = {}          # ship_id -> ship node
## peer_id -> {"team": int, "ship": int, "seat": String, "dead": float}
var crew: Dictionary = {}
var bots_enabled := true

var _ships_root: Node3D
var _fx_root: Node3D
var _spawner: MultiplayerSpawner
var _next_ship_id := 1
var _next_proj_id := 1
var _projectiles: Dictionary = {}   # id -> {pos, vel, weapon, team, owner, life, hp, target}
var _proj_nodes: Dictionary = {}    # id -> MeshInstance3D (all peers)
var _rebuild_queue: Array = []      # [{team, design, at}]
var _time := 0.0
var _log_file: FileAccess
var _smoke := "--smoke-test" in OS.get_cmdline_user_args()
var _smoke_hits := 0
var _smoke_max_crew := 0
var _first_hit: Dictionary = {}   # ship_id -> time of first hit taken
var controller: Node


func _ready() -> void:
	_build_world()
	_ships_root = Node3D.new()
	_ships_root.name = "Ships"
	add_child(_ships_root)
	_fx_root = Node3D.new()
	_fx_root.name = "Fx"
	add_child(_fx_root)
	_spawner = MultiplayerSpawner.new()
	_spawner.name = "ShipSpawner"
	add_child(_spawner)
	_spawner.spawn_path = _spawner.get_path_to(_ships_root)
	_spawner.spawn_function = _make_ship

	controller = Controller.new()
	controller.name = "Controller"
	add_child(controller)
	controller.arena = self

	Net.session_failed.connect(func(_r): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	if multiplayer.is_server():
		_open_log()
		for t in 2:
			for d in FLEET:
				_spawn_ship(t, d)
		_add_crew(1)
		multiplayer.peer_connected.connect(_add_crew)
		multiplayer.peer_disconnected.connect(_remove_crew)
	if _smoke:
		_run_smoke_test()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sim="):
			get_tree().create_timer(float(a.trim_prefix("--sim=")), true, true).timeout.connect(func(): get_tree().quit(0))


# --- Ships --------------------------------------------------------------------

func _spawn_ship(team: int, design: String) -> void:
	var slot := FLEET.find(design)
	var pos: Vector3 = TEAM_SPAWNS[team] + Vector3((slot - 0.5) * 40.0, 0, 0)
	_spawner.spawn({"id": _next_ship_id, "team": team, "design": design, "pos": pos, "yaw": TEAM_YAW[team]})
	_next_ship_id += 1


func _make_ship(data: Dictionary) -> Node:
	var ship := CombatShip.new()
	ship.setup(data)
	ships[ship.ship_id] = ship
	ship.tree_exiting.connect(func(): ships.erase(ship.ship_id))
	if multiplayer.is_server():
		ship.destroyed.connect(_on_ship_destroyed)
	return ship


func _on_ship_destroyed(ship: Node) -> void:
	var ttk: float = _time - _first_hit.get(ship.ship_id, _time)
	log_event("time_to_kill", {"ship": ship.display_name(), "team": ship.team, "seconds": snappedf(ttk, 0.1)})
	_explode.rpc(ship.global_position, ship.radius)
	for peer in crew:
		if crew[peer].ship == ship.ship_id:
			crew[peer].dead = Defs.RESPAWN_TIME
			crew[peer].ship = 0
			crew[peer].seat = ""
	_sync_crew.rpc(crew)
	_rebuild_queue.append({"team": ship.team, "design": ship.design_name, "at": _time + Defs.SHIP_REBUILD_TIME})
	get_tree().create_timer(2.0).timeout.connect(func():
		if is_instance_valid(ship):
			ship.queue_free())


# --- Crew and seats -------------------------------------------------------------

func _add_crew(peer: int) -> void:
	var counts := [0, 0]
	for p in crew:
		counts[crew[p].team] += 1
	var team := 0 if counts[0] <= counts[1] else 1
	crew[peer] = {"team": team, "ship": 0, "seat": "", "dead": 0.0}
	_seat_anywhere(peer)
	log_event("join", {"peer": peer, "team": team})
	_sync_crew.rpc(crew)


func _remove_crew(peer: int) -> void:
	crew.erase(peer)
	_sync_crew.rpc(crew)


func seat_taken(ship_id: int, seat: String) -> bool:
	for p in crew:
		if crew[p].ship == ship_id and crew[p].seat == seat:
			return true
	return false


func _seat_anywhere(peer: int) -> bool:
	var team: int = crew[peer].team
	for seat_rank in ["helm", "gun1", "gun2"]:
		for id in _sorted_ship_ids():
			var s = ships[id]
			if s.team == team and s.alive and seat_rank in s.seats() and not seat_taken(id, seat_rank):
				crew[peer].ship = id
				crew[peer].seat = seat_rank
				return true
	return false


func _sorted_ship_ids() -> Array:
	var ids := ships.keys()
	ids.sort()
	return ids


@rpc("any_peer", "reliable")
func request_seat(ship_id: int, seat: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	if not crew.has(peer) or crew[peer].dead > 0.0:
		return
	var s = ships.get(ship_id)
	if s == null or not s.alive or s.team != crew[peer].team or not seat in s.seats() or seat_taken(ship_id, seat):
		return
	crew[peer].ship = ship_id
	crew[peer].seat = seat
	_sync_crew.rpc(crew)


@rpc("authority", "call_local", "reliable")
func _sync_crew(data: Dictionary) -> void:
	crew = data


@rpc("any_peer", "unreliable_ordered")
func submit_input(ship_id: int, seat: String, input: Dictionary) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	if not crew.has(peer) or crew[peer].ship != ship_id or crew[peer].seat != seat:
		return
	var s = ships.get(ship_id)
	if s:
		s.inputs[seat] = input


# --- Host loop ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_step_projectile_visuals(delta)
	if not multiplayer.is_server():
		return
	_time += delta
	for id in ships:
		var s = ships[id]
		for seat in s.seats():
			if not seat_taken(id, seat):
				s.inputs[seat] = Bot.think(s, seat, self) if bots_enabled else {}
		s.simulate(delta, self)
	_step_projectiles(delta)
	_step_respawns(delta)


func _step_respawns(delta: float) -> void:
	var changed := false
	for peer in crew:
		if crew[peer].dead > 0.0:
			crew[peer].dead -= delta
			if crew[peer].dead <= 0.0:
				crew[peer].dead = 0.0
				if not _seat_anywhere(peer):
					crew[peer].dead = 1.0  # No free seat yet: try again shortly.
				changed = true
	for r in _rebuild_queue.duplicate():
		if _time >= r.at:
			_rebuild_queue.erase(r)
			_spawn_ship(r.team, r.design)
			log_event("ship_rebuilt", {"team": r.team, "design": r.design})
	if changed:
		_sync_crew.rpc(crew)


# --- Projectiles ----------------------------------------------------------------

func fire(ship: Node, weapon: String, pos: Vector3, vel: Vector3) -> void:
	var w: Dictionary = Defs.WEAPONS[weapon]
	var id := _next_proj_id
	_next_proj_id += 1
	var target := 0
	if w.has("homing"):
		target = _nearest_enemy(ship.team, pos)
	_projectiles[id] = {"pos": pos, "vel": vel, "weapon": weapon, "team": ship.team,
		"owner": ship.ship_id, "life": w.range / w.speed, "hp": w.get("hp", 0.0), "target": target}
	_spawn_proj_visual.rpc(id, weapon, pos, vel, target)


func _nearest_enemy(team: int, pos: Vector3) -> int:
	var best := 0
	var best_d := INF
	for id in ships:
		var s = ships[id]
		if s.team != team and s.alive:
			var d: float = s.global_position.distance_squared_to(pos)
			if d < best_d:
				best_d = d
				best = id
	return best


func _step_projectiles(delta: float) -> void:
	for id in _projectiles.keys():
		var p: Dictionary = _projectiles[id]
		var w: Dictionary = Defs.WEAPONS[p.weapon]
		_home(p, w, delta)
		var from: Vector3 = p.pos
		var to: Vector3 = from + p.vel * delta
		p.pos = to
		p.life -= delta
		var hit := false
		for sid in ships:
			var s = ships[sid]
			if s.team == p.team or not s.alive:
				continue
			var closest := Geometry3D.get_closest_point_to_segment(s.global_position, from, to)
			var dist := closest.distance_to(s.global_position)
			if s.shield_up() and dist <= s.shield_radius():
				_first_hit[sid] = _first_hit.get(sid, _time)
				s.damage_shield(w.damage * w.dmg_vs_shield)
				_hit_fx.rpc(closest, true)
				log_event("hit", {"weapon": p.weapon, "on": "shield", "ship": s.display_name()})
				hit = true
			elif dist <= s.radius:
				var m: int = s.raycast_module(from, to)
				if m >= 0:
					_first_hit[sid] = _first_hit.get(sid, _time)
					s.damage_module(m, w.damage, w.splash, self)
					_hit_fx.rpc(closest, false)
					log_event("hit", {"weapon": p.weapon, "on": s.types[m], "ship": s.display_name()})
					_smoke_hits += 1
					hit = true
			if hit:
				break
		if hit or p.life <= 0.0 or (w.has("hp") and p.hp <= 0.0):
			_projectiles.erase(id)
			_end_proj_visual.rpc(id)


func _home(p: Dictionary, w: Dictionary, delta: float) -> void:
	if not w.has("homing") or not ships.has(p.target):
		return
	var t = ships[p.target]
	var want: Vector3 = (t.global_position - p.pos).normalized() * w.speed
	p.vel = p.vel.lerp(want, clampf(w.homing * delta, 0.0, 1.0))


## Point defence: shoots the nearest enemy rocket in range. Returns true if it fired.
func point_defense(ship: Node, module: int) -> bool:
	var origin: Vector3 = ship.global_transform * Vector3(ship.cells[module])
	for id in _projectiles:
		var p: Dictionary = _projectiles[id]
		if p.team != ship.team and p.weapon == "rocket" and origin.distance_to(p.pos) < Defs.PD_RANGE:
			p.hp -= 4.0
			_tracer_fx.rpc(origin, p.pos)
			return true
	return false


# --- Visual effects (all peers) ---------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _spawn_proj_visual(id: int, weapon: String, pos: Vector3, vel: Vector3, target: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var w: Dictionary = Defs.WEAPONS[weapon]
	var m := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.12 if weapon == "laser" else 0.25
	mesh.height = 2.4 if weapon == "laser" else 0.9
	m.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = w.color
	mat.emission_enabled = true
	mat.emission = w.color
	mat.emission_energy_multiplier = 3.0
	m.material_override = mat
	m.position = pos
	m.set_meta("vel", vel)
	m.set_meta("weapon", weapon)
	m.set_meta("target", target)
	_fx_root.add_child(m)
	_proj_nodes[id] = m


@rpc("authority", "call_local", "reliable")
func _end_proj_visual(id: int) -> void:
	var m = _proj_nodes.get(id)
	if m:
		m.queue_free()
		_proj_nodes.erase(id)


func _step_projectile_visuals(delta: float) -> void:
	for id in _proj_nodes:
		var m: MeshInstance3D = _proj_nodes[id]
		var vel: Vector3 = m.get_meta("vel")
		var w: Dictionary = Defs.WEAPONS[m.get_meta("weapon")]
		if w.has("homing") and ships.has(m.get_meta("target")):
			var want: Vector3 = (ships[m.get_meta("target")].global_position - m.position).normalized() * w.speed
			vel = vel.lerp(want, clampf(w.homing * delta, 0.0, 1.0))
			m.set_meta("vel", vel)
		m.position += vel * delta
		if vel.length() > 0.1 and absf(vel.normalized().dot(Vector3.UP)) < 0.99:
			m.look_at(m.position + vel, Vector3.UP)
			m.rotate_object_local(Vector3.RIGHT, PI / 2)


@rpc("authority", "call_local", "unreliable")
func _hit_fx(pos: Vector3, on_shield: bool) -> void:
	_flash(pos, Color(0.6, 0.5, 1.0) if on_shield else Color(1.0, 0.6, 0.2), 1.2, 0.18)


@rpc("authority", "call_local", "reliable")
func _explode(pos: Vector3, size: float) -> void:
	_flash(pos, Color(1.0, 0.7, 0.3), size * 1.6, 1.2)


@rpc("authority", "call_local", "unreliable")
func _tracer_fx(a: Vector3, b: Vector3) -> void:
	_flash(b, Color(0.5, 1.0, 0.9), 0.6, 0.12)


func _flash(pos: Vector3, color: Color, size: float, time: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var m := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = size
	s.height = size * 2.0
	m.mesh = s
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	m.material_override = mat
	m.position = pos
	_fx_root.add_child(m)
	var tw := create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, time)
	tw.parallel().tween_property(m, "scale", Vector3.ONE * 1.8, time)
	tw.tween_callback(m.queue_free)


# --- Fight log --------------------------------------------------------------------

func _open_log() -> void:
	DirAccess.make_dir_recursive_absolute("user://fight_logs")
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	_log_file = FileAccess.open("user://fight_logs/%s.jsonl" % stamp, FileAccess.WRITE)


func log_event(kind: String, data: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	data["t"] = snappedf(_time, 0.01)
	data["event"] = kind
	if _log_file:
		_log_file.store_line(JSON.stringify(data))
	if kind != "hit":
		print("[fight] ", JSON.stringify(data))


# --- World ------------------------------------------------------------------------

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("03040a")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("39425c")
	e.glow_enabled = true
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 40, 0)
	add_child(sun)

	var grid := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(3000, 3000)
	grid.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.5, 1.0, 0.06)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	grid.material_override = gm
	grid.position.y = -30
	add_child(grid)

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 60:
		var rock := MeshInstance3D.new()
		var s := SphereMesh.new()
		var r := rng.randf_range(2.0, 10.0)
		s.radius = r
		s.height = r * 2.0 * rng.randf_range(0.6, 1.0)
		rock.mesh = s
		rock.position = Vector3(rng.randf_range(-400, 400), rng.randf_range(-60, 60), rng.randf_range(-400, 400))
		if rock.position.length() > 60:
			add_child(rock)


# --- Smoke test -------------------------------------------------------------------

## CI check: bots must land hits and destroy a module within the time limit,
## and a joining client must get a seat.
func _run_smoke_test() -> void:
	var deadline := Time.get_ticks_msec() + int(SMOKE_TIMEOUT * 1000)
	var destroyed_modules := 0
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var me := multiplayer.get_unique_id()
		if multiplayer.is_server():
			destroyed_modules = 0
			for id in ships:
				for v in ships[id].hp:
					if v <= 0.0:
						destroyed_modules += 1
			_smoke_max_crew = maxi(_smoke_max_crew, crew.size())
			if _smoke_max_crew >= 2 and _smoke_hits >= 10 and destroyed_modules >= 1:
				print("SMOKE PASS host: crew=%d hits=%d broken_modules=%d" % [_smoke_max_crew, _smoke_hits, destroyed_modules])
				await get_tree().create_timer(1.0).timeout
				get_tree().quit(0)
				return
		elif crew.has(me) and crew[me].seat != "" and ships.size() >= 4:
			print("SMOKE PASS client: seat=%s on ship %d" % [crew[me].seat, crew[me].ship])
			get_tree().quit(0)
			return
	print("SMOKE FAIL: hits=%d broken_modules=%d crew=%d" % [_smoke_hits, destroyed_modules, _smoke_max_crew])
	get_tree().quit(1)
