extends Node3D
## Phase 1 combat arena. Two teams, each with a Corvette and a Frigate.
## Players take seats (helm or gunner); empty seats are run by bots.
## The host simulates ships, projectiles, damage and respawns; clients draw
## and send their inputs.

const CombatShip := preload("res://scripts/combat/combat_ship.gd")
const Controller := preload("res://scripts/combat/player_controller.gd")
const Bot := preload("res://scripts/combat/bot.gd")
const Interior := preload("res://scripts/interior/interior.gd")
const Hazards := preload("res://scripts/interior/hazards.gd")

## A grapple hook let go (every peer): ship id, launcher and bite points,
## ShipSystems.HookFree reason (art draws the snap / release).
signal hook_freed(ship_id: int, from: Vector3, to: Vector3, why: int)
const TEAM_SPAWNS := [Vector3(0, 0, 220), Vector3(0, 0, -220)]
const TEAM_YAW := [0.0, PI]
## Fleets come from the scenario the host picked (scripts/builder/scenarios.gd).
var fleets: Array = []
const SMOKE_TIMEOUT := 90.0

var ships: Dictionary = {}          # ship_id -> ship node
var rocks: Array = []               # [position, radius]
## Parallel to rocks (galaxy matches): the mesh (or null) and
## {"system", "material", "amount", "max_amount", "size", "pocket", "kind"}.
var rock_nodes: Array = []
var rock_info: Array = []
## Galaxy matches: [{pos, radius, material, amount, system}] (no collision).
var gas_clouds: Array = []
## Galaxy matches (scripts/galaxy, scripts/match); null in test scenarios.
var galaxy: Node
var match_rules: Node
## The economy (scripts/economy/economy.gd) when switched on, else null.
var economy: Node = null
## Ship storage and items in hand (scripts/economy/storage.gd), every match.
var storage: Node = null
## Team pings: [{team, pos (world) or ship+local, label, until}]
var pings: Array = []
## peer_id -> {"team", "ship" (seated ship or 0), "seat", "walk" (ship walked on or 0), "hp", "dead"}
var crew: Dictionary = {}

var _ships_root: Node3D
var _fx_root: Node3D
var _world_mood := "common"
var _spawner: MultiplayerSpawner
var _next_ship_id := 1
var _next_proj_id := 1
var _projectiles: Dictionary = {}   # id -> {pos, vel, weapon, team, owner, life, hp, target}
var _proj_nodes: Dictionary = {}    # id -> MeshInstance3D (all peers)
var _rebuild_queue: Array = []      # [{team, design, slot, at}]
var _time := 0.0
var _log_file: FileAccess
var _smoke := "--smoke-test" in OS.get_cmdline_user_args()
var _smoke_hits := 0
## Balance sims: shots stopped by shields and by rocks.
var sim_shield_hits := 0
## Docking spikes holding two ships together (Boarding, host); docks_view is
## the synced [ship_id, tile] ends every peer sees.
var docks: Array = []
var docks_view: Array = []
var sim_rock_hits := 0
var sim_fired := {}
var _smoke_max_crew := 0
var _first_hit: Dictionary = {}   # ship_id -> time of first hit taken
var controller: Node
## The tutorial director (scripts/tutorial/tutorial.gd) when Net.settings.tutorial >= 0, else null.
var tutorial: Node = null


func _exit_tree() -> void:
	Smooth.enable(self, false)


func _ready() -> void:
	Gunnery.arena = self
	# Ships draw interpolated between physics ticks (host/offline; clients get
	# positions from the network, off the tick). --no-smooth turns it off.
	Smooth.enable(self, not "--no-smooth" in OS.get_cmdline_user_args())
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--motion-log")):
		var ml: Node = load("res://scripts/dev/motion_log.gd").new()
		ml.arena = self
		add_child(ml)
	GameSettings.load_settings()   # camera shake on/off for CameraShake
	if DisplayServer.get_name() != "headless":
		# First child on purpose: it sees Esc after every other panel (game_menu.gd).
		var gm: Node = GameMenu.new()
		gm.name = "GameMenu"
		add_child(gm)
	if multiplayer.is_server() and int(Net.settings.get("tutorial", -1)) >= 0:
		# Flight School: one scripted scenario in a real (offline) galaxy match
		# that carries on as free play (scripts/tutorial/tutorial.gd).
		tutorial = load("res://scripts/tutorial/tutorial.gd").new()
		tutorial.name = "Tutorial"
		tutorial.arena = self
		tutorial.configure(Net.settings)
	if multiplayer.is_server() or Net.settings_received:
		_build_for_mode()
	else:
		# A joining player builds the world once the host's settings say
		# whether this is a galaxy match or a test fight.
		Net.settings_changed.connect(func(_n): _build_for_mode(), CONNECT_ONE_SHOT)
	_ships_root = Node3D.new()
	_ships_root.name = "Ships"
	add_child(_ships_root)
	if DisplayServer.get_name() != "headless":
		var shake_late: Node = load("res://scripts/combat/camera_shake.gd").new()
		shake_late.process_priority = 1000
		var shake_early: Node = load("res://scripts/combat/camera_shake.gd").new()
		shake_early.late = false
		shake_early.partner = shake_late
		shake_early.process_priority = -1000
		add_child(shake_late)
		add_child(shake_early)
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
	controller.arena = self  # before add_child: its _ready builds panels that need it
	add_child(controller)

	Net.session_failed.connect(func(_r): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	if multiplayer.is_server():
		_open_log()
		if match_rules:
			match_rules.setup_host()
			if tutorial:
				add_child(tutorial)
				tutorial.setup_host()   # its own ship, before the player is seated
		else:
			fleets = Scenarios.fleets(Net.settings)
			for t in 2:
				for k in fleets[t].size():
					_spawn_ship(t, fleets[t][k], k)
		# --spectate: the host takes no seat, so bot-vs-bot sims are fair.
		if not "--spectate" in OS.get_cmdline_user_args():
			_add_crew(1)
			_lab_place.call_deferred()
			# Test Lab: spawn any ship, free (G 2026-12-11).
			if Net.settings.has("lab_seat"):
				var sp: Node = load("res://scripts/builder/lab_spawn_panel.gd").new()
				sp.arena = self
				add_child(sp)
		multiplayer.peer_connected.connect(_add_crew)
		multiplayer.peer_disconnected.connect(_remove_crew)
	if _smoke:
		_run_smoke_test()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_take_screenshots(a.trim_prefix("--shot="))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--playtest="):
			var pt: Node = load("res://scripts/dev/qa_session.gd" if a == "--playtest=qa" else ("res://scripts/dev/showcase.gd" if a == "--playtest=showcase" else ("res://scripts/dev/tangle_tour.gd" if a == "--playtest=tangle_tour" else "res://scripts/dev/playtest.gd"))).new()
			pt.arena = self
			add_child(pt)
	Quality.apply_viewport(get_viewport())
	add_child(SkyBaker.new())   # Graphics Medium/Low: the sky baked once per system
	if Quality.show_fps and DisplayServer.get_name() != "headless":
		_add_fps_label()
	if DisplayServer.get_name() != "headless":
		_watch_frame_rate()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf="):
			var pp: Node = load("res://scripts/dev/perf_probe.gd").new()
			pp.arena = self
			pp.out_path = a.trim_prefix("--perf=")
			add_child(pp)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--galaxy-shot=") and match_rules:
			match_rules.take_galaxy_shots(a.trim_prefix("--galaxy-shot="))
	if "--galaxy-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_galaxy_test()
	if "--ejump-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_ejump_test()
	if "--sun-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_sun_test()
	if ("--cruise-test" in OS.get_cmdline_user_args() or "--cruise-clip" in OS.get_cmdline_user_args() or "--jump-clip" in OS.get_cmdline_user_args()) and match_rules:
		match_rules.run_cruise_test()
	if "--hangar-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_hangar_test()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--camp-bench=") and match_rules:
			match_rules.run_camp_bench(a.trim_prefix("--camp-bench="))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--vault-bench=") and match_rules:
			match_rules.run_vault_bench(a.trim_prefix("--vault-bench="))
		if a.begins_with("--storm-bench=") and match_rules:
			match_rules.run_storm_bench(a.trim_prefix("--storm-bench="))
		if a.begins_with("--scale-shots=") and match_rules:
			var ss: Node = load("res://scripts/dev/scale_shots.gd").new()
			ss.arena = self
			ss.prefix = a.trim_prefix("--scale-shots=")
			add_child(ss)
		if a.begins_with("--variety-bench") and match_rules:
			var vb: Node = load("res://scripts/dev/variety_bench.gd").new()
			vb.arena = self
			vb.only = a.trim_prefix("--variety-bench").trim_prefix("=")
			add_child(vb)
	if "--crew-test" in OS.get_cmdline_user_args():
		_run_crew_test()
	if "--shake-test" in OS.get_cmdline_user_args():
		var sht: Node = load("res://scripts/dev/shake_test.gd").new()
		sht.arena = self
		add_child(sht)
	if "--systems-test" in OS.get_cmdline_user_args():
		var st: Node = load("res://scripts/dev/systems_test.gd").new()
		st.arena = self
		add_child(st)
	if "--arc-report" in OS.get_cmdline_user_args() or "--design-audit" in OS.get_cmdline_user_args():
		load("res://scripts/dev/weapons_test.gd").arc_report(self)
		get_tree().quit(1 if get_meta("audit_failed", false) else 0)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--duel-sim="):
			var ds: Node = load("res://scripts/dev/duel_sim.gd").new()
			ds.arena = self
			add_child(ds)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--boost-clip")):
		var bc: Node = load("res://scripts/dev/boost_clip.gd").new()
		bc.arena = self
		add_child(bc)
	if "--weapons-test" in OS.get_cmdline_user_args():
		var wt: Node = load("res://scripts/dev/weapons_test.gd").new()
		wt.arena = self
		add_child(wt)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sim="):
			get_tree().create_timer(float(a.trim_prefix("--sim=")), true, true).timeout.connect(func(): get_tree().quit(0))


## Menu "FPS" box: frames per second and the worst frame of the last second.
func _add_fps_label() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 120
	add_child(layer)
	var l := Label.new()
	l.position = Vector2(6, 2)
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.75, 1.0, 0.75, 0.85))
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 3)
	layer.add_child(l)
	var worst := [0.0, 0.0]   # worst frame this second, shown
	var t := Timer.new()
	t.wait_time = 0.5
	t.autostart = true
	layer.add_child(t)
	get_tree().process_frame.connect(func():
		worst[0] = maxf(worst[0], get_process_delta_time()))
	t.timeout.connect(func():
		l.text = "%d FPS  worst %d ms  (%s)" % [Engine.get_frames_per_second(), roundi(worst[0] * 1000.0), Quality.NAMES[Quality.level]]
		worst[0] = 0.0)


## Running slow (under 28 FPS for 30 s in a row) on Medium or High: say once
## that Graphics: Low exists, so friends on laptops find it.
func _watch_frame_rate() -> void:
	var test := "--slow-hint-test" in OS.get_cmdline_user_args()   # screenshots
	if Engine.get_write_movie_path() != "" and not test:
		return   # recordings run slow on purpose; the hint would sit in every clip
	var slow := [99 if test else 0]
	var t := Timer.new()
	t.wait_time = 5.0
	t.autostart = true
	add_child(t)
	t.timeout.connect(func():
		if not test and (Quality.low() or _time < 20.0 and multiplayer.is_server()):
			slow[0] = 0
			return
		slow[0] = slow[0] + 1 if Engine.get_frames_per_second() < 28 or test else 0
		if slow[0] < 6:
			return
		t.queue_free()
		var layer := CanvasLayer.new()
		layer.layer = 119
		add_child(layer)
		var l := Label.new()
		l.text = "Running slow (%d FPS). Main menu > Graphics: Low makes the game smoother." % Engine.get_frames_per_second()
		l.add_theme_font_size_override("font_size", 16)
		l.add_theme_color_override("font_color", Color(1.0, 0.92, 0.6))
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 4)
		l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		l.position.y = 40.0
		l.grow_horizontal = Control.GROW_DIRECTION_BOTH
		layer.add_child(l)
		get_tree().create_timer(14.0).timeout.connect(layer.queue_free))


# --- Ships --------------------------------------------------------------------

func _spawn_ship(team: int, design: String, slot: int) -> void:
	var d := DesignLib.get_design(design)
	# Side by side, spaced by the biggest ship of the fleet.
	var n: int = fleets[team].size()
	var gap := 40.0 * CombatShip.CELL
	for other in fleets[team]:
		gap = maxf(gap, (DesignLib.get_design(other).cells.size() * 0.35 + 30.0) * CombatShip.CELL)
	var pos: Vector3 = TEAM_SPAWNS[team] + Vector3((slot - (n - 1) * 0.5) * gap, 0, 0)
	var sg := start_gap()
	if sg > 0.0:
		# Dev flag --start-gap=M (weapons sims): fleets exactly M metres apart.
		pos = TEAM_SPAWNS[team].normalized() * sg * 0.5 + Vector3((slot - (n - 1) * 0.5) * gap, 0, 0)
	else:
		# Fights open a few ship lengths apart (vision 2026-12-10, knob
		# "duel_half_gap", m from the centre): ships read as ships, not dots.
		# 35 = ~70 m, where BotBrain.preferred_range holds corvettes (vision
		# r4: 2-2.5 lengths). Fleets of several keep room for their spacing.
		var half: float = float(Net.settings.get("duel_half_gap", 35.0))
		if n > 1:
			half = maxf(half, gap * 0.6)
		pos.z = signf(TEAM_SPAWNS[team].z) * minf(absf(TEAM_SPAWNS[team].z), half)
	spawn_design(team, design, pos, TEAM_YAW[team], slot, d)


## Dev/look checks: --start-gap=M starts the two fleets M metres apart
## (default 440 m, TEAM_SPAWNS). 0 = default.
static func start_gap() -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--start-gap="):
			return maxf(0.0, float(a.trim_prefix("--start-gap=")))
	return 0.0


## Host: puts a ship of a design into the world. Returns its id. data = the
## design dictionary (default: the named design).
func spawn_design(team: int, design: String, pos: Vector3, yaw: float, slot := 0, data := {}) -> int:
	var id := _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": id, "team": team, "design": design, "design_data": data if not data.is_empty() else DesignLib.get_design(design),
		"slot": slot, "pos": pos, "yaw": yaw})
	return id


## Galaxy matches: a ship at an exact place (design_data may be {} to use
## the named design). Returns its id.
func spawn_ship_at(team: int, design: String, design_data: Dictionary, pos: Vector3, yaw: float) -> int:
	var d := design_data if not design_data.is_empty() else DesignLib.get_design(design)
	var id := _next_ship_id
	_spawner.spawn({"id": id, "team": team, "design": design, "design_data": d, "slot": 0, "pos": pos, "yaw": yaw})
	_next_ship_id += 1
	return id


## Test Lab (G 2026-12-16: "in an essentially free build mode you should be
## able to just spawn ships freely"). The spawn panel (builder,
## lab_spawn_panel.gd) calls these on the host. Lab ships are marked with
## meta "lab_crew": they never rebuild, never leave salvage or count toward
## match results, and their crew is what the panel asked for:
## "empty" (nobody aboard, nothing runs), "idle" (bots keep it running and
## repaired but never fly or shoot), "hostile" (bots fight like any bot).
const LAB_NOBODY_TEAM := 10   # a side of its own that no rule counts

func lab_spawn(design: String, side: String, crew_mode: String, pos: Vector3, yaw: float) -> int:
	if not multiplayer.is_server() or DesignLib.get_design(design).is_empty():
		return 0
	var mine := int(crew.get(multiplayer.get_unique_id(), {}).get("team", 0))
	var t := mine
	if side == "enemy":
		t = (mine + 1) % maxi(2, team_count())
	elif side == "nobody":
		t = LAB_NOBODY_TEAM
	var id := spawn_design(t, design, pos, yaw, 0, DesignLib.get_design(design))
	var s = ships.get(id)
	if s:
		s.set_meta("lab_crew", crew_mode if crew_mode in ["empty", "idle", "hostile"] else "empty")
	log_event("lab_spawn", {"design": design, "team": t, "crew": crew_mode, "id": id})
	return id


## Removes every lab ship nobody is standing or sitting in. Returns how many.
func lab_remove_spawned() -> int:
	if not multiplayer.is_server():
		return 0
	var n := 0
	for id in ships.keys():
		var s = ships[id]
		if s.has_meta("lab_crew") and not _has_human(id):
			ships.erase(id)
			s.queue_free()
			n += 1
	log_event("lab_remove", {"count": n})
	return n


static func lab_crew(s: Node) -> String:
	return str(s.get_meta("lab_crew", "")) if s != null else ""


## Rocks that can matter near a point (galaxy maps hold hundreds, so ships
## and shots only look at their own grid cell). Test arenas: all rocks.
const ROCK_CELL := 600.0
const ROCK_MARGIN := 400.0
var _rock_grid: Dictionary = {}
var _rock_grid_size := -1

func rocks_near(pos: Vector3) -> Array:
	if galaxy == null:
		return rocks
	var extra: Array = []
	if galaxy.phenomena:
		# Moving rocks (drifters, fast runners) and huge bodies (stars, worlds,
		# shell plates, comets) are not in the grid: checked directly.
		for i in galaxy.phenomena.movers():
			if pos.distance_to(rocks[i][0]) < ROCK_CELL + ROCK_MARGIN:
				extra.append(rocks[i])
		extra.append_array(galaxy.phenomena.bodies_near(pos))
	if _rock_grid_size != rocks.size():
		_rock_grid.clear()
		_rock_grid_size = rocks.size()
		for gi in rocks.size():
			var rk: Array = rocks[gi]
			if gi < rock_info.size() and rock_info[gi].get("motion", false):
				continue   # moving rocks are checked directly (see above)
			var r: float = rk[1] + ROCK_MARGIN
			var lo := Vector3i(((rk[0] - Vector3.ONE * r) / ROCK_CELL).floor())
			var hi := Vector3i(((rk[0] + Vector3.ONE * r) / ROCK_CELL).floor())
			for x in range(lo.x, hi.x + 1):
				for y in range(lo.y, hi.y + 1):
					for z in range(lo.z, hi.z + 1):
						var k := Vector3i(x, y, z)
						if not _rock_grid.has(k):
							_rock_grid[k] = []
						_rock_grid[k].append(rk)
	var cell: Array = _rock_grid.get(Vector3i((pos / ROCK_CELL).floor()), [])
	if extra.is_empty():
		return cell
	return cell + extra


var _world_built := false

func _build_for_mode() -> void:
	if _world_built:
		return
	_world_built = true
	if is_galaxy_match():
		_setup_galaxy()
	else:
		_build_world()
	# The economy needs the rocks, so it starts once the world exists.
	# Galaxy matches run it unless the host switched it off (lobby
	# "Economy: Off", --no-economy); the galaxy's own Outposts are the bases.
	# Test fights run it only in the "Economy match" scenario or --economy.
	# Storage (Cosmoteer squares, crew carrying items) exists in every match.
	storage = Storage.new(self)
	add_child(storage)
	if (galaxy != null and bool(Net.settings.get("economy", true))) or (galaxy == null and Scenarios.economy(Net.settings)):
		economy = Economy.new(self)
		add_child(economy)


func is_galaxy_match() -> bool:
	if not multiplayer.is_server():
		return str(Net.settings.get("mode", "galaxy")) == "galaxy"   # the host decided
	var on := _host_wants_galaxy()
	Net.settings.mode = "galaxy" if on else "test"   # synced to joining players
	return on


func _host_wants_galaxy() -> bool:
	var args := OS.get_cmdline_user_args()
	if "--galaxy-test" in args or "--ejump-test" in args or "--hangar-test" in args or "--cruise-test" in args or "--cruise-clip" in args or "--jump-clip" in args or "--sun-test" in args or Array(args).any(func(a): return a.begins_with("--galaxy-shot=") or a.begins_with("--vault-bench=") or a.begins_with("--camp-bench=") or a.begins_with("--storm-bench=") or a.begins_with("--variety-bench")):
		Net.settings.mode = "galaxy"
		return true
	if not "--galaxy" in args:
		# Existing test tools run the scenario fights unless asked otherwise.
		for a in args:
			if a.begins_with("--duel-sim=") or a.begins_with("--boost-clip") or a in ["--smoke-test", "--crew-test", "--shake-test", "--systems-test", "--weapons-test", "--arc-report", "--design-audit", "--economy", "--econ-test", "--greed-test"] or a.begins_with("--sim=") or a.begins_with("--playtest="):
				return false
	return str(Net.settings.get("mode", "galaxy")) == "galaxy"


func _setup_galaxy() -> void:
	galaxy = load("res://scripts/galaxy/galaxy.gd").new()
	galaxy.name = "Galaxy"
	galaxy.arena = self
	add_child(galaxy)
	match_rules = load("res://scripts/match/match_rules.gd").new()
	match_rules.name = "MatchRules"
	match_rules.arena = self
	match_rules.galaxy = galaxy
	add_child(match_rules)
	var pirates: Node = load("res://scripts/match/pirates.gd").new()
	pirates.name = "Pirates"
	pirates.arena = self
	pirates.galaxy = galaxy
	add_child(pirates)
	if multiplayer.is_server():
		var seed_value := int(Net.settings.get("galaxy_seed", 0))
		if seed_value == 0:
			seed_value = randi() % 1000000 + 1
		galaxy.setup_host(seed_value, Net.settings, maxi(1, Net.players.size()))


## Weapons branch hooks (hyperdrive and cruise), answered by the galaxy.
func jump_allowed(ship: Node) -> String:
	return galaxy.jump_allowed(ship) if galaxy else ""


func jump_fuel_ok(ship: Node) -> bool:
	return galaxy.jump_fuel_ok(ship) if galaxy else true


func on_jump(ship: Node, target: int) -> void:
	if galaxy:
		galaxy.on_jump(ship, target)
	else:
		# Scenario fights have no galaxy: a short hop forward.
		ship.global_position += -ship.global_basis.z * Defs.JUMP_FAKE_DISTANCE


func cruise_mult(ship: Node) -> float:
	return galaxy.cruise_mult(ship) if galaxy else 1.0


## Cruise keep-out zones (stars, gas giants, ...) round a point; [] outside a galaxy.
func keep_out(pos: Vector3) -> Array:
	return galaxy.hazard_volumes(galaxy.system_of(pos)) if galaxy else []


## Space itself slows thrust (cold systems, dust, near a black hole).
func env_thrust_mult(ship: Node) -> float:
	return galaxy.phenomena.thrust_mult(ship) if galaxy and galaxy.phenomena else 1.0


func _make_ship(data: Dictionary) -> Node:
	var ship := CombatShip.new()
	ship.setup(data)
	if ship.design.get("base", false):
		ship.design["class"] = "Base"
	ship.set_meta("slot", data.get("slot", 0))
	ships[ship.ship_id] = ship
	# The walkable inside of the ship: the same grid, inside the hull.
	var inside := Interior.new()
	inside.ship = ship
	inside.name = "Interior"
	inside.visible = false
	ship.interior = inside
	ship.arena_node = self
	ship.add_child.call_deferred(inside)
	ship.tree_exiting.connect(func(): ships.erase(ship.ship_id))
	if multiplayer.is_server():
		ship.destroyed.connect(_on_ship_destroyed)
		ship.doors = Interior.default_doors(ship)
	return ship


func _on_ship_destroyed(ship: Node) -> void:
	var ttk: float = _time - _first_hit.get(ship.ship_id, _time)
	log_event("time_to_kill", {"ship": ship.display_name(), "team": ship.team, "seconds": snappedf(ttk, 0.1)})
	_ship_death_fx.rpc(ship.ship_id, ship.global_position, ship.radius)
	for peer in crew:
		if crew[peer].ship == ship.ship_id or crew[peer].walk == ship.ship_id:
			_kill(peer)
			crew[peer]["cause"] = str(ship.get_meta("last_harm", ""))
	_sync_crew.rpc(crew)
	if ship.has_meta("lab_crew"):
		pass   # Test Lab ship: no rebuild, no wreck, no score
	elif match_rules:
		match_rules.on_ship_destroyed(ship)
	if ship.has_meta("lab_crew"):
		pass
	elif economy:
		economy.on_ship_destroyed(ship)  # A wreck to salvage, no free rebuild.
	elif not match_rules and not tutorial:
		_rebuild_queue.append({"team": ship.team, "design": ship.design_name, "slot": ship.get_meta("slot", 0), "at": _time + Defs.SHIP_REBUILD_TIME})
	get_tree().create_timer(2.0).timeout.connect(func():
		if is_instance_valid(ship):
			ship.queue_free())


# --- Crew and seats -------------------------------------------------------------

func team_count() -> int:
	return match_rules.teams if match_rules else 2


func _add_crew(peer: int) -> void:
	var counts := []
	counts.resize(team_count())
	counts.fill(0)
	for p in crew:
		if crew[p].team < counts.size():
			counts[crew[p].team] += 1
	var team := 0
	for t in counts.size():
		if counts[t] < counts[team] and not (match_rules and match_rules.out.has(t)):
			team = t
	crew[peer] = {"team": team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	if not (economy and economy.on_join(peer)):
		_seat_anywhere(peer)
	log_event("join", {"peer": peer, "team": team})
	_sync_crew.rpc(crew)


# --- Capture, route B (specs/capture-rules.md) -----------------------------------
# G 2026-12-16: "enter a crewless ship. Usually done by killing all the crew."
# One of your crew stands at its cockpit (F) for Defs.CAPTURE_HOLD seconds
# with no living owner crew aboard; then the ship is your team's.

var _captures: Dictionary = {}   # peer -> {"ship": id, "t": seconds}


## Living crew of `team` aboard ship s (seated or on foot); team -1 = its owners.
func crew_aboard_of(s: Node, team := -1) -> int:
	if team < 0:
		team = s.team
	var n := 0
	for p in crew:
		var c: Dictionary = crew[p]
		if c.team == team and c.get("dead", 0.0) <= 0.0 and (c.ship == s.ship_id or c.walk == s.ship_id):
			n += 1
	return n


## Living crew of any OTHER team aboard ship s.
func boarders_aboard(s: Node) -> int:
	var n := 0
	for p in crew:
		var c: Dictionary = crew[p]
		if c.team != s.team and c.get("dead", 0.0) <= 0.0 and (c.ship == s.ship_id or c.walk == s.ship_id):
			n += 1
	return n


## Respawn must not put a dead player back aboard a ship with enemies on it
## (a wipe would never end; vision's guess for G's open Q1, knob).
func _boarded_block(s: Node) -> bool:
	return not Defs.RESPAWN_ABOARD_WHEN_BOARDED and boarders_aboard(s) > 0


## Host, per ship each tick: a ship that had living crew loses its invisible
## seat bots for good once that crew is gone (Defs.CAPTURE_BOTS_LEAVE).
## Ships only ever crewed by bots keep them (they need drone bodies first).
func _update_bots_gone(s: Node) -> void:
	if s.has_meta("bots_gone") or s.design.get("base", false):
		return
	if crew_aboard_of(s) > 0 or not drone_seats(s).is_empty():
		return   # living crew or living drones aboard
	if not _bots_allowed(s.team, s):
		return
	if Defs.CAPTURE_BOTS_LEAVE == "always" or boarders_aboard(s) > 0:
		s.set_meta("bots_gone", true)
		log_event("bots_gone", {"ship": s.display_name(), "team": s.team})


## Why ship s cannot be taken by `team` now ("" = it can).
func capture_block(s: Node, team: int) -> String:
	if s == null or not s.alive or s.team == team or s.design.get("base", false):
		return "no"
	if crew_aboard_of(s) > 0:
		return "ENEMY CREW ABOARD: kill them, then take the %s" % Clarity.brain_word(s)
	if _bots_allowed(s.team, s) and not drone_seats(s).is_empty():
		return "ENEMY DRONES ABOARD: shoot them, then take the %s" % Clarity.brain_word(s)
	if _bots_allowed(s.team, s):
		return "Not yet: hold on, its crew is leaving"   # same tick as the wipe
	return ""


# --- Drone bodies: bot crews you can kill (vision, capture rule 3) ------------------

var _drone_hp: Dictionary = {}     # [ship_id, seat] -> hp (host)
var _drone_shot: Dictionary = {}   # [ship_id, seat] -> next time it may fire (host)


## Seats with a living drone at them: bot-run (no player in it), not killed.
func drone_seats(s: Node) -> Array:
	var out: Array = []
	if s == null or not s.alive or not _bots_allowed(s.team, s):
		return out
	for seat in s.seats():
		if seat in s.drones_down or seat_taken(s.ship_id, seat):
			continue
		if seat == "helm" and not s.has_family("thruster"):
			continue
		out.append(seat)
	return out


## Host: the drone at `seat` is killed (the seat stops for good).
func drone_down(s: Node, seat: String, by := 0) -> void:
	if seat in s.drones_down:
		return
	var d: PackedStringArray = s.drones_down.duplicate()
	d.append(seat)
	s.drones_down = d
	s.inputs[seat] = {}
	_drone_hp.erase([s.ship_id, seat])
	log_event("drone_killed", {"ship": s.display_name(), "seat": seat, "by": by})


## Click (pistol) at a drone in reach, as at enemy crew.
@rpc("any_peer", "reliable")
func shoot_drone(ship_id: int, seat: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	var s = ships.get(ship_id)
	if c == null or s == null or c.walk != ship_id or s.team == c.team or not avatar_pos.has(peer):
		return
	if not seat in drone_seats(s) or _time < _pistol_cd.get(peer, 0.0):
		return
	var at := Interior.tile_center(Interior.seat_tile(s, seat))
	if (avatar_pos[peer][1] as Vector3).distance_to(at) > Defs.PISTOL_RANGE:
		return
	if not Interior.line_of_sight(s, avatar_pos[peer][1], at):
		return
	_pistol_cd[peer] = _time + Defs.PISTOL_COOLDOWN
	_hand_shot_fx.rpc(ship_id, (avatar_pos[peer][1] as Vector3) + Vector3(0, 1.1, 0), at + Vector3(0, 0.9, 0), c.team)
	var key := [ship_id, seat]
	_drone_hp[key] = float(_drone_hp.get(key, Defs.DRONE_HP)) - Defs.PISTOL_DAMAGE
	log_event("drone_shot", {"by": peer, "ship": s.display_name(), "seat": seat, "hp": _drone_hp[key]})
	if float(_drone_hp[key]) <= 0.0:
		drone_down(s, seat, peer)


## Host: drones shoot boarders on their own deck in range (weak, slow).
func _step_drones(_delta: float) -> void:
	for p in crew.keys():
		var c: Dictionary = crew[p]
		if c.get("dead", 0.0) > 0.0 or c.walk == 0 or not avatar_pos.has(p):
			continue
		var s = ships.get(c.walk)
		if s == null or s.team == c.team:
			continue
		var me: Vector3 = avatar_pos[p][1]
		for seat in drone_seats(s):
			var st := Interior.seat_tile(s, seat)
			if st.y != Interior.tile_of(me).y or Interior.tile_center(st).distance_to(me) > Defs.PISTOL_RANGE:
				continue
			if not Interior.line_of_sight(s, Interior.tile_center(st), me):
				continue
			var key := [s.ship_id, seat]
			if _time < float(_drone_shot.get(key, 0.0)):
				continue
			_drone_shot[key] = _time + Defs.DRONE_SHOT_GAP
			_hand_shot_fx.rpc(s.ship_id, Interior.tile_center(st) + Vector3(0, 0.9, 0), me + Vector3(0, 1.0, 0), s.team)
			if not c.has("drone_told"):
				# Once per boarding: who is shooting you and what to do.
				c["drone_told"] = true
				notify_peer(p, "DRONES ARE SHOOTING YOU: the marked DRONE at a station. Click it, 2 hits each")
			c.hp = float(c.hp) - Defs.DRONE_DAMAGE
			log_event("crew_shot", {"by": "drone", "target": p, "hp": c.hp})
			if c.hp <= 0.0:
				log_event("crew_killed", {"by": "drone", "target": p})
				_kill(p)
				_sync_crew.rpc(crew)
				break
			_sync_crew.rpc(crew)


## Every peer: a hand weapon shot inside a ship (pistol or drone): a thin
## tracer from the shooter to the target for a blink, a muzzle pop and
## sparks where it lands. In the shooter team's glow colour; yours are
## near-white (G's shot rule: your own shots fffbe8).
@rpc("authority", "call_local", "unreliable")
func _hand_shot_fx(ship_id: int, from_l: Vector3, to_l: Vector3, team: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var s = ships.get(ship_id)
	if s == null or s.interior == null or not s.interior.is_visible_in_tree():
		return
	if controller and controller.get("_crew_overlay") != null:
		controller._crew_overlay.note_hand_shot(ship_id, from_l, to_l, team)
	var xf: Transform3D = s.interior.global_transform
	var a: Vector3 = xf * from_l
	var b: Vector3 = xf * to_l
	var mine: bool = team == int(crew.get(multiplayer.get_unique_id(), {}).get("team", -1))
	var col: Color = Color("fffbe8") if mine else Clarity.glow(team)
	var m := MeshInstance3D.new()
	var bx := BoxMesh.new()
	var len := a.distance_to(b)
	bx.size = Vector3(0.06, 0.06, len)
	m.mesh = bx
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	m.material_override = mat
	add_child(m)
	m.global_position = (a + b) / 2.0
	if len > 0.01:
		m.look_at(b, Vector3.UP if absf((b - a).normalized().y) < 0.95 else Vector3.RIGHT)
	get_tree().create_timer(0.1).timeout.connect(m.queue_free)
	ArtFx.sparks(self, b, 8, 3.0, 0.3)
	ArtFx.sparks(self, a, 4, 2.0, 0.15, (b - a).normalized(), 25.0, 0.5)
	Sfx.play("shot_intercept", a, -10.0, 0.15)


func _start_capture(peer: int, s: Node) -> void:
	var c: Dictionary = crew[peer]
	var why := capture_block(s, c.team)
	if why != "":
		if why != "no":
			notify_peer(peer, why)
		return
	if _captures.has(peer):
		return
	_captures[peer] = {"ship": s.ship_id, "t": 0.0}
	c["capture"] = {"ship": s.ship_id, "need": Defs.CAPTURE_HOLD}
	log_event("capture_start", {"peer": peer, "ship": s.display_name()})
	_warn_team(s.team, "ALARM", "an enemy is in your %s's %s. It is theirs in %d s unless you get aboard" % [s.display_name(), Clarity.brain_word(s), ceili(Defs.CAPTURE_HOLD)])
	_sync_crew.rpc(crew)


## owners: what the owning team is told (one line, "" = nothing).
func _stop_capture(peer: int, why: String, owners := "") -> void:
	var k = _captures.get(peer)
	_captures.erase(peer)
	var c = crew.get(peer)
	if c != null and c.has("capture"):
		c.erase("capture")
		if why != "":
			notify_peer(peer, why)
		var s = ships.get(int(k.ship)) if k != null else null
		if s != null and owners != "":
			_warn_team(s.team, "TAKE STOPPED", owners % s.display_name())
		log_event("capture_stopped", {"peer": peer, "why": why})
		_sync_crew.rpc(crew)


func _step_captures(delta: float) -> void:
	for peer in _captures.keys():
		var k: Dictionary = _captures[peer]
		var c = crew.get(peer)
		var s = ships.get(k.ship)
		if c == null or c.get("dead", 0.0) > 0.0 or s == null or not s.alive or c.walk != k.ship or not avatar_pos.has(peer):
			_stop_capture(peer, "", "the enemy in your %s is gone. It is still yours")
			continue
		if s.team == c.team:
			_stop_capture(peer, "")   # a teammate took it already
			continue
		var at := Interior.tile_center(Interior.seat_tile(s, "helm"))
		var me: Vector3 = avatar_pos[peer][1]
		if Vector2(at.x - me.x, at.z - me.z).length() > Interior.REACH * 1.5 or Interior.tile_of(me).y != Interior.seat_tile(s, "helm").y:
			_stop_capture(peer, "TAKE STOPPED: you left the %s. Go back and press {man}" % Clarity.brain_word(s), "the enemy left your %%s's %s. It is still yours" % Clarity.brain_word(s))
			continue
		var why := capture_block(s, c.team)
		if why != "":
			if crew_aboard_of(s) > 0:
				_stop_capture(peer, "TAKE STOPPED: an owner came back aboard. Kill them, then press {man} again", "your crew is back aboard your %%s. Hold the %s" % Clarity.brain_word(s))
			else:
				_stop_capture(peer, why, "your %s is still yours")
			continue
		k.t = float(k.t) + delta
		if float(k.t) >= Defs.CAPTURE_HOLD:
			_capture_ship(s, peer)


## The flip: s becomes `peer`'s team's ship, they sit in its cockpit.
func _capture_ship(s: Node, peer: int) -> void:
	var team: int = crew[peer].team
	var old: int = s.team
	var name: String = s.display_name()
	for p in _captures.keys():
		if int(_captures[p].ship) == s.ship_id:
			_captures.erase(p)
			crew[p].erase("capture")
	# Its old fleet slot is lost like a destroyed ship (no refund, G 7 Dec):
	# a skirmish rebuilds it for the old team as it would a wreck.
	if not economy and not match_rules and not tutorial and not s.has_meta("lab_crew"):
		_rebuild_queue.append({"team": old, "design": s.design_name, "slot": s.get_meta("slot", 0), "at": _time + Defs.SHIP_REBUILD_TIME})
	s.set_meta("slot", -1)
	s.remove_meta("bots_gone")
	# The dead drones stay dead: the new owners get no free crew with it.
	s.drones_down = PackedStringArray(s.seats())
	if match_rules and not economy:
		match_rules.spares.erase(s.ship_id)
	s.locked_doors = {}
	if economy:
		# Economy's side (cargo stays, value logs, spares/parked, both teams told).
		economy.capture(s, team)
	else:
		_ship_team.rpc(s.ship_id, team)
		log_event("ship_captured", {"ship": name, "from": old, "to": team, "why": "captured"})
		_warn_team(team, "CAPTURED", "%s is ours now. Broken parts still need repairs" % name)
		_warn_team(old, "SHIP LOST", "%s was taken from you by %s" % [name, Clarity.TEAM_NAMES[team % 4]])
	_put_in_seat(peer, s.ship_id, "helm")
	crew[peer]["home"] = -1
	_sync_crew.rpc(crew)


## A ship changes hands (capture). Everyone repaints it (same as a claimed find).
@rpc("authority", "call_local", "reliable")
func _ship_team(ship_id: int, team: int) -> void:
	var s = ships.get(ship_id)
	if s == null:
		return
	s.set_team(team)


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
	# Economy (G): respawn in the base; from there the player picks a spare
	# ship or joins a teammate's crew (shipyard panel, Y).
	if economy:
		for b in economy.team_bases(team):
			if b.count_alive("clone") > 0:
				var bc: Vector3i = b.cells[b.types.find("clone")]
				_put_on_foot(peer, b.ship_id, Interior.tile_center(Interior.nearest_walkable(b, Vector3i(bc))))
				return true
	# Your own ship (same fleet slot) first, so a respawn never swaps your class silently.
	var order := _sorted_ship_ids()
	var home: int = crew[peer].get("home", -1)
	if home >= 0:
		var mine := order.filter(func(i): return ships[i].team == team and ships[i].get_meta("slot", 0) == home)
		order = mine + order.filter(func(i): return not i in mine)
	for seat_rank in DesignLib.SEAT_ORDER:
		for id in order:
			var s = ships[id]
			if s.team == team and s.alive and seat_rank in s.seats() and not seat_taken(id, seat_rank) \
					and not s.design.get("base", false) and not _boarded_block(s) \
					and not (seat_rank == "helm" and not s.has_family("thruster")):  # base guns are manned by walking there; nobody pilots a base
				_put_in_seat(peer, id, seat_rank)
				return true
	# All seats taken: wake up inside, at the first friendly clone bay.
	for id in _sorted_ship_ids():
		var s = ships[id]
		if s.team == team and s.alive and s.count_alive("clone") > 0 and not _boarded_block(s):
			var c: Vector3i = s.cells[s.types.find("clone")]
			_put_on_foot(peer, id, Interior.tile_center(Interior.nearest_walkable(s, Vector3i(c))))
			return true
	# No clone bay either (one-seat shuttles): aboard your own ship on foot
	# all the same (G: an extra player is never a downside).
	for id in order:
		var s = ships[id]
		if s.team == team and s.alive and not s.design.get("base", false) and not _boarded_block(s):
			var t := Interior.seat_tile(s, "helm")
			_put_on_foot(peer, id, Interior.open_spot(s, t, Interior.tile_center(t)))
			return true
	return false


## Seconds until the dead player's own ship (same team and fleet slot) is rebuilt; 0 if none is queued.
func _home_rebuild_wait(peer: int) -> float:
	var home: int = crew[peer].get("home", -1)
	if home < 0 or economy:
		return 0.0
	for r in _rebuild_queue:
		if r.team == crew[peer].team and r.slot == home:
			return maxf(0.5, r.at - _time + 0.2)
	return 0.0


func _put_in_seat(peer: int, ship_id: int, seat: String) -> void:
	if ships.has(ship_id) and not ships[ship_id].design.get("base", false):
		crew[peer]["home"] = ships[ship_id].get_meta("slot", 0)
	# Batteries in hand go back to the reactor of the ship you stood in (G
	# v0.15), with a line saying so; only what does not fit is lost.
	# What does not fit (store full, no working reactor) stays in your hands
	# for when you stand up; it is never deleted (weapons' hook cell_return).
	var held: int = int(crew[peer].get("carry", 0))
	var stood = ships.get(crew[peer].get("walk", 0))
	if held > 0 and stood != null and stood.team == crew[peer].team and stood.has_method("cell_return"):
		var back := 0
		while back < held and stood.cell_return():
			back += 1
		crew[peer].carry = held - back
		if back > 0:
			notify_peer(peer, "%d %s back in the %s" % [back, "battery" if back == 1 else "batteries", preload("res://scripts/clarity/supply_bars.gd").source_name(stood).to_lower()])
		if held - back > 0:
			notify_peer(peer, "%s full: you still hold %d %s" % [preload("res://scripts/clarity/supply_bars.gd").source_name(stood).capitalize(), held - back, "battery" if held - back == 1 else "batteries"])
		log_event("battery_return", {"peer": peer, "n": back, "kept": held - back})
	crew[peer].ship = ship_id
	crew[peer].seat = seat
	crew[peer].walk = 0
	crew[peer].hp = Defs.CREW_HP
	if crew[peer].get("item", {}).get("kind", "") == "extinguisher":
		crew[peer]["item"] = {}   # it goes back into its cabinet


func _put_on_foot(peer: int, ship_id: int, local: Vector3) -> void:
	crew[peer].ship = 0
	crew[peer].seat = ""
	crew[peer].walk = ship_id
	avatar_pos[peer] = [ship_id, local, 0.0]
	_place_avatar.rpc(peer, ship_id, local)


func _kill(peer: int) -> void:
	if storage:
		storage.drop_hands(peer)   # what they carried is lost
	crew[peer].dead = Defs.RESPAWN_TIME
	crew[peer].ship = 0
	crew[peer].seat = ""
	crew[peer].walk = 0
	crew[peer].hp = Defs.CREW_HP
	crew[peer].carry = 0
	if crew[peer].get("item", {}).get("kind", "") == "extinguisher":
		crew[peer]["item"] = {}   # it goes back into its cabinet
	crew[peer].erase("pod")
	crew[peer].erase("eva")
	crew[peer].erase("drone_told")
	evas.erase(peer)
	avatar_pos.erase(peer)


func _sorted_ship_ids() -> Array:
	var ids := ships.keys()
	ids.sort()
	return ids


## call_local: the host (and offline/solo play) uses the same rpc_id(1, ...)
## path from the yard panels as clients do (QA r6: host could not take a spare).
@rpc("any_peer", "call_local", "reliable")
func request_seat(ship_id: int, seat: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	if not crew.has(peer) or crew[peer].dead > 0.0:
		return
	var s = ships.get(ship_id)
	if s == null or not s.alive or s.team != crew[peer].team:
		return
	if seat == "crew":
		# G 2026-12-10: an extra player is never a downside. With every seat
		# taken (a one-seat shuttle) you still come aboard on foot: repair,
		# carry, board, or go out the hatch to scavenge.
		var t := Interior.seat_tile(s, "helm")
		_put_on_foot(peer, ship_id, Interior.open_spot(s, t, Interior.tile_center(t)))
		_sync_crew.rpc(crew)
		return
	if not seat in s.seats() or seat_taken(ship_id, seat):
		return
	_put_in_seat(peer, ship_id, seat)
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


# --- Crew on foot -----------------------------------------------------------------

## peer -> [ship_id, local_pos, yaw]; the owner reports it, everyone draws it.
var avatar_pos: Dictionary = {}
var _avatars: Dictionary = {}       # peer -> Node3D
var _pistol_cd: Dictionary = {}


func _sender() -> int:
	var p := multiplayer.get_remote_sender_id()
	return 1 if p == 0 else p


@rpc("any_peer", "reliable")
func request_stand() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	if c == null or c.ship == 0 or not ships.has(c.ship):
		return
	var s = ships[c.ship]
	# Stand up inside, next to the seat's console.
	var local := Interior.tile_center(Interior.seat_tile(s, c.seat)) + Vector3(0.9, 0, 0.9)
	if not Interior.can_stand(s, local):
		local = Interior.tile_center(Interior.seat_tile(s, c.seat))
	_put_on_foot(peer, c.ship, local)
	_sync_crew.rpc(crew)


@rpc("any_peer", "reliable")
func request_sit() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	if c == null or c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
		return
	var s = ships[c.walk]
	var seat := nearest_free_seat(s, avatar_pos[peer][1])
	# An abandoned ship (galaxy find) is yours once you sit in its cockpit.
	if economy and economy.finds and economy.finds.is_find(s) and seat == "helm":
		economy.finds.claim(s, c.team)
	if s.team != c.team:
		if seat == "helm":
			_start_capture(peer, s)
		return
	if seat != "":
		_put_in_seat(peer, s.ship_id, seat)
		_sync_crew.rpc(crew)


## The free station nearest to where you stand, within reach ("" = none).
## F always takes the one you stand closest to (QA: next to gunner 1 it used
## to seat you as pilot).
func nearest_free_seat(s: Node, local: Vector3) -> String:
	var best := ""
	var best_d := Interior.REACH
	var deck := Interior.tile_of(local).y
	for seat in s.seats():
		# Only stations on your own deck (QA r4: at a ladder F seated you at
		# the gun on the deck above).
		if Interior.seat_tile(s, seat).y != deck:
			continue
		var center := Interior.tile_center(Interior.seat_tile(s, seat))
		var d := Vector2(center.x - local.x, center.z - local.z).length()
		if d <= best_d and not seat_taken(s.ship_id, seat):
			best_d = d
			best = seat
	return best


@rpc("any_peer", "unreliable_ordered")
func avatar_state(ship_id: int, local: Vector3, yaw: float, job := "") -> void:
	var peer := _sender()
	if crew.has(peer) and crew[peer].walk == ship_id:
		avatar_pos[peer] = [ship_id, local, yaw, job]


## The job a walking crew member is doing, as their client reports it:
## {} or {"kind", "label", "frac"} (shown as their pose and a small bar).
func avatar_job(peer: int) -> Dictionary:
	var e = avatar_pos.get(peer)
	if e == null or e.size() < 4 or str(e[3]) == "":
		return {}
	var parts: PackedStringArray = str(e[3]).split("|")
	if parts.size() < 3:
		return {}
	return {"kind": parts[0], "label": parts[1], "frac": float(parts[2])}


@rpc("authority", "call_local", "reliable")
func _place_avatar(peer: int, ship_id: int, local: Vector3) -> void:
	avatar_pos[peer] = [ship_id, local, 0.0]
	if peer == multiplayer.get_unique_id() and controller:
		controller.teleport(local)


## R (fix): repair, fight fire, seal a breach, mend a door; on an enemy
## ship sabotage. One physics tick of holding R. Hauling is USE (use_item).
@rpc("any_peer", "unreliable")
func work(ship_id: int, module: int, delta: float) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	var s = ships.get(ship_id)
	if c == null or s == null or c.walk != ship_id or not avatar_pos.has(peer):
		return
	var local: Vector3 = avatar_pos[peer][1]
	delta = minf(delta, 0.1)
	# Fire, then breach, then a broken door, then the part (G's FIX order).
	# Hazards first: a breach in a room with no machine in reach still seals.
	if s.team == c.team and Hazards.work(s, local, delta, c.get("item", {}).get("kind", "") == "extinguisher"):
		return
	if _work_door(c, s, local, delta):
		return
	if module < 0 or module >= s.cells.size() or not Interior.in_reach(s, local, module):
		return
	if s.team == c.team and ShipSystems.crew_work(s, local, delta):
		return
	if s.team == c.team:
		s.heal_module(module, Defs.REPAIR_RATE * delta)
	else:
		s.damage_module(module, Defs.SABOTAGE_RATE * delta, 0.0, self)


## USE (G), one physics tick while held (first tick = the press): pick up,
## put down, plug in (Interior.use_action decides what). Boarders take a
## Core out of a vault the same way.
@rpc("any_peer", "unreliable")
func use_item(ship_id: int, delta: float, first: bool) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	var s = ships.get(ship_id)
	if c == null or s == null or c.walk != ship_id or not avatar_pos.has(peer):
		return
	var local: Vector3 = avatar_pos[peer][1]
	delta = minf(delta, 0.1)
	if match_rules:
		for i in s.cells.size():
			if s.types[i] == "vault" and Interior.in_reach(s, local, i) and match_rules.boarder_work(peer, s, i, delta):
				return
	if s.team != c.team:
		return
	var a: Dictionary = Interior.use_action(s, local, c, crew, peer)
	if a.is_empty() or a.module < 0:
		if c.get("carry", 0) > 0 and (first or _pickup.has(peer)):
			# "use_lost": a plug hold had started, then the offer went away.
			carry_miss(s, local, "use" if first else "use_lost", a)
		_pickup.erase(peer)
		return
	# Holds (take, plug, load) fill a bar; the action happens when it is full.
	var need: float = a.get("time", 0.0)
	if need > 0.0:
		var key := "%s:%d" % [a.do, a.module]
		if _pickup_key.get(peer, "") != key or first:
			_pickup_key[peer] = key
			_pickup[peer] = 0.0
		_pickup[peer] = _pickup.get(peer, 0.0) + delta
		if _pickup[peer] < need:
			return
		# Done. Taking and plugging repeat while held (carry lots, G answer
		# 9); a tap-like action needs the key released first.
		_pickup[peer] = 0.0 if a.do in ["take_cell", "plug", "econ_take"] else -INF
	elif not first:
		return   # taps act once per press
	var m: int = a.module
	var econ: Storage = storage
	match a.do:
		"plug":
			var t: String = Defs.family(s.types[m])
			if s.has_method("cell_sink_add"):
				s.cell_sink_add(m)
			elif Defs.MODULES[t].has("weapon"):
				s.fuel = minf(100.0, s.fuel + Defs.CELL_POWER)
			elif t == "shield":
				s.shield_power = minf(100.0, s.shield_power + Defs.CELL_POWER)
			elif t == "pod":
				s.pod_loaded = true
			c.carry = maxi(0, int(c.get("carry", 0)) - 1)
			log_event("cell_delivered", {"peer": peer, "to": t})
		"take_cell":
			if c.get("item", {}).get("kind", "") == "extinguisher":
				c["item"] = {}   # stowed back in its cabinet
			if int(c.get("carry", 0)) >= Defs.CARRY_LOADS:
				return
			if s.has_method("cell_source_take") and not s.cell_source_take(m):
				return
			c.carry = int(c.get("carry", 0)) + 1
		"take_ext":
			c["item"] = {"kind": "extinguisher", "n": 1, "ship": s.ship_id, "from": m}
		"put_ext":
			c["item"] = {}
		"econ_take":
			if c.get("item", {}).get("kind", "") == "extinguisher":
				c["item"] = {}   # stowed back in its cabinet
			if not (econ and econ.pick_up(peer, s, m)):
				return
		"econ_put":
			if not (econ and econ.put_down(peer, s, m)):
				return
	_sync_crew.rpc(crew)


@rpc("any_peer", "reliable")
func shoot_crew(target: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	var t = crew.get(target)
	if c == null or t == null or c.team == t.team or c.walk == 0 or t.walk != c.walk:
		return
	if _time < _pistol_cd.get(peer, 0.0) or not avatar_pos.has(peer) or not avatar_pos.has(target):
		return
	if (avatar_pos[peer][1] as Vector3).distance_to(avatar_pos[target][1]) > Defs.PISTOL_RANGE:
		return
	var sh = ships.get(c.walk)
	if sh == null or not Interior.line_of_sight(sh, avatar_pos[peer][1], avatar_pos[target][1]):
		return
	_pistol_cd[peer] = _time + Defs.PISTOL_COOLDOWN
	_hand_shot_fx.rpc(c.walk, (avatar_pos[peer][1] as Vector3) + Vector3(0, 1.1, 0), (avatar_pos[target][1] as Vector3) + Vector3(0, 1.0, 0), c.team)
	t.hp -= Defs.PISTOL_DAMAGE
	log_event("crew_shot", {"by": peer, "target": target, "hp": t.hp})
	if t.hp <= 0.0:
		log_event("crew_killed", {"by": peer, "target": target})
		_kill(target)
	_sync_crew.rpc(crew)


var _crew_sync_clock := 0.0
var _door_hp: Dictionary = {}   # [ship_id, Vector4i] -> hp (host)
var _door_fix: Dictionary = {}  # [ship_id, Vector4i] -> repair progress (host)


## Doors under R: boarders hack through a closed door in reach; the crew
## mend a broken one. Returns true if the press went to a door.
func _work_door(c: Dictionary, s: Node, local: Vector3, delta: float) -> bool:
	var found := Interior.nearest_door(s, local, 1.6)
	if found.is_empty():
		return false
	var k: Vector4i = found[0]
	var state: int = s.doors.get(k, Interior.DOOR_OPEN)
	var key := [s.ship_id, k]
	if s.team != c.team and state == Interior.DOOR_CLOSED:
		_door_hp[key] = _door_hp.get(key, Defs.DOOR_HP) - Defs.SABOTAGE_RATE * delta
		if _door_hp[key] <= 0.0:
			_door_hp.erase(key)
			_set_door(s, k, Interior.DOOR_BROKEN)
			log_event("door_broken", {"ship": s.display_name()})
		return true
	if s.team == c.team and state == Interior.DOOR_BROKEN:
		_door_fix[key] = _door_fix.get(key, 0.0) + delta / Defs.DOOR_FIX_TIME
		if _door_fix[key] >= 1.0:
			_door_fix.erase(key)
			_set_door(s, k, Interior.DOOR_CLOSED)
		return true
	return false


func _set_door(s: Node, k: Vector4i, state: int) -> void:
	var d: Dictionary = s.doors.duplicate()
	d[k] = state
	s.doors = d
	s.locked_doors.erase(k)   # worked by hand: an ordinary door again


## Q: open or close the door next to you (your own ship). Broken doors stay open.
@rpc("any_peer", "reliable")
func toggle_door(ship_id: int, k: Vector4i) -> void:
	if not multiplayer.is_server():
		return
	var c = crew.get(_sender())
	var s = ships.get(ship_id)
	if c == null or s == null or s.team != c.team or not s.doors.has(k) or s.doors[k] == Interior.DOOR_BROKEN:
		return
	if not _may_work_door(_sender(), s, k):
		return
	_set_door(s, k, Interior.DOOR_OPEN if s.doors[k] == Interior.DOOR_CLOSED else Interior.DOOR_CLOSED)


## Door control is not from just anywhere (G answer 28): at the door itself
## (walking, within reach), or from a manned control-room seat that runs
## doors. k = null asks about the whole ship (lockdown): control seat only.
func _may_work_door(peer: int, s: Node, k) -> bool:
	var c: Dictionary = crew.get(peer, {})
	if c.get("ship", 0) == s.ship_id and c.get("seat", "") == "control":
		return s.control_manned("doors")
	if k == null or c.get("walk", 0) != s.ship_id:
		return false
	if not avatar_pos.has(peer):
		return false
	var at: Vector3 = avatar_pos[peer][1]
	var mid := Interior.door_mid(k)
	return Interior.tile_of(at).y == (k as Vector4i).y and Vector2(mid.x - at.x, mid.z - at.z).length() <= Interior.REACH


## Lockdown: closes every door, or opens them all if they are all closed
## already. Door control is the defenders' edge (FTL), but only from a
## manned control room (G answer 28).
@rpc("any_peer", "reliable")
func lockdown(ship_id: int) -> void:
	if not multiplayer.is_server():
		return
	var c = crew.get(_sender())
	var s = ships.get(ship_id)
	if c == null or s == null or s.team != c.team or not _may_work_door(_sender(), s, null):
		return
	var all_closed := true
	for k in s.doors:
		if s.doors[k] == Interior.DOOR_OPEN and not Interior.is_hatch(k):
			all_closed = false
	var d: Dictionary = s.doors.duplicate()
	for k in d:
		if d[k] != Interior.DOOR_BROKEN:
			# Outer hatches only ever get shut by a lockdown, never opened.
			d[k] = Interior.DOOR_CLOSED if Interior.is_hatch(k) else (Interior.DOOR_OPEN if all_closed else Interior.DOOR_CLOSED)
	s.doors = d
	# The look of a lockdown (vision 2026-12-16: no rule change, a bolt on
	# every door it shut). Lifting it clears the bolts.
	var lk := {}
	if not all_closed:
		for k in d:
			if d[k] == Interior.DOOR_CLOSED:
				lk[k] = true
	s.locked_doors = lk
var _pickup: Dictionary = {}   # peer -> seconds spent taking a cell
var _pickup_key: Dictionary = {}   # peer -> "do:module" of the hold in progress


## Fire and thin air hurt crew inside (host).
## Host: a hit on part `module` hurts everyone standing in it (G 2026-12-10,
## FTL: even when the part holds). PROVISIONAL amount Defs.CREW_IMPACT_DAMAGE.
func crew_impact(s: Node, module: int) -> void:
	if not multiplayer.is_server():
		return
	var cells: Array = s.cells_of(module)
	for peer in crew.keys():
		var c = crew[peer]
		if c.get("walk", 0) != s.ship_id or not avatar_pos.has(peer) or c.get("dead", 0.0) > 0.0:
			continue
		if Interior.tile_of(avatar_pos[peer][1]) in cells:
			c.hp -= Defs.CREW_IMPACT_DAMAGE
			if c.hp <= 0.0:
				log_event("crew_killed", {"by": "impact", "target": peer})
				_kill(peer)
	_sync_crew.rpc(crew)


func _hurt_crew_inside(delta: float) -> void:
	var changed := false
	for peer in crew:
		var c = crew[peer]
		if c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
			continue
		# G 2026-12-10: on a cell that is destroyed you fly out or die. No EVA
		# yet, so: die (respawn rules as usual).
		var vs = ships[c.walk]
		var vt := Interior.tile_of(avatar_pos[peer][1])
		if Interior.severed(vs, vt):
			# Blown out through the hole, alive, with the ship's motion plus a
			# kick outward (G: "they fly out or die"; the hit itself hurt).
			var wp: Vector3 = vs.global_transform * (vs.interior.transform * (avatar_pos[peer][1] as Vector3)) if vs.interior else vs.global_transform * (avatar_pos[peer][1] as Vector3)
			var out: Vector3 = (wp - vs.global_position).normalized()
			eva_start(peer, wp + out * 1.5, vs.velocity + out * Eva.BLOWN_OUT_SPEED)
			changed = true
			continue
		var dmg: float = Hazards.crew_damage(ships[c.walk], avatar_pos[peer][1], avatar_job(peer).get("kind", "") == "fire")
		var med := _medbay_at(ships[c.walk], avatar_pos[peer][1])
		if med and ships[c.walk].team == c.team and c.hp < Defs.CREW_HP:
			c.hp = minf(Defs.CREW_HP, c.hp + Defs.MEDBAY_HEAL * delta)
			changed = true
		if dmg > 0.0:
			c.hp -= dmg * delta
			if tutorial and tutorial.safe():
				c.hp = maxf(c.hp, Defs.CREW_HP * 0.25)   # Flight School: you can't die before the exam
			changed = true
			if c.hp <= 0.0:
				log_event("crew_killed", {"by": "hazard", "target": peer})
				_kill(peer)
	_crew_sync_clock += delta
	if changed and _crew_sync_clock > 0.25:
		_crew_sync_clock = 0.0
		_sync_crew.rpc(crew)


func _medbay_at(s: Node, local: Vector3) -> bool:
	for i in Interior.tiles(s).get(Interior.tile_of(local), []):
		if s.types[i] == "medbay" and s.hp[i] > 0.0:
			return true
	return false


# --- Boarding pods ------------------------------------------------------------------

## peer -> {"pos", "target", "hp", "team", "from"} (host); peer -> MeshInstance3D (all)
var _pods: Dictionary = {}
var _pod_nodes: Dictionary = {}
## Crew outside (Eva): peer -> {pos, vel, want, air, team}; visuals per peer.
var evas: Dictionary = {}
var _eva_nodes: Dictionary = {}
var _eva_view: Dictionary = {}   # every peer: peer -> [pos, team, air]
var _eva_clock := 0.0


# --- Going outside (G: hatches, scrap, "fly out or die") -------------------------

## Start floating outside at a world point (host).
func eva_start(peer: int, pos: Vector3, vel: Vector3) -> void:
	var c = crew.get(peer)
	if c == null:
		return
	c.walk = 0
	c.ship = 0
	c.seat = ""
	c["eva"] = true
	avatar_pos.erase(peer)
	evas[peer] = {"pos": pos, "vel": vel, "want": Vector3.ZERO, "air": Eva.AIR_SECS, "team": c.team}
	log_event("eva_out", {"peer": peer})
	_sync_crew.rpc(crew)


## E on a hatch of your own ship: through the airlock, outside (no venting).
@rpc("any_peer", "reliable")
func eva_exit() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	if c == null or c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
		return
	var s = ships[c.walk]
	var k = Eva.hatch_here(s, avatar_pos[peer][1])
	if k == null or s.team != c.team:
		return
	# E held while coming in must not throw you straight back out.
	if _time - float(c.get("eva_in_at", -99.0)) < 1.0:
		return
	eva_start(peer, Eva.hatch_outside(s, k), s.velocity)


@rpc("any_peer", "unreliable_ordered")
func eva_steer(dir: Vector3) -> void:
	var e = evas.get(_sender())
	if e != null:
		e.want = dir.limit_length(1.0)


## E outside near a hatch or a hole: back in (any ship: boarding by hand).
@rpc("any_peer", "reliable")
func eva_enter() -> void:
	if not multiplayer.is_server():
		return
	eva_enter_as(_sender())


func eva_enter_as(peer: int) -> void:
	var e = evas.get(peer)
	if e == null:
		return
	var ways: Array = Eva.entries(self, e.team, e.pos, Eva.ENTER_DIST)
	if ways.is_empty():
		return
	var w: Dictionary = ways[0]
	if w.ship.team != e.team and w.hatch and not e.has("forcing"):
		# G 2026-12-10: boarding by an enemy hatch takes a long, visible
		# forced entry; you cannot fight back meanwhile. Defenders are told
		# when it STARTS. Finishes in Eva.step, then comes back here.
		var secs: float = Eva.FORCE_TIME * float(Eva.FORCE_RACE_MULT.get(str(crew[peer].get("race", "")), 1.0))
		e["forcing"] = {"ship": w.ship.ship_id, "key": w.key, "t": 0.0, "need": secs}
		var room := Interior.module_label(Defs.family(w.ship.types[Interior.tiles(w.ship)[w.tile][0]])).get_slice("\n", 0)
		_warn_team(w.ship.team, "BOARDER", "Enemy is FORCING A HATCH into the %s (%d s)! Shoot them outside" % [room, ceili(secs)])
		log_event("hatch_forcing", {"peer": peer, "ship": w.ship.display_name()})
		return
	if e.has("forcing") and float(e.forcing.t) < float(e.forcing.need):
		return   # still working the hatch
	evas.erase(peer)
	crew[peer].erase("eva")
	crew[peer]["eva_in_at"] = _time
	var land := Interior.tile_center(w.tile)
	if not Interior.can_stand(w.ship, land):
		land = Interior.open_spot(w.ship, w.tile, land)
	_put_on_foot(peer, w.ship.ship_id, land)
	log_event("eva_in", {"peer": peer, "ship": w.ship.display_name(), "hatch": w.hatch})
	if w.ship.team != e.team:
		# An enemy came in by hand: the hatch is left open (the room vents
		# until someone shuts it) and the defenders are told where.
		if w.hatch and w.ship.doors.get(w.key, Interior.DOOR_CLOSED) == Interior.DOOR_CLOSED:
			_set_door(w.ship, w.key, Interior.DOOR_OPEN)
		var room := Interior.module_label(Defs.family(w.ship.types[Interior.tiles(w.ship)[w.tile][0]])).get_slice("\n", 0)
		_warn_team(w.ship.team, "BOARDER", "Enemy came in through %s into the %s!" % ["a HATCH" if w.hatch else "a HOLE", room])
		log_event("boarded_by_hand", {"peer": peer, "ship": w.ship.display_name(), "hatch": w.hatch})
	_sync_crew.rpc(crew)


## Hold E by a wreck outside: gather one armful of its scrap (G: "broken off
## stuff should be harvestable").
@rpc("any_peer", "reliable")
func eva_take_scrap() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var e = evas.get(peer)
	var c = crew.get(peer)
	if e == null or c == null or Economy.current == null:
		return
	var w: Dictionary = Eva.wreck_near(e.pos)
	if w.is_empty():
		return
	var pool: Dictionary = w.pool
	var item: Dictionary = c.get("item", {})
	var best := ""
	for m in pool:
		if Items.KINDS.has(m) and (item.is_empty() or item.get("kind", "") == m) and (best == "" or pool[m] > pool[best]):
			best = m
	if best == "":
		return
	var cap := Items.per_hand(best) * Defs.CARRY_LOADS
	var have: float = float(item.get("n", 0.0))
	var n := minf(minf(float(pool[best]), Items.per_hand(best)), cap - have)
	if n <= 0.0:
		return
	pool[best] = float(pool[best]) - n
	c["item"] = {"kind": best, "n": have + n, "ship": 0, "from": -1}
	log_event("eva_scrap", {"peer": peer, "kind": best, "n": n})
	_sync_crew.rpc(crew)


func eva_dies(peer: int) -> void:
	evas.erase(peer)
	var c = crew.get(peer)
	if c:
		c.erase("eva")
		_kill(peer)
		_sync_crew.rpc(crew)


func _broadcast_evas(delta: float) -> void:
	_eva_clock += delta
	if _eva_clock < 1.0 / 20.0:
		return
	_eva_clock = 0.0
	var view := {}
	for peer in evas:
		var fz = evas[peer].get("forcing")
		view[peer] = [evas[peer].pos, evas[peer].team, evas[peer].air, -1.0 if fz == null else float(fz.t) / float(fz.need)]
	_eva_sync.rpc(view)


@rpc("authority", "call_local", "unreliable_ordered")
func _eva_sync(view: Dictionary) -> void:
	_eva_view = view


## Every peer: suited figures outside.
func _update_eva_nodes() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for peer in _eva_nodes.keys():
		if not _eva_view.has(peer):
			_eva_nodes[peer].queue_free()
			_eva_nodes.erase(peer)
	for peer in _eva_view:
		var v: Array = _eva_view[peer]
		var a: Node3D = _eva_nodes.get(peer)
		if a == null:
			a = _make_avatar(peer, int(v[1]))
			add_child(a)
			_eva_nodes[peer] = a
		var to: Vector3 = v[0]
		var d := to - a.position
		a.position = a.position.lerp(to, 0.5) if d.length() < 6.0 else to
		if Vector2(d.x, d.z).length() > 0.05:
			a.rotation.y = lerp_angle(a.rotation.y, atan2(-d.x, -d.z), 0.2)
		# Forcing an enemy hatch: working pose and a big bar everyone sees.
		var force: float = float(v[3]) if v.size() > 3 else -1.0
		var body: Node3D = a.get_node_or_null("Body")
		if body:
			RoomArt.crew_pose(body, "work" if force >= 0.0 else "idle", 0.0, Time.get_ticks_msec() / 1000.0)
		var tag: Label3D = a.get_node_or_null("ForceTag")
		if force >= 0.0:
			if tag == null:
				tag = Label3D.new()
				tag.name = "ForceTag"
				tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				tag.no_depth_test = true
				tag.font_size = 40
				tag.pixel_size = 0.01
				tag.outline_size = 10
				tag.modulate = Color("fffbe8")   # neutral: yellow is team 3
				tag.position = Vector3(0, 2.6, 0)
				a.add_child(tag)
			var n := 10
			var filled := roundi(force * n)
			tag.text = "FORCING HATCH\n" + "#".repeat(filled) + "-".repeat(n - filled)
		elif tag:
			tag.queue_free()


func eva_node(peer: int) -> Node3D:
	return _eva_nodes.get(peer)


## G inside your ship, standing in a working POD BAY: you launch in a pod at
## your locked target (or the nearest enemy in range). The pod flies over,
## punches through the hull where it strikes (a breach) and drops you in that
## room. Point defence can shoot pods down. The defenders are warned. There
## is no way back: you fight on their turf until you die (FTL boarding).
## Use on a teleporter, a docking spike or an open docking passage (Boarding).
@rpc("any_peer", "reliable")
func use_boarding() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	if c == null or c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
		return
	use_boarding_as(peer)


func use_boarding_as(peer: int) -> void:
	var c = crew.get(peer)
	if c == null or c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
		return
	Boarding.use(self, peer, ships[c.walk], Interior.tile_of(avatar_pos[peer][1]))


func sync_docks() -> void:
	var v := []
	for d in docks:
		v.append([d.a, d.a_tile])
		v.append([d.b, d.b_tile])
	_sync_docks.rpc(v)


## Teleport / docking-spike arrival shimmer on every peer.
@rpc("authority", "call_local", "reliable")
func beam_fx(pos: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	ArtFx.beam_in(_fx_root, pos)


@rpc("authority", "call_local", "reliable")
func _sync_docks(v: Array) -> void:
	docks_view = v


@rpc("any_peer", "reliable")
func launch_pod(aim: Vector3 = Vector3.ZERO) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	if c == null or c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
		return
	var home = ships[c.walk]
	if home.team != c.team or _time < home.get_meta("pod_ready_at", 0.0):
		return
	var bay := -1
	for i in Interior.tiles(home).get(Interior.tile_of(avatar_pos[peer][1]), []):
		if home.types[i] == "pod" and home.hp[i] > 0.0:
			bay = i
	if bay >= 0 and not home.is_online(bay):
		_tile_notice_to(peer, "POD", "No Command Points for the pod bay: the pilot must free CP (P) or more crew come aboard")
		return
	if bay < 0 or not home.pod_loaded:
		return
	# Aimed and fired (G 2026-12-09): the pod leaves along the boarder's aim
	# (or at the locked target if no aim came with the click).
	if aim.length() < 0.1:
		var t = ships.get(home.target_id)
		aim = (t.global_position - home.global_position) if t else -home.global_basis.z
	_launch(peer, c, home, bay, aim.normalized())


## The boarder steers the flying pod toward where they look (world dir).
@rpc("any_peer", "unreliable_ordered")
func steer_pod(dir: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var p = _pods.get(_sender())
	if p != null and dir.length() > 0.1:
		p.want = dir.normalized()




func _warn_team(team: int, who: String, text: String) -> void:
	for q in crew:
		if crew[q].team == team:
			if q == multiplayer.get_unique_id():
				_tile_notice(who, text)
			elif multiplayer.get_peers().has(q):   # not dev/test stand-ins
				_tile_notice.rpc_id(q, who, text)


func _launch(peer: int, c: Dictionary, home: Node, bay: int, dir: Vector3) -> void:
	home.pod_loaded = false
	home.set_meta("pod_ready_at", _time + Defs.POD_COOLDOWN)
	var start: Vector3 = home.global_transform * home.cell_pos(bay) + dir * home.radius
	_pods[peer] = {"pos": start, "vel": dir * Defs.POD_SPEED + home.velocity, "want": dir, "hp": Defs.POD_HP,
		"team": c.team, "home": home.ship_id, "life": Defs.POD_FUEL_TIME}
	c.walk = 0
	c.ship = 0
	c.seat = ""
	c["pod"] = home.ship_id
	avatar_pos.erase(peer)
	log_event("pod_launched", {"peer": peer, "from": home.display_name()})
	# Everyone near sees it coming: the enemy crews get the alarm.
	for id in ships:
		var s = ships[id]
		if s.team != c.team and s.alive and s.global_position.distance_to(start) < Defs.POD_RANGE * 1.5:
			_warn_team(s.team, "ALARM", "BOARDING POD incoming!")
			break
	_sync_crew.rpc(crew)
	_pod_visual.rpc(peer, start, c.team, true)


## Steerable pods (G): they fly where they were fired, the boarder turns them
## a little (POD_TURN) and they home on an enemy hull close ahead. Hitting a
## hull lands them in the room struck; a strong shield, a rock, point
## defence or running out of fuel kills the boarder.
func _step_pods(delta: float) -> void:
	for peer in _pods.keys():
		var p: Dictionary = _pods[peer]
		var c = crew.get(peer)
		p.life -= delta
		if c == null or p.hp <= 0.0 or p.life <= 0.0:
			_pod_dies(peer, p, "shot_down" if p.hp <= 0.0 else "missed")
			continue
		var speed: float = p.vel.length()
		var heading: Vector3 = p.vel / maxf(speed, 0.01)
		var want: Vector3 = p.want
		# Homing: the nearest enemy hull inside a cone ahead pulls the nose.
		var best := INF
		for id in ships:
			var s = ships[id]
			if s.team == p.team or not s.alive:
				continue
			var to: Vector3 = s.global_position - p.pos
			var d := to.length()
			if d < Defs.POD_HOMING_RANGE and d < best and heading.angle_to(to) < deg_to_rad(Defs.POD_HOMING_CONE):
				best = d
				want = want.slerp(to.normalized(), Defs.POD_HOMING).normalized()
		var ang := heading.angle_to(want)
		if ang > 0.001:
			var step := minf(1.0, deg_to_rad(Defs.POD_TURN) * delta / ang)
			heading = heading.slerp(want, step).normalized()
		p.vel = heading * Defs.POD_SPEED
		var from: Vector3 = p.pos
		var to_pos: Vector3 = from + p.vel * delta
		p.pos = to_pos
		var done := false
		for rk in rocks_near(from):
			if Geometry3D.get_closest_point_to_segment(rk[0], from, to_pos).distance_to(rk[0]) <= rk[1]:
				_pod_dies(peer, p, "rock")
				done = true
				break
		if done:
			continue
		for id in ships:
			var t = ships[id]
			if t.team == p.team or not t.alive or id == p.home:
				continue
			var closest := Geometry3D.get_closest_point_to_segment(t.global_position, from, to_pos)
			if closest.distance_to(t.global_position) > t.shield_radius():
				continue
			# Same 2 m look-ahead as the hull check below, so a shield in front
			# of the hull always meets the pod first.
			var psb: Array = t.shield_blocks(from, to_pos + p.vel.normalized() * 2.0, Defs.POD_SHIELD_PASS)
			if not psb.is_empty():
				closest = psb[0].point
				# A healthy shield faces the pod: it breaks up, the boarder dies.
				log_event("pod_bounced", {"peer": peer, "on": t.display_name()})
				_impact.rpc(closest, IMPACT_SHIELD, 0, p.team, "", t.ship_id, -1, 0.0, false)
				_pod_dies(peer, p, "shield")
				done = true
				break
			var m: int = t.raycast_module(from, to_pos + p.vel.normalized() * 2.0)
			if m >= 0:
				p["struck"] = m
				p["cell"] = t.last_ray_cell
				_land_pod(peer, p, t)
				done = true
				break
		if not done:
			_pod_pos.rpc(peer, p.pos)


func _pod_dies(peer: int, p: Dictionary, why: String) -> void:
	_pods.erase(peer)
	_pod_visual.rpc(peer, p.pos, p.team, false)
	_explode.rpc(p.pos, 1.5)
	log_event("pod_lost", {"peer": peer, "why": why})
	var c = crew.get(peer)
	if c:
		c.erase("pod")
		_kill(peer)
		_sync_crew.rpc(crew)


func _land_pod(peer: int, p: Dictionary, t: Node) -> void:
	_pods.erase(peer)
	_pod_visual.rpc(peer, p.pos, p.team, false)
	var dir_local: Vector3 = t.global_basis.inverse() * (p.pos - t.global_position)
	var tile := Interior.edge_tile(t, dir_local)
	if p.has("cell"):
		# It lands in the room it struck.
		tile = Interior.nearest_walkable(t, Vector3i(p.cell))
	var b: Dictionary = t.breaches.duplicate()
	b[tile] = 0.0
	t.breaches = b
	crew[peer].erase("pod")
	_put_on_foot(peer, t.ship_id, Interior.tile_center(tile))
	_hit_fx_pod(p.pos)
	log_event("pod_landed", {"peer": peer, "on": t.display_name()})
	var room: String = Interior.module_label(t.types[Interior.tiles(t)[tile][0]]).get_slice("\n", 0).to_lower()
	_warn_team(t.team, "ALARM", "BOARDERS in the %s!" % (room if room != "" else "corridor"))
	_sync_crew.rpc(crew)


func _hit_fx_pod(pos: Vector3) -> void:
	_explode.rpc(pos, 1.2)


@rpc("authority", "call_local", "reliable")
func _pod_visual(peer: int, pos: Vector3, team: int, alive: bool) -> void:
	if _pod_nodes.has(peer):
		_pod_nodes[peer].queue_free()
		_pod_nodes.erase(peer)
	if not alive or DisplayServer.get_name() == "headless":
		return
	var m := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.6
	cap.height = 2.2
	m.mesh = cap
	var mat := StandardMaterial3D.new()
	var mine: bool = team == crew.get(multiplayer.get_unique_id(), {}).get("team", -1)
	mat.albedo_color = Color("4db6ac") if mine else Color("ff7043")
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	mat.emission_energy_multiplier = 2.5
	m.material_override = mat
	m.position = pos
	if peer == multiplayer.get_unique_id():
		_fx_root.add_child(m)   # your own pod: no name tag over your course
		_pod_nodes[peer] = m
		return
	var tag := Label3D.new()
	tag.text = "BOARDING POD"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = true
	tag.pixel_size = 0.0007
	tag.font_size = 32
	tag.modulate = mat.albedo_color
	tag.position.y = 2.0
	m.add_child(tag)
	_fx_root.add_child(m)
	_pod_nodes[peer] = m


@rpc("authority", "call_local", "unreliable")
func _pod_pos(peer: int, pos: Vector3) -> void:
	var m = _pod_nodes.get(peer)
	if m:
		var last: Vector3 = m.get_meta("net_at", m.position)
		m.set_meta("net_at", pos)
		var x: Transform3D = m.global_transform
		if last.distance_to(pos) > 0.1 and absf((pos - last).normalized().y) < 0.99:
			x = Transform3D(Basis.looking_at(pos - last, Vector3.UP) * Basis(Vector3.RIGHT, PI / 2), pos)
		x.origin = pos
		if not Smooth.feed(m, x, multiplayer.is_server()):
			m.global_transform = x


func pod_node(peer: int) -> Node3D:
	return _pod_nodes.get(peer)


## Host: tell clients where everyone is walking (each client reports its own).
var _avatar_clock := 0.0

func _broadcast_avatars(delta: float) -> void:
	_avatar_clock += delta
	if _avatar_clock < 1.0 / 15.0:
		return
	_avatar_clock = 0.0
	if multiplayer.get_peers().is_empty():
		return
	_avatars_sync.rpc(avatar_pos)


@rpc("authority", "unreliable_ordered")
func _avatars_sync(data: Dictionary) -> void:
	var me := multiplayer.get_unique_id()
	for peer in data:
		if peer != me:
			avatar_pos[peer] = data[peer]
	for peer in avatar_pos.keys():
		if peer != me and not data.has(peer):
			avatar_pos.erase(peer)


func _update_avatars() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for peer in _avatars.keys():
		var c = crew.get(peer)
		if c == null or c.walk == 0 or not ships.has(c.walk):
			_avatars[peer].queue_free()
			_avatars.erase(peer)
	for peer in crew:
		var c = crew[peer]
		if c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
			continue
		var a: Node3D = _avatars.get(peer)
		if a == null:
			a = _make_avatar(peer, c.team)
			_avatars[peer] = a
		var s = ships[c.walk]
		var inside: Node3D = s.interior
		if inside == null or not inside.is_inside_tree():
			continue
		if a.get_parent() != inside:
			if a.get_parent():
				a.get_parent().remove_child(a)
			inside.add_child(a)
		var target: Vector3 = avatar_pos[peer][1]
		var step: float = Vector2(target.x - a.position.x, target.z - a.position.z).length()
		a.position = a.position.lerp(target, 0.4) if a.position.distance_to(target) < 4.0 else target
		var spd: float = a.get_meta("spd", 0.0)
		spd = lerpf(spd, step * 0.4 / maxf(get_process_delta_time(), 0.001), 0.2)
		a.set_meta("spd", spd)
		var fixing: bool = peer == multiplayer.get_unique_id() and controller != null and controller.key_down(Keybinds.key("fix"))
		if fixing:
			# Only when there is really something to fix where we stand.
			var tl := Interior.tile_of(target)
			fixing = s.fires.has(tl) or s.breaches.has(tl) or Interior.work_target(s, target, s.team == c.team) >= 0
		# Footsteps: one take per ~0.75 m walked; the repair tool loops while R works.
		var walked: float = a.get_meta("walked", 0.0) + step
		if walked > 0.75:
			walked = 0.0
			Sfx.play("footstep_metal", a.global_position, -4.0 if peer != multiplayer.get_unique_id() else 0.0)
		a.set_meta("walked", walked if step < 2.0 else 0.0)
		# Hands-on sounds: hiss at a fire, power tool on parts and breaches.
		var loop_name := ""
		if fixing:
			var tf := Interior.tile_of(target)
			var at_fire: bool = s.fires.has(tf)
			for d in Interior.FLAT:
				at_fire = at_fire or s.fires.has(tf + d)
			loop_name = "extinguish_loop" if at_fire else "repair_loop"
		var tool: AudioStreamPlayer3D = a.get_node_or_null("WorkLoop")
		if tool != null and (loop_name == "" or str(tool.get_meta("name", "")) != loop_name):
			tool.name = "WorkLoopOld"
			tool.queue_free()
			tool = null
		if loop_name != "" and tool == null:
			tool = Sfx.loop(loop_name, a)
			if tool:
				tool.name = "WorkLoop"
				tool.set_meta("name", loop_name)
		a.rotation = Vector3(0, avatar_pos[peer][2], 0)
		# What you carry is in your hands (v1): props rebuilt when the kind
		# changes; R with empty hands brings out the repair tool; plugging a
		# battery in pushes it forward as the bar fills.
		var held := CrewProps.held_kind(c)
		var held_n := CrewProps.held_count(c)
		var was: String = str(a.get_meta("was_held", held))
		var was_n: int = int(a.get_meta("was_n", held_n))
		if was != held:
			Sfx.play("pickup" if held != "" else ("plug_in" if was == "cell" else "put_down"), a.global_position)
		elif held_n != was_n:
			Sfx.play("pickup" if held_n > was_n else ("plug_in" if held == "cell" else "put_down"), a.global_position)
		a.set_meta("was_held", held)
		a.set_meta("was_n", held_n)
		var local: bool = peer == multiplayer.get_unique_id()
		var act: Dictionary = controller._crew_overlay.action if local and controller and controller._crew_overlay else avatar_job(peer)
		if not local and not act.is_empty():
			fixing = act.get("kind", "") in ["repair", "fire", "breach"]
		var plugging: bool = held == "cell" and str(act.get("label", "")).begins_with("CHARGING")
		var show := held
		if show == "" and fixing:
			show = "repair_tool"
		var prop: Node3D = a.get_meta("prop") if a.has_meta("prop") and is_instance_valid(a.get_meta("prop")) else null
		# The pile in your arms shows how many loads you carry; the one
		# being plugged in goes forward alone in the hand.
		var pile: int = 1 if (plugging or show == "repair_tool") else maxi(1, held_n)
		var prop_key := "%s#%d" % [show, pile]
		if prop != null and str(prop.get_meta("kind", "")) != prop_key:
			prop = null
		var body: Node3D = a.get_node("Body")
		var now := Time.get_ticks_msec() / 1000.0
		var pose := "walk" if spd > 0.3 else "idle"
		var socket := "carry"
		var amount := -1.0
		if show == "repair_tool":
			pose = "work"
			socket = "hand_r"
		elif show == "extinguisher":
			pose = "extinguish" if fixing else pose
			socket = "carry" if fixing else "hand_r"
		elif plugging:
			pose = "plug"
			socket = "hand_r"
			amount = clampf(float(act.get("frac", 0.0)), 0.0, 1.0)
		elif show != "" and str(act.get("label", "")).begins_with("LOADING"):
			pose = "carry"   # both hands in front while loading it in
		elif show != "":
			# Loads ride on the carry frame behind the backpack (art "pile"
			# socket): they read from behind and above (close crew camera),
			# the pile shows how many (G answer 9), the hands stay free.
			# Until art's frame is merged: on the shoulder.
			if (body.get_meta("av", {}) as Dictionary).has("pile"):
				socket = "pile"
			else:
				pose = "shoulder"
				socket = "shoulder"
		elif fixing:
			pose = "work"
		if prop == null and show != "":
			prop = CrewProps.make_stack(show, pile)
			prop.set_meta("kind", prop_key)
			a.set_meta("prop", prop)
		elif show == "":
			a.set_meta("prop", null)
		var held_node: Variant = a.get_meta("held_node") if a.has_meta("held_node") else null
		if str(a.get_meta("socket", "")) != socket or held_node != prop:
			RoomArt.crew_hold(body, prop, socket)
			a.set_meta("socket", socket)
			a.set_meta("held_node", prop)
		RoomArt.crew_pose(body, pose, spd, now, amount)
		# Basic scanners show rooms, not people.
		a.visible = inside.detail >= 2


func _make_avatar(peer: int, team: int) -> Node3D:
	var a := Node3D.new()
	var body := RoomArt.crew_figure(team)
	body.name = "Body"
	a.add_child(body)
	var tag := Label3D.new()
	tag.text = str(Net.players.get(peer, "Crew"))
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position.y = 1.3
	tag.font_size = 32
	tag.visible = peer != multiplayer.get_unique_id()   # you know who you are
	a.add_child(tag)
	return a


# --- Target lock and pings ------------------------------------------------------

## Anyone aboard can lock a target; the whole crew sees it in the target view.
@rpc("any_peer", "reliable")
func lock_target(ship_id: int, target_id: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	if c == null or not ships.has(ship_id) or ships[ship_id].team != c.team:
		return
	if c.ship != ship_id and c.walk != ship_id:
		return
	ships[ship_id].target_id = target_id if ships.has(target_id) else 0
	ships[ship_id].target_module = -1


## Anyone aboard declares a target tile (one module of an enemy ship), FTL /
## Cosmoteer style: every gun of the ship then aims at it, and the tile is
## highlighted for the whole crew. module -1 clears the tile but keeps the lock.
@rpc("any_peer", "reliable")
func declare_tile(ship_id: int, target_id: int, module: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	if c == null or not ships.has(ship_id) or ships[ship_id].team != c.team or not ships.has(target_id):
		return
	if c.ship != ship_id and c.walk != ship_id:
		return
	var s = ships[ship_id]
	var t = ships[target_id]
	if module >= t.types.size():
		return
	s.target_id = target_id
	s.target_module = module
	var who := str(Net.players.get(peer, "Crew"))
	var label: String = ("target %s %s" % [t.design.name, Clarity.part_name(t.types[module])]) if module >= 0 else "target %s" % t.design.name
	for p in crew:
		if crew[p].ship == ship_id or crew[p].walk == ship_id:
			if p == multiplayer.get_unique_id():
				_tile_notice(who, label)
			else:
				_tile_notice.rpc_id(p, who, label)


@rpc("authority", "reliable")
func _tile_notice(who: String, label: String) -> void:
	if controller:
		controller.on_ping(who, label)


## A ping marks a spot, a ship or one module for the whole team for 8 s.
## ship_id = 0 means a plain point in space.
@rpc("any_peer", "reliable")
func ping(ship_id: int, local: Vector3, label: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	if c == null:
		return
	var who := str(Net.players.get(peer, "Crew"))
	for p in crew:
		if crew[p].team == c.team:
			if p == multiplayer.get_unique_id():
				_show_ping(ship_id, local, label, who)
			else:
				_show_ping.rpc_id(p, ship_id, local, label, who)


@rpc("authority", "reliable")
func _show_ping(ship_id: int, local: Vector3, label: String, who: String) -> void:
	pings.append({"ship": ship_id, "local": local, "label": label, "who": who,
		"until": Time.get_ticks_msec() / 1000.0 + Defs.PING_TIME})
	if controller:
		controller.on_ping(who, label)


func ping_world_pos(p: Dictionary) -> Variant:
	if p.ship == 0:
		return p.local
	var s = ships.get(p.ship)
	if s == null:
		return null
	return s.global_transform * (p.local as Vector3)


# --- Host loop ------------------------------------------------------------------

# --- Test lab (menu): where you start, and drills on your own ship ------------------

## Test lab "Start as": pilot (the default seat), a gun seat, or on foot inside.
func _lab_place() -> void:
	var want: String = str(Net.settings.get("lab_seat", ""))
	if want == "" or want == "helm" or not crew.has(1):
		return
	await get_tree().create_timer(0.5).timeout
	var sid: int = crew[1].get("ship", 0)
	if not ships.has(sid):
		return
	var s = ships[sid]
	if want == "foot":
		_put_on_foot(1, sid, Interior.tile_center(Interior.nearest_walkable(s, s.cells[maxi(0, s.types.find("helm"))])))
		_sync_crew.rpc(crew)
		return
	for seat in s.seats():
		if seat.begins_with("gun") and not seat_taken(sid, seat):
			_put_in_seat(1, sid, seat)
			_sync_crew.rpc(crew)
			return


var _lab_drill_t := 8.0

## Test lab drills: keep giving the host's ship fires, breaches or broken
## systems to fix. A new one starts 12 s after the last is handled.
func _step_lab_drill(delta: float) -> void:
	var drill: String = str(Net.settings.get("lab_drill", ""))
	if drill == "" or not crew.has(1):
		return
	var sid: int = crew[1].get("ship", 0) if crew[1].get("ship", 0) != 0 else crew[1].get("walk", 0)
	var s = ships.get(sid)
	if s == null or not s.alive:
		return
	var busy: bool = not s.fires.is_empty() or not s.breaches.is_empty()
	for i in s.types.size():
		if not s.ghost[i] and s.hp[i] <= 0.0 and not Interior.is_structure(s.types[i]):
			busy = true
	if busy:
		_lab_drill_t = 12.0
		return
	_lab_drill_t -= delta
	if _lab_drill_t > 0.0:
		return
	_lab_drill_t = 12.0
	var kinds: Array = ["fire", "breach", "broken"] if drill == "all" else [drill]
	for kind in kinds:
		var parts: Array = []
		for i in s.types.size():
			var hull: bool = Interior.is_structure(s.types[i])
			if s.ghost[i] or s.hp[i] <= 0.0 or s.types[i] in ["helm", "reactor", "reactor_l"]:
				continue
			if (kind == "breach") == hull:
				parts.append(i)
		if parts.is_empty():
			continue
		var i: int = parts.pick_random()
		var t: Vector3i = Interior.nearest_walkable(s, s.cells[i])
		match kind:
			"fire":
				var f: Dictionary = s.fires.duplicate()
				f[t] = 1.0
				s.fires = f
			"breach":
				var b: Dictionary = s.breaches.duplicate()
				b[t] = 0.0
				s.breaches = b
			"broken":
				s.set_module_hp(i, 0.0)
	log_event("lab_drill", {"kind": drill})


## Shots, missiles and pods are drawn at the screen's rate (not the 60 Hz
## tick), so they move as smoothly as the in-between ships (Smooth).
func _process(delta: float) -> void:
	var left := minf(delta, 0.25)
	while left > 0.0001:
		var d := minf(left, 1.0 / 60.0)
		_step_projectile_visuals(d)
		left -= d


func _physics_process(delta: float) -> void:
	# On foot inside a ship, the fight outside sounds muffled through the hull.
	Sfx.set_inside(int(crew.get(multiplayer.get_unique_id(), {}).get("walk", 0)) != 0)
	_ship_alerts()
	_boost_sounds()
	_update_avatars()
	_update_eva_nodes()
	if not multiplayer.is_server():
		return
	_time += delta
	_step_lab_drill(delta)
	for id in ships:
		var s = ships[id]
		if not _has_human(id) and lab_crew(s) != "empty" and not s.has_meta("bots_gone") and not (_bots_allowed(s.team, s) and drone_seats(s).is_empty()):
			Hazards.bot_crew(s, delta)
		for seat in s.seats():
			if not seat_taken(id, seat):
				if tutorial and tutorial.seat_input(s, seat):
					pass   # the tutorial drives this seat (scripted pirates and dummies)
				elif seat == "helm" and not s.autopilot.is_empty() and (s.autopilot.has("hold_vel") or s.lock_ok(self)):
					s.inputs[seat] = s.autopilot   # holds current distance or movement
				elif (Engine.get_physics_frames() + id) % 2 == 0 or not s.inputs.has(seat):
					# Perf: bots decide at 30 Hz; the ship keeps their last input between.
					s.inputs[seat] = Bot.think(s, seat, self) if _bots_allowed(s.team, s) and not seat in s.drones_down else {}
		_update_bots_gone(s)
		s.crew_aboard = _crew_aboard(s)
		var sat := PackedStringArray()
		for seat in s.seats():
			if seat_taken(id, seat):
				sat.append(seat)
		s.manned_seats = sat
		s.helm_manned = seat_taken(id, "helm") or ((_bots_allowed(s.team, s) and not "helm" in s.drones_down or lab_crew(s) == "idle" or (_dummy_crew(s.team) and lab_crew(s) == "")) and "helm" in s.seats())
		if tutorial:
			tutorial.before_simulate(s)
		if match_rules:
			match_rules.before_simulate(s, delta)
		s.assign_control()
		# Slow time near a black hole (galaxy): the ship's own clock runs slow
		# (thrust, reload, recharge); crew walking and input stay normal.
		var sd := delta
		if galaxy and galaxy.phenomena:
			sd = delta * galaxy.phenomena.time_scale(s)
		s.simulate(sd, self)
		if match_rules:
			match_rules.after_simulate(s, delta)
		Hazards.step(s, sd, self)
		ShipSystems.step(s, sd, self)
		Supply.step(s, sd, self)
		Supply.pack(s)
		# Perf: air/door/charge bytes only feed clients (synced at 30 Hz);
		# packing them at 20 Hz per ship, staggered, is plenty.
		if (Engine.get_physics_frames() + id) % 3 == 0:
			s.pack_interior()
		_collide_rocks(s)
	ShipSystems.collide_ships(self)
	Boarding.step(self, delta)
	_hurt_crew_inside(delta)
	Eva.step(self, delta)
	_step_captures(delta)
	_step_drones(delta)
	_broadcast_evas(delta)
	if economy:
		economy.step(delta)
	if storage:
		storage.step(delta)
	_shot_interactions(delta)
	_step_projectiles(delta)
	_step_pods(delta)
	_broadcast_avatars(delta)
	_step_respawns(delta)
	if galaxy:
		galaxy.step(delta)
		match_rules.step(delta)
		if not (tutorial and not tutorial.free_play):
			get_node("Pirates").step(delta)   # pirates wait until Flight School is over


## Bot setting: 0 off, 1 every empty seat, 2 only the team with fewer players
## (no bots when teams are even).
## Players aboard (seated or walking, alive) plus bots in empty seats: each
## adds Defs.CP_PER_PLAYER control. NPC drones (later) add none.
func _crew_aboard(s: Node) -> int:
	var n := 0
	for p in crew:
		var c: Dictionary = crew[p]
		if c.team == s.team and c.get("dead", 0.0) <= 0.0 and (c.ship == s.ship_id or c.walk == s.ship_id):
			n += 1
	if _bots_allowed(s.team, s) or _dummy_crew(s.team):
		for seat in s.seats():
			if not seat_taken(s.ship_id, seat) and not seat in s.drones_down:
				n += 1
	return n


## Target dummies count as fully crewed for control, so their shields and
## point defence run like a real crew's (they still never shoot).
func _dummy_crew(team: int) -> bool:
	var mode: int = Net.settings.get("bots", 1)
	if mode != Net.BOTS_DUMMIES and mode != Net.BOTS_MOVING_DUMMIES:
		return false
	for p in crew:
		if crew[p].team == team:
			return false
	return true


## Pilot: cycle the control priority preset.
@rpc("any_peer", "call_local", "reliable")
func cycle_cp_mode() -> void:
	if not multiplayer.is_server():
		return
	var c = crew.get(_sender())
	if c == null or c.seat != "helm" or not ships.has(c.ship):
		return
	var s = ships[c.ship]
	s.cp_mode = (s.cp_mode + 1) % Defs.CP_MODES.size()
	log_event("cp_mode", {"ship": s.display_name(), "mode": Defs.CP_MODES[s.cp_mode].name})


## A short line on one player's screen (controller notice).
func notify_peer(peer: int, text: String) -> void:
	if peer == multiplayer.get_unique_id():
		_notice(text)
	elif multiplayer.get_peers().has(peer):
		_notice.rpc_id(peer, text)


@rpc("authority", "reliable")
func _notice(text: String) -> void:
	if controller:
		controller._show_notice(text)


func _tile_notice_to(peer: int, title: String, note: String) -> void:
	if peer == multiplayer.get_unique_id():
		_tile_notice(title, note)
	else:
		_tile_notice.rpc_id(peer, title, note)


func _team_has_humans(team: int) -> bool:
	for p in crew:
		if crew[p].team == team:
			return true
	return false


func _bots_allowed(team: int, ship: Node = null) -> bool:
	if ship != null and ship.has_meta("bots_gone"):
		return false   # capture: its seat bots left with the last crew
	if ship != null and ship.has_meta("lab_crew"):
		return lab_crew(ship) == "hostile"
	var mode: int = Net.settings.get("bots", 1)
	if team >= 4:
		return true   # pirates and other NPCs always fly themselves
	# Galaxy matches: whole bot teams only when the lobby asks for them
	# ("Bot teams", off by default; G 2026-12-09 Q39). Their bases still
	# have staff on the guns.
	if match_rules and not bool(Net.settings.get("galaxy_bots", false)) and not _team_has_humans(team):
		return ship != null and match_rules.is_base(ship)
	if mode == 0:
		return false
	if mode == 1:
		return true
	var counts := []
	counts.resize(maxi(team_count(), team + 1))
	counts.fill(0)
	for p in crew:
		if crew[p].team < counts.size():
			counts[crew[p].team] += 1
	if mode == Net.BOTS_DUMMIES:
		return false
	if mode == Net.BOTS_MOVING_DUMMIES:
		return counts[team] == 0
	return counts[team] < counts.max()


## Ships bounce off asteroids; the faster the impact, the more it breaks.
func _collide_rocks(s: Node) -> void:
	if not s.alive:
		return
	for rk in rocks_near(s.global_position):
		var away: Vector3 = s.global_position - rk[0]
		var reach: float = rk[1] + s.radius * 0.7
		var d := away.length()
		if d >= reach or d < 0.01:
			continue
		var n := away / d
		if rk.size() > 3 and rk[3] == "star" and galaxy and galaxy.phenomena:
			# A sun is plasma, not a wall (G 19:03): no bounce, you burn up in it.
			galaxy.phenomena.body_impact(s, rk, 0.0)
			continue
		s.global_position = rk[0] + n * reach
		var into: float = -s.velocity.dot(n)
		if rk.size() > 2 and galaxy and galaxy.phenomena:
			# A world, star, shell plate or comet: a crash is a disaster (G).
			if into > 0.0:
				s.velocity += n * into * 1.2
			galaxy.phenomena.body_impact(s, rk, into)
			continue
		if into > 0.0:
			s.velocity += n * into * 1.5
			if into > Defs.ROCK_DAMAGE_SPEED:
				var local_hit: Vector3 = s.global_transform.affine_inverse() * (rk[0] + n * rk[1])
				var m: int = s.nearest_module(local_hit + Vector3(0, 0.9, 0), 99.0)
				if m >= 0:
					s.set_meta("last_harm", "hit an asteroid at %d m/s" % roundi(into))
					s.damage_module(m, (into - Defs.ROCK_DAMAGE_SPEED) * Defs.ROCK_DAMAGE_PER_SPEED, 2.0, self)
					_impact.rpc(rk[0] + n * rk[1], IMPACT_ROCK, 0, -1, "", 0, -1, 0.0, false)
					log_event("rock_impact", {"ship": s.display_name(), "team": s.team, "speed": snappedf(into, 0.1)})


func _has_human(ship_id: int) -> bool:
	for p in crew:
		if crew[p].ship == ship_id or (crew[p].walk == ship_id and ships[ship_id].team == crew[p].team):
			return true
	return false


func _step_respawns(delta: float) -> void:
	var changed := false
	for peer in crew:
		if crew[peer].dead > 0.0:
			crew[peer].dead -= delta
			if crew[peer].dead <= 0.0:
				crew[peer].dead = 0.0
				var wait := _home_rebuild_wait(peer)
				if wait > 0.0:
					crew[peer].dead = wait   # your own ship is being rebuilt: respawn in it, not in a random other class
					changed = true
					continue
				if not _seat_anywhere(peer):
					crew[peer].dead = 1.0  # No free seat yet: try again shortly.
				changed = true
	for r in _rebuild_queue.duplicate():
		if _time >= r.at:
			_rebuild_queue.erase(r)
			_spawn_ship(r.team, r.design, r.slot)
			log_event("ship_rebuilt", {"team": r.team, "design": r.design})
	if changed:
		_sync_crew.rpc(crew)


# --- Projectiles ----------------------------------------------------------------

func fire(ship: Node, weapon: String, pos: Vector3, vel: Vector3, seat := "") -> void:
	var w: Dictionary = Defs.WEAPONS[weapon]
	var id := _next_proj_id
	_next_proj_id += 1
	sim_fired[weapon] = sim_fired.get(weapon, 0) + 1
	var aim_ship: int = ship.target_id if ships.has(ship.target_id) else _nearest_enemy(ship.team, pos)
	var target := 0
	var module := -1
	if w.has("homing"):
		target = aim_ship
		# Missiles home on the PART the shooter aimed at (G Q20).
		if aim_ship == ship.target_id:
			module = ship.target_module
	var life: float = w.range / Clarity.speed(w)
	if w.has("launch"):
		# Missiles leave the launcher slowly and light their motor after a beat.
		vel = vel.normalized() * Clarity.speed(w) * float(w.launch)
		var ramp: float = Clarity.speed(w) * (1.0 - float(w.launch)) / maxf(1.0, float(w.get("accel", 1.0)))
		life += float(w.get("ignite", 0.0)) * (1.0 - float(w.launch)) + ramp * 0.5
	_projectiles[id] = {"pos": pos, "vel": vel, "weapon": weapon, "team": ship.team,
		"owner": ship.ship_id, "seat": seat, "life": life, "hp": w.get("hp", 0.0),
		"target": target, "module": module, "aim_ship": aim_ship, "near": INF, "near_pos": pos}
	_spawn_proj_visual.rpc(id, weapon, pos, vel, target, ship.ship_id, ship.team, seat, module)


## A shot that belongs to nobody (team -1): meteor-field rocks. Hits any
## ship, any team's point defence may shoot it.
func fire_hazard(weapon: String, pos: Vector3, vel: Vector3, aim_ship := 0) -> void:
	var w: Dictionary = Defs.WEAPONS[weapon]
	var id := _next_proj_id
	_next_proj_id += 1
	_projectiles[id] = {"pos": pos, "vel": vel, "weapon": weapon, "team": -1,
		"owner": 0, "seat": "", "life": w.range / Clarity.speed(w), "hp": w.get("hp", 0.0),
		"target": 0, "module": -1, "aim_ship": aim_ship, "near": INF, "near_pos": pos}
	_spawn_proj_visual.rpc(id, weapon, pos, vel, 0, 0, -1, "", -1)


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


## Strangelet clouds a strange warhead left (host): any ship inside meets
## strangelets like near a strange star (shield facing them holds, else a
## part starts converting). Uses the galaxy's rules when there is one.
var strange_clouds: Array = []


func add_strange_cloud(at: Vector3) -> void:
	strange_clouds.append({"pos": at, "until": _time + Defs.STRANGE_CLOUD_TIME})
	_strange_cloud_fx.rpc(at, Defs.STRANGE_CLOUD_RADIUS, Defs.STRANGE_CLOUD_TIME)


func _step_strange_clouds(delta: float) -> void:
	if strange_clouds.is_empty():
		return
	var ph = galaxy.get("phenomena") if galaxy else null
	for c in strange_clouds.duplicate():
		if _time > float(c.until):
			strange_clouds.erase(c)
			continue
		for id in ships:
			var s = ships[id]
			if not s.alive or s.global_position.distance_to(c.pos) > Defs.STRANGE_CLOUD_RADIUS:
				continue
			if ph and ph.has_method("_strangelets"):
				ph._strangelets(s, c.pos, 1.0, delta)
			else:
				# No galaxy: shields facing the cloud soak it, else parts suffer.
				var arc: int = s.shield_arc_for(c.pos, 0.0)
				if arc >= 0:
					s.damage_shield(8.0 * delta, arc)
				elif randf() < 0.3 * delta:
					var i: int = randi() % s.types.size()
					s.damage_module(i, 40.0, 0.0, self)


@rpc("authority", "call_local", "reliable")
func _strange_cloud_fx(at: Vector3, r: float, life: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.7, 0.53, 1.0, 0.07)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(mi)
	mi.global_position = at
	var tw := mi.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, life)
	tw.tween_callback(mi.queue_free)


## Salvage chunks still drifting after breaking off (host): keeps
## economy.wrecks[id].pos on the chunk, the same maths as WreckChunk.
var drifting_wrecks: Array = []


func _step_drifting_wrecks(delta: float) -> void:
	if drifting_wrecks.is_empty() or Economy.current == null:
		return
	for d in drifting_wrecks.duplicate():
		d.t += delta
		var w = Economy.current.wrecks.get(d.id)
		if w == null or d.t > 30.0:
			drifting_wrecks.erase(d)
			continue
		w.pos = WreckChunk.drift_pos(d.p0, d.vel, d.t)


func _step_projectiles(delta: float) -> void:
	_step_drifting_wrecks(delta)
	_step_strange_clouds(delta)
	for id in _projectiles.keys():
		var p: Dictionary = _projectiles[id]
		var w: Dictionary = Defs.WEAPONS[p.weapon]
		_home(p, w, delta)
		var from: Vector3 = p.pos
		var to: Vector3 = from + p.vel * delta
		if galaxy and galaxy.phenomena:
			# Holes bend shots like light and swallow them at the horizon.
			var adv: Array = galaxy.phenomena.advance_shot(from, p.vel, delta)
			to = adv[0]
			p.vel = adv[1]
			if adv[2]:
				p.life = 0.0
				p.near = INF
		p.pos = to
		p.life -= delta
		var hit := false
		# Track how close it came to what it was aimed at, to show a MISS there.
		var aimed = ships.get(p.aim_ship)
		if aimed and aimed.alive:
			var ac := Geometry3D.get_closest_point_to_segment(aimed.global_position, from, to)
			var ad := ac.distance_to(aimed.global_position)
			if ad < p.near:
				p.near = ad
				p.near_pos = ac
		for rk in rocks_near(from):
			var c := Geometry3D.get_closest_point_to_segment(rk[0], from, to)
			if c.distance_to(rk[0]) <= rk[1]:
				if rk.size() > 2 and galaxy and galaxy.phenomena:
					galaxy.phenomena.body_shot(rk, c)
				_impact.rpc(c, IMPACT_ROCK, p.owner, p.team, p.seat, 0, -1, 0.0, false)
				sim_rock_hits += 1
				hit = true
				break
		for sid in ships:
			if hit:
				break
			var s = ships[sid]
			# Full friendly fire (G): shots hit allies like enemies; only the
			# ship that fired is safe (its guns cannot shoot through it).
			if not s.alive or s.ship_id == p.owner or (s.team == p.team and not Gunnery.friendly_fire()):
				continue
			var closest := Geometry3D.get_closest_point_to_segment(s.global_position, from, to)
			var dist := closest.distance_to(s.global_position)
			var sb: Array = s.shield_blocks(from, to, ShipSystems.shield_min_frac(w)) if dist <= s.shield_radius() else []
			var arc: int = sb[0].arc if not sb.is_empty() else -1
			if not sb.is_empty():
				closest = sb[0].point
			if arc >= 0 and w.get("pod_like", false):
				# Probes bounce off strong arcs like pods.
				_impact.rpc(closest, IMPACT_SHIELD, p.owner, p.team, p.seat, sid, -1, 0.0, false, p.weapon)
				hit = true
			elif arc >= 0:
				_first_hit[sid] = _first_hit.get(sid, _time)
				var sd: float = minf(s.shield_arc_hp[arc], w.damage * w.dmg_vs_shield)
				s.damage_shield(w.damage * w.dmg_vs_shield, arc)
				_impact.rpc(closest, IMPACT_SHIELD, p.owner, p.team, p.seat, sid, -1, sd, s.shield_arc_hp[arc] <= 0.0, p.weapon)
				ShipSystems.on_shield_hit(self, p, s, arc)
				sim_shield_hits += 1
				_tell_shooters(p.owner, sid, 1)
				log_event("hit", {"weapon": p.weapon, "on": "shield", "ship": s.display_name()})
				hit = true
			elif dist <= s.radius:
				var m: int = s.raycast_module(from, to)
				if m >= 0 and ShipSystems.ward_blocks(self, p, s, m):
					hit = true
				elif m >= 0:
					_first_hit[sid] = _first_hit.get(sid, _time)
					var ray_cell: Vector3i = s.last_ray_cell
					# Pierce: the shot goes on through parts, armour soaks.
					var shooter = ships.get(p.owner)
					s.set_meta("last_harm", "%s from %s" % [Clarity.part_name(p.weapon), shooter.display_name() if shooter else "an enemy"])
					var hits: Array = Gunnery.pierce_hit(s, m, from, p.vel.normalized(), w, self)
					Hazards.on_hit(s, m, p.weapon, ray_cell)
					ShipSystems.on_hull_hit(self, p, s, m)
					if w.get("effect", "") == "hook" and shooter:
						ShipSystems.hook_latch(shooter, String(p.seat), s, m, self)
					var entry = s.hull_entry(from, to + p.vel.normalized() * s.CELL)
					s.take_impulse(entry if entry != null else s.global_transform * s.cell_pos(m), p.vel, float(w.damage) * float(w.get("knock", 1.0)))
					for h in hits:
						var at: Vector3 = s.global_transform * s.cell_pos(h[0])
						if h == hits[0] and entry != null:
							at = entry   # the flash sits on the hull surface, where the shot struck
						_impact.rpc(at, IMPACT_HULL, p.owner, p.team, p.seat, sid, h[0],
							h[1], h[2], p.weapon)
					_tell_shooters(p.owner, sid, 0)
					log_event("hit", {"weapon": p.weapon, "on": s.types[m], "ship": s.display_name()})
					_smoke_hits += 1
					hit = true
			if hit:
				break
		if not hit and p.life <= 0.0 and w.has("homing"):
			# Missiles that found nothing in time pop where they are (G Q20).
			_impact.rpc(p.pos, IMPACT_SHOT, p.owner, p.team, p.seat, 0, -1, 0.0, false)
		elif not hit and p.life <= 0.0 and p.near < 40.0:
			_impact.rpc(p.near_pos, IMPACT_MISS, p.owner, p.team, p.seat, p.aim_ship, -1, 0.0, false, p.weapon)
		if hit or p.life <= 0.0 or (w.has("hp") and p.hp <= 0.0):
			_projectiles.erase(id)
			_end_proj_visual.rpc(id)


## Shots meet in flight (G 2026-12-09 Q19). Weapon types mostly ignore each
## other, with these exceptions: bullets destroy laser bolts; lasers and
## bullets pop missiles and are stopped by them unless the missile is small
## next to the shot; lasers and EMP pass each other; bullets and missiles
## destroy EMP shots. Only shots of different teams meet.
const SHOT_MEET_RADIUS := 1.2
## A shot flies on through a missile it pops when the missile had less than
## this share of the shot's damage in hit points ("depending on the missile size").
const SHOT_PASS_SHARE := 0.25
var sim_shots_met := 0


static func shot_class(weapon: String) -> String:
	if weapon in ["emp", "stunner"]:
		return "emp"
	var w: Dictionary = Defs.WEAPONS[weapon]
	if w.get("pod_like", false):
		return ""
	match int(w.type):
		Defs.Dmg.BALLISTIC:
			return "bullet"
		Defs.Dmg.LASER:
			return "laser"
		Defs.Dmg.ROCKET:
			return "missile" if w.has("hp") else ""
	return ""


## What happens when shot a meets shot b: [a dies, b dies, damage to a, damage to b].
static func shot_meet(ca: String, cb: String) -> Array:
	match [ca, cb]:
		["bullet", "laser"]:
			return [false, true]
		["laser", "bullet"]:
			return [true, false]
		["bullet", "emp"], ["missile", "emp"]:
			return [false, true]
		["emp", "bullet"], ["emp", "missile"]:
			return [true, false]
		["bullet", "missile"], ["laser", "missile"]:
			return ["hits", "hit"]
		["missile", "bullet"], ["missile", "laser"]:
			return ["hit", "hits"]
	return []


func _shot_interactions(delta: float) -> void:
	if _projectiles.size() < 2:
		return
	var ids: Array = []
	var cls := {}
	for id in _projectiles:
		var c := shot_class(_projectiles[id].weapon)
		if c != "":
			ids.append(id)
			cls[id] = c
	var dead := {}
	for x in ids.size():
		var ia = ids[x]
		if dead.has(ia):
			continue
		var pa: Dictionary = _projectiles[ia]
		for y in range(x + 1, ids.size()):
			var ib = ids[y]
			if dead.has(ib) or dead.has(ia):
				continue
			var pb: Dictionary = _projectiles[ib]
			if pa.team == pb.team:
				continue
			var rule := shot_meet(cls[ia], cls[ib])
			if rule.is_empty():
				continue
			# Closest approach during this tick (fast bolts must not tunnel).
			var rp: Vector3 = pb.pos - pa.pos
			var rv: Vector3 = pb.vel - pa.vel
			if rp.length() > rv.length() * delta + SHOT_MEET_RADIUS * 3.0:
				continue
			var t := 0.0
			if rv.length_squared() > 0.0001:
				t = clampf(-rp.dot(rv) / rv.length_squared(), 0.0, delta)
			var reach := SHOT_MEET_RADIUS * (2.0 if "missile" in [cls[ia], cls[ib]] else 1.0)
			if (rp + rv * t).length() > reach:
				continue
			var at: Vector3 = pa.pos + pa.vel * t
			var kill_a := false
			var kill_b := false
			if rule[0] is bool:
				kill_a = rule[0]
				kill_b = rule[1]
			else:
				# One is a missile: the other shot hurts it and is stopped
				# unless the missile was small next to it.
				var m: Dictionary = pa if rule[0] == "hit" else pb
				var s: Dictionary = pb if rule[0] == "hit" else pa
				var dmg: float = Defs.WEAPONS[s.weapon].damage
				var stop: bool = m.hp >= dmg * SHOT_PASS_SHARE
				m.hp -= dmg
				var m_dies: bool = m.hp <= 0.0
				kill_a = (m_dies if is_same(m, pa) else stop)
				kill_b = (m_dies if is_same(m, pb) else stop)
			if kill_a or kill_b:
				sim_shots_met += 1
				_impact.rpc(at, IMPACT_SHOT, pa.owner, pa.team, pa.seat, 0, -1, 0.0, false)
				log_event("shots_met", {"a": pa.weapon, "b": pb.weapon})
			if kill_a:
				dead[ia] = true
			if kill_b:
				dead[ib] = true
	for id in dead:
		_projectiles.erase(id)
		_end_proj_visual.rpc(id)


func _home(p: Dictionary, w: Dictionary, delta: float) -> void:
	if not w.has("accel") and not w.has("homing"):
		return
	p["age"] = float(p.get("age", 0.0)) + delta
	p.vel = missile_step(ships.get(p.target), int(p.get("module", -1)), p.pos, p.vel, w, delta, p.age)


## One step of Cosmoteer-style missile flight, the same on host and peers:
## the launcher kicks the missile out slowly ("launch" share of top speed),
## it coasts straight for "ignite" seconds, then the motor lights, it
## accelerates ("accel" m/s2) to top speed and curves onto the aimed part.
static func missile_step(t, module: int, pos: Vector3, vel: Vector3, w: Dictionary, delta: float, age: float) -> Vector3:
	if age < float(w.get("ignite", 0.0)):
		return vel
	var v := vel
	if w.has("homing") and t != null and is_instance_valid(t) and t.alive:
		v = steer_missile(t, module, pos, vel, w, delta)
	var top: float = Clarity.speed(w)
	var spd := minf(top, v.length() + float(w.get("accel", 0.0)) * Net.settings.get("shot_speed", 1.0) * delta)
	return v.normalized() * spd


## Cosmoteer-style missile flight (G Q20): constant speed, the nose turns
## toward the aimed part at most "homing" radians per second, so a fast,
## sharp-turning ship can dodge. Falls back to the ship's centre when the
## part is gone. Host and every peer's visual use the same maths.
static func steer_missile(t: Node, module: int, pos: Vector3, vel: Vector3, w: Dictionary, delta: float) -> Vector3:
	var aim: Vector3 = t.global_position
	if module >= 0 and module < t.hp.size() and t.hp[module] > 0.0:
		aim = t.global_transform * t.cell_pos(module)
	# Keeps the missile's current speed (missile_step accelerates it).
	var speed: float = vel.length() if vel.length() > 0.1 else Clarity.speed(w)
	var cur: Vector3 = vel.normalized() if vel.length_squared() > 0.0001 else (aim - pos).normalized()
	var want: Vector3 = (aim - pos).normalized()
	var ang := cur.angle_to(want)
	if ang < 0.0001:
		return want * speed
	var step := minf(ang, float(w.homing) * delta)
	var axis := cur.cross(want)
	if axis.length_squared() < 0.000001:
		axis = Vector3.UP
	return cur.rotated(axis.normalized(), step) * speed


## Point defence: shoots the nearest enemy missile, pod or probe in range.
## Flak (pd_l) bursts there and hurts everything within pd_burst metres.
## Returns the cooldown it needs, or 0.0 if it found nothing to shoot.
func point_defense(ship: Node, module: int) -> float:
	var d: Dictionary = Defs.MODULES[ship.types[module]]
	var rng: float = d.get("pd_range", Defs.PD_RANGE)
	var dmg: float = d.get("pd_damage", Defs.PD_DAMAGE)
	var burst: float = d.get("pd_burst", 0.0)
	var origin: Vector3 = ship.global_transform * ship.cell_pos(module)
	var best := INF
	var at := Vector3.ZERO
	for id in _projectiles:
		var p: Dictionary = _projectiles[id]
		if p.team != ship.team and Defs.WEAPONS[p.weapon].has("hp") and p.hp > 0.0:
			var dd := origin.distance_to(p.pos)
			if dd < rng and dd < best:
				best = dd
				at = p.pos
	for peer in _pods:
		var pod: Dictionary = _pods[peer]
		if pod.team != ship.team:
			var dd := origin.distance_to(pod.pos)
			if dd < rng and dd < best:
				best = dd
				at = pod.pos
	# Enemy crew outside (forcing a hatch, or just floating close): one hit kills.
	var suit := -1
	for peer in (evas if Eva.PD_HITS_SUITS else {}):
		var ev: Dictionary = evas[peer]
		if ev.team != ship.team:
			var dd := origin.distance_to(ev.pos)
			if dd < rng and dd < best:
				best = dd
				at = ev.pos
				suit = peer
	if best == INF:
		return 0.0
	var reach := maxf(burst, 0.5)
	for id in _projectiles:
		var p: Dictionary = _projectiles[id]
		if p.team != ship.team and Defs.WEAPONS[p.weapon].has("hp") and p.hp > 0.0 and p.pos.distance_to(at) <= reach:
			p.hp -= dmg
			if p.hp <= 0.0:
				log_event("shot_down", {"weapon": p.weapon, "by": ship.display_name()})
	for peer in _pods:
		var pod: Dictionary = _pods[peer]
		if pod.team != ship.team and pod.pos.distance_to(at) <= reach:
			pod.hp -= dmg
	if suit >= 0:
		log_event("crew_killed", {"by": "point_defense_outside", "target": suit})
		eva_dies(suit)
	_tracer_fx.rpc(origin, at)
	return d.get("pd_cooldown", Defs.PD_COOLDOWN)


# --- Visual effects (all peers) ---------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _spawn_proj_visual(id: int, weapon: String, pos: Vector3, vel: Vector3, target: int, owner: int, team: int, seat: String, module := -1) -> void:
	if DisplayServer.get_name() == "headless":
		return
	# Colour says WHO fired: you (yellow, biggest), your ship's crew (white),
	# your team (cyan), the enemy (dark vermillion, dashed trail). Shape says
	# the weapon.
	var rel := relation(owner, team, seat)
	var col: Color = shot_color(rel, team)
	var big := 1.6 if rel == REL_ME else 1.0
	var m := ShotLook.make(weapon, col, big)
	m.position = pos
	m.set_meta("lp", pos)
	m.set_meta("team", team)
	m.set_meta("vel", vel)
	m.set_meta("weapon", weapon)
	m.set_meta("target", target)
	m.set_meta("module", module)
	m.set_meta("owner", owner)
	m.set_meta("rel", rel)
	m.set_meta("col", col)
	_fx_root.add_child(m)
	_proj_nodes[id] = m
	# Art: muzzle flash, rocket exhaust and the weapon's sound.
	if team < 0:
		return   # meteors and other hazards: no gun, no muzzle, no shot sound
	ArtFx.weapon_fired(_fx_root, m, weapon, pos, vel.normalized(), big)
	Sfx.weapon(weapon, pos, 2.0 if rel == REL_ME else 0.0)


@rpc("authority", "call_local", "reliable")
func _end_proj_visual(id: int) -> void:
	var m = _proj_nodes.get(id)
	if m == null:
		return
	# A shot that ends on a ship: put its nose on the surface and let the
	# tail run in (one or two frames), instead of vanishing short of it or
	# being drawn through it.
	if not m.get_meta("stopped", false):
		var lp: Vector3 = m.get_meta("lp", m.position)
		var vel: Vector3 = m.get_meta("vel")
		var stop = visual_stop(int(m.get_meta("owner", 0)), int(m.get_meta("team", -1)), lp, lp + vel * (2.0 / 60.0), Defs.WEAPONS[m.get_meta("weapon")])
		if stop != null:
			m.set_meta("lp", stop)
			m.set_meta("stopped", true)
	if m.get_meta("stopped", false):
		m.set_meta("ended", true)
		return
	m.queue_free()
	_proj_nodes.erase(id)


## Shot visuals fly on every peer with the same maths as the host. The
## mesh trails BEHIND the shot's true position (its nose is the shot), and
## the moment the shot reaches a hull or shield surface the nose stops there
## and the tail catches up, so nothing is ever drawn passing through a ship
## (G 2026-12-09: "the shots fly a bit through the enemy").
func _step_projectile_visuals(delta: float) -> void:
	var done: Array = []
	for id in _proj_nodes:
		var m: MeshInstance3D = _proj_nodes[id]
		var vel: Vector3 = m.get_meta("vel")
		var w: Dictionary = Defs.WEAPONS[m.get_meta("weapon")]
		var lp: Vector3 = m.get_meta("lp", m.position)
		if not m.has_meta("tip0"):
			m.set_meta("tip0", m.get_aabb().size.y * 0.5)
		var tip0: float = m.get_meta("tip0")
		var tip: float = m.get_meta("tip", tip0)
		if m.get_meta("stopped", false):
			tip = maxf(0.0, tip - maxf(vel.length(), 60.0) * delta)
			m.visible = tip > 0.05
			if not m.visible and m.get_meta("ended", false):
				done.append(id)
				continue
		else:
			if w.has("homing") or w.has("accel"):
				var age: float = float(m.get_meta("age", 0.0)) + delta
				m.set_meta("age", age)
				vel = missile_step(ships.get(m.get_meta("target")), int(m.get_meta("module", -1)), lp, vel, w, delta, age)
				m.set_meta("vel", vel)
			var nxt: Vector3 = lp + vel * delta
			if galaxy and galaxy.phenomena:
				var adv: Array = galaxy.phenomena.advance_shot(lp, vel, delta)
				nxt = adv[0]
				vel = adv[1]
				m.set_meta("vel", vel)
				if adv[2]:
					m.visible = false
				elif adv.size() > 3 and adv[3]:
					m.visible = galaxy.phenomena.shot_visible(nxt)
			var stop = visual_stop(int(m.get_meta("owner", 0)), int(m.get_meta("team", -1)), lp, nxt, w)
			if stop != null:
				nxt = stop
				m.set_meta("stopped", true)
			lp = nxt
			m.set_meta("lp", lp)
		m.set_meta("tip", tip)
		if vel.length() > 0.1:
			var dir: Vector3 = vel.normalized()
			m.position = lp - dir * tip
			if absf(dir.dot(Vector3.UP)) < 0.99:
				m.look_at(m.position + vel, Vector3.UP)
				m.rotate_object_local(Vector3.RIGHT, PI / 2)
			if tip0 > 0.01:
				m.scale = Vector3(1.0, maxf(0.02, tip / tip0), 1.0)
	for id in done:
		_proj_nodes[id].queue_free()
		_proj_nodes.erase(id)


## Where a shot moving from a to b first meets a shield surface or a hull
## part (null if it meets nothing). Display only: the host decides hits.
func visual_stop(owner: int, team: int, a: Vector3, b: Vector3, w: Dictionary):
	var best = null
	var best_d := INF
	for sid in ships:
		var s = ships[sid]
		if not s.alive or s.ship_id == owner or (s.team == team and not Gunnery.friendly_fire()):
			continue
		var c := Geometry3D.get_closest_point_to_segment(s.global_position, a, b)
		var d := c.distance_to(s.global_position)
		if d > s.shield_radius():
			continue
		var sb: Array = s.shield_blocks(a, b, ShipSystems.shield_min_frac(w))
		if not sb.is_empty() and a.distance_to(sb[0].point) < best_d:
			best = sb[0].point
			best_d = a.distance_to(best)
			continue
		if d <= s.radius:
			var e = s.hull_entry(a, b)
			if e != null and a.distance_to(e) < best_d:
				best = e
				best_d = a.distance_to(e)
	return best


const IMPACT_HULL := 0
const IMPACT_SHIELD := 1
const IMPACT_ROCK := 2
const IMPACT_MISS := 3
const IMPACT_SHOT := 4   # two shots met in flight (G Q19)
const REL_ME := 0
const REL_CREW := 1
const REL_ALLY := 2
const REL_ENEMY := 3
const REL_NONE := 4
## Fallbacks; shot_color() gives allies and enemies their team colour.
const SHOT_COLORS := [Color("fffbe8"), Color("ffffff"), Color("3ee6ff"), Color("d55e00"), Color(0.75, 0.7, 0.6)]


## Yours white-hot (and bigger), your ship's crew a pale team colour,
## everyone else their team colour
## (enemy trails are dashed as well).
func shot_color(rel: int, team: int) -> Color:
	if rel == REL_ALLY or rel == REL_ENEMY:
		return Clarity.glow(team)
	if rel == REL_CREW:
		return Clarity.glow(team).lightened(0.55)
	return SHOT_COLORS[rel]


## How the local player relates to whoever fired a shot.
func relation(owner: int, team: int, seat: String) -> int:
	if team < 0:
		return REL_NONE
	var me: Dictionary = crew.get(multiplayer.get_unique_id(), {})
	if me.is_empty():
		return REL_ALLY if team == 0 else REL_ENEMY
	if owner == me.ship and seat == me.seat:
		return REL_ME
	if owner == me.ship or owner == me.walk:
		return REL_CREW
	return REL_ALLY if team == me.team else REL_ENEMY


## Every hit, shield hit and near miss shows where it landed, in the colour
## of who fired it, with a floating number naming what it did.
@rpc("authority", "call_local", "unreliable")
func _impact(pos: Vector3, kind: int, owner: int, team: int, seat: String, target_ship: int, module: int, dmg: float, broke: bool, weapon := "") -> void:
	if DisplayServer.get_name() == "headless":
		return
	var rel := relation(owner, team, seat)
	var col: Color = shot_color(rel, team)
	var big := 1.5 if rel == REL_ME else 1.0
	match kind:
		IMPACT_HULL:
			# Volley weight: hits on the ship you are on are felt (view shake by
			# damage); a really heavy hit anywhere near the camera shakes too.
			var me_c = crew.get(multiplayer.get_unique_id(), {})
			var on_me: bool = target_ship != 0 and (me_c.get("ship", 0) == target_ship or me_c.get("walk", 0) == target_ship)
			# Through the one gate: a real hit on your ship (or a huge one
			# near you) thumps the view once, away from where it struck.
			if (on_me and (dmg >= 60.0 or broke)) or dmg >= 250.0:
				CameraShake.request(pos, clampf(dmg / 450.0, 0.15, 0.45) * (1.0 if on_me else 0.6), 8.0 if on_me else 4.0, "broke" if broke else "hit")
			# Every hit marks the hull: soot darkens the plates around it; the
			# burst itself says which weapon family landed (ArtFx.hull_hit).
			var hs = ships.get(target_ship)
			var nrm := Vector3.UP
			if hs and is_instance_valid(hs):
				HullDamage.of(hs).add_hit(pos, clampf(0.9 + dmg * 0.012, 1.0, 3.0) * Unit.CELL * 0.6 * (1.4 if broke else 1.0))
				nrm = pos - hs.global_position
			ArtFx.hull_hit(_fx_root, pos, nrm, weapon, dmg, col, big, broke)
			# Sound by what the shot did: its part family's break sound, or a
			# hit as loud as the share of the part it took (glance .. big chunk).
			var ok_part: bool = hs != null and is_instance_valid(hs) and module >= 0 and module < hs.types.size()
			if broke:
				Sfx.part_break(hs.types[module] if ok_part else "hull", pos)
			else:
				var mx: float = hs.max_hp[module] if ok_part and module < hs.max_hp.size() else 100.0
				Sfx.hit(pos, dmg / maxf(mx, 1.0))
		IMPACT_SHIELD:
			Sfx.play("shield_down" if broke else "hit_shield", pos)
	match kind:
		IMPACT_HULL:
			# Far away the family burst is small: one soft marker in the
			# shooter's colour keeps the hit visible (impact_flash min_px).
			_flash(pos, col.lerp(Color(1.0, 0.6, 0.25), 0.35), 0.5 * big * Clarity.FX, 0.3, 0.0)
		IMPACT_SHIELD:
			_flash(pos, Color(0.6, 0.55, 1.0, 0.8), 1.4 * Clarity.FX, 0.35)
		IMPACT_ROCK:
			_flash(pos, Color(0.75, 0.7, 0.6), (1.4) * Clarity.FX, 0.35)
		IMPACT_MISS:
			_flash(pos, Color(col, 0.5), (0.7 * big) * Clarity.FX, 0.3)
		IMPACT_SHOT:
			ArtFx.shot_pop(_fx_root, pos, big)
			_flash(pos, col, (0.6 * big) * Clarity.FX, 0.25)
			Sfx.play("shot_intercept", pos)
	var s = ships.get(target_ship)
	var text := ""
	match kind:
		IMPACT_HULL:
			var part: String = Clarity.part_name(s.types[module]).to_upper() if s and module >= 0 else "HULL"
			text = ("%s DESTROYED" % part) if broke else ("-%d %s" % [roundi(dmg), part] if dmg >= 0.5 else "")
		IMPACT_SHIELD:
			text = "SHIELD DOWN" if broke else ("-%d SHIELD" % roundi(dmg) if dmg >= 0.5 else "")
		IMPACT_MISS:
			text = "MISS"
		IMPACT_ROCK:
			text = "BLOCKED BY ROCK" if rel == REL_ME else ""
	# Numbers only for shots you care about: yours, your crew's, your team's,
	# and enemy shots landing on your own team.
	var mine := rel in [REL_ME, REL_CREW, REL_ALLY]
	var on_us: bool = s != null and rel == REL_ENEMY and s.team == crew.get(multiplayer.get_unique_id(), {}).get("team", -1)
	if on_us and kind == IMPACT_HULL and s.ship_id == crew.get(multiplayer.get_unique_id(), {}).get("ship", -1):
		Sfx.ui("alarm_hit_on_you", -2.0)   # shots landing on YOUR ship: a felt hull thud nothing else uses
		Sfx.inside_rumble(0.0)
	# The split view shows shield pips: only "SHIELD DOWN" needs words there.
	if kind == IMPACT_SHIELD and not broke and Clarity.split():
		text = ""
	# Compact views (SIMPLE / AUTO): only big events float in the world; the
	# small numbers go to the volley readout (clarity: fewer words on ships).
	# Compact views (SIMPLE / AUTO): no words float in the world at all; the
	# volley bar's line says what each volley did (merged: "MISS x3").
	if text != "" and (mine or on_us) and not (kind == IMPACT_MISS and rel != REL_ME) \
			and not Clarity.compact():
		var tcol := col
		if on_us and broke:
			tcol = Color(1.0, 0.25, 0.1)
		var sc: float = {REL_ME: 1.0, REL_CREW: 0.75, REL_ALLY: 0.65}.get(rel, 0.6)
		_float_text(pos, text, tcol, sc * (1.25 if broke else 1.0), target_ship)
	if rel == REL_ME and controller:
		controller.on_my_impact(kind, text)
	if controller and controller._fx:
		controller._fx.on_impact(pos, kind, rel, col, target_ship, module, dmg, broke)
	# Range cues + hit confirm / got-hit (clarity: readable in the main view).
	if controller and kind != IMPACT_MISS:
		if rel == REL_ME or rel == REL_CREW:
			Clarity.hit_confirm = 0.32
			Clarity.hit_confirm_broke = broke
		var mine_s = ships.get(controller.my().get("ship", 0))
		if mine_s and target_ship == mine_s.ship_id and rel == REL_ENEMY:
			Clarity.got_hit = 0.45 if not broke else 0.7
			Clarity.got_hit_dir = (pos - mine_s.global_position).normalized()
			if broke:
				CameraShake.request(pos, 0.4, 12.0, "broke")


var _float_stack := {}

func _float_text(pos: Vector3, text: String, col: Color, scale: float, on_ship := 0) -> void:
	var l := Label3D.new()
	# Texts on the same ship within a second stack upward instead of overlapping.
	var now := Time.get_ticks_msec() / 1000.0
	# One stack for everything near in time: a volley's texts never overlap.
	var st: Array = _float_stack.get(0, [0.0, 0])
	var n: int = st[1] + 1 if now - st[0] < 1.0 else 0
	_float_stack[0] = [now, n]
	l.offset = Vector2(0, 52.0 * (n % 6))
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0008 * scale * (0.5 if Clarity.split() else 1.0)
	l.font_size = 40
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.9)
	l.modulate = col
	l.render_priority = 10
	l.outline_render_priority = 9
	# Small random offset so the numbers of one volley do not stack.
	pos += Vector3(randf_range(-1.5, 1.5), randf_range(0.0, 1.5), randf_range(-1.5, 1.5))
	l.position = pos
	_fx_root.add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "position", pos + Vector3.UP * 3.0, 1.8)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 1.8).set_delay(0.9)
	tw.parallel().tween_property(l, "outline_modulate:a", 0.0, 1.8).set_delay(0.9)
	tw.tween_callback(l.queue_free)


## Hit markers: the crew of the ship that fired learns what their shot hit.
func _tell_shooters(owner_ship: int, target_ship: int, kind: int) -> void:
	for peer in crew:
		if crew[peer].ship == owner_ship:
			if peer == multiplayer.get_unique_id():
				_hit_marker(target_ship, kind)
			else:
				_hit_marker.rpc_id(peer, target_ship, kind)


@rpc("authority", "unreliable")
func _hit_marker(target_ship: int, kind: int) -> void:
	if controller:
		controller.show_hit(kind)


## Host: a reactor died. Big blast for everyone to see.
func reactor_exploded(ship: Node, module: int) -> void:
	_explode.rpc(ship.global_transform * ship.cell_pos(module), ship.radius * 0.6)
	_reactor_sfx.rpc(ship.global_transform * ship.cell_pos(module))
	log_event("reactor_exploded", {"ship": ship.display_name()})


## Workstream D effects (beams, EMP bursts, jumps, blasts, moved rocks).
@rpc("authority", "call_local", "unreliable")
func sys_fx(kind: int, data: Array) -> void:
	ShipSystems.client_fx(self, kind, data)


@rpc("authority", "call_local", "reliable")
func _explode(pos: Vector3, size: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	ArtFx.explosion(_fx_root, pos, size)
	Sfx.boom(pos, size)
	_rumble_near(pos, size)


## A ship died: the show scales with its size (ArtFx.ship_death).
@rpc("authority", "call_local", "reliable")
func _ship_death_fx(ship_id: int, pos: Vector3, size: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var s = ships.get(ship_id)
	if s and is_instance_valid(s):
		# ArtFx.ship_death plays its own sound on the frames of its fx
		# (Sfx.ship_death: pops per part family, crumble, the BAM at the
		# breakup, the energy wave), so picture and sound stay in sync.
		ArtFx.ship_death(_fx_root, s)
		_rumble_near(pos, maxf(size, 12.0) * 0.5)
		get_tree().create_timer(ArtFx.last_chain_time).timeout.connect(_rumble_near.bind(pos, maxf(size, 12.0)))
	else:
		_explode(pos, size)


@rpc("authority", "call_local", "unreliable")
func _reactor_sfx(pos: Vector3) -> void:
	Sfx.play("reactor_blast", pos, 0.0, 0.02)
	_rumble_near(pos, 20.0)


## Sound: state alerts for YOUR ship, once when a state starts (Sfx.alert
## rate-limits): a reactor below 30 % hp, and low energy (the reactor is
## gone, or systems newly dropped offline for lack of power).
var _alert_state := {"reactor": false, "offline": 0, "ship": -1}

func _ship_alerts() -> void:
	if DisplayServer.get_name() == "headless" or Engine.get_physics_frames() % 10 != 0:
		return
	var sid: int = crew.get(multiplayer.get_unique_id(), {}).get("ship", -1)
	var me = ships.get(sid)
	if me == null or not is_instance_valid(me):
		return
	var crit := false
	var offline := 0
	for i in me.types.size():
		if me.hp[i] <= 0.0:
			continue
		if Defs.family(me.types[i]) == "reactor" and i < me.max_hp.size() and me.hp[i] < 0.3 * me.max_hp[i]:
			crit = true
		if not me.is_online(i):
			offline += 1
	if sid != _alert_state.ship:
		_alert_state = {"reactor": crit, "offline": offline, "ship": sid}   # new ship: no alerts for old news
		return
	if crit and not _alert_state.reactor:
		Sfx.alert("alert_reactor")
	if offline > _alert_state.offline:
		Sfx.alert("low_energy")
	_alert_state.reactor = crit
	_alert_state.offline = offline


## Sound: the fight boost (synced boosting / boost_rest). Any ship's burst
## as Shift kicks in, heard only near (BOOST_HEAR m); your OWN ship's
## resting boosters tick as they cool (fading as they recharge) and relight
## softly when ready: other ships' rest is silent (vision: metal only on
## your own hull, quiet space).
const BOOST_HEAR := 200.0

func _boost_sounds() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var now := Time.get_ticks_msec()
	var mine: int = crew.get(multiplayer.get_unique_id(), {}).get("ship", get_meta("snd_mine", -1))
	for sid in ships:
		var s = ships[sid]
		if s == null or not is_instance_valid(s) or not s.alive:
			continue
		var on: bool = s.boosting
		if on and not bool(s.get_meta("snd_boost", false)) and now - int(s.get_meta("snd_boost_ms", -10000)) > 600:
			_play_near("boost_burst", s.global_position, 0.05, s)
			s.set_meta("snd_boost_ms", now)
		s.set_meta("snd_boost", on)
		var rest: float = s.boost_rest if sid == mine else 0.0
		var lp = s.get_meta("snd_rest") if s.has_meta("snd_rest") else null
		if rest > 0.0:
			if lp == null or not is_instance_valid(lp):
				lp = Sfx.loop("boost_rest_loop", s)
				if lp:
					lp.autoplay = false
					lp.play(randf() * lp.stream.get_length())   # a random point: the tick pattern never lines up rest after rest
				s.set_meta("snd_rest", lp)
			if lp:
				lp.volume_db = float(Sfx.MIX["boost_rest_loop"][0]) + linear_to_db(lerpf(0.3, 1.0, rest))
		elif lp != null:
			if is_instance_valid(lp):
				lp.queue_free()
				if s.boost_rest <= 0.0:   # recharged (not: you left the ship)
					Sfx.play("boost_ready", s.global_position, 0.0, 0.04, s)
			s.remove_meta("snd_rest")
	_hook_strain_sound(mine)
	_cruise_sounds(mine)
	_jump_sounds(mine)


## Your own ship's cruise (synced cruise_state 0 off, 1 charging, 2 cruising,
## 3 cooling): a short spool while it charges (cut at once if Shift is let go
## early, so a tap is heard and drops), a soft catch as it engages, a
## wind-down when it stops.
func _cruise_sounds(mine: int) -> void:
	var me = ships.get(mine)
	if me == null or not is_instance_valid(me) or not me.alive or not ("cruise_state" in me):
		return
	var st: int = me.cruise_state
	var was: int = int(me.get_meta("snd_cruise", 0))
	if st == was:
		return
	me.set_meta("snd_cruise", st)
	var spool = me.get_meta("snd_spool") if me.has_meta("snd_spool") else null
	if st == 1:
		me.set_meta("snd_spool", Sfx.play("cruise_charge", me.global_position, 0.0, 0.02, me))
	elif spool != null:
		if is_instance_valid(spool) and st != 2:
			var tw: Tween = spool.create_tween()
			tw.tween_property(spool, "volume_db", -60.0, 0.08)
			tw.tween_callback(spool.queue_free)
		me.remove_meta("snd_spool")
	if st == 2 and was == 1:
		Sfx.play("cruise_engage", me.global_position, 0.0, 0.03, me)
	elif st == 3 and was == 2:
		Sfx.play("cruise_wind", me.global_position, 0.0, 0.03, me)


## Your own hull groans while a boost strains a hook line, from either end
## (you hold the line, or it holds you); rises with hook_strain.
func _hook_strain_sound(mine: int) -> void:
	if not hook_freed.is_connected(_hook_tear_sound):
		hook_freed.connect(_hook_tear_sound)
	var me = ships.get(mine)
	var strain := 0.0
	if me != null and is_instance_valid(me) and me.alive:
		strain = me.hook_strain if me.hook_on != "" else 0.0
		for sid in ships:
			var h = ships[sid]
			if h != null and is_instance_valid(h) and h.hook_on.begins_with("ship:%d:" % mine):
				strain = maxf(strain, h.hook_strain)
	var lp = get_meta("snd_strain") if has_meta("snd_strain") else null
	if strain > 0.02 and me != null:
		if lp == null or not is_instance_valid(lp) or lp.get_parent() != me:
			if lp != null and is_instance_valid(lp):
				lp.queue_free()
			lp = Sfx.loop("hook_strain_loop", me)
			set_meta("snd_strain", lp)
		if lp:
			lp.volume_db = float(Sfx.MIX["hook_strain_loop"][0]) + linear_to_db(lerpf(0.15, 1.0, clampf(strain, 0.0, 1.0)))
			lp.pitch_scale = lerpf(0.85, 1.2, clampf(strain, 0.0, 1.0))
	elif lp != null:
		if is_instance_valid(lp):
			lp.queue_free()
		remove_meta("snd_strain")


## A hook torn out (or its line snapping): one clear crack at the bite, heard near.
func _hook_tear_sound(_ship_id: int, _from: Vector3, to: Vector3, why: int) -> void:
	if why == ShipSystems.HookFree.TORN or why == ShipSystems.HookFree.SNAPPED:
		_play_near("hook_tear", to, 0.05, null)


## A near-only sound (vision: quiet space): fades out over the last 30 % of
## BOOST_HEAR from where you hear it, silent beyond. A fade at the start, never
## a max_distance gate (that clicks in and out as ships weave around the edge).
func _play_near(name: String, pos: Vector3, pitch_var: float, parent: Node, reach := BOOST_HEAR, volume_db := 0.0) -> void:
	var cam := get_viewport().get_camera_3d()
	var d: float = cam.global_position.distance_to(pos) if cam else 0.0
	if d >= reach:
		return
	Sfx.play(name, pos, volume_db + linear_to_db(maxf(1.0 - smoothstep(reach * 0.7, reach, d), 0.001)), pitch_var, parent)


## Jumps (Space): a ship leaving or arriving cracks with a big discharge,
## heard near (JUMP_HEAR). Arrival is checked a moment later, so your own
## camera has followed your ship to where it appears.
const JUMP_HEAR := 600.0

func _jump_fx_sound(out: bool, pos: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if out:
		_play_near("jump_go", pos, 0.03, null, JUMP_HEAR)
	else:
		get_tree().create_timer(0.15).timeout.connect(_play_near.bind("jump_arrive", pos, 0.03, null, JUMP_HEAR))


## While a jump charges (synced jump_charge, jump_kind): your own ship hears
## the drive charge (crackling arcs rising with the charge) and, in the last
## 3 s, a quickening count-in of contactor clunks. An EMERGENCY charge also
## throbs with heavy discharge pulses that quicken over its 25 s, heard by
## every crew within JUMP_HEAR: stopping it is their counter-play.
func _jump_sounds(mine: int) -> void:
	# Game time (physics frames), not wall time: the charge runs on game time.
	var now := float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)
	for sid in ships:
		var s = ships[sid]
		if s == null or not is_instance_valid(s) or not ("jump_kind" in s):
			continue
		var c: float = s.jump_charge if s.alive else 0.0
		var bed = s.get_meta("snd_jbed") if s.has_meta("snd_jbed") else null
		if c <= 0.0:
			if bed != null:
				if is_instance_valid(bed):
					var tw: Tween = bed.create_tween()
					tw.tween_property(bed, "volume_db", -60.0, 0.15)
					tw.tween_callback(bed.queue_free)
				s.remove_meta("snd_jbed")
			s.remove_meta("snd_jrate")
			continue
		# Charge rate from the synced value (works for 10 / 20 / 25 / 60 s charges).
		var r: Array = s.get_meta("snd_jrate", [c, now, 0.0])
		if now - float(r[1]) >= 0.25:
			var rate := (c - float(r[0])) / (now - float(r[1]))
			r = [c, now, rate if float(r[2]) <= 0.0 else lerpf(float(r[2]), rate, 0.5)]
		s.set_meta("snd_jrate", r)
		var left: float = (1.0 - c) / float(r[2]) if float(r[2]) > 0.0 else 99.0
		if sid == mine:
			if bed == null or not is_instance_valid(bed):
				bed = Sfx.loop("jump_charge_loop", s)
				s.set_meta("snd_jbed", bed)
			if bed:
				bed.volume_db = float(Sfx.MIX["jump_charge_loop"][0]) + linear_to_db(lerpf(0.25, 1.0, c))
				bed.pitch_scale = lerpf(0.9, 1.15, c)
			if left < 3.0 and now >= float(s.get_meta("snd_jtick", 0.0)):
				Sfx.play("jump_tick", s.global_position, 0.0, 0.02, s)
				s.set_meta("snd_jtick", now + lerpf(0.15, 0.6, left / 3.0))
		if int(s.jump_kind) == 2 and now >= float(s.get_meta("snd_jpulse", 0.0)):
			# Your own crew has the charge bed and the HUD: pulses 6 dB under. Other
			# crews: +10 dB by range (none close, full from 250 m) so an enemy
			# spinning up to escape cuts through a fight (vision: ~-32 at 250 m).
			var extra := -6.0
			if sid != mine:
				var cam := get_viewport().get_camera_3d()
				var d: float = cam.global_position.distance_to(s.global_position) if cam else 0.0
				extra = 10.0 * smoothstep(60.0, 250.0, d)
			_play_near("jump_pulse", s.global_position, 0.04, s, JUMP_HEAR, extra)
			if OS.has_environment("SFX_LOG"):
				print("JUMPPULSE c %.2f next %.2f s" % [c, lerpf(1.8, 0.3, c * c)])
			s.set_meta("snd_jpulse", now + lerpf(1.8, 0.3, c * c))


## Sound: a blast near your own ship comes through the hull while you walk
## inside it (Sfx.inside_rumble; does nothing when you are not inside).
func _rumble_near(pos: Vector3, size: float) -> void:
	var me = ships.get(crew.get(multiplayer.get_unique_id(), {}).get("ship", -1))
	if me == null or not is_instance_valid(me):
		return
	var d: float = me.global_position.distance_to(pos)
	var reach := 40.0 + size * 8.0
	if d < reach:
		Sfx.inside_rumble(-14.0 * d / reach + clampf((size - 8.0) * 0.3, -4.0, 4.0))


@rpc("authority", "call_local", "unreliable")
func _tracer_fx(a: Vector3, b: Vector3) -> void:
	_flash(b, Color(0.5, 1.0, 0.9), 0.6 * Clarity.FX, 0.12)


func _flash(pos: Vector3, color: Color, size: float, time: float, spikes := 0.0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	# Art: a burst of light, not a flat fading sphere ("just circles").
	ArtFx.impact_flash(_fx_root, pos, color, size * 1.3, maxf(time, 0.2), spikes)


# --- Fight log --------------------------------------------------------------------

func _open_log() -> void:
	DirAccess.make_dir_recursive_absolute("user://fight_logs")
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	_log_file = FileAccess.open("user://fight_logs/%s.jsonl" % stamp, FileAccess.WRITE)


## Diagnostic (QA r4-r7: a battery stayed in hand by a thruster that wanted
## it): USE was pressed while carrying and nothing took the battery. Logs
## where we stood, which branch the press went to (use, door, hatch, pod,
## boarding) and how far each wanting sink was, with why it was refused.
func carry_miss(s: Node, local: Vector3, branch: String, a: Dictionary = {}) -> void:
	var near := []
	for i in s.types.size():
		if s.has_method("cell_sink_wants") and s.cell_sink_wants(i):
			var rd := Interior._reach_dist(s, local, i)
			if rd < 4.0:
				near.append("%s#%d %.2f hp%d %s" % [s.types[i], i, rd, int(s.hp[i]), str(s.cells_of(i))])
	log_event("plug_none", {"branch": branch, "ship": s.display_name(), "parts": s.types.size(), "local": "%.2f,%.2f,%.2f" % [local.x, local.y, local.z],
		"tile": str(Interior.tile_of(local)), "offer": a.get("text", ""), "near": near})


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
	# Sky, star light and mood come from the art (assets/scripts/world_art.gd).
	# --mood=NAME (or the host setting "mood") picks a system type's look.
	var mood: String = Net.settings.get("mood", "common")
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mood="):
			mood = a.substr(7)
	_world_mood = mood
	WorldArt.build(self, {"mood": mood, "seed": 7})

	# (The old 3 km translucent floor plane at y -30 is gone: it cut the sky
	# with a hard horizon line. Orientation comes from the globe and the sky.)

	# Asteroids: same seed on every machine, so everyone has the same field.
	# They block shots and hurt ships that fly into them.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 90:
		var r := rng.randf_range(3.0, 14.0)
		var pos := Vector3(rng.randf_range(-320, 320), rng.randf_range(-50, 50), rng.randf_range(-260, 260))
		if pos.distance_to(TEAM_SPAWNS[0]) < 70 or pos.distance_to(TEAM_SPAWNS[1]) < 70:
			continue
		# A clear lane between the two spawns: a skirmish opens on a clean
		# shot. Rocks there move out to the flanks (same seed, same field).
		var lane := 120.0
		if absf(pos.x) < lane + r:
			pos.x = signf(pos.x if pos.x != 0.0 else 1.0) * (lane + r + absf(pos.x) * 0.7)
		rocks.append([pos, r])
	rock_nodes = WorldArt.populate_rocks(self, rocks, _world_mood, 7)


# --- Smoke test -------------------------------------------------------------------

## CI check: bots must land hits and destroy a module within the time limit,
## and a joining client must get a seat.
func _run_smoke_test() -> void:
	var deadline := Time.get_ticks_msec() + int(SMOKE_TIMEOUT * 1000)
	var destroyed_modules := 0
	var stood_up := false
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
		elif crew.has(me) and crew[me].seat != "" and ships.size() >= 4 and not stood_up:
			print("SMOKE client: seated %s on ship %d, standing up" % [crew[me].seat, crew[me].ship])
			request_stand.rpc_id(1)
			stood_up = true
		elif stood_up and crew.has(me) and crew[me].walk != 0 and avatar_pos.has(me):
			print("SMOKE PASS client: walking on ship %d at %s" % [crew[me].walk, avatar_pos[me][1]])
			get_tree().quit(0)
			return
	print("SMOKE FAIL: hits=%d broken_modules=%d crew=%d" % [_smoke_hits, destroyed_modules, _smoke_max_crew])
	get_tree().quit(1)


## CI check for crew on foot: repair, refuel, hook boarding and sabotage.
## Built doors (Doorways, G 2026-12-09): walls between parts stop crew, air
## and fire; a door lets them through; a deck hatch is the only ladder; auto
## doors reach every room of every preset.
## Dev clips (--shot-inside --shot-capture[=MODE]), capture review r1:
##   (none)      taker: you stand in the enemy cockpit by its last crewman
##               Kade, shoot him (pistol), press F, take the ship.
##   owner       owners: you fly your Vanguard; your teammate Kade in your
##               Ranger is shot by the boarder Rook, who then takes it.
##   fail        taker, but Kade comes back aboard 6 s into the take.
##   fail-owner  owners' side of the same.
##   pirate      a drone-crewed (team 4) ship: shoot its drones, take it.
func _dev_capture_clip(me: int, mode: String) -> void:
	var en: Node = null
	for id in _sorted_ship_ids():
		if ships[id].team != crew[me].team and ships[id].alive and not ships[id].design.get("base", false):
			en = ships[id]
			break
	if en == null:
		push_warning("--shot-capture: no enemy ship")
		return
	en.velocity = Vector3.ZERO
	if mode == "pirate":
		# Pirate-style: the ship is crewed by drones only (team 4 always has
		# bots); you stand in its cockpit, shoot every drone, then take it.
		_ship_team.rpc(en.ship_id, 4)
		var ht4 := Interior.seat_tile(en, "helm")
		var helm4 := Interior.open_spot(en, ht4, Interior.tile_center(ht4))
		_put_on_foot(me, en.ship_id, Interior.tile_center(Interior.nearest_walkable(en, ht4 + Vector3i(0, 0, 2))))
		_sync_crew.rpc(crew)
		var gap4 := 1.0   # readable in the clip: one shot, see it land
		var went := {"helm": false}
		for k in 12:
			get_tree().create_timer(5.0 + k * gap4).timeout.connect(func():
				var left := drone_seats(en)
				if left.is_empty() and not went.helm:
					# Last drone down: walk-in to the cockpit and take it.
					went.helm = true
					_put_on_foot(me, en.ship_id, helm4)
					_sync_crew.rpc(crew)
					get_tree().create_timer(0.6).timeout.connect(func(): request_sit())
				if not left.is_empty():
					# Shots stop at walls now: step to where this drone is in sight.
					var at := Interior.tile_center(Interior.seat_tile(en, str(left[0])))
					var here: Vector3 = avatar_pos[me][1] if avatar_pos.has(me) else at
					if here.distance_to(at) > Defs.PISTOL_RANGE or not Interior.line_of_sight(en, here, at):
						var best := at
						var bd := INF
						for t: Vector3i in Interior.tiles(en):
							var c := Interior.tile_center(t)
							if Interior.walkable(en, t) and t.y == Interior.tile_of(at).y and c.distance_to(at) <= Defs.PISTOL_RANGE * 0.8 \
									and c.distance_to(at) > Interior.TILE * 0.9 and Interior.line_of_sight(en, c, at) and c.distance_to(here) < bd:
								bd = c.distance_to(here)
								best = c
						_put_on_foot(me, en.ship_id, best)
						_sync_crew.rpc(crew)
					_pistol_cd.erase(me)
					shoot_drone(en.ship_id, str(left[0])))
		return
	var owner_side := mode.begins_with("owner") or mode == "fail-owner"
	var my_team: int = crew[me].team
	var foe_team: int = en.team
	if owner_side:
		# The Ranger is ours here; the boarder is theirs.
		_ship_team.rpc(en.ship_id, my_team)
		for id in ships:
			if ships[id] != en and ships[id].team == my_team and crew[me].get("walk", 0) == id:
				_put_in_seat(me, id, "helm")
	var ht := Interior.seat_tile(en, "helm")
	var at_helm := Interior.open_spot(en, ht, Interior.tile_center(ht))
	var beside: Vector3 = Interior.tile_center(Interior.nearest_walkable(en, ht + Vector3i(2, 0, 0)))
	Net.players[9201] = "Kade"
	crew[9201] = {"team": en.team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_put_on_foot(9201, en.ship_id, beside)
	if owner_side:
		Net.players[9202] = "Rook"
		crew[9202] = {"team": foe_team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		_put_on_foot(9202, en.ship_id, at_helm)
	else:
		_put_on_foot(me, en.ship_id, at_helm)
	_sync_crew.rpc(crew)
	# Five pistol hits (20 each) bring Kade down, then F at the cockpit.
	var gap := Defs.PISTOL_COOLDOWN + 0.1
	for k in 6:
		get_tree().create_timer(2.0 + k * gap).timeout.connect(func():
			if crew.has(9201) and crew[9201].get("dead", 0.0) <= 0.0:
				if owner_side:
					crew[9201].hp -= Defs.PISTOL_DAMAGE
					log_event("crew_shot", {"by": 9202, "target": 9201, "hp": crew[9201].hp})
					if crew[9201].hp <= 0.0:
						_kill(9201)
					_sync_crew.rpc(crew)
				else:
					_pistol_cd.erase(me)
					shoot_crew(9201))
	var take_at := 2.0 + 6 * gap + 1.5
	get_tree().create_timer(take_at).timeout.connect(func():
		if owner_side:
			_start_capture(9202, en)
		else:
			request_sit())
	if mode.begins_with("fail"):
		# Kade is back (a respawn, a teammate's pod) 6 s into the take.
		get_tree().create_timer(take_at + 6.0).timeout.connect(func():
			crew[9201].dead = 0.0
			crew[9201].hp = Defs.CREW_HP
			_put_on_foot(9201, en.ship_id, beside)
			_sync_crew.rpc(crew))


## Capture route B guard (specs/capture-rules.md): no take while an owner
## crewman lives aboard; the wipe sends the seat bots away; no respawn into a
## boarded ship; the cockpit hold flips the team and seats the captor.
func _crew_test_capture(fails: Array) -> void:
	var cid: int = _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": cid, "team": 1, "design": "Ranger", "design_data": DesignLib.get_design("Ranger"), "slot": 0, "pos": Vector3(0, 1400, 0), "yaw": 0.0})
	var cs = ships.get(cid)
	if cs == null:
		fails.append("capture: could not spawn a Ranger")
		return
	var mine: int = crew[1].team
	crew[1].dead = 0.0
	crew[1].erase("capture")
	crew[9101] = {"team": 1, "ship": 0, "seat": "", "walk": cid, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var ht := Interior.seat_tile(cs, "helm")
	_put_on_foot(1, cid, Interior.tile_center(ht))
	_update_bots_gone(cs)
	request_sit()
	if _captures.has(1):
		fails.append("capture: started while an owner crewman is aboard")
	crew[9101].dead = 5.0   # the wipe: the crewman...
	if not drone_seats(cs).is_empty():
		request_sit()
		if _captures.has(1):
			fails.append("capture: started while drones still man the ship")
		for seat in drone_seats(cs):   # ...and every drone
			drone_down(cs, seat, 1)
		if not cs.drones_down.has("helm") and "helm" in cs.seats():
			fails.append("capture: drone_down left the cockpit drone alive")
	_update_bots_gone(cs)
	if _bots_allowed(1, null) and not cs.has_meta("bots_gone"):
		fails.append("capture: seat bots did not leave after the wipe with a boarder aboard")
	# A pirate-style ship: drones only, no players ever. Shooting its drones
	# (pistol) leaves it crewless.
	if not Defs.RESPAWN_ABOARD_WHEN_BOARDED and not _boarded_block(cs):
		fails.append("capture: respawn not blocked on a boarded ship")
	request_sit()
	if not _captures.has(1):
		fails.append("capture: could not start taking a crewless ship")
	for i in 60 * 3:
		_step_captures(1.0 / 60.0)
	crew[9101].dead = 0.0   # an owner comes back aboard alive: the take stops
	_step_captures(1.0 / 60.0)
	if _captures.has(1):
		fails.append("capture: went on with an owner crewman aboard")
	crew[9101].dead = 5.0
	request_sit()
	for i in int(60 * (Defs.CAPTURE_HOLD + 0.5)):
		_step_captures(1.0 / 60.0)
	if cs.team != mine:
		fails.append("capture: the ship did not change team after the hold")
	elif crew[1].ship != cid or crew[1].seat != "helm":
		fails.append("capture: the captor is not in the cockpit")
	if cs.has_meta("bots_gone"):
		fails.append("capture: the new owners' seat bots stay barred")
	_crew_test_hand_los(cs, fails)
	crew.erase(9101)
	crew[1].ship = 0
	crew[1].seat = ""
	ships.erase(cid)
	cs.queue_free()


## Hand shots (pistol, drones) stop at walls, closed doors and decks (vision r4).
func _crew_test_hand_los(s: Node, fails: Array) -> void:
	var door_k := Vector4i(-1, 0, 0, -1)
	var wall := []
	for t: Vector3i in Interior.tiles(s):
		if not Interior.walkable(s, t):
			continue
		for d in [Vector3i(1, 0, 0), Vector3i(0, 0, 1)]:
			var n: Vector3i = t + d
			if not Interior.walkable(s, n):
				continue
			var k := Interior.door_key(t, n)
			if s.door_set.has(k) and door_k.w < 0:
				door_k = k
			elif wall.is_empty() and not Interior.connected(s, t, n):
				wall = [t, n]
	if door_k.w < 0:
		fails.append("hand los: no door on a Ranger to test")
	else:
		var tt: Array = Interior.door_tiles(door_k)
		var a := Interior.tile_center(tt[0])
		var b := Interior.tile_center(tt[1])
		var was: int = s.doors.get(door_k, Interior.DOOR_OPEN)
		s.doors[door_k] = Interior.DOOR_OPEN
		if not Interior.line_of_sight(s, a, b):
			fails.append("hand los: an open door stops a shot")
		s.doors[door_k] = Interior.DOOR_CLOSED
		if Interior.line_of_sight(s, a, b):
			fails.append("hand los: a shot passes a closed door")
		s.doors[door_k] = was
	if wall.is_empty():
		fails.append("hand los: no wall between walkable tiles on a Ranger")
	elif Interior.line_of_sight(s, Interior.tile_center(wall[0]), Interior.tile_center(wall[1])):
		fails.append("hand los: a shot passes a wall")
	var any_t: Vector3i = wall[0] if not wall.is_empty() else Vector3i.ZERO
	if Interior.line_of_sight(s, Interior.tile_center(any_t), Interior.tile_center(any_t + Vector3i(0, 1, 0))):
		fails.append("hand los: a shot passes a deck")
	if not Interior.line_of_sight(s, Interior.tile_center(any_t), Interior.tile_center(any_t) + Vector3(0.3, 0, 0.2)):
		fails.append("hand los: a shot inside one tile is refused")


func _crew_test_walls(own: Node, fails: Array) -> void:
	var wall := []
	var hatchless := []
	for t: Vector3i in Interior.tiles(own):
		for d in [Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 1, 0)]:
			var n: Vector3i = t + d
			if Interior.walkable(own, t) and Interior.walkable(own, n) and not Interior.connected(own, t, n):
				if d.y == 0 and wall.is_empty():
					wall = [t, n]
				elif d.y != 0 and hatchless.is_empty():
					hatchless = [t, n]
	if wall.is_empty():
		fails.append("no wall between parts to test (preset has a door everywhere?)")
	else:
		var a := Interior.tile_center(wall[0])
		var pos := a
		for i in 60:
			pos = Interior.move(own, pos, (Interior.tile_center(wall[1]) - a).normalized() * 0.1, true)
		if Interior.tile_of(pos) != wall[0]:
			fails.append("crew walked through a wall with no door")
		if Interior.edge_open(own, wall[0], wall[1]):
			fails.append("air and fire pass a wall with no door")
	# A door: crew pass even when they start off to the side of it.
	var edges: Array = Interior.door_edges(own)
	for k: Vector4i in edges:
		if Interior.is_hatch(k):
			continue
		var dt: Array = Interior.door_tiles(k)
		var side := Vector3(0, 0, 0.3 * Interior.TILE) if dt[0].x != dt[1].x else Vector3(0.3 * Interior.TILE, 0, 0)
		var start: Vector3 = Interior.tile_center(dt[0]) + side
		if not Interior.can_stand(own, start):
			continue
		var pos := start
		var dir: Vector3 = Interior.tile_center(dt[1]) - Interior.tile_center(dt[0])
		var through := false
		for i in 50:
			pos = Interior.move(own, pos, dir.normalized() * 0.1, true)
			through = through or Interior.tile_of(pos) == dt[1]
		if not through:
			fails.append("crew could not get through a door from beside it (%s -> %s, start %s end %s, types %s)" % [str(dt[0]), str(dt[1]), str(start), str(pos), str(Interior.tiles(own).get(dt[0], []).map(func(i): return own.types[i])) + str(Interior.tiles(own).get(dt[1], []).map(func(i): return own.types[i]))])
		break
	if not hatchless.is_empty():
		var c := Interior.tile_center(hatchless[0])
		if Interior.climb(own, c, 1) != c:
			fails.append("climbed between decks with no deck hatch")
	for problem in FloorPlan.audit():
		fails.append("floor plan " + problem)
	for design_name in Designs.ORDER:
		var d := DesignLib.get_design(design_name)
		var lost: Array = Doorways.unreachable(d.cells, Doorways.of_design(d))
		var sealed: Array = Doorways.unreachable(d.cells, Doorways.every_spot(d.cells))
		for i in sealed:
			lost.erase(i)   # boxed in by armour: no door could ever reach it
		if not lost.is_empty():
			fails.append("%s: auto doors leave %s unreachable" % [design_name, d.cells[lost[0]][0]])


func _run_crew_test() -> void:
	Net.settings.bots = 0
	await get_tree().process_frame
	await get_tree().process_frame
	var fails := []
	var own = ships[_sorted_ship_ids()[0]]
	var enemy = null
	for id in ships:
		if ships[id].team != own.team:
			enemy = ships[id]
			break
	# Stand up next to a hull module, break it, repair it.
	request_stand()
	var m: int = own.types.find("reactor")
	var rc: Vector3i = own.cells[m]
	var hull: int = own.types.find("hull")
	var hc: Vector3i = own.cells[hull]
	_put_on_foot(1, own.ship_id, Interior.tile_center(Vector3i(hc)))
	own.set_module_hp(hull, 10.0)
	if Interior.work_target(own, avatar_pos[1][1], true) != hull:
		fails.append("work target is not the damaged hull")
	for i in 60:
		work(own.ship_id, hull, 1.0 / 60.0)
	if own.hp[hull] <= 10.0:
		fails.append("repair did nothing")
	# Fire and breach in the hull tile: R puts out the fire, then seals the breach.
	var ht := Vector3i(hc)
	own.fires = {ht: 1.0}
	own.breaches = {ht: 0.0}
	# Bare hands are slow (FTL); an extinguisher in hand is 3x faster.
	for i in 60 * 3:
		work(own.ship_id, hull, 1.0 / 60.0)
	if not own.fires.has(ht):
		fails.append("bare hands put a full fire out as fast as an extinguisher")
	own.fires = {ht: 1.0}
	crew[1]["item"] = {"kind": "extinguisher", "n": 1, "ship": own.ship_id, "from": -1}
	for i in 60 * 3:
		work(own.ship_id, hull, 1.0 / 60.0)
	if own.fires.has(ht):
		fails.append("fire not put out with an extinguisher")
	crew[1]["item"] = {}
	for i in 60 * 5:
		work(own.ship_id, hull, 1.0 / 60.0)
	if own.breaches.has(ht):
		fails.append("breach not sealed")
	own.breaches = {ht: 0.0}
	var o2: float = own.oxygen
	Hazards.step(own, 1.0, self)
	if own.oxygen >= o2:
		fails.append("breach does not vent oxygen")
	own.breaches = {}
	# Air (FTL O2): an O2 generator refills much faster than the cockpit alone,
	# a broken one makes none, an open outer hatch vents its room.
	var own_o2 := {}
	for k in own.types.size():
		if own.types[k] == "o2":
			own_o2[k] = true
			own.types[k] = "hull"   # measure the cockpit alone
	var cockpit_only: float = Hazards.o2_refill(own)
	if cockpit_only <= 0.0 or (own.types.find("o2") < 0 and cockpit_only != Defs.HELM_O2_REFILL):
		fails.append("no cockpit air without an O2 generator")
	if hull >= 0:
		own.types[hull] = "o2"
		if Hazards.o2_refill(own) <= cockpit_only:
			fails.append("O2 generator makes no more air than the cockpit")
		# Break every O2 generator (presets carry their own since builder-o2).
		var saved_hp := {}
		for k in own.types.size():
			if own.types[k] == "o2":
				saved_hp[k] = own.hp[k]
				own.hp[k] = 0.0
		if Hazards.o2_refill(own) != 0.0:
			fails.append("broken O2 generator still makes air")
		for k in saved_hp:
			own.hp[k] = saved_hp[k]
		own.types[hull] = "hull"
	for k in own_o2:
		own.types[k] = "o2"
	var hk := Vector4i(ht.x, ht.y, ht.z, 2)
	own.doors[hk] = Interior.DOOR_OPEN
	own.air[ht] = 100.0
	Hazards.step(own, 1.0, self)
	# The room bleeds into the open corridors around it (2 m cells make big
	# open rooms), so measure the drop, not a fixed level.
	if own.air.get(ht, 100.0) > 100.0 - Hazards.O2_VENT_DRAIN * 0.2:
		fails.append("open outer hatch does not vent its room (air %.1f)" % own.air.get(ht, 100.0))
	own.doors.erase(hk)
	own.air = {}
	own.oxygen = 100.0
	# USE (G) hauls a battery from the reactor to an energy gun (Supply).
	own.reactor_store = Supply.REACTOR_STORE
	Supply.drain_energy(own, 1.0)
	Supply.pack(own)
	_put_on_foot(1, own.ship_id, Interior.tile_center(Vector3i(rc)))
	var ua: Dictionary = Interior.use_action(own, avatar_pos[1][1], crew[1], crew, 1)
	if ua.get("do", "") != "take_cell":
		fails.append("USE at the reactor does not take a cell: %s" % ua)
	for i in 70:
		work(own.ship_id, m, 1.0 / 60.0)
	if crew[1].get("carry", 0) == 1:
		fails.append("R (fix) took a cell: hauling must be USE only")
	for i in 70:
		use_item(own.ship_id, 1.0 / 60.0, i == 0)
	if crew[1].get("carry", 0) != 1:
		fails.append("no power cell taken at the reactor")
	# Carry lots (G answer 9): keep holding to take more, up to CARRY_LOADS.
	for i in ceili(Defs.CELL_PICKUP_TIME * 60.0) * (Defs.CARRY_LOADS + 1) + 10:
		use_item(own.ship_id, 1.0 / 60.0, false)
	if int(crew[1].get("carry", 0)) != mini(Defs.CARRY_LOADS, int(Supply.REACTOR_STORE)):
		fails.append("holding USE at the reactor took %d batteries, wanted %d" % [int(crew[1].get("carry", 0)), mini(Defs.CARRY_LOADS, int(Supply.REACTOR_STORE))])
	crew[1].carry = 1
	var gun := -1
	for i in own.types.size():
		if Supply.kind(own.types[i]) == "energy" and Defs.MODULES[own.types[i]].has("weapon") and own.cells[i].y == 0:
			gun = i
			break
	own.store[gun] = 0.0
	var gc: Vector3i = own.cells[gun]
	_put_on_foot(1, own.ship_id, Interior.tile_center(Interior.nearest_walkable(own, Vector3i(gc))))
	var ga: Dictionary = Interior.use_action(own, avatar_pos[1][1], crew[1], crew, 1)
	if ga.get("do", "") != "plug" or not Defs.MODULES[own.types[ga.module]].has("weapon"):
		fails.append("carrying a cell, USE does not plug it into the gun: %s" % ga)
	use_item(own.ship_id, 1.0 / 60.0, true)
	if crew[1].carry != 1:
		fails.append("a tap plugged the battery in: plugging is a hold with a bar (vision Q14)")
	for i in ceili(Defs.CELL_PLUG_TIME * 60.0) + 2:
		use_item(own.ship_id, 1.0 / 60.0, false)
	if own.store[gun] < 1.0 or crew[1].carry != 0:
		fails.append("battery not delivered to the gun after holding G")
	# Door control (G answer 28): at the door, or from a manned control room;
	# never from the pilot seat or across the ship.
	var dk = null
	for k3 in own.doors:
		if not Interior.is_hatch(k3) and own.doors[k3] != Interior.DOOR_BROKEN:
			dk = k3
			break
	if dk != null:
		var dmid := Interior.door_mid(dk)
		var far_t := Interior.tile_of(dmid)
		for t3 in Interior.tiles(own):
			var tc := Interior.tile_center(t3)
			if t3.y == dk.y and Interior.walkable(own, t3) and Vector2(tc.x - dmid.x, tc.z - dmid.z).length() > 6.0:
				far_t = t3
				break
		var st0: int = own.doors[dk]
		_put_on_foot(1, own.ship_id, Interior.tile_center(far_t))
		toggle_door(own.ship_id, dk)
		if own.doors[dk] != st0:
			fails.append("a door was worked from across the ship")
		_put_on_foot(1, own.ship_id, Vector3(dmid.x, Interior.tile_center(Interior.tile_of(dmid)).y, dmid.z))
		toggle_door(own.ship_id, dk)
		if own.doors[dk] == st0:
			fails.append("Q at the door did not work it")
		toggle_door(own.ship_id, dk)
		_put_in_seat(1, own.ship_id, "helm")
		toggle_door(own.ship_id, dk)
		lockdown(own.ship_id)
		if own.doors[dk] != st0:
			fails.append("the pilot seat worked a door (only the control room may)")
		var ci := -1
		for i3 in own.types.size():
			if own.types[i3] in ["o2", "scanner", "medbay"] and own.hp[i3] > 0.0:
				ci = i3
				break
		if ci >= 0:
			var was_t: String = own.types[ci]
			own.types[ci] = "control"
			_put_in_seat(1, own.ship_id, "control")
			if not own.control_manned("doors"):
				fails.append("a manned control room does not run doors")
			toggle_door(own.ship_id, dk)
			if own.doors[dk] == st0:
				fails.append("the control room seat could not work a door")
			lockdown(own.ship_id)
			own.types[ci] = was_t
		own.doors[dk] = st0
		_put_on_foot(1, own.ship_id, Interior.tile_center(far_t))
	# Medbay heals.
	var mb: int = own.types.find("medbay")
	var mc: Vector3i = own.cells[mb]
	_put_on_foot(1, own.ship_id, Interior.tile_center(Vector3i(mc)))
	crew[1].hp = 40.0
	_hurt_crew_inside(1.0)
	if crew[1].hp <= 40.0:
		fails.append("medbay did not heal")
	# Seats are walked to (G): F only mans the station you stand at.
	var far := Interior.tile_center(Interior.seat_tile(own, "helm"))
	var gseat := ""
	for st in own.seats():
		if st != "helm" and far.distance_to(Interior.tile_center(Interior.seat_tile(own, st))) > Interior.REACH * 1.5:
			gseat = st
	if gseat != "":
		_put_on_foot(1, own.ship_id, far)
		for p in crew.keys():
			if p != 1 and crew[p].ship == own.ship_id and crew[p].seat == gseat:
				crew[p].seat = ""
		request_sit()
		if crew[1].seat == gseat:
			fails.append("took a far-away seat without walking there")
		_put_on_foot(1, own.ship_id, Interior.tile_center(Interior.seat_tile(own, gseat)))
		request_sit()
		if crew[1].seat != gseat:
			fails.append("F at a station did not man it")
		request_stand()
	# Doors: closed doors stop enemies but not crew; boarders can break them.
	var edges: Array = Interior.door_edges(own)
	if edges.is_empty():
		fails.append("ship has no doors")
	else:
		var k: Vector4i = edges[0]
		var dt: Array = Interior.door_tiles(k)
		var a := Interior.tile_center(dt[0])
		var step := (Interior.tile_center(dt[1]) - a)
		if own.doors.get(k, 0) != Interior.DOOR_CLOSED:
			fails.append("doors do not start closed")
		if Interior.move(own, a, step, false) != a:
			fails.append("enemy walked through a closed door")
		if Interior.move(own, a, step, true) == a:
			fails.append("crew blocked by their own door")
	# One ship model: every module cell is a tile in the same place; stacked
	# rooms connect by ladders.
	for i in own.cells.size():
		if Defs.family(own.types[i]) != "armor" and Interior.tile_of(Interior.tile_center(own.cells[i])) != own.cells[i]:
			fails.append("interior tile does not match module cell %s" % own.cells[i])
			break
	var climbed := false
	for t in Interior.tiles(own):
		if Interior.has_ladder(own, t, 1):
			var up := Interior.climb(own, Interior.tile_center(t), 1)
			climbed = Interior.tile_of(up) == t + Vector3i(0, 1, 0)
			break
	if not climbed:
		fails.append("no ladder between decks worked")
	_crew_test_walls(own, fails)
	# Control points: over budget, the pilot's priority decides what runs.
	own.crew_aboard = 1
	own.helm_manned = true
	own.cp_mode = 2
	own.assign_control()
	var was_on: int = own.cp_used
	own.helm_manned = false
	own.assign_control()
	if own.cp_supply() != Defs.CP_PER_PLAYER:
		fails.append("an empty helm still gave control")
	if Defs.CP_HOLD_WHEN_HELM_EMPTY and own.cp_used != was_on:
		fails.append("systems dropped when the pilot stood up")
	own.helm_empty_for = Defs.CP_HOLD_SECONDS + 1.0
	own.assign_control()
	if own.cp_used > Defs.CP_PER_PLAYER:
		fails.append("systems kept running long after the pilot left")
	own.helm_manned = true
	own.assign_control()
	own.helm_manned = true
	own.cp_mode = 1   # guns first
	own.assign_control()
	if own.cp_used > own.cp_supply():
		fails.append("control budget overspent")
	if own.cp_needed() > own.cp_supply() and own.offline_summary() == "":
		fails.append("nothing switched off although over the control budget")
	own.cp_mode = 3   # boarding first
	own.assign_control()
	if not own.is_online(own.types.find("pod")):
		fails.append("boarding priority did not power the pod bay")
	# Launch a boarding pod from the pod bay, land, sabotage. The enemy is
	# fully crewed, so its shields are online and bounce the first pod.
	enemy.helm_manned = true
	enemy.crew_aboard = enemy.seats().size()
	enemy.cp_mode = 2
	enemy.assign_control()
	for a in enemy.shield_arc_hp.size():
		enemy.shield_arc_hp[a] = Defs.MODULES.shield.shield_hp
	enemy.global_position = own.global_position + Vector3(0, 0, -60)
	# Physical shields: turn the enemy so its first generator faces the pod bay.
	if not enemy.shield_mods.is_empty():
		var ad: Vector3 = enemy.global_basis * enemy.arc_dir(0)
		ad.y = 0.0
		enemy.rotate_y(ad.signed_angle_to(Vector3(0, 0, 1), Vector3.UP))
	own.target_id = enemy.ship_id
	var pb: int = own.types.find("pod")
	var pc: Vector3i = own.cells[pb]
	_put_on_foot(1, own.ship_id, Interior.tile_center(Vector3i(pc)))
	var pod_aim: Vector3 = enemy.global_position - own.global_transform * own.cell_pos(pb)
	own.pod_loaded = false
	launch_pod(pod_aim)
	if _pods.has(1):
		fails.append("pod launched without a power cell")
	_put_on_foot(1, own.ship_id, Interior.tile_center(Vector3i(pc)))
	own.pod_loaded = true
	own.set_meta("pod_ready_at", 0.0)
	launch_pod(pod_aim)
	if not _pods.has(1):
		fails.append("pod did not launch")
	for i in 60 * 5:
		_step_pods(1.0 / 60.0)
	if crew[1].walk == enemy.ship_id or _pods.has(1) or crew[1].get("dead", 0.0) <= 0.0:
		fails.append("pod got through a healthy shield (or the boarder survived it)")
	# A pod fired into empty space runs out of fuel: the boarder dies.
	crew[1].dead = 0.0
	_put_on_foot(1, own.ship_id, Interior.tile_center(Vector3i(pc)))
	own.pod_loaded = true
	own.set_meta("pod_ready_at", 0.0)
	launch_pod(Vector3.UP)
	for i in 60 * int(Defs.POD_FUEL_TIME + 1.0):
		_step_pods(1.0 / 60.0)
	if _pods.has(1) or crew[1].get("dead", 0.0) <= 0.0:
		fails.append("a pod that misses does not kill its boarder")
	# Drop the enemy's shield arcs: the next pod gets through.
	crew[1].dead = 0.0
	for a in enemy.shield_arc_hp.size():
		enemy.damage_shield(99999.0, a)
	_put_on_foot(1, own.ship_id, Interior.tile_center(Vector3i(pc)))
	own.pod_loaded = true
	own.set_meta("pod_ready_at", 0.0)
	launch_pod(pod_aim)
	for i in 60 * 5:
		_step_pods(1.0 / 60.0)
	if crew[1].walk != enemy.ship_id:
		fails.append("pod did not land on the enemy")
	else:
		if enemy.breaches.is_empty():
			fails.append("pod landing made no breach")
		var target: int = Interior.work_target(enemy, avatar_pos[1][1], false)
		if target < 0:
			fails.append("nothing to sabotage at the boarding point")
			target = 0
		var before: float = enemy.hp[target]
		for i in 60 * 5:
			work(enemy.ship_id, target, 1.0 / 60.0)
		if enemy.hp[target] >= before:
			# A closed door in reach takes the R press first; that is fine too.
			var any_door := false
			for k2 in enemy.doors:
				if enemy.doors[k2] == Interior.DOOR_BROKEN:
					any_door = true
			if not any_door:
				fails.append("sabotage did nothing")
	# Pathways are targets (G): a destroyed corridor cell is not walkable, cuts
	# the way through, vents the rooms beside it, and is rebuilt from its edge.
	crew[1].dead = 0.0
	var hull_i := -1
	for i in own.types.size():
		if Defs.family(own.types[i]) == "hull" and own.hp[i] > 0.0:
			for d in Doorways.STEPS:
				if d.y == 0 and Interior.walkable(own, own.cells[i] + d) and Interior.connected(own, own.cells[i], own.cells[i] + d):
					hull_i = i
			if hull_i >= 0:
				break
	if hull_i < 0:
		fails.append("no corridor cell to test severing on")
	else:
		var hc2: Vector3i = own.cells[hull_i]
		var nb := hc2
		for d in Doorways.STEPS:
			if d.y == 0 and Interior.walkable(own, hc2 + d) and Interior.connected(own, hc2, hc2 + d):
				nb = hc2 + d
				break
		# A PLANNED part (ghost, never built) is sealed floor, not a hole.
		own.ghost[hull_i] = 1
		if not Interior.walkable(own, hc2):
			fails.append("a planned (ghost) part is a hole: printed ships would vent")
		own.ghost[hull_i] = 0
		# Stage 1 (broken, hp 0) stays walkable; stage 2 (gone: broken off,
		# a blueprint slot) is a hole (G 2026-12-10).
		own.set_module_hp(hull_i, 0.0)
		if not Interior.walkable(own, hc2):
			fails.append("a broken (not destroyed) corridor is not walkable")
		own.ghost[hull_i] = 1
		own._mark_lost(hull_i)
		if Interior.walkable(own, hc2) or Interior.connected(own, hc2, nb):
			fails.append("a destroyed corridor cell is still walkable")
		if Interior.reachable(own, nb).has(hc2):
			fails.append("reachable() walks through a destroyed corridor")
		own.fires = {}
		own.breaches = {}
		own.air[nb] = 100.0
		Hazards.step(own, 1.0, self)
		if own.air.get(nb, 100.0) >= 99.0:
			fails.append("a room next to a destroyed corridor does not vent")
		# Rebuild it from the neighbouring tile, standing at the edge.
		var edge: Vector3 = Interior.tile_center(nb) + Vector3(hc2 - nb) * (Interior.TILE * 0.5 - 0.35)
		_put_on_foot(1, own.ship_id, Interior.tile_center(nb))
		avatar_pos[1] = [own.ship_id, edge, 0.0, ""]
		var tgt: int = Interior.work_target(own, edge, true)
		if tgt != hull_i:
			fails.append("R at the edge of a destroyed corridor does not pick it (got %d, can_stand %s)" % [tgt, Interior.can_stand(own, edge)])
		for k2 in 60 * 30:
			work(own.ship_id, hull_i, 1.0 / 60.0)
		if not Interior.walkable(own, hc2):
			fails.append("a rebuilt corridor cell is not walkable again (hp %.0f ghost %d)" % [own.hp[hull_i], own.ghost[hull_i]])
		# A hit on the part you stand in hurts you (FTL), standing on a cell
		# that is destroyed kills you.
		crew[1].hp = Defs.CREW_HP
		avatar_pos[1] = [own.ship_id, Interior.tile_center(hc2), 0.0, ""]
		crew_impact(own, hull_i)
		if crew[1].hp >= Defs.CREW_HP:
			fails.append("a hit on the part you stand in does not hurt you")
		own.ghost[hull_i] = 1
		own._mark_lost(hull_i)
		_hurt_crew_inside(0.1)
		if not crew[1].get("eva", false) or not evas.has(1):
			fails.append("standing on a destroyed cell does not blow you out")
		else:
			# Outside: the suit's air runs down, a hole or a hatch lets you in.
			var air0: float = evas[1].air
			Eva.step(self, 1.0)
			if not evas.has(1) or evas[1].air >= air0:
				fails.append("suit air does not run down outside")
			if evas.has(1):
				evas[1].pos = Eva.entries(self, crew[1].team, evas[1].pos, 50.0)[0].pos if not Eva.entries(self, crew[1].team, evas[1].pos, 50.0).is_empty() else evas[1].pos
				eva_enter()
				if crew[1].get("eva", false) or crew[1].walk != own.ship_id:
					fails.append("could not get back in through the hole")
		# Out through a hatch and back in.
		var hatch_k = null
		for k4 in own.doors:
			if Interior.is_hatch(k4):
				hatch_k = k4
				break
		if hatch_k == null:
			fails.append("no hatch to test going outside with")
		else:
			_put_on_foot(1, own.ship_id, Interior.tile_center(Vector3i(hatch_k.x, hatch_k.y, hatch_k.z)))
			eva_exit()
			if crew[1].get("eva", false):
				fails.append("E on a hatch right after coming in throws you back out")
			crew[1]["eva_in_at"] = -99.0
			eva_exit()
			if not crew[1].get("eva", false):
				fails.append("E on a hatch does not take you outside")
			else:
				# The ship flies and turns: floating still, you stay beside it.
				var keep: Vector3 = own.global_transform.affine_inverse() * (evas[1].pos as Vector3)
				var gt0: Transform3D = own.global_transform
				var v0: Vector3 = own.velocity
				own.velocity = Vector3(30, 0, 0)
				evas[1].vel = own.velocity   # stepped out of a ship already flying
				for k9 in 120:
					own.global_position += own.velocity / 60.0
					own.rotate_y(0.6 / 60.0)
					Eva.step(self, 1.0 / 60.0)
				if evas.has(1) and (own.global_transform * keep).distance_to(evas[1].pos) > 0.5:
					fails.append("a moving, turning ship leaves a still suit behind (%.1f m)" % (own.global_transform * keep).distance_to(evas[1].pos))
				own.global_transform = gt0
				own.velocity = v0
				if evas.has(1):
					evas[1].erase("frame")
					evas[1].pos = Eva.hatch_outside(own, hatch_k)
				eva_enter()
				if crew[1].get("eva", false):
					fails.append("could not get back in through the hatch")
		# A hatch whose part was blown away is not a way in (QA r5 ping-pong).
		if hatch_k != null:
			var hatch_t: Vector3i = Vector3i(hatch_k.x, hatch_k.y, hatch_k.z)
			var hp_i: int = Interior.tiles(own)[hatch_t][0]
			own.ghost[hp_i] = 1
			own._mark_lost(hp_i)
			for wy in Eva.entries(self, crew[1].team, Eva.hatch_outside(own, hatch_k), 50.0):
				if wy.hatch and wy.tile == hatch_t:
					fails.append("a destroyed hatch still lets you in onto its hole")
					break
			own.ghost[hp_i] = 0
			own.lost[hp_i] = 0
		# An enemy hatch lets you in too (G: "any hatch"), and is left open.
		var ek = null
		for k7 in enemy.doors:
			if Interior.is_hatch(k7):
				ek = k7
				break
		if ek != null:
			enemy.doors[ek] = Interior.DOOR_CLOSED
			eva_start(1, Eva.hatch_outside(enemy, ek), enemy.velocity)
			eva_enter()
			if crew[1].walk == enemy.ship_id:
				fails.append("an enemy hatch lets you in at once (G: long forced entry)")
			for k8 in 60 * int(Eva.FORCE_TIME + 1.0):
				Eva.step(self, 1.0 / 60.0)
			if crew[1].walk != enemy.ship_id:
				fails.append("could not get into an enemy ship by its hatch")
			elif enemy.doors[ek] != Interior.DOOR_OPEN:
				fails.append("an enemy coming in by hatch leaves it shut")
			enemy.doors[ek] = Interior.DOOR_CLOSED
		own.ghost[hull_i] = 0
		own.lost[hull_i] = 0
		own.set_module_hp(hull_i, own.max_hp[hull_i])
		crew[1].dead = 0.0
		crew[1].hp = Defs.CREW_HP
	# v0.15 (G): sitting down with batteries in hand puts them back in the
	# reactor instead of losing them.
	var bwas_seat: String = crew[1].seat
	var bwas_ship: int = crew[1].ship
	request_seat(own.ship_id, "crew")
	own.reactor_store = 0.0
	crew[1].carry = 2
	var free_st := ""
	for st in own.seats():
		if not seat_taken(own.ship_id, st):
			free_st = st
			break
	if free_st == "":
		fails.append("no free seat to test the battery return")
	else:
		_put_in_seat(1, own.ship_id, free_st)
		if absf(own.reactor_store - 2.0) > 0.01 or crew[1].carry != 0:
			fails.append("sitting with 2 batteries left the reactor at %.1f (want 2)" % own.reactor_store)
		# A full store keeps the rest in hand, never deletes it.
		_put_on_foot(1, own.ship_id, Interior.tile_center(Interior.seat_tile(own, free_st)))
		own.reactor_store = Supply.reactor_hold(own)
		crew[1].carry = 1
		_put_in_seat(1, own.ship_id, free_st)
		if crew[1].carry != 1:
			fails.append("a battery that did not fit the full reactor was deleted")
		crew[1].carry = 0
	if bwas_seat != "":
		_put_in_seat(1, bwas_ship, bwas_seat)
	# v0.15 (G: "you cant extinguish the fire sometimes"): holding R on a
	# fire puts it out within the promised time, bare-handed, and it stays out.
	var ft: Vector3i = Interior.seat_tile(own, "helm")
	own.fires = {ft: 1.0}
	own.breaches = {}
	var fl: Vector3 = Interior.open_spot(own, ft, Interior.tile_center(ft))
	var fsec := 0.0
	while own.fires.has(ft) and fsec < Hazards.EXTINGUISH_TIME + 1.0:
		Hazards.work(own, fl, 0.1, false)
		fsec += 0.1
	if own.fires.has(ft):
		fails.append("bare hands did not put a full fire out in %.1f s" % fsec)
	for _k in 30:
		Hazards.step(own, 0.1, self)
	if own.fires.has(ft):
		fails.append("a fire put out came back by itself")
	own.fires = {}
	# v0.15 (G): a crew member with whatever they carry fits inside one
	# block (2 m): nothing pokes through the deck above when people look in.
	for kind in ["cell", "shell", "rocket", "ore", "core"]:
		var av: Dictionary = Art.avatar(0)
		var root: Node3D = av.root
		var stack := CrewProps.make_stack(kind, Defs.CARRY_LOADS if kind != "core" else 1)
		Art.avatar_hold(av, stack, "pile" if av.has("pile") else "shoulder")
		var box := CrewProps._aabb(root, Transform3D.IDENTITY)
		var top := box.end.y
		var foot := box.position.y
		print("[crew-test] avatar + %d %s: %.2f m tall (%.2f..%.2f), %.2f x %.2f m" % [Defs.CARRY_LOADS, kind, top - foot, foot, top, box.size.x, box.size.z])
		if top - foot > Unit.CELL * 0.95 or box.size.x > Unit.CELL * 0.6 or box.size.z > Unit.CELL * 0.6:
			fails.append("crew carrying %d %s is %.2f x %.2f x %.2f m: must fit one 2 m block" % [Defs.CARRY_LOADS, kind, box.size.x, top - foot, box.size.z])
		root.free()
	# G: lost parts are not rebuilt mid battle; after a calm spell they are.
	var lost_i := -1
	for i in own.types.size():
		if Defs.family(own.types[i]) == "thruster" and own.hp[i] > 0.0:
			lost_i = i
			break
	if lost_i >= 0:
		own.ghost[lost_i] = 1
		own.lost[lost_i] = 1
		own.set_module_hp(lost_i, 0.0)
		own.last_hit = Time.get_ticks_msec() / 1000.0
		own.assign_control()
		own.heal_module(lost_i, 1000.0)
		if own.hp[lost_i] > 0.0:
			fails.append("a lost part was rebuilt mid battle")
		own.last_hit = -100.0
		own.last_fired = -100.0
		own.assign_control()
		own.heal_module(lost_i, 1000.0)
		if own.hp[lost_i] <= 0.0 and Economy.current == null:
			fails.append("a lost part could not be rebuilt after the battle")
		own.ghost[lost_i] = 0
		own.lost[lost_i] = 0
		own.set_module_hp(lost_i, own.max_hp[lost_i])
	# G: an extra player is never a downside: with every seat taken they
	# still come aboard on foot.
	var was_seat: String = crew[1].seat
	var was_ship: int = crew[1].ship
	request_seat(own.ship_id, "crew")
	if crew[1].walk != own.ship_id or crew[1].seat != "" or not Interior.can_stand(own, avatar_pos[1][1]):
		fails.append("joining as crew on foot did not put you aboard standing")
	if was_seat != "":
		_put_in_seat(1, was_ship, was_seat)
	# Every preset: ladders climb both ways; F at a ladder foot never seats you
	# on another deck (QA r4, Ranger).
	for dn in DesignLib.names():
		var lid: int = _next_ship_id
		_next_ship_id += 1
		_spawner.spawn({"id": lid, "team": 0, "design": dn, "design_data": DesignLib.get_design(dn), "slot": 0, "pos": Vector3(0, 1200, 0), "yaw": 0.0})
		var ls = ships.get(lid)
		if ls == null:
			continue
		for p in Interior.ladder_audit(ls):
			fails.append("%s %s" % [dn, p])
		for p in Interior.sink_audit(ls):
			fails.append("%s %s" % [dn, p])
		for t in Interior.tiles(ls):
			if Interior.has_ladder(ls, t, 1):
				var foot: Vector3 = Interior.tile_center(t) + (Interior.ladder_spot_of(ls, t)[0] as Vector3)
				var st := nearest_free_seat(ls, foot)
				if st != "" and Interior.seat_tile(ls, st).y != t.y:
					fails.append("%s ladder %s: F seats you on another deck (%s)" % [dn, str(t), st])
		ships.erase(lid)
		ls.queue_free()
	_crew_test_capture(fails)
	if fails.is_empty():
		print("CREW TEST PASS")
		get_tree().quit(0)
	else:
		print("CREW TEST FAIL: ", fails)
		get_tree().quit(1)


## Dev aid: saves screenshots of a running game so changes can be looked at
## without a person at the screen. --shot=prefix  (writes prefix_1.png ...)
func _take_screenshots(prefix: String) -> void:
	# Optional: --view=N (Clarity view), --seat=gun1, --mouse=x,y, --f=F3F4 toggles.
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--view="):
			Clarity.view = int(a.trim_prefix("--view=")) as Clarity.View
		if a == "--globe-big":
			Globe.big = true
		if a == "--north-up":
			Globe.north_up = true
		if a.begins_with("--panel="):
			Clarity.panel_size = int(a.trim_prefix("--panel="))
		if a == "--help" and controller:
			controller._show_help = true
	for a in OS.get_cmdline_user_args():
		if a == "--gun-pov":
			Clarity.gun_pov = true   # dev screenshots of the over-the-gun view
		if a == "--gun-window":
			Clarity.gun_pov = false  # ... and of the big target window
		if a.begins_with("--seat="):
			await get_tree().create_timer(1.0).timeout
			var me := multiplayer.get_unique_id()
			if crew.has(me) and ships.has(crew[me].ship):
				request_seat(crew[me].ship, a.trim_prefix("--seat="))
		if a.begins_with("--mouse="):
			var xy := a.trim_prefix("--mouse=").split(",")
			get_tree().create_timer(5.5).timeout.connect(func():
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				Input.warp_mouse(Vector2(float(xy[0]), float(xy[1]))))
	var gap := 3.0
	var count := 3
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--burst="):
			count = int(a.trim_prefix("--burst="))
			gap = 0.12
		if a.begins_with("--shot-gap="):
			gap = float(a.trim_prefix("--shot-gap="))
		if a.begins_with("--speed="):
			Net.settings["shot_speed"] = float(a.trim_prefix("--speed="))
	for i in count:
		await get_tree().create_timer(6.0 if i == 0 else gap).timeout
		if i == 1 and "--shot-dead-late" in OS.get_cmdline_user_args():
			# Killcam test: die after the fight has been running a while.
			var me1 := multiplayer.get_unique_id()
			if crew.has(me1) and ships.has(crew[me1].ship):
				if controller and controller._fx:
					controller._fx.last_shooter = _nearest_enemy(crew[me1].team, ships[crew[me1].ship].global_position)
				_kill(me1)
		if i == 0:
			var me := multiplayer.get_unique_id()
			if crew.has(me) and ships.has(crew[me].ship):
				ships[crew[me].ship].target_id = _nearest_enemy(crew[me].team, ships[crew[me].ship].global_position)
				ships[crew[me].ship].target_module = 0
				if controller:
					controller._autofire[crew[me].seat] = true
				# --shot-damage: a spread of damage on you and your target
				# (rings, cracks, broken X) for clarity screenshots.
				if "--shot-damage" in OS.get_cmdline_user_args():
					var dme = ships[crew[me].ship]
					for ds in [dme, ships.get(dme.target_id)]:
						if ds == null:
							continue
						for k in ds.types.size():
							if Defs.family(ds.types[k]) not in ["helm", "reactor"]:
								ds.set_module_hp(k, ds.max_hp[k] * [1.0, 0.5, 0.35, 0.2, 0.08, 0.0, 1.0][k % 7])
							if k % 11 == 3 and ds.has_method("part_gone"):
								ds.ghost[k] = 1   # destroyed: a hole (weapons' impact branch)
								ds._mark_lost(k)
				if "--shot-scan" in OS.get_cmdline_user_args():
					# Turn one hull block into a deep scanner to show the view.
					var sc = ships[crew[me].ship]
					sc.types[sc.types.find("hull")] = "deep_scanner"
				if "--shot-pod" in OS.get_cmdline_user_args() and ships[crew[me].ship].types.has("pod"):
					# Boarding pod view test: launch at the nearest enemy.
					var ps = ships[crew[me].ship]
					var foe = ships.get(_nearest_enemy(crew[me].team, ps.global_position))
					var pb: int = ps.types.find("pod")
					var aim: Vector3 = (foe.global_position - ps.global_position) if foe else -ps.global_basis.z
					if controller:
						var an := aim.normalized()
						controller._aim_yaw = atan2(-an.x, -an.z)
						controller._aim_pitch = asin(clampf(an.y, -1.0, 1.0))
					_launch(me, crew[me], ps, pb, aim.normalized())
				elif "--shot-dead" in OS.get_cmdline_user_args():
					# Death view test: the nearest enemy "killed" us.
					var foe := _nearest_enemy(crew[me].team, ships[crew[me].ship].global_position)
					if controller and controller._fx:
						controller._fx.last_shooter = foe
					_kill(me)
				elif "--shot-inside" in OS.get_cmdline_user_args():
					var sh = ships[crew[me].ship]
					request_stand()
					if "--shot-crewed" in OS.get_cmdline_user_args():
						# Dev: two teammates seated (cockpit + gun 1) for name-tag shots.
						var names := ["Mara", "Jonas"]
						var seats := ["helm", "gun1"]
						for k in 2:
							var fake := 9001 + k
							Net.players[fake] = names[k]
							crew[fake] = {"team": crew[me].team, "ship": sh.ship_id, "seat": seats[k], "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
					if "--shot-by-drone" in OS.get_cmdline_user_args():
						# Dev (capture r5 still): you on foot beside a working drone on
						# your own ship; another drone on that deck shot down (husk).
						get_tree().create_timer(7.0).timeout.connect(func():
							var ds: Array = Array(drone_seats(sh)).filter(func(x): return not x in ["helm", "gun1"])
							if ds.is_empty():
								return
							# The closest pair on one deck: one works, one is shot (husk).
							var pick := [str(ds[0]), ""]
							var pd := INF
							for a8 in ds:
								for b8 in ds:
									var ta8 := Interior.seat_tile(sh, str(a8))
									var tb8 := Interior.seat_tile(sh, str(b8))
									if a8 != b8 and ta8.y == tb8.y and Vector3(ta8 - tb8).length() < pd:
										pd = Vector3(ta8 - tb8).length()
										pick = [str(a8), str(b8)]
							var dt := Interior.seat_tile(sh, pick[0])
							if pick[1] != "":
								drone_down(sh, pick[1], 0)
							if "--by-husk" in OS.get_cmdline_user_args():
								# Before / after at the same seat: this drone is shot 4 s later.
								get_tree().create_timer(4.0).timeout.connect(func(): drone_down(sh, pick[0], 0))
							var best := Interior.tile_center(dt)
							for d7 in [Vector3i(0, 0, 1), Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, -1)]:
								var n7: Vector3i = dt + d7
								if Interior.walkable(sh, n7) and Interior.edge_open(sh, dt, n7):
									best = Interior.tile_center(n7)
									break
							_put_on_foot(me, sh.ship_id, best)
							_sync_crew.rpc(crew))
					if Array(OS.get_cmdline_user_args()).any(func(a): return str(a).begins_with("--shot-capture")):
						var cm := ""
						for a9 in OS.get_cmdline_user_args():
							if a9.begins_with("--shot-capture="):
								cm = a9.trim_prefix("--shot-capture=")
						_dev_capture_clip(me, cm)
					var st := Interior.seat_tile(sh, "helm")
					sh.fires = {Interior.nearest_walkable(sh, st + Vector3i(1, 0, 1)): 1.0}
					sh.breaches = {Interior.nearest_walkable(sh, st + Vector3i(-1, 0, 1)): 0.3}
					# --shot-doom=FAMILY: break that part and wear it 3/4 of the way to
					# destruction (G: parts about to go must look it).
					for a6 in OS.get_cmdline_user_args():
						if a6.begins_with("--shot-doom="):
							for k6 in sh.types.size():
								if Defs.family(sh.types[k6]) == a6.trim_prefix("--shot-doom="):
									sh.set_module_hp(k6, 0.0)
									if sh.ruin_shown.size() != sh.types.size():
										sh.ruin_shown.resize(sh.types.size())
									sh.ruin_shown[k6] = 3
									# Stand beside it so the shot shows it.
									if controller:
										var near6: Vector3i = sh.cells_of(k6)[0]
										for d6 in Interior.FLAT:
											if Interior.walkable(sh, near6 + d6):
												near6 = near6 + d6
												break
										var at6 := Interior.tile_center(near6)
										controller.teleport(at6)
										avatar_pos[me] = [sh.ship_id, at6, 0.0, ""]
									break
					# --shot-ladder: stand at the foot of a ladder whose deck also has
					# a ladder down, if any (the two-key ladder row).
					if "--shot-ladder" in OS.get_cmdline_user_args() and controller:
						var pick := Vector3i(0, -999, 0)
						for t7: Vector3i in Interior.tiles(sh):
							if Interior.has_ladder(sh, t7, 1) and (pick.y == -999 or Interior.has_ladder(sh, t7, -1)):
								pick = t7
						if pick.y != -999:
							var at7: Vector3 = Interior.tile_center(pick) + (Interior.ladder_spot_of(sh, pick)[0] as Vector3)
							controller.teleport(at7)
							avatar_pos[me] = [sh.ship_id, at7, 0.0, ""]
					# --shot-force: start forcing the nearest enemy ship's hatch.
					if "--shot-force" in OS.get_cmdline_user_args():
						for id9 in ships:
							var en9 = ships[id9]
							if en9.team != sh.team and en9.alive:
								for k9 in en9.doors:
									if Interior.is_hatch(k9):
										eva_start(me, Eva.hatch_outside(en9, k9), en9.velocity)
										eva_enter_as(me)
										break
								break
					# --shot-eva: float outside the first hatch (going-outside shots).
					if "--shot-eva" in OS.get_cmdline_user_args():
						for k5 in sh.doors:
							if Interior.is_hatch(k5):
								eva_start(me, Eva.hatch_outside(sh, k5) + Vector3(0, 0.5, 0), sh.velocity)
								break
					# --shot-sever: every corridor cell destroyed (cut-off view).
					if "--shot-sever" in OS.get_cmdline_user_args():
						for k3 in sh.types.size():
							if Defs.family(sh.types[k3]) == "hull":
								sh.set_module_hp(k3, 0.0)
								sh.ghost[k3] = 1   # destroyed (stage 2), not just broken
								sh._mark_lost(k3)
					# --shot-door-states: inner doors cycle closed / open / broken / locked (door look review).
					if "--shot-door-states" in OS.get_cmdline_user_args():
						var n8 := 0
						for k8 in sh.doors.keys():
							if not Interior.is_hatch(k8):
								sh.doors[k8] = [Interior.DOOR_CLOSED, Interior.DOOR_OPEN, Interior.DOOR_BROKEN, Interior.DOOR_CLOSED][n8 % 4]
								if n8 % 4 == 3:
									sh.locked_doors[k8] = true   # lockdown look
								n8 += 1
					# --shot-in-fire: stand in a fire at 60% health (danger warning shot).
					if "--shot-in-fire" in OS.get_cmdline_user_args() and controller:
						sh.fires[Interior.tile_of(controller._walk_pos)] = 1.0
						crew[me].hp = 60.0
					for arg in OS.get_cmdline_user_args():
						# --shot-broken=TYPE breaks the first part of that family (FTL state test).
						if arg.begins_with("--shot-broken="):
							for k in sh.types.size():
								if Defs.family(sh.types[k]) == arg.trim_prefix("--shot-broken="):
									sh.set_module_hp(k, 0.0)
									break
						if arg.begins_with("--zoom=") and controller:
							controller._zoom = float(arg.trim_prefix("--zoom="))
						# --shot-carry=KIND puts a battery ("cell") or goods in your hands;
						# --shot-bar=F shows the hold bar at F (crew v1 review shots).
						if arg.begins_with("--shot-carry="):
							# KIND:N carries N loads (G answer 9), e.g. cell:4.
							var kind := arg.trim_prefix("--shot-carry=").get_slice(":", 0)
							var cnt := maxi(1, int(arg.get_slice(":", 1))) if arg.contains(":") else 1
							var mine = crew.get(multiplayer.get_unique_id())
							if mine != null:
								if kind == "cell":
									mine.carry = cnt
								else:
									mine["item"] = {"kind": kind, "n": Items.per_hand(kind) * cnt, "ship": sh.ship_id, "from": -1}
							for k in sh.types.size():
								if Supply.kind(sh.types[k]) != "" and k < sh.store.size() and k % 2 == 0:
									sh.store[k] = sh.store_max[k] * 0.3
							Supply.pack(sh)
						if arg.begins_with("--crew-playtest="):
							var pt: Node = preload("res://scripts/dev/crew_playtest.gd").new()
							pt.arena = self
							pt.seconds = float(arg.trim_prefix("--crew-playtest="))
							for a2 in OS.get_cmdline_user_args():
								if a2.begins_with("--crew-playtest-out="):
									pt.out_dir = a2.trim_prefix("--crew-playtest-out=")
							Supply.drain_energy(sh, 0.7)
							Supply.pack(sh)
							add_child(pt)
							return
						if arg.begins_with("--walk-probe="):
							var wp: Node = preload("res://scripts/dev/walk_probe.gd").new()
							var v := arg.trim_prefix("--walk-probe=").split(",")
							wp.arena = self
							wp.start = Vector3(float(v[0]), 0, float(v[1]))
							wp.dir = Vector2(float(v[2]), float(v[3]))
							if v.size() > 4:
								wp.secs = float(v[4])
							add_child(wp)
							return
						if arg == "--solids-check" and sh.interior:
							# Dev: where a body standing on each room's centre is pushed.
							for k in sh.types.size():
								var tc := Interior.tile_center(sh.cells[k])
								var po: Vector3 = sh.interior.push_out(tc)
								print("[solids] %s %s -> moved %.2f m, standable %s" % [sh.types[k], sh.cells[k], po.distance_to(tc), Interior.can_stand(sh, po)])
						if arg.begins_with("--shot-bar=") and controller:
							controller._dev_action = {"frac": float(arg.trim_prefix("--shot-bar=")), "label": "CHARGING THE LASER", "kind": "energy"}
						if arg.begins_with("--stand-at=") and controller:
							# Dev: stand at interior X,Z (metres) on DECK (3rd value, default 0).
							var sv := arg.trim_prefix("--stand-at=").split(",")
							var sd := int(sv[2]) if sv.size() > 2 else 0
							controller._walk_pos = Vector3(float(sv[0]), Interior.tile_center(Vector3i(0, sd, 0)).y, float(sv[1]))
						if arg.begins_with("--yaw=") and controller:
							controller._walk_yaw = float(arg.trim_prefix("--yaw="))
						if arg.begins_with("--air=") :
							for t in Interior.tiles(sh):
								sh.air[t] = float(arg.trim_prefix("--air="))
					if "--shot-low" in OS.get_cmdline_user_args():
						sh.fuel = 8.0
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s_%d.png" % [prefix, i + 1])
	get_tree().quit(0)
