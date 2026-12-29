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
var ground_works: Array = []         # what field posts stand on (PostGround)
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
## Loading cover (LoadingScreen): peers whose cover is off. The host's cover
## (and the paused match) waits until every connected player is in.
var _covers_off := {}
var _joined_at := {}   # peer -> match time it joined (a cover never protects past COVER_MAX)
const COVER_MAX := 75.0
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
var sim_landed := {}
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
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--drone-")):
		load("res://scripts/dev/drone_shots.gd").swap_bays("Vanguard", ["drones_fight"] if "--drone-fight" in OS.get_cmdline_user_args() else ["drones_guard", "drones_fight"] if "--drone-out" in OS.get_cmdline_user_args() else ["drones", "drones_watch"])
	Smooth.enable(self, not "--no-smooth" in OS.get_cmdline_user_args())
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--motion-log")):
		var ml: Node = load("res://scripts/dev/motion_log.gd").new()
		ml.arena = self
		add_child(ml)
	GameSettings.load_settings()   # camera shake on/off for CameraShake
	if DisplayServer.get_name() == "headless" or "--no-loading" in OS.get_cmdline_user_args():
		_report_no_cover.call_deferred()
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
	var draw_line := DrawLine.new()   # two people on one drawing
	draw_line.name = "DrawLine"
	draw_line.arena = self
	add_child(draw_line)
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
		if not FirstStart.running:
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
			_spawned_once = true
		# --spectate: the host takes no seat, so bot-vs-bot sims are fair.
		if not "--spectate" in OS.get_cmdline_user_args():
			_add_crew(1)
			_lab_place.call_deferred()
			# Test Lab: spawn any ship, free (G 2026-12-11).
			if Net.settings.has("lab_seat"):
				var sp: Node = load("res://scripts/builder/lab_spawn_panel.gd").new()
				sp.arena = self
				add_child(sp)
		Net.friend_in.connect(_add_crew)   # once their name is known: whoever comes back gets the old place
		multiplayer.peer_disconnected.connect(_remove_crew)
	else:
		_ask_mines.rpc_id(1)
		_ask_strange_clouds.rpc_id(1)   # joined late: what already hangs in space
		ask_scraps.rpc_id(1)
	# A client's own ship (Skirmish): offered from _sync_crew once the host lists it.
	if _smoke:
		_run_smoke_test()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_take_screenshots(a.trim_prefix("--shot="))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--capture-lan="):
			var cl: Node = load("res://scripts/dev/capture_lan_test.gd").new()
			cl.arena = self
			add_child(cl)
		if a == "--team-pick-look":
			add_child(load("res://scripts/dev/team_pick_look.gd").new())
		if a.begins_with("--roof-lan="):
			var rl: Node = load("res://scripts/dev/roof_lan_test.gd").new()
			rl.arena = self
			add_child(rl)
		if a.begins_with("--vault-lan="):
			var vl: Node = load("res://scripts/dev/vault_lan_test.gd").new()
			vl.arena = self
			add_child(vl)
		if a.begins_with("--core-lan="):
			var vl: Node = load("res://scripts/dev/core_lan_test.gd").new()
			vl.arena = self
			add_child(vl)
		if a.begins_with("--nest-lan="):
			var nl: Node = load("res://scripts/dev/nest_lan_test.gd").new()
			nl.arena = self
			add_child(nl)
		if a.begins_with("--hired-lan="):
			var hl: Node = load("res://scripts/dev/hired_lan_test.gd").new()
			hl.arena = self
			add_child(hl)
		if a.begins_with("--seats-lan="):
			var sl: Node = load("res://scripts/dev/seats_lan_test.gd").new()
			sl.arena = self
			add_child(sl)
		if a.begins_with("--drones-lan="):
			var dl: Node = load("res://scripts/dev/drones_lan_test.gd").new()
			dl.arena = self
			add_child(dl)
		if a.begins_with("--hired-shots="):
			var hs: Node = load("res://scripts/dev/hired_shots.gd").new()
			hs.arena = self
			add_child(hs)
		if a.begins_with("--mate-shots="):
			var hm: Node = load("res://scripts/dev/mate_shots.gd").new()
			hm.arena = self
			add_child(hm)
		if a.begins_with("--cut-bench="):
			var cb: Node = load("res://scripts/dev/cut_bench.gd").new()
			cb.arena = self
			add_child(cb)
		if a.begins_with("--board-bench"):
			var bb: Node = load("res://scripts/dev/board_bench.gd").new()
			bb.arena = self
			add_child(bb)
		if a.begins_with("--board-"):
			BotBoard.PARTIES = true
		if a == "--board-soon":   # dev duels: no quarter hour of peace, no wait between two tries
			BotBoard.FIRST = 0.0
			BotBoard.EVERY = 0.0
		if a.begins_with("--board-trip="):   # with --match-soak: boarding ships from the start (MatchSoak)
			BotBoard.FIRST = 10.0
		if a == "--board-early":   # with --match-soak and --bots-buy-boarders=first: the quarter hour is over sooner
			BotBoard.FIRST = 600.0
		if a.begins_with("--board-fly"):
			var bf: Node = load("res://scripts/dev/board_fly.gd").new()
			bf.arena = self
			add_child(bf)
		if a.begins_with("--board-lan="):
			var bl: Node = load("res://scripts/dev/board_lan_test.gd").new()
			bl.arena = self
			add_child(bl)
		if a.begins_with("--across-shots"):
			var acs: Node = load("res://scripts/dev/across_shots.gd").new()
			acs.arena = self
			add_child(acs)
		if a.begins_with("--pod-guard"):
			var pg: Node = load("res://scripts/dev/pod_dodge.gd" if "--pod-dodge" in " ".join(OS.get_cmdline_user_args()) else "res://scripts/dev/pod_guard.gd").new()
			pg.arena = self
			add_child(pg)
		if a.begins_with("--needs-guard"):
			var ng: Node = load("res://scripts/dev/needs_guard.gd").new()
			ng.arena = self
			add_child(ng)
		if a == "--pod-bench":
			var pb: Node = load("res://scripts/dev/pod_bench.gd").new()
			pb.arena = self
			add_child(pb)
		if a.begins_with("--board-shots="):
			var bs: Node = load("res://scripts/dev/board_shots.gd").new()
			bs.arena = self
			add_child(bs)
		if a.begins_with("--watch-bench"):
			var wb: Node = load("res://scripts/dev/watch_bench.gd").new()
			wb.arena = self
			add_child(wb)
		if a.begins_with("--core-shots="):
			var cs: Node = load("res://scripts/dev/core_shots.gd").new()
			cs.arena = self
			add_child(cs)
		if a.begins_with("--newcomer-shots="):
			var ns: Node = load("res://scripts/dev/newcomer_shots.gd").new()
			ns.arena = self
			add_child(ns)
		if a.begins_with("--seat-shots="):
			var ss: Node = load("res://scripts/dev/seat_shots.gd").new()
			ss.arena = self
			add_child(ss)
		if a.begins_with("--draw-lan="):
			var dl: Node = load("res://scripts/dev/draw_lan_test.gd").new()
			dl.arena = self
			add_child(dl)
		if a.begins_with("--refit-lan="):
			var rl: Node = load("res://scripts/dev/refit_lan_test.gd").new()
			rl.arena = self
			add_child(rl)
		if a.begins_with("--refit-play="):
			var rp: Node = load("res://scripts/dev/refit_play_test.gd").new()
			rp.arena = self
			add_child(rp)
		if a.begins_with("--refit-test"):
			var rt: Node = load("res://scripts/dev/refit_test.gd").new()
			rt.arena = self
			add_child(rt)
		if a.begins_with("--carry-test="):
			var ct: Node = load("res://scripts/dev/carry_test.gd").new()
			ct.arena = self
			add_child(ct)
		if a.begins_with("--home-test="):
			var ht: Node = load("res://scripts/dev/home_test.gd").new()
			ht.arena = self
			add_child(ht)
		if a.begins_with("--war-test="):
			var wt: Node = load("res://scripts/dev/war_test.gd").new()
			wt.arena = self
			add_child(wt)
		if a.begins_with("--end-test="):
			var et: Node = load("res://scripts/dev/end_lan_test.gd").new()
			et.arena = self
			add_child(et)
		if a.begins_with("--post-test="):
			var ft: Node = load("res://scripts/dev/post_test.gd").new()
			ft.arena = self
			add_child(ft)
		if a == "--bot-posts-test":
			var bt: Node = load("res://scripts/dev/bot_posts_test.gd").new()
			bt.arena = self
			add_child(bt)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--playtest="):
			var pt: Node = load("res://scripts/dev/qa_session.gd" if a == "--playtest=qa" else "res://scripts/dev/contract_hands.gd" if a == "--playtest=contracts" else "res://scripts/dev/gunner_hands.gd" if a == "--playtest=gunner" else "res://scripts/dev/brawl_shots.gd" if a == "--playtest=brawl" else "res://scripts/dev/near_end_shots.gd" if a == "--playtest=near-end" else "res://scripts/dev/whom_shots.gd" if a == "--playtest=whom" else "res://scripts/dev/pack_shots.gd" if a == "--playtest=pack" else "res://scripts/dev/range_shots.gd" if a == "--playtest=range" else ("res://scripts/dev/showcase.gd" if a == "--playtest=showcase" else ("res://scripts/dev/tangle_tour.gd" if a == "--playtest=tangle_tour" else "res://scripts/dev/playtest.gd"))).new()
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
		if a.begins_with("--shot-labels=") and match_rules:
			match_rules.take_label_shots(a.trim_prefix("--shot-labels="))
		if a.begins_with("--strange-lan="):
			var sl: Node = load("res://scripts/dev/strange_lan.gd").new()
			sl.arena = self
			sl.role = a.trim_prefix("--strange-lan=")
			add_child(sl)
		if a.begins_with("--wake-lan="):
			var wk: Node = load("res://scripts/dev/wake_lan.gd").new()
			wk.arena = self
			wk.role = a.trim_prefix("--wake-lan=")
			add_child(wk)
		if a.begins_with("--wind-look="):
			var wl: Node = load("res://scripts/dev/wind_look.gd").new()
			wl.arena = self
			wl.arg = a.trim_prefix("--wind-look=")
			add_child(wl)
		if a.begins_with("--strange-shots="):
			var ss: Node = load("res://scripts/dev/strange_shots.gd").new()
			ss.arena = self
			ss.out = a.trim_prefix("--strange-shots=")
			add_child(ss)
		if a.begins_with("--shot-glare=") and match_rules:
			match_rules.take_glare_shots(a.trim_prefix("--shot-glare="))
		if a.begins_with("--galaxy-shot=") and match_rules:
			match_rules.take_galaxy_shots(a.trim_prefix("--galaxy-shot="))
	if ("--wind-cross" in OS.get_cmdline_user_args() or "--ring-cross" in OS.get_cmdline_user_args() or "--belt-cross" in OS.get_cmdline_user_args()) and match_rules:
		match_rules.run_wind_cross()
	if "--cool-bench" in OS.get_cmdline_user_args() and match_rules:
		var cb: Node = load("res://scripts/dev/cool_bench.gd").new()
		cb.rules = match_rules
		add_child(cb)
	if Array(OS.get_cmdline_user_args()).any(func(x): return x == "--system-cost" or x.begins_with("--system-cost=")) and match_rules:
		var sc: Node = load("res://scripts/dev/system_cost.gd").new()
		sc.rules = match_rules
		add_child(sc)
	if Array(OS.get_cmdline_user_args()).any(func(x): return x.begins_with("--half-look=")) and match_rules:
		var hl: Node = load("res://scripts/dev/half_look.gd").new()
		hl.rules = match_rules
		add_child(hl)
	if "--site-guard" in OS.get_cmdline_user_args() and match_rules:
		var sg: Node = load("res://scripts/dev/site_guard.gd").new()
		sg.rules = match_rules
		add_child(sg)
	if "--sweep-guard" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_sweep_guard()
	if "--shade-guard" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_shade_guard()
	if "--dust-guard" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_dust_guard()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--disrupt-shots=") or a.begins_with("--hacker-shots="):   # pictures of a sheet without a drill
			var ds: Node = load("res://scripts/dev/%s.gd" % a.get_slice("=", 0).trim_prefix("--").replace("-", "_")).new()
			ds.arena = self
			ds.dir = a.get_slice("=", 1)
			add_child(ds)
		if a.begins_with("--off-guard"):
			var og: Node = load("res://scripts/dev/off_guard.gd").new()
			og.arena = self
			og.dir = a.trim_prefix("--off-guard").trim_prefix("=")
			add_child(og)
		if a.begins_with("--bomb-guard"):
			var bg: Node = load("res://scripts/dev/bomb_guard.gd").new()
			bg.arena = self
			bg.dir = a.trim_prefix("--bomb-guard").trim_prefix("=")
			add_child(bg)
		if a.begins_with("--hole-shots="):
			var hs: Node = load("res://scripts/dev/hole_shots.gd").new()
			hs.arena = self
			hs.dir = a.trim_prefix("--hole-shots=")
			add_child(hs)
		if a.begins_with("--nest-shots="):
			var ns: Node = load("res://scripts/dev/nest_shots.gd").new()
			ns.arena = self
			ns.dir = a.trim_prefix("--nest-shots=")
			add_child(ns)
		if a.begins_with("--control-guard"):
			var cg: Node = load("res://scripts/dev/control_guard.gd").new()
			cg.arena = self
			cg.dir = a.trim_prefix("--control-guard").trim_prefix("=")
			add_child(cg)
		if a.begins_with("--wave2-guard"):
			var w2: Node = load("res://scripts/dev/wave2_guard.gd").new()
			w2.arena = self
			w2.dir = a.trim_prefix("--wave2-guard").trim_prefix("=")
			add_child(w2)
		if a.begins_with("--mouth-guard"):
			var mg: Node = load("res://scripts/dev/mouth_guard.gd").new()
			mg.arena = self
			mg.part = a.trim_prefix("--mouth-guard").trim_prefix("=")
			add_child(mg)
		if a.begins_with("--volley-guard="):
			var vg: Node = load("res://scripts/dev/volley_guard.gd").new()
			vg.arena = self
			vg.weapons = a.trim_prefix("--volley-guard=").split(",")
			add_child(vg)
		if a.begins_with("--fire-line-guard"):
			var fl: Node = load("res://scripts/dev/fire_line_guard.gd").new()
			fl.arena = self
			fl.dir = a.trim_prefix("--fire-line-guard").trim_prefix("=")
			add_child(fl)
	if "--flare-shelter" in OS.get_cmdline_user_args() and match_rules:
		var fs: Node = load("res://scripts/dev/flare_shelter.gd").new()
		fs.arena = self
		fs.rules = match_rules
		add_child(fs)
		fs.run()
	if "--arm-bench" in OS.get_cmdline_user_args() and match_rules:
		var ab: Node = load("res://scripts/dev/arm_bench.gd").new()
		ab.rules = match_rules
		add_child(ab)
	if "--giant-guard" in OS.get_cmdline_user_args() and match_rules:
		var gg: Node = load("res://scripts/dev/giant_guard.gd").new()
		gg.rules = match_rules
		add_child(gg)
	if "--wake-guard" in OS.get_cmdline_user_args() and match_rules:
		var wg: Node = load("res://scripts/dev/wake_guard.gd").new()
		wg.rules = match_rules
		add_child(wg)
	if "--ore-guard" in OS.get_cmdline_user_args() and match_rules:
		var og: Node = load("res://scripts/dev/ore_guard.gd").new()
		og.rules = match_rules
		add_child(og)
	if "--ash-guard" in OS.get_cmdline_user_args() and match_rules:
		var ag: Node = load("res://scripts/dev/ash_guard.gd").new()
		ag.rules = match_rules
		add_child(ag)
	if "--void-guard" in OS.get_cmdline_user_args() and match_rules:
		var vg: Node = load("res://scripts/dev/void_guard.gd").new()
		vg.rules = match_rules
		add_child(vg)
	if "--mag-guard" in OS.get_cmdline_user_args() and match_rules:
		var mg: Node = load("res://scripts/dev/mag_guard.gd").new()
		mg.rules = match_rules
		add_child(mg)
	if "--echo-guard" in OS.get_cmdline_user_args() and match_rules:
		var eg: Node = load("res://scripts/dev/echo_guard.gd").new()
		eg.rules = match_rules
		add_child(eg)
	if "--early-arrow" in OS.get_cmdline_user_args() and match_rules:
		var ea: Node = load("res://scripts/dev/early_arrow.gd").new()
		ea.arena = self
		add_child(ea)
	if "--ring-arrow" in OS.get_cmdline_user_args() and match_rules:
		var ra: Node = load("res://scripts/dev/ring_arrow.gd").new()
		ra.arena = self
		add_child(ra)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--way-time") and match_rules:
			var wt: Node = load("res://scripts/dev/way_time.gd").new()
			wt.arena = self
			add_child(wt)
	if "--home-way" in OS.get_cmdline_user_args() and match_rules:
		var hw: Node = load("res://scripts/dev/home_way.gd").new()
		hw.rules = match_rules
		add_child(hw)
	if "--chain-ram" in OS.get_cmdline_user_args() and match_rules:
		var ram: Node = load("res://scripts/dev/chain_ram.gd").new()
		ram.rules = match_rules
		add_child(ram)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--cross-bench=")) and match_rules:
		var cb: Node = load("res://scripts/dev/cross_bench.gd").new()
		cb.rules = match_rules
		add_child(cb)
	if "--travel-bench" in OS.get_cmdline_user_args() and match_rules:
		var tb: Node = load("res://scripts/dev/travel_bench.gd").new()
		tb.arena = self
		tb.rules = match_rules
		add_child(tb)
		tb.run()
	if match_rules and Array(OS.get_cmdline_user_args()).any(func(x): return x.begins_with("--post-raid=")):
		var pr := preload("res://scripts/dev/post_raid_bench.gd").new()
		pr.rules = match_rules
		add_child(pr)
	if match_rules and "--contract-trip" in OS.get_cmdline_user_args():
		var ct := preload("res://scripts/dev/contract_trip.gd").new()
		ct.rules = match_rules
		add_child(ct)
	if match_rules and "--fab-trip" in OS.get_cmdline_user_args():
		var ft := preload("res://scripts/dev/fab_trip.gd").new()
		ft.rules = match_rules
		add_child(ft)
	if "--galaxy-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_galaxy_test()
	if "--bots-last-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_last_test()
	if "--bots-gate-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_gate_test()
	if "--bots-roof-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_roof_test()
	if "--bots-way-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_way_test()
	if "--bots-apart-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_apart_test()
	if "--bots-finish-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_finish_test()
	if "--bots-vault-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_vault_test()
	if "--bots-gather-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_gather_test()
	if "--team-out-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_team_out_test()
	if "--team-dark-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_team_dark_test()
	if "--bots-frigate-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_frigate_test()
	if "--bots-rebuild-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_rebuild_test()
	if "--core-carry-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_core_carry_test()
	if "--core-chase-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_core_chase_test()
	if "--home-times" in OS.get_cmdline_user_args() and match_rules:
		var ht: Node = load("res://scripts/dev/home_times.gd").new()
		ht.arena = self
		add_child(ht)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--slow-ways") and match_rules:
			var sw: Node = load("res://scripts/dev/slow_ways.gd").new()
			sw.arena = self
			sw.only = a.trim_prefix("--slow-ways").trim_prefix("=")
			add_child(sw)
	if "--bots-warhead-test" in OS.get_cmdline_user_args() and match_rules:
		var bw: Node = load("res://scripts/dev/bots_warhead_test.gd").new()
		bw.arena = self
		add_child(bw)
	if "--bots-ruin-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_ruin_test()
	if "--bots-theft-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_theft_test()
	if "--bots-save-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_bots_save_test()
	if "--core-handover-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_core_handover_test()
	if "--core-fetch-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_core_fetch_test()
	if "--ejump-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_ejump_test()
	if "--led-group-test" in OS.get_cmdline_user_args() and match_rules:
		get_tree().create_timer(6.0).timeout.connect(func():
			var why: String = await match_rules._led_group_check(true)
			print("LED GROUP TEST " + ("PASS" if why == "" else "FAIL: " + why))
			get_tree().quit(0 if why == "" else 1))
	if "--throat-test" in OS.get_cmdline_user_args() and match_rules:
		var tt: Node = load("res://scripts/match/throat_test.gd").new()
		match_rules.add_child(tt)
		tt.run(match_rules)
	if match_rules and Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--core-seen-test")):
		var cs: Node = load("res://scripts/dev/core_seen_test.gd").new()
		cs.arena = self
		add_child(cs)
	if match_rules and Array(OS.get_cmdline_user_args()).any(func(a): return a == "--survey-test" or a.begins_with("--survey-shots=")):
		var st: Node = load("res://scripts/match/survey_test.gd").new()
		match_rules.add_child(st)
		st.run(match_rules)
	if "--four-teams-test" in OS.get_cmdline_user_args() and match_rules:
		var four: Node = load("res://scripts/match/four_teams_test.gd").new()
		match_rules.add_child(four)
		four.run(match_rules)
	if "--vault-hole-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_vault_hole_test()
	if "--core-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_core_test()
	if "--core-sounds" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_core_sounds()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dark-shots=") and match_rules:
			match_rules.run_dark_shots(a.trim_prefix("--dark-shots="))
		if a.begins_with("--takeout-shots=") and match_rules:
			match_rules.run_takeout_shots(a.trim_prefix("--takeout-shots="))
	if "--core-hide-test" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_core_hide_test()
	if "--core-clip" in OS.get_cmdline_user_args() and match_rules:
		match_rules.run_core_clip()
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
		if a.begins_with("--precision-probe="):
			var pp: Node = load("res://scripts/dev/precision_probe.gd").new()
			pp.arena = self
			var pv := a.trim_prefix("--precision-probe=")
			pp.edge = pv == "edge"
			pp.dist = 0.0 if pp.edge else float(pv)
			for a2 in OS.get_cmdline_user_args():
				if a2.begins_with("--precision-shots="):
					pp.shots = a2.trim_prefix("--precision-shots=")
			add_child(pp)
		if a.begins_with("--variety-bench") and match_rules:
			var vb: Node = load("res://scripts/dev/variety_bench.gd").new()
			vb.arena = self
			vb.only = a.trim_prefix("--variety-bench").trim_prefix("=")
			add_child(vb)
	if "--crew-test" in OS.get_cmdline_user_args():
		_run_crew_test()
	if "--window-report" in OS.get_cmdline_user_args():
		# Dev (rooms-alive viewports): which hull faces get a window.
		get_tree().create_timer(2.0).timeout.connect(func():
			for id in ships:
				var ws = ships[id]
				var wf: Array = Interior.window_faces(ws)
				var names := []
				for w in wf:
					names.append("%s %s d%d %s" % [ws.types[ws.cells.find(w[0])] if ws.cells.find(w[0]) >= 0 else "?", str(w[0]), int(w[1]), "on" if w[2] else "off"])
				print("WINDOWS ", ws.display_name(), " v", Interior.window_version(ws), ": ", ", ".join(names))
				var occ := {}
				for i in ws.cells.size():
					for c: Vector3i in ws.cells_of(i):
						occ[c] = ws.types[i]
				for i in ws.types.size():
					if Defs.family(ws.types[i]) in Interior.WINDOW_ROOMS or ws.types[i] in Interior.WINDOW_ROOMS:
						for c: Vector3i in ws.cells_of(i):
							var nb := []
							for d in [Vector3i(1,0,0), Vector3i(-1,0,0), Vector3i(0,0,1), Vector3i(0,0,-1)]:
								nb.append("%s>%s" % [occ.get(c + d, "-"), occ.get(c + d * 2, "-")])
							print("   ", ws.types[i], " ", c, " ", nb)
			get_tree().quit())
	if "--eva-guard-test" in OS.get_cmdline_user_args():
		var egt: Node = load("res://scripts/dev/eva_guard_test.gd").new()
		egt.arena = self
		add_child(egt)
	if "--shake-test" in OS.get_cmdline_user_args():
		var sht: Node = load("res://scripts/dev/shake_test.gd").new()
		sht.arena = self
		add_child(sht)
	for flag in [["--warhead-shots=", "warhead_shots"], ["--cloak-shots=", "cloak_shots"], ["--cloak-bench=", "cloak_bench"], ["--hide-bench=", "hide_bench"]]:
		if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with(flag[0])):
			var cs: Node = load("res://scripts/dev/%s.gd" % flag[1]).new()
			cs.arena = self
			add_child(cs)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--saw-air=")):
		var sa: Node = load("res://scripts/dev/saw_air.gd").new()
		sa.arena = self
		add_child(sa)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--saw-shots=")):
		var ss: Node = load("res://scripts/dev/saw_shots.gd").new()
		ss.arena = self
		add_child(ss)
	if "--warhead-play" in OS.get_cmdline_user_args():
		var wp: Node = load("res://scripts/dev/warhead_play.gd").new()
		wp.arena = self
		add_child(wp)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--war-arrow="):
			var wa: Node = load("res://scripts/dev/war_arrow.gd").new()
			wa.arena = self
			wa.dir = a.trim_prefix("--war-arrow=")
			add_child(wa)
	if "--warhead-clip" in OS.get_cmdline_user_args():
		var wc: Node = load("res://scripts/dev/warhead_clip.gd").new()
		wc.arena = self
		add_child(wc)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--news-clip=")):
		var nc: Node = load("res://scripts/dev/news_clip.gd").new()
		nc.arena = self
		add_child(nc)
	if "--silent-clip" in OS.get_cmdline_user_args():
		var qc: Node = load("res://scripts/dev/silent_clip.gd").new()
		qc.arena = self
		add_child(qc)
	if "--dock-clip" in OS.get_cmdline_user_args():
		var dc: Node = load("res://scripts/dev/dock_clip.gd").new()
		dc.arena = self
		add_child(dc)
	if "--work-clip" in OS.get_cmdline_user_args():
		var kc: Node = load("res://scripts/dev/work_clip.gd").new()
		kc.arena = self
		add_child(kc)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--mix-match=")):
		var mm: Node = load("res://scripts/dev/mix_match.gd").new()
		mm.arena = self
		add_child(mm)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--grinder-shots=")):
		var gs: Node = load("res://scripts/dev/grinder_shots.gd").new()
		gs.arena = self
		add_child(gs)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--foe-look=")):
		var fl: Node = load("res://scripts/dev/foe_look.gd").new()
		fl.arena = self
		add_child(fl)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--plate-shots=")):
		var pls: Node = load("res://scripts/dev/plate_shots.gd").new()
		pls.arena = self
		add_child(pls)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--probe-bench=")):
		var pb: Node = load("res://scripts/dev/probe_bench.gd").new()
		pb.arena = self
		add_child(pb)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--saw-bench=")):
		var sb: Node = load("res://scripts/dev/saw_bench.gd").new()
		sb.arena = self
		add_child(sb)
	if "--mine-keys" in OS.get_cmdline_user_args():
		var mk: Node = load("res://scripts/dev/mine_keys.gd").new()
		mk.arena = self
		add_child(mk)
	if "--paint-guard" in OS.get_cmdline_user_args():
		var pg: Node = load("res://scripts/dev/paint_guard.gd").new()
		pg.arena = self
		add_child(pg)
	if "--lan-watch" in OS.get_cmdline_user_args():
		var lw: Node = load("res://scripts/dev/lan_watch.gd").new()
		lw.arena = self
		add_child(lw)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--step-bench=")):
		var hb: Node = load("res://scripts/dev/step_bench.gd").new()
		hb.arena = self
		add_child(hb)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--warhead-bench=")):
		var mb: Node = load("res://scripts/dev/warhead_bench.gd").new()
		mb.arena = self
		add_child(mb)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--mend-bench=")):
		var mb: Node = load("res://scripts/dev/mend_bench.gd").new()
		mb.arena = self
		add_child(mb)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--mine-bench=")):
		var mb: Node = load("res://scripts/dev/mine_bench.gd").new()
		mb.arena = self
		add_child(mb)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--asteroid-shots=")):
		var gs: Node = load("res://scripts/dev/asteroid_shots.gd").new()
		gs.arena = self
		add_child(gs)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--mine-shots=")):
		var ms: Node = load("res://scripts/dev/mine_shots.gd").new()
		ms.arena = self
		add_child(ms)
	if Array(OS.get_cmdline_user_args()).any(func(v): return v.begins_with("--ram-bench=")):
		var rb: Node = load("res://scripts/dev/ram_bench.gd").new()
		rb.arena = self
		add_child(rb)
	if "--systems-test" in OS.get_cmdline_user_args():
		var st: Node = load("res://scripts/dev/systems_test.gd").new()
		st.arena = self
		add_child(st)
	if "--arc-report" in OS.get_cmdline_user_args() or "--design-audit" in OS.get_cmdline_user_args():
		load("res://scripts/dev/weapons_test.gd").arc_report(self)
		get_tree().quit(1 if get_meta("audit_failed", false) else 0)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--crew-busy="):
			var cb: Node = load("res://scripts/dev/crew_busy.gd").new()
			cb.arena = self
			add_child(cb)
		if a.begins_with("--hold-bench="):
			var hb: Node = load("res://scripts/dev/hold_bench.gd").new()
			hb.arena = self
			add_child(hb)
		if a.begins_with("--duel-sim="):
			var ds: Node = load("res://scripts/dev/duel_sim.gd").new()
			ds.arena = self
			add_child(ds)
	var lines := CruiseLines.new()
	lines.name = "CruiseLines"
	lines.arena = self
	add_child(lines)
	var own_snd := OwnShipSound.new()
	own_snd.name = "OwnShipSound"
	own_snd.arena = self
	add_child(own_snd)
	if "--ear-check" in OS.get_cmdline_user_args():
		var ec: Node = load("res://scripts/dev/ear_check.gd").new()
		ec.arena = self
		add_child(ec)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--boost-clip")):
		var bc: Node = load("res://scripts/dev/boost_clip.gd").new()
		bc.arena = self
		add_child(bc)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--respawn-shots=")):
		var rs: Node = load("res://scripts/dev/respawn_shots.gd").new()
		rs.arena = self
		add_child(rs)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--race-shots=")):
		var lk: Node = load("res://scripts/dev/race_shots.gd").new()
		lk.arena = self
		add_child(lk)
	if Array(OS.get_cmdline_user_args()).any(func(x): return x.begins_with("--room-tour=")):
		var tour: Node = load("res://scripts/dev/room_tour.gd").new()
		tour.arena = self
		tour.name = "RoomTour"
		add_child(tour)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--inside-guard=")):
		var ig: Node = load("res://scripts/dev/inside_guard.gd").new()
		ig.arena = self
		add_child(ig)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--drone-shots=")):
		var dr: Node = load("res://scripts/dev/drone_shots.gd").new()
		dr.arena = self
		dr.name = "DroneShots"
		add_child(dr)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--lock-shots=")):
		var lk: Node = load("res://scripts/dev/lock_shots.gd").new()
		lk.arena = self
		add_child(lk)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--end-from=")):
		var es: Node = load("res://scripts/dev/end_shot.gd").new()
		es.arena = self
		add_child(es)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--mend-shots=")):
		var md: Node = load("res://scripts/dev/mend_shots.gd").new()
		md.arena = self
		add_child(md)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--shape-guard")):
		var mg: Node = load("res://scripts/dev/shape_guard.gd").new()
		mg.arena = self
		add_child(mg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--behind-guard")):
		var bg: Node = load("res://scripts/dev/behind_guard.gd").new()
		bg.arena = self
		add_child(bg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--sides-guard")):
		var sg: Node = load("res://scripts/dev/sides_guard.gd").new()
		sg.arena = self
		add_child(sg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--seen-guard")):
		var eg: Node = load("res://scripts/dev/seen_guard.gd").new()
		eg.arena = self
		add_child(eg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--wreck-guard")):
		var hg: Node = load("res://scripts/dev/wreck_guard.gd").new()
		hg.arena = self
		add_child(hg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--watch-guard")):
		var ow: Node = load("res://scripts/dev/watch_guard.gd").new()
		ow.arena = self
		add_child(ow)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--help-guard")):
		var pf: Node = load("res://scripts/dev/help_guard.gd").new()
		pf.arena = self
		add_child(pf)
	if "--base-arcs" in OS.get_cmdline_user_args():
		var ba: Node = load("res://scripts/dev/base_arcs.gd").new()
		ba.arena = self
		add_child(ba)
	if "--core-guard" in OS.get_cmdline_user_args():
		var cg: Node = load("res://scripts/dev/core_guard.gd").new()
		cg.arena = self
		add_child(cg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--row-truth")):
		var rt: Node = load("res://scripts/dev/row_truth.gd").new()
		rt.arena = self
		add_child(rt)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--foot-guard")):
		var fg: Node = load("res://scripts/dev/foot_guard.gd").new()
		fg.arena = self
		add_child(fg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--post-guard")):
		var pg: Node = load("res://scripts/dev/post_guard.gd").new()
		pg.arena = self
		add_child(pg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--miner-guard")):
		var mg: Node = load("res://scripts/dev/miner_guard.gd").new()
		mg.arena = self
		add_child(mg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--line-guard")):
		var lg: Node = load("res://scripts/dev/line_guard.gd").new()
		lg.arena = self
		add_child(lg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--hints-guard")):
		var hg: Node = load("res://scripts/dev/hints_guard.gd").new()
		hg.arena = self
		add_child(hg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--first-minute")):
		var fm: Node = load("res://scripts/dev/first_minute.gd").new()
		fm.arena = self
		add_child(fm)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--room-guard")):
		var rg: Node = load("res://scripts/dev/room_guard.gd").new()
		rg.arena = self
		add_child(rg)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--outside-guard")):
		var og: Node = load("res://scripts/dev/outside_guard.gd").new()
		og.arena = self
		add_child(og)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--wreck-shots=")):
		var wk: Node = load("res://scripts/dev/wreck_shots.gd").new()
		wk.arena = self
		add_child(wk)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--take-shots=")):
		var tk: Node = load("res://scripts/dev/take_shots.gd").new()
		tk.arena = self
		add_child(tk)
	if Array(OS.get_cmdline_user_args()).any(func(a): return a.begins_with("--respawn-film=")):
		var rf: Node = load("res://scripts/dev/respawn_film.gd").new()
		rf.arena = self
		add_child(rf)
	if DEV_FIGHT_TRACE:
		var ft: Node = load("res://scripts/dev/fight_trace.gd").new()
		ft.arena = self
		add_child(ft)
	if "--bot-haul-test" in OS.get_cmdline_user_args():
		var bh: Node = load("res://scripts/dev/bot_haul_test.gd").new()
		bh.arena = self
		add_child(bh)
	if "--rounds-test" in OS.get_cmdline_user_args():
		var rt: Node = load("res://scripts/dev/rounds_test.gd").new()
		rt.arena = self
		add_child(rt)
	if "--duel-open-test" in OS.get_cmdline_user_args():
		var dt: Node = load("res://scripts/dev/duel_open_test.gd").new()
		dt.arena = self
		add_child(dt)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--match-builder-test"):
			var mt: Node = load("res://scripts/dev/match_builder_test.gd").new()
			mt.arena = self
			mt.dir = a.trim_prefix("--match-builder-test").trim_prefix("=")
			add_child(mt)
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
	# --slow-hint-test shows it at the first 5 s tick, --slow-hint-test=N at tick N (stills).
	var test := false
	var test_from := 99
	for sa in OS.get_cmdline_user_args():
		if str(sa).begins_with("--slow-hint-test"):
			test = true
			if str(sa).contains("="):
				test_from = 6 - int(str(sa).get_slice("=", 1))
	var still: bool = Array(OS.get_cmdline_user_args()).any(func(a): return str(a).contains("-shots=") or str(a).contains("-guard"))
	if (Engine.get_write_movie_path() != "" or still) and not test:
		return   # recordings and sheet stills run slow on purpose; the hint would sit in every one
	var slow := [test_from if test else 0]
	var t := Timer.new()
	t.wait_time = 5.0 if test_from == 99 else 2.0
	t.autostart = true
	add_child(t)
	t.timeout.connect(func():
		if not test and (Quality.low() or _time < 20.0 and multiplayer.is_server()):
			slow[0] = 0
			return
		# Not while a lesson card is up (QA r15: it lay over the card in
		# drills); said once free play starts if it is still slow.
		if not test and tutorial != null and is_instance_valid(tutorial) and not bool(tutorial.get("free_play")):
			slow[0] = mini(slow[0], 5)
			return
		slow[0] = slow[0] + 1 if Engine.get_frames_per_second() < 28 or test else 0
		if slow[0] < 6:
			return
		if test_from == 99 or not test:
			t.queue_free()   # (--slow-hint-test=N keeps saying it, for stills)
		var slow_words := "Running slow (%d FPS). Esc, Settings, Graphics Low makes it smoother." % Engine.get_frames_per_second()
		if controller != null and is_instance_valid(controller) and controller.has_method("_show_notice"):
			# In play it is a notice like any other: on its plate, under a
			# lesson card, clear of the other lines (QA r11: it lay across
			# the card's header).
			controller._show_notice(slow_words)
			return
		var layer := CanvasLayer.new()
		layer.layer = 119
		add_child(layer)
		var l := Label.new()
		l.text = "Running slow (%d FPS). Esc, Settings, Graphics Low makes it smoother." % Engine.get_frames_per_second()
		l.add_theme_font_size_override("font_size", 16)
		l.add_theme_color_override("font_color", Clarity.ACT)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 4)
		l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		l.position.y = 40.0
		l.grow_horizontal = Control.GROW_DIRECTION_BOTH
		layer.add_child(l)
		get_tree().create_timer(14.0).timeout.connect(layer.queue_free))


# --- Ships --------------------------------------------------------------------

func _spawn_ship(team: int, design: String, slot: int) -> int:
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
		# Fair start (vision 2026-12-19, replaces the 70 m "duel_half_gap"
		# opening): the fleets face each other beyond every weapon, tractor
		# and boarding reach aboard, the longest + Defs.DUEL_GAP_EXTRA, never
		# under Defs.DUEL_MIN_GAP. Nobody is hit before they can act.
		pos.z = signf(TEAM_SPAWNS[team].z) * duel_gap() * 0.5
	if _spawned_once:
		pos = clear_spawn(team, d, pos)   # a rebuilt ship never pops up in an enemy's reach
	return spawn_design(team, design, pos, TEAM_YAW[team], slot, d)


var _spawned_once := false   # set once the opening fleets are placed


## Metres between the two fleets at a duel/test-fight start (see Defs).
func duel_gap() -> float:
	var tf := first_flight_gap()
	if tf > 0.0:
		return tf
	var reach := 0.0
	for t in fleets.size():
		for dn in fleets[t]:
			reach = maxf(reach, Defs.design_reach(DesignLib.get_design(dn)))
	var gap := maxf(Defs.DUEL_MIN_GAP, reach + Defs.DUEL_GAP_EXTRA)
	gap = minf(gap, Clarity.SIGHT_RADIUS - Defs.DUEL_SIGHT_MARGIN)   # the enemy is in sight from the start
	return maxf(gap, reach + Defs.SPAWN_CLEAR_MARGIN)               # ...but never inside anyone's reach


## Builder test flight, "holds still": the target starts inside your own
## shortest gun reach (Defs.TEST_FLIGHT_REACH_FRAC), so the first flight is
## aiming, not half a minute of travel. 0 when it does not apply.
func first_flight_gap() -> float:
	if not Net.settings.get("test_flight", false) or int(Net.settings.get("bots", 1)) != Net.BOTS_DUMMIES:
		return 0.0
	var reach := INF
	for c in DesignLib.get_design(str(Net.settings.get("my_ship", ""))).get("cells", []):
		var t := str(c[0])
		if DesignLib.is_weapon(t) and Defs.part_reach(t) > 0.0:
			reach = minf(reach, Defs.part_reach(t))
	return 0.0 if reach == INF else reach * Defs.TEST_FLIGHT_REACH_FRAC


## The longest reach of a live ship's working-or-not parts (cached per layout).
static func ship_reach(o: Node) -> float:
	var key: int = o.types.size()
	if int(o.get_meta("reach_key", -1)) == key:
		return float(o.get_meta("reach", 0.0))
	var r := 0.0
	for i in o.types.size():
		if not o.ghost[i]:
			r = maxf(r, Defs.part_reach(o.types[i]))
	o.set_meta("reach_key", key)
	o.set_meta("reach", r)
	return r


## Vision 2026-12-19: nothing spawns inside an enemy's weapon or tractor
## reach, nor with an enemy inside its own. Moves pos straight away from the
## ship it is too close to until it is clear (same system only). Haulers,
## finds and teamless ships neither count nor get moved.
func clear_spawn(team: int, data: Dictionary, pos: Vector3, sys := -1) -> Vector3:
	if team < 0 or team == Haulers.TRADER_TEAM or team == Finds.TEAM:
		return pos
	var mine := Defs.design_reach(data)
	for _pass in 12:
		var moved := false
		for id in ships:
			var o = ships[id]
			if not is_instance_valid(o) or not o.alive or o.team == team or o.team < 0 or o.team == Haulers.TRADER_TEAM or o.team == Finds.TEAM:
				continue
			if sys >= 0 and int(o.system) != sys:
				continue
			var need: float = maxf(ship_reach(o), mine) + Defs.SPAWN_CLEAR_MARGIN
			var away: Vector3 = pos - o.global_position
			if away.length() >= need:
				continue
			if away.length() < 1.0:
				away = Vector3(1, 0, 0)
			pos = o.global_position + away.normalized() * (need + 1.0)
			moved = true
		if not moved:
			break
	return pos


## Dev/look checks: --start-gap=M starts the two fleets M metres apart
## (default 440 m, TEAM_SPAWNS). 0 = default.
static func start_gap() -> float:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--start-gap="):
			return maxf(0.0, float(a.trim_prefix("--start-gap=")))
	return 0.0


## Host: puts a ship of a design into the world. Returns its id. data = the
## design dictionary (default: the named design).
func spawn_design(team: int, design: String, pos: Vector3, yaw: float, slot := 0, data := {}, sys := -1) -> int:
	data = DesignLib.flying(data if not data.is_empty() else DesignLib.get_design(design))
	var id := _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": id, "no": _name_no(team, data), "team": team, "design": design, "design_data": data,
		"slot": slot, "pos": pos, "yaw": yaw, "sys": _spawn_system(sys, pos)})
	return id


## Galaxy matches: a ship at an exact place (design_data may be {} to use
## the named design). Returns its id.
## Host: the lowest number no living ship of this name wears in the team.
func _name_no(team: int, d: Dictionary) -> int:
	var used := {}
	for id in ships:
		if ships[id].alive and ships[id].team == team and ships[id].design.name == d.get("name", ""):
			used[ships[id].name_no] = true
	var n := 1
	while used.has(n):
		n += 1
	return n


func spawn_ship_at(team: int, design: String, design_data: Dictionary, pos: Vector3, yaw: float, sys := -1) -> int:
	var d := DesignLib.flying(design_data if not design_data.is_empty() else DesignLib.get_design(design))
	var id := _next_ship_id
	_spawner.spawn({"id": id, "no": _name_no(team, d), "team": team, "design": design, "design_data": d, "slot": 0, "pos": pos, "yaw": yaw, "sys": _spawn_system(sys, pos)})
	_next_ship_id += 1
	return id


## SPACE-LOCAL (specs/system-local-coords.md). Every ship, shot and rock
## belongs to one system (ship.system, synced). Stage A: systems still sit
## on the old grid, so a missing system can be read off the position; such
## callers are counted (derived_systems) and must pass sys before stage B
## stacks every system at the origin.
var derived_systems: Dictionary = {}   # caller-less count by reason

func _spawn_system(sys: int, pos: Vector3) -> int:
	if sys >= 0 or galaxy == null:
		return sys
	var st := get_stack()
	var k: String = ("%s:%d" % [str(st[2].source).get_file(), st[2].line]) if st.size() > 2 else "spawn"
	derived_systems[k] = int(derived_systems.get(k, 0)) + 1
	return galaxy.system_of(pos)


## The system a ship (or any node with "system") is in; -1 outside galaxy matches.
func system_of_ship(ship: Node) -> int:
	if ship == null or galaxy == null:
		return -1
	return int(ship.get("system")) if ship.get("system") != null else -1


## Live projectile records of one system (host).
func shots_in(sys: int) -> Array:
	var out: Array = []
	for p in _projectiles.values():
		if galaxy == null or sys < 0 or int(p.get("sys", -1)) == sys:
			out.append(p)
	return out


## Ships in one system (all ships outside galaxy matches or for sys < 0).
func ships_in(sys: int) -> Array:
	if galaxy == null or sys < 0:
		return ships.values()
	var out: Array = []
	for s in ships.values():
		if s.system == sys:
			out.append(s)
	return out


## Ships in a system within r metres of pos.
func ships_near(sys: int, pos: Vector3, r: float) -> Array:
	var out: Array = []
	var r2 := r * r
	for s in ships_in(sys):
		if is_instance_valid(s) and s.global_position.distance_squared_to(pos) <= r2:
			out.append(s)
	return out


## Space-local: true when something in system `sys` is drawn on this peer
## (always outside galaxy matches or for an unknown system).
func in_view_system(sys: int) -> bool:
	return galaxy == null or sys < 0 or sys == int(galaxy.view_system)


## System of the local player while outside any ship (EVA suit or boarding
## pod), or -1. Galaxy's view follows it (system_of(camera) means nothing
## once systems share coordinates).
func my_outside_system() -> int:
	var me := multiplayer.get_unique_id()
	var v = _eva_view.get(me)
	if v != null and (v as Array).size() > 4:
		return int(v[4])
	var m = _pod_nodes.get(me)
	if m != null and is_instance_valid(m):
		return int(m.get_meta("sys", -1))
	return -1


## True when two ships share a system (always true outside galaxy matches).
func same_system(a: Node, b: Node) -> bool:
	return galaxy == null or a.system == b.system


## True when two ships can reach each other as they are: the same system and, in
## tangled space, the same hollow. Another hollow counts like another system
## (vision 24 Dec): locks, hooks, drones, bots' guns and docked ships let go at
## a throat. This is the one rule; getting there is same_system's business.
func same_space(a: Node, b: Node) -> bool:
	return galaxy == null or (a.system == b.system and galaxy.same_hollow(int(a.system), a.global_position, b.global_position))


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
	# Same system as the host who placed it (space-local: never read from pos).
	var me_c: Dictionary = crew.get(multiplayer.get_unique_id(), {})
	var here = ships.get(int(me_c.get("ship", 0)) if int(me_c.get("ship", 0)) != 0 else int(me_c.get("walk", 0)))
	var sys: int = int(here.get("system")) if here != null and here.get("system") != null else -1
	var id := spawn_design(t, design, pos, yaw, 0, DesignLib.get_design(design), sys)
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
var _rocks_left: Array = []      # test arenas: the rocks still there, once one is gone

## A worked-out rock fell apart (Asteroids): nothing may meet it any more.
## Its entry stays in `rocks` (indices are fixed), with next to no radius.
const ROCK_GONE := 0.02
func rock_gone(i: int) -> void:
	_rocks_left = rocks.filter(func(rk): return float(rk[1]) > ROCK_GONE)
	for sys in _rock_grid:
		var grid: Dictionary = _rock_grid[sys]
		for k in grid:
			var cell: Array = grid[k]
			for q in range(cell.size() - 1, -1, -1):
				if is_same(cell[q], rocks[i]):
					cell.remove_at(q)


func rocks_near(pos: Vector3, sys := -1) -> Array:
	if galaxy == null:
		var left: Array = rocks if _rocks_left.is_empty() else _rocks_left
		if not find_bodies.is_empty():
			left = left + FindBody.near(self, pos, sys)
		return left if scraps.is_empty() else left + Scrap.near(self, pos, sys)
	# Space-local: a position names no system once systems are stacked, so
	# callers pass their ship's system (sys < 0 falls back to system_of).
	if sys < 0:
		sys = galaxy.system_of(pos)
	var extra: Array = [] if scraps.is_empty() else Scrap.near(self, pos, sys)
	if not find_bodies.is_empty():
		extra.append_array(FindBody.near(self, pos, sys))
	if not ground_works.is_empty():
		extra.append_array(PostGround.near(self, pos, sys))
	if galaxy.phenomena:
		# Moving rocks (drifters, fast runners) and huge bodies (stars, worlds,
		# shell plates, comets) are not in the grid: checked directly.
		for i in galaxy.phenomena.movers_in(sys):
			if float(rocks[i][1]) > ROCK_GONE and pos.distance_to(rocks[i][0]) < ROCK_CELL + ROCK_MARGIN:
				extra.append(rocks[i])
		extra.append_array(galaxy.phenomena.bodies_near(pos, sys))
	if _rock_grid_size != rocks.size():
		_rock_grid.clear()
		_rock_grid_size = rocks.size()
		for gi in rocks.size():
			var rk: Array = rocks[gi]
			if gi < rock_info.size() and rock_info[gi].get("motion", false):
				continue   # moving rocks are checked directly (see above)
			if float(rk[1]) <= ROCK_GONE:
				continue
			var rs: int = int(rock_info[gi].get("system", -1)) if gi < rock_info.size() else -1
			if not _rock_grid.has(rs):
				_rock_grid[rs] = {}
			var grid: Dictionary = _rock_grid[rs]
			var r: float = rk[1] + ROCK_MARGIN
			var lo := Vector3i(((rk[0] - Vector3.ONE * r) / ROCK_CELL).floor())
			var hi := Vector3i(((rk[0] + Vector3.ONE * r) / ROCK_CELL).floor())
			for x in range(lo.x, hi.x + 1):
				for y in range(lo.y, hi.y + 1):
					for z in range(lo.z, hi.z + 1):
						var k := Vector3i(x, y, z)
						if not grid.has(k):
							grid[k] = []
						grid[k].append(rk)
	var key := Vector3i((pos / ROCK_CELL).floor())
	var cell: Array = (_rock_grid.get(sys, {}) as Dictionary).get(key, [])
	var loose: Array = (_rock_grid.get(-1, {}) as Dictionary).get(key, [])   # rocks with no system id (lab, tests)
	if not loose.is_empty():
		cell = cell + loose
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
	if "--galaxy-test" in args or "--four-teams-test" in args or "--core-test" in args or "--vault-hole-test" in args or "--bots-way-test" in args or "--bots-save-test" in args or "--core-handover-test" in args or "--bots-roof-test" in args or "--bots-gate-test" in args or "--bots-last-test" in args or "--core-fetch-test" in args or "--core-carry-test" in args or "--bots-theft-test" in args or "--core-chase-test" in args or "--bots-apart-test" in args or "--bots-rebuild-test" in args or "--bots-frigate-test" in args or "--bots-finish-test" in args or "--team-dark-test" in args or "--team-out-test" in args or "--bots-gather-test" in args or "--bots-vault-test" in args or "--core-hide-test" in args or "--survey-test" in args or "--core-clip" in args or "--core-sounds" in args or "--ejump-test" in args or "--throat-test" in args or "--led-group-test" in args or "--hangar-test" in args or "--cruise-test" in args or "--cruise-clip" in args or "--jump-clip" in args or "--sun-test" in args or Array(args).any(func(a): return a.begins_with("--galaxy-shot=") or a.begins_with("--vault-bench=") or a.begins_with("--camp-bench=") or a.begins_with("--storm-bench=") or a.begins_with("--variety-bench")):
		Net.settings.mode = "galaxy"
		return true
	if not "--galaxy" in args:
		# Existing test tools run the scenario fights unless asked otherwise.
		for a in args:
			if a.begins_with("--duel-sim=") or a.begins_with("--hold-bench=") or a.begins_with("--crew-busy=") or a.begins_with("--fight-trace=") or a.begins_with("--ram-bench=") or a.begins_with("--mine-bench=") or a.begins_with("--warhead-bench=") or a.begins_with("--saw-bench=") or a.begins_with("--cloak-bench=") or a.begins_with("--hide-bench=") or a.begins_with("--probe-bench=") or a.begins_with("--boost-clip") or a in ["--smoke-test", "--bot-haul-test", "--rounds-test", "--crew-test", "--eva-guard-test", "--shake-test", "--systems-test", "--weapons-test", "--duel-open-test", "--arc-report", "--design-audit", "--economy", "--econ-test", "--greed-test"] or a.begins_with("--sim=") or a.begins_with("--playtest="):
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
		var hop: Vector3 = -ship.global_basis.z * Defs.JUMP_FAKE_DISTANCE
		for peer in evas:   # as in the galaxy (Eva.comes_along)
			if Eva.comes_along(self, ship, ship.global_transform, evas[peer].pos, int(evas[peer].team), int(evas[peer].get("from", 0))):
				evas[peer].pos += hop
				evas[peer].erase("frame")
		ship.global_position += hop


func cruise_mult(ship: Node) -> float:
	if galaxy == null:
		return 1.0
	var mult: float = galaxy.cruise_mult(ship)
	# A Core holds back the cruise, not the hand flight left while an enemy
	# near blocks it (soak 24 Dec: a carrier crawled at 5 m/s for four minutes).
	if match_rules and ship.cruise and float(ship.get_meta("pulse_t", 0.0)) > 0.0:
		mult = maxf(mult * match_rules.cruise_share(ship), minf(mult, 1.0))
	return mult


## Cruise keep-out zones (stars, gas giants, ...) round a point; [] outside a galaxy.
func keep_out(pos: Vector3, sys := -1) -> Array:
	if galaxy == null:
		return []
	return galaxy.hazard_volumes(galaxy.system_of(pos) if sys < 0 else sys)


## Space itself slows thrust (cold systems, dust, near a black hole).
func env_thrust_mult(ship: Node) -> float:
	return galaxy.phenomena.thrust_mult(ship) if galaxy and galaxy.phenomena else 1.0


func _make_ship(data: Dictionary) -> Node:
	var ship := CombatShip.new()
	var was = ships.get(int(data.id)) if data.has("refit") else null
	ship.setup(data)
	ship.system = int(data.get("sys", -1))
	ship.name_no = int(data.get("no", 0))
	if ship.design.get("base", false):
		ship.design["class"] = "Base"
	ship.set_meta("slot", data.get("slot", 0))
	ships[ship.ship_id] = ship
	ship.set_meta("seen_first", _time)
	# The walkable inside of the ship: the same grid, inside the hull.
	var inside := Interior.new()
	inside.ship = ship
	inside.name = "Interior"
	inside.visible = false
	ship.interior = inside
	ship.arena_node = self
	ship.add_child.call_deferred(inside)
	ship.tree_exiting.connect(func():
		if ships.get(ship.ship_id) == ship:   # a changed ship stands in its place already (Refit)
			ships.erase(ship.ship_id))
	if multiplayer.is_server():
		ship.destroyed.connect(_on_ship_destroyed)
		ship.doors = Interior.default_doors(ship)
	if data.has("refit"):
		ship.name = "Ship%d_%d" % [ship.ship_id, data.refit]   # the old one is still there for a moment
		if was != null:
			Refit.give(ship, Refit.keep(was))
			was.visible = false
	return ship


const AUDIT_SIZES := [Vector2(1280, 720), Vector2(1366, 768), Vector2(1920, 1080), Vector2(2560, 1080)]


## The window with the view outside, as the controller really places and
## publishes it: a room's name anywhere behind it ends up clear of it.
func _guard_outside_window(fails: Array) -> void:
	var controller: Node = Controller.new()
	controller.arena = self
	add_child(controller)
	controller.set_process(false)
	controller.set_physics_process(false)
	if controller._window == null:   # headless: no HUD is built
		var layer := CanvasLayer.new()
		controller.add_child(layer)
		controller._build_window(layer)
	var win: Control = controller._window
	win.visible = true
	win.size = win.get_combined_minimum_size()
	var blocks: Array[Rect2] = Clarity.hud_blocks
	win.visible = true
	var ov = load("res://scripts/interior/crew_overlay.gd")
	var w: float = ThemeDB.fallback_font.get_string_size("POWER CORE", HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	for vs: Vector2 in AUDIT_SIZES:
		win.position = Controller.outside_at(vs)
		controller._publish_hud_blocks()
		var r: Rect2 = win.get_global_rect()
		var shown := 0
		var over := 0
		for ix in 12:
			for iy in 12:
				var at := r.position - Vector2(60, 30) + (r.size + Vector2(80, 60)) * Vector2(ix, iy) / 11.0
				var to: Vector2 = ov.free_spot(at, w, 15, ov.label_steps(w, 15), Rect2(), [], Rect2(Vector2.ZERO, vs))
				if to.is_finite():
					shown += 1
					over += int(ov.label_rect(to, w, 15).grow(3.0).intersects(r))
		if over > 0:
			fails.append("%d room labels lie on the OUTSIDE window at %s" % [over, vs])
		if r.size.x < 300.0 or shown < 20:
			fails.append("OUTSIDE window: nothing measured at %s (%s, %d labels)" % [vs, r, shown])
	controller.queue_free()
	Clarity.hud_blocks = blocks


## A target's words in the globe against N, E, S and W: a target every 5
## degrees round, near and on the rim, on 8 headings, small and big globe.
func _guard_globe_letters(fails: Array) -> void:
	var g = load("res://scripts/clarity/globe.gd").new()
	add_child(g)
	g.set_process(false)
	var hits := 0
	var naive := 0
	for setup in [[300.0, "1 LOCK", 40], [300.0, "! 2  LOCK", 40], [520.0, "1 Ranger 668 m  LOCK", 34]]:
		g._box.size = Vector2(setup[0], setup[0])
		for head in 8:
			g._root.basis = Basis(Vector3.UP, head * TAU / 8.0)
			var letters: Array = g.letter_boxes()
			for a in 72:
				for d in [0.5, 0.8, 0.92]:
					var at: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, a * TAU / 72.0) * d
					for off in [g.label_offset(at, setup[1], setup[2]), Vector2(26, 10)]:
						var box: Rect2 = g.text_box(at, setup[1], setup[2], off, false)
						if letters.any(func(l: Rect2) -> bool: return l.intersects(box)):
							if off == Vector2(26, 10):
								naive += 1
							if off == g.label_offset(at, setup[1], setup[2]):
								hits += 1
	# Three wrecks side by side (film 24 Dec): no words on other words.
	g._box.size = Vector2(300, 300)
	g._root.basis = Basis.IDENTITY
	g._taken.clear()
	var shown := 0
	for i in 5:
		var lab := Label3D.new()
		lab.text = "WRECK  %d s" % (24 + i)
		lab.font_size = 46
		g.add_child(lab)
		g._set_words(lab, Vector3(0.04 * i, 0.0, -0.6), 58.0, false)
		shown += int(lab.visible)
	for i in g._taken.size():
		for j in i:
			if g._taken[i].intersects(g._taken[j]):
				fails.append("globe: the words of wreck %d lie on those of wreck %d" % [i, j])
	if shown < 3:
		fails.append("globe: only %d of five wrecks side by side have words" % shown)
	g.queue_free()
	if hits > 0:
		fails.append("globe: a target's words lie on a compass letter in %d places" % hits)
	if naive == 0:
		fails.append("globe: the letter check measured nothing")


## F1 help: columns, callouts and the ENTER plate never lie on each other or on
## the parts they explain, at every window size, and every part gets its words.
func _guard_help_layout(fails: Array) -> void:
	var Help := preload("res://scripts/clarity/help_overlay.gd")
	for vs: Vector2 in AUDIT_SIZES:
		for seats in [[8, 6], [7, 6], [5, 6], [3, 4], [1, 0]]:
			for with_window in [true, false]:
				var show := {"bar": Rect2(12, vs.y - 270, 280, 262), "globe": Rect2(12, 12, 240, 260)}
				var calls := {"bar": [Vector2(288, vs.y - 256), Vector2(284, 82)], "globe": [Vector2(242, 142), Vector2(284, 48)]}
				if with_window:
					show["window"] = Rect2(vs.x - 396, 12, 384, 272)
					calls["window"] = [Vector2(vs.x - 382, 148), Vector2(284, 48)]
					show["low"] = Rect2(vs.x / 2.0 - 330, vs.y - 174, 860, 160)   # the weapon bar and the key rows
				var got: Dictionary = Help.layout(vs, seats[0], seats[1], show, Vector2(520, 34), calls)
				var who := "help at %s, %s rows%s" % [vs, seats, ", target window" if with_window else ""]
				for k: String in calls:
					if not got.has("call " + k):
						fails.append("%s: no words for the %s" % [who, k])
				var names := got.keys()
				for i in names.size():
					var r: Rect2 = got[names[i]]
					if not Rect2(Vector2.ZERO, vs - Vector2(0, 10)).encloses(r):
						fails.append("%s: %s hangs out of the window" % [who, names[i]])
					for j in range(i + 1, names.size()):
						if r.intersects(got[names[j]]):
							fails.append("%s: %s lies on %s" % [who, names[i], names[j]])
					for k: String in show:
						if r.intersects(show[k]):
							fails.append("%s: %s covers the %s" % [who, names[i], k])
		# On foot: the plate stays off the line that says where you are, however long.
		for w: float in [380.0, 530.0, 800.0]:
			var title := Rect2(10, 10, w, 54)
			var foot: Dictionary = Help.layout(vs, 4, 6, {"title": title, "bar": Rect2(12, vs.y - 270, 280, 262)}, Vector2(430, 34), {})
			if foot.plate.intersects(title) or not Rect2(Vector2.ZERO, vs).encloses(foot.plate):
				fails.append("help on foot at %s: its plate %s on a title %d wide" % [vs, foot.plate, int(w)])


func _guard_hud_audit(fails: Array) -> void:
	_guard_help_layout(fails)
	# The gunner's key row: one place, whatever the sight does, under the weapon
	# bar and on the screen, also below the crew's volleys.
	var Sight := preload("res://scripts/clarity/gun_sight.gd")
	for vs: Vector2 in AUDIT_SIZES:
		var bar_y: float = vs.y - 96.0 - preload("res://scripts/clarity/volley_bar.gd").GUN_LIFT
		var row: Vector2 = Sight.keys_at(vs, bar_y, 77.0)
		if row.x != vs.x / 2.0 or row.y - 21.0 < bar_y + 77.0 or row.y + 9.0 > vs.y:
			fails.append("gunner's key row at %s in a %s window lies on other words" % [row, vs])
	if not FileAccess.get_file_as_string("res://scripts/clarity/gun_sight.gd").contains("var row := keys_at(size, "):
		fails.append("the gunner's key row moves with the sight")
	# Stunned on foot: no key is offered, one line says why.
	var Walk = preload("res://scripts/clarity/walk_hud.gd")
	var rows: Array = [["F", "fly the ship (BRIDGE)"], ["hold R", "PUT OUT THE FIRE"]]   # keys: fixed
	if Walk.acts_now(rows, 0.0) != rows or Walk.acts_now(rows, 2.4) != [["", "STUNNED 3 s: you can't move or act"]]:
		fails.append("stunned on foot still offers keys: %s" % str(Walk.acts_now(rows, 2.4)))
	# The AIR bar on foot is the air of the room you stand in.
	var own: Node = ships.values()[0]
	var keep_air: Dictionary = own.air
	own.air = {Vector3i(1, 2, 3): 2.0}
	if Walk.air_here(own, Vector3i(1, 2, 3)) != 2.0 or Walk.air_here(own, Vector3i.ZERO) != own.oxygen:
		fails.append("on foot the AIR bar shows the ship's air, not the room's")
	# One answer for harm and signs: thin air hurts while something drains it,
	# and is only AIR RETURNING once nothing does; a Lanius breathes none.
	var seat_t: Vector3i = Interior.seat_tile(own, own.seats()[0])
	var keep_holes: Dictionary = own.breaches
	own.air = {seat_t: 2.0}
	own.breaches = {seat_t: 0.0}
	var bad_air: Dictionary = Hazards.breath(own, seat_t)
	var lan_air: Dictionary = Hazards.breath(own, seat_t, {"race": "lanius"})
	own.breaches = {}
	var back_air: Dictionary = Hazards.breath(own, seat_t)
	if bad_air.left < 0.0 or bad_air.back or lan_air.hurts or Walk.air_act(bad_air.why, true)[1] != "stand up and seal the hull breach" \
			or (Hazards.o2_refill(own) > 0.0 and (back_air.hurts or not back_air.back)):
		fails.append("lost air: hole %s, Lanius %s, sealed %s" % [bad_air, lan_air, back_air])
	# No air made: the true cause, and no repair key where power is the fault.
	if Walk.air_act("NO AIR IS COMING: O2 generator has no power", false) != ["", "O2 generator has no power: repair the reactor"] \
			or Walk.air_act("NO AIR IS COMING: O2 generator has no power", false, false, true, "power core")[1] != "O2 generator has no power: repair the power core" \
			or Interior.source_word("core_s") != "POWER CORE" or Interior.source_word("reactor_l") != "REACTOR" \
			or Walk.air_act("NO AIR IS COMING: O2 generator is broken", false, true) != [Keybinds.fmt("HOLD {fix}").to_upper(), "repair the O2 generator"] \
			or Walk.air_act("NO AIR IS COMING: O2 generator is broken", false)[0] != "" \
			or Walk.air_act("FIRE in this room", false)[0] == "" or Walk.air_act("FIRE in this room", false, false, false) != ["", "step to the fire"]:
		fails.append("lost air: the plate names the wrong cause")
	var gassy := {"offset": Vector3(5000, 0, 0), "gas": [[Vector3(1000, 0, 0), 400.0], [Vector3(-2000, 0, 0), 300.0]]}
	for q: Array in [[6000.0, true], [6500.0, true], [6600.0, false], [5000.0, false], [3000.0, true]]:
		if Phenomena.in_gas(gassy, Vector3(q[0], 0, 0)) != q[1]:
			fails.append("gas flash: at %d m told %s" % [int(q[0]), not q[1]])
	if Phenomena.in_gas({"offset": Vector3.ZERO}, Vector3.ZERO):
		fails.append("gas flash: told where there is no cloud")
	# Parts freed and built while a target window stood alone: the way back ends
	# (QA, 29 Dec: the host stood still at a jump) and every part has its layer.
	for go in 8:
		var hull := Node3D.new()
		var lone := LoneTarget.new()
		for _k in 40:
			hull.add_child(MeshInstance3D.new())
		for _r in 6:
			lone._away(hull, lone.moved.get_or_add(7, {}))
			for _k in 10:
				hull.get_child(randi() % hull.get_child_count()).free()
			for _k in 10:
				hull.add_child(MeshInstance3D.new())
		lone._away(hull, lone.moved[7])
		lone._back(7)
		if hull.get_children().any(func(q: Node) -> bool: return q.layers != 1):
			fails.append("lone target: a part stays on the other layer after the window is shut")
		hull.free()
	for d: Array in [[720.0, "720 m"], [999.4, "999 m"], [999.6, "1.0 km"], [1702.0, "1.7 km"]]:
		if Clarity.metres(d[0]) != d[1]:
			fails.append("a distance of %s reads %s" % [d[0], Clarity.metres(d[0])])
	var Bar := preload("res://scripts/clarity/ship_bar.gd")
	if Bar.bot_words({"where": "GUN 1", "kind": "seal"}) != "SEALING · GUN 1" or Bar.bots_words([{"away": true}, {}]) != "1, 1 away":
		fails.append("a bot away from its station: the chip's words")
	if Walk.air_words(2.0) != "THIS ROOM: NO AIR" or Walk.air_words(14.0) != "THIS ROOM: LOW AIR 14 %":
		fails.append("lost air: the plate's words")
	own.breaches = keep_holes
	own.air = keep_air
	# Tab on foot: the numbers give way to the deck's name on the same line.
	var Card := preload("res://scripts/combat/ship_panel.gd")
	var full := "Hull 100 %   Gun power 80 %   Reactor OK"
	if Card.fit_line2(ThemeDB.fallback_font, full, 900.0) != full or Card.fit_line2(ThemeDB.fallback_font, full, 160.0).contains("Reactor") \
			or Card.fit_line2(ThemeDB.fallback_font, "Hull 100 %   Gun power 80 %   Reactor DOWN", 100.0) != "Reactor DOWN":
		fails.append("ship card: line 2 does not give way to the deck words")
	# The lines at the weapon bar ("OFF: Laser S", "need 3 more crew aboard")
	# are pale: this yellow belongs to a team (vision 23 Dec).
	for f in ["res://scripts/clarity/volley_bar.gd", "res://scripts/combat/pilot_hud.gd"]:
		if FileAccess.get_file_as_string(f).contains("1.0, 0.93, 0.6"):
			fails.append("%s writes in the yellow team's colour" % f)
	# The pilot's stick never lies on words: a plate across the ring's top.
	var plate_s := Rect2(-250, -70, 500, 40)
	var on_plate := func(p: Vector2) -> bool: return plate_s.intersects(Rect2(p, Vector2.ZERO).grow(9.0))
	var Stick = preload("res://scripts/combat/pilot_hud.gd")
	for st: Vector2 in [Vector2(0, -1), Vector2(0.6, -0.8), Vector2(0, 1)]:
		var cut: Array = Stick.stick_cut(Vector2.ZERO, 54.0, st, on_plate)
		for run: PackedVector2Array in cut[0]:
			for p in run:
				if plate_s.has_point(p):
					fails.append("the stick's ring is drawn over a plate")
		if cut[1] == Vector2.INF or plate_s.grow(8.0).has_point(cut[1]):
			fails.append("the stick's dot lies on a plate, pull %s" % st)
		elif cut[1].normalized().dot(st) < 0.99:
			fails.append("the stick's dot points %s for a pull %s" % [cut[1], st])
	if (Stick.stick_cut(Vector2.ZERO, 54.0, Vector2.UP, func(_p: Vector2) -> bool: return false)[0] as Array).size() != 1:
		fails.append("a free stick ring is not whole")
	var pc = load("res://scripts/combat/player_controller.gd")
	var wh = load("res://scripts/clarity/walk_hud.gd")
	var gh = load("res://scripts/galaxy/galaxy_hud.gd")
	var eh = load("res://scripts/economy/econ_hud.gd")
	var src := func(p: String) -> String: return FileAccess.get_file_as_string("res://scripts/" + p)
	var font: Font = ThemeDB.fallback_font
	# 1: Tab info lines right of the ship plan; 11 and 12: galaxy map inside its panel.
	if pc.info_x(271.0, 110.0, Rect2(16, 98, 276, 190)) < 292.0 or pc.info_x(20.0, 400.0, Rect2(16, 98, 276, 190)) != 20.0:
		fails.append("Tab info lines run into the ship plan")
	for vs: Vector2 in AUDIT_SIZES:
		var fit: Vector2 = gh.map_fit(font, vs)
		var foot: float = font.get_multiline_string_size(gh.MAP_FOOTER, HORIZONTAL_ALIGNMENT_LEFT, fit.x, 12).y
		if fit.y < 8.0 + foot or vs.y * 0.5 + 20.0 + fit.x * 0.5 + fit.y > vs.y or fit.x < vs.y * 0.6:
			fails.append("galaxy map footer hangs out of its panel at %s" % vs)
	var ends := Vector2(350, 930)
	for x in [360.0, 640.0, 925.0]:
		var mx: float = gh.inside_x(x, 200.0, ends)
		if mx - 100.0 < ends.x or mx + 100.0 > ends.y:
			fails.append("galaxy map: system words run past the map edge")
	if not src.call("galaxy/galaxy_hud.gd").contains("_ml_used.append(best.grow(2.0))"):
		fails.append("system map: names must step off the YOU chip")
	# 2: the cargo boxes ("+N" behind them) end inside the store plate.
	if eh.STORE_W - 12.0 < 335.0 + 8 * 13.0 + 2.0 + font.get_string_size("+99", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x:
		fails.append("cargo boxes stick out of the store plate")
	# 3, 4, 8, 13, 14: margins, the OUTSIDE window, the spacewalk mark, the yard.
	if not src.call("combat/pilot_hud.gd").contains("total - 2.0, fs + 18.0)") or src.call("combat/pilot_hud.gd").contains("total - 12.0"):
		fails.append("key row: the same margin on both sides of its plate")
	_guard_outside_window(fails)
	if not src.call("combat/markers.gd").contains("label = \"YOUR SHIP \""):
		fails.append("spacewalk: your ship is named YOUR SHIP")
	var keep_modal: Rect2 = Clarity.modal_rect
	Clarity.modal_rect = Rect2(120, 40, 1040, 660)
	if not Clarity.dialog_open() or not src.call("combat/player_controller.gd").contains("if Clarity.modal_rect.size.x > 0.0 or (Clarity.supply_in_bar"):
		fails.append("shipyard open: key rows and seat line must hide")
	Clarity.modal_rect = keep_modal
	# 5: a fire starting never moves another prompt, with and without a fix row.
	var fly := ["F", "fly the ship (BRIDGE)"]
	var door := ["E", "open this door"]
	var fire := ["Hold R", "PUT OUT THE FIRE (step to it first)"]   # keys: fixed
	var fix := ["Hold R", "REPAIR the cockpit (40 %)"]   # keys: fixed
	for c in [[[fly, door], [fly, fire, door]], [[fly, fix, door], [fly, fire, door]], [[], [fire]]]:
		var had: bool = c[0].any(func(a): return wh.is_fix_row(a[0]))
		var after: Array = wh.place_danger(c[1], wh.danger_on_top(false, true, had))
		for a in c[0]:
			if a != fix and c[0].size() - c[0].find(a) != after.size() - after.find(a):
				fails.append("a fire starting moved the prompt '%s'" % a[1])
		if not after.has(fire):
			fails.append("the fire prompt is missing")
	if wh.is_danger_row(fix[1]) or wh.is_danger_row(fly[1]) or not wh.is_danger_row(fire[1]):
		fails.append("only the fire prompt gets the amber plate")
	# 6, 7: one wording for the part the pilot called, one title form.
	for f in ["combat/target_view.gd", "combat/ship_panel.gd", "combat/markers.gd"]:
		if not src.call(f).contains("Clarity.target_part_words(") or src.call(f).contains("Declared tile") or src.call(f).contains("\"TARGET: %s"):
			fails.append("%s: TARGET PART: X, and TARGET without a colon" % f)
	# 10: the lock label leaves the N free.
	_guard_globe_letters(fails)
	# A name stays clear of the gun sight's arms.
	var Marks := preload("res://scripts/combat/markers.gd")
	# An edge arrow slides along its edge: left stays left, nearest place first.
	var er := Rect2(28, 28, 1224, 594)
	var slots: Array = Clarity.edge_slots(er, Vector2(28, 500))
	if slots[0] != Vector2(28, 500) or slots.any(func(q: Vector2) -> bool: return er.grow(-1.0).has_point(q) or q.x > 900.0) or not slots.any(func(q: Vector2) -> bool: return q.y > 600.0 and q.x > 300.0) \
			or Clarity.edge_slots(er, Vector2(28, 300)).any(func(q: Vector2) -> bool: return q.x > 30.0):
		fails.append("an edge arrow leaves its edge")
	# Far enemies off the screen in one direction share an arrow; the one that
	# fires at you, one elsewhere and one near keep their own.
	var ep := ShipPack.new()
	var left := {1: Vector2(-9, 1), 2: Vector2(-9, 2), 3: Vector2(-9, 0), 4: Vector2(-9, 1), 5: Vector2(9, 0), 6: Vector2(-9, 1)}
	var far6 := {1: 600.0, 2: 700.0, 3: 800.0, 4: 900.0, 5: 700.0, 6: 300.0}
	var foes6 := {1: 1, 2: 1, 3: 1, 4: 1, 5: 1, 6: 1}
	for k in 12:
		ep.find_edge(left, far6, foes6, {}, 50.0 + k * 0.1)
	if ep.packs.size() != 1 or ep.packs[0].ids != [1, 2, 3, 4]:
		fails.append("edge pack: %s" % [ep.packs])
	ep.find_edge(left, far6, foes6, {2: true}, 51.3)
	if ep.packs.size() != 1 or ep.packs[0].ids != [1, 3, 4]:
		fails.append("edge pack: the one that fires at you has no arrow of its own: %s" % [ep.packs])
	for spot: Vector2 in Marks.name_spots(Vector2(640, 360), 16.0, Vector2(16, 16), 180.0, false):
		if Rect2(spot + Vector2(0, -13), Vector2(180, 16)).intersects(Rect2(624, 344, 32, 32)):
			fails.append("gun view: a small target's name lies on its bracket")
	# Without colour a ship's name is no weaker than its metres, and with it each
	# still reads as its own team (vision, 28 Dec).
	for t_ink in [0, 1, 2, 3, 8, Sides.TRADER]:
		var full_ink: Color = Clarity.glow(t_ink)
		var its_ink: Color = Clarity.ink(full_ink)
		if Clarity.grey_of(its_ink) < Clarity.grey_of(Clarity.number_ink(full_ink)) or Clarity.grey_of(its_ink) < Clarity.INK_GREY - 0.005:
			fails.append("team %d: in grey its name is %.2f, its metres %.2f" % [t_ink, Clarity.grey_of(its_ink), Clarity.grey_of(Clarity.number_ink(full_ink))])
		if absf(angle_difference(its_ink.h * TAU, full_ink.h * TAU)) > deg_to_rad(6.0) or its_ink.s < full_ink.s * 0.5:
			fails.append("team %d: its name's colour drifts from %s to %s" % [t_ink, full_ink, its_ink])
	# Red letters stand beside the amber of a place's plate (HEAT BAND) and beside
	# team yellow: far enough from both, so never lighter than they are now.
	var red_ink: Color = Clarity.ink(Clarity.TEAM_GLOW[1])
	for warm: Color in [Clarity.AMBER, Color("ffbf73"), Clarity.TEAM_GLOW[2]]:
		var turn := rad_to_deg(absf(angle_difference(red_ink.h * TAU, warm.h * TAU)))
		if turn < 18.0:
			fails.append("red letters are %.0f degrees of hue from %s" % [turn, warm])
	if Clarity.grey_of(red_ink) > 0.67:
		fails.append("red letters are lighter (%.2f) than vision allows" % Clarity.grey_of(red_ink))
	if Clarity.ink(Clarity.AMBER) != Clarity.AMBER or Clarity.number_ink(Clarity.TARGET) != Color.WHITE:
		fails.append("letters: a colour that is no team's was changed")
	# Low in the picture at a gun: ship bar, weapon bar and key row round it (28 Dec).
	var low := [Rect2(16, 408, 276, 312), Rect2(472, 584, 334, 56), Rect2(439, 642, 402, 30)]
	for at_low: Array in [[Vector2(407, 693), 20.0], [Vector2(369, 672), 40.0]]:
		if Marks.name_spots(at_low[0], at_low[1], Vector2(at_low[1], at_low[1]), 137.0, true).all(func(q: Vector2) -> bool:
				var nr := Rect2(q + Vector2(0, -18), Vector2(137, 26))
				return nr.end.y > 716.0 or low.any(func(b: Rect2) -> bool: return b.intersects(nr))):
			fails.append("gun view: a foe low at %s has no room for its name" % at_low[0])
	Clarity.fight_now = true
	if not preload("res://scripts/economy/econ_hud.gd").print_hushed(false) or preload("res://scripts/economy/econ_hud.gd").print_hushed(true):
		fails.append("a print's progress stays in a fight, or goes from the open yard")
	Clarity.fight_now = false
	var beam := [[Vector2(200, 337), Vector2(1300, 339)]]
	if not Marks.on_line(beam, Rect2(1148, 330, 98, 15)) or not Marks.on_line(beam, Rect2(1148, 340, 98, 15)) or Marks.on_line(beam, Rect2(1148, 345, 98, 15)):
		fails.append("an edge arrow's name lies on a tractor beam")
	if Marks.name_reach(Vector2(640, 360), 12.0, Vector2(640, 364)) != Vector2(22, 30) or Marks.name_reach(Vector2(640, 360), 80.0, Vector2(640, 360)) != Vector2(80, 80):
		fails.append("gun view: the target's name lies on the sight")
	# A target close and high: its name steps off the INCOMING line.
	var keep_in: Rect2 = Clarity.incoming_keep
	Clarity.incoming_keep = Rect2(430, 148, 420, 40)
	for at_in: Vector2 in [Vector2(640, 215), Vector2(640, 180), Vector2(560, 240), Vector2(700, 150)]:
		var spots: Array = Marks.name_spots(at_in, 45.0, Marks.name_reach(at_in, 45.0, Vector2.INF), 120.0, true)
		var off_in := spots.filter(func(q): return not Marks.on_incoming(Rect2(q + Vector2(0, -13), Vector2(120, 16))))
		if off_in.is_empty() or Rect2(off_in[0] + Vector2(0, -13), Vector2(120, 16)).intersects(Clarity.incoming_keep):
			fails.append("INCOMING lies on the name of a target at %s" % at_in)
	Clarity.incoming_keep = keep_in
	if not src.call("combat/markers.gd").contains("or on_incoming(lr)"):
		fails.append("a target's name may stand on the INCOMING line")
	for f in ["clarity/split_view.gd", "clarity/volley_bar.gd", "clarity/ship_bar.gd", "clarity/body_warn.gd", "clarity/walk_hud.gd", "combat/markers.gd", "combat/target_view.gd", "combat/ship_panel.gd", "combat/player_controller.gd"]:
		if src.call(f).contains("%" + "d%%"):   # tools/unit_check.py asks all files
			fails.append("%s: a percentage is written \"30 %%\", with a space" % f)
	# 7, 14, 15: number, space, unit, in every string a player can read.
	var bad := RegEx.create_from_string("\"[^\"]*%(\\d*d|\\.\\df)(s|m|km|ly|min)\\b[^\"]*\"")
	var todo := ["res://scripts"]
	while not todo.is_empty():
		var dir: String = todo.pop_back()
		if dir.ends_with("/dev"):
			continue
		for sub in DirAccess.get_directories_at(dir):
			todo.append(dir + "/" + sub)
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd"):
				continue
			for ln in FileAccess.get_file_as_string(dir + "/" + f).split("\n"):
				if bad.search(ln) and not (ln.contains("print(") or ln.contains("near.append(") or ln.strip_edges().begins_with("#") or ln.contains("push_") or ln.contains("_check(")):
					fails.append("%s: a number needs a space before its unit: %s" % [f, ln.strip_edges().left(90)])


func _on_ship_destroyed(ship: Node) -> void:
	Deeds.lost(self, ship)
	var ttk: float = _time - _first_hit.get(ship.ship_id, _time)
	log_event("time_to_kill", {"ship": ship.display_name(), "team": ship.team, "seconds": snappedf(ttk, 0.1),
		"hull": snappedf(ship.health_fraction(), 0.01), "cockpit": range(ship.types.size()).any(func(i): return Defs.family(ship.types[i]) == "helm" and ship.hp[i] > 0.0)})
	var stays := Hulk.stays(self, ship)
	if stays:
		_wreck_fx.rpc(ship.ship_id)
	var told := []   # who was aboard has the story of their own
	for peer in crew:
		if crew[peer].ship == ship.ship_id or crew[peer].walk == ship.ship_id:
			_kill(peer)
			told.append(peer)
			crew[peer]["cause"] = str(ship.get_meta("last_harm", ""))
			if crew[peer]["cause"] == ShipSystems.CHARGE_HARM and crew[peer].team != ship.team:
				crew[peer]["cause"] = "charge_ship"   # a boarder: it was not their ship
			var why := NearEnd.why(ship)   # which part ended it, for the line after death
			crew[peer]["ended"] = why if crew[peer].team == ship.team and not ship.has_meta("erased") else ""
			crew[peer]["ended_part"] = NearEnd.word(ship, why)
		elif float(crew[peer].get("dead", 0.0)) > 0.0 and crew[peer].team == ship.team and int(crew[peer].get("last_ship", 0)) == ship.ship_id and not ship.has_meta("erased"):
			var end := NearEnd.why(ship)   # its crew that died before it
			crew[peer]["then"] = [ship.display_name(), end, NearEnd.word(ship, end)]
	_sync_crew.rpc(crew)
	if ship.has_meta("lab_crew"):
		pass   # Test Lab ship: no rebuild, no wreck, no score
	elif match_rules:
		match_rules.on_ship_destroyed(ship)
	if ship.has_meta("lab_crew"):
		pass
	elif economy:
		if stays:
			economy.ship_lost(ship)   # parts and cargo stay aboard the wreck
	elif not match_rules and not tutorial and not _slot_left(ship.team, ship.get_meta("slot", 0)):
		_rebuild_queue.append({"team": ship.team, "design": ship.design_name, "slot": ship.get_meta("slot", 0), "at": _time + Defs.SHIP_REBUILD_TIME, "was": ship.ship_id})
	_tell_lost(ship, told, stays)
	if stays:
		Hulk.start(self, ship)
		return
	_ship_blows(ship)
	get_tree().create_timer(2.0).timeout.connect(func():
		if is_instance_valid(ship):
			ship.queue_free())


## Host: a ship is gone for good. It falls into two pieces (Scrap), or leaves
## one knot of torn parts, and its material for salvage; no free rebuild.
func _ship_blows(s: Node) -> void:
	var two := Scrap.falls_apart(self, s)
	var wid := -1
	if economy and not s.has_meta("lab_crew"):
		wid = economy.on_ship_destroyed(s, not two)
	if two:
		Scrap.start(self, s, wid)   # before the show: that hides the hull
	_ship_death_fx.rpc(s.ship_id, s.global_position, s.radius, two)


var scraps: Array = []   # every peer: the pieces adrift (Scrap)
var find_bodies: Array = []   # every peer: the broken ships among the finds (FindBody)


@rpc("authority", "call_local", "reliable")
func _scrap_apart(d: Dictionary) -> void:
	Scrap.add(self, d)
	for p in scraps.duplicate():   # one of the two was mined out before you came
		if d.has("left") and p.ship == d.ship and p.wid >= 0 and not p.wid in d.left:
			Scrap.drop(self, p)


## A client whose arena is up asks for the pieces already adrift.
@rpc("any_peer", "reliable")
func ask_scraps() -> void:
	if multiplayer.is_server():
		for d in Scrap.about(self):
			_scrap_apart.rpc_id(_sender(), d)
		if economy:
			economy.tell_finds(_sender())


## The death of a ship that stays as a wreck: a burst at each lost cockpit and
## the lights go; the hull holds.
@rpc("authority", "call_local", "reliable")
func _wreck_fx(ship_id: int) -> void:
	var s = ships.get(ship_id)
	if s == null or DisplayServer.get_name() == "headless":
		return
	_toll(s, 0.0)
	_beaten(s)
	for i in s.types.size():
		if Defs.family(s.types[i]) in Defs.BRAINS:
			_explode(s.global_transform * s.cell_pos(i), s.CELL * 1.6)
			return


# --- Crew and seats -------------------------------------------------------------

## A team that is out (vision, 25 Dec; G 7 Dec: "eliminated players get to
## spectate"): its people watch, its ships stand crewless, its bases are silent.
## The host's rule decides; everything that acts for a team asks here.
func team_out(team: int) -> bool:
	return match_rules != null and match_rules.out.has(team)


## The team whose eyes this person sees with: their own, or once that is out
## the one they watch (-1: nobody is left to watch).
func eyes(peer: int) -> int:
	var c: Dictionary = crew.get(peer, {})
	var own := int(c.get("team", -1))
	return int(c.get("eyes", -1)) if team_out(own) else own


## A watcher's view goes to a ship of this team (from the watching client).
@rpc("any_peer", "call_local", "reliable")
func watch_team(team: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if crew.has(peer) and match_rules and match_rules.watch(peer, team):
		_sync_crew.rpc(crew)


func team_count() -> int:
	return match_rules.teams if match_rules else 2


## Crew experience (Skill): bars to send, and whose they are by name.
var skills_dirty := false
var skills_clock := 0.0
var fight_paid := {}  # peer -> what this fight has taught them (Skill._in_fight)
var shot_paid := {}   # peer -> when their last hit counted (Skill.hit)
var races_clock := 0.0
var skills_of: Dictionary = {}
var deeds := {}       # name -> what they did, for the last page (Deeds)
var deeds_prints := {}   # design -> how often it was printed, all teams


func _add_crew(peer: int) -> void:
	_joined_at[peer] = _time
	var counts := []
	counts.resize(team_count())
	counts.fill(0)
	for p in crew:
		if crew[p].team < counts.size() and BotBoard.person(crew[p]):
			counts[crew[p].team] += 1
	var team := 0
	for t in counts.size():
		if counts[t] < counts[team] and not (match_rules and match_rules.out.has(t)):
			team = t
	# The host's choice for a galaxy match (elsewhere the dev flag --together).
	if Net.settings.get("together", false) and (match_rules != null or "--together" in OS.get_cmdline_user_args()):
		team = 0
	var old := _old_place(peer)
	if not old.is_empty() and old.team < counts.size() and not (match_rules and match_rules.out.has(old.team)):
		team = old.team
	else:
		old = {}
	_bring_in(peer, team, old)


## Somebody comes in for this team; `old` = the place they left, {} = new.
func _bring_in(peer: int, team: int, old: Dictionary) -> void:
	crew[peer] = {"team": team, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	crew[peer]["asleep"] = _under_cover(peer)   # until their loading cover lifts, however long it takes
	if not old.is_empty():
		crew[peer]["back"] = true   # no choice of team: they know where this one lives
	crew[peer]["race"] = str(Net.races.get(peer, "human"))
	crew[peer].hp = Skill.top_hp(crew[peer])
	crew[peer]["skill"] = Skill.fresh(crew[peer])
	if not old.is_empty():
		crew[peer]["own"] = old.own
		crew[peer]["home"] = old.home
	if not (not old.is_empty() and _back_aboard(peer, old.seat)) and not (economy and economy.on_join(peer)):
		_seat_anywhere(peer)
	log_event("join", {"peer": peer, "who": str(Net.players.get(peer, "")), "team": team, "ship": crew[peer].ship, "seat": crew[peer].seat, "back": not old.is_empty(), "players": Net.players.size()})
	_sync_crew.rpc(crew)


# --- Choosing a team (vision, 29 Dec: specs/change-team-plan.md) -------------------
# On the loading cover, before they wake, never after: where a team lives is where its
# Core lies. Whoever comes back plays on for the team they left.

func _under_cover(peer: int) -> bool:
	if peer == 1:
		return LoadingScreen.active != null and is_instance_valid(LoadingScreen.active) and not LoadingScreen.active._fading
	return not _covers_off.has(peer)


## May this person still pick their team? Read on every screen (the cover shows it).
func may_choose_team(peer: int) -> bool:
	var c: Dictionary = crew.get(peer, {})
	return match_rules != null and tutorial == null and c.get("asleep", false) and not c.get("back", false)


@rpc("any_peer", "call_local", "reliable")
func choose_team(team: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if not may_choose_team(peer) or team < 0 or team >= team_count() or team_out(team) or int(crew[peer].team) == team:
		return
	if economy:
		economy.take_back_join(peer)
	_bring_in(peer, team, {})


# --- Capture, route B (specs/capture-rules.md) -----------------------------------
# G 2026-12-16: "enter a crewless ship. Usually done by killing all the crew."
# One of your crew stands at its cockpit (F) for Defs.CAPTURE_HOLD seconds
# with no living owner crew aboard; then the ship is your team's.

var bot_minds: Dictionary = {}   # host: crew id of a bot boarder -> what it is at (BotBoard)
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


## Living crew of any team but `team` aboard ship s.
func others_aboard(s: Node, team: int) -> int:
	return crew.values().filter(func(c): return c.team != team and c.get("dead", 0.0) <= 0.0 and (c.ship == s.ship_id or c.walk == s.ship_id)).size()


## Living crew of any OTHER team aboard ship s.
func boarders_aboard(s: Node) -> int:
	var n := 0
	for p in crew:
		var c: Dictionary = crew[p]
		if c.team != s.team and c.get("dead", 0.0) <= 0.0 and (c.ship == s.ship_id or c.walk == s.ship_id):
			n += 1
	return n


## Nobody new is seated aboard a ship with enemies on it. (The dead come back
## through its medbay's line all the same: break the medbay or be quick.)
func _boarded_block(s: Node) -> bool:
	return not Defs.RESPAWN_ABOARD_WHEN_BOARDED and boarders_aboard(s) > 0


## Host, per ship each tick: a ship that had living crew loses its invisible
## seat bots for good once that crew is gone (Defs.CAPTURE_BOTS_LEAVE).
## Ships only ever crewed by bots keep them (they need drone bodies first).
func _update_bots_gone(s: Node) -> void:
	if s.has_meta("bots_gone") or s.design.get("base", false) or CrewDrones.on(s):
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
	if Hulk.is_wreck(s):
		# Route A: anyone may, its old owners too, once it can fly.
		if s.wreck > 0.0:
			return Hulk.source(s) + " RUNNING HOT: shut it down first"
		if others_aboard(s, team) > 0:
			return "ENEMY CREW ABOARD: kill them, then take the %s" % Clarity.brain_word(s)
		return Hulk.take_line(s, team) if not Hulk.needs(s).is_empty() else ""
	if s == null or not s.alive or s.team == team or s.design.get("base", false):
		return "no"
	# Whether one of them is a player is never told (vision, 29 Dec): the same
	# words for a player and for crew. Watch drones first: they are seen anyway,
	# and with a player aboard too the words must be no others.
	var watch: int = s.house_drones.keys().filter(func(i): return s.house_drones[i].kind == "watch" and BayDrones.running(s, i)).size()
	if watch > 0:
		return "ENEMY WATCH DRONE%s ABOARD: shoot %s, then take the %s" % ["" if watch == 1 else "S", "it" if watch == 1 else "them", Clarity.brain_word(s)]
	if crew_aboard_of(s) > 0 or _bots_allowed(s.team, s) and not drone_seats(s).is_empty() or BayDrones.guards(s) > 0:
		return STILL_ABOARD
	if _bots_allowed(s.team, s):
		return "Not yet: hold on, its crew is leaving"   # same tick as the wipe
	return ""


const STILL_ABOARD := "NOT YET: somebody of theirs is still aboard"
const ABOARD_AGAIN := "TAKE STOPPED: somebody of theirs is aboard again"


# --- Drone bodies: bot crews you can kill (vision, capture rule 3) ------------------

var _drone_hp: Dictionary = {}     # [ship_id, seat] -> hp (host)
var _drone_shot: Dictionary = {}   # [ship_id, seat] -> next time it may fire (host)


## Seats with a living drone at them: bot-run (no player in it), not killed.
func drone_seats(s: Node) -> Array:
	var out: Array = []
	if s == null or not s.alive or not _bots_allowed(s.team, s):
		return out
	for seat in s.seats():
		if seat_taken(s.ship_id, seat) or not bot_at(s, seat):
			continue
		if seat == "helm" and not s.has_family("thruster"):
			continue
		out.append(seat)
	return out


## Would a bot run this station while nobody sits there? Every peer. Where
## crew is bought (CrewDrones) only a gun a crew drone sits at.
func bot_at(s: Node, seat: String) -> bool:
	if CrewDrones.on(s):
		return seat in s.hand_seats or seat in s.get_meta("dev_people", [])   # --duel-sim: bots play the people
	return _bots_allowed(s.team, s) and not seat in s.drones_down and not BotBoard.away(self, s, seat)


## Host: the drone at `seat` is killed (the seat stops for good).
func drone_down(s: Node, seat: String, by := 0) -> void:
	if seat in s.drones_down:
		return
	var d: PackedStringArray = s.drones_down.duplicate()
	d.append(seat)
	s.drones_down = d
	s.inputs[seat] = {}
	_drone_hp.erase([s.ship_id, seat])
	CrewDrones.died(s, seat)
	log_event("drone_killed", {"ship": s.display_name(), "seat": seat, "by": by})


## Host: out of a fight a working station gives a ship one drone back at a time,
## after every waiting person (respawn sheet, section 10). Also on a captured
## ship and on one whose crew was wiped but which was not taken.
func _step_drone_returns(s: Node, delta: float) -> void:
	var bought: bool = CrewDrones.on(s)
	if team_out(s.team):
		return
	if (s.drones_lost <= 0) if bought else (s.drones_down.is_empty() and not s.has_meta("bots_gone")):
		return
	if not s.alive or Respawn.is_base(s) or Respawn.fighting(self, s) or Respawn.station(s).why != "" \
			or crew.values().any(func(c): return int(c.get("rs", {}).get("to", 0)) == s.ship_id):
		s.set_meta("drone_back_t", 0.0)
		if s.crew_back != -1:
			s.crew_back = -1
		return
	if bought:
		var bt: float = float(s.get_meta("drone_back_t", 0.0)) + delta
		if bt >= Respawn.queue_time(s):
			bt = 0.0
			s.drones_lost -= 1
			log_event("crew_drone_back", {"ship": s.display_name(), "left": s.drones_lost})
		s.set_meta("drone_back_t", bt)
		var secs := ceili(Respawn.queue_time(s) - bt) if s.drones_lost > 0 else -1
		if s.crew_back != secs:
			s.crew_back = secs
		return
	if s.has_meta("bots_gone"):
		s.remove_meta("bots_gone")
		s.drones_down = PackedStringArray(s.seats())
	if not _bots_allowed(s.team, s):
		return
	var t: float = float(s.get_meta("drone_back_t", 0.0)) + delta
	if t >= Respawn.queue_time(s):
		t = 0.0
		var d: PackedStringArray = s.drones_down.duplicate()
		log_event("drone_back", {"ship": s.display_name(), "seat": d[0]})
		d.remove_at(0)
		s.drones_down = d
	s.set_meta("drone_back_t", t)


## Click (pistol) at a drone in reach, as at enemy crew.
@rpc("any_peer", "reliable")
func shoot_drone(ship_id: int, seat: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	var s = ships.get(ship_id)
	if c == null or s == null or c.walk != ship_id or s.team == c.team or not avatar_pos.has(peer):
		return
	if not seat in drone_seats(s) or _time < _pistol_cd.get(peer, 0.0):
		return
	var at := BotFix.spot(s, seat)
	if (avatar_pos[peer][1] as Vector3).distance_to(at) > Defs.PISTOL_RANGE:
		return
	if not Interior.line_of_sight(s, avatar_pos[peer][1], at):
		return
	_pistol_cd[peer] = _time + Defs.PISTOL_COOLDOWN
	_hand_shot_fx.rpc(ship_id, (avatar_pos[peer][1] as Vector3) + Vector3(0, 1.1, 0), at + Vector3(0, 0.9, 0), c.team, 0, peer)
	var key := [ship_id, seat]
	Skill.earn(self, peer, "fight", Skill.PER_HIT)
	log_event("drone_shot", {"by": peer, "ship": s.display_name(), "seat": seat, "hp": float(_drone_hp.get(key, Defs.DRONE_HP)) - Defs.PISTOL_DAMAGE * Skill.rate(c, "fight")})
	hurt_drone(s, seat, Defs.PISTOL_DAMAGE * Skill.rate(c, "fight"), peer)


## Host: a bot of the crew loses health to a shot, a fire or no air.
func drone_health(s: Node, seat: String) -> float:
	return float(_drone_hp.get([s.ship_id, seat], Defs.DRONE_HP))


## Host: one that sits down keeps the health it had on its feet.
func seat_health(s: Node, seat: String, hp: float) -> void:
	_drone_hp[[s.ship_id, seat]] = hp


## Any peer: tell crewmate n of ship s to "carry" or to sit at a gun ("gun1").
## For somebody aboard that ship.
func crewmate_job(s: Node, n: int, job: String) -> void:
	_crewmate_job.rpc_id(1, s.ship_id, n, job)


@rpc("any_peer", "call_local", "reliable")
func _crewmate_job(ship_id: int, n: int, job: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	var s = ships.get(ship_id)
	if c == null or s == null or s.team != c.team or c.get("dead", 0.0) > 0.0 or c.ship != ship_id and c.walk != ship_id:
		return
	var why := CrewDrones.give(self, s, n, job)
	if why != "":
		notify_peer(peer, "CREWMATE: %s" % why)


## Host: ... and gets some back in the medbay (BotFix).
func heal_drone(s: Node, seat: String, by: float) -> void:
	_drone_hp[[s.ship_id, seat]] = minf(Defs.DRONE_HP, drone_health(s, seat) + by)


func hurt_drone(s: Node, seat: String, damage: float, by := 0) -> void:
	var key := [s.ship_id, seat]
	_drone_hp[key] = float(_drone_hp.get(key, Defs.DRONE_HP)) - damage
	if _drone_hp[key] <= 0.0:
		_floor_heard.rpc("crew_fall", s.ship_id, Interior.tile_center(Interior.seat_tile(s, seat)), true, true)
		drone_down(s, seat, by)


## Click (pistol) at a drone out of a bay (BayDrones) in reach.
@rpc("any_peer", "reliable")
func shoot_bay_drone(ship_id: int, bay: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	var s = ships.get(ship_id)
	if c == null or s == null or c.walk != ship_id or s.team == c.team or not avatar_pos.has(peer) \
			or c.get("dead", 0.0) > 0.0 or not s.house_drones.has(bay) or OutDrones.is_out(s.house_drones[bay].kind) or _time < _pistol_cd.get(peer, 0.0):
		return
	var me: Vector3 = avatar_pos[peer][1]
	var at: Vector3 = s.house_drones[bay].at
	if me.distance_to(at) > Defs.PISTOL_RANGE or not Interior.line_of_sight(s, me, at):
		return
	_pistol_cd[peer] = _time + Defs.PISTOL_COOLDOWN
	_hand_shot_fx.rpc(ship_id, me + Vector3(0, 1.1, 0), at + Vector3(0, 0.4, 0), c.team, 0, peer)
	Skill.earn(self, peer, "fight", Skill.PER_HIT)
	BayDrones.hurt(self, s, bay, Defs.PISTOL_DAMAGE * Skill.rate(c, "fight"), peer)


## Host: a watch drone at `from` hits boarder p.
func bay_drone_shoots(s: Node, from: Vector3, p: int) -> void:
	_drone_hits(s, from + Vector3(0, 0.4, 0), p, BayDrones.WATCH_DAMAGE, "WATCH DRONE", ceili(BayDrones.HP.watch / Defs.PISTOL_DAMAGE))


## Every peer: watch drone `bay` heard door k being broken (BayDrones.hears).
@rpc("authority", "call_local", "reliable")
func bay_drone_hears(ship_id: int, bay: int, k: Vector4i) -> void:
	var s = ships.get(ship_id)
	if s != null and s.alive and DisplayServer.get_name() != "headless":
		BayDrones.hears(self, s, bay, k, multiplayer.get_unique_id())


## Every peer: a drone out of a bay burst, or a person without a player fell.
@rpc("authority", "call_local", "reliable")
func bay_drone_gone(ship_id: int, at: Vector3, person := false) -> void:
	var s = ships.get(ship_id)
	if person:   # no sparks and no metal: they fall (a boarder's figure here, a crewmate's in BayDrones.look)
		if s != null and s.alive and at.length() <= s.radius:
			_floor_heard("crew_fall", ship_id, at, false, true)
		for p in _avatars.keys():
			var a = _avatars[p]
			if is_instance_valid(a) and a.has_meta("bot") and s != null and a.get_parent() == s.interior and a.position.distance_to(at) < 2.0:
				_avatars.erase(p)
				a.get_node("NameTag").visible = false
				var body: Node3D = a.get_node("Body")
				FoeGhost.put(body, false, Color.WHITE)
				body.reparent(s.interior)
				a.queue_free()
				RoomArt.crew_fall(body, at.y - Interior.BODY_Y)
				break
		return
	if s != null and s.alive and at.length() <= s.radius:
		_floor_heard("drone_break", ship_id, at)
	elif s != null and s.alive and DisplayServer.get_name() != "headless" and _seen_by_ear(s):
		_play_near("drone_break", s.global_transform * at, 0.05, null, DEFENCE_HEAR)
	if s != null and at.length() > s.radius and DisplayServer.get_name() != "headless":
		ArtFx.sparks(self, s.global_transform * at, 60, 9.0, 0.8)   # one that flew outside
	elif s != null and s.interior and s.interior.is_inside_tree() and DisplayServer.get_name() != "headless":
		ArtFx.sparks(self, s.interior.global_transform * (at + Vector3(0, 0.1, 0)), 14, 2.2, 0.45)   # the body itself falls apart (WalkerArt.fall_apart)


## Host: one drone shot at crew p. True when it killed them.
func _drone_hits(s: Node, from: Vector3, p: int, damage := Defs.DRONE_DAMAGE, who := "", shots := ceili(Defs.DRONE_HP / Defs.PISTOL_DAMAGE)) -> bool:
	var c: Dictionary = crew[p]
	_hand_shot_fx.rpc(s.ship_id, from, (avatar_pos[p][1] as Vector3) + Vector3(0, 1.0, 0), s.team, p, 0, who != "")   # who: a watch drone, else its crew
	if not c.has("drone_told"):
		# Once per boarding: who is shooting you and what to do.
		c["drone_told"] = true
		notify_peer(p, "%s SHOOTS AT YOU: [CLICK] the marked one, %d hits" % ["A " + who if who != "" else "ENEMY " + CrewDrones.word(s), shots])
	c.hp = float(c.hp) - damage
	log_event("crew_shot", {"by": "drone", "target": p, "hp": c.hp})
	var dead: bool = c.hp <= 0.0
	if dead:
		log_event("crew_killed", {"by": "drone", "target": p})
		_kill(p)
	_sync_crew.rpc(crew)
	return dead


## Host: a bot boarder (BotBoard) hits whom it sees: [["person", peer] or
## ["bot", seat] or ["drone", bay], place].
func boarder_shoots(id: int, s: Node, foe: Array) -> void:
	var on: int = foe[0][1] if foe[0][0] == "person" else 0
	_hand_shot_fx.rpc(s.ship_id, (avatar_pos[id][1] as Vector3) + Vector3(0, 0.9, 0), foe[1] + Vector3(0, 0.4 if foe[0][0] == "drone" else 1.0, 0), crew[id].team, on, id)
	if randf() > BotBoard.HITS:
		return
	match foe[0][0]:
		"person":
			crew[on].hp = float(crew[on].hp) - BotBoard.DAMAGE
			log_event("crew_shot", {"by": id, "target": on, "hp": crew[on].hp})
			if crew[on].hp <= 0.0:
				log_event("crew_killed", {"by": id, "target": on})
				_kill(on, "shot:%d" % id)
			_sync_crew.rpc(crew)
		"bot":
			hurt_drone(s, foe[0][1], BotBoard.DAMAGE, id)
		"drone":
			BayDrones.hurt(self, s, foe[0][1], BotBoard.DAMAGE, id)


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
			var st := BotFix.spot(s, seat)
			if Interior.tile_of(st).y != Interior.tile_of(me).y or st.distance_to(me) > Defs.PISTOL_RANGE:
				continue
			if not Interior.line_of_sight(s, st, me):
				continue
			var key := [s.ship_id, seat]
			if _time < float(_drone_shot.get(key, 0.0)):
				continue
			_drone_shot[key] = _time + Defs.DRONE_SHOT_GAP
			if _drone_hits(s, st + Vector3(0, 0.9, 0), p):
				break


## A shot in the next room is louder than one at the far end, however small the
## ship: the whole fall (Sfx.hull_db) lies between you and its farthest part.
func _hand_reach(s: Node, from_l: Vector3) -> float:
	var ear := _ear_in(s)
	var span := 12.0
	for i in s.types.size():
		span = maxf(span, s.cell_pos(i).distance_to(ear))
	return 5.0 + Sfx.HULL_REACH * maxf(ear.distance_to(from_l) - 3.0, 0.0) / (span - 3.0)


const HAND_OWN_DB := -5.5   # your own shot: you know you fired
const HAND_HIT_DB := -3.0   # you are hit: louder than the shot itself, it means "move"

## Every peer: a hand weapon shot inside a ship (pistol or drone): a thin
## tracer from the shooter to the target for a blink, a muzzle pop and
## sparks where it lands. In the shooter team's glow colour; yours are
## near-white (G's shot rule: your own shots fffbe8).
@rpc("authority", "call_local", "unreliable")
func _hand_shot_fx(ship_id: int, from_l: Vector3, to_l: Vector3, team: int, victim := 0, by := 0, machine := false) -> void:   # by: the peer or BotBoard id who shot, 0 = crew at a station or a drone (machine)
	RoomAlarm.note_shot(self, ship_id, from_l)
	if victim != 0 and victim == multiplayer.get_unique_id():
		_shot_at_me = [by, ship_id, Defs.game_time()]
	if DisplayServer.get_name() == "headless":
		return
	var s = ships.get(ship_id)
	if s and _aboard() == ship_id:   # heard all over that ship, and nowhere else
		var mine_db := HAND_OWN_DB if by == multiplayer.get_unique_id() else 0.0
		Sfx.through_hull("hand_shot_drone" if machine else "hand_shot", s.to_global(from_l), _hand_reach(s, from_l), s, mine_db)
		if victim != 0 and victim == multiplayer.get_unique_id():
			Sfx.ui("hand_hit", HAND_HIT_DB + 4.0)   # ui() takes 4 off
	if s == null or s.interior == null or not s.interior.is_visible_in_tree():
		return
	if controller and controller.get("_crew_overlay") != null:
		controller._crew_overlay.note_hand_shot(ship_id, from_l, to_l, team)
	BayDrones.note_shot(s, from_l)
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
		# From the shot itself, not from two places: far out in a system a shot at
		# arm's length is shorter than what look_at can tell apart.
		m.global_basis = Basis.looking_at((xf.basis * (to_l - from_l)).normalized(), Vector3.UP if absf((b - a).normalized().y) < 0.95 else Vector3.RIGHT)
	get_tree().create_timer(0.1).timeout.connect(m.queue_free)
	ArtFx.sparks(self, b, 8, 3.0, 0.3)
	ArtFx.sparks(self, a, 4, 2.0, 0.15, (b - a).normalized(), 25.0, 0.5)


var _shot_at_me := [0, 0, -INF]   # [who, on which ship, when]: the last shot at you, hit or miss
const SHOT_STAYS := 3.0           # s a shooter is told after its last shot


## The boarder who shoots at you on your own side's ship, 0 = nobody does.
func shooter_on_you() -> int:
	var s = ships.get(_shot_at_me[1])
	var c: Dictionary = crew.get(_shot_at_me[0], {})
	var me: Dictionary = crew.get(multiplayer.get_unique_id(), {})
	if s == null or c.is_empty() or me.is_empty() or Defs.game_time() - _shot_at_me[2] > SHOT_STAYS or not Hulk.ours(s, int(me.team)):
		return 0
	if float(c.get("dead", 0.0)) > 0.0 or int(c.get("walk", 0)) != s.ship_id or _aboard() != s.ship_id or c.team == me.team:
		return 0
	return _shot_at_me[0]


## Its word: who came aboard your ship is a BOARDER, person or bot; ENEMY CREW
## are the people aboard their own (vision, 25 Dec).
func boarder_on_you() -> String:
	return "BOARDER" if shooter_on_you() != 0 else ""


func _start_capture(peer: int, s: Node) -> void:
	var c: Dictionary = crew[peer]
	var why := capture_block(s, c.team)
	if why != "":
		if why != "no":
			refuse_peer(peer, why)
		return
	if _captures.has(peer):
		return
	_captures[peer] = {"ship": s.ship_id, "t": 0.0}
	c["capture"] = {"ship": s.ship_id, "need": Defs.CAPTURE_HOLD}
	log_event("capture_start", {"peer": peer, "ship": s.display_name()})
	if s.team != c.team: _warn_team(s.team, "ALARM", "an enemy is in your %s's %s. It is theirs in %d s unless you get aboard" % [s.display_name(), Clarity.brain_word(s), ceili(Defs.CAPTURE_HOLD)])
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
		if s != null and owners != "" and not Hulk.is_wreck(s) and s.alive:
			_warn_team(s.team, "TAKE STOPPED", owners % s.display_name())
		log_event("capture_stopped", {"peer": peer, "why": why})
		_sync_crew.rpc(crew)


func _step_captures(delta: float) -> void:
	for peer in _captures.keys():
		if not _captures.has(peer):
			continue   # two held the same ship, the other one just took it
		var k: Dictionary = _captures[peer]
		var c = crew.get(peer)
		var s = ships.get(k.ship)
		if c == null or c.get("dead", 0.0) > 0.0 or s == null or not (s.alive or Hulk.is_wreck(s)) or c.walk != k.ship or not avatar_pos.has(peer):
			_stop_capture(peer, "", "the enemy in your %s is gone. It is still yours")
			continue
		if s.team == c.team and s.alive:
			_stop_capture(peer, "")   # a teammate took it already
			continue
		var at := Interior.tile_center(Interior.seat_tile(s, "helm"))
		var me: Vector3 = avatar_pos[peer][1]
		if Vector2(at.x - me.x, at.z - me.z).length() > Interior.REACH * 1.5 or Interior.tile_of(me).y != Interior.seat_tile(s, "helm").y:
			_stop_capture(peer, "TAKE STOPPED: you left the %s. Go back and press {man}" % Clarity.brain_word(s), "the enemy left your %%s's %s. It is still yours" % Clarity.brain_word(s))
			continue
		var why := capture_block(s, c.team)
		if why != "":
			if Hulk.is_wreck(s):
				_stop_capture(peer, "TAKE STOPPED: " + ("another team is aboard. Kill them, then press {man} again" if others_aboard(s, c.team) > 0 else Hulk.take_line(s, c.team)))
			elif why == STILL_ABOARD:   # who, and that they woke in the medbay, is not told (vision, 29 Dec)
				_stop_capture(peer, ABOARD_AGAIN, "your crew is back aboard your %%s. Hold the %s" % Clarity.brain_word(s))
			else:
				_stop_capture(peer, why, "your %s is still yours")
			continue
		if person_stun(peer) > 0.0:
			continue   # a stun pauses it and costs nothing (vision 24 Dec); capture_hud pauses its clock too
		k.t = float(k.t) + delta
		if float(k.t) >= Defs.CAPTURE_HOLD:
			_capture_ship(s, peer)


## The flip: s becomes `peer`'s team's ship, they sit in its cockpit.
func _capture_ship(s: Node, peer: int) -> void:
	var team: int = crew[peer].team
	var old: int = s.team
	var name: String = s.display_name()
	var was_wreck := Hulk.is_wreck(s)
	if was_wreck:
		Hulk.revive(self, s)
	for p in _captures.keys():
		if int(_captures[p].ship) == s.ship_id:
			_captures.erase(p)
			crew[p].erase("capture")
	# Its old fleet slot is lost like a destroyed ship (no refund, G 7 Dec):
	# a skirmish rebuilds it for the old team as it would a wreck.
	# (A wreck's slot was queued when it died.)
	if not was_wreck and not economy and not match_rules and not tutorial and not s.has_meta("lab_crew"):
		_rebuild_queue.append({"team": old, "design": s.design_name, "slot": s.get_meta("slot", 0), "at": _time + Defs.SHIP_REBUILD_TIME})
	s.set_meta("slot", -1)
	s.remove_meta("bots_gone")
	# The dead drones stay dead: the new owners get no free crew with it.
	s.drones_down = PackedStringArray(s.seats())
	CrewDrones.taken(s)
	if match_rules and not economy:
		match_rules.spares.erase(s.ship_id)
	s.locked_doors = {}
	if economy:
		# Economy's side (cargo stays, value logs, spares/parked, both teams told).
		economy.capture(s, team, "wreck" if was_wreck else "captured")
	elif old == team:
		_warn_team(team, "SHIP BACK", "%s flies for you again. Broken parts still need repairs" % name)
	else:
		_ship_team.rpc(s.ship_id, team)
		log_event("ship_captured", {"ship": name, "from": old, "to": team, "why": "captured"})
		_warn_team(team, "CAPTURED", "%s is ours now. Broken parts still need repairs" % name)
		_warn_team(old, "SHIP LOST", "%s was taken from you by %s" % [name, Clarity.TEAM_NAMES[team % 4]])
	if was_wreck:
		_wreck_taken.rpc(s.ship_id)
	if BotBoard.is_bot(self, peer):
		BotBoard.took(self, peer, s)
	elif not FieldPost.is_post(s):   # a post has no seat to take: you stay on your feet
		_put_in_seat(peer, s.ship_id, "helm")
		crew[peer]["home"] = -1
	_sync_crew.rpc(crew)


@rpc("authority", "call_local", "reliable")
func _wreck_taken(ship_id: int) -> void:
	if ships.has(ship_id):
		ships[ship_id].set_meta("tolled", null)   # it can be lost again
		Hulk.recolour(ships[ship_id])


## A ship changes hands (capture). Everyone repaints it (same as a claimed find).
@rpc("authority", "call_local", "reliable")
func _ship_team(ship_id: int, team: int) -> void:
	var s = ships.get(ship_id)
	if s == null:
		return
	s.set_team(team)


## Where whoever left was: who (their name) -> {team, own, home, seat}. A friend who
## comes back under the same name gets the old team and ship (QA round 48).
var places_of: Dictionary = {}


func _old_place(peer: int) -> Dictionary:
	var who := str(Net.players.get(peer, ""))
	var old: Dictionary = places_of.get(who, {})
	places_of.erase(who)
	return old


## Back aboard the ship you left, if it still flies: to your seat, or on foot
## when somebody has taken it. Never to the stick of a mate's ship.
func _back_aboard(peer: int, seat: String) -> bool:
	var s = ships.get(crew[peer].get("own", 0))
	if s == null or not s.alive or s.team != crew[peer].team or s.design.get("base", false) or _boarded_block(s):
		return false
	if economy:
		economy.send_rocks(peer)
	if seat != "" and seat in s.seats() and not seat_taken(s.ship_id, seat):
		_put_in_seat(peer, s.ship_id, seat)
	else:
		var t := Interior.seat_tile(s, "helm")
		_put_on_foot(peer, s.ship_id, Interior.open_spot(s, t, Interior.tile_center(t)))
	return true


func _remove_crew(peer: int) -> void:
	if crew.has(peer) and Net.names.has(peer):
		places_of[Net.names[peer]] = {"team": crew[peer].team, "own": int(crew[peer].get("own", 0)), "home": int(crew[peer].get("home", -1)),
			"seat": crew[peer].seat if crew[peer].ship == int(crew[peer].get("own", 0)) else ""}
	_drop_brought(peer)
	offers.erase(peer)
	crew.erase(peer)
	_sync_crew.rpc(crew)


func seat_taken(ship_id: int, seat: String) -> bool:
	for p in crew:
		if crew[p].ship == ship_id and crew[p].seat == seat:
			return true
	return false


## The first working medbay of a ship or base, -1 = none.
func _station_part(s: Node) -> int:
	for i in s.types.size():
		if Defs.family(s.types[i]) == "medbay" and s.hp[i] > 0.0 and not s.ghost[i]:
			return i
	return -1


## Ships in the order a player is put back into them: the very ship they last
## sat in, then its fleet slot (a rebuilt one), then the rest, so a respawn
## never swaps your class silently. Yard ships all share one slot (QA r19, R1).
func _seat_order(peer: int) -> Array:
	var team: int = crew[peer].team
	var own: int = crew[peer].get("own", 0)
	var home: int = crew[peer].get("home", -1)
	var rank := func(i: int) -> int:
		if ships[i].team != team:
			return 2
		return 0 if i == own else (1 if home >= 0 and ships[i].get_meta("slot", 0) == home else 2)
	var out: Array = []
	for k in 3:
		out += _sorted_ship_ids().filter(func(i): return rank.call(i) == k)
	return out


func _seat_anywhere(peer: int) -> bool:
	var team: int = crew[peer].team
	# Economy (G): respawn in the base; from there the player picks a spare
	# ship or joins a teammate's crew (shipyard panel, Y).
	if economy:
		for b in economy.team_bases(team):
			var bm := _station_part(b)
			if bm >= 0:
				var bc: Vector3i = b.cells[bm]
				_put_on_foot(peer, b.ship_id, Interior.tile_center(Interior.nearest_walkable(b, Vector3i(bc))))
				return true
	var order := _seat_order(peer)
	for seat_rank in DesignLib.SEAT_ORDER:
		for id in order:
			var s = ships[id]
			if s.team == team and s.alive and seat_rank in s.seats() and not seat_taken(id, seat_rank) \
					and not s.design.get("base", false) and not _boarded_block(s) \
					and not (seat_rank == "helm" and not s.has_family("thruster")):  # base guns are manned by walking there; nobody pilots a base
				_put_in_seat(peer, id, seat_rank)
				return true
	# All seats taken: wake up inside, at the first friendly medbay.
	for id in _sorted_ship_ids():
		var s = ships[id]
		var sm := _station_part(s)
		if s.team == team and s.alive and sm >= 0 and not _boarded_block(s):
			var c: Vector3i = s.cells[sm]
			_put_on_foot(peer, id, Interior.tile_center(Interior.nearest_walkable(s, Vector3i(c))))
			return true
	# No medbay either (one-seat shuttles): aboard your own ship on foot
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
	if team_out(int(crew[peer].team)):
		return   # they watch: no way back into a body
	if ships.has(ship_id) and not ships[ship_id].design.get("base", false):
		crew[peer]["home"] = ships[ship_id].get_meta("slot", 0)
		crew[peer]["own"] = ship_id   # the ship you last sat in (yard prints all share slot 0)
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
			notify_peer(peer, "You still hold %d %s" % [held - back, "battery" if held - back == 1 else "batteries"])
		log_event("battery_return", {"peer": peer, "n": back, "kept": held - back})
	if ships.has(ship_id):
		ships[ship_id].stun.erase(seat)   # whoever was stunned here has gone; you are not
	crew[peer].ship = ship_id
	crew[peer]["last_ship"] = ship_id
	crew[peer].seat = seat
	if seat == "helm" and ships.has(ship_id) and BotBoard.person(crew[peer]):
		ships[ship_id].set_meta("flew", peer)   # whose ship it is, once it is a wreck (Hulk.whose)
	if ships.has(ship_id) and (ships[ship_id].has_meta("dense") or ships[ship_id].has_meta("warhead")):
		FabGear.person_sits(ships[ship_id], seat, peer, self)
		_shells_switched.rpc(ship_id, FabGear.pack(ships[ship_id]), 0)
	crew[peer].walk = 0   # (sitting down heals nothing: that is the medbay's, vision 23 Dec)
	if crew[peer].get("item", {}).get("kind", "") == "extinguisher":
		crew[peer]["item"] = {}   # it goes back into its cabinet


func _put_on_foot(peer: int, ship_id: int, local: Vector3) -> void:
	if team_out(int(crew[peer].team)):
		return
	crew[peer].ship = 0
	crew[peer].seat = ""
	crew[peer].walk = ship_id
	if ships.has(ship_id) and ships[ship_id].team == crew[peer].team:
		crew[peer]["last_ship"] = ship_id   # yours, never the ship you board
	elif ships.has(ship_id):
		ships[ship_id].set_meta("boarded_at", Interior.tile_of(local))   # the room the ALARM names (BotFix)
	avatar_pos[peer] = [ship_id, local, 0.0]
	_place_avatar.rpc(peer, ship_id, local)


## Host: everybody of a team that is out leaves the body where it is, seated, on
## foot, outside, in a pod or aboard an enemy (specs/team-out-plan.md). What they
## carried is lost as after a death. `out` = done; last_ship stays for the view.
func _leave_bodies() -> void:
	if match_rules == null or match_rules.out.is_empty():
		return
	var gone := false
	for peer: int in crew.keys():
		var c: Dictionary = crew[peer]
		if c.get("out", false) or not team_out(int(c.team)):
			continue
		gone = true
		if _pods.has(peer):
			var p: Dictionary = _pods[peer]
			_pods.erase(peer)
			_pod_visual.rpc(peer, p.pos, p.team, false, int(p.get("sys", -1)))
		if BotBoard.is_bot(self, peer):
			if float(c.dead) <= 0.0:
				BotBoard.died(self, peer)
			c["out"] = true
			continue
		_stop_capture(peer, "", "the enemy in your %s is gone. It is still yours")
		if storage:
			storage.drop_hands(peer)
		if float(c.dead) <= 0.0:
			Respawn.died(self, peer)   # notes the ship they were with
		Respawn._clear(c)
		for k in ["pod", "eva", "stun", "drone_told", "cause", "ended", "then", "designing"]:
			c.erase(k)
		c.merge({"ship": 0, "walk": 0, "seat": "", "carry": 0, "item": {}, "dead": 0.0, "out": true}, true)
		evas.erase(peer)
		avatar_pos.erase(peer)
	if gone:
		_sync_crew.rpc(crew)


## `cause`: why a crew member died on their own (not with their ship), as a
## plain key the HUD's death head turns into words (HUD thread + vision,
## 23 Dec): air, fire, room_hit, radiation, shot:PEER, suit_air,
## outside_hit, blown_hit, pod_shot, pod_rock, pod_shield, pod_missed. "" = unknown:
## the head then says only YOU DIED, never a guess. A ship death sets its
## own cause after this.
## A boarder fell: everybody of that ship's crew reads it for a moment
## (WalkHud, vision 24 Dec: one was shot and nothing said so).
@rpc("authority", "call_local", "reliable")
func _boarder_down(ship_id: int) -> void:
	var me: Dictionary = crew.get(multiplayer.get_unique_id(), {})
	if controller != null and controller.walk_hud != null and ships.has(ship_id) and Hulk.ours(ships[ship_id], int(me.get("team", -1))) \
			and ship_id in [int(me.get("walk", 0)), int(me.get("ship", 0))]:
		controller.walk_hud.down_until = _time + 2.0


func _kill(peer: int, cause := "") -> void:
	var on = ships.get(int(crew[peer].get("walk", 0)))
	if on != null and on.team != crew[peer].team and on.wreck < 0.0:
		_boarder_down.rpc(on.ship_id)
	if BotBoard.is_bot(self, peer):
		return BotBoard.died(self, peer)
	if storage:
		storage.drop_hands(peer)   # what they carried is lost
	Skill.burst(self, peer)
	var fell = ships.get(int(crew[peer].get("walk", 0)))
	if fell != null and fell.alive and avatar_pos.has(peer) and avatar_pos[peer][0] == fell.ship_id and not fell.has_meta("erased") \
			and not Skill.race(crew[peer]).has("blast"):   # a Zoltan leaves only light
		_floor_heard.rpc("crew_fall", fell.ship_id, avatar_pos[peer][1])
	var sat = ships.get(int(crew[peer].get("ship", 0)))
	if sat != null and sat.alive and fell == null and crew[peer].get("seat", "") != "" and cause != "left" and not sat.has_meta("erased") \
			and not Skill.race(crew[peer]).has("blast"):   # at a station as on foot (vision, 29 Dec)
		_floor_heard.rpc("crew_fall", sat.ship_id, Interior.tile_center(Interior.seat_tile(sat, crew[peer].seat)), true)
	Respawn.died(self, peer)
	crew[peer].dead = Defs.RESPAWN_TIME
	crew[peer].erase("ended")
	crew[peer].erase("then")
	crew[peer].erase("cause")   # the last death's cause is not this one's (a ship death sets it after this)
	if cause != "":
		crew[peer]["cause"] = cause
	crew[peer].ship = 0
	crew[peer].seat = ""
	crew[peer].walk = 0
	crew[peer].hp = Skill.top_hp(crew[peer])
	crew[peer].carry = 0
	Skill.died(crew[peer])
	if crew[peer].get("item", {}).get("kind", "") == "extinguisher":
		crew[peer]["item"] = {}   # it goes back into its cabinet
	crew[peer].erase("pod")
	crew[peer].erase("eva")
	crew[peer].erase("stun")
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
	if not crew.has(peer) or crew[peer].dead > 0.0 or person_stun(peer) > 0.0 or team_out(int(crew[peer].team)):
		return
	var s = ships.get(ship_id)
	if s == null or not s.alive or s.team != crew[peer].team:
		return
	Respawn.look(self)
	var may := Respawn.change(self, peer, s)
	if may.st == "walk":
		Respawn.go_over(self, peer, s, seat)
		_sync_crew.rpc(crew)
		return
	var no := Respawn.change_line(may, s)
	if no != "":
		refuse_peer(peer, no)
		_sync_crew.rpc(crew)   # their page did not know it yet
		return
	if seat == "crew" and match_rules and match_rules.is_base(s):
		# Into your Outpost on foot: only from a ship docked at it.
		var from = ships.get(crew[peer].get("ship", 0) if crew[peer].get("ship", 0) != 0 else crew[peer].get("walk", 0))
		if not match_rules.can_walk_in(from, s):
			refuse_peer(peer, "Dock at your Outpost to walk in.")
			return
	take_place(peer, s, seat)


## Host: peer is in ship s now, at that seat or on foot ("crew").
func take_place(peer: int, s: Node, seat: String) -> void:
	var ship_id: int = s.ship_id
	var was := Respawn.aboard(self, peer)
	if seat == "crew":
		# G 2026-12-10: an extra player is never a downside. With every seat
		# taken (a one-seat shuttle) you still come aboard on foot: repair,
		# carry, board, or go out the hatch to scavenge.
		var t := Interior.seat_tile(s, "helm")
		_put_on_foot(peer, ship_id, Interior.open_spot(s, t, Interior.tile_center(t)))
		_changed_ship(peer, was, s)
		_sync_crew.rpc(crew)
		return
	if not seat in s.seats() or seat_taken(ship_id, seat):
		return
	_put_in_seat(peer, ship_id, seat)
	_changed_ship(peer, was, s)
	_sync_crew.rpc(crew)


## Host: a player took a seat in another ship than the one they were in. The
## rest of the team hears once that nobody flies the one they left; not of a ship
## at the dock, where empty ones lie anyway.
func _changed_ship(peer: int, was: Node, now: Node) -> void:
	if was == now or Respawn.is_base(now):
		return
	Respawn.changed_ship(self, peer)
	var said := _left_empty(peer, was)
	for p in crew:
		if said != "" and p != peer and crew[p].team == was.team and BotBoard.person(crew[p]):
			notify_peer(p, said)


## What the team hears of the ship `peer` just left for another, "" = nothing.
func _left_empty(peer: int, was: Node) -> String:
	if was == null or not was.alive or was.team != crew[peer].team or Respawn.is_base(was) or seat_taken(was.ship_id, "helm") \
			or economy != null and economy.docked_base(was) != null:
		return ""
	var aboard := crew.values().any(func(c): return was.ship_id in [int(c.get("ship", 0)), int(c.get("walk", 0))] and float(c.get("dead", 0.0)) <= 0.0)
	return "%s: %s" % [was.display_name(), "nobody at the helm" if aboard else "stands empty"]


@rpc("authority", "call_local", "reliable")
func _sync_crew(data: Dictionary) -> void:
	crew = data
	_crew_at = Defs.game_time()
	# A client offers its own ship once the host has it as crew (net review:
	# a timer could fire before a slow load got its crew entry).
	if not _pick_sent and not multiplayer.is_server() and crew.has(multiplayer.get_unique_id()):
		_pick_sent = true
		_send_my_pick()


## A player opens or closes the builder over the match (MatchBuilder): only
## that they design is told, and whether they changed something in the last
## 30 s. The crew list says it; their seat is held but not manned.
@rpc("any_peer", "reliable")
func set_designing(on: bool, editing: bool) -> void:
	if not multiplayer.is_server():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	if crew.has(peer):
		crew[peer]["designing"] = on
		crew[peer]["editing"] = on and editing
		_sync_crew.rpc(crew)


@rpc("any_peer", "unreliable_ordered")
func submit_input(ship_id: int, seat: String, input: Dictionary) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if peer == 0:
		peer = 1
	if not crew.has(peer) or crew[peer].ship != ship_id or crew[peer].seat != seat:
		return
	var s = ships.get(ship_id)
	if s:
		input["by"] = peer   # whose count "volley" is: it stays with them, whatever seat they take
		s.inputs[seat] = input


# --- Crew on foot -----------------------------------------------------------------

## peer -> [ship_id, local_pos, yaw]; the owner reports it, everyone draws it.
var avatar_pos: Dictionary = {}
var _avatars: Dictionary = {}       # peer -> Node3D
var _pistol_cd: Dictionary = {}


func _sender() -> int:
	var p := multiplayer.get_remote_sender_id()
	return 1 if p == 0 else p


## Seconds this person is still stunned (vision 23 Dec: the stun hits the
## person, not the seat; they can't act and can't stand up). Every peer.
func person_stun(peer: int) -> float:
	return float(crew.get(peer, {}).get("stun", 0.0))


func stun_person(peer: int, secs: float) -> void:
	if Skill.race(crew[peer]).has("steady"):   # Slug: only their own screen says so (vision, 28 Dec)
		if _time - float(_shrugged.get(peer, -INF)) > 1.0:   # one blast may reach them twice
			_small_to(peer, Skill.STEADY_LINE)
		_shrugged[peer] = _time
		return
	crew[peer]["stun"] = maxf(person_stun(peer), secs)
	_crew_dirty = true


var _crew_dirty := false
var _shrugged := {}   # peer -> when a stun last passed them by


func _step_stuns(delta: float) -> void:
	if _crew_dirty and multiplayer.is_server():
		_crew_dirty = false
		_sync_crew.rpc(crew)
	for peer in crew:
		if crew[peer].has("stun"):
			crew[peer].stun -= delta
			if crew[peer].stun <= 0.0:
				crew[peer].erase("stun")


## Who asks to do something; -1 (nobody) while they are stunned.
func _actor() -> int:
	var p := _sender()
	return -1 if person_stun(p) > 0.0 else p


@rpc("any_peer", "reliable")
func request_stand() -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	if c == null or c.ship == 0 or not ships.has(c.ship):
		return
	if SeatSwap.answer(self, peer):
		return
	stand_beside(peer)
	_sync_crew.rpc(crew)


var seat_asks := {}    # host: [asker, asked] -> when (SeatSwap)
var last_input := {}   # host: peer -> when they last touched anything


## Somebody is there: key, button or mouse (their controller, now and then).
@rpc("any_peer", "reliable")
func still_here() -> void:
	if multiplayer.is_server():
		last_input[_sender()] = _time


func stand_beside(peer: int) -> void:
	var c: Dictionary = crew[peer]
	var s = ships[c.ship]
	# Stand up inside, next to the seat's console.
	var local := Interior.tile_center(Interior.seat_tile(s, c.seat)) + Vector3(0.9, 0, 0.9)
	if not Interior.can_stand(s, local):
		local = Interior.tile_center(Interior.seat_tile(s, c.seat))
	_put_on_foot(peer, c.ship, local)


@rpc("any_peer", "reliable")
func request_sit() -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	if c == null or c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
		return
	var s = ships[c.walk]
	var seat := nearest_free_seat(s, avatar_pos[peer][1])
	# An abandoned ship (galaxy find) is yours once you sit in its cockpit.
	if economy and economy.finds and economy.finds.is_find(s) and seat == "helm":
		economy.finds.claim(s, c.team)
	if s.wreck >= 0.0:
		if seat == "helm":
			_start_capture(peer, s)   # nobody flies a wreck, but it can be taken
		return
	if s.team != c.team:
		if seat == "helm":
			_start_capture(peer, s)
		return
	if seat != "":
		_put_in_seat(peer, s.ship_id, seat)
		_sync_crew.rpc(crew)
	else:
		SeatSwap.ask(self, peer, s, avatar_pos[peer][1])


## The free station nearest to where you stand, within reach ("" = none).
## F always takes the one you stand closest to (QA: next to gunner 1 it used
## to seat you as pilot).
func nearest_free_seat(s: Node, local: Vector3) -> String:
	var best := ""
	var best_d := Interior.REACH
	var deck := Interior.tile_of(local).y
	for seat in ["helm"] if s.wreck >= 0.0 and FieldPost.is_post(s) else s.seats():
		# Only stations on your own deck (QA r4: at a ladder F seated you at
		# the gun on the deck above).
		if Interior.seat_tile(s, seat).y != deck:
			continue
		var center := Interior.tile_center(Interior.seat_tile(s, seat))
		var d := Vector2(center.x - local.x, center.z - local.z).length()
		if d <= best_d and not seat_taken(s.ship_id, seat) and not s.seat_gone(seat):
			best_d = d
			best = seat
	return best


@rpc("any_peer", "unreliable_ordered")
func avatar_state(ship_id: int, local: Vector3, yaw: float, job := "") -> void:
	var peer := _sender()
	if crew.has(peer) and crew[peer].walk == ship_id and not (person_stun(peer) > 0.0 and avatar_pos.has(peer)):
		if multiplayer.is_server() and (_stopped_by_seal(peer, ship_id, local) or _stopped_by_lock(peer, ship_id, local)):
			return
		avatar_pos[peer] = [ship_id, local, yaw, job]


# A LOCKED door and its own crew: the host counts Defs.LOCK_PASS for whoever
# leans on it, lets them through once, and puts back anyone who did not wait.
var _lock_wait: Dictionary = {}   # peer -> [ship_id, door, since when, let through]


@rpc("any_peer", "reliable")
func ask_pass(ship_id: int, k: Vector4i) -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var s = ships.get(ship_id)
	if s == null or not crew.has(peer) or s.team != crew[peer].team or not s.door_locked(k) or not _at_door(peer, ship_id, k):
		return
	if _lock_wait.has(peer) and _lock_wait[peer][0] == ship_id and _lock_wait[peer][1] == k:
		_lock_wait[peer][3] = false   # asked again: answer again, the count stands
		return
	_lock_wait[peer] = [ship_id, k, _time, false]


func _at_door(peer: int, ship_id: int, k: Vector4i) -> bool:
	var at: Array = avatar_pos.get(peer, [0, Vector3.ZERO])
	var mid := Interior.door_mid(k)
	return at[0] == ship_id and Interior.tile_of(at[1]).y == k.y and Vector2(mid.x - at[1].x, mid.z - at[1].z).length() <= Interior.REACH


func _step_lock_waits() -> void:
	for peer in _lock_wait.keys():
		var w: Array = _lock_wait[peer]
		if not ships.has(w[0]) or not crew.has(peer) or crew[peer].walk != w[0] or not _at_door(peer, w[0], w[1]):
			_lock_wait.erase(peer)
		elif not w[3] and _time - float(w[2]) >= Defs.LOCK_PASS:
			w[3] = true
			if peer == multiplayer.get_unique_id():
				_lock_opens(w[1])
			elif multiplayer.get_peers().has(peer):
				_lock_opens.rpc_id(peer, w[1])


@rpc("authority", "reliable")
func _lock_opens(k: Vector4i) -> void:
	if controller:
		controller.lock_opens(k)


## Host: does this step go through a LOCKED door of their own without the wait?
func _stopped_by_seal(peer: int, ship_id: int, local: Vector3) -> bool:
	var was: Array = avatar_pos.get(peer, [0, Vector3.ZERO])
	var s = ships.get(ship_id)
	if s == null or was[0] != ship_id or not RoomSeal.stops(s, Interior.tile_of(was[1]), Interior.tile_of(local)):
		return false
	_place_avatar.rpc(peer, ship_id, was[1])
	return true


## Another race, asked for in the Esc menu (RacePanel). Host.
@rpc("any_peer", "reliable")
func change_race(r: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var why := Skill.change_block(self, peer)
	if why != "":
		refuse_peer(peer, "RACE", why)
		return
	Skill.become(self, peer, r)


## Crystal (RoomSeal): close the room this player stands in.
@rpc("any_peer", "reliable")
func close_room() -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	if c == null or not Skill.race(c).has("seal") or c.walk == 0 or not avatar_pos.has(peer) or _time < float(_seal_ready.get(peer, 0.0)):
		return
	var s = ships.get(c.walk)
	var part := RoomSeal.room_at(s, Interior.tile_of(avatar_pos[peer][1])) if s else -1
	if part < 0:
		refuse_peer(peer, "NO ROOM HERE", "stand in a room, a corridor cannot be closed")
		return
	_seal_ready[peer] = _time + RoomSeal.COOL
	log_event("room_closed", {"peer": peer, "ship": s.display_name(), "type": s.types[part]})
	_seal_room.rpc(s.ship_id, part, peer)


var _seal_ready: Dictionary = {}   # host: peer -> when they can again
var sensed: Dictionary = {}        # Skill.sensed, the Slug's sight (this player)
var _sense_in := 0.0
var seal_wait := 0.0               # this player's own seconds until they can again


@rpc("authority", "call_local", "reliable")
func _seal_room(ship_id: int, part: int, peer: int) -> void:
	if ships.has(ship_id):
		RoomSeal.start(ships[ship_id], part, int(crew.get(peer, {}).get("team", -1)))
	if peer == multiplayer.get_unique_id():
		seal_wait = RoomSeal.COOL


## Every peer: the light of a Zoltan who just died (Skill.burst has the harm).
@rpc("authority", "call_local", "unreliable")
func _race_burst(ship_id: int, local: Vector3, team: int) -> void:
	if ships.has(ship_id):
		RaceBurst.light(ships[ship_id], local, team)
		_floor_heard("zoltan_burst", ship_id, local)


## Every peer.
func _step_seals(delta: float) -> void:
	_sense_in -= delta
	if _sense_in <= 0.0:
		_sense_in = Skill.SENSE_SECS
		sensed = Skill.sensed(self, multiplayer.get_unique_id())
	seal_wait = maxf(0.0, seal_wait - delta)
	for id in ships:
		if not ships[id].seal_left.is_empty():
			RoomSeal.note(self, ships[id])
			RoomSeal.part_ways(self, ships[id], delta)
			RoomSeal.step(ships[id], delta)


func _stopped_by_lock(peer: int, ship_id: int, local: Vector3) -> bool:
	var was: Array = avatar_pos.get(peer, [0, Vector3.ZERO])
	var s = ships.get(ship_id)
	if s == null or was[0] != ship_id or s.locked_doors.is_empty():
		return false
	var a := Interior.tile_of(was[1])
	var b := Interior.tile_of(local)
	if a == b or a.y != b.y or absi(a.x - b.x) + absi(a.z - b.z) != 1 or not s.door_locked(Interior.door_key(a, b)):
		return false
	var k := Interior.door_key(a, b)
	var w: Array = _lock_wait.get(peer, [0, k, 0.0, false])
	if w[0] == ship_id and w[1] == k and w[3]:
		_lock_wait.erase(peer)
		return false
	_place_avatar.rpc(peer, ship_id, was[1])
	return true


## The job a walking crew member is doing, as their client reports it:
## {} or {"kind", "label", "frac"} (shown as their pose and a small bar).
var _dev_work_v: Variant = null
var _dev_work: String:
	get:
		if _dev_work_v == null:
			_dev_work_v = ""
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--shot-work="):
					_dev_work_v = a.trim_prefix("--shot-work=")
		return _dev_work_v


## The body's work pose for the R job the HUD names (vision rule: the job
## the HUD names is the job the body shows; one pose, one job).
static func work_pose(job: String) -> String:
	return {"repair": "reach", "breach": "seal"}.get(job, "work")


## A fire or breach one tile away counts as work once it is in reach (the
## HUD's R job), not only the tile under your feet.
static func fixing_here(s: Node, tile: Vector3i, part: int, hud_kind: String) -> bool:
	return s.fires.has(tile) or s.breaches.has(tile) or part >= 0 or hud_kind in ["fire", "breach", "repair"]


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


var _fix_hold := {}   # host: peer -> what their hold of R began (FixHold.step)


## R (fix): repair, fight fire, seal a breach, mend a door; on an enemy
## ship sabotage. One physics tick of holding R. Hauling is USE (use_item).
@rpc("any_peer", "unreliable")
func work(ship_id: int, module: int, delta: float, hold := 0) -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	var s = ships.get(ship_id)
	if c == null or s == null or c.walk != ship_id or not avatar_pos.has(peer):
		return
	var local: Vector3 = avatar_pos[peer][1]
	var yaw: float = avatar_pos[peer][2]
	delta = minf(delta, 0.1)
	# Fire, then breach, then a broken door, then the part (G's FIX order).
	# Hazards first: a breach in a room with no machine in reach still seals.
	var ours := Hulk.ours(s, c.team)
	if hold > 0:   # one hold, one job (vision, 24 Dec)
		if not _fix_hold.has(peer):
			_fix_hold[peer] = {}
		if FixHold.step(_fix_hold[peer], hold, s, local, yaw, ours, module).is_empty():
			return
	var fix := Skill.rate(c, "fix")
	if ours and Hazards.work(s, local, delta * fix, c.get("item", {}).get("kind", "") == "extinguisher", yaw):
		Skill.earn(self, peer, "fix", delta * Skill.PER_SEC)
		return
	# A boarder at a charge defuses it, also beside a locked door: the HUD names
	# that job first, and the clock runs (QA r21: R broke the door instead).
	if s.team != c.team and module >= 0 and module < s.cells.size() and s.types[module] == "charge" and s.hp[module] > 0.0 \
			and Interior.in_reach(s, local, module):
		ShipSystems.defuse(s, module, delta, self)
		return
	var job := Interior.fix_job(s, local, yaw, ours)   # among door and part, what you face
	if job.has("door") and _work_door(c, s, job.door, local, delta * (fix if ours else Skill.rate(c, "fight"))):
		Skill.earn(self, peer, "fix" if ours else "fight", delta * Skill.PER_SEC)
		return
	# A probe or a hot array needs no damaged part beside you: `module` is only
	# the part to mend, -1 on a whole ship (QA r20: neither job could be done).
	if ours and ShipSystems.crew_work(s, local, delta * fix):
		Skill.earn(self, peer, "fix", delta * Skill.PER_SEC)
		return
	if module < 0 or module >= s.cells.size() or not Interior.in_reach(s, local, module):
		return
	var had: float = s.hp[module]
	if ours:
		var anew: bool = s.ghost[module]
		var whole: bool = s.hp[module] >= s.max_hp[module]
		fix *= RefitYard.hand(s, module, peer)
		s.heal_module(module, Defs.REPAIR_RATE * delta * fix * Hulk.mend_rate(s, c.team), c.team)
		if anew and not s.ghost[module]:
			_by_hand[Vector2i(s.ship_id, module)] = true
		if not whole and s.hp[module] >= s.max_hp[module] and _by_hand.erase(Vector2i(s.ship_id, module)):
			_hand_built.rpc(s.ship_id, module)
		Skill.earn_mend(self, peer, s, module, had, minf(Defs.REPAIR_RATE * delta * fix * Hulk.mend_rate(s, c.team), s.max_hp[module]), delta)
	else:
		s.damage_module(module, Defs.SABOTAGE_RATE * delta * Skill.rate(c, "fight"), 0.0, self)
		if had > 0.0:
			Skill.earn(self, peer, "fight", delta * Skill.PER_SEC)


## USE (G), one physics tick while held (first tick = the press): pick up,
## put down, plug in (Interior.use_action decides what). Boarders take a
## Core out of a vault the same way.
@rpc("any_peer", "unreliable")
func use_item(ship_id: int, delta: float, first: bool) -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	var s = ships.get(ship_id)
	if c == null or s == null or c.walk != ship_id or not avatar_pos.has(peer):
		return
	var local: Vector3 = avatar_pos[peer][1]
	delta = minf(delta, 0.1)
	if match_rules:
		for i in s.cells.size():
			if s.types[i] == "vault" and Interior.in_reach(s, local, i) \
					and (s.team != c.team or Interior.use_action(s, local, c, crew, peer).is_empty()) and match_rules.boarder_work(peer, s, i, delta):
				return
	if not Hulk.ours(s, c.team):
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
		"shut_down":
			Hulk.shut_down(self, s, peer)
		"plug":
			var t: String = Defs.family(s.types[m])
			if s.has_method("cell_sink_add"):
				s.cell_sink_add(m)
			elif Defs.MODULES[t].has("weapon"):
				s.fuel = minf(100.0, s.fuel + Defs.CELL_POWER)
			elif t == "shield":
				s.shield_power = minf(100.0, s.shield_power + Defs.CELL_POWER)
			elif t == "pod":
				s.load_pods()
			c.carry = maxi(0, int(c.get("carry", 0)) - 1)
			log_event("cell_delivered", {"peer": peer, "to": t})
			Skill.earn(self, peer, "carry", Skill.PER_LOAD)
		"take_cell":
			if c.get("item", {}).get("kind", "") == "extinguisher":
				c["item"] = {}   # stowed back in its cabinet
			if int(c.get("carry", 0)) >= Skill.arms(c):
				return
			if s.has_method("cell_source_take") and not s.cell_source_take(m):
				return
			c.carry = int(c.get("carry", 0)) + 1
		"take_ext":
			c["item"] = {"kind": "extinguisher", "n": 1, "ship": s.ship_id, "from": m}
		"drone_start":
			if BayDrones.start(self, s, m):
				c.carry = maxi(0, int(c.get("carry", 0)) - 1)
		"drone_back":
			BayDrones.call_back(s, m)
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
			if Defs.family(s.types[m]) != "cargo":   # out of a store and back in is no work
				Skill.earn(self, peer, "carry", Skill.PER_LOAD)
	_sync_crew.rpc(crew)


@rpc("any_peer", "reliable")
func shoot_crew(target: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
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
	if t.get("covered", false):
		return   # still under the loading cover: cannot be hurt
	_hand_shot_fx.rpc(c.walk, (avatar_pos[peer][1] as Vector3) + Vector3(0, 1.1, 0), (avatar_pos[target][1] as Vector3) + Vector3(0, 1.0, 0), c.team, target, peer)
	t.hp -= Defs.PISTOL_DAMAGE * Skill.rate(c, "fight")
	Skill.earn(self, peer, "fight", Skill.PER_HIT)
	log_event("crew_shot", {"by": peer, "target": target, "hp": t.hp})
	if t.hp <= 0.0:
		log_event("crew_killed", {"by": peer, "target": target})
		_kill(target, "shot:%d" % peer)
	_sync_crew.rpc(crew)


var _crew_sync_clock := 0.0
var _door_hurt: Dictionary = {}   # [ship_id, Vector4i] -> 0..1 broken (host)
var _door_hit: Dictionary = {}    # same key -> when a boarder last worked it (host)
var _door_told: Dictionary = {}   # same key -> its owners were told
var _door_rate: Dictionary = {}  # [ship_id, Vector4i] -> how fast its breaker works (Skill)
var _door_fix: Dictionary = {}  # [ship_id, Vector4i] -> repair progress (host)


## Doors under R: boarders hack through a closed door in reach; the crew
## mend a broken one. Returns true if the press went to a door.
func _work_door(c: Dictionary, s: Node, k: Vector4i, local: Vector3, delta: float) -> bool:
	var state: int = s.doors.get(k, Interior.DOOR_OPEN)
	var key := [s.ship_id, k]
	if not Hulk.ours(s, c.team) and state == Interior.DOOR_CLOSED:
		var locked: bool = s.door_locked(k)
		if locked and not _door_told.has(key):
			_door_told[key] = true
			_warn_team(s.team, "BOARDERS AT THE %s DOOR" % _behind_door(s, k, local), "through in %d s" % ceili(Defs.LOCK_BREAK / Skill.rate(c, "fight") * (1.0 - _door_hurt.get(key, 0.0))))
		_door_hurt[key] = _door_hurt.get(key, 0.0) + delta / (Defs.LOCK_BREAK if locked else Defs.DOOR_HP / Defs.SABOTAGE_RATE)
		_door_hit[key] = _time
		_door_rate[key] = Skill.rate(c, "fight")   # the countdown everyone reads
		if _door_hurt[key] >= 1.0:
			_set_door(s, k, Interior.DOOR_BROKEN)
			_door_hurt.erase(key)
			_door_hit.erase(key)
			_door_told.erase(key)
			log_event("door_broken", {"ship": s.display_name(), "locked": locked})
		_show_door_work(s, k)
		return true
	if s.team == c.team and state == Interior.DOOR_CLOSED and _door_hurt.has(key) and not door_attacked(s, k):
		# Never while a boarder is at it: that would be an endless hold.
		_door_hurt[key] -= delta / Defs.DOOR_FIX_TIME
		if _door_hurt[key] <= 0.0:
			_door_hurt.erase(key)
			_door_told.erase(key)
		_show_door_work(s, k)
		return true
	if Hulk.ours(s, c.team) and state == Interior.DOOR_BROKEN:
		_door_fix[key] = _door_fix.get(key, 0.0) + delta / Defs.DOOR_FIX_TIME
		if _door_fix[key] >= 1.0:
			_door_fix.erase(key)
			_set_door(s, k, Interior.DOOR_CLOSED)
		return true
	return false


## Is a boarder breaking door k right now?
func door_attacked(s: Node, k: Vector4i) -> bool:
	return _time - float(_door_hit.get([s.ship_id, k], -9.0)) < 0.5


## The room a boarder at `local` gets into through door k.
func _behind_door(s: Node, k: Vector4i, local: Vector3) -> String:
	var ts: Array = Interior.door_tiles(k)
	var t: Vector3i = ts[1] if Interior.tile_center(ts[0]).distance_to(local) < Interior.tile_center(ts[1]).distance_to(local) else ts[0]
	var on: Array = Interior.tiles(s).get(t, [])
	return Interior.place_name(s.types[on[0]]) if not on.is_empty() else "NEXT"


## What everyone sees of door k's damage; sent in steps of 2 %.
func _show_door_work(s: Node, k: Vector4i) -> void:
	var key := [s.ship_id, k]
	var now: Array = [int(_door_hurt.get(key, 0.0) * 50.0) * 2, float(_door_rate.get(key, 1.0)) if door_attacked(s, k) else false]
	if s.door_work.get(k, [0, false]) == now:
		return
	var d: Dictionary = s.door_work.duplicate()
	if now == [0, false]:
		d.erase(k)
	else:
		d[k] = now
	s.door_work = d


## Host, every tick: a boarder who let go is no longer breaking it.
func _step_door_work() -> void:
	for key in _door_hit.keys():
		var s = ships.get(key[0])
		if s == null or not door_attacked(s, key[1]):
			_door_hit.erase(key)
			if s != null:
				_show_door_work(s, key[1])


## Lock (shut and bolt) or unlock (shut) door k: at the door or from the
## control room. Not while a boarder is breaking it.
@rpc("any_peer", "reliable")
func lock_door(ship_id: int, k: Vector4i, on: bool) -> void:
	if not multiplayer.is_server():
		return
	var c = crew.get(_actor())
	var s = ships.get(ship_id)
	if c == null or s == null or s.team != c.team or s.wreck >= 0.0 or not s.doors.has(k) or Interior.is_hatch(k) or s.doors[k] == Interior.DOOR_BROKEN:
		return
	if not _may_work_door(_actor(), s, k):
		return
	if on and door_attacked(s, k):
		refuse_peer(_actor(), "BOARDERS ARE BREAKING THIS DOOR: shoot them, it cannot be locked now")
		return
	_set_door(s, k, Interior.DOOR_CLOSED)
	if on:
		var lk: Dictionary = s.locked_doors.duplicate()
		lk[k] = true
		s.locked_doors = lk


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
	var c = crew.get(_actor())
	var s = ships.get(ship_id)
	if c == null or s == null or not Hulk.ours(s, c.team) or not s.doors.has(k) or s.doors[k] == Interior.DOOR_BROKEN:
		return
	if not _may_work_door(_actor(), s, k):
		return
	if s.door_locked(k) and c.get("seat", "") != "control":
		return   # at the door a lock is held open, not tapped
	if c.get("seat", "") == "control" and s.doors[k] == Interior.DOOR_CLOSED and not s.door_locked(k) and not Interior.is_hatch(k):
		lock_door(ship_id, k, true)   # the panel goes round: closed, LOCKED, open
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


## One key, one meaning: switch what a gun (your seat's, normal or dense
## shells) or the fabricator you stand at (warhead or seed) uses.
@rpc("any_peer", "reliable")
func switch_shells() -> void:
	if not multiplayer.is_server():
		return
	var c = crew.get(_actor())
	var s = ships.get(c.get("ship", 0)) if c != null else null
	var w = ships.get(c.get("walk", 0)) if c != null else null
	if w != null and w.team == c.team and avatar_pos.has(_sender()):
		for i in w.types.size():
			if Fabricator.is_fab(w, i) and Interior.in_reach(w, avatar_pos[_sender()][1], i):
				var j := Fabricator.state(w, i)
				if Fabricator.switch(w, i):
					_shells_switched.rpc(w.ship_id, FabGear.pack(w), _sender())
				elif j.get("kind", "") == Fabricator.STRANGE:
					refuse_peer(_sender(), "First take out what the fabricator makes now, then switch")
				return
	if s == null or str(c.get("seat", "")) == "":
		return
	if economy and economy.war.press(s, c.seat, _sender()):
		return
	FabGear.switch_seat(s, c.seat)
	_shells_switched.rpc(s.ship_id, FabGear.pack(s), _sender())


@rpc("authority", "call_local", "reliable")
func _shells_switched(ship_id: int, gear: Array, by: int) -> void:
	var s = ships.get(ship_id)
	if s == null:
		return
	if not multiplayer.is_server():
		FabGear.unpack(s, gear)   # at once, not with the next snapshot
	if by == multiplayer.get_unique_id():
		if controller:
			controller.unsay_shells()
		Sfx.ui("load_switch", Sfx.level("load_switch") + 4.0)   # ui() takes 4 off


## Lockdown: LOCKS every door, or opens them all if they are all locked
## already. Door control is the defenders' edge (FTL), but only from a
## manned control room (G answer 28).
@rpc("any_peer", "reliable")
func lockdown(ship_id: int) -> void:
	if not multiplayer.is_server():
		return
	var c = crew.get(_actor())
	var s = ships.get(ship_id)
	if c == null or s == null or s.team != c.team or not _may_work_door(_actor(), s, null):
		return
	var all_locked := true
	for k in s.doors:
		if s.doors[k] != Interior.DOOR_BROKEN and not s.door_locked(k) and not Interior.is_hatch(k):
			all_locked = false
	var d: Dictionary = s.doors.duplicate()
	for k in d:
		if d[k] != Interior.DOOR_BROKEN:
			# Outer hatches only ever get shut by a lockdown, never opened.
			d[k] = Interior.DOOR_CLOSED if Interior.is_hatch(k) else (Interior.DOOR_OPEN if all_locked else Interior.DOOR_CLOSED)
	s.doors = d
	# Outer hatches have no lock (forcing one takes as long anyway), and a
	# door boarders are breaking stays as it is.
	var lk := {}
	if not all_locked:
		for k in d:
			if d[k] == Interior.DOOR_CLOSED and not Interior.is_hatch(k) and (s.door_locked(k) or not door_attacked(s, k)):
				lk[k] = true
	s.locked_doors = lk
var _pickup: Dictionary = {}   # peer -> seconds spent taking a cell
var _pickup_key: Dictionary = {}   # peer -> "do:module" of the hold in progress


## Fire and thin air hurt crew inside (host).
## Host: a hit on part `module` hurts everyone standing in it (G 2026-12-10,
## FTL: even when the part holds). PROVISIONAL amount Defs.CREW_IMPACT_DAMAGE.
func crew_impact(s: Node, module: int) -> void:
	if not multiplayer.is_server() or MatchRules.arm_spares(s, module):
		return
	var cells: Array = s.cells_of(module)
	for peer in crew.keys():
		var c = crew[peer]
		if c.get("walk", 0) != s.ship_id or not avatar_pos.has(peer) or c.get("dead", 0.0) > 0.0:
			continue
		if Interior.tile_of(avatar_pos[peer][1]) in cells and not c.get("covered", false):
			c.hp -= Defs.CREW_IMPACT_DAMAGE
			if c.hp <= 0.0:
				log_event("crew_killed", {"by": "impact", "target": peer})
				_kill(peer, "room_hit")
	_sync_crew.rpc(crew)


## Host: one person loses `amount` health; `cause` as in _kill.
func hurt_person(peer: int, amount: float, cause: String) -> void:
	var c = crew[peer]
	c.hp -= amount
	_crew_dirty = true
	if c.hp <= 0.5:
		log_event("crew_killed", {"by": cause, "target": peer})
		_kill(peer, cause)


func _hurt_crew_inside(delta: float) -> void:
	var changed := false
	for peer in crew:
		var c = crew[peer]
		if c.walk == 0 and str(c.get("seat", "")) != "" and ships.has(c.ship):
			changed = _hurt_seated(peer, c, ships[c.ship], delta) or changed
			continue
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
			eva_start(peer, wp + out * 1.5, vs.velocity + out * Eva.BLOWN_OUT_SPEED, vs)
			evas[peer]["blown"] = true
			changed = true
			continue
		var suited: bool = vs.wreck >= 0.0 and Hulk.breathe(vs, c, avatar_pos[peer][1], delta)
		if vs.wreck >= 0.0 and Hulk.suit(c) < Eva.AIR_SECS:
			changed = true   # the suit's bar
		elif c.has("suit"):
			c.erase("suit")
		var dmg: float = Hazards.crew_damage(vs, avatar_pos[peer][1], avatar_job(peer).get("kind", "") == "fire", suited, c)
		var heal := _medbay_heal_at(ships[c.walk], avatar_pos[peer][1])
		if heal > 0.0 and vs.alive and vs.team == c.team and c.hp < Skill.top_hp(c):
			c.hp = minf(Skill.top_hp(c), c.hp + heal * delta)
			changed = true
		if c.has("eyes"):   # just woken (Respawn.EYES)
			c.eyes -= delta
			if c.eyes <= 0.0 or suited:
				c.erase("eyes")
			dmg = 0.0
		if dmg > 0.0 and not c.get("covered", false):
			c.hp -= dmg * delta
			if tutorial and tutorial.safe():
				c.hp = maxf(c.hp, Defs.CREW_HP * 0.25)   # Flight School: you can't die before the exam
			changed = true
			if c.hp <= 0.0:
				log_event("crew_killed", {"by": "hazard", "target": peer})
				_kill(peer, Hazards.crew_death_cause(ships[c.walk], avatar_pos[peer][1]))
	_crew_sync_clock += delta
	if changed and _crew_sync_clock > 0.25:
		_crew_sync_clock = 0.0
		_sync_crew.rpc(crew)


## Fire and no air hurt at a station as they do on foot (vision 23 Dec).
## True = the health changed.
func _hurt_seated(peer: int, c: Dictionary, s: Node, delta: float) -> bool:
	if not s.alive or c.get("dead", 0.0) > 0.0 or c.get("covered", false):
		return false
	var at := Interior.tile_center(Interior.seat_tile(s, c.seat))
	var dmg: float = Hazards.crew_damage(s, at, false, false, c)
	if dmg <= 0.0:
		return false
	c.hp -= dmg * delta
	if tutorial and tutorial.safe():
		c.hp = maxf(c.hp, Defs.CREW_HP * 0.25)
	if c.hp <= 0.0:
		log_event("crew_killed", {"by": "hazard", "target": peer})
		_kill(peer, Hazards.crew_death_cause(s, at))
	return true


## Crew HP per second a working medbay heals at this spot (0 = none here).
func _medbay_heal_at(s: Node, local: Vector3) -> float:
	var best := 0.0
	for i in Interior.tiles(s).get(Interior.tile_of(local), []):
		if s.hp[i] > 0.0:
			best = maxf(best, float(Defs.MODULES[s.types[i]].get("heal", 0.0)))
	return best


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

## Start floating outside at a world point (host). `from` is the ship left
## behind: the suit is in its system (space-local: systems share coordinates,
## so a suit must never be seen, shot or let in from another system).
func eva_start(peer: int, pos: Vector3, vel: Vector3, from: Node = null) -> void:
	var c = crew.get(peer)
	if c == null:
		return
	var suit := Hulk.suit(c) if Hulk.is_wreck(from) else Eva.AIR_SECS   # no fresh air aboard a wreck
	c.erase("suit")
	c.walk = 0
	c.ship = 0
	c.seat = ""
	c["eva"] = true
	c["out_of"] = from.ship_id if from != null and from.team == c.team else 0   # whose crew is told
	avatar_pos.erase(peer)
	var sys := -1
	if galaxy:
		sys = galaxy.ship_system(from) if from != null else galaxy.system_of(pos)
	evas[peer] = {"pos": pos, "vel": vel, "want": Vector3.ZERO, "air": suit, "team": c.team, "sys": sys,
		"from": from.ship_id if from != null and from.team == c.team else 0}
	log_event("eva_out", {"peer": peer})
	_sync_crew.rpc(crew)


## E on a hatch of your own ship: through the airlock, outside (no venting).
@rpc("any_peer", "reliable")
func eva_exit() -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	if c == null or c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
		return
	var s = ships[c.walk]
	var k = Eva.hatch_here(s, avatar_pos[peer][1])
	if k == null or not Hulk.ours(s, c.team):
		return
	# E held while coming in must not throw you straight back out.
	if _time - float(c.get("eva_in_at", -99.0)) < 1.0:
		return
	c["hatch_at"] = [s.ship_id, k, _time]   # interiors show the airlock cycle
	board_heard.rpc("eva_out", s.ship_id, avatar_pos[peer][1], peer, 0.0)
	eva_start(peer, Eva.hatch_outside(s, k), s.velocity, s)


## Walking on through an open door to a lost room of your own ship: outside, as
## from a hatch, only nothing holds the air behind you (vision, 25 Dec). Also out
## of an enemy ship: whoever came in by a hole can leave by it.
@rpc("any_peer", "reliable")
func eva_step_out() -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	if c == null or c.get("dead", 0.0) > 0.0 or c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer) or person_stun(peer) > 0.0:
		return
	var s = ships[c.walk]
	if not Hulk.ours(s, c.team) and match_rules and match_rules.core_on(peer) >= 0:
		return   # their Core in your arms: it goes to your ship from the hole, not out with you (crew, 28 Dec)
	var near := Hazards.STEP_OUT + 0.6   # the walker's own screen is a step ahead
	var way: Array = Hazards.way_out(s, avatar_pos[peer][1], near) if Hulk.ours(s, c.team) else Eva.climb_out(s, avatar_pos[peer][1], near)
	if way.is_empty() or _time - float(c.get("eva_in_at", -99.0)) < 1.0:
		return
	var at: Vector3 = Interior.tile_center(way[1]) + Vector3(0, Interior.BODY_Y, 0)
	board_heard.rpc("step_out", s.ship_id, avatar_pos[peer][1], peer, 0.0)
	eva_start(peer, s.global_transform * (s.interior.transform * at) if s.interior else s.global_transform * at, s.velocity, s)


@rpc("any_peer", "unreliable_ordered")
func eva_steer(dir: Vector3) -> void:
	var e = evas.get(_sender())
	if e != null:
		e.want = dir.limit_length(1.0)


## R held outside: mend the plate in reach (EvaMend). Said again and again
## while the key is down; the host lets go when it falls silent.
@rpc("any_peer", "unreliable")
func eva_mend() -> void:
	if multiplayer.is_server():
		var e = evas.get(_sender())
		if e != null:
			e["mend_t"] = _time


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
	var ways: Array = Eva.entries(self, e.team, e.pos, Eva.ENTER_DIST, int(e.get("sys", -1)))
	if ways.is_empty():
		return
	var w: Dictionary = ways[0]
	if w.ship.sealed.has(w.tile):
		refuse_peer(peer, "CRYSTAL WALL", "nobody gets in for %d s" % ceili(w.ship.seal_left.get(w.ship.sealed[w.tile], 0.0)))
		return
	if not Hulk.ours(w.ship, e.team) and w.hatch and not e.has("forcing"):
		# G 2026-12-10: boarding by an enemy hatch takes a long, visible
		# forced entry; you cannot fight back meanwhile. Defenders are told
		# when it STARTS. Finishes in Eva.step, then comes back here.
		var secs: float = Eva.FORCE_TIME * float(Eva.FORCE_RACE_MULT.get(str(crew[peer].get("race", "")), 1.0)) / Skill.rate(crew[peer], "fight")
		e["forcing"] = {"ship": w.ship.ship_id, "key": w.key, "t": 0.0, "need": secs}
		_warn_team(w.ship.team, "BOARDERS AT THE %s HATCH" % Interior.alarm_room(w.ship, w.tile), "in within %d s, shoot them outside" % ceili(secs))
		log_event("hatch_forcing", {"peer": peer, "ship": w.ship.display_name()})
		return
	if e.has("forcing") and float(e.forcing.t) < float(e.forcing.need):
		return   # still working the hatch
	if Hulk.is_wreck(w.ship):
		crew[peer]["suit"] = float(e.air)
	evas.erase(peer)
	crew[peer].erase("eva")
	crew[peer]["eva_in_at"] = _time
	var land := Interior.tile_center(w.tile)
	if not Interior.can_stand(w.ship, land):
		land = Interior.open_spot(w.ship, w.tile, land)
	if w.hatch and w.ship.team == e.team:
		crew[peer]["hatch_at"] = [w.ship.ship_id, w.key, _time]   # airlock cycle in
	_put_on_foot(peer, w.ship.ship_id, land)
	board_heard.rpc("eva_in" if w.hatch else "step_in", w.ship.ship_id, land, peer, 0.0)
	log_event("eva_in", {"peer": peer, "ship": w.ship.display_name(), "hatch": w.hatch})
	if not Hulk.ours(w.ship, e.team):
		# An enemy came in by hand: the hatch is left open (the room vents
		# until someone shuts it) and the defenders are told where.
		if w.hatch and w.ship.doors.get(w.key, Interior.DOOR_CLOSED) == Interior.DOOR_CLOSED:
			_set_door(w.ship, w.key, Interior.DOOR_OPEN)
		_warn_team(w.ship.team, "BOARDERS IN THE %s" % Interior.alarm_room(w.ship, w.tile), "in through a %s" % ("hatch" if w.hatch else "hole"))
		log_event("boarded_by_hand", {"peer": peer, "ship": w.ship.display_name(), "hatch": w.hatch})
	_sync_crew.rpc(crew)


## Hold E by a wreck outside: gather one armful of its scrap (G: "broken off
## stuff should be harvestable").
@rpc("any_peer", "reliable")
func eva_take_scrap(stop := false) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	if stop:
		if galaxy and galaxy.phenomena:
			galaxy.phenomena.traps.let_go(peer)
		return
	var e = evas.get(peer)
	var c = crew.get(peer)
	if e == null or c == null or Economy.current == null:
		return
	var w: Dictionary = Eva.wreck_near(e.pos, int(e.get("sys", -1)))
	if w.is_empty():
		_eva_empty_trap(peer, e, c)
		return
	var pool: Dictionary = w.pool
	var item: Dictionary = c.get("item", {})
	var best := ""
	for m in pool:
		if Items.KINDS.has(m) and (item.is_empty() or item.get("kind", "") == m) and (best == "" or pool[m] > pool[best]):
			best = m
	if best == "":
		return
	var cap := Items.per_hand(best) * Skill.arms(c)
	var have: float = float(item.get("n", 0.0))
	var n := minf(minf(float(pool[best]), Items.per_hand(best)), cap - have)
	if n <= 0.0:
		return
	pool[best] = float(pool[best]) - n
	c["item"] = {"kind": best, "n": have + n, "ship": 0, "from": -1}
	log_event("eva_scrap", {"peer": peer, "kind": best, "n": n})
	_sync_crew.rpc(crew)


## Host: a suit beside an antimatter trap, once per held second.
func _eva_empty_trap(peer: int, e: Dictionary, c: Dictionary) -> void:
	if galaxy == null or galaxy.phenomena == null:
		return
	var t: Array = galaxy.phenomena.traps.near(e.pos, int(e.get("sys", -1)), Traps.REACH)
	if t.is_empty():
		galaxy.phenomena.traps.let_go(peer)
	elif galaxy.phenomena.traps.take(peer, t[0], c, Eva.SCRAP_TIME):
		log_event("trap_piece", {"peer": peer, "left": galaxy.phenomena.traps.left(t[0])})
		_sync_crew.rpc(crew)


func eva_dies(peer: int, cause := "") -> void:
	if cause == "outside_hit" and evas.get(peer, {}).get("blown", false):
		cause = "blown_hit"   # they were inside a moment ago: say how they got out
	evas.erase(peer)
	var c = crew.get(peer)
	if c:
		c.erase("eva")
		_kill(peer, cause)
		_sync_crew.rpc(crew)


func _broadcast_evas(delta: float) -> void:
	_eva_clock += delta
	if _eva_clock < 1.0 / 20.0:
		return
	_eva_clock = 0.0
	var view := {}
	for peer in evas:
		var fz = evas[peer].get("forcing")
		view[peer] = [evas[peer].pos, evas[peer].team, evas[peer].air, -1.0 if fz == null else float(fz.t) / float(fz.need), int(evas[peer].get("sys", -1))]
		var job: Dictionary = evas[peer].get("mend", {})
		if not job.is_empty():
			view[peer].append([job.ship, job.part, job.why == ""])
		var line: Dictionary = evas[peer].get("hook", {})
		if not line.is_empty():
			if view[peer].size() == 5:
				view[peer].append([])
			view[peer].append([line.ship, line.cut])
	_eva_sync.rpc(view)


@rpc("authority", "call_local", "unreliable_ordered")
func _eva_sync(view: Dictionary) -> void:
	_eva_view = view


## Every peer: suited figures outside.
func _update_eva_nodes() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for peer in _eva_nodes.keys():
		if not _eva_view.has(peer) or _other_race(_eva_nodes[peer], peer):
			_eva_nodes[peer].queue_free()
			_eva_nodes.erase(peer)
	for peer in _eva_view:
		var v: Array = _eva_view[peer]
		var a: Node3D = _eva_nodes.get(peer)
		if a == null:
			a = _make_avatar(peer, int(v[1]))
			add_child(a)
			_eva_nodes[peer] = a
		# Space-local: only suits in the system this peer draws.
		a.visible = in_view_system(int(v[4]) if v.size() > 4 else -1)
		var to: Vector3 = v[0]
		var d := to - a.position
		a.position = a.position.lerp(to, 0.5) if d.length() < 6.0 else to
		if Vector2(d.x, d.z).length() > 0.05:
			a.rotation.y = lerp_angle(a.rotation.y, atan2(-d.x, -d.z), 0.2)
		# Forcing an enemy hatch: working pose and a big bar everyone sees.
		var force: float = float(v[3]) if v.size() > 3 else -1.0
		var body: Node3D = a.get_node_or_null("Body")
		if body:
			var job: Array = v[5] if v.size() > 5 else []
			RoomArt.crew_pose(body, "work" if force >= 0.0 or not job.is_empty() else "idle", 0.0, Time.get_ticks_msec() / 1000.0)
			_mend_light(a, job)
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


## Someone mending the hull: turned to the plate, a torch on it and a small
## steady light that others see from a fighting distance; now and then a few sparks.
func _mend_light(a: Node3D, job: Array) -> void:
	var glow: Node3D = a.get_node_or_null("MendLight")
	var s: Node = ships.get(job[0]) if not job.is_empty() else null
	if s == null or not is_instance_valid(s) or job[1] >= s.types.size():
		if glow:
			glow.queue_free()
		return
	var plate: Vector3 = s.global_transform * s.cell_pos(job[1])
	var to := plate - a.global_position
	if Vector2(to.x, to.z).length() > 0.3:
		a.rotation.y = atan2(-to.x, -to.z)
	if glow == null:
		glow = MeshInstance3D.new()
		glow.name = "MendLight"
		var q := QuadMesh.new()
		q.size = Vector2.ONE * 1.6
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		var g := GradientTexture2D.new()
		g.fill = GradientTexture2D.FILL_RADIAL
		g.fill_from = Vector2(0.5, 0.5)
		g.fill_to = Vector2(1.0, 0.5)
		g.gradient = Gradient.new()
		g.gradient.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1.0, 0.85, 0.6, 0.35), Color(1, 0.8, 0.5, 0)])
		g.gradient.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
		m.albedo_texture = g
		m.billboard_keep_scale = true
		m.render_priority = 20   # after the hull's own see-through layers
		q.material = m
		glow.mesh = q
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var torch := OmniLight3D.new()
		torch.omni_range = 7.0
		torch.light_energy = 1.6
		torch.light_color = Color(1.0, 0.93, 0.8)
		glow.add_child(torch)
		a.add_child(glow)
	glow.position = a.global_basis.inverse() * (to.limit_length(1.1))
	# From afar it keeps its size on the screen, so a working figure is seen
	# at a fighting distance (vision: at 150 m); beyond 210 m it shrinks.
	var cam: Camera3D = controller._range.main_cam() if controller and controller.get("_range") else get_viewport().get_camera_3d()
	var d: float = cam.global_position.distance_to(glow.global_position) if cam else 0.0
	glow.scale = Vector3.ONE * clampf(d / 60.0, 1.0, 3.5)
	# ... in front of the hull it lights, not half inside it.
	if cam and d > 30.0:
		glow.global_position += (cam.global_position - glow.global_position) / d * 2.0
	glow.visible = bool(job[2])
	if glow.visible and Clarity.damage_fx and randf() < 0.12:
		ArtFx.sparks(_fx_root, glow.global_position, 3, 3.0, 0.35, -to.normalized(), 60.0, 0.4)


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
	var peer := _actor()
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
	var peer := _actor()
	var c = crew.get(peer)
	if c == null or c.walk == 0 or not ships.has(c.walk) or not avatar_pos.has(peer):
		return
	var home = ships[c.walk]
	if home.team != c.team:
		return
	var bay := -1
	for i in Interior.tiles(home).get(Interior.tile_of(avatar_pos[peer][1]), []):
		if home.types[i] == "pod" and home.hp[i] > 0.0:
			bay = i
	if bay >= 0 and not home.is_online(bay):
		refuse_peer(peer, "POD", "No Command Points for the pod bay: the pilot must free CP (P) or more crew come aboard")
		return
	if bay < 0 or not home.pod_ready(bay) or not home.pod_back(bay, _time):
		return
	if OutDrones.pod_shut(home, bay):
		_tile_notice_to(peer, "POD", PodSight.NO_WAY)
		return
	# Aimed and fired (G 2026-12-09): the pod leaves along the boarder's aim
	# (or at the locked target if no aim came with the click).
	if aim.length() < 0.1:
		var t = ships.get(home.target_id)
		aim = (t.global_position - home.global_position) if t else -home.global_basis.z
	Cloak.end(home, self, "a boarding pod")
	_launch(peer, c, home, bay, aim.normalized())


## The boarder steers the flying pod toward where they look (world dir).
@rpc("any_peer", "unreliable_ordered")
func steer_pod(dir: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var p = _pods.get(_sender())
	if p != null and dir.length() > 0.1:
		p.want = dir.normalized()




## A base or post of a team is hit: each of its people reads where. In the same
## system "here, 180 m" (vision, 28 Dec: "in Senniri" stood there while you were
## in Senniri), no side, for the words stand still while the ship turns.
func _warn_base(b: Node, who: String, away: String) -> void:
	for q in crew:
		var c: Dictionary = crew[q]
		if c.team != b.team:
			continue
		var s: Node = ships.get(int(c.get("ship", 0)), ships.get(int(c.get("walk", 0))))
		var near: bool = s != null and s != b and same_system(s, b)
		_warn_team(b.team, who, "here, " + Clarity.metres(s.global_position.distance_to(b.global_position)) if near else "here" if s == b else away, func(p): return p == q)


## The people of its team aboard ship s, who flies it first. Every peer.
func people_on(s: Node) -> Array:
	var out: Array = crew.keys().filter(func(q: int) -> bool:
		var c: Dictionary = crew[q]
		return c.team == s.team and c.get("dead", 0.0) <= 0.0 and s.ship_id in [int(c.get("ship", 0)), int(c.get("walk", 0))] and Net.players.has(q) and not BotBoard.is_bot(self, q))
	out.sort_custom(func(a: int, b: int) -> bool: return crew[a].seat == "helm" and crew[b].seat != "helm")   # ("x as int > y" is an error in the game: two aboard under fire)
	return out


## Its name in a line for the whole team: "BEN'S GLEANER", empty "YOUR GLEANER".
func ship_whose(s: Node) -> String:
	var who := people_on(s)
	return "%s %s" % ["YOUR" if who.is_empty() else str(Net.players[who[0]]).to_upper() + "'S", s.mark_name().to_upper()]


## A ship of the team is shot at, empty or with a friend aboard, and `more` others
## beside it. Who is aboard or near sees it. A friend in another system: said, without
## the bell, for nobody gets there in time (vision, 29 Dec).
func warn_ship(s: Node, more := 0) -> void:
	var there := people_on(s)
	for q in crew:
		var c: Dictionary = crew[q]
		if c.team != s.team or q in there:
			continue
		var on: Node = ships.get(int(c.get("ship", 0)), ships.get(int(c.get("walk", 0))))
		var here: bool = on != null and same_system(on, s)
		if here and not there.is_empty() and on.global_position.distance_to(s.global_position) < Defs.FIGHT_SIGHT:
			continue
		_warn_team(s.team, ship_whose(s) + TopPlates.SHIP_HIT,
			ship_place(s, q) + ("" if more == 0 else TopPlates.MORE % more), func(p): return p == q)
		if here or there.is_empty():
			news_to(s.team, "base_blow", 1, q)


## Where ship s is, for person q of its team. Every peer.
func ship_place(s: Node, q: int) -> String:
	var base: Node = economy.docked_base(s)
	var c: Dictionary = crew.get(q, {})
	var on: Node = ships.get(int(c.get("ship", 0)), ships.get(int(c.get("walk", 0))))
	var at := "at the dock" if base != null else "here" if people_on(s).is_empty() else ""
	if on == null or not same_system(on, s):
		var away: String = "in %s" % galaxy.system(galaxy.ship_system(s)).name
		return at + " " + away if base != null else away
	return at if on == base else at + (", " if at != "" else "") + Clarity.metres(on.global_position.distance_to(s.global_position))


## Nobody shoots at it any more: the line goes for whoever has not read it yet.
func ship_safe(team: int, ship: String) -> void:
	for q in crew:
		if crew[q].team == team:
			if q == multiplayer.get_unique_id():
				_ship_safe(ship)
			elif multiplayer.get_peers().has(q):
				_ship_safe.rpc_id(q, ship)


@rpc("authority", "reliable")
func _ship_safe(ship: String) -> void:
	if controller:
		controller.plates.unsay_ship(ship)


## For the maps of its team: which of its ships are shot at now (meta "ship_hit").
func ships_hit(team: int, ids: Array) -> void:
	for q in crew:
		if crew[q].team == team:
			if q == multiplayer.get_unique_id():
				_ships_hit(ids)
			elif multiplayer.get_peers().has(q):
				_ships_hit.rpc_id(q, ids)


@rpc("authority", "reliable")
func _ships_hit(ids: Array) -> void:
	for s in ships.values():
		s.set_meta("ship_hit", s.ship_id in ids)


func _warn_team(team: int, who: String, text: String, whom := Callable()) -> void:
	if team_out(team):
		return   # its people watch: nothing is theirs to do
	for q in crew:
		if crew[q].team == team and (not whom.is_valid() or whom.call(q)):
			if q == multiplayer.get_unique_id():
				_tile_notice(who, text)
			elif multiplayer.get_peers().has(q):   # not dev/test stand-ins
				_tile_notice.rpc_id(q, who, text)


func _launch(peer: int, c: Dictionary, home: Node, bay: int, dir: Vector3) -> void:
	home.pod_left(bay, _time)
	_pods[peer] = PodFlight.start(self, home, bay, dir)
	_pods[peer].merge({"hp": Defs.POD_HP, "team": c.team, "life": Defs.POD_FUEL_TIME}, true)
	var start: Vector3 = _pods[peer].pos
	c.walk = 0
	c.ship = 0
	c.seat = ""
	c["pod"] = home.ship_id
	avatar_pos.erase(peer)
	log_event("pod_launched", {"peer": peer, "from": home.display_name()})
	# Everyone near sees it coming: the enemy crews get the alarm.
	for id in ships:
		var s = ships[id]
		if Hulk.boardable(s, c.team) and s != home and same_space(s, home) and s.global_position.distance_to(start) < Defs.POD_RANGE * 1.5:
			_warn_team(s.team, "BOARDING POD INCOMING", "")
			break
	_sync_crew.rpc(crew)
	_pod_visual.rpc(peer, start, c.team, true, int(_pods[peer].sys))
	board_heard.rpc("pod_launch", home.ship_id, home.cell_pos(bay), peer, 0.0)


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
		var met := PodFlight.step(self, p, delta)
		match str(met.get("end", "")):
			"":
				_pod_pos.rpc(peer, p.pos)
			"rock":
				_pod_dies(peer, p, "rock")
			"shield":   # a healthy shield faces the pod: it breaks up, the boarder dies
				log_event("pod_bounced", {"peer": peer, "on": met.ship.display_name()})
				_impact.rpc(met.at, IMPACT_SHIELD, 0, p.team, "", met.ship.ship_id, -1, 0.0, false)
				_pod_dies(peer, p, "shield")
			"hull":
				p["struck"] = met.part
				p["cell"] = met.cell
				_land_pod(peer, p, met.ship)


func _pod_dies(peer: int, p: Dictionary, why: String) -> void:
	_pods.erase(peer)
	_pod_visual.rpc(peer, p.pos, p.team, false, int(p.get("sys", -1)))
	_explode.rpc(p.pos, 1.5)
	log_event("pod_lost", {"peer": peer, "why": why})
	var c = crew.get(peer)
	if c:
		c.erase("pod")
		_kill(peer, {"shot_down": "pod_shot", "rock": "pod_rock", "shield": "pod_shield", "missed": "pod_missed"}.get(why, ""))
		_sync_crew.rpc(crew)


func _land_pod(peer: int, p: Dictionary, t: Node) -> void:
	_pods.erase(peer)
	_pod_visual.rpc(peer, p.pos, p.team, false, int(p.get("sys", -1)))
	var dir_local: Vector3 = t.global_basis.inverse() * (p.pos - t.global_position)
	var tile := Interior.edge_tile(t, dir_local)
	if p.has("cell"):
		# It lands in the room it struck.
		tile = Interior.nearest_walkable(t, Vector3i(p.cell))
	tile = RoomSeal.beside(t, tile)
	var b: Dictionary = t.breaches.duplicate()
	b[tile] = 0.0
	t.breaches = b
	crew[peer].erase("pod")
	_put_on_foot(peer, t.ship_id, Interior.tile_center(tile))
	_hit_fx_pod(p.pos)
	board_heard.rpc("pod_land", t.ship_id, Interior.tile_center(tile), peer, 0.0)
	log_event("pod_landed", {"peer": peer, "on": t.display_name()})
	_warn_team(t.team, "BOARDERS IN THE %s" % Interior.alarm_room(t, tile), "")
	_sync_crew.rpc(crew)


func _hit_fx_pod(pos: Vector3) -> void:
	_explode.rpc(pos, 1.2, true)


@rpc("authority", "call_local", "reliable")
func _pod_visual(peer: int, pos: Vector3, team: int, alive: bool, sys: int = -1) -> void:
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
	m.set_meta("sys", sys)
	m.visible = in_view_system(sys)
	if peer == multiplayer.get_unique_id():
		# Your own pod: no name tag over your course, and you see the way through it.
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color.a = 0.3
		mat.emission_energy_multiplier = 0.35
		_fx_root.add_child(m)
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
		m.visible = in_view_system(int(m.get_meta("sys", -1)))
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


## How far (screen px) a name tag must slide to be clear of the OUTSIDE and
## target windows: left or right, whichever is shorter; INF = hide it.
static func tag_slide(r: Rect2, cards: Array) -> float:
	for c: Rect2 in cards:
		if c.intersects(r):
			var left := c.position.x - 8.0 - r.end.x
			var right := c.end.x + 8.0 - r.position.x
			var d := left if absf(left) <= right else right
			return d if absf(d) <= r.size.x * 1.2 else INF
	return 0.0


static func same_deck(a: Node3D, b: Node3D) -> bool:
	return a.get_parent() == b.get_parent() and absf(a.position.y - b.position.y) < 1.5


## px a friend's name moves up off a boarder's, who is hand to hand with him:
## the two names lay on each other and neither could be read (28 Dec).
func _tag_over_foe(a: Node3D, r: Rect2) -> float:
	var mine := int(crew.get(multiplayer.get_unique_id(), {}).get("team", -1))
	if int(a.get_meta("team", -1)) != mine:
		return 0.0
	var top := INF
	for b: Node3D in _avatars.values():
		if is_instance_valid(b) and b != a and int(b.get_meta("team", -1)) != mine and b.has_meta("tag_at") and same_deck(a, b) and (b.get_meta("tag_at") as Rect2).intersects(r):
			top = minf(top, b.get_meta("tag_at").position.y)
	return 0.0 if top == INF else top - 2.0 - r.end.y


## px a name moves where it would stand on your own figure and read as yours
## (QA round 45, face to face at one step): under its figure's feet if that
## stands nearer to the camera, else over your head.
func _tag_aside(a: Node3D, cam: Camera3D, r: Rect2) -> float:
	var on = ships.get(int(crew.get(multiplayer.get_unique_id(), {}).get("walk", 0)))
	if on == null or on.interior == null or a.get_parent() != on.interior or controller == null or controller.get("_crew_overlay") == null:
		return 0.0
	var me: Node3D = _avatars.get(multiplayer.get_unique_id())
	var own: Rect2 = controller._crew_overlay._own_figure(on, cam)
	if not is_instance_valid(me) or me == a or not own.intersects(r) or not same_deck(a, me):
		return 0.0   # one under your floor stays hidden by it: his name stood in your room
	var feet := cam.unproject_position(a.global_position).y
	if feet < cam.unproject_position(me.global_position).y:
		return own.position.y - 4.0 - r.end.y
	return maxf(feet, own.end.y) + 4.0 - r.position.y


func _place_name_tag(a: Node3D) -> void:
	var tag: Label3D = a.get_node_or_null("NameTag")
	var cam := get_viewport().get_camera_3d()
	if tag == null or cam == null or cam.is_position_behind(tag.global_position):
		return
	var f: Font = tag.font if tag.font else ThemeDB.fallback_font
	var fw := f.get_string_size(tag.text, HORIZONTAL_ALIGNMENT_LEFT, -1, tag.font_size).x
	var at := cam.unproject_position(tag.global_position)
	# Over 4 m, not over one of its pixels: far from the middle of the map that step
	# is too small for the numbers, and names lay on each other (29 Dec).
	var per_px := (cam.unproject_position(tag.global_position + cam.global_basis.x * 4.0).x - at.x) / 4.0 * tag.pixel_size * tag.global_basis.get_scale().x
	if per_px <= 0.0:
		return
	var size := Vector2(fw, tag.font_size * 1.2) * per_px
	var move := _tag_aside(a, cam, Rect2(at - size / 2.0, size))
	tag.no_depth_test = move != 0.0
	move += _tag_over_foe(a, Rect2(at - size / 2.0 + Vector2(0, move), size))
	at.y += move
	tag.offset.y = -move / per_px
	a.set_meta("tag_at", Rect2(at - size / 2.0, size))   # guard
	var d := tag_slide(Rect2(at - size / 2.0, size), Clarity.card_windows)
	tag.offset.x = 0.0 if d == INF else d / per_px
	tag.modulate.a = 0.0 if d == INF else 1.0
	tag.outline_modulate.a = tag.modulate.a
	TeamSign.beside(tag, int(a.get_meta("team", -1)) if d != INF else -1)


func _update_avatars() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for id in ships:
		OutDrones.look(ships[id])
		if ships[id].interior and ships[id].interior.is_inside_tree():
			BayDrones.look(ships[id])
	for peer in _avatars.keys():
		if not is_instance_valid(_avatars[peer]):
			# It stood in a ship that is gone, and went with it. Kept, it would
			# stop every figure from being drawn for the rest of the match.
			_avatars.erase(peer)
			continue
		var c = crew.get(peer)
		var gone: bool = not is_instance_valid(_avatars[peer])   # went with its ship
		if gone or c == null or c.walk == 0 or not ships.has(c.walk) or _other_race(_avatars[peer], peer):
			if not gone:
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
			(a.get_node("NameTag") as Label3D).text = _tag_word(peer)   # on another ship it is somebody else to you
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
			# (A fire or breach on the next tile counts once it is in reach:
			# the R job the HUD names is the one the body shows.)
			var ov_kind: String = str(controller._crew_overlay.action.get("kind", "")) if controller._crew_overlay else ""
			fixing = fixing_here(s, tl, Interior.work_target(s, target, s.team == c.team, false, avatar_pos[peer][2]), ov_kind)
		# Footsteps: one take per stride really walked (step is how far the body
		# still has to go, it moves 0.4 of that a frame), about as often as the
		# legs swing; the repair tool loops while R works.
		var walked: float = a.get_meta("walked", 0.0) + step * 0.4
		if spd < 0.3:
			walked = maxf(walked, STRIDE * 0.7)   # the first step comes soon
		if walked > STRIDE:
			walked = 0.0
			if peer == multiplayer.get_unique_id():
				Sfx.play("footstep_metal", a.global_position)
			else:
				MateSound.foot(s, "mate_step" if c.has("bot") else "player_step", a.global_position, target)
		a.set_meta("walked", walked if step < 2.0 else 0.0)
		var hands: Dictionary = controller._crew_overlay.action if peer == multiplayer.get_unique_id() and controller and controller._crew_overlay else avatar_job(peer)
		HandSound.step(self, s, peer, a, Interior.tile_of(target), hands,
			fixing or peer != multiplayer.get_unique_id() and hands.get("kind", "") in ["repair", "fire", "breach", "sabotage"])
		a.rotation = Vector3(0, avatar_pos[peer][2], 0)
		if c.has("bot"):   # nothing in their hands
			RoomArt.crew_pose(a.get_node("Body"), "walk" if spd > 0.3 else "idle", spd, Time.get_ticks_msec() / 1000.0)
			a.visible = inside.detail >= 2
			var own: Array = avatar_pos.get(multiplayer.get_unique_id(), [0, Vector3.ZERO])
			FoeGhost.put(a.get_node("Body"), own[0] == c.walk and c.team != crew[multiplayer.get_unique_id()].team and FoeGhost.shows(own[1], target), Clarity.glow(c.team))
			_place_name_tag(a)
			continue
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
		# Broad figures step off a wall by as much as their shoulders need.
		var clear := a.basis.inverse() * Interior.stand_clear(s, target, a.rotation.y, CrewArt.GIRTH.get(body.get_meta("race", "human"), CrewArt.GIRTH.human))
		body.position.x = lerpf(body.position.x, clear.x, 0.3)
		body.position.z = lerpf(body.position.z, clear.z, 0.3)
		var now := Time.get_ticks_msec() / 1000.0
		var pose := "walk" if spd > 0.3 else "idle"
		var socket := "carry"
		var amount := -1.0
		var job: String = str(act.get("kind", "")) if fixing else ""
		var working := false
		if show == "repair_tool":
			# Hands-on (rooms-alive r2): into the panel at a part, low over
			# a breach; the plain tool pose otherwise (fire without a bottle).
			# Lift 2 (vision: only real work shows): the hands move (and at
			# a part the tip sparks) only while the job really moves forward:
			# HP rising, the fire shrinking, the patch closing. No parts,
			# done, blocked or a fire growing faster = the tool held still.
			working = work_moving(a, act)
			pose = work_pose(job) if working else "idle"
			socket = "hand_r"
		elif show == "extinguisher":
			# Spraying only while the fire really shrinks (same rule).
			working = fixing and work_moving(a, act)
			pose = "spray" if working else pose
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
		var core_of := core_on(peer)
		if core_of >= 0 and socket == "pile":   # the Core has the back, loads go in the arms
			socket = "carry"
			pose = "carry"
		_wear_core(body, core_of)
		if str(a.get_meta("socket", "")) != socket or held_node != prop:
			RoomArt.crew_hold(body, prop, socket)
			a.set_meta("socket", socket)
			a.set_meta("held_node", prop)
		RoomArt.crew_pose(body, pose, spd, now, amount)
		_tool_sparks(prop if show == "repair_tool" else null, working and job == "repair")
		# Basic scanners show rooms, not people.
		a.visible = inside.detail >= 2
		if peer != multiplayer.get_unique_id():
			_place_name_tag(a)


const STRIDE := 1.7   # metres between two footfalls

## Lift 2: does the job in `act` really move forward? True while its
## progress (act.frac: part HP share, or sabotage share) rose within the last
## WORK_CUE_HOLD game seconds for the same job. Remote crew report frac in
## steps of 0.01, so the hold bridges the gaps between steps.
const WORK_CUE_HOLD := 0.35

static func work_moving(a: Node, act: Dictionary, now := -1.0) -> bool:
	if now < 0.0:
		now = Defs.game_time()
	var key := "%s|%s" % [act.get("kind", ""), act.get("label", "")]
	var f := float(act.get("frac", -1.0))
	var last: Array = a.get_meta("work_seen", ["", -1.0])
	if str(last[0]) != key:
		a.set_meta("work_moved", -99.0)
	elif f > float(last[1]) + 0.00001:
		a.set_meta("work_moved", now)
	a.set_meta("work_seen", [key, f])
	return now - float(a.get_meta("work_moved", -99.0)) < WORK_CUE_HOLD


## Pale flecks at the repair tool's tip while the work moves (made once per
## tool, emitting toggled only on change).
func _tool_sparks(prop: Node3D, on: bool) -> void:
	if prop == null:
		return
	var sp: CPUParticles3D = prop.get_meta("work_sparks") if prop.has_meta("work_sparks") else null
	if sp == null:
		if not on:
			return
		sp = RoomArt.work_sparks()
		var box := CrewProps._aabb(prop, Transform3D())
		# The grip is the prop's origin: the tip is the far end of its
		# longest side.
		var ax := box.get_longest_axis_index()
		var tip := box.get_center()
		tip[ax] = box.end[ax] if absf(box.end[ax]) >= absf(box.position[ax]) else box.position[ax]
		sp.position = tip
		prop.add_child(sp)
		prop.set_meta("work_sparks", sp)
	if sp.emitting != on:
		sp.emitting = on


## This person has changed race since the figure was made: make a new one.
## Whose Core `peer` has on their back, -1 = none (every peer).
func core_on(peer: int) -> int:
	return match_rules.core_on(peer) if match_rules else int(crew.get(peer, {}).get("dev_core", -1))


## The Core on its carrier's back, in the colour of the team it belongs to
## (vision 24 Dec). It has its own holder beside the "pile" socket, which the
## loads clear when they change.
static func _wear_core(body: Node3D, team: int) -> void:
	if int(body.get_meta("core_of", -1)) == team:
		return
	body.set_meta("core_of", team)
	var pile: Node3D = (body.get_meta("av", {}) as Dictionary).get("pile")
	if pile == null:
		return
	var old := pile.get_parent().get_node_or_null("CorePack")
	if old:
		old.free()
	if team < 0:
		return
	var pack := Node3D.new()
	pack.name = "CorePack"
	pack.transform = pile.transform
	pack.add_child(CrewProps.core_pack(team))
	pile.get_parent().add_child(pack)


func _other_race(a: Node3D, peer: int) -> bool:
	return crew.has(peer) and str(a.get_node("Body").get_meta("race", "human")) != _race_of(peer)


## A boarder without a player: as at the station it came from (CrewDrones.body).
func _race_of(peer: int) -> String:
	var c: Dictionary = crew.get(peer, {})
	return "mate" if c.has("bot") and int(c.get("team", 0)) > 3 else str(c.get("race", "human"))


## The word over somebody aboard: an enemy is never called crew (vision, 24 Dec);
## on your own ship it reads as on the ship bar's chip.
func _tag_word(peer: int) -> String:
	var c: Dictionary = crew.get(peer, {})
	var mine := int(crew.get(multiplayer.get_unique_id(), {}).get("team", -1))
	var bot: bool = BotBoard.is_bot(self, peer)
	if int(c.get("team", mine)) == mine:
		return "CREW" if bot else str(Net.players.get(peer, "Crew"))
	var s = ships.get(int(c.get("walk", 0)))
	return "BOARDER" if s != null and Hulk.ours(s, mine) else (CrewDrones.tag(s, mine) if s != null else "ENEMY CREW") if bot else str(Net.players.get(peer, "ENEMY"))


func _make_avatar(peer: int, team: int) -> Node3D:
	var a := Node3D.new()
	a.set_meta("team", team)
	var bot := BotBoard.is_bot(self, peer)
	var body := RoomArt.crew_figure(team, _race_of(peer))
	body.name = "Body"
	if bot:
		a.set_meta("bot", true)
	a.add_child(body)
	var tag := Label3D.new()
	tag.text = _tag_word(peer)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.position.y = 1.3
	tag.font_size = 32
	tag.visible = peer != multiplayer.get_unique_id()   # you know who you are
	if team != int(crew.get(multiplayer.get_unique_id(), {}).get("team", team)):
		tag.modulate = Clarity.ink(Clarity.glow(team))   # an enemy's name in its own colour
	tag.name = "NameTag"
	a.add_child(tag)
	return a


# --- Target lock and pings ------------------------------------------------------

## Anyone aboard can lock a target; the whole crew sees it in the target view.
@rpc("any_peer", "reliable")
func lock_target(ship_id: int, target_id: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	if c == null or not ships.has(ship_id) or ships[ship_id].team != c.team:
		return
	if c.ship != ship_id and c.walk != ship_id:
		return
	if Cloak.hides(ships.get(target_id), c.team):
		return
	if ships.has(target_id) and not same_space(ships[ship_id], ships[target_id]):
		return   # it went through a throat or a gate while the order was on its way
	ships[ship_id].cloak_lock = 0
	ships[ship_id].target_id = target_id if ships.has(target_id) else 0
	ships[ship_id].target_module = -1
	Bot.person_called(ships[ship_id])


## Anyone aboard declares a target tile (one module of an enemy ship), FTL /
## Cosmoteer style: every gun of the ship then aims at it, and the tile is
## highlighted for the whole crew. module -1 clears the tile but keeps the lock.
@rpc("any_peer", "reliable")
func declare_tile(ship_id: int, target_id: int, module: int, stepping := false) -> void:
	if not multiplayer.is_server():
		return
	var peer := _actor()
	var c = crew.get(peer)
	if c == null or not ships.has(ship_id) or ships[ship_id].team != c.team or not ships.has(target_id):
		return
	if c.ship != ship_id and c.walk != ship_id:
		return
	var s = ships[ship_id]
	var t = ships[target_id]
	if module >= t.types.size() or (module >= 0 and t.part_gone(module)) or Cloak.hides(t, c.team) or not same_space(s, t):
		return
	if BattleStations.no_part(s, t):
		module = -1
	s.target_id = target_id
	s.target_module = module
	Bot.person_called(s)
	var who := str(Net.players.get(peer, "Crew"))
	var label: String = ("%s %s" % [t.design.name, Clarity.part_name(t.types[module]).to_upper()]) if module >= 0 else str(t.design.name)
	# Everybody aboard reads that it lies deep, nobody has to point again.
	var deep := DeepWords.words(PartDepth.cover(t, module, s.global_position)) if module >= 0 and t.team != s.team else ""
	if deep != "":
		label += " · " + deep
	for p in crew:
		if stepping and p == peer:
			continue   # stepping through with a key: the line under the bar tells them
		if crew[p].ship == ship_id or crew[p].walk == ship_id:
			if p == multiplayer.get_unique_id():
				_tile_notice(who, label, peer)
			elif multiplayer.get_peers().has(p):
				_tile_notice.rpc_id(p, who, label, peer)


var crew_line := []   # what the ship I am aboard is doing: [ship id, CrewLine state]


@rpc("authority", "reliable")
func _crew_line_news(news: Array) -> void:
	crew_line = news


@rpc("authority", "reliable")
func _tile_notice(who: String, label: String, from := 0) -> void:
	if controller:
		controller.on_ping(who, Keybinds.fmt(label), from == multiplayer.get_unique_id())   # your key, not the host's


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
				_show_ping(ship_id, local, label, who, peer)
			elif multiplayer.get_peers().has(p):
				_show_ping.rpc_id(p, ship_id, local, label, who, peer)


@rpc("authority", "reliable")
func _show_ping(ship_id: int, local: Vector3, label: String, who: String, from := 0) -> void:
	Sfx.ping(from == multiplayer.get_unique_id())
	pings.append({"ship": ship_id, "local": local, "label": label, "who": who, "mine": from == multiplayer.get_unique_id(),
		"until": Time.get_ticks_msec() / 1000.0 + Defs.PING_TIME})
	if controller:
		controller.on_ping(who, label, from == multiplayer.get_unique_id())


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
	ArtFx.pace(delta)
	var left := minf(delta, 0.25)
	while left > 0.0001:
		var d := minf(left, 1.0 / 60.0)
		_step_projectile_visuals(d)
		left -= d


func _physics_process(delta: float) -> void:
	# On foot inside a ship, the fight outside sounds muffled through the hull.
	Sfx.set_inside(int(crew.get(multiplayer.get_unique_id(), {}).get("walk", 0)) != 0)
	if not scraps.is_empty():
		Scrap.step(self, delta)
	if FieldPost.switched_on() and Engine.get_physics_frames() % 30 == 0:
		PostGround.step(self)
	_ship_alerts()
	_boost_sounds()
	_step_seals(delta)
	Cloak.track(self)
	_update_avatars()
	_update_eva_nodes()
	_step_stuns(delta)
	if DisplayServer.get_name() != "headless":
		for id in ships:
			Hulk.look(ships[id], delta)
	if not multiplayer.is_server():
		return
	SeatSwap.step(self)
	_time += delta
	if Engine.get_physics_frames() % 6 == 0:
		Net.fit_room(ships)
	_step_covers()
	_step_lab_drill(delta)
	for id in ships:
		var s = ships[id]
		if s.has_meta("covered"):
			continue   # loading in: nobody flies or fires it yet
		if s.wreck >= 0.0:
			Hulk.step(self, s, delta)
			continue
		CrewDrones.step(self, s, delta)
		if not _has_human(id) and not CrewDrones.on(s) and lab_crew(s) != "empty" and not s.has_meta("bots_gone") and not team_out(s.team) and not (_bots_allowed(s.team, s) and drone_seats(s).is_empty()):
			Hazards.bot_crew(s, delta)
		for seat in s.seats():
			if not seat_taken(id, seat):
				if tutorial and tutorial.seat_input(s, seat):
					pass   # the tutorial drives this seat (scripted pirates and dummies)
				elif team_out(s.team):
					# Nobody is left: it brakes to a standstill, no more.
					s.inputs[seat] = {"auto": 1, "hold_vel": Vector3.ZERO, "cruise": false} if seat == "helm" else {}
					if seat == "helm":
						s.autopilot = {}
						_no_jump_without(s)
				elif seat == "helm" and CrewDrones.on(s) and not s.has_meta("dev_people"):
					var held := crew_outside(id)
					s.inputs[seat] = Autopilot.input(self, s, delta)
					if held:
						_no_jump_without(s)
				elif seat == "helm" and crew_outside(id):
					# Vision 18 Dec (provisional, for G): while any of the ship's
					# own crew is out on a spacewalk, an empty helm never flies it
					# away; it brakes to a stop and holds. Other seats work on.
					# QA r13: this comes before the autopilot (a pilot who stood
					# up mid-travel left "hold movement" on, and the ship drifted
					# 80 m from the suit in 15 s) and holds with humans aboard too.
					# QA r14 (vision): no cruise and no jump either; a charge
					# under way is called off.
					s.inputs[seat] = {"auto": 1, "hold_vel": Vector3.ZERO, "cruise": false}
					_no_jump_without(s)
				elif seat == "helm" and not s.autopilot.is_empty() and (s.autopilot.has("hold_vel") or s.lock_ok(self)):
					s.inputs[seat] = s.autopilot   # holds current distance or movement
				elif (Engine.get_physics_frames() + id) % 2 == 0 or not s.inputs.has(seat):
					# Perf: bots decide at 30 Hz; the ship keeps their last input between.
					s.inputs[seat] = Bot.think(s, seat, self) if bot_at(s, seat) and not s.bot_out.has(seat) else {}
		_update_bots_gone(s)
		if s.bots_left != s.has_meta("bots_gone"):
			s.bots_left = s.has_meta("bots_gone")
		s.crew_aboard = _crew_aboard(s)
		# In the order they sat down: a gun never pays for the gun of who came later (SeatFirst).
		var sat := PackedStringArray(Array(s.manned_seats).filter(func(q): return q in s.seats() and seat_taken(id, q)))
		for seat in s.seats():
			if not seat in sat and seat_taken(id, seat):
				sat.append(seat)
		s.manned_seats = sat
		s.helm_manned = seat_taken(id, "helm") or ((bot_at(s, "helm") and not s.bot_out.has("helm") or lab_crew(s) == "idle" or (_dummy_crew(s.team) and lab_crew(s) == "")) and "helm" in s.seats())
		if tutorial:
			tutorial.before_simulate(s)
		if match_rules:
			match_rules.before_simulate(s, delta)
			match_rules.dodge_sweep(s)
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
		if team_out(s.team):
			if not s.bot_out.is_empty():
				s.bot_out = {}
		else:
			BotBoard.plan(self, s, sd)
			BotFix.step(self, s, sd)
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
	Skill.step(self, delta)
	BotBoard.step(self, delta)
	CrewLine.step(self, delta)
	_step_captures(delta)
	_step_door_work()
	_step_lock_waits()
	_step_drones(delta)
	for id in ships:
		_step_drone_returns(ships[id], delta)
	_broadcast_evas(delta)
	if economy:
		economy.step(delta)
	if storage:
		storage.step(delta)
	_shot_interactions(delta)
	_step_projectiles(delta)
	_step_pods(delta)
	_broadcast_avatars(delta)
	_leave_bodies()
	_step_respawns(delta)
	if galaxy:
		galaxy.step(delta)
		match_rules.step(delta)
		if not (tutorial and not tutorial.free_play):
			get_node("Pirates").step(delta)   # pirates wait until Flight School is over


## Host: somebody of the crew is outside: a jump under way is called off.
func _no_jump_without(s: Node) -> void:
	if s.jump_charge > 0.0:
		s.jump_charge = 0.0
		s.jump_note = "JUMP CANCELLED"
		s.set_meta("note_cancel_t", _time)
		s.remove_meta("lone_warn")
		s.remove_meta("jump_emergency")


## Bot setting: 0 off, 1 every empty seat, 2 only the team with fewer players
## (no bots when teams are even).
## Players aboard (seated or walking, alive) plus bots in empty seats: each
## adds Defs.CP_PER_PLAYER control.
func _crew_aboard(s: Node) -> int:
	var n := 0
	for p in crew:
		var c: Dictionary = crew[p]
		if c.team == s.team and c.get("dead", 0.0) <= 0.0 and (c.ship == s.ship_id or c.walk == s.ship_id):
			n += 1
	if CrewDrones.on(s):   # crewmates bring their own, fewer: CrewDrones.points
		return n + Array(s.get_meta("dev_people", [])).filter(func(q): return not seat_taken(s.ship_id, q)).size()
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
	return not _team_has_humans(team)


## Dead: which ship or base to wake on (0 = back to the default).
@rpc("any_peer", "call_local", "reliable")
func pick_respawn(ship_id: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var c = crew.get(peer)
	if c == null or c.dead <= 0.0:
		return
	c.erase("pick")
	var s = ships.get(ship_id)
	if s != null and s in Respawn.places(self, peer) and Respawn.offer(self, peer, s).st != "closed":
		c["pick"] = ship_id
	_sync_crew.rpc(crew)


## "Respawn elsewhere" (Esc menu, held): leave your body, out of a fight only
## (G 17 Dec: how players hop ships).
@rpc("any_peer", "call_local", "reliable")
func leave_body() -> void:
	if not multiplayer.is_server():
		return
	var peer := _sender()
	var why := Respawn.leave_block(self, peer)
	if why != "":
		refuse_peer(peer, "No respawn elsewhere: %s" % why)
		return
	log_event("left_body", {"peer": peer})
	_kill(peer, "left")
	_sync_crew.rpc(crew)


## The star system a ship is in; -1 outside a galaxy match (as evas[p].sys).
func galaxy_system_of(s: Node) -> int:
	return galaxy.ship_system(s) if galaxy else -1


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


# --- Players' own ships in a Skirmish (vision 2026-12-19, cold run 4) --------
## Default: everyone crews the team's ships. A player may offer their own
## saved ship (the host picks it from the Esc menu) or bring it ("Bring my
## own ship" in the menu): then it joins their team's fleet with them as pilot.

var offers := {}   # host: peer -> [design name here, player name]
var brought := {}  # host: peer -> {team, slot, key}: one brought ship per player
var _left := {}    # host: "team:slot" of brought ships whose builder left: never rebuilt
var _pick_sent := false


func _slot_left(team: int, slot: int) -> bool:
	return _left.has("%d:%d" % [team, slot])


## Host: a player who brought a ship left. The ship flies on (bots take the
## helm where bots are allowed) until it is destroyed; it is not rebuilt.
func _drop_brought(peer: int) -> void:
	if not brought.has(peer):
		return
	var b: Dictionary = brought[peer]
	brought.erase(peer)
	_left["%d:%d" % [b.team, b.slot]] = true
	for r in _rebuild_queue.duplicate():
		if r.team == b.team and r.slot == b.slot:
			_rebuild_queue.erase(r)
	var who := str(Net.players.get(peer, Net.NAMELESS))
	for p in crew:
		if p != peer:
			notify_peer(p, "%s left: their %s flies on, but it is not rebuilt." % [who, b.key])


## Client, once in a Skirmish: what it picked before joining.
func _send_my_pick() -> void:
	if multiplayer.is_server() or match_rules or Net.my_pick == "" or not DesignLib.has(Net.my_pick):
		return
	if DesignLib.is_preset(Net.my_pick) and not Net.bring_own:
		return   # the host has every preset: nothing to offer
	offer_ship.rpc_id(1, DesignLib.to_code(DesignLib.get_design(Net.my_pick)), Net.bring_own)


@rpc("any_peer", "reliable")
func offer_ship(code: String, own: bool) -> void:
	if not multiplayer.is_server() or match_rules:
		return
	var peer := multiplayer.get_remote_sender_id()
	if not crew.has(peer):
		return
	var who := str(Net.players.get(peer, Net.NAMELESS))
	var got: Array = DesignLib.from_code_checked(code)
	var d: Dictionary = got[0]
	if d.is_empty():
		var why := str(got[1])
		last_offer_refused = "The host can't use your ship. %s%s" % [why[0].to_upper() + why.substr(1), "" if why.ends_with(".") else "."]
		notify_peer(peer, last_offer_refused)
		return
	if brought.has(peer):
		notify_peer(peer, "You already brought %s: one ship each." % brought[peer].key)
		return
	var key := DesignLib.take_remote(d, who)
	if own:
		bring_ship(peer, key)
	else:
		offers[peer] = [key, who]
		notify_peer(peer, "You offered %s. You crew the team's ship until the host picks it." % key)
		notify_peer(1, "%s offers %s for their team. Esc menu: Use %s." % [who, key, key])


var last_offer_refused := ""   # guard tests


## Host: a player's ship joins their team's fleet, with them as its pilot.
func bring_ship(peer: int, key: String) -> int:
	if not crew.has(peer) or not DesignLib.has(key):
		return -1
	if brought.has(peer):
		notify_peer(peer, "You already brought %s: one ship each." % brought[peer].key)
		return -1
	var team: int = crew[peer].team
	while fleets.size() <= team:
		fleets.append([])
	fleets[team].append(key)
	var slot: int = fleets[team].size() - 1
	var id := _spawn_ship(team, key, slot)
	crew[peer]["home"] = slot
	brought[peer] = {"team": team, "slot": slot, "key": key}
	_seat_brought.call_deferred(peer, id)
	offers.erase(peer)
	var who := str(Net.players.get(peer, Net.NAMELESS))
	for p in crew:
		notify_peer(p, "%s brought %s: they fly it." % [who, key] if p != peer else "Your %s is in the match: you fly it." % key)
	return id


func _seat_brought(peer: int, id: int) -> void:
	if crew.has(peer) and ships.has(id):
		_put_in_seat(peer, id, "helm")
		_sync_crew.rpc(crew)   # the player's own screen must follow (carry guard)


## A short line on one player's screen (controller notice).
func notify_peer(peer: int, text: String) -> void:
	if peer == multiplayer.get_unique_id():
		_notice(text)
	elif multiplayer.get_peers().has(peer):
		_notice.rpc_id(peer, text)


## Host: a ship printed; everyone it matters to hears it, wherever they are.
func ship_ready(id: int, peer: int) -> void:
	for p in ready_ears(id, peer):
		if p == multiplayer.get_unique_id():
			_ship_ready_heard()
		elif multiplayer.get_peers().has(p):
			_ship_ready_heard.rpc_id(p)


## Host: the bell of a ship that is ready, for one person.
func ready_bell(peer: int) -> void:
	if peer == multiplayer.get_unique_id():
		_ship_ready_heard()
	elif multiplayer.get_peers().has(peer):
		_ship_ready_heard.rpc_id(peer)


## Whoever ordered it; the whole team when it is the only ship they have (they
## were all waiting for it).
func ready_ears(id: int, peer: int) -> Array:
	var s = ships.get(id)
	if s == null:
		return []
	var only := not ships.values().any(func(o): return o != s and o.team == s.team and o.alive and not o.design.get("base", false))
	return crew.keys().filter(func(p): return p == peer or (only and crew[p].team == s.team))


@rpc("authority", "reliable")
func _ship_ready_heard() -> void:
	Sfx.news("ship_ready", 1)


@rpc("authority", "reliable")
func _notice(text: String) -> void:
	if controller:
		controller._show_notice(text.replace("{shells}", Keybinds.label("shells")))   # your key, not the host's


## A ship of the team is lost: told once to everybody of it who was not aboard and
## cannot save the wreck (those read IS A WRECK), with the name of who flew it.
func _tell_lost(s: Node, told: Array, stays: bool) -> void:
	if s.has_meta("lab_crew") or s.has_meta("post") or Respawn.is_base(s) or team_out(s.team):
		return
	for p: int in crew:
		if crew[p].team == s.team and not p in told and BotBoard.person(crew[p]) and not (stays and Hulk.can_reach(self, p, s)):
			var text := Hulk.lost_words(s, p)
			if p == multiplayer.get_unique_id():
				_ship_lost(text)
			elif multiplayer.get_peers().has(p):
				_ship_lost.rpc_id(p, text)


@rpc("authority", "reliable")
func _ship_lost(text: String) -> void:
	if controller:
		controller.plates.lost(text, controller._plate_t)


## The small white line under the news: nothing you must act on.
@rpc("authority", "reliable")
func _small(text: String) -> void:
	if controller:
		controller.plates.aside = {"text": text, "until": controller._plate_t + TopPlates.ASIDE_STAY}


func _small_to(peer: int, text: String) -> void:
	if peer == multiplayer.get_unique_id():
		_small(text)
	elif multiplayer.get_peers().has(peer):
		_small.rpc_id(peer, text)


## Host: how a press sounds to the one who pressed, when there is nothing else to hear.
const NO := 0       # it cannot be done: the refused press of the yard and the builder
const EMPTY := 1    # there is nothing in it: the dry click of a gun
const LOST := 2     # go on and the ship is lost: the stall horn, for everyone aboard

func press_heard(peer: int, how := NO) -> void:
	if peer == multiplayer.get_unique_id():
		_press_heard(how)
	elif multiplayer.get_peers().has(peer):
		_press_heard.rpc_id(peer, how)


var presses_heard := []   # guard: what rang on this screen

@rpc("authority", "reliable")
func _press_heard(how: int) -> void:
	presses_heard.append(how)
	match how:
		EMPTY:
			RefusedShot.click()
		LOST:
			Sfx.alert("alert_end")
		_:
			Sfx.refused()


## A press that is refused: the words and the sound of it, for the one who pressed.
func refuse_peer(peer: int, title: String, note := "", how := NO) -> void:
	if note == "":
		notify_peer(peer, title)
	else:
		_tile_notice_to(peer, title, note)
	press_heard(peer, how)


func _tile_notice_to(peer: int, title: String, note: String) -> void:
	if peer == multiplayer.get_unique_id():
		_tile_notice(title, note)
	elif multiplayer.get_peers().has(peer):
		_tile_notice.rpc_id(peer, title, note)


## Dev, --ride: you are aboard a bot team that goes on as if you were not, to
## see a match from a gun or on foot while a bot flies.
static var RIDE := "--ride" in OS.get_cmdline_user_args()


func _team_has_humans(team: int) -> bool:
	if RIDE:
		return false
	for p in crew:
		if crew[p].team == team and BotBoard.person(crew[p]):
			return true
	return false


func _bots_allowed(team: int, ship: Node = null) -> bool:
	if team_out(team):
		return false
	if ship != null and CrewDrones.on(ship):
		return not ship.hand_seats.is_empty() or ship.has_meta("dev_people")   # bot_at says which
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
		if crew[p].team < counts.size() and BotBoard.person(crew[p]):
			counts[crew[p].team] += 1
	if mode == Net.BOTS_DUMMIES:
		return false
	if mode == Net.BOTS_MOVING_DUMMIES:
		return counts[team] == 0
	return counts[team] < counts.max()


## Ships bounce off asteroids; the faster the impact, the more it breaks.
func _collide_rocks(s: Node) -> void:
	if not s.alive or FieldPost.is_post(s):   # a post stands still, on a world too
		return
	for rk in rocks_near(s.global_position, int(s.system)):
		var away: Vector3 = s.global_position - rk[0]
		if rk.size() == 2 and away.length() < rk[1] + s.radius + 6.0:   # 6: a rack's corners
			var find := FindBody.of(self, rk)
			if not find.is_empty():
				FindBody.meet(self, s, rk, find)
				continue
		var reach: float = rk[1] + s.radius * 0.7
		var d := away.length()
		if d >= reach or d < 0.01:
			continue
		var n := away / d
		var scrap := not scraps.is_empty() and Scrap.owns(self, rk)
		if rk.size() > 3 and galaxy and galaxy.phenomena and (rk[3] == "star" or WakeStar.deadly_body(galaxy.phenomena, rk)):
			# A sun is plasma, not a wall (G 19:03): no bounce, you burn up in it.
			galaxy.phenomena.body_impact(s, rk, 0.0)
			continue
		# Scrap may come loose right beside you: it pushes, it never jolts.
		s.global_position = s.global_position.move_toward(rk[0] + n * reach, Scrap.SHOVE * get_physics_process_delta_time()) if scrap else rk[0] + n * reach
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
					s.set_meta("last_harm", "hit %s at %d m/s" % ["scrap" if scrap else ("a landing site" if PostGround.owns(self, rk) else "an asteroid"), roundi(into)])
					s.damage_module(m, (into - Defs.ROCK_DAMAGE_SPEED) * Defs.ROCK_DAMAGE_PER_SPEED, 2.0, self)
					_impact.rpc(rk[0] + n * rk[1], IMPACT_ROCK, 0, -1, "", 0, -1, 0.0, false, "asteroid")
					board_heard.rpc("rock_crash", s.ship_id, local_hit, 0, 0.0)
					log_event("rock_impact", {"ship": s.display_name(), "team": s.team, "speed": snappedf(into, 0.1)})


## A human of this ship is outside on a spacewalk (left through its hatch
## or was blown out of it), and still out there.
func crew_outside(ship_id: int) -> bool:
	for p in evas:
		if int(evas[p].get("from", 0)) == ship_id and crew.has(p) and bool(crew[p].get("eva", false)):
			return true
	return false


func _has_human(ship_id: int) -> bool:
	if RIDE:
		return false
	for p in crew:
		if crew[p].ship == ship_id or (crew[p].walk == ship_id and BotBoard.person(crew[p]) and ships[ship_id].team == crew[p].team):
			return true
	return false


static var DEV_FIGHT_TRACE := " ".join(OS.get_cmdline_user_args()).contains("--fight-trace=")
var _respawn_lines := {}      # host: ship id -> {order: [peers], left: s of the head}
var _respawn_sync_t := 0.0
var _change_t := 0.0     # since the last look at who fights (Respawn.look)
var _crew_at := 0.0      # client: when the crew list came


## Seconds since the crew list on this computer was true.
func crew_age() -> float:
	return 0.0 if multiplayer.is_server() else maxf(0.0, Defs.game_time() - _crew_at)




func _step_respawns(delta: float) -> void:
	var changed := false
	if tutorial and not tutorial.real_respawns():
		# Flight School seats you itself: the old short timer.
		for peer in crew:
			if crew[peer].dead > 0.0:
				crew[peer].dead -= delta
				if crew[peer].dead <= 0.0:
					crew[peer].dead = 0.0 if _seat_anywhere(peer) else 1.0
					changed = true
	else:
		Respawn.step(self, delta)
	for r in _rebuild_queue.duplicate():
		if _time >= r.at:
			_rebuild_queue.erase(r)
			_rebuilt(r)
			changed = true
	if changed:
		_sync_crew.rpc(crew)


## Host: a destroyed ship comes back, a new one with its crew in their seats,
## like at the start of the match: only a ship that lived on has a station to
## wake at. Whoever was with the old one is crew of this one, else no place of
## theirs would open while it fights; whoever drifted outside when it was lost
## comes back with it, for it stands where no suit reaches (QA r78).
func _rebuilt(r: Dictionary) -> int:
	var id: int = _spawn_ship(r.team, r.design, r.slot)
	log_event("ship_rebuilt", {"team": r.team, "design": r.design})
	for peer in crew:
		var c: Dictionary = crew[peer]
		if c.team != r.team:
			continue
		if r.has("was") and int(c.get("last_ship", 0)) == r.was:
			c["last_ship"] = id
			if c.get("eva", false) and c.dead <= 0.0:
				evas.erase(peer)
				c.erase("eva")
				if not _seat_anywhere(peer):
					_put_on_foot(peer, id, Interior.tile_center(Interior.seat_tile(ships[id], "helm")))
		if c.dead > 0.0 and c.get("home", -1) == r.slot and c.get("rs", {}).get("to", 0) == Respawn.REBUILD and _seat_anywhere(peer):
			c.dead = 0.0
	return id


# --- Projectiles ----------------------------------------------------------------

func fire(ship: Node, weapon: String, pos: Vector3, vel: Vector3, seat := "", dense := false) -> void:
	var w: Dictionary = Defs.WEAPONS[weapon]
	var id := _next_proj_id
	_next_proj_id += 1
	sim_fired[weapon] = sim_fired.get(weapon, 0) + 1
	var aim_ship: int = ship.target_id if ships.has(ship.target_id) else _nearest_enemy(ship.team, pos, int(ship.system))
	var target := 0
	var module := -1
	if w.has("homing"):
		target = aim_ship
		# Missiles home on the PART the shooter aimed at (G Q20).
		if aim_ship == ship.target_id:
			module = ship.target_module
	elif w.has("turns") and aim_ship == ship.target_id:
		target = aim_ship   # a bomb turns only to the ship that was locked
		module = ship.target_module
		if w.get("effect", "") == "hack" and not _has_human(ship.ship_id) and ships.has(target):
			# A bot's probe goes for what the probe is good at, not for the
			# part its guns happen to strip (6 of 8 took a thruster).
			var best: int = BotAim.part_for(ship, seat, weapon, ships[target], self)
			module = best if best >= 0 else module
	var life: float = w.range / Clarity.speed(w)
	if w.has("launch"):
		# Missiles leave the launcher slowly and light their motor after a beat.
		vel = vel.normalized() * Clarity.speed(w) * float(w.launch)
		var ramp: float = Clarity.speed(w) * (1.0 - float(w.launch)) / maxf(1.0, float(w.get("accel", 1.0)))
		life += float(w.get("ignite", 0.0)) * (1.0 - float(w.launch)) + ramp * 0.5
	_projectiles[id] = {"pos": pos, "vel": vel, "weapon": weapon, "team": ship.team,
		"owner": ship.ship_id, "seat": seat, "life": life, "hp": w.get("hp", 0.0),
		"target": target, "module": module, "aim_ship": aim_ship, "near": INF, "near_pos": pos,
		"sys": ship.system, "dense": dense, "poor_hand": NpcHands.at_gun(ship, seat)}
	_spawn_proj_visual.rpc(id, weapon, pos, vel, target, ship.ship_id, ship.team, seat, module, int(ship.system), dense)


## A shot that belongs to nobody (team -1): meteor-field rocks. Hits any
## ship, any team's point defence may shoot it.
func fire_hazard(weapon: String, pos: Vector3, vel: Vector3, aim_ship := 0, sys := -1) -> void:
	var w: Dictionary = Defs.WEAPONS[weapon]
	var id := _next_proj_id
	_next_proj_id += 1
	_projectiles[id] = {"pos": pos, "vel": vel, "weapon": weapon, "team": -1,
		"owner": 0, "seat": "", "life": w.range / Clarity.speed(w), "hp": w.get("hp", 0.0),
		"target": 0, "module": -1, "aim_ship": aim_ship, "near": INF, "near_pos": pos,
		"sys": sys if sys >= 0 or galaxy == null else galaxy.system_of(pos)}
	_spawn_proj_visual.rpc(id, weapon, pos, vel, 0, 0, -1, "", -1, int(_projectiles[id].sys))


func _nearest_enemy(team: int, pos: Vector3, sys: int = -1) -> int:
	var best := 0
	var best_d := INF
	for s in ships_in(sys):
		var id: int = s.ship_id
		if s.team != team and s.alive and not Cloak.hides(s, team):
			var d: float = s.global_position.distance_squared_to(pos) + (1e12 if Sides.harmless(s) else 0.0)   # any foe before a trader
			if d < best_d:
				best_d = d
				best = id
	return best


## Mines that lie in space (Mines), the same on every machine.
var mines := {}
var next_mine := 1


@rpc("authority", "call_local", "reliable")
func mine_add(id: int, p0: Vector3, v0: Vector3, sys: int, team: int, owner: int, age: float) -> void:
	if not mines.has(id):
		mines[id] = {"p0": p0, "v0": v0, "born": Defs.game_time() - age, "sys": sys, "team": team, "owner": owner}
		MineArt.add(self, id)


@rpc("authority", "call_local", "reliable")
func mine_gone(id: int, how: int) -> void:
	if mines.has(id):
		MineArt.gone(self, id, how)
		mines.erase(id)


@rpc("authority", "call_local", "unreliable")
func mine_hit(id: int) -> void:
	if mines.has(id):
		MineArt.hit(self, id)


@rpc("any_peer", "reliable")
func _ask_mines() -> void:
	if not multiplayer.is_server():
		return
	for id in mines:
		var m: Dictionary = mines[id]
		mine_add.rpc_id(multiplayer.get_remote_sender_id(), id, m.p0, m.v0, m.sys, m.team, m.owner, Defs.game_time() - float(m.born))


## Strangelet clouds a strange warhead left (host): any ship inside meets
## strangelets like near a strange star (shield facing them holds, else a
## part starts converting). Uses the galaxy's rules when there is one.
var strange_clouds: Array = []


const STRANGE_SEEN := Sfx.STRANGE_TAKE + Sfx.STRANGE_HUSH   # s from the hit until the zone's dust shows


func add_strange_cloud(at: Vector3, sys := -1) -> void:
	# It hurts nobody before the dust shows (vision 23 Dec): the same moment
	# as in _strange_cloud_fx.
	strange_clouds.append({"pos": at, "from": _time + STRANGE_SEEN, "until": _time + Defs.STRANGE_CLOUD_TIME, "sys": sys})
	_strange_cloud_fx.rpc(at, Defs.STRANGE_CLOUD_RADIUS, Defs.STRANGE_CLOUD_TIME, sys, 0.0)


## Someone who joins while such a zone is there must see what can hurt them
## (vision 23 Dec): their game asks once its arena stands.
@rpc("any_peer", "reliable")
func _ask_strange_clouds() -> void:
	if not multiplayer.is_server():
		return
	for c in strange_clouds:
		var age: float = _time - (float(c.until) - Defs.STRANGE_CLOUD_TIME)
		_strange_cloud_fx.rpc_id(multiplayer.get_remote_sender_id(), c.pos, Defs.STRANGE_CLOUD_RADIUS, Defs.STRANGE_CLOUD_TIME, int(c.sys), age)


## How long each zone has been there, by the host's clock. A game that stalls
## (a slow PC while it loads) loses seconds, or reads its first word about the
## zone late, and would show it longer than it hurts.
const STRANGE_TELL := 2.0   # s
var _strange_tell := 0.0

@rpc("authority", "call_local", "reliable")   # unreliable ones are dropped just after a stall
func _strange_age(at: Vector3, sys: int, age: float) -> void:
	var z := StrangeZone.find(self, at, sys)
	if z:
		z.set_age(age)


func _step_strange_clouds(delta: float) -> void:
	if strange_clouds.is_empty():
		return
	_strange_tell -= delta
	if _strange_tell <= 0.0:
		_strange_tell = STRANGE_TELL
		for c in strange_clouds:
			_strange_age.rpc(c.pos, int(c.sys), _time - (float(c.until) - Defs.STRANGE_CLOUD_TIME))
	var ph = galaxy.get("phenomena") if galaxy else null
	for c in strange_clouds.duplicate():
		if _time > float(c.until):
			strange_clouds.erase(c)
			continue
		if _time < float(c.from):
			continue
		for id in ships:
			var s = ships[id]
			if not s.alive or not _shot_in(c, s) or s.global_position.distance_to(c.pos) > Defs.STRANGE_CLOUD_RADIUS:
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
func _strange_cloud_fx(at: Vector3, r: float, life: float, sys: int, age: float) -> void:
	if StrangeZone.find(self, at, sys) != null:
		return   # asked for just as it was made
	var zone := StrangeZone.make(_fx_root, at, r, life, STRANGE_SEEN, sys, age)   # its words come with the dust too
	if DisplayServer.get_name() == "headless":
		return
	ArtFx.strange_haze(zone, at, r, life - age, maxf(STRANGE_SEEN - age, 0.0))   # seen in its own system only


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


## The shields of s a shot runs into this tick. s has flown on since the last one: a
## shot that was just outside its bubble then may lie inside now, and a shield stops
## only what comes from outside. So it starts where s would have seen it. Without this
## a ship flying at 20 m/s towards a warhead slipped its shield past one in three.
static func shields_met(s: Node, from: Vector3, to: Vector3, w: Dictionary, delta: float) -> Array:
	return s.shield_blocks(from + s.velocity * delta, to, ShipSystems.shield_min_frac(w))


func _step_projectiles(delta: float) -> void:
	Mines.step(self)
	_step_drifting_wrecks(delta)
	_step_strange_clouds(delta)
	for id in _projectiles.keys():
		var p: Dictionary = _projectiles[id]
		var w: Dictionary = Defs.WEAPONS[p.weapon]
		_home(p, w, delta)
		if galaxy and w.has("homing"):
			_missile_cross(id, p, w)
		var from: Vector3 = p.pos
		var to: Vector3 = from + p.vel * delta
		if galaxy and galaxy.phenomena:
			# Holes bend shots like light and swallow them at the horizon.
			var adv: Array = galaxy.phenomena.advance_shot(from, p.vel, delta, int(p.get("sys", -1)))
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
		if aimed and aimed.alive and _shot_in(p, aimed):
			var ac := Geometry3D.get_closest_point_to_segment(aimed.global_position, from, to)
			var ad := ac.distance_to(aimed.global_position)
			if ad < p.near:
				p.near = ad
				p.near_pos = ac
		for rk in rocks_near(from, int(p.get("sys", -1))):
			var c := Geometry3D.get_closest_point_to_segment(rk[0], from, to)
			if c.distance_to(rk[0]) <= rk[1]:
				if rk.size() > 2 and galaxy and galaxy.phenomena:
					galaxy.phenomena.body_shot(rk, c, float(w.get("damage", 0.0)), int(p.owner))
				_impact.rpc(c, IMPACT_ROCK, p.owner, p.team, p.seat, 0, -1, 0.0, false)
				sim_rock_hits += 1
				hit = true
				GunCut.hit(self, p, rk, c)
				if p.weapon == Warhead.WEAPON:
					Warhead.arrive(self, p, c)
				break
		if not hit:
			hit = OutDrones.shot_meets(self, p, from, to) or Mines.shot_meets(self, p, from, to)
			if hit and p.weapon == Warhead.WEAPON:
				Warhead.arrive(self, p, to)
		for sid in ships:
			if hit:
				break
			var s = ships[sid]
			# Full friendly fire (G): shots hit allies like enemies; only the
			# ship that fired is safe (its guns cannot shoot through it).
			if not (s.alive or s.wreck >= 0.0) or not _shot_in(p, s) or s.ship_id == p.owner or (s.team == p.team and s.wreck < 0.0 and not Gunnery.friendly_fire()):
				continue
			w = BattleStations.against(p.weapon, s)
			var closest := Geometry3D.get_closest_point_to_segment(s.global_position, from, to)
			var dist := closest.distance_to(s.global_position)
			var sb: Array = shields_met(s, from, to, w, delta) if dist <= s.shield_radius() + s.velocity.length() * delta else []
			var arc: int = sb[0].arc if not sb.is_empty() else -1
			if not sb.is_empty():
				closest = sb[0].point
			if arc >= 0 and w.get("pod_like", false):
				# Probes bounce off strong arcs like pods.
				_impact.rpc(closest, IMPACT_SHIELD, p.owner, p.team, p.seat, sid, -1, 0.0, false, p.weapon)
				ShipSystems._label(self, closest, Clarity.THROWN_OFF, p)   # both sides read it
				hit = true
			elif arc >= 0:
				_first_hit[sid] = _first_hit.get(sid, _time)
				var sd: float = minf(s.shield_arc_hp[arc], w.damage * w.dmg_vs_shield)
				s.damage_shield(w.damage * w.dmg_vs_shield, arc)
				_impact.rpc(closest, IMPACT_SHIELD, p.owner, p.team, p.seat, sid, -1, sd, s.shield_arc_hp[arc] <= 0.0, p.weapon)
				p["met"] = closest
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
					s.set_meta("last_harm", "%s%s from %s" % ["DENSE shell, " if p.get("dense", false) else "", Clarity.part_name(p.weapon), shooter.display_name() if shooter else "an enemy"])
					Deeds.harm(s, p.owner, p.team)
					var hits: Array = Gunnery.pierce_hit(s, m, from, p.vel.normalized(), w, self, p.get("dense", false))
					if hits.any(func(h): return h[3]):
						FabGear.warn(s, self)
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
							h[1], h[2], p.weapon, h[3])
					_tell_shooters(p.owner, sid, 0)
					if s.alive and s.team != p.team:
						Skill.hit(self, p.owner, str(p.seat))
						Deeds.struck(self, p.owner, str(p.seat))
					log_event("hit", {"weapon": p.weapon, "on": s.types[m], "ship": s.display_name()})
					_smoke_hits += 1
					sim_landed[p.weapon] = sim_landed.get(p.weapon, 0) + 1
					hit = true
			if hit:
				break
		if not hit and p.life <= 0.0 and w.has("homing"):
			# Missiles that found nothing in time pop where they are (G Q20).
			_impact.rpc(p.pos, IMPACT_SHOT, p.owner, p.team, p.seat, 0, -1, 0.0, false, _casing(p))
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
			if pa.team == pb.team or int(pa.get("sys", -1)) != int(pb.get("sys", -1)):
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
				_impact.rpc(at, IMPACT_SHOT, pa.owner, pa.team, pa.seat, 0, -1, 0.0, false, _casing(pa))
				log_event("shots_met", {"a": pa.weapon, "b": pb.weapon})
			if kill_a:
				dead[ia] = true
			if kill_b:
				dead[ib] = true
	for id in dead:
		_projectiles.erase(id)
		_end_proj_visual.rpc(id)


func _home(p: Dictionary, w: Dictionary, delta: float) -> void:
	if not w.has("accel") and not w.has("homing") and not w.has("turns"):
		return
	p["age"] = float(p.get("age", 0.0)) + delta
	var tgt = ships.get(p.target)
	if tgt != null and not _shot_in(p, tgt):
		tgt = null   # a target in another system: fly on (or cross, see _missile_cross)
	if tgt != null and Cloak.hides(tgt, int(p.team)):
		p.target = 0   # lost for good: it flies on straight
		tgt = null
	if tgt != null and galaxy != null and not galaxy.same_hollow(int(tgt.system), p.pos, tgt.global_position):
		p.target = 0   # it went through a throat: the missile flies on straight
		tgt = null
	if tgt != null and p.get("poor_hand", false) and w.has("homing") and p.age > NpcHands.GUIDE:
		p.target = 0
		tgt = null
	if w.has("turns") and flown_past(tgt, int(p.get("module", -1)), p.pos, p.vel):
		p.target = 0   # one pass only (vision 24 Dec): it flies on straight
		tgt = null
	if p.weapon == Warhead.WEAPON and tgt != null:
		Warhead.keep_clear(self, p, tgt)
	p.vel = missile_step(tgt, int(p.get("module", -1)), p.pos, p.vel, w, delta, p.age, p.get("bow", Vector3.UP))


## System-local coordinates: a shot only meets ships of its own system.
func _shot_in(p: Dictionary, s: Node) -> bool:
	return galaxy == null or int(p.get("sys", -1)) < 0 or int(p.get("sys", -1)) == int(s.system)


## Cross-system missiles (G: "some cross-system"; vision must 1 of the
## space-local stack): a homing missile whose target jumped to a linked
## system, or that flies into a jump point, is handed over like a jump: it
## comes out of the gate on the far side, aimed at its target, and does not
## pop on its old timer there (cross-system snipes, G Q20).
func _missile_cross(id: int, p: Dictionary, w: Dictionary) -> void:
	var sys := int(p.get("sys", -1))
	if sys < 0 or sys >= galaxy.system_count():
		return
	var links: Array = galaxy.system(sys).get("links", [])
	var t = ships.get(p.target)
	var to := -1
	if t != null and t.alive and int(t.system) >= 0 and int(t.system) != sys and int(t.system) in links:
		to = int(t.system)
	elif _time >= float(p.get("cross_until", -1.0)):
		# Just came out of a gate: no going straight back through it.
		for l in links:
			if p.pos.distance_to(galaxy.jump_point(sys, l)) < Defs.MISSILE_GATE_REACH:
				to = int(l)
				break
	if to < 0:
		return
	var gate: Vector3 = galaxy.jump_point(to, sys)
	var aim: Vector3 = galaxy.to_world(to, Vector3.ZERO) - gate
	if t != null and t.alive and int(t.system) == to:
		aim = t.global_position - gate
	var dir := aim.normalized() if aim.length() > 0.01 else Vector3.FORWARD
	p.sys = to
	p.pos = gate + dir * Defs.MISSILE_GATE_OUT
	p.vel = dir * maxf(p.vel.length(), Clarity.speed(w) * 0.5)
	p.life = maxf(p.life, w.range / Clarity.speed(w))
	p.near = INF
	p["cross_until"] = _time + Defs.MISSILE_GATE_COOL
	log_event("missile_cross", {"weapon": p.weapon, "from": sys, "to": to})
	_handover_proj_visual.rpc(id, p.pos, p.vel, to)


## Every peer: the side a warhead bows to (Warhead.keep_clear).
@rpc("authority", "call_local", "reliable")
func warhead_bow(id: int, bow: Vector3) -> void:
	if _proj_nodes.has(id):
		_proj_nodes[id].set_meta("bow", bow)


## Every peer: a missile moved to another system (it left through a gate).
@rpc("authority", "call_local", "reliable")
func _handover_proj_visual(id: int, pos: Vector3, vel: Vector3, sys: int) -> void:
	var m = _proj_nodes.get(id)
	if m == null:
		return
	m.position = pos
	m.set_meta("lp", pos)
	m.set_meta("vel", vel)
	m.set_meta("sys", sys)


## One step of Cosmoteer-style missile flight, the same on host and peers:
## the launcher kicks the missile out slowly ("launch" share of top speed),
## it coasts straight for "ignite" seconds, then the motor lights, it
## accelerates ("accel" m/s2) to top speed and curves onto the aimed part.
static func missile_step(t, module: int, pos: Vector3, vel: Vector3, w: Dictionary, delta: float, age: float, bow := Vector3.UP) -> Vector3:
	if age < float(w.get("ignite", 0.0)):
		return vel
	var v := vel
	if (w.has("homing") or w.has("turns")) and t != null and is_instance_valid(t) and t.alive:
		v = steer_missile(t, module, pos, vel, w, delta, bow)
	var top: float = Clarity.speed(w)
	var spd := minf(top, v.length() + float(w.get("accel", 0.0)) * Net.settings.get("shot_speed", 1.0) * delta)
	return v.normalized() * spd


## A bomb that "turns" is done steering once the part it was thrown at is
## beside or behind it: it never comes round for a second pass, and never
## picks another ship (vision 24 Dec).
static func flown_past(t, module: int, pos: Vector3, vel: Vector3) -> bool:
	if t == null or not is_instance_valid(t) or not t.alive:
		return true
	var aim: Vector3 = t.global_transform * t.cell_pos(module) if module >= 0 and module < t.hp.size() else t.global_position
	return (aim - pos).dot(vel) <= 0.0


## Cosmoteer-style missile flight (G Q20): constant speed, the nose turns
## toward the aimed part at most "homing" radians per second, so a fast,
## sharp-turning ship can dodge. Falls back to the ship's centre when the
## part is gone. Host and every peer's visual use the same maths.
static func steer_missile(t: Node, module: int, pos: Vector3, vel: Vector3, w: Dictionary, delta: float, bow := Vector3.UP) -> Vector3:
	var aim: Vector3 = t.global_position
	if module >= 0 and module < t.hp.size() and (t.hp[module] > 0.0 or w.has("turns")):
		aim = t.global_transform * t.cell_pos(module)   # a bomb keeps to its spot, gone or not
	if w.has("turns"):   # where the spot will be, if the ship flies on as it does now
		aim += t.velocity * (aim - pos).length() / maxf(1.0, vel.length())
	if w.has("loft"):
		aim += loft(aim - pos, float(w.loft), bow) + deck_way(t, aim - pos)
	# Keeps the missile's current speed (missile_step accelerates it).
	var speed: float = vel.length() if vel.length() > 0.1 else Clarity.speed(w)
	var cur: Vector3 = vel.normalized() if vel.length_squared() > 0.0001 else (aim - pos).normalized()
	var want: Vector3 = (aim - pos).normalized()
	var ang := cur.angle_to(want)
	if ang < 0.0001:
		return want * speed
	var step := minf(ang, float(w.get("homing", w.get("turns", 0.0))) * delta)
	var axis := cur.cross(want)
	if axis.length_squared() < 0.000001:
		axis = Vector3.UP
	return cur.rotated(axis.normalized(), step) * speed


## The last stretch of a missile with "loft": it sinks to the target's own deck
## level and comes in flat, so that a shield turned to it is in its way (vision
## 24 Dec; in a bow to the end it fell in at 31 to 89 degrees, shields cover 45).
const DECK_FROM := 300.0   # m from the target at which it goes down to its deck level
const DECK_LEAD := 0.6   # how far out on that level it aims, as a share of what is left
static func deck_way(t: Node, to: Vector3) -> Vector3:
	var d := to.length()
	var up: Vector3 = t.global_basis.y.normalized()
	var out := -(to - up * to.dot(up))
	if out.length() < 1.0:   # right over it: over the bow, as good as any side
		out = -t.global_basis.z
	return out.normalized() * d * DECK_LEAD * clampf((DECK_FROM - d) / 80.0, 0.0, 1.0)


## A missile with "loft" (m) flies in a bow over the line to its target, so the
## fire of the ships duelling along that line does not meet it by chance. `bow`:
## the side it bows to, its length the share of the height (Warhead.choose_bow).
const LOFT_FROM := 150.0   # m from the target at which the bow has come down to the line
static func loft(to: Vector3, high: float, bow := Vector3.UP) -> Vector3:
	var d := to.length()
	high *= bow.length()
	var up := bow if absf(to.dot(bow)) < d * bow.length() * 0.9 else Vector3(bow.y, bow.z, bow.x)
	var line := to / maxf(d, 0.1)
	return (up - line * up.dot(line)).normalized() * high * clampf((d - LOFT_FROM) / 200.0, 0.0, 1.0)


## Point defence: shoots the nearest enemy missile, pod or probe in range.
## Flak (pd_l) bursts there and hurts everything within pd_burst metres.
## Returns the cooldown it needs, or 0.0 if it found nothing to shoot.
## `spot`: where it fires from, for a guard drone that flies (OutDrones).
func point_defense(ship: Node, module: int, spot = null) -> float:
	var d: Dictionary = Defs.MODULES[ship.types[module]]
	var rng: float = d.get("pd_range", Defs.PD_RANGE)
	var dmg: float = d.get("pd_damage", Defs.PD_DAMAGE)
	var burst: float = d.get("pd_burst", 0.0)
	var origin: Vector3 = ship.global_transform * ship.cell_pos(module) if spot == null else spot
	var best := INF
	var at := Vector3.ZERO
	for id in _projectiles:
		var p: Dictionary = _projectiles[id]
		if p.team != ship.team and Defs.WEAPONS[p.weapon].has("hp") and p.hp > 0.0 and _shot_in(p, ship):
			var dd := origin.distance_to(p.pos)
			if dd < rng and dd < best:
				best = dd
				at = p.pos
	for peer in _pods:
		var pod: Dictionary = _pods[peer]
		if pod.team != ship.team and _shot_in(pod, ship):
			var dd := origin.distance_to(pod.pos)
			if dd < rng and dd < best:
				best = dd
				at = pod.pos
	# Enemy crew outside (forcing a hatch, or just floating close): one hit kills.
	var suit := -1
	for peer in (evas if Eva.PD_HITS_SUITS else {}):
		var ev: Dictionary = evas[peer]
		if ev.team != ship.team and _shot_in(ev, ship):
			var dd := origin.distance_to(ev.pos)
			if dd < rng and dd < best:
				best = dd
				at = ev.pos
				suit = peer
	var drone := []
	for e in OutDrones.foes(self, ship):
		var there := OutDrones.world(e[0], e[0].house_drones[e[1]])
		if origin.distance_to(there) < minf(rng, best):
			best = origin.distance_to(there)
			at = there
			drone = e
			suit = -1
	var mine := Mines.for_pd(self, ship, origin, minf(rng, best))
	if not mine.is_empty():
		Mines.wear(self, mine[0], Mines.HP / Mines.PD_SECS * float(d.get("pd_cooldown", Defs.PD_COOLDOWN)) + 0.01, "pd")
		_tracer_fx.rpc(origin, mine[1], spot != null, ship.ship_id)
		return d.get("pd_cooldown", Defs.PD_COOLDOWN)
	if best == INF:
		return 0.0
	if not drone.is_empty():
		BayDrones.hurt(self, drone[0], drone[1], dmg, 0)
		_tracer_fx.rpc(origin, at, spot != null, ship.ship_id)
		return d.get("pd_cooldown", Defs.PD_COOLDOWN)
	var reach := maxf(burst, 0.5)
	var down := false
	for id in _projectiles:
		var p: Dictionary = _projectiles[id]
		if p.team != ship.team and Defs.WEAPONS[p.weapon].has("hp") and p.hp > 0.0 and _shot_in(p, ship) and p.pos.distance_to(at) <= reach:
			p.hp -= dmg
			if p.hp <= 0.0:
				log_event("shot_down", {"weapon": p.weapon, "by": ship.display_name()})
				down = down or spot == null
				if spot != null:   # a drone's kill: the missile pops where it is, as when two shots meet
					_impact.rpc(p.pos, IMPACT_SHOT, p.owner, p.team, p.seat, 0, -1, 0.0, false, _casing(p))
	for peer in _pods:
		var pod: Dictionary = _pods[peer]
		if pod.team != ship.team and _shot_in(pod, ship) and pod.pos.distance_to(at) <= reach:
			pod.hp -= dmg
	if suit >= 0:
		log_event("crew_killed", {"by": "point_defense_outside", "target": suit})
		eva_dies(suit, "outside_hit")
	_tracer_fx.rpc(origin, at, spot != null, ship.ship_id, down)
	return d.get("pd_cooldown", Defs.PD_COOLDOWN)


# --- Visual effects (all peers) ---------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _spawn_proj_visual(id: int, weapon: String, pos: Vector3, vel: Vector3, target: int, owner: int, team: int, seat: String, module := -1, sys := -1, dense := false) -> void:
	BattleStations.saw_shot(self, ships.get(owner), weapon, pos, vel, seat)
	if DisplayServer.get_name() == "headless":
		return
	# Colour says WHO fired: you (yellow, biggest), your ship's crew (white),
	# your team (cyan), the enemy (dark vermillion, dashed trail). Shape says
	# the weapon.
	var rel := relation(owner, team, seat)
	var col: Color = shot_color(rel, team)
	var big := 1.6 if rel == REL_ME else 1.0
	var m := ShotLook.make(weapon, col, big, dense)
	m.position = pos
	m.set_meta("lp", pos)
	if m.has_meta("bolt"):
		m.set_meta("from", pos)
		m.set_meta("grow", 1.0)
	m.set_meta("team", team)
	m.set_meta("vel", vel)
	m.set_meta("weapon", weapon)
	m.set_meta("target", target)
	m.set_meta("module", module)
	m.set_meta("sys", sys)
	m.set_meta("owner", owner)
	m.set_meta("rel", rel)
	m.set_meta("col", col)
	m.set_meta("dense", dense)
	m.set_meta("poor_hand", NpcHands.at_gun(ships.get(owner), seat))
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
		var stop = visual_stop(int(m.get_meta("owner", 0)), int(m.get_meta("team", -1)), lp, lp + vel * (2.0 / 60.0), Defs.WEAPONS[m.get_meta("weapon")], 2.0 / 60.0)
		if stop != null:
			m.set_meta("lp", stop)
		else:
			m.set_meta("spent", true)   # ends in open space, goes dark where it is: a miss
	m.set_meta("stopped", true)
	m.set_meta("ended", true)


const TAIL_S := 0.28      # s a stopped shot's tail takes to go, at the least
const BOLT_GROW := 0.16   # half a new bolt's length per metre flown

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
			# Its tail runs in and dims over a moment: gone from one frame to
			# the next, the four tails of a volley close by were a flash.
			tip = maxf(0.0, tip - minf(maxf(vel.length(), 60.0), tip0 / TAIL_S) * delta)
			if tip <= 0.05 and m.visible:
				ArtFx.leave_trail(m, _fx_root)
			m.visible = tip > 0.05
			if not m.visible and m.get_meta("ended", false):
				done.append(id)
				continue
		else:
			if w.has("homing") or w.has("accel") or w.has("turns"):
				var age: float = float(m.get_meta("age", 0.0)) + delta
				m.set_meta("age", age)
				var vt = ships.get(m.get_meta("target"))
				if vt != null and galaxy and int(m.get_meta("sys", -1)) >= 0 and int(vt.system) != int(m.get_meta("sys", -1)):
					vt = null   # its target is in another system: fly on
				if vt != null and galaxy and not galaxy.same_hollow(int(vt.system), lp, vt.global_position):
					m.set_meta("target", 0)   # through a throat: as on the host
					vt = null
				if vt != null and m.get_meta("poor_hand", false) and w.has("homing") and age > NpcHands.GUIDE:
					m.set_meta("target", 0)
					vt = null
				var was := vel
				if w.has("turns") and flown_past(vt, int(m.get_meta("module", -1)), lp, vel):
					m.set_meta("target", 0)
					vt = null
				vel = missile_step(vt, int(m.get_meta("module", -1)), lp, vel, w, delta, age, m.get_meta("bow", Vector3.UP))
				m.set_meta("vel", vel)
				if w.has("turns"):
					ShotLook.side_jet(m, was, vel, delta)
			var nxt: Vector3 = lp + vel * delta
			if galaxy and galaxy.phenomena:
				var adv: Array = galaxy.phenomena.advance_shot(lp, vel, delta, int(m.get_meta("sys", -1)))
				nxt = adv[0]
				vel = adv[1]
				m.set_meta("vel", vel)
				if adv[2]:
					m.visible = false
				elif adv.size() > 3 and adv[3]:
					m.visible = galaxy.phenomena.shot_visible(nxt, int(m.get_meta("sys", -1)))
			var stop = visual_stop(int(m.get_meta("owner", 0)), int(m.get_meta("team", -1)), lp, nxt, w, delta)
			if stop != null:
				nxt = stop
				m.set_meta("stopped", true)
			lp = nxt
			m.set_meta("lp", lp)
			if float(m.get_meta("grow", 0.0)) > 0.0:
				# A bolt grows out of the barrel: never longer than the way it has
				# flown (four at once popped up full length, hot ends in the ship).
				var flown: float = lp.distance_to(m.get_meta("from", lp))
				tip = minf(tip0, maxf(flown * BOLT_GROW, 0.3))
				if tip >= tip0:
					m.set_meta("grow", 0.0)
		m.set_meta("tip", tip)
		if vel.length() > 0.1:
			var dir: Vector3 = vel.normalized()
			m.position = lp - dir * tip
			if absf(dir.dot(Vector3.UP)) < 0.99:
				m.look_at(m.position + vel, Vector3.UP)
				m.rotate_object_local(Vector3.RIGHT, PI / 2)
			if tip0 > 0.01:
				m.scale = Vector3(1.0, maxf(0.02, tip / tip0), 1.0)
				if m.get_meta("stopped", false):
					ShotLook.dim(m, tip / tip0)
	for id in done:
		_proj_nodes[id].queue_free()
		_proj_nodes.erase(id)


## Where a shot moving from a to b first meets a shield surface or a hull
## part (null if it meets nothing). Display only: the host decides hits.
func visual_stop(owner: int, team: int, a: Vector3, b: Vector3, w: Dictionary, delta := 0.0):
	var best = null
	var best_d := INF
	for sid in ships:
		var s = ships[sid]
		if not s.alive or s.ship_id == owner or (s.team == team and not Gunnery.friendly_fire()):
			continue
		var c := Geometry3D.get_closest_point_to_segment(s.global_position, a, b)
		var d := c.distance_to(s.global_position)
		if d > s.shield_radius() + s.velocity.length() * delta:
			continue
		var sb: Array = shields_met(s, a, b, w, delta)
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


## What broke in flight, where that has a sound of its own.
func _casing(p: Dictionary) -> String:
	return p.weapon if p.weapon == Warhead.WEAPON else ""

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


## What breaks out there loud is theirs: a friend's part or shield is softer, one
## that your own shot broke a little louder (vision, 28 Dec).
const FRIEND_BREAKS := -6.0
const YOU_BROKE := 3.0

func _break_db(s: Node, inside: float, yours: bool) -> float:
	if inside >= 0.0 or s == null or not is_instance_valid(s):
		return 0.0
	if s.team == crew.get(multiplayer.get_unique_id(), {}).get("team", -1):
		return FRIEND_BREAKS
	return YOU_BROKE if yours else 0.0


## A hit on your ship by an enemy you do not see sounds from their side: the ear
## hangs behind the ship and would hear every hit in the middle. As far away as
## the hit itself, so its level stays. A help only; the screen says it too.
const LEAN_FROM := 45.0   # degrees off the view

func _lean(pos: Vector3, owner: int, target_ship: int) -> Vector3:
	var by = ships.get(owner)
	if Ear.node == null or not is_instance_valid(Ear.node) or by == null or not is_instance_valid(by) or _aboard() != target_ship:
		return pos
	var to: Vector3 = Ear.node.to_local(by.global_position)
	if to.length() < 1.0 or to.angle_to(Vector3.FORWARD) < deg_to_rad(LEAN_FROM):
		return pos
	var side := to.x / to.length()
	if absf(side) < 0.15:   # right behind, above or below: neither ear
		return pos
	return Ear.node.to_global(Vector3(signf(side) * 0.9, 0.0, -0.44) * Ear.node.global_position.distance_to(pos))


## Every hit, shield hit and near miss shows where it landed, in the colour
## of who fired it, with a floating number naming what it did.
@rpc("authority", "call_local", "unreliable")
func _impact(pos: Vector3, kind: int, owner: int, team: int, seat: String, target_ship: int, module: int, dmg: float, broke: bool, weapon := "", through := false) -> void:
	if through and ships.has(target_ship) and module >= 0:
		FabGear.mark_through(ships[target_ship], module)
	if kind in [IMPACT_HULL, IMPACT_SHIELD] and ships.has(target_ship):
		ShieldHolds.hit(owner, ships[target_ship], pos, kind == IMPACT_SHIELD, dmg)
	if DisplayServer.get_name() == "headless":
		return
	if kind == IMPACT_HULL:
		pos = VaultLid.on_lid(ships.get(target_ship), module, pos)
	var rel := relation(owner, team, seat)
	var col: Color = shot_color(rel, team)
	var big := 1.5 if rel == REL_ME else 1.0
	var ours: bool = rel in [REL_ME, REL_CREW] and owner != target_ship
	var heard := _lean(pos, owner, target_ship) if rel == REL_ENEMY else pos
	Sfx.lean = heard != pos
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
			var harmless: bool = ArtFx.weapon_class(weapon)[0] in ["switch", "claws"]   # ion, EMP: no soot, no warm marker
			if hs and is_instance_valid(hs):
				if not harmless:
					HullDamage.of(hs).add_hit(pos, clampf(0.9 + dmg * 0.012, 1.0, 3.0) * Unit.CELL * 0.6 * (1.4 if broke else 1.0))
				nrm = pos - hs.global_position
			ArtFx.hull_hit(_fx_root, pos, nrm, weapon, dmg, col, big, broke)
			# Sound by what the shot did: its part family's break sound, or a
			# hit as loud as the share of the part it took (glance .. big chunk).
			var inside := _inside_dist(target_ship, pos)
			if broke:
				Sfx.blast_under(weapon, pos, inside)
			var ok_part: bool = hs != null and is_instance_valid(hs) and module >= 0 and module < hs.types.size()
			if broke and ok_part and inside >= 0.0:
				hs.set_meta("heard_break", [module, Defs.game_time()])
			if broke and not (ok_part and _is_news(hs.types[module])):   # those: part_broke
				if weapon == "halberd":
					Sfx.cut_break(hs.types[module] if ok_part else "hull", pos, Defs.HALBERD_SWEEP_TIME)
				else:
					Sfx.part_break(hs.types[module] if ok_part else "hull", heard, _break_db(hs, inside, ours), inside >= 0.0)
			elif weapon not in ["ram", "crash", "halberd", "probe", "probe2"]:   # these have their own sound (ships_crashed, halberd_heard, ShipSystems.hack)
				var mx: float = hs.max_hp[module] if ok_part and module < hs.max_hp.size() else 100.0
				Sfx.hit(heard, dmg / maxf(mx, 1.0), weapon, inside, ours)
		IMPACT_SHIELD:
			if broke or weapon != "halberd":
				var in_ours := _inside_dist(target_ship, pos)
				Sfx.shield_hit(broke, heard, in_ours >= 0.0, ours, _break_db(ships.get(target_ship), in_ours, ours) if broke else 0.0)
			if Sfx.hit_sound(weapon) == "hit_heavy":
				Sfx.blast_under(weapon, pos, _inside_dist(target_ship, pos))
	Sfx.lean = false
	match kind:
		IMPACT_HULL:
			# Far away the family burst is small: one soft marker in the
			# shooter's colour keeps the hit visible (impact_flash min_px).
			_flash(pos, col if ArtFx.weapon_class(weapon)[0] in ["switch", "claws", "ram"] else col.lerp(Color(1.0, 0.6, 0.25), 0.35), 0.5 * big * Clarity.FX, 0.3, 0.0)
		IMPACT_SHIELD:
			_flash(pos, Color(0.6, 0.55, 1.0, 0.8), 1.4 * Clarity.FX, 0.35)
		IMPACT_ROCK:
			_flash(pos, Color(0.75, 0.7, 0.6), (1.4) * Clarity.FX, 0.35)
			if weapon != "asteroid":   # a ship running into it has its own sound (board_heard)
				_play_near("rock_hit", pos, 0.06, null, ROCK_HEAR)
		IMPACT_MISS:
			_flash(pos, Color(col, 0.5), (0.7 * big) * Clarity.FX, 0.3)
		IMPACT_SHOT:
			if weapon == Warhead.WEAPON:   # no blast, so nothing that looks like one
				WarheadArt.crack(self, pos, team)
				WarheadSound.crack(self, pos, owner)
			else:
				ArtFx.shot_pop(_fx_root, pos, big)
				_flash(pos, col, (0.6 * big) * Clarity.FX, 0.25)
				Sfx.play("shot_intercept", pos)
	var s = ships.get(target_ship)
	var text := ""
	match kind:
		IMPACT_HULL:
			var part: String = Clarity.part_name(s.types[module]).to_upper() if s and module >= 0 else "HULL"
			var gone: bool = s != null and module >= 0 and s.part_gone(module)   # LOST = blown off, BROKEN = at zero (vision)
			text = ("%s %s" % [part, "LOST" if gone else "BROKEN"]) if broke else ("-%d %s" % [roundi(dmg), part] if dmg >= 0.5 else "")
		IMPACT_SHIELD:
			text = Clarity.THROWN_OFF if Clarity.thrown_off(weapon) else "SHIELD DOWN" if broke else ("-%d SHIELD" % roundi(dmg) if dmg >= 0.5 else "")
		IMPACT_MISS:
			text = "MISS"
		IMPACT_ROCK:
			text = "BLOCKED BY ROCK" if rel == REL_ME else ""
	# Numbers only for shots you care about: yours, your crew's, your team's,
	# and enemy shots landing on your own team.
	var mine := rel in [REL_ME, REL_CREW, REL_ALLY]
	var on_us: bool = s != null and rel == REL_ENEMY and s.team == crew.get(multiplayer.get_unique_id(), {}).get("team", -1)
	if on_us and kind == IMPACT_HULL and s.ship_id == crew.get(multiplayer.get_unique_id(), {}).get("ship", -1):
		Sfx.lean = heard != pos
		Sfx.thud(-2.0, heard)   # shots landing on YOUR ship: a felt hull thud nothing else uses
		Sfx.lean = false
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
		controller._fx.on_impact(pos, kind, rel, col, target_ship, module, dmg, broke, weapon, through)
	# Range cues + hit confirm (clarity: readable in the main view).
	if controller and kind != IMPACT_MISS:
		if rel == REL_ME or rel == REL_CREW:
			Clarity.hit_confirm = 0.32
			Clarity.hit_confirm_broke = broke
		var mine_s = ships.get(controller.my().get("ship", 0))
		if mine_s and target_ship == mine_s.ship_id and rel == REL_ENEMY:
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
	OutDrones.shot_at(self, target_ship, owner_ship)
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
func _explode(pos: Vector3, size: float, quiet := false) -> void:
	if DisplayServer.get_name() == "headless":
		return
	ArtFx.explosion(_fx_root, pos, size)
	if quiet:
		return   # a pod or a spike going in has its own sound (board_heard)
	Sfx.boom(pos, size)
	_rumble_near(pos, size)


## A strange warhead took a ship, the one death that takes sound away (vision
## 2026-12-23): ice cracking outward, a breath drawn in, then silence where the
## blast would be. Everyone within STRANGE_HEAR hears it, its crew and the
## shooter always. Alerts, news and your own ship's damage are never lowered.
const STRANGE_HEAR := 600.0

func strange_heard(s: Node, at: Vector3, by: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mine := _aboard()
	var ear = Ear.at(self)
	var d: float = (ear as Vector3).distance_to(at) if ear != null else 0.0
	if mine == s.ship_id:
		Sfx.strange_take(at, true)
	elif d < STRANGE_HEAR or (mine != 0 and mine == by):
		Sfx.strange_take(at, false)


## A ship died: the show scales with its size (ArtFx.ship_death).
@rpc("authority", "call_local", "reliable")
func _ship_death_fx(ship_id: int, pos: Vector3, size: float, two := false) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var s = ships.get(ship_id)
	if s and is_instance_valid(s):
		_toll(s, -1.0)
	if s and is_instance_valid(s) and s.get_meta("erased", false):
		ArtFx.strange_death(_fx_root, s, s.get_meta("erased_at", Vector3.ZERO), Sfx.STRANGE_TAKE)
	elif s and is_instance_valid(s):
		# ArtFx.ship_death plays its own sound on the frames of its fx
		# (Sfx.ship_death: pops per part family, crumble, the BAM at the
		# breakup, the energy wave), so picture and sound stay in sync.
		ArtFx.ship_death(_fx_root, s, true, crew.get(multiplayer.get_unique_id(), {}).get("ship", 0) == ship_id, 8 if two else 40)
		_rumble_near(pos, maxf(size, 12.0) * 0.5)
		get_tree().create_timer(ArtFx.last_chain_time).timeout.connect(_rumble_near.bind(pos, maxf(size, 12.0)))
	else:
		_explode(pos, size)


## A ship that is not your team's stays behind as a wreck: its machines run down, from
## where it lies, once the burst at its cockpit is over. Your own team's has the bell.
## Close up it grows no louder (vision, 29 Dec: under -19, far below a ship's death).
const BEATEN_AFTER := 0.35  # s
const BEATEN_HEAR := 1500.0 # m
const BEATEN_TOP := -11.5   # dB; the loudest you ever hear it is about -20

func _beaten(s: Node) -> void:
	if s.team == int(crew.get(multiplayer.get_unique_id(), {}).get("team", -1)) or s.has_meta("post") or Respawn.is_base(s):
		return
	await get_tree().create_timer(BEATEN_AFTER).timeout
	if not is_instance_valid(s) or not s.visible or s.wreck < 0.0:
		return
	var p := _play_near("wreck_down", s.global_position, 0.0, s, BEATEN_HEAR)
	if p:
		p.max_db = BEATEN_TOP


## A ship of your team is lost: one stroke of a ship's bell when the blast has died
## away, wherever you are. Never for the ship you are aboard, never for an enemy, a
## base or a post (they have news of their own). Two ships are two strokes. Most
## ships stay behind as a wreck: the stroke is for that moment, not again when the
## wreck blows. chain = s until the last blast, -1: the show just started knows.
const TOLL_AFTER := 2.6   # s after the breakup
const TOLL_GAP := 1.5
var _toll_free := 0.0     # s, Defs.game_time

func _toll(s: Node, chain: float) -> void:
	if s.has_meta("tolled"):
		return
	s.set_meta("tolled", true)   # your own wreck does not ring either when it blows, whatever you fly by then
	var me: Dictionary = crew.get(multiplayer.get_unique_id(), {})
	if s.team != me.get("team", -1) or Respawn.is_base(s) or s.has_meta("post") \
			or s.ship_id in [me.get("ship", 0), me.get("walk", 0), me.get("last_ship", 0), _aboard()]:   # who died with it sits nowhere
		return
	await get_tree().process_frame   # the breakup's length is known once its picture stands
	var now := Defs.game_time()
	var at := maxf(now + (chain if chain >= 0.0 else ArtFx.last_chain_time) + TOLL_AFTER, _toll_free)
	_toll_free = at + TOLL_GAP
	await get_tree().create_timer(at - now).timeout
	Sfx.news_beat("ship_bell")


@rpc("authority", "call_local", "unreliable")
func _reactor_sfx(pos: Vector3) -> void:
	Sfx.play("reactor_blast", pos, 0.0, 0.02)
	_rumble_near(pos, 20.0)


## Sound: state alerts for YOUR ship, once when a state starts (Sfx.alert
## rate-limits): a new fire, a new hole, a reactor below 30 % hp, and low
## energy (the Command Points fell and systems went dark for it). At a seat and on foot alike: the rooms are not drawn at the helm, and
## as long as they rang the first two, a pilot never heard their ship burn.
var _alert_state := {"reactor": false, "ship": -1, "fires": [], "holes": []}   # and of low energy: ran, node, points, flown, fell, dark

var _shield_gone := false
var _shield_told := -100.0
const SHIELD_AGAIN := 10.0   # s
const SHIELD_HOLDS := 0.3    # of its strength; the first spark of it would send you forward too soon

func _ship_alerts() -> void:
	if DisplayServer.get_name() == "headless" or Engine.get_physics_frames() % 10 != 0:
		return
	var mine: Dictionary = crew.get(multiplayer.get_unique_id(), {})
	var sid: int = mine.get("ship", -1)
	var seated := ships.has(sid)
	if not seated:   # on foot aboard: whoever mends must hear the reactor go too
		sid = _aboard()
	var me = ships.get(sid)
	if me == null or not is_instance_valid(me) or me.team != mine.get("team", -1):
		return
	var crit := false
	var ran := {}   # what has its Command Points now
	for i in me.types.size():
		if me.hp[i] <= 0.0:
			continue
		if Defs.family(me.types[i]) == "reactor" and i < me.max_hp.size() and me.hp[i] < 0.3 * me.max_hp[i]:
			crit = true
		if i >= me.online.size() or me.online[i] == 1:
			ran[i] = true   # (hit by ion or hacked is another matter, with sounds of its own)
	var fires: Array = me.fires.keys()
	var holes: Array = me.breaches.keys()
	if sid != _alert_state.ship:
		_shield_gone = false
		_alert_state = {"reactor": crit, "ship": sid, "fires": fires, "holes": holes, "ran": ran, "node": me.get_instance_id(),
			"points": me.cp_supply(), "flown": me.helm_manned, "fell": -INF, "dark": -INF}   # new ship: no alerts for old news
		return
	# Those that come together ring one after the other, in this order.
	if crit and not _alert_state.reactor:
		Sfx.alert("alert_reactor")
	if holes.any(func(t): return not _alert_state.holes.has(t)):
		Sfx.alert("alert_breach")
	if fires.any(func(t): return not _alert_state.fires.has(t)):
		Sfx.alert("alert_fire")
	_alert_state.fires = fires
	_alert_state.holes = holes
	# The ship can no longer feed what is switched on (vision, 29 Dec): its Command Points
	# fell and something went dark that nobody chose. Silent for a part just built, for P,
	# for who sits down where. The two may reach a friend's screen one after the other.
	var points: int = me.cp_supply()
	var now := Defs.game_time()
	var same: bool = _alert_state.node == me.get_instance_id() and _alert_state.flown and me.helm_manned
	if same and points < _alert_state.points:
		_alert_state.fell = now
	if same and _alert_state.ran.keys().any(func(i): return me.hp[i] > 0.0 and not ran.has(i)):
		_alert_state.dark = now
	if not same:
		_alert_state.fell = -INF
		_alert_state.dark = -INF
	if seated and now - _alert_state.fell < 1.0 and now - _alert_state.dark < 1.0:   # an empty helm takes systems off, with a sound of its own (SelfSound)
		_alert_state.fell = -INF
		_alert_state.dark = -INF
		Sfx.alert("low_energy")
	_works_again(me, "" if not seated else str(mine.get("seat", "")))
	# Back after it was wholly down, and holding something again: time to turn towards the enemy.
	if me.shield_max <= 0.0 or not me.shield_up():
		_shield_gone = me.shield_max > 0.0
	elif _shield_gone and seated and me.shield_hp >= SHIELD_HOLDS * me.shield_max:
		_shield_gone = false
		if Defs.game_time() - _shield_told > SHIELD_AGAIN:
			_shield_told = Defs.game_time()
			Sfx.ui("shield_back", Sfx.level("shield_back") + 4.0)   # ui() takes 4 off
	_alert_state.reactor = crit
	_alert_state.ran = ran
	_alert_state.points = points
	_alert_state.flown = me.helm_manned
	_alert_state.node = me.get_instance_id()   # a ship changed at the dock keeps its number, its parts get new ones


## A part that stood at 0 % works again: heard from it by whoever is on foot aboard
## (letting go of the tool too early sounds like being done), at a seat only for a gun
## of that seat (vision, 28 Dec). Not for one blown off and built anew, nor when only
## the power comes and goes.
var _broken := {}          # part of the ship you are aboard -> true
var _broken_ship := 0
var _works_told := -100.0
const WORKS_GAP := 1.0     # s

func _works_again(s: Node, seat: String) -> void:
	if _broken_ship != s.ship_id:
		_broken_ship = s.ship_id
		_broken.clear()
	for i in s.types.size():
		if s.ghost[i]:
			_broken.erase(i)
		elif s.hp[i] <= 0.0:
			if Sfx.break_sound(s.types[i]) not in ["break_hull", "break_armor", "break_storage"]:   # they do nothing that could stop
				_broken[i] = true
		elif _broken.has(i) and s.is_online(i):
			_broken.erase(i)
			if seat != "" and not (Defs.MODULES[s.types[i]].has("weapon") and ControlLinks.gun_seat(s, i, s.control_guns) == seat):
				continue
			if Defs.game_time() - _works_told > WORKS_GAP:
				_works_told = Defs.game_time()
				var at: Vector3 = s.to_global(s.cell_pos(i))
				Sfx.through_hull("works_again", at, maxf(0.0, _inside_dist(s.ship_id, at)), s)


var _by_hand := {}   # host: parts somebody began to build by hand where nothing stood

## A room that was planned or lost stands, and a hand built it: without this, being done
## sounded like letting go too early. What the dock or the yard builds stays silent
## (vision, 29 Dec). For those on foot aboard, as a mend is.
@rpc("authority", "call_local", "reliable")
func _hand_built(ship_id: int, part: int) -> void:
	var s = ships.get(ship_id)
	if DisplayServer.get_name() == "headless" or s == null or _aboard() != ship_id or str(crew.get(multiplayer.get_unique_id(), {}).get("seat", "")) != "":
		return
	if Defs.game_time() - _works_told > WORKS_GAP:
		_works_told = Defs.game_time()
		var at: Vector3 = s.to_global(s.cell_pos(part))
		Sfx.through_hull("works_again", at, maxf(0.0, _inside_dist(ship_id, at)), s)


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
	_hooked_sound()
	_array_sounds()
	_wind_sounds()
	_charge_sounds()
	_step_break_news(get_physics_process_delta_time())
	_hulk_hums()
	_cruise_sounds(mine)
	_jump_sounds(mine)
	_cloak_sounds()
	VaultSound.step(self, get_physics_process_delta_time())
	WarheadSound.step(self)
	WarheadArt.step(self)
	WorkSound.step(self, get_physics_process_delta_time())
	RaceSound.step(self, get_physics_process_delta_time())
	SelfSound.step(self, get_physics_process_delta_time())
	_grab_sounds()
	TractorSound.step(self)
	ShellSound.step(self)
	_hatch_force_sound()
	_door_pry_sound()
	_wake_sounds()
	_take_sounds()


# --- Boarding sounds (vision 2026-12-23) ---------------------------------------------

## Spacewalk airlocks are only heard in the rooms around them.
const ROCK_HEAR := 160.0   # m: a shot cracking on an asteroid is a small, near thing
## Things that happen to the whole ship: as loud anywhere aboard.
const WHOLE_SHIP := ["sp_throat", "hull_wave"]
const ABOARD_ONLY := ["step_out", "step_in", "spill_knock", "kit_aboard", "plate_bolt", "warhead_load"]   # not from another ship beside it
const BOARD_NEAR := {"plate_bolt": 25.0, "step_out": 25.0, "step_in": 25.0, "eva_out": 25.0, "eva_in": 25.0, "probe_off": 25.0, "wake_medbay": 25.0, "wake_clone": 25.0}

## Every peer: something happened at `local` in a ship. Its crew hear it
## through the hull wherever they are aboard (the helm too); `peer` is who did
## it and always hears it; others only close by, from outside.
@rpc("authority", "call_local", "reliable")
func board_heard(snd: String, ship_id: int, local: Vector3, peer: int, delay: float, db := 0.0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if delay > 0.0:
		get_tree().create_timer(delay).timeout.connect(board_heard.bind(snd, ship_id, local, peer, 0.0, db))
		return
	var s = ships.get(ship_id)
	if s == null or not is_instance_valid(s):
		return
	var pos: Vector3 = s.global_transform * local
	var me := multiplayer.get_unique_id()
	if peer == me or _aboard() == ship_id:
		var d: float = 0.0 if peer == me or snd in WHOLE_SHIP else _ear_in(s).distance_to(local)
		var reach: float = BOARD_NEAR.get(snd, INF)
		if d < reach:
			Sfx.through_hull(snd, pos, d, s, db if is_inf(reach) else db + linear_to_db(maxf(1.0 - smoothstep(reach * 0.4, reach, d), 0.001)))
	elif not snd in ABOARD_ONLY and in_view_system(galaxy.ship_system(s) if galaxy else -1):
		var p := _play_near(snd, pos, 0.04, s, BOOST_HEAR, db)
		if p:
			p.max_db += db   # the close-up cap must not hide the step


## Every peer: something fell on the deck of a ship, a person or a drone.
## Heard aboard, near by: where people are must not reach a boarder by ear
## (vision 24 Dec), so not past FLOOR_HEAR, and walls take most of it.
const FLOOR_HEAR := 25.0
const FLOOR_WALL := 8.0   # m a wall adds

@rpc("authority", "call_local", "reliable")
func _floor_heard(snd: String, ship_id: int, local: Vector3, seated := false, npc := false) -> void:
	if npc:   # their figure falls first: heard as it lands (CrewArt.fall)
		await get_tree().create_timer(CrewArt.FALL_T - 0.1).timeout
	var s = ships.get(ship_id)
	if DisplayServer.get_name() == "headless" or s == null or _aboard() != ship_id:
		return
	var ear := _ear_in(s)
	var ours: bool = int(crew.get(multiplayer.get_unique_id(), {}).get("team", s.team)) == s.team
	var seen := Interior.line_of_sight(s, ear, local)
	if seated and not ours and not Hazards.same_room(s, Interior.tile_of(ear), Interior.tile_of(local)) and not (npc and seen):
		return   # who sits where must not reach a boarder through a wall
	var db := MateSound.SOFTER if npc else 0.0   # nobody plays them: softer than a player (vision, 29 Dec)
	var d := ear.distance_to(local)
	if not seen:
		d += FLOOR_WALL
	if d < FLOOR_HEAR:
		Sfx.through_hull(snd, s.global_transform * local, d, null, linear_to_db(sqrt(clampf((FLOOR_HEAR - d) / (FLOOR_HEAR - 3.0) * 3.0 / maxf(d, 3.0), 0.0001, 1.0))) + db)


## Point defence at `a` fires at `b`: what saves you is heard (vision 24 Dec).
## Aboard through the hull, outside only from a ship you can see. down = the
## ship's own gun stopped a missile: it pops, as when two shots meet.
const DEFENCE_HEAR := 300.0
const OWN_DEFENCE := -4.0   # it covered your own volley landing; the pop carries the news (vision)

func _defence_heard(a: Vector3, b: Vector3, from_drone: bool, ship_id: int, down: bool) -> void:
	var s = ships.get(ship_id)
	if DisplayServer.get_name() == "headless" or s == null or not is_instance_valid(s):
		return
	var snd := "pd_drone" if from_drone else "pd_fire"
	if _aboard() == ship_id:
		Sfx.through_hull(snd, a, _ear_in(s).distance_to(s.to_local(a)), null, OWN_DEFENCE)
	elif _seen_by_ear(s):
		_play_near(snd, a, 0.04, null, DEFENCE_HEAR)
	else:
		return
	if down:
		Sfx.play("shot_intercept", b, 4.0)


## Can the player see this ship from where they listen? A sound gives nobody away.
func _seen_by_ear(s: Node) -> bool:
	var ear = Ear.at(self)
	return ear != null and in_view_system(int(s.system)) and Clarity.fog_sees(ear, s)


## Every peer: two ships ran into each other at `closing` m/s. The crews of both
## hear their hulls grind wherever they stand, others from outside, nearby.
const CRASH_HEAR := 400.0
const CRASH_AGAIN_MS := 1000   # hulls that keep rubbing are one crash
var _crash_ms: Dictionary = {}

@rpc("authority", "call_local", "unreliable")
func ships_crashed(at: Vector3, a_id: int, b_id: int, closing: float, spiked := 0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var now := Time.get_ticks_msec()
	var pair := Vector2i(mini(a_id, b_id), maxi(a_id, b_id))
	if now - int(_crash_ms.get(pair, -CRASH_AGAIN_MS)) < CRASH_AGAIN_MS:
		return
	_crash_ms[pair] = now
	var db := remap(clampf(closing, Defs.RAM_MIN_SPEED, 30.0), Defs.RAM_MIN_SPEED, 30.0, -3.0, 0.0)
	var mine = ships.get(_aboard())
	if spiked != 0:   # a ram spike: one hard punch first, loud only in the ship that has it in its side
		if mine and is_instance_valid(mine) and mine.ship_id in [a_id, b_id]:
			Sfx.through_hull("ram_punch", at, _ear_in(mine).distance_to(mine.to_local(at)), null, 0.0 if mine.ship_id == spiked else -10.0)
		else:
			_play_near("ram_punch", at, 0.04, null, CRASH_HEAR, -6.0)
		await get_tree().create_timer(0.15).timeout
	if mine and is_instance_valid(mine) and mine.ship_id in [a_id, b_id]:
		Sfx.through_hull("ship_ram", at, _ear_in(mine).distance_to(mine.to_local(at)), null, db)   # not in the ship: it may be gone a moment later
		return
	var s = ships.get(a_id)
	if s and is_instance_valid(s) and in_view_system(galaxy.ship_system(s) if galaxy else -1):
		var p := _play_near("ship_ram", at, 0.04, null, CRASH_HEAR, db)
		if p:
			p.max_db += db * 2.0   # the close-up cap must not make a bump as loud as a ram


## Every peer: spike plates broke a ram's spike. Half a second after the blow
## one steel bar snaps, for both crews and close by outside.
@rpc("authority", "call_local", "unreliable")
func spike_snapped(at: Vector3, a_id: int, b_id: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await get_tree().create_timer(0.5).timeout
	var mine = ships.get(_aboard())
	if mine and is_instance_valid(mine) and mine.ship_id in [a_id, b_id]:
		Sfx.through_hull("spike_snap", at, _ear_in(mine).distance_to(mine.to_local(at)), null)
		return
	var s = ships.get(a_id)
	if s and is_instance_valid(s) and _seen_by_ear(s):
		_play_near("spike_snap", at, 0.03, null, 300.0)


## Host: a sound that goes with words the team gets at the same moment. times:
## struck once or twice, the second one nearer.
func news_to(team: int, snd: String, times := 1, only := 0) -> void:
	if team_out(team):
		return
	for q in crew:
		if crew[q].team == team and only in [0, q]:
			if q == multiplayer.get_unique_id():
				_team_news(snd, times)
			elif multiplayer.get_peers().has(q):
				_team_news.rpc_id(q, snd, times)


## News of a base while you fight: [dB more (over the danger floor of -19), how far the
## gunfire steps back, s, s back]. A post is far off, so only a short dip; the Outpost
## is the Core's house (vision 28 Dec).
const BASE_NEWS_IN_FIGHT := {"post_blow": [11.0, -9.0, 0.4, 0.3], "post_silent": [10.0, -9.0, 0.4, 0.3], "base_blow": [1.5, -14.0, 1.4, 0.6]}

@rpc("authority", "reliable")
func _team_news(snd: String, times: int) -> void:
	if snd == "sonar_ping":
		# "They see you" comes with a theft too: after the news of it. The gunfire steps
		# back for each ping: who does not hear that they are seen was not told (vision, 28 Dec).
		await get_tree().process_frame
		while Sfx.news_wait() > 0.0:
			await get_tree().create_timer(Sfx.news_wait() + 0.6).timeout   # its end rings on
		for k in times:
			Sfx.dip_gunfire(-9.0, 0.5, 0.3)
			Sfx.news_beat(snd, 4.0 + 2.0 * k)
			await get_tree().create_timer(0.9).timeout
		return
	var fight: bool = BASE_NEWS_IN_FIGHT.has(snd) and Time.get_ticks_msec() - Sfx.fight_ms < OwnShipSound.FIGHT_MS
	Sfx.news_beat(snd, BASE_NEWS_IN_FIGHT[snd][0] if fight else 0.0)
	if fight:
		var dip: Array = BASE_NEWS_IN_FIGHT[snd]
		Sfx.dip_gunfire(dip[1], dip[2], dip[3])


## Every peer: a weapon did something special to a ship (EMP, stun, ion, fire
## or breach bomb, bomb ward). Its crew hear it through the hull wherever they
## stand; whoever fired gets a quieter confirmation at any distance (`by` =
## their ship); others only close by.
const CONFIRM_DB := -16.0
const CONFIRM_SOFT := {"probe_land": -13.0}   # softer than a hit: the least at which it still stands out of the owner's own volley

@rpc("authority", "call_local", "reliable")
func effect_heard(snd: String, ship_id: int, local: Vector3, by: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if by != 0 and by != ship_id and _aboard() == by:
		Sfx.ui(snd, float(Sfx.MIX[snd][0]) + float(CONFIRM_SOFT.get(snd, CONFIRM_DB)) + 4.0)   # ui() takes 4 off
	else:
		board_heard(snd, ship_id, local, 0, 0.0)


## Parts whose loss the whole crew must know, because it changes what you do next,
## most urgent first: the bridge or cockpit (it is the ship), oxygen (you will
## choke), the medbay (where you wake up), the jump drive (you cannot leave).
const BREAK_NEWS := ["break_bridge", "break_oxygen", "break_medbay", "break_jump"]
const BREAK_NEWS_GAP := 1.0   # never on top of each other
var _break_queue: Array = []   # sound names waiting
var _break_free := 0.0

func _is_news(type: String) -> bool:
	return Sfx.break_sound(type) in BREAK_NEWS


## Every peer (from ship.set_module_hp, so whatever broke it): the crew hear the
## parts above at full strength anywhere aboard, others as an ordinary break.
func part_broke(s: Node, i: int) -> void:
	if DisplayServer.get_name() == "headless" or not _is_news(s.types[i]):
		return
	var snd := Sfx.break_sound(s.types[i])
	if _aboard() == s.ship_id:
		if snd not in _break_queue:
			_break_queue.append(snd)
	elif in_view_system(galaxy.ship_system(s) if galaxy else -1):
		Sfx.part_break(s.types[i], s.to_global(s.cell_pos(i)), _break_db(s, -1.0, false))


## The pilot's first broken system in a fight: as loud as the news above, whatever
## part it is. Those are heard already.
func first_break_heard(s: Node, type: String) -> void:
	if DisplayServer.get_name() == "headless" or _is_news(type):
		return
	Sfx.duck(-6.0, 0.8, 0.5, [Sfx.BUS_OUT])
	Sfx.through_hull(Sfx.break_sound(type), s.global_position, 0.0, null)


## Plays the waiting news one after the other, the most urgent first.
func _step_break_news(dt: float) -> void:
	_break_free = maxf(0.0, _break_free - dt)
	if _break_queue.is_empty() or _break_free > 0.0:
		return
	var s = ships.get(_aboard())
	if s == null or not is_instance_valid(s) or not s.alive:
		_break_queue.clear()   # the ship is gone: its death says it all
		return
	for snd in BREAK_NEWS:
		if snd in _break_queue:
			_break_queue.erase(snd)
			_break_free = BREAK_NEWS_GAP
			Sfx.duck(-6.0, 0.8, 0.5, [Sfx.BUS_OUT])
			Sfx.through_hull(snd, s.global_position, 0.0, null)   # not in the ship: it may be gone a moment later
			return


## Every peer (from ShipSystems' BEAM effect): a halberd struck. The arc cracks at
## the gun; the cut lasts as long as the sweep from a to b and moves with it.
func halberd_heard(s: Node, i: int, target_id: int, a: Vector3, b: Vector3, time: float, blocked: bool) -> void:
	var me := _aboard()
	Sfx.play("halberd_fire", s.to_global(s.cell_pos(i)), 2.0 if me == s.ship_id else 0.0, 0.03)
	var t = ships.get(target_id)
	if t == null or not is_instance_valid(t):
		return
	var snd := "halberd_sizzle" if blocked else "halberd_cut"
	var mid := (a + b) * 0.5
	if me == target_id:
		if blocked:
			board_heard(snd, target_id, t.to_local(mid), 0, 0.0)
		else:
			Sfx.through_hull(snd, mid, _ear_in(t).distance_to(t.to_local(mid)), null)
	elif me == s.ship_id:
		Sfx.ui(snd, float(Sfx.MIX[snd][0]) + CONFIRM_DB + 4.0)   # ui() takes 4 off
	else:
		var p := _play_near(snd, a, 0.03, null)
		if p:
			p.create_tween().tween_property(p, "global_position", b, time)


## Beam arrays: catch, burn (rougher with heat, so whoever fires hears the
## overheat coming), go out. The crew of the ship it burns hears it eat the hull.
var _array_loops: Dictionary = {}   # ship id -> [burning, hot]
var _eat_loop: AudioStreamPlayer3D = null

func _array_sounds() -> void:
	var me := _aboard()
	var mine = ships.get(me)
	var eaten := INF
	for sid in ships:
		var s = ships[sid]
		if s == null or not is_instance_valid(s):
			continue
		var on: bool = s.alive and s.array_on and s.array_mod >= 0 and s.array_mod < s.types.size() and in_view_system(galaxy.ship_system(s) if galaxy else -1)
		var lps: Array = _array_loops.get(sid, [])
		if on and lps.is_empty():
			var at: Vector3 = s.to_global(s.cell_pos(s.array_mod))
			_play_near("array_catch", at, 0.03, s)
			lps = [Sfx.loop("array_loop", s), Sfx.loop("array_hot_loop", s)]
			for lp in lps:
				if lp:
					lp.position = s.cell_pos(s.array_mod)
			_array_loops[sid] = lps
		elif not on and not lps.is_empty():
			for lp in lps:
				if is_instance_valid(lp):
					lp.queue_free()
			_array_loops.erase(sid)
			if s.alive:
				_play_near("array_off", s.global_position, 0.03, s)
		if on:
			var h := clampf(s.array_heat / 100.0, 0.0, 1.0)
			for k in lps.size():
				if is_instance_valid(lps[k]):
					var share := lerpf(1.0, 0.5, h) if k == 0 else smoothstep(0.35, 1.0, h)
					lps[k].volume_db = float(Sfx.MIX[["array_loop", "array_hot_loop"][k]][0]) + linear_to_db(maxf(share, 0.001))
			if sid != me and mine and is_instance_valid(mine) and mine.alive and same_space(mine, s):
				var end: Vector3 = mine.to_local(s.array_end)
				var part: int = mine.nearest_module(end, 1.5)
				if part >= 0:
					eaten = minf(eaten, _ear_in(mine).distance_to(end))
	for sid in _array_loops.keys():
		if ships.get(sid) == null or not is_instance_valid(ships[sid]):
			_array_loops.erase(sid)   # its loops went with it
	if is_inf(eaten):
		if is_instance_valid(_eat_loop):
			_eat_loop.queue_free()
		_eat_loop = null
	else:
		if not is_instance_valid(_eat_loop) or _eat_loop.get_parent() != mine:
			if is_instance_valid(_eat_loop):
				_eat_loop.queue_free()
			_eat_loop = Sfx.loop("array_eat_loop", mine)
		if _eat_loop:
			_eat_loop.bus = Sfx.cat_bus("combat", Sfx.BUS_IN)
			Sfx.set_hull(_eat_loop, float(Sfx.MIX["array_eat_loop"][0]), eaten * 0.4)   # a danger cue: over a light volley anywhere aboard


## A Halberd winding up (ship.wind): heard by its own crew, and by the crew of
## the ship it points at, who can still turn a shield. Nobody else: they see the
## line. It follows the seconds left, so it ends where the cut begins.
const WIND_OWN_DB := -8.0   # your own: under the cut that follows
const WIND_OFF := 0.25      # s, running down when it is called off or swings away
var _winds: Dictionary = {}   # "own" / "aimed" -> {key, player, left}

## Whose wind-up you hear: "own" and "aimed" -> ship.
func wind_heard(me: int) -> Dictionary:
	var mine = ships.get(me)
	var now := {}
	if mine != null and is_instance_valid(mine) and mine.alive:
		if mine.wind.size() >= 6:
			now["own"] = mine
		for id in ships:   # whom INCOMING names (ClarityFx); of two, the one that cuts first
			var o = ships[id]
			if o != null and is_instance_valid(o) and o.alive and o.team != mine.team and o.wind.size() >= 6 and int(o.wind[4]) == me \
					and (not now.has("aimed") or o.wind[0] < now.aimed.wind[0]):
				now["aimed"] = o
	return now


func _wind_sounds() -> void:
	var now := wind_heard(_aboard())
	for who in ["own", "aimed"]:
		var s = now.get(who)
		var was: Dictionary = _winds.get(who, {})
		var key: Array = [s.ship_id, int(s.wind[5])] if s else []
		if not was.is_empty() and was.key != key:
			if float(was.left) > 0.15 and is_instance_valid(was.player):   # it did not get to the cut (gone with its ship: nothing left to stop)
				Sfx.run_down(was.player, WIND_OFF)
			_winds.erase(who)
			was = {}
		if s == null:
			continue
		if was.is_empty():
			var from: Vector3 = s.global_transform * s.cell_pos(int(s.wind[5]))
			var p := Sfx.play("halberd_wind", from, WIND_OWN_DB if who == "own" else 0.0, 0.0, s)
			if p:
				p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED   # as loud anywhere aboard; it still comes from where the gun is
				p.attenuation_filter_db = 0.0
				p.max_db = 0.0
				p.bus = Sfx.cat_bus("combat", Sfx.BUS_IN)
				if Defs.HALBERD_WIND - float(s.wind[0]) > 0.15:
					p.play(Defs.HALBERD_WIND - float(s.wind[0]))   # it swung over to us half way
			was = {"key": key, "player": p}
			_winds[who] = was
		was.left = s.wind[0]


## Charges about to go off (the pilot holds K): ticks that quicken. The pilot
## hears them, and whoever has the plate CHARGES GO OFF on screen: a boarder,
## who can still defuse one, louder than the ship's own crew. Nobody outside.
const TICK_OWN_DB := -4.0
const TICK_HULL := 0.25   # how much of the usual fall through the hull: loud enough at the far end, and still louder towards a charge
const WalkHud := preload("res://scripts/clarity/walk_hud.gd")
var _ticked := 0
var _tick_ship := 0
var _armed_for := 0.0

func _charge_sounds() -> void:
	var c: Dictionary = crew.get(multiplayer.get_unique_id(), {})
	var s = ships.get(_aboard())
	var hold := 0.0
	if s != null and is_instance_valid(s) and s.alive:
		if c.get("seat", "") == "helm":
			hold = controller._det_hold if controller != null and controller._det_hold > 0.0 else float(s.charge_hold)
		elif _charge_plate(s):
			hold = s.charge_hold
	if hold <= 0.0 or s.ship_id != _tick_ship:
		_ticked = 0
		_tick_ship = s.ship_id if hold > 0.0 else 0
	if hold <= 0.0:
		return
	var n := ticks_at(hold)
	var is_armed: bool = hold >= Defs.DETONATE_HOLD
	if is_armed:   # the four a second it has reached, harder and higher, until they go off (vision: never slower while the danger grows)
		_armed_for += get_physics_process_delta_time()   # (called once a physics tick)
		n += 1 + int(_armed_for * 4.0)
	else:
		_armed_for = 0.0
	if n > _ticked:
		_charge_tick(s, c.get("seat", "") == "helm", "charge_armed" if is_armed else "charge_tick")
	_ticked = n


## How many ticks have come after this many seconds of holding K.
## One at once, then counted from the end, whatever Defs.DETONATE_HOLD is: each
## second (as the plate's number changes), each half in the last two, each
## quarter in the last.
static func ticks_at(hold: float, length := Defs.DETONATE_HOLD) -> int:
	if hold <= 0.0:
		return 0
	var n := 1
	var left := 0.25
	while left < length - 0.05:
		n += int(hold > length - left)
		left += 0.25 if left < 1.0 else (0.5 if left < 2.0 else 1.0)
	return n


## Walking aboard and shown the plate (WalkHud: every boarder, and own crew near a charge).
func _charge_plate(s: Node) -> bool:
	var me := multiplayer.get_unique_id()
	if int(crew.get(me, {}).get("walk", 0)) != s.ship_id or not avatar_pos.has(me) or s.charge_hold <= 0.0:
		return false
	return s.team != crew[me].get("team", s.team) or WalkHud.charge_alarm(s, avatar_pos[me][1])


func _charge_tick(s: Node, pilot: bool, snd: String) -> void:
	if pilot:
		Sfx.ui(snd, float(Sfx.MIX[snd][0]) - 1.5)   # ui() takes 4 off: nothing muffles it at the seat
		return
	var ear := _ear_in(s)
	var at := ear
	var near := INF
	for i in s.types.size():
		if s.types[i] == "charge" and s.hp[i] > 0.0 and ear.distance_to(s.cell_pos(i)) < near:
			at = s.cell_pos(i)
			near = ear.distance_to(at)
	var own: bool = s.team == crew.get(multiplayer.get_unique_id(), {}).get("team", s.team)
	Sfx.through_hull(snd, s.to_global(at), near * TICK_HULL if near < INF else 0.0, s, TICK_OWN_DB if own else 0.0)


## Every peer (from ShipSystems' DEFUSED effect): a boarder made charge i dead.
## Heard beside it; the pilot hears it only when it called their blast off.
func charge_defused_heard(s: Node, i: int, called_off: bool) -> void:
	if DisplayServer.get_name() == "headless" or _aboard() != s.ship_id:
		return
	var c: Dictionary = crew.get(multiplayer.get_unique_id(), {})
	if int(c.get("walk", 0)) == s.ship_id:
		var d := _ear_in(s).distance_to(s.cell_pos(i))
		if d <= WalkHud.CHARGE_NEAR:
			Sfx.through_hull("charge_defused", s.to_global(s.cell_pos(i)), d, s)
	elif called_off and c.get("seat", "") == "helm":
		Sfx.ui("charge_defused", float(Sfx.MIX["charge_defused"][0]) + 2.0)


## The ship you are aboard: on foot, or at a seat (0 = none).
func _aboard() -> int:
	var c: Dictionary = crew.get(multiplayer.get_unique_id(), {})
	if int(c.get("walk", 0)) != 0:
		return int(c.walk)
	return int(c.get("ship", get_meta("snd_mine", 0)))


## How far a spot on ship sid is from your ears when you are aboard it, else -1.
func _inside_dist(sid: int, pos: Vector3) -> float:
	var s = ships.get(sid)
	if sid == 0 or sid != _aboard() or s == null or not is_instance_valid(s):
		return -1.0
	return _ear_in(s).distance_to(s.to_local(pos))


## Where your ears are inside ship s (its own space): your body, or your seat.
func _ear_in(s: Node) -> Vector3:
	var me := multiplayer.get_unique_id()
	if has_meta("snd_ear"):
		return get_meta("snd_ear")   # dev clips
	if int(crew.get(me, {}).get("walk", 0)) == s.ship_id and avatar_pos.has(me):
		return avatar_pos[me][1]
	var seat: String = crew.get(me, {}).get("seat", "")
	for i in s.types.size():
		if seat != "" and s.seat_of[i] == seat:
			return s.cell_pos(i)
	return Vector3.ZERO


## Waking at a station (read from the synced crew, so every peer hears it by
## itself): a bed at a medbay, a draining tank at a clone cockpit, for the one
## waking and the crew near them. The last 3 s of your own wait tick softly.
func _wake_sounds() -> void:
	var me := multiplayer.get_unique_id()
	for peer in crew:
		var c: Dictionary = crew[peer]
		var dead: bool = float(c.get("dead", 0.0)) > 0.0
		if dead:
			_were_dead[peer] = true
			continue
		if not _were_dead.erase(peer):
			continue
		var s = ships.get(int(c.get("walk", 0)))
		if s == null or not is_instance_valid(s) or (peer != me and _aboard() != s.ship_id):
			continue
		var part: int = Respawn.station(s).part
		board_heard("wake_clone" if Respawn.clone_cockpit(s) else "wake_medbay", s.ship_id, s.cell_pos(part) if part >= 0 else Vector3.ZERO, peer, 0.0)
	# The wait is synced every half second; count on between two syncs.
	var rs: Dictionary = crew.get(me, {}).get("rs", {})
	if rs.is_empty() or not rs.get("st", "") in ["cool", "queue"] or int(rs.get("n", 0)) > 1:
		_wait_seen = [-1.0, 0.0, 99]
		return
	var now := Defs.game_time()
	if float(rs.eta) != _wait_seen[0]:
		_wait_seen = [float(rs.eta), now, _wait_seen[2]]
	var left := ceili(_wait_seen[0] - (now - _wait_seen[1]))
	if left > 3:
		_wait_seen[2] = left
	elif left > 0 and left < int(_wait_seen[2]):
		_wait_seen[2] = left
		Sfx.ui("wake_tick", -4.0)

var _were_dead: Dictionary = {}          # peer -> true
var _wait_seen: Array = [-1.0, 0.0, 99]  # [eta as synced, when, last second ticked]


## A ship being taken (crew[peer].capture, synced while the hold runs): one
## breaker thrown after another, quickening until it is done. Everyone aboard
## hears all of it through the hull. Its owners are never aboard then, so for
## them it is news wherever they are: the first three throws, and the last
## TAKE_LAST seconds. Broken off, the switches fall back at once.
const TAKE_FIRST := [0.0, 0.35, 0.7]
const TAKE_LAST := 5.0

func _take_sounds() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var now := Defs.game_time()
	for peer in crew:
		var cap: Dictionary = crew[peer].get("capture", {})
		var s = ships.get(int(cap.get("ship", 0)))
		if not cap.is_empty() and not _takes.has(peer) and s != null and is_instance_valid(s) \
				and not _takes.values().any(func(o): return o.ship == s.ship_id):   # two holding one helm sound like one
			_takes[peer] = {"ship": s.ship_id, "from": s.team, "wreck": Hulk.is_wreck(s), "by": int(crew[peer].team), "t0": now, "need": float(cap.get("need", 20.0)), "next": 0.0, "told": 0}
	for peer in _takes.keys():
		var k: Dictionary = _takes[peer]
		var s = ships.get(k.ship)
		var t: float = now - k.t0
		var team: int = int(crew.get(multiplayer.get_unique_id(), {}).get("team", get_meta("snd_team", -1)))
		if s == null or not is_instance_valid(s) or not (s.alive or Hulk.is_wreck(s)):
			_takes.erase(peer)   # it blew up: that is loud enough
			continue
		if s.team != k.from or (k.wreck and s.alive):   # a wreck can also be won back by its own team
			_takes.erase(peer)
			if s.team == k.by and team in [k.from, k.by]:
				Sfx.news("ship_taken", 1 if team == k.by else -1)
			continue
		if not crew.has(peer) or crew[peer].get("capture", {}).is_empty():
			# Done but the new colours are still on their way: wait a moment.
			if t >= k.need - 0.3 and t < k.need + 1.0:
				continue
			_takes.erase(peer)
			_take_beat("take_drop", s, team == k.from and k.by != k.from)
			continue
		if team == k.from and k.by != k.from:
			Sfx.beat_until_ms = Time.get_ticks_msec() + 1000
		if int(k.told) < TAKE_FIRST.size() and t >= TAKE_FIRST[k.told]:
			k.told += 1
			if team == k.from and k.by != k.from and _aboard() != s.ship_id:
				Sfx.news_beat("take_throw")
		if t >= k.next and t < k.need:
			k.next = t + lerpf(1.8, 0.25, clampf(t / k.need, 0.0, 1.0))
			_take_beat("take_throw", s, team == k.from and k.by != k.from and t >= k.need - TAKE_LAST)

var _takes: Dictionary = {}   # peer -> the take they are running, as heard here


func _take_beat(snd: String, s: Node, owner: bool) -> void:
	if _aboard() == s.ship_id:
		var helm: int = maxi(0, s.seat_of.find("helm"))
		Sfx.through_hull(snd, s.to_global(s.cell_pos(helm)), _ear_in(s).distance_to(s.cell_pos(helm)), s)
	elif owner:
		Sfx.news_beat(snd)


## Someone outside mending the hull (a quieter loop) or forcing a hatch (synced progress in _eva_view): a loop at
## the hatch, only while the work goes on. The ship's crew hear it through the
## hull, the one forcing it hears it at their hands, others close by.
func _hatch_force_sound() -> void:
	for peer in _eva_view.keys() + _force_loops.keys():
		var v: Array = _eva_view.get(peer, [])
		var mends: bool = v.size() > 5 and not v[5].is_empty() and bool(v[5][2])
		var snd := "repair_loop" if mends else "hatch_force_loop"
		var on: bool = v.size() > 3 and (mends or float(v[3]) >= 0.0) and in_view_system(int(v[4]) if v.size() > 4 else -1)
		var lp = _force_loops.get(peer)
		if not on or (lp != null and is_instance_valid(lp) and lp.get_meta("snd", snd) != snd):
			if lp != null:
				if is_instance_valid(lp):
					lp.queue_free()
				_force_loops.erase(peer)
			continue
		if lp == null or not is_instance_valid(lp):
			lp = Sfx.loop(snd, _fx_root)
			if lp == null:
				continue
			lp.set_meta("snd", snd)
			_force_loops[peer] = lp
		lp.global_position = v[0]
		var base: float = Sfx.MIX[snd][0]
		var s = ships.get(_aboard())
		var aboard: bool = s != null and is_instance_valid(s) and (mends or s.team != int(v[1])) and s.global_position.distance_to(v[0]) < s.radius + 6.0
		if aboard:
			lp.bus = Sfx.cat_bus("crew", Sfx.BUS_IN)
			Sfx.set_hull(lp, base, _ear_in(s).distance_to(s.global_transform.affine_inverse() * v[0]))
		else:
			lp.bus = Sfx.cat_bus("crew", Sfx.BUS_OUT)
			var ear = Ear.at(self)
			var d: float = (ear as Vector3).distance_to(v[0]) if ear != null and peer != multiplayer.get_unique_id() else 0.0
			lp.volume_db = base + linear_to_db(maxf(1.0 - smoothstep(60.0, 120.0, d), 0.001))

var _force_loops: Dictionary = {}   # peer -> its hatch_force_loop


## A boarder breaking a locked door open (ship.door_work, synced): everyone
## aboard hears it through the hull, from the door, for as long as it goes on.
## Never heard outside. The door plate and the ship panel show the same thing.
var room_shots: Dictionary = {}   # ship id -> {tile: when a hand weapon was last fired there} (RoomAlarm)
var _pry_loops: Dictionary = {}   # door -> its loop, on the ship you are in

func _door_pry_sound() -> void:
	var s = ships.get(_aboard())
	var aboard: bool = s != null and is_instance_valid(s)
	for k in _pry_loops.keys():
		var lp = _pry_loops[k]
		if not is_instance_valid(lp) or not aboard or lp.get_parent() != s or not s.door_work.get(k, [0, false])[1]:
			if aboard and is_instance_valid(lp) and lp.get_parent() == s and s.doors.get(k, 0) == Interior.DOOR_BROKEN \
					and int(crew.get(multiplayer.get_unique_id(), {}).get("walk", 0)) == 0:
				# Through: at your seat you hear it give (on foot interior.gd plays it).
				Sfx.through_hull("door_broken", lp.global_position, _ear_in(s).distance_to(lp.position) * 0.4, s)
			if is_instance_valid(lp):
				lp.queue_free()
			_pry_loops.erase(k)
	if not aboard:
		return
	for k in s.door_work:
		if not s.door_work[k][1]:
			continue
		var ts: Array = Interior.door_tiles(k)
		var at: Vector3 = (Interior.tile_center(ts[0]) + Interior.tile_center(ts[1])) * 0.5
		if not _pry_loops.has(k):
			var lp := Sfx.loop("door_pry_loop", s)
			if lp == null:
				return
			lp.position = at
			lp.bus = Sfx.cat_bus("crew", Sfx.BUS_IN)
			_pry_loops[k] = lp
		# Boarders on their way to you: it must reach the far end too.
		Sfx.set_hull(_pry_loops[k], Sfx.MIX["door_pry_loop"][0], _ear_in(s).distance_to(at) * 0.4)


const GRAB_AGAIN := 20.0   # s
## A hook biting and a tractor taking hold, heard near where it happens
## (synced hook_on / tractor_on, so every crew close by hears them).
func _grab_sounds() -> void:
	for sid in ships:
		var s = ships[sid]
		if s == null or not is_instance_valid(s):
			continue
		var hook: String = s.hook_on if s.alive else ""
		var beam: String = s.tractor_on if s.alive else ""
		# A ship first seen with a line already on (joining a match) makes no sound.
		if hook != "" and str(s.get_meta("snd_hook", hook)) != hook:
			var bit := hook.split(":")
			var man = Grinder.man_at(s, self) if bit[0] == "man" else null
			if man != null:
				_play_near("hook_bite", man, 0.05, null)
			var o = ships.get(int(bit[1])) if bit.size() == 3 else null
			if o != null and is_instance_valid(o) and int(bit[2]) < o.types.size():
				_play_near("hook_bite", o.global_transform * o.cell_pos(int(bit[2])), 0.05, o)
		if beam != "" and str(s.get_meta("snd_beam", beam)) != beam:
			# A beam that slips and takes the same thing again is no news (vision, 28 Dec).
			var told: Array = s.get_meta("snd_grab", ["", 0.0])
			var end = ShipSystems.tractor_end_pos(s, self)
			if end != null and (told[0] != beam or Defs.game_time() - told[1] >= GRAB_AGAIN):
				s.set_meta("snd_grab", [beam, Defs.game_time()])
				_play_near("tractor_grab", end, 0.04, null)
		s.set_meta("snd_hook", hook)
		s.set_meta("snd_beam", beam)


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


## You hang on a ship's line in your suit: the same strain, right at your ear, as
## long as it pulls. You have three seconds to cut it, so it is a danger (vision 24 Dec).
var _line: AudioStreamPlayer = null

func _hooked_sound() -> void:
	var me := "man:%d" % multiplayer.get_unique_id()
	var on := ships.values().any(func(s): return is_instance_valid(s) and s.alive and s.hook_on == me)
	if on and _line == null:
		_line = Sfx.danger("line_strain_loop")
	elif not on and _line != null:
		Sfx._fade_out(_line, 0.2)
		_line = null


## A wreck's reactor running hot hums in step with its light (Hulk.look) and climbs
## until it blows. Aboard it is heard through the hull wherever you stand,
## outside within HULK_HEAR: low, so the fight stays audible beside it, and
## climbing in the last HULK_CLIMB seconds: that climb is the news.
## Shut down, it runs down in HULK_DOWN seconds.
const HULK_HEAR := 200.0
const HULK_OUTSIDE := -14.0
const HULK_TOP := -5.0   # and no further: the blast itself stays the loudest
const HULK_CLIMB := 8.0
const HULK_DOWN := 1.5
var _hums: Dictionary = {}   # ship id -> its loop

func _hulk_hums() -> void:
	for sid in ships:
		var s = ships[sid]
		if s == null or not is_instance_valid(s):
			continue
		var lp = _hums.get(sid)
		if lp != null and not is_instance_valid(lp):
			_hums.erase(sid)
			lp = null
		if s.wreck <= 0.0 or not s.visible:
			if lp != null:
				_hums.erase(sid)
				if s.wreck == 0.0:
					var tw: Tween = lp.create_tween().set_parallel()
					tw.tween_property(lp, "pitch_scale", 0.3, HULK_DOWN).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
					tw.tween_property(lp, "volume_db", lp.volume_db - 30.0, HULK_DOWN).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
					tw.chain().tween_callback(lp.queue_free)
				else:
					lp.queue_free()
			continue
		if lp == null:
			lp = Sfx.loop("hulk_hum_loop", s, -60.0)
			if lp == null:
				return
			_hums[sid] = lp
		var core: int = s.types.find("reactor")
		if core >= 0:
			lp.position = s.cell_pos(core)
		var hot := 1.0 - clampf(s.wreck / Hulk.MELT, 0.0, 1.0)
		var glow: float = s._hulk.glow if s._hulk else 1.0
		var db: float = float(Sfx.MIX["hulk_hum_loop"][0]) + lerpf(-12.0, 0.0, clampf((glow - 0.45) / 0.55, 0.0, 1.0)) + lerpf(-4.0, 0.0, hot)
		lp.pitch_scale = lerpf(0.75, 1.4, hot)
		if _aboard() == sid:
			lp.bus = Sfx.cat_bus("combat", Sfx.BUS_IN)
			lp.max_db = 3.0
			Sfx.set_hull(lp, db, _ear_in(s).distance_to(lp.position) * 0.4)   # a danger cue: it must reach the far end too
		else:
			var ear = Ear.at(self)
			var d: float = (ear as Vector3).distance_to(lp.global_position) if ear != null else 0.0
			lp.bus = Sfx.cat_bus("combat", Sfx.BUS_OUT)
			lp.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			lp.attenuation_filter_db = 0.0
			# Beside the reactor Godot's distance curve ends at max_db, so that has to come down too.
			var low := lerpf(HULK_TOP, HULK_OUTSIDE, clampf(s.wreck / HULK_CLIMB, 0.0, 1.0))
			lp.volume_db = db + low + linear_to_db(maxf(1.0 - smoothstep(HULK_HEAR * 0.7, HULK_HEAR, d), 0.001))
			lp.max_db = 3.0 + low
	for sid in _hums.keys():
		if ships.get(sid) == null or not is_instance_valid(_hums[sid]):
			_hums.erase(sid)   # blown up: its loop went with it


## A hook torn out (or its line snapping): one clear crack at the bite, heard near.
func _hook_tear_sound(_ship_id: int, _from: Vector3, to: Vector3, why: int) -> void:
	if why == ShipSystems.HookFree.TORN or why == ShipSystems.HookFree.SNAPPED:
		_play_near("hook_tear", to, 0.05, null)


## A near-only sound (vision: quiet space): fades out over the last 30 % of
## BOOST_HEAR from where you hear it, silent beyond. A fade at the start, never
## a max_distance gate (that clicks in and out as ships weave around the edge).
func _play_near(name: String, pos: Vector3, pitch_var: float, parent: Node, reach := BOOST_HEAR, volume_db := 0.0) -> AudioStreamPlayer3D:
	var ear = Ear.at(self)
	var d: float = (ear as Vector3).distance_to(pos) if ear != null else 0.0
	if d >= reach:
		return null
	return Sfx.play(name, pos, volume_db + linear_to_db(maxf(1.0 - smoothstep(reach * 0.7, reach, d), 0.001)), pitch_var, parent)


## Jumps (Space): a ship leaving or arriving cracks with a big discharge,
## heard near (JUMP_HEAR). Arrival is checked a moment later, so your own
## camera has followed your ship to where it appears.
const JUMP_HEAR := 600.0


## A ship that cloaks: one tone falls while it fades, one rises when it is
## back, for everybody who could see it. A fade that is stopped breaks off.
func _cloak_sounds() -> void:
	for id in ships:
		var s = ships[id]
		var was: int = s.get_meta("snd_cloak", Cloak.OFF)
		if s.cloak == was:
			continue
		s.set_meta("snd_cloak", s.cloak)
		var tone = s.get_meta("snd_cloak_go") if s.has_meta("snd_cloak_go") else null
		if was == Cloak.FADING and s.cloak != Cloak.HIDDEN and tone != null and is_instance_valid(tone):
			Sfx.run_down(tone, 0.2)
		if s.cloak == Cloak.FADING:
			s.set_meta("snd_cloak_go", _play_near("cloak_go", s.global_position, 0.0, s, Clarity.SIGHT_RADIUS))
		elif was == Cloak.HIDDEN and s.alive:
			_play_near("cloak_back", s.global_position, 0.0, s, Clarity.SIGHT_RADIUS)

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
		var c: float = s.jump_charge if s.alive and not Cloak.hides(s, Cloak.viewer_team(self)) else 0.0
		# Stopped by a hit or a tether (not cancelled, not gone): every crew near hears it die.
		if c <= 0.0 and s.alive and float(s.get_meta("snd_jc", 0.0)) > 0.0 and str(s.jump_note).begins_with("Emergency jump lost"):
			_play_near("jump_lost", s.global_position, 0.03, s, JUMP_HEAR)
		s.set_meta("snd_jc", c)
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
				var ear = Ear.at(self)
				var d: float = (ear as Vector3).distance_to(s.global_position) if ear != null else 0.0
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
func _tracer_fx(a: Vector3, b: Vector3, from_drone := false, ship_id := 0, down := false) -> void:
	_defence_heard(a, b, from_drone, ship_id, down)
	_flash(b, Color(0.5, 1.0, 0.9), 0.6 * Clarity.FX, 0.12)
	if from_drone:   # small and out by itself: without a line nobody sees who shot
		OutDrones.streak(_fx_root, a, b)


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
	var big := 0             # host: the very big ship and when it was moved
	var big_moved := 0
	var big_from = null      # client: where it stood first
	var big_flies := false
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if not is_inside_tree() or multiplayer.multiplayer_peer == null:
			# The host passed and quit first (the client lost its peer): end
			# instead of hanging on a null peer.
			print("SMOKE FAIL: lost the connection before passing%s" % ("" if big_flies or big_from == null else ", and the big ship stood still (its state is too big to be sent: Net.make_room_for)"))
			(Engine.get_main_loop() as SceneTree).quit(1)
			return
		var me := multiplayer.get_unique_id()
		if multiplayer.is_server():
			destroyed_modules = 0
			for id in ships:
				for v in ships[id].hp:
					if v <= 0.0:
						destroyed_modules += 1
			_smoke_max_crew = maxi(_smoke_max_crew, crew.size())
			if _smoke_max_crew >= 2 and big == 0:
				big = spawn_design(0, "Big", Vector3(0, 5000, 0), 0.0, 0, _smoke_big(420))
				big_moved = Time.get_ticks_msec() + 4000
			elif big > 0 and ships.has(big) and Time.get_ticks_msec() > big_moved:
				ships[big].position = Vector3(400, 5000, 0)
			if _smoke_max_crew >= 2 and _smoke_hits >= 10 and destroyed_modules >= 1 and Time.get_ticks_msec() > big_moved + 4000:
				print("SMOKE PASS host: crew=%d hits=%d broken_modules=%d" % [_smoke_max_crew, _smoke_hits, destroyed_modules])
				await get_tree().create_timer(1.0).timeout
				get_tree().quit(0)
				return
		elif crew.has(me) and crew[me].seat != "" and ships.size() >= 4 and not stood_up:
			print("SMOKE client: seated %s on ship %d, standing up" % [crew[me].seat, crew[me].ship])
			request_stand.rpc_id(1)
			stood_up = true
		elif stood_up and not big_flies:
			for s in ships.values():
				if s.types.size() > 400:
					big_from = s.net_p if big_from == null else big_from
					big_flies = s.net_p.distance_to(big_from) > 200.0
			if big_flies:
				print("SMOKE client: a ship of 420 parts flies here too")
		elif stood_up and crew.has(me) and crew[me].walk != 0 and avatar_pos.has(me):
			print("SMOKE PASS client: walking on ship %d at %s" % [crew[me].walk, avatar_pos[me][1]])
			get_tree().quit(0)
			return
	print("SMOKE FAIL: hits=%d broken_modules=%d crew=%d, client: the big ship %s" % [_smoke_hits, destroyed_modules, _smoke_max_crew,
		"flies" if big_flies else "was never seen" if big_from == null else "stands still (its state is too big to be sent: Net.make_room_for)"])
	get_tree().quit(1)


## A Vanguard grown to so many parts: more than one packet's worth of state.
func _smoke_big(parts: int) -> Dictionary:
	var d: Dictionary = DesignLib.get_design("Vanguard").duplicate(true)
	d.name = "Big"
	var used := {}
	for c in d.cells:
		for p in DesignLib.covered(c):
			used[p] = true
	var edge: Array = used.keys()
	while d.cells.size() < parts:
		var p: Vector3i = edge.pop_front()
		for q: Vector3i in [Vector3i.RIGHT, Vector3i.LEFT, Vector3i.UP, Vector3i.DOWN]:
			if d.cells.size() < parts and not used.has(p + q):
				used[p + q] = true
				edge.append(p + q)
				d.cells.append(["hull", p.x + q.x, p.y + q.y, p.z + q.z, "", ""])
	return d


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
##   wake        taker, but starts late: Kade wakes at the ship's own station
##               (the real respawn line) and that stops the take.
##   wake-owner  owners' side of the same.
##   pirate      a drone-crewed (team 4) ship: shoot its drones, take it.
##   pirate-hits the same while shots land on that ship, then hand guns alone:
##               an enemy's and a drone's in your room and at the far end.
func _dev_hits_on_foot(en: Node, me: int) -> void:
	var say := func(what: String) -> void:
		print("BOARDCLIP frame %d %s" % [Engine.get_frames_drawn(), what])
	var weapons := ["rocket_m", "cannon", "rocket_l", "rocket_m", "cannon"]   # three alone, two in the gun fight
	for k in weapons.size():
		get_tree().create_timer([1.0, 2.2, 3.4, 7.5, 9.5][k]).timeout.connect(func():
			say.call("%s lands on this ship" % weapons[k])
			var m: int = en.types.size() / 2
			_impact(en.to_global(en.cell_pos(m)), IMPACT_HULL, 0, 0, "gun1", en.ship_id, m, 60.0, false, weapons[k]))
	var far := func(on: bool) -> Vector3:
		var here := _ear_in(en)
		if not on:
			return here + Vector3(0, 1.0, -2.5)
		var best := here
		for i in en.types.size():
			if en.cell_pos(i).distance_to(here) > best.distance_to(here):
				best = en.cell_pos(i)
		return best
	for k in 4:
		for n in 3:
			get_tree().create_timer(16.0 + k * 2.6 + n * 0.8).timeout.connect(func():
				var from: Vector3 = far.call(k >= 2)
				if n == 0:
					say.call("%s, %s (%.0f m)" % ["a drone's shot" if k % 2 else "an enemy's shot", "far end" if k >= 2 else "your room", from.distance_to(_ear_in(en))])
				_hand_shot_fx(en.ship_id, from, from + Vector3(1, 0, 0), 4, 0, 0 if k % 2 else 990))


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
	if mode.begins_with("pirate"):
		# Pirate-style: the ship is crewed by drones only (team 4 always has
		# bots); you stand in its cockpit, shoot every drone, then take it.
		_ship_team.rpc(en.ship_id, 4)
		var ht4 := Interior.seat_tile(en, "helm")
		var helm4 := Interior.open_spot(en, ht4, Interior.tile_center(ht4))
		_put_on_foot(me, en.ship_id, Interior.tile_center(Interior.nearest_walkable(en, ht4 + Vector3i(0, 0, 2))))
		_sync_crew.rpc(crew)
		if mode == "pirate-hits":
			_dev_hits_on_foot(en, me)
		var gap4 := 1.0   # readable in the clip: one shot, see it land
		var went := {"helm": mode == "pirate-hits"}   # that one listens, it takes nothing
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
	var owner_side := mode.begins_with("owner") or mode.ends_with("-owner")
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
	if not Interior.line_of_sight(en, at_helm, beside):
		# Shots stop at walls: the nearest tile the cockpit can see.
		var bd9 := INF
		beside = at_helm + Vector3(0, 0, 0.9)
		for t9: Vector3i in Interior.tiles(en):
			var c9 := Interior.tile_center(t9)
			var d9: float = c9.distance_to(at_helm)
			if t9 != ht and t9.y == ht.y and Interior.walkable(en, t9) and d9 < minf(bd9, Defs.PISTOL_RANGE) and Interior.line_of_sight(en, at_helm, c9):
				bd9 = d9
				beside = c9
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
	var take_at := 2.0 + 6 * gap + (15.0 if mode.begins_with("wake") else 1.5)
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
## Nobody owns a wreck: a stranger walks through its shut doors and works them
## by hand, as its own crew did.
func _crew_test_wreck_doors(fails: Array, w: Node) -> void:
	var was: Array = avatar_pos[1].duplicate()
	for k: Vector4i in Interior.door_edges(w):
		if Interior.is_hatch(k) or w.doors[k] != Interior.DOOR_CLOSED:
			continue
		var ts: Array = Interior.door_tiles(k)
		var a: Vector3 = Interior.tile_center(ts[0])
		var b: Vector3 = Interior.tile_center(ts[1])
		if not (Interior.can_stand(w, a) and Interior.can_stand(w, b)):
			continue
		_put_on_foot(1, w.ship_id, a)
		controller._walk_ship = w.ship_id
		controller._walk_pos = a
		controller._walk_yaw = 0.0
		controller.bot_drive = true
		controller.bot_move = Vector2(b.x - a.x, b.z - a.z).normalized()
		for i in 90:
			controller._walk(w, 1.0 / 60.0)
		controller.bot_drive = false
		controller.bot_move = Vector2.ZERO
		if Interior.tile_of(controller._walk_pos) == ts[0]:
			fails.append("wreck: a stranger is stopped by its shut door %s" % k)
		avatar_pos[1] = [w.ship_id, a, 0.0, ""]
		toggle_door(w.ship_id, k)
		if w.doors[k] != Interior.DOOR_OPEN:
			fails.append("wreck: a stranger cannot open its door %s" % k)
		break
	avatar_pos[1] = was
	controller._walk_pos = was[1]


## LOCKED doors: how long a boarder needs, how long the own crew waits, who
## may lock, and that a bolt is drawn exactly where a lock holds.
func _crew_test_locks(fails: Array, s: Node) -> void:
	var team: int = s.team
	var mine: int = crew[1].team
	var k := Vector4i()
	var at := Vector3.ZERO
	var over := Vector3.ZERO
	for d: Vector4i in Interior.door_edges(s):
		if Interior.is_hatch(d) or s.doors[d] == Interior.DOOR_BROKEN:
			continue
		var ts: Array = Interior.door_tiles(d)
		at = Interior.tile_center(ts[0])
		over = Interior.tile_center(ts[1])
		var spot := Interior.door_mid(d) + (at - over).normalized() * 0.5
		spot.y = at.y
		if Interior.can_stand(s, at) and Interior.can_stand(s, over) and Interior.nearest_door(s, spot, 1.6) == [d]:
			k = d
			at = spot
			break
	var hatch = null
	for d in Interior.door_edges(s):
		if Interior.is_hatch(d):
			hatch = d
	# seconds of R until the door gives; -1 if it never does
	var break_it := func() -> float:
		for i in 60 * 14:
			_time += 1.0 / 60.0
			work(s.ship_id, -1, 1.0 / 60.0)
			_step_door_work()
			if s.doors[k] == Interior.DOOR_BROKEN:
				return i / 60.0
		return -1.0
	var t0 := _time
	_put_on_foot(1, s.ship_id, at)
	_set_door(s, k, Interior.DOOR_CLOSED)
	s.team = mine
	lock_door(s.ship_id, k, true)
	if not s.door_locked(k):
		fails.append("lock: holding the door key does not lock it")
	toggle_door(s.ship_id, k)
	if not s.door_locked(k):
		fails.append("lock: a tap opened a locked door")
	if hatch != null:
		_put_on_foot(1, s.ship_id, Interior.tile_center(Vector3i(hatch.x, hatch.y, hatch.z)))
		lock_door(s.ship_id, hatch, true)
		if s.door_locked(hatch):
			fails.append("lock: an outer hatch took a lock")
		_put_on_foot(1, s.ship_id, at)
	# Own crew: stopped a second, then through, the bolt still shut.
	controller._walk_ship = s.ship_id
	controller._walk_pos = at
	controller._walk_yaw = 0.0
	controller.bot_drive = true
	controller.bot_move = Vector2(over.x - at.x, over.z - at.z).normalized()
	var secs := -1.0
	var start := Interior.tile_of(at)
	for i in 60 * 4:
		_time += 1.0 / 60.0
		_step_lock_waits()
		controller._walk(s, 1.0 / 60.0)
		if Interior.tile_of(controller._walk_pos) != start:
			secs = i / 60.0
			break
	controller.bot_drive = false
	controller.bot_move = Vector2.ZERO
	if secs < Defs.LOCK_PASS or secs > Defs.LOCK_PASS + 0.6 or not s.door_locked(k):
		fails.append("lock: own crew passed after %.1f s, still locked %s" % [secs, s.door_locked(k)])
	# Whoever skips the wait is put back by the host.
	avatar_pos[1] = [s.ship_id, at, 0.0, ""]
	_lock_wait.erase(1)
	avatar_state(s.ship_id, over, 0.0)
	if Interior.tile_of(avatar_pos[1][1]) != start or Interior.tile_of(controller._walk_pos) != start:
		fails.append("lock: the host lets crew through without the wait")
	# A boarder: may not lock or open; needs 10 s, 3.3 s for a plain door.
	s.team = 1 - mine
	lock_door(s.ship_id, k, false)
	toggle_door(s.ship_id, k)
	if not s.door_locked(k):
		fails.append("lock: a boarder undid it")
	for i in 60 * 5:
		_time += 1.0 / 60.0
		work(s.ship_id, -1, 1.0 / 60.0)
	if absf(float(s.door_work.get(k, [0, false])[0]) - 50.0) > 3.0 or not s.door_work[k][1]:
		fails.append("lock: after 5 of 10 s its damage reads %s" % [s.door_work.get(k)])
	# His chip says what the line over his head says.
	var says := func(from: Vector3, part: int) -> String:
		controller._walk_pos = from
		controller.bot_keys[Keybinds.key("fix")] = true
		var act: Dictionary = controller._crew_action(s, part, 0.0)
		controller.bot_keys.erase(Keybinds.key("fix"))
		return preload("res://scripts/clarity/ship_bar.gd").job_word(act.get("kind", ""), act.get("label", ""))
	var off := Vector3(900, 0, 900)   # no door in reach
	var words := [says.call(at, -1), says.call(off, 0)]
	s.team = mine
	words.append(says.call(off, 0))
	if words != ["BREAKING A DOOR", "BREAKING", "REPAIRING"]:
		fails.append("lock: the chips say %s" % [words])
	# The bar over a defused charge fills (it was put back to nothing every frame).
	var was_type: String = s.types[0]
	s.types[0] = "charge"
	s.team = 1 - mine
	controller._walk_pos = off
	controller.bot_keys[Keybinds.key("fix")] = true
	var bar := {}
	for _i in 30:
		bar = controller._crew_action(s, 0, Defs.DEFUSE_TIME / 60.0)
	controller.bot_keys.erase(Keybinds.key("fix"))
	s.types[0] = was_type
	s.team = mine
	if bar.get("label", "") != "DEFUSING THE CHARGE" or absf(float(bar.frac) - 0.5) > 0.05:
		fails.append("the defusing bar reads %s after half its time" % [bar])
	# Nobody mends it or locks it anew while he is at it.
	work(s.ship_id, -1, 0.1)
	if float(_door_hurt.get([s.ship_id, k], 0.0)) < 0.49:
		fails.append("lock: mended while a boarder breaks it")
	_time += 1.0
	_step_door_work()
	if s.door_work[k][1]:
		fails.append("lock: still reads as being broken after he let go")
	for i in 60 * 3:
		work(s.ship_id, -1, 1.0 / 60.0)
	if s.door_work.has(k) or not s.door_locked(k):
		fails.append("lock: its crew cannot mend it (%s)" % [s.door_work.get(k)])
	s.team = 1 - mine
	var took: float = break_it.call()
	if absf(took - Defs.LOCK_BREAK) > 0.3:
		fails.append("lock: a LOCKED door gave after %.1f s" % took)
	_set_door(s, k, Interior.DOOR_CLOSED)
	took = break_it.call()
	if absf(took - Defs.DOOR_HP / Defs.SABOTAGE_RATE) > 0.3:
		fails.append("lock: a shut door gave after %.1f s" % took)
	# What a client unpacks is what the host holds.
	_set_door(s, k, Interior.DOOR_CLOSED)
	s.locked_doors = {k: true}
	s.pack_interior()
	var had: Dictionary = s.locked_doors.duplicate()
	s._unpack_doors()
	if s.locked_doors != had or not s.door_locked(k):
		fails.append("lock: host and client disagree which doors are locked")
	s.locked_doors = {}
	s.team = team
	_time = t0
	avatar_pos.erase(1)
	crew[1].walk = 0


## Every preset, its cockpit shot away: from its hatch or the hole you can walk
## to a spot where the reactor, and one where the lost cockpit, is in reach.
func _crew_test_wreck_reach(fails: Array, kill: Callable) -> void:
	var bad := []
	for dn in DesignLib.names():
		if DesignLib.get_design(dn).get("base", false):
			continue
		var w: Node = kill.call(dn, Defs.BRAINS, 600.0)
		if w.wreck < 0.0:
			continue   # nothing to take: its reactor went too
		var seen := {}
		for k in w.doors:
			if Interior.is_hatch(k) and Interior.walkable(w, Vector3i(k.x, k.y, k.z)):
				seen.merge(Interior.reachable(w, Vector3i(k.x, k.y, k.z)))
		for h: Vector3i in Interior.severed_tiles(w):
			for d in Interior.FLAT:
				if Interior.walkable(w, h + d):
					seen.merge(Interior.reachable(w, h + d))
		for i in w.types.size():
			var fam := Defs.family(w.types[i])
			if not (fam == "reactor" or fam in Defs.BRAINS):
				continue
			var ok := false
			for t in seen:
				for d in [Vector3i.ZERO] + Interior.FLAT:
					var p: Vector3 = Interior.tile_center(t) + Vector3(d) * 0.6
					ok = ok or (Interior.can_stand(w, p) and Interior.in_reach(w, p, i))
			if not ok:
				bad.append("%s's %s" % [dn, w.types[i]])
		Hulk.scrap(self, w)
	if not bad.is_empty():
		fails.append("wreck: cannot be reached from any way in: %s" % ", ".join(bad))


## Wrecks, step 2: mend one until it can fly, and take it at its cockpit. Each
## thing it needs blocks the take alone.
func _crew_test_take_wreck(fails: Array, w: Node) -> void:
	var mine: int = crew[1].team
	var old: int = w.team
	var id: int = w.ship_id
	var brain := -1
	var thrusters := []
	for i in w.types.size():
		w.ghost[i] = 0
		w.hp[i] = w.max_hp[i]
		if Defs.family(w.types[i]) in Defs.BRAINS:
			brain = i
		elif Defs.family(w.types[i]) == "thruster":
			thrusters.append(i)
	crew[1].dead = 0.0
	crew[1].hp = Defs.CREW_HP
	_put_on_foot(1, id, Interior.tile_center(Interior.seat_tile(w, "helm")))
	var blocked := func(what: String, says: String) -> void:
		var line := Hulk.take_line(w, mine)
		request_sit()
		if _captures.has(1):
			fails.append("wreck take: started with %s" % what)
			_captures.erase(1)
			crew[1].erase("capture")
		if says != "" and not says in line:
			fails.append("wreck take: with %s the line reads '%s'" % [what, line])
	w.wreck = 5.0
	blocked.call("the reactor running hot", "")
	w.wreck = 0.0
	w.hp[brain] = w.max_hp[brain] * 0.4
	blocked.call("a cockpit at 40 %", "rebuild the " + Clarity.brain_word(w))
	# From every spot aboard, line and arrow lead there (deck and all).
	var overlay := load("res://scripts/interior/crew_overlay.gd")
	for tl in Interior.tiles(w):
		if not Interior.walkable(w, tl):
			continue
		var at: Vector3 = Interior.tile_center(tl)
		var job: Array = overlay.wreck_job(w, at)
		var off: bool = tl.y != w.cells[brain].y
		if Interior.in_reach(w, at, brain) != job.is_empty() or (not job.is_empty() and (job[0] != brain or ("DECK" in job[1]) != off)) or ("DECK" in Hulk.take_line(w, mine, at)) != off:
			fails.append("wreck take: from %s the way to the cockpit reads %s, '%s'" % [tl, job, Hulk.take_line(w, mine, at)])
			break
	# R beside it mends the cockpit, not whatever is worse next to it.
	for i in w.types.size():
		if i != brain:
			w.hp[i] *= 0.2
	if Interior.work_target(w, Interior.tile_center(Interior.seat_tile(w, "helm")), Hulk.ours(w, mine)) != brain:
		fails.append("wreck take: R at the cockpit mends something else first")
	for i in w.types.size():
		if i != brain:
			w.hp[i] = w.max_hp[i]
	w.hp[brain] = w.max_hp[brain]
	for i in thrusters:
		w.hp[i] = w.max_hp[i] * 0.4
	blocked.call("no thruster past half", "rebuild a THRUSTER")
	w.hp[thrusters[0]] = w.max_hp[thrusters[0]]
	var kept := []
	for i in w.types.size():
		if i != brain and i != thrusters[0] and Defs.family(w.types[i]) != "reactor":
			kept.append(i)
			w.hp[i] = 0.0
	if w.rest_fraction() < Hulk.HULL_LINE:
		blocked.call("a hull under the line", "mend any part")
	else:
		fails.append("wreck take: the guard's hull is not under the line")
	for i in kept:
		w.hp[i] = w.max_hp[i]
	_crew_test_wreck_doors(fails, w)
	crew[9102] = {"team": old, "ship": 0, "seat": "", "walk": id, "hp": 1.0, "dead": 0.0, "carry": 0, "item": {}}
	blocked.call("one of its old crew aboard", "READY TO TAKE")
	crew[9102].dead = 5.0
	# Strangers mend at half speed, its builders at full.
	if Hulk.mend_rate(w, mine) != 0.5 or Hulk.mend_rate(w, old) != 1.0:
		fails.append("wreck take: mending speed %.2f for strangers, %.2f for builders" % [Hulk.mend_rate(w, mine), Hulk.mend_rate(w, old)])
	request_sit()
	if not _captures.has(1):
		fails.append("wreck take: could not start (%s)" % capture_block(w, mine))
	for i in 60 * 5:
		_step_captures(1.0 / 60.0)
	crew[9102].dead = 0.0
	_step_captures(1.0 / 60.0)
	if _captures.has(1):
		fails.append("wreck take: went on with another team aboard")
	crew[9102].dead = 5.0
	request_sit()
	var waiting: int = _rebuild_queue.size()
	for i in int(60 * (Defs.CAPTURE_HOLD + 0.5)):
		_step_captures(1.0 / 60.0)
	if not w.alive or w.wreck >= 0.0 or w.team != mine:
		fails.append("wreck take: after the hold alive %s, clock %.1f, team %d" % [w.alive, w.wreck, w.team])
		crew.erase(9102)
		return
	if crew[1].ship != id or crew[1].seat != "helm":
		fails.append("wreck take: the captor is not in the cockpit")
	if _rebuild_queue.size() != waiting:
		fails.append("wreck take: its old team was given a second replacement")
	if w.shield_hp > 0.0 or w.battle_left > 0.0 and w.cooldown.max() <= 0.0:
		fails.append("wreck take: it starts with shields or loaded guns")
	if Hulk.mend_rate(w, mine) != 1.0:
		fails.append("wreck take: its new owners still mend at half speed")
	# It is a ship: it lives on, flies and shoots.
	for i in 60:
		w.simulate(1.0 / 60.0, self)
		w._check_destroyed(self)
	if not w.alive or w.count_alive("thruster") == 0:
		fails.append("wreck take: it died again within a second")
	# Its old crew may take it back after the next kill.
	w._hurt(brain, 99999.0, self)
	w._check_destroyed(self)
	if w.wreck <= 0.0:
		fails.append("wreck take: killed again it leaves no wreck")
	crew.erase(9102)
	w.team = old
	crew[1].ship = 0
	crew[1].seat = ""
	w.wreck = 0.0


## Scrap: a ship without a reactor leaves two bodies that drift apart; a late
## joiner sees them where they are.
func _crew_test_scrap(fails: Array, kill: Callable) -> void:
	scraps.clear()
	var s: Node = kill.call("Ranger", ["reactor"], 1600.0)
	if scraps.size() != 2:
		fails.append("scrap: a ship without a reactor left %d pieces" % scraps.size())
		return
	var a: Dictionary = scraps[0]
	var b: Dictionary = scraps[1]
	var at: Vector3 = s.global_position
	if not Scrap.near(self, at, -1).is_empty():
		fails.append("scrap: solid before the final blast")
	var run := func(secs: float) -> void:
		for i in int(secs * 60.0):
			Scrap.step(self, 1.0 / 60.0)
	run.call(-a.t + 0.05)
	var gap0: float = a.at.distance_to(b.at)
	run.call(1.0)
	var speed: float = a.at.distance_to(b.at) - gap0
	if speed < 2.0 or speed > 3.0:
		fails.append("scrap: drifts apart at %.1f m/s, not 2 to 3" % speed)
	run.call(14.0)
	var clear := INF
	for x in a.world:
		for y in b.world:
			clear = minf(clear, x[0].distance_to(y[0]) - x[1] - y[1])
	if clear < 5.0:
		fails.append("scrap: after 15 s only %.1f m of free space between the pieces" % clear)
	if FarHull.ASH.get_luminance() < 0.3 or not FarHull.edge(s, a.data.groups[0], a.data.mids[0], true).material_override.get_shader_parameter("tint").get_luminance() > 0.4:
		fails.append("scrap: too dark to be seen against space")
	if load("res://scripts/economy/econ_view.gd").wreck_tag(5.0).text != "SCRAP":
		fails.append("scrap: its tag does not say SCRAP")
	# Every square of it is solid, and what is solid is near a square.
	var parts := 0
	for p in [a, b]:
		var k: int = scraps.find(p)
		for i in p.data.groups[k]:
			parts += 1
			var w: Vector3 = Scrap.pose(p) * (s.cell_pos(i) - p.data.mids[k])
			if not rocks_near(w).any(func(r): return w.distance_to(r[0]) <= r[1]):
				fails.append("scrap: part %d (%s) is not solid" % [i, s.types[i]])
				break
	if parts < s.types.size() - 3:
		fails.append("scrap: only %d of %d parts are left" % [parts, s.types.size()])
	# A ship bounces off, and is told what it hit.
	var other: Node = ships[crew[1].ship] if ships.has(crew[1].ship) else kill.call("Sparrow", [], 2400.0)
	var was: Transform3D = other.global_transform
	var ball: Array = a.world[0]
	var out: Vector3 = (a.at - b.at).normalized()
	for w in a.world:
		if w[0].dot(out) > ball[0].dot(out):
			ball = w
	other.global_position = ball[0] + out * (ball[1] + other.radius * 0.7 - 0.2)
	other.velocity = -out * 20.0
	_collide_rocks(other)
	if other.velocity.dot(out) <= 0.0 or not "hit scrap" in str(other.get_meta("last_harm", "")):
		fails.append("scrap: a ship flies through it (%s, %s)" % [other.velocity, other.get_meta("last_harm", "")])
	other.global_transform = was
	other.velocity = Vector3.ZERO
	var suit := Scrap.hold_off(self, ball[0] + out * 0.3, -1)
	if suit.distance_to(ball[0]) < ball[1]:
		fails.append("scrap: a suit floats into it")
	# Somebody who joins now gets the same picture, without the ship.
	var told := Scrap.about(self)
	var want := [Scrap.pose(a), Scrap.pose(b)]
	scraps.clear()
	ships.erase(s.ship_id)
	for d in told:
		_scrap_apart(d)
	if told.size() != 1 or scraps.size() != 2:
		fails.append("scrap: a late joiner is told of %d ships, %d pieces" % [told.size(), scraps.size()])
	elif not Scrap.pose(scraps[0]).is_equal_approx(want[0]) or not Scrap.pose(scraps[1]).is_equal_approx(want[1]) or scraps[0].balls.size() != a.balls.size():
		fails.append("scrap: a late joiner sees the pieces elsewhere")
	ships[s.ship_id] = s
	scraps.clear()


## Crew experience (Skill): every number of the plan by the real rules.
func _crew_test_skill(fails: Array) -> void:
	var c: Dictionary = crew[1]
	var keep: Dictionary = c.duplicate(true)
	var at0 = avatar_pos.get(1)
	c["skill"] = Skill.fresh(c)
	if Skill.level(c, "fix") != 1 or not is_equal_approx(Skill.rate(c, "fix"), 1.25) or Skill.arms(c) != 4:
		fails.append("skill: a new Human starts at level 1 (%s)" % [c.skill])
	if Skill.rate({}, "fix") != 1.0 or Skill.arms({}) != Defs.CARRY_LOADS:
		fails.append("skill: a record without it is not today's baseline")
	var s: Node = null
	for id in ships:
		if ships[id].team == c.team and ships[id].alive and not ships[id].has_meta("covered"):
			s = ships[id]
			break
	# Work at a part in reach, one second at each level.
	s.fires = {}
	s.breaches = {}
	s.hacks = {}
	var part := -1
	var spot := Vector3.ZERO
	for t in Interior.tiles(s):
		var p := Interior.tile_center(t)
		if not Interior.can_stand(s, p) or not Interior.nearest_door(s, p, 1.7).is_empty():
			continue
		for i in s.types.size():
			if s.max_hp[i] >= 80.0 and s.hp[i] > 0.0 and Interior.in_reach(s, p, i):
				part = i
				spot = p
				break
		if part >= 0:
			break
	_put_on_foot(1, s.ship_id, spot)
	for l in [1, 4]:
		c = crew[1]
		c.skill.fix = [l, 0.0]
		s.set_module_hp(part, 1.0)
		for i in 60:
			work(s.ship_id, part, 1.0 / 60.0)
		var want: float = Defs.REPAIR_RATE * (1.0 + 0.25 * l)
		if absf(s.hp[part] - 1.0 - want) > 1.0:
			fails.append("skill: FIX %d mends %.1f a second, wanted %.1f" % [l, s.hp[part] - 1.0, want])
		if l == 1 and absf(c.skill.fix[1] - 1.5) > 0.05:
			fails.append("skill: a second of repair gave a Human %.2f points, wanted 1.5" % c.skill.fix[1])
	# CARRY: quick hands, every take and every load.
	var said := []
	for l in 5:
		var who := {"team": s.team, "carry": 0, "item": {}, "skill": {"carry": [l, 0.0]}}
		var src: int = range(s.types.size()).filter(func(i): return Defs.MODULES[s.types[i]].has("power_out"))[0]
		var by := Interior.tile_center(Interior.nearest_walkable(s, s.cells[src]))
		var ua: Dictionary = Interior.use_action(s, by, who, {}, 1)
		if ua.get("do", "") != "take_cell" or not is_equal_approx(float(ua.time), Defs.CELL_PICKUP_TIME / (1.0 + 0.25 * l)) or Skill.arms(who) != Defs.CARRY_LOADS:
			fails.append("skill: CARRY %d takes a battery in %s" % [l, ua])
		said.append(Skill.words(who, "carry"))
	if said[2] != "CARRY 2: you load 50 % faster" or said[4] != "CARRY 4: you load twice as fast":
		fails.append("skill: CARRY says %s" % [said])
	# Nothing broken, nothing earned.
	c.skill.fix = [1, 0.0]
	s.set_module_hp(part, s.max_hp[part])
	for i in 60:
		work(s.ship_id, part, 1.0 / 60.0)
	if c.skill.fix[1] > 0.0:
		fails.append("skill: working on a whole part earns points")
	# A level, the top, and death.
	c.skill.fix = [1, 199.0]
	Skill.earn(self, 1, "fix", 1.0)
	if c.skill.fix[0] != 2 or c.skill.fix[1] > 1.0 or Skill.words(c, "fix") != "FIX 2: you mend 50 % faster":
		fails.append("skill: no level 2 at 200 points (%s, %s)" % [c.skill.fix, Skill.words(c, "fix")])
	c.skill.fight = [4, 0.0]
	Skill.earn(self, 1, "fight", 999.0)
	if c.skill.fight != [4, 0.0]:
		fails.append("skill: past the top (%s)" % [c.skill.fight])
	c.skill.carry = [2, 150.0]
	# Hand weapons: the plan's table, a level 4 Human needs 3 shots for 100.
	var foe := {"team": 1 - int(c.team), "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	crew[9301] = foe
	avatar_pos[9301] = [s.ship_id, spot, 0.0, ""]
	for n in [[4, 3], [1, 4]]:
		c.skill.fight = [n[0], 0.0]
		foe.hp = Defs.CREW_HP
		var shots := 0
		while foe.hp > 0.0 and foe.walk != 0 and shots < 12:
			_pistol_cd.erase(1)
			shoot_crew(9301)
			shots += 1
		if shots != n[1]:
			fails.append("skill: FIGHT %d needs %d shots, the plan says %d" % [n[0], shots, n[1]])
		foe.walk = s.ship_id
		foe.dead = 0.0
		avatar_pos[9301] = [s.ship_id, spot, 0.0, ""]
	crew.erase(9301)
	avatar_pos.erase(9301)
	_kill(1)
	if c.skill.carry != [2, 0.0] or c.skill.fix != [2, 0.0]:
		fails.append("skill: death must take the points and leave the level (%s)" % [c.skill])
	# Somebody drops out and comes back under the same name.
	var names: Dictionary = Net.players.duplicate()
	Net.players[9302] = "Skill Test"
	crew[9302] = {"team": c.team, "ship": 0, "seat": "", "walk": 0, "hp": 1.0, "dead": 0.0, "skill": {"fix": [3, 5.0], "fight": [0, 0.0], "carry": [0, 0.0]}}
	Skill.step(self, 9.0)
	crew.erase(9302)
	Net.players[9303] = "Skill Test"
	crew[9303] = {"team": c.team, "ship": 0, "seat": "", "walk": 0, "hp": 1.0, "dead": 0.0, "skill": {"fix": [1, 0.0], "fight": [1, 0.0], "carry": [1, 0.0]}}
	Skill.step(self, 9.0)
	if Skill.level(crew[9303], "fix") != 3:
		fails.append("skill: levels are lost when somebody drops out and comes back")
	crew.erase(9303)
	Net.players = names
	skills_of.erase("Skill Test")
	crew[1] = keep
	if at0 == null:
		avatar_pos.erase(1)
	else:
		avatar_pos[1] = at0


## G's eight races (Skill.RACES): his numbers by the real rules.
## Three people must beat two people and a drone (vision): the same damage,
## everybody mending. A person here is a drone at a person's pace and work.
func _crew_test_drone_worth(fails: Array, s: Node, mend: int, at: Vector3i) -> void:
	var from := Interior.open_spot(s, s.cells[mend], Interior.tile_center(s.cells[mend]))
	var parts: Array = range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) in ["reactor", "shield", "thruster", "medbay", "laser", "control", "cannon"] and s.ghost[i] == 0)
	var took := {}
	for team: Array in [[1, 1, 1], [1, 1, 0], [1, 1]]:
		s.fires = {at: 1.0}
		for i in parts:
			s.hp[i] = 0.0
		s.house_drones = {}
		s.remove_meta("drone_minds")
		for k in team.size():
			var d := {"kind": "mend", "hp": 40.0, "at": from, "yaw": 0.0, "job": ""}
			if team[k] == 1:
				d.merge({"pace": 5.0, "mend": 1.0})
			s.house_drones[mend + 1000 * k] = d
		var t := 0.0
		while t < 400.0 and (not s.fires.is_empty() or parts.any(func(i): return s.hp[i] < s.max_hp[i])):
			var fire: Dictionary = s.fires
			for k in s.house_drones.keys():
				var d: Dictionary = s.house_drones[k].duplicate()
				var m: Dictionary = BayDrones._minds(s).get_or_add(k, BayDrones.new_mind())
				m.think -= 0.1
				m.wait -= 0.1
				BayDrones._mend(s, d, m, 0.1)
				s.house_drones[k] = d
			if fire.has(at) and s.fires.has(at):
				s.fires = {at: s.fires[at]}   # no spreading: the same work for all
			t += 0.1
		took[team] = t
		for i in parts:
			s.hp[i] = s.max_hp[i]
	print("[drones] %d parts and a fire: 3 people %.0f s, 2 and a drone %.0f s, 2 people %.0f s" % [parts.size(), took[[1, 1, 1]], took[[1, 1, 0]], took[[1, 1]]])
	if took[[1, 1, 1]] > took[[1, 1, 0]] * 0.95:
		fails.append("drones: 3 people take %.0f s, 2 and a drone %.0f s" % [took[[1, 1, 1]], took[[1, 1, 0]]])
	if took[[1, 1, 0]] > took[[1, 1]] * 0.98:
		fails.append("drones: a drone helps two people by nothing (%.0f s to %.0f s)" % [took[[1, 1]], took[[1, 1, 0]]])


## The base comes before your own ship only when that is all but lost, nobody
## aboard can mend it and the base is quicker; then it stays (specs/respawn-why.md).
func _crew_test_gives_up(fails: Array) -> void:
	var keep: Dictionary = crew.duplicate(true)
	var made := []
	for d in ["Vanguard", "Outpost"]:
		var id: int = _next_ship_id
		_next_ship_id += 1
		var data: Dictionary = DesignLib.get_design(d).duplicate(true)
		if d == "Outpost":
			data["base"] = true
		_spawner.spawn({"id": id, "team": 0, "design": d, "design_data": data, "slot": 0, "pos": Vector3(0, -6000, 900 * made.size()), "yaw": 0.0})
		made.append(ships[id])
	var s: Node = made[0]
	var home: Node = made[1]
	var brain := NearEnd.last_of(s, "brain")
	var go := func(weak: bool, friend: bool, fight: bool, pick := 0) -> int:
		crew.clear()
		_respawn_lines.clear()
		crew[1] = {"team": 0, "ship": 0, "seat": "", "walk": 0, "dead": 20.0, "last_ship": s.ship_id, "cool": 0.0}
		if pick != 0:
			crew[1]["pick"] = pick
		if friend:
			crew[9801] = {"team": 0, "ship": s.ship_id, "seat": "helm", "walk": 0, "dead": 0.0}
		s.hp[brain] = s.max_hp[brain] * (0.1 if weak else 1.0)
		s.set_meta("foe_hit_t", Defs.game_time() if fight else -100.0)
		home.set_meta("foe_hit_t", -100.0 if fight else Defs.game_time())   # out of a fight your ship is the quicker one
		NearEnd._memo = {}
		Respawn.step(self, 0.05)
		return int(crew[1].get("rs", {}).get("to", 0))
	if not Respawn.is_base(home) or brain < 0:
		fails.append("gives up: the scene proves nothing (base %s, cockpit %d)" % [Respawn.is_base(home), brain])
	for c in [[true, false, true, home], [false, false, true, s], [true, true, true, s], [true, false, false, s]]:
		var to: int = go.call(c[0], c[1], c[2])
		if to != c[3].ship_id:
			fails.append("gives up, nearly lost %s, friend aboard %s, in a fight %s: headed to %s" % [c[0], c[1], c[2], ships.get(to)])
	if go.call(true, false, true, s.ship_id) != s.ship_id:
		fails.append("gives up: a place picked by hand is taken away")
	go.call(true, false, true)
	var eyes := [s, home].map(func(x): return Controller.watch_words(x, Clarity.my_ship(self, crew[1])))
	if eyes[0] != "" or not eyes[1].begins_with("WATCHING ally: "):
		fails.append("dead, whose ship you see: %s" % [eyes])
	var said: String = Respawn.why(self, 1, home).lines[0]
	s.hp[brain] = s.max_hp[brain]
	NearEnd._memo = {}
	Respawn.step(self, 0.05)
	if crew[1].rs.to != home.ship_id or said != "at home: your Vanguard is nearly lost":
		fails.append("gives up: it changed back, or says '%s'" % said)
	crew.clear()
	crew.merge(keep)
	_respawn_lines.clear()
	for x in made:
		ships.erase(x.ship_id)
		x.queue_free()


## Who starts a bay's drone (vision 25 Dec): a crew of bots does, hired crewmates
## never. A mending bay starts for nobody, wants no Command Points and no battery.
func _crew_test_bay_hands(fails: Array) -> void:
	var keep: Dictionary = crew.duplicate(true)
	var id: int = _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": id, "team": 0, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": 0, "pos": Vector3(0, -6000, 0), "yaw": 0.0})
	var s: Node = ships[id]
	var rooms: Array = range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "cargo" and Interior.walkable(s, s.cells[i]))
	if rooms.size() < 2:
		fails.append("bay hands: no two rooms to turn into bays")
		s.queue_free()
		ships.erase(id)
		return
	var points: int = s.cp_needed()
	s.types[rooms[0]] = "drones"
	if s.cp_needed() != points or s.control_plan(0)[1].has(rooms[0]):
		fails.append("bay hands: a mending bay wants %d Command Points" % (s.cp_needed() - points))
	s.types[rooms[1]] = "drones_watch"
	s.cp_mode = 0
	s.crew_aboard = 8
	s._ctl_key = []
	s.assign_control()
	crew.clear()
	crew[9801] = {"team": 1, "ship": 0, "seat": "", "walk": id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	avatar_pos[9801] = [id, Interior.tile_center(Interior.seat_tile(s, "helm")), 0.0]
	s.fires = {s.cells[rooms[0]]: 1.0}
	s.reactor_store = 3.0
	for hired in [true, false]:
		s.crew_drones = 1 if hired else -1
		s.hand_seats = [CrewDrones.guns(s)[0]] if hired else []
		s.team = 0 if hired else 4   # pirates
		if not _bots_allowed(s.team, s) or boarders_aboard(s) != 1:
			fails.append("bay hands: the scene proves nothing (hired %s, bots %s, %d boarders)" % [hired, _bots_allowed(s.team, s), boarders_aboard(s)])
		var out := 0
		for k in 300:
			_time += 0.05
			BayDrones.step(self, s, 0.05)
			out = maxi(out, s.house_drones.size())
		if out != (0 if hired else 1) or s.house_drones.has(rooms[0]) or s.reactor_store != (3.0 if hired else 2.0):
			fails.append("bay hands, %s: %s out, %.0f batteries left" % ["crewmates" if hired else "pirates", s.house_drones, s.reactor_store])
	var a := BayDrones.use(s, rooms[0], 1)
	if a.do != "" or not a.text.contains("does not start") or BayDrones.start(self, s, rooms[0]):
		fails.append("bay hands: a person at a mending bay reads %s" % [a])
	crew.erase(9801)
	avatar_pos.erase(9801)
	ships.erase(id)
	s.queue_free()
	crew.merge(keep, true)


## Drones out of a bay (BayDrones): the start costs a battery and a body, the
## way is walked, work is half a person's, a watch drone is crew to be cleared.
func _crew_test_drones(fails: Array) -> void:
	var c: Dictionary = crew[1]
	var keep: Dictionary = c.duplicate(true)
	var at0 = avatar_pos.get(1)
	var s: Node = null
	for id in ships:
		if ships[id].team == c.team and ships[id].alive and not ships[id].has_meta("covered"):
			s = ships[id]
			break
	var locked: Dictionary = s.locked_doors.duplicate()
	s.locked_doors = {}
	s.fires = {}
	s.breaches = {}
	for i in s.types.size():
		if s.ghost[i] == 0:
			s.hp[i] = s.max_hp[i]
	# Two free rooms of this ship become bays.
	var free: Array = range(s.types.size()).filter(func(i): return Defs.family(s.types[i]) == "cargo" and Interior.walkable(s, s.cells[i]) and BayDrones.way(s, Interior.tile_center(s.cells[i]), func(_p, t): return t == Interior.seat_tile(s, "helm")) != null)
	if free.size() < 2:
		fails.append("drones: no two rooms to turn into bays")
		return
	var old := [s.types[free[0]], s.types[free[1]]]
	var mend: int = free[0]
	var watch: int = free[1]
	s.types[mend] = "drones"
	s.types[watch] = "drones_watch"
	c["race"] = "human"
	c.item = {}
	_put_on_foot(1, s.ship_id, Interior.open_spot(s, s.cells[mend], Interior.tile_center(s.cells[mend])))
	c = crew[1]
	c.dead = 0.0
	c.carry = 0
	var act := func() -> Dictionary: return Interior.use_action(s, avatar_pos[1][1], c, crew, 1)
	if act.call().get("do", "") == "drone_start":
		fails.append("drones: one starts without a battery")
	c.carry = 1
	var a: Dictionary = act.call()
	if a.get("do", "") != "drone_start" or int(a.get("module", -1)) != mend:
		fails.append("drones: a battery at the bay offers %s" % [a])
	if not BayDrones.start(self, s, mend) or BayDrones.start(self, s, mend) or BayDrones.bodies(s, mend) != BayDrones.BODIES - 1:
		fails.append("drones: start, second start or the body count is wrong (%d bodies)" % BayDrones.bodies(s, mend))
	# Nobody at the helm but a crew aboard: the bay still runs, not without them.
	var was := [s.helm_manned, s.crew_aboard, s.helm_empty_for, s.manned_seats]
	s.helm_manned = false
	s.helm_empty_for = Defs.CP_HOLD_SECONDS
	s.manned_seats = PackedStringArray()
	var runs := []
	for n in [1, 0]:
		s.crew_aboard = n
		s._ctl_key = []
		s.assign_control()
		runs.append(BayDrones.running(s, mend))
	if runs != [true, false]:
		fails.append("drones: no pilot, bay runs with 1 aboard / with 0: %s" % [runs])
	# Nobody flies, one person aboard: point defence is served first, unless [P] says guns.
	var mode: int = s.cp_mode
	var served := []
	s.types[mend] = "pd"
	s.crew_aboard = 1
	for m in [0, 1]:
		s.cp_mode = m
		s._ctl_key = []
		s.assign_control()
		served.append(s.is_online(mend))
	s.types[mend] = "drones"
	s.cp_mode = mode
	s.crew_aboard = 0
	s._ctl_key = []
	if served != [true, false]:
		fails.append("empty helm: point defence on in BALANCED / GUNS FIRST: %s" % [served])
	# A watch drone somebody started hunts on without them, one still in its bay does not wake.
	var left_on := []
	for started in [false, true]:
		if started:
			BayDrones._put(s, watch, {"kind": "watch", "hp": BayDrones.HP.watch, "at": Interior.tile_center(s.cells[watch]), "yaw": 0.0, "job": ""})
		s.assign_control()
		left_on.append(BayDrones.running(s, watch))
	s.hp[watch] = 0.0
	s.assign_control()
	left_on.append(BayDrones.running(s, watch))
	s.hp[watch] = s.max_hp[watch]
	BayDrones._drop(s, watch)
	if left_on != [false, true, false]:
		fails.append("drones: nobody aboard, the watch drone runs unstarted / started / with a broken bay: %s" % [left_on])
	s.helm_manned = was[0]
	s.crew_aboard = was[1]
	s.helm_empty_for = was[2]
	s.manned_seats = was[3]
	s._ctl_key = []
	s.assign_control()
	# A person may not outwork it by less than double: same fire, no walk.
	var far := -1
	var way_len := 0
	for i in s.types.size():
		var t: Vector3i = s.cells[i]
		if Interior.walkable(s, t):
			var w = BayDrones.way(s, s.house_drones[mend].at, func(_p, u): return u == t)
			if w != null and w.size() > way_len:
				way_len = w.size()
				far = i
	var ft: Vector3i = s.cells[far]
	s.fires = {ft: 1.0}
	var steps := 0
	var dt := 0.05
	var began := -1
	while s.fires.has(ft) and steps < 2400:
		s.fires = {ft: s.fires[ft]}
		var before: Vector3 = s.house_drones[mend].at
		BayDrones.step(self, s, dt)
		var now: Vector3 = s.house_drones[mend].at
		if Vector2(now.x - before.x, now.z - before.z).length() > 4.0 * dt and is_equal_approx(now.y, before.y):
			fails.append("drones: it jumped %.2f m in one step" % now.distance_to(before))
			break
		if not Interior.can_stand(s, now):
			fails.append("drones: it stands inside something at %s" % now)
			break
		if s.house_drones[mend].job == "fire" and began < 0:
			began = steps
		steps += 1
	var took := (steps - began) * dt
	var alone: float = Hazards.EXTINGUISH_TIME * 2.0   # never more than half a person
	if s.fires.has(ft) or began < way_len * FloorPlan.SPOT / BayDrones.PACE / dt * 0.8:
		fails.append("drones: the fire %d spots away: out %s, began after %d steps" % [way_len, not s.fires.has(ft), began])
	elif absf(took - alone) > 0.6:
		fails.append("drones: a fire took it %.1f s, wanted %.1f" % [took, alone])
	# No power: it stands still.
	var on: PackedByteArray = s.online.duplicate()
	s.fires = {s.cells[mend]: 1.0}
	s.online[mend] = 0
	var still: Vector3 = s.house_drones[mend].at
	for k in 40:
		BayDrones.step(self, s, dt)
	if s.house_drones[mend].at != still or s.house_drones[mend].job != "off":
		fails.append("drones: it walks without power")
	s.online = on
	s.fires = {}
	# A broken part gets mended, half as fast as a person.
	s.hp[far] = 0.0
	for k in 2400:
		BayDrones.step(self, s, dt)
		if s.hp[far] >= s.max_hp[far]:
			break
	if s.hp[far] < s.max_hp[far]:
		fails.append("drones: a broken %s is not mended (%d / %d)" % [s.types[far], s.hp[far], s.max_hp[far]])
	# Called back: home, body on the rack.
	c.carry = 0
	if act.call().get("do", "") != "drone_back":
		fails.append("drones: it cannot be called back (%s)" % [act.call()])
	BayDrones.call_back(s, mend)
	for k in 1200:
		BayDrones.step(self, s, dt)
	if s.house_drones.has(mend) or BayDrones.bodies(s, mend) != BayDrones.BODIES:
		fails.append("drones: called back, it is %s, bodies %d" % ["still out" if s.house_drones.has(mend) else "home", BayDrones.bodies(s, mend)])
	# A ship of bots starts one itself, with a battery, once there is work.
	s.reactor_store = 1.0
	BayDrones.step_bots(self, s)
	if not s.house_drones.is_empty():
		fails.append("drones: bots start one with nothing to do")
	s.fires = {ft: 1.0}
	BayDrones.step_bots(self, s)
	var hands := _time   # a person's time: battery, then the bay (QA round 30)
	while not s.house_drones.has(mend) and _time - hands < 20.0:
		_time += 1.0
		BayDrones.step_bots(self, s)
	if _time - hands < BayDrones.BOT_START:
		fails.append("drones: bots start one after %d s" % roundi(_time - hands))
	if not s.house_drones.has(mend) or s.reactor_store > 0.5:
		fails.append("drones: bots with a fire: started %s, battery left %.1f" % [s.house_drones.has(mend), s.reactor_store])
	_crew_test_drone_worth(fails, s, mend, ft)
	s.house_drones = {}
	s.fires = {}
	# A dock sells bodies back.
	s.drone_rack = {mend: 1}
	var paid := []
	for k in 5:
		BayDrones.refill(s, func(_x): return true, func(x): paid.append(x))
	if BayDrones.bodies(s, mend) != 3 or paid.size() != 2:
		fails.append("drones: a dock made %d bodies for %d payments" % [BayDrones.bodies(s, mend), paid.size()])
	# Two never stand in one spot: not waiting, not at the same broken part.
	for hurt in [false, true]:
		var spot: Vector3 = Interior.open_spot(s, ft, Interior.tile_center(ft))
		s.house_drones = {}
		s.remove_meta("drone_minds")
		for i in [mend, watch]:
			s.house_drones[i] = {"kind": "mend", "hp": 40.0, "at": spot, "yaw": 0.0, "job": ""}
		for k in 200:
			if hurt:
				s.hp[far] = 0.0   # never done
			BayDrones.step(self, s, dt)
		var gap: float = (s.house_drones[mend].at as Vector3).distance_to(s.house_drones[watch].at)
		if gap < BayDrones.GAP:
			fails.append("drones: two stand %.2f m apart, a broken part there: %s" % [gap, hurt])
		s.hp[far] = s.max_hp[far]
	s.house_drones = {}
	s.drone_rack = {}
	s.remove_meta("drone_minds")
	# The watch drone: walks to a boarder, shoots, must be cleared.
	BayDrones.start(self, s, watch)
	crew[9402] = c.duplicate(true)
	crew[9402].merge({"team": c.team + 1, "ship": -5, "walk": s.ship_id, "dead": 0.0, "hp": 100.0}, true)
	avatar_pos[9402] = [s.ship_id, Interior.open_spot(s, ft, Interior.tile_center(ft)), 0.0]
	var hit := 0
	var aimed := 0.0
	while crew[9402].hp > 80.0 and hit < 1600:
		BayDrones.step(self, s, dt)
		hit += 1
		if crew[9402].hp >= 100.0 and s.house_drones[watch].job == "aim":
			aimed += dt
	if absf(aimed - BayDrones.AIM) > 0.11:
		fails.append("drones: it takes aim for %.2f s before the first shot" % aimed)
	if crew[9402].hp > 80.0:
		fails.append("drones: the watch drone never shot the boarder")
	# Its turn is heard by the one it means, lower close by, not a deck away.
	var turn: Dictionary = s.house_drones[watch].duplicate()
	avatar_pos[9403] = [s.ship_id, turn.at, 0.0]
	var loud := [BayDrones.turn_db(self, s, turn, 9402), BayDrones.turn_db(self, s, turn, 9403)]
	avatar_pos[9403] = [s.ship_id, turn.at + Vector3(0, Interior.WALL_H * 1.5, 0), 0.0]
	loud.append(BayDrones.turn_db(self, s, turn, 9403))
	avatar_pos.erase(9403)
	if loud != [0.0, -8.0, -INF]:
		fails.append("drones: its turn is heard at %s dB" % [loud])
	# Losing somebody for a blink does not sound it again, another person or a later look does.
	var due := []
	for t in [[9402, 50.0], [9402, 50.13], [9403, 50.2], [9403, 50.2 + BayDrones.AIM]]:
		due.append(BayDrones.turn_due(s, 9999, t[0], t[1]))
	if due != [true, false, true, true]:
		fails.append("drones: its turn sounds %s" % [due])
	# It keeps its distance; somebody who walks into it makes it step back, and
	# the one it hunts can be told so until it has lost them.
	var apart := (turn.at as Vector3).distance_to(avatar_pos[9402][1])
	if apart < BayDrones.TOO_NEAR:
		fails.append("drones: it shoots from %.1f m" % apart)
	if BayDrones.hunts(s, 9402) != [watch] or not BayDrones.hunts(s, 1).is_empty():
		fails.append("drones: it hunts 9402, it says %s, and me: %s" % [BayDrones.hunts(s, 9402), BayDrones.hunts(s, 1)])
	# In the most open place of the deck: in a niche it only keeps an ELBOW.
	var wide := Interior.tile_of(turn.at)
	var most_ways := 0
	for t: Vector3i in Interior.tiles(s):
		var ways: int = Interior.tiles(s).keys().filter(func(q): return (q - t).length() < 3.0 and q.y == t.y and Interior.walkable(s, q) and Interior.edge_open(s, t, q)).size()
		if t.y == 0 and Interior.walkable(s, t) and ways > most_ways:
			most_ways = ways
			wide = t
	turn.at = Interior.open_spot(s, wide, Interior.tile_center(wide))
	s.house_drones[watch] = turn
	avatar_pos[9402][1] = turn.at
	for k in 60:
		BayDrones.step(self, s, dt)
		crew[9402].hp = 100.0
	apart = (s.house_drones[watch].at as Vector3).distance_to(avatar_pos[9402][1])
	if apart < BayDrones.TOO_NEAR:
		fails.append("drones: walked into, it stands %.1f m away after %.1f s" % [apart, 60 * dt])
	var gone: Array = avatar_pos[9402]
	avatar_pos.erase(9402)
	for k in ceili(BayDrones.FORGETS / dt) + 2:
		BayDrones.step(self, s, dt)
	if not BayDrones.hunts(s, 9402).is_empty():
		fails.append("drones: it still hunts somebody who left the ship")
	avatar_pos[9402] = gone
	if BayDrones.guards(s) != 1:
		fails.append("drones: a watch drone does not count as crew to be cleared")
	BayDrones.hurt(self, s, watch, BayDrones.HP.watch - 1.0, 9402)
	if not s.house_drones.has(watch):
		fails.append("drones: a watch drone died before %d" % BayDrones.HP.watch)
	BayDrones.hurt(self, s, watch, 2.0, 9402)
	if s.house_drones.has(watch) or BayDrones.guards(s) != 0 or BayDrones.bodies(s, watch) != 2:
		fails.append("drones: shot down, yet %s, bodies %d" % ["still there" if s.house_drones.has(watch) else "gone", BayDrones.bodies(s, watch)])
	# It kills, looks no more for the dead (it did, in the same tick), and goes
	# to wait near the bridge.
	BayDrones.start(self, s, watch)
	for k in 1800:
		BayDrones.step(self, s, dt)
	if avatar_pos.has(9402):
		fails.append("drones: a boarder who stands still lives 30 s with a watch drone")
	var bridge := Interior.tile_center(Interior.seat_tile(s, "helm"))
	if (s.house_drones[watch].at as Vector3).distance_to(bridge) > BayDrones.POST + 0.1:
		fails.append("drones: with nobody to hunt it waits %.1f m from the bridge" % (s.house_drones[watch].at as Vector3).distance_to(bridge))
	crew.erase(9402)
	avatar_pos.erase(9402)
	s.types[mend] = old[0]
	s.types[watch] = old[1]
	s.house_drones = {}
	s.drone_rack = {}
	s.locked_doors = locked
	crew[1] = keep
	if at0 != null:
		avatar_pos[1] = at0


## A bot at the helm works the mining lasers also with a person at the gun; a
## station of two guns is manned at the one that is left.
func _crew_test_manned(fails: Array) -> void:
	var team: int = crew[1].team
	var pro: Node = ships[spawn_design(team, "Prospector", Vector3(0, 9000, 0), 0.0, 0)]
	crew[779] = {"team": team, "ship": pro.ship_id, "seat": "gun1", "walk": 0, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	pro.manned_seats = PackedStringArray(["gun1"])
	var laser: int = pro.types.find("mining")
	var bots = Net.settings.get("bots", 1)
	Net.settings.bots = 1
	if not bot_at(pro, "helm"):
		fails.append("miner: no bot at the helm to test with")
	elif not ControlLinks.mining_manned(pro, laser, self):
		fails.append("miner: a person at the gun, a bot at the helm, and the mining lasers rest")
	pro.bot_out["helm"] = true
	if ControlLinks.mining_manned(pro, laser, self):
		fails.append("miner: nobody at the helm, and the mining lasers work")
	Net.settings.bots = bots
	crew.erase(779)
	var van: Node = ships[spawn_design(team, "Vanguard", Vector3(0, 9000, 400), 0.0, 0)]
	var two := []
	for q in van.seats():
		var on: Array = range(van.types.size()).filter(func(i): return q != "helm" and van.seat_of[i] == q)
		if on.size() > 1 and two.is_empty():
			two = [q, on]
	if two.is_empty():
		fails.append("station: no seat with two guns to test with")
	else:
		van.hp[two[1][0]] = 0.0
		if Interior.seat_part(van, two[0]) != two[1][1] or Interior.seat_tile(van, two[0]) != Interior.nearest_walkable(van, van.cells[two[1][1]]):
			fails.append("station: its first gun is gone and one still sits there")
	for s in [pro, van]:
		ships.erase(s.ship_id)
		s.queue_free()


## STATION: a load lasts 15 % longer a level, for guns and the boost, never
## added to a Zoltan's saving; no faster fire, no more damage.
func _crew_test_station(fails: Array) -> void:
	_crew_test_manned(fails)
	var keep: Dictionary = crew[1].duplicate(true)
	var c: Dictionary = crew[1]
	var s: Node = null
	var gun := -1
	for id in ships:
		if ships[id].team == c.team and ships[id].alive and not ships[id].has_meta("covered"):
			s = ships[id]
			for i in s.types.size():
				if Supply.kind(s.types[i]) == "energy" and str(s.seat_of[i]).begins_with("gun") and s.store_max[i] > 0.0 and s.hp[i] > 0.0:
					gun = i
			break
	if gun < 0:
		fails.append("station: no gun with a battery")
		return
	c.dead = 0.0
	c.walk = 0
	c.ship = s.ship_id
	c.seat = s.seat_of[gun]
	c["race"] = "human"
	c["skill"] = Skill.fresh(c)
	var had: float = s.store[gun]
	var shots := func(level: int, thrift: float) -> int:
		c.skill["station"] = [level, 0.0]
		s.thrift = {gun: thrift} if thrift < 1.0 else {}
		s.shots_saved = {}
		var n := 0
		for reload in 20:
			s.store[gun] = s.store_max[gun]
			while Supply.can_fire(s, gun) and n < 9999:
				Supply.use(s, gun)
				n += 1
		return n
	var base: int = shots.call(0, 1.0)
	for q in [[2, 1.0, 1.3], [4, 1.0, 1.6], [0, 0.5, 2.0], [4, 0.5, 2.0]]:
		var got: float = float(shots.call(q[0], q[1])) / base
		if absf(got - q[2]) > 0.06:
			fails.append("station: level %d, saving %.1f: %.2f times the shots, wanted %.1f" % [q[0], q[1], got, q[2]])
	s.thrift = {}
	s.shots_saved = {}
	s.store[gun] = had
	# Earned by hits, at most one a second; the pilot only while shots land.
	c.skill["station"] = [0, 0.0]
	shot_paid = {}
	fight_paid = {}
	for k in 5:
		Skill.hit(self, s.ship_id, c.seat)
	if absf(c.skill.station[1] - Skill.PER_SHOT * 1.5) > 0.01:
		fails.append("station: five hits at once gave %.1f points" % c.skill.station[1])
	# One fight, however many hits, pays PER_FIGHT; the next pays again.
	for k in 20:
		shot_paid = {}
		Skill.hit(self, s.ship_id, c.seat)
	if absf(c.skill.station[1] - Skill.PER_FIGHT * 1.5) > 0.01 or c.skill.station[0] != 0:
		fails.append("station: twenty hits in one fight gave level %d and %.1f points" % [c.skill.station[0], c.skill.station[1]])
	fight_paid[1][1] -= Skill.FIGHT_QUIET + 1.0
	shot_paid = {}
	Skill.hit(self, s.ship_id, c.seat)
	if absf(c.skill.station[0] * Skill.NEED_STATION[0] + c.skill.station[1] - (Skill.PER_FIGHT + Skill.PER_SHOT) * 1.5) > 0.01:
		fails.append("station: the next fight does not pay")
	fight_paid = {}
	var v0: Vector3 = s.velocity
	var hit0 = s.get_meta("foe_hit_t", -99.0)
	c.seat = "helm"
	s.velocity = Vector3(20, 0, 0)
	for hit in [false, true]:
		c.skill["station"] = [0, 0.0]
		s.set_meta("foe_hit_t", -99.0)
		s.set_meta("did_hit_t", Defs.game_time() if hit else -99.0)
		Skill.step_races(self)
		if (c.skill.station[1] > 0.0) != hit:
			fails.append("station: a pilot in a fight with hits %s earns %.2f" % [hit, c.skill.station[1]])
	s.velocity = v0
	s.set_meta("foe_hit_t", hit0)
	if Skill.words({"skill": {"station": [2, 0.0]}}, "station") != "STATION 2: your station runs 30 % longer on a load":
		fails.append("station: its line reads %s" % Skill.words({"skill": {"station": [2, 0.0]}}, "station"))
	crew[1] = keep


## Fire and lost air are the same for all: seated or standing, five seconds of
## warning, and it ends with the hole. Bots get up, mend it and sit down again.
func _crew_test_breath(fails: Array) -> void:
	var c: Dictionary = crew[1]
	var keep: Dictionary = c.duplicate(true)
	var at0 = avatar_pos.get(1)
	var s: Node = null
	for id in ships:
		if ships[id].team == c.team and ships[id].alive and not ships[id].has_meta("covered") and ships[id].seats().size() > 1:
			s = ships[id]
			break
	var air0: Dictionary = s.air.duplicate()
	var low0: Dictionary = s.air_low.duplicate()
	var hp0: PackedFloat32Array = s.hp.duplicate()
	var seat := "helm"
	var t := Interior.seat_tile(s, seat)
	s.fires = {}
	for seated in [true, false]:
		for r in ["human", "zoltan", "lanius"]:
			_put_on_foot(1, s.ship_id, Interior.tile_center(t))
			c = crew[1]
			c["race"] = r
			c.dead = 0.0
			c.erase("covered")
			if seated:
				c.walk = 0
				c.ship = s.ship_id
				c.seat = seat
			var lost := []
			for phase in ["warned", "airless", "sealed", "fire"]:
				c.hp = Skill.top_hp(c)
				s.air[t] = 100.0 if phase == "fire" else 0.0
				s.breaches = {} if phase in ["sealed", "fire"] else {t: 0.0}
				s.fires = {t: 1.0} if phase == "fire" else {}
				s.air_low[t] = Defs.game_time() - (1.0 if phase == "warned" else 6.0)
				_hurt_crew_inside(1.0)
				lost.append(snappedf(1.0 - c.hp / Skill.top_hp(c), 0.001))
			var share := 0.033
			var want := [0.0, 0.0 if r == "lanius" else share, 0.0, 0.16 if r == "zoltan" else 0.08]
			for k in 4:
				if absf(lost[k] - want[k]) > 0.002:
					fails.append("air: a %s %s loses %s of its health in a second (warned, no air, sealed, fire), wanted %s" % [r, "seated" if seated else "on foot", lost, want])
					break
	c.hp = 40.0
	_put_in_seat(1, s.ship_id, seat)
	if crew[1].hp > 40.0:
		fails.append("air: sitting down heals (40 -> %.0f)" % crew[1].hp)
	# Woken where there has been no air for long: whole until the picture is there, then it counts.
	crew[1]["race"] = "human"
	s.fires = {}
	s.breaches = {t: 0.0}
	for k in s.air:
		s.air[k] = 0.0
		s.air_low[k] = Defs.game_time() - 60.0
	Respawn.wake(self, 1, s)
	_put_on_foot(1, s.ship_id, Interior.tile_center(t))   # not at a medbay that heals meanwhile
	var woken := []
	for secs in [Respawn.EYES - 0.1, 1.2]:
		for k in roundi(secs * 10.0):
			_hurt_crew_inside(0.1)
		woken.append(crew[1].hp)
	if woken[0] != Skill.top_hp(crew[1]) or absf(Skill.top_hp(crew[1]) - woken[1] - Skill.top_hp(crew[1]) / 30.0 * 1.0) > 0.8 or crew[1].has("eyes"):
		fails.append("air: woken without air, health at the end of the black and 1 s on: %s" % [woken])
	# Bots: nobody of flesh aboard.
	_put_on_foot(1, 0, Vector3.ZERO)
	crew[1].walk = 0
	s.fires = {}
	var down: PackedStringArray = s.drones_down.duplicate()
	s.drones_down = PackedStringArray()
	s.set_meta("lab_crew", "hostile")
	CrewDrones.step(self, s, 0.05)   # a ship of NPCs now
	if seat in drone_seats(s):
		for harm in ["hole", "fire"]:
			s.bot_out = {}
			s.remove_meta("bot_fix")
			_drone_hp.erase([s.ship_id, seat])
			for k in s.air:
				s.air[k] = 100.0
			s.breaches = {t: 0.0} if harm == "hole" else {}
			s.fires = {t: 1.0} if harm == "fire" else {}
			var up := false
			var secs := 0.0
			while secs < 40.0 and (secs < 1.0 or not s.breaches.is_empty() or not s.fires.is_empty() or s.bot_out.has(seat)):
				if harm == "hole":
					s.air[t] = maxf(0.0, s.air[t] - 1.5) if not s.breaches.is_empty() else minf(100.0, s.air[t] + 0.5)
				s.oxygen = 90.0
				s.set_meta("air_why", {})
				BotFix.step(self, s, 0.1)
				up = up or s.bot_out.has(seat)
				secs += 0.1
			var left: float = _drone_hp.get([s.ship_id, seat], Defs.DRONE_HP)
			if not up or secs >= 40.0 or seat in s.drones_down or s.bot_out.has(seat):
				fails.append("air: a bot with a %s at its station: got up %s, %.0f s, dead %s, still up %s" % [harm, up, secs, seat in s.drones_down, s.bot_out.has(seat)])
			print("[air] a bot and a %s at its station: back in its seat after %.1f s with %d of %d health" % [harm, secs, left, Defs.DRONE_HP])
		# Air lost where nothing can be sealed (a hatch blown open): it flees, the
		# station is empty, and it is back in its seat once the room has air.
		var hatches: Array = s.doors.keys().filter(func(k): return Interior.is_hatch(k))
		if not hatches.is_empty():
			var doors_were: Dictionary = s.doors.duplicate()
			s.bot_out = {}
			s.remove_meta("bot_fix")
			_drone_hp.erase([s.ship_id, seat])
			s.fires = {}
			s.breaches = {}
			for k in s.air:
				s.air[k] = 100.0
			for k in s.doors:
				if s.doors[k] == Interior.DOOR_OPEN:
					s.doors[k] = Interior.DOOR_CLOSED
			for q: Vector3i in Interior.tiles(s):
				if Hazards.same_room(s, t, q):
					s.doors[Vector4i(q.x, q.y, q.z, hatches[0].w)] = Interior.DOOR_OPEN
			var fled := false
			var home_at := -1.0
			for k in 900:
				if k == 200:
					s.doors = doors_were
				s.set_meta("air_why", {})
				Hazards._step_air(s, 0.1)
				BotFix.step(self, s, 0.1)
				fled = fled or s.bot_out.has(seat) and k < 200
				if k > 200 and home_at < 0.0 and not s.bot_out.has(seat):
					home_at = (k - 200) * 0.1
			print("[air] a bot whose station lost its air for 20 s: fled %s, back %.1f s after the air came back" % [fled, home_at])
			if not fled or home_at < 0.0 or seat in s.drones_down:
				fails.append("air: a bot whose station had no air: fled %s, back after %.1f s, dead %s" % [fled, home_at, seat in s.drones_down])
			s.doors = doors_were
		# Calm: a hole that costs no air is sealed too, and a hurt one heals.
		var fought := [s.get_meta("foe_hit_t", -99.0), s.get_meta("last_fire", -99.0)]
		s.set_meta("foe_hit_t", -99.0)
		s.set_meta("last_fire", -99.0)
		var others := {}
		for id in ships:
			if ships[id] != s:
				others[id] = ships[id].alive
				ships[id].alive = false
		s.fires = {}
		s.bot_out = {}
		s.remove_meta("bot_fix")
		for k in s.air:
			s.air[k] = 100.0
		s.breaches = {t: 0.0}
		for k in 300:
			s.set_meta("air_why", {})
			BotFix.step(self, s, 0.1)
		if not s.breaches.is_empty():
			fails.append("air: nobody seals a hole that costs little air, out of a fight")
		if range(s.types.size()).any(func(i): return Defs.family(s.types[i]) == "medbay" and s.hp[i] > 0.0):
			_drone_hp[[s.ship_id, seat]] = 10.0
			s.oxygen = 100.0   # a whole ship: the hurt are looked after there too
			var bed := 0.0
			while bed < 90.0 and (drone_health(s, seat) < Defs.DRONE_HP or s.bot_out.has(seat)):
				BotFix.step(self, s, 0.1)
				bed += 0.1
			print("[air] a bot with a quarter of its health: healed and back after %.0f s" % bed)
			if bed >= 90.0:
				fails.append("air: a hurt bot does not heal in the medbay (%.0f of %.0f, out %s)" % [drone_health(s, seat), Defs.DRONE_HP, s.bot_out])
		for id in others:
			ships[id].alive = others[id]
		s.set_meta("foe_hit_t", fought[0])
		s.set_meta("last_fire", fought[1])
	else:
		fails.append("air: no bot at the helm to test (%s)" % [drone_seats(s)])
	s.drones_down = down
	s.remove_meta("lab_crew")
	s.bot_out = {}
	s.fires = {}
	s.breaches = {}
	s.air = air0
	s.air_low = low0
	s.hp = hp0
	s.oxygen = 100.0
	crew[1] = keep
	if at0 != null:
		avatar_pos[1] = at0


## Bots that board (BotBoard): the same way wherever people are, a locked door
## costs it as long as a person, a station empty while it is away, and no bot
## counts as a person of its team.
func _crew_test_boarder(fails: Array) -> void:
	var keep: Dictionary = crew.duplicate(true)
	var at0: Dictionary = avatar_pos.duplicate(true)
	var made := []
	for d in ["Ranger", "Wasp"]:
		var nid: int = _next_ship_id
		_next_ship_id += 1
		_spawner.spawn({"id": nid, "team": made.size() % 2, "design": d, "design_data": DesignLib.get_design(d), "slot": -1, "pos": Vector3(3000 + 300 * made.size(), 0, 3000), "yaw": 0.0})
		made.append(ships[nid])
	var s: Node = made[0]
	var home: Node = made[1]
	# The gunner goes aboard nobody while an enemy is aboard or on the way.
	var ids: Array = [BotBoard._boarded(self, home, s)]
	s.set_meta("bot_fix", {"gun1": {"goal": "board", "on": home.ship_id}})
	ids.append(BotBoard._boarded(self, home, s))
	s.remove_meta("bot_fix")
	if ids != [false, true]:
		fails.append("boarder: a ship about to be boarded sends its own gunner away (%s)" % [ids])
	var bought := []
	for on in [false, true]:
		TeamBot.BOARDING = on
		bought.append([0, 1, 2].map(func(tier): return range(12).filter(func(n): return TeamBot.war_category(n, tier) == "Boarding").size()))
	TeamBot.BOARDING = true
	if bought != [[0, 0, 0], [0, 2, 2]]:
		fails.append("boarder: bot teams buy boarding ships wrongly (%s)" % [bought])
	s.drones_down = PackedStringArray(s.seats())
	s.set_meta("bots_gone", true)
	home.set_meta("lab_crew", "hostile")
	var goal := Interior.seat_tile(s, "helm")
	var from := goal
	for t in Interior.tiles(s):
		if Interior.walkable(s, t) and BayDrones.way(s, Interior.tile_center(t), func(_p, u): return u == goal) != null and (t - goal).length_squared() > (from - goal).length_squared():
			from = t
	# Somebody stands where it cannot see them: in another place each time.
	var ways := []
	var hidden: Array = []
	var shut: Dictionary = s.doors.duplicate()
	for k in 3:
		crew = {9710: {"team": s.team, "ship": 0, "seat": "", "walk": 0 if k == 0 else s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}}
		avatar_pos = {} if k == 0 or hidden.is_empty() else {9710: [s.ship_id, Interior.tile_center(hidden[(k - 1) * (hidden.size() - 1)]), 0.0]}
		var id := BotBoard.make(self, home, "gun1")
		crew[id].walk = s.ship_id
		avatar_pos[id] = [s.ship_id, Interior.tile_center(from), 0.0, ""]
		if bot_at(home, "gun1") or not bot_at(home, "helm"):
			fails.append("boarder: its station is not the empty one")
		var trace := []
		for f in 40:
			BotBoard.step(self, 0.05)
			trace.append(avatar_pos[id][1])
		ways.append(trace)
		bot_minds.erase(id)
		s.doors = shut
		_door_hurt.clear()
		if k == 0:
			hidden = Interior.tiles(s).keys().filter(func(t): return Interior.walkable(s, t) and trace.all(func(q): return not Interior.line_of_sight(s, q, Interior.tile_center(t))))
	if hidden.size() < 2:
		fails.append("boarder: no place to hide from it, nothing tested")
	if ways[0] != ways[1] or ways[1] != ways[2]:
		fails.append("boarder: it walks another way when people stand elsewhere")
	# A locked door: as long as for a person.
	var door = null
	for k in s.doors:
		if not Interior.is_hatch(k) and k.y == from.y:
			door = k
	if door != null:
		s.locked_doors = {door: true}
		var here: Vector3i = Interior.door_tiles(door)[0]
		var past: Vector3i = Interior.door_tiles(door)[1]
		crew = {}
		var id := BotBoard.make(self, home, "gun1")
		crew[id].walk = s.ship_id
		var d := {"at": Interior.tile_center(here), "yaw": 0.0, "pace": 4.0, "job": ""}
		var m := BotBoard.mind()
		m.path = BayDrones.way(s, d.at, func(_p, t): return t == past)
		var t := 0.0
		while t < 30.0 and s.doors.get(door) != Interior.DOOR_BROKEN:
			BotBoard._walk(self, crew[id], s, d, m, 0.05)
			t += 0.05
		if t < Defs.LOCK_BREAK or t > Defs.LOCK_BREAK + 2.0:
			fails.append("boarder: a locked door holds it for %.1f s, a person for %.0f" % [t, Defs.LOCK_BREAK])
		if _team_has_humans(home.team) or _has_human(s.ship_id):
			fails.append("boarder: it counts as a person")
		crew[id].hp = 5.0
		_kill(id)
		BotBoard.step(self, 0.05)
		if crew.has(id) or not "gun1" in home.drones_down:
			fails.append("boarder: dead, and its station is manned (%s) or it is still listed" % [home.drones_down])
	bot_minds.clear()
	crew = keep
	avatar_pos = at0
	for n in made:
		ships.erase(n.ship_id)
		n.queue_free()


## Boarding parties (specs/boarding-party-plan.md): one battery readies every pod
## of a ship; two go together, to the ship with the fewest stations, for one
## room that is never the reactor; a dead hand takes nobody's station.
## A Pathfinder loses a pilot laser's room beside the cockpit (QA r94): a shut door
## holds the air, an open or broken one is a hull breach, shut or sealed it ends.
func _crew_test_lost_room(fails: Array) -> void:
	var nid: int = _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": nid, "team": 0, "design": "Pathfinder", "design_data": DesignLib.get_design("Pathfinder"), "slot": -1, "pos": Vector3(6000, 0, 6000), "yaw": 0.0})
	var s: Node = ships[nid]
	var helm := Interior.seat_tile(s, "helm")
	var gun := -1
	var door := Vector4i.ZERO
	for d: Vector3i in Interior.FLAT:
		var col: Array = Interior.tiles(s).get(helm + d, [])
		if not col.is_empty() and Defs.family(s.types[col[0]]) == "laser" and s.doors.has(Interior.door_key(helm, helm + d)):
			gun = col[0]
			door = Interior.door_key(helm, helm + d)
	if gun < 0:
		fails.append("lost room: no gun room with a door beside a Pathfinder's cockpit")
	else:
		s.damage_module(gun, 9999.0, 0.0, self)
		s.hp[gun] = 0.0
		s.ghost[gun] = 1
		if s.get("lost") != null and s.lost.size() > gun:
			s.lost[gun] = 1
		var got := []
		for how: Array in [["shut", Interior.DOOR_CLOSED], ["open", Interior.DOOR_OPEN], ["shut again", Interior.DOOR_CLOSED], ["broken", Interior.DOOR_BROKEN], ["sealed", Interior.DOOR_BROKEN]]:
			s.fires = {}
			if how[0] == "shut":
				s.breaches = {}
			var dd: Dictionary = s.doors.duplicate()
			dd[door] = how[1]
			s.doors = dd
			if how[0] == "sealed":
				Hazards.work(s, Interior.tile_center(helm), Hazards.PATCH_TIME + 0.1)
			for k in 1800:
				Hazards._step_air(s, 0.05)
			got.append([how[0], s.breaches.has(helm), float(s.air.get(helm, 100.0)) > 80.0, Hazards.hole_door(s, helm).size()])
		if not Interior.severed(s, Vector3i(door.x, door.y, door.z)) and not Interior.severed(s, Interior.door_tiles(door)[1]):
			fails.append("lost room: the gun's room still stands")
		elif got != [["shut", false, true, 0], ["open", true, false, 1], ["shut again", false, true, 0], ["broken", true, false, 0], ["sealed", false, true, 0]]:
			fails.append("lost room beside the cockpit: [door, breach, air, a door to shut] = %s" % [got])
		else:
			_crew_test_step_out(fails, s, helm, door)
	ships.erase(nid)
	s.queue_free()


## Out through that door and home round the hull (vision, 25 Dec).
func _crew_test_step_out(fails: Array, s: Node, helm: Vector3i, door: Vector4i) -> void:
	var keep: Dictionary = crew.duplicate(true)
	var at0: Dictionary = avatar_pos.duplicate(true)
	var hole: Vector3i = Interior.door_tiles(door)[1] if Interior.door_tiles(door)[0] == helm else Interior.door_tiles(door)[0]
	var by_door := Interior.tile_center(helm).lerp(Interior.door_mid(door), 0.5)
	var out := {}
	var got := []
	s.remove_meta("lost_ways")   # it was sealed by hand a moment ago
	for how in ["shut", "open", "sealed"]:
		evas.erase(1)
		var dd: Dictionary = s.doors.duplicate()
		dd[door] = {"sealed": Interior.DOOR_BROKEN, "shut": Interior.DOOR_CLOSED, "open": Interior.DOOR_OPEN}[how]
		s.doors = dd
		Hazards._step_air(s, 0.05)
		if how == "sealed":
			s.breaches = {}
			Hazards._step_air(s, 0.05)
		_put_on_foot(1, s.ship_id, by_door)
		crew[1].team = s.team
		crew[1].erase("eva_in_at")
		if how == "open":   # your back to it: E still shuts the door the air goes out of
			var mid := Interior.door_mid(door) - by_door
			if Interior.use_door(s, by_door, atan2(mid.x, mid.z)) != [door]:
				fails.append("door: E leaves the open door to a hole and takes %s" % [Interior.use_door(s, by_door, atan2(mid.x, mid.z))])
		var said := Hazards.space_ways(s, helm).map(func(w): return [w[0] == door, w[2]])
		eva_step_out()
		got.append([how, said, evas.has(1)])
		if how == "open" and evas.has(1):
			out = evas[1].duplicate()
	if got != [["shut", [[true, true]], false], ["open", [[true, false]], true], ["sealed", [], false]]:
		fails.append("step out: [door, the ways it names, outside] = %s" % [got])
	elif Eva.entries(self, s.team, out.pos, Eva.ENTER_DIST).filter(func(w): return w.ship == s and not w.hatch).is_empty():
		fails.append("step out: no way back in at the hole %s" % hole)
	else:
		evas[1] = out
		eva_enter_as(1)
		if evas.has(1) or int(crew[1].walk) != s.ship_id or not Interior.can_stand(s, avatar_pos[1][1]):
			fails.append("step out: not home again: %s" % [crew[1]])
	evas.erase(1)
	crew = keep
	avatar_pos = at0


func _crew_test_party(fails: Array) -> void:
	var parties := BotBoard.PARTIES
	BotBoard.PARTIES = true
	var keep: Dictionary = crew.duplicate(true)
	var at0: Dictionary = avatar_pos.duplicate(true)
	var made := []
	for d in ["Siege Barge", "Vanguard", "Ranger"]:
		var nid: int = _next_ship_id
		_next_ship_id += 1
		_spawner.spawn({"id": nid, "team": 1 if made.is_empty() else 0, "design": d, "design_data": DesignLib.get_design(d), "slot": -1, "pos": Vector3(5000 + 90 * made.size(), 0, 5000), "yaw": 0.0})
		made.append(ships[nid])
	var home: Node = made[0]
	var bays: Array = range(home.types.size()).filter(func(i): return home.types[i] == "pod")
	home.load_pods()
	var seen := []
	for b: int in bays:
		home.pod_left(b, _time)
		seen.append(bays.filter(func(i): return home.pod_ready(i)).size())
	if bays.size() != 4 or seen != [3, 2, 1, 0] or home.pod_loaded or home.pod_back(bays[0], _time) or not home.pod_back(bays[0], _time + Defs.POD_COOLDOWN):
		fails.append("pods: one charge sends %s of %d pods" % [seen, bays.size()])
	home.load_pods()
	home.pod_left(bays[0], _time)
	if not home.cell_sink_wants(bays[0]) or home.cell_sink_wants(bays[1]):
		fails.append("pods: a bay whose pod has left takes no battery, or one with a pod does")
	home.cell_sink_add(bays[0])
	if not bays.all(func(i): return home.pod_ready(i)):
		fails.append("pods: a battery does not ready every pod")
	# Two enemies, both open: the one with fewer stations at work.
	for s: Node in made.slice(1):
		s.set_meta("lab_crew", "hostile")
		for i in s.types.size():
			if Defs.family(s.types[i]) == "thruster":
				s.damage_module(i, s.hp[i], 0.0, self)
	home.target_id = made[1].ship_id
	home.set_meta("board_fight", [made[1].ship_id, BotBoard.FOUGHT, 0.0])
	if BotBoard.stations(self, made[2]) >= BotBoard.stations(self, made[1]) or BotBoard.pick(self, home) != made[2]:
		fails.append("boarder: it picks %s with %d stations, not the one with %d" % [BotBoard.pick(self, home).display_name(), BotBoard.stations(self, made[1]), BotBoard.stations(self, made[2])])
	for s: Node in made.slice(1):
		var m := BotBoard.mind()
		var room := BotBoard._prize(s, m)
		var fam := Defs.family(s.types[room]) if room >= 0 else ""
		if fam != ("shield" if s == made[1] else fam) or fam == "reactor" or room < 0:
			fails.append("boarder: aboard a %s it goes for the %s" % [s.design_name, fam])
		s.hp[room] = 0.0
		if BotBoard._prize(s, m) >= 0 or not m.has("done"):
			fails.append("boarder: its room is broken and it does not go home")
	if BotBoard.big(DesignLib.get_design("Dart")) or not BotBoard.big(made[2].design) or not BotBoard.big(DesignLib.get_design("Prospector")):
		fails.append("boarder: a shuttle is boarded, or a corvette is not")
	# A lone player is not picked for being alone, a ship with nobody aboard never.
	made[2].remove_meta("lab_crew")
	made[2].crew_drones = 0
	crew[9801] = {"team": 0, "ship": made[2].ship_id, "seat": "helm", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var alone := [BotBoard.stations(self, made[2]) == made[2].seats().size(), BotBoard._target(self, home, made[2])]
	crew.erase(9801)
	alone.append(BotBoard._target(self, home, made[2]))
	made[2].crew_drones = -1
	made[2].set_meta("lab_crew", "hostile")
	if alone != [true, true, false]:
		fails.append("boarder: one person aboard [counts as a whole crew, is prey], nobody aboard [is prey] = %s" % [alone])
	var id := BotBoard.make(self, home, BotBoard.HAND)
	# Aboard an enemy: its whole team holds fire at that ship, not for ever.
	var held := []
	crew[id].walk = made[2].ship_id
	for secs: float in [0.0, BotBoard.HOLD_FIRE + 1.0]:
		bot_minds[id].aboard = secs
		held.append([BotBoard.aboard_of(self, home.team, made[2]), BotBoard.aboard_of(self, home.team, made[1]), BotBoard.aboard_of(self, made[1].team, made[2])])
	if held != [[true, false, false], [false, false, false]]:
		fails.append("boarder: its team's guns hold fire wrongly: %s" % [held])
	crew[id].walk = 0
	var down: int = home.drones_down.size()
	_kill(id)
	if not home.has_meta("hand_lost") or home.drones_down.size() != down:
		fails.append("boarder: the dead hand took somebody's station")
	BotBoard.PARTIES = parties
	bot_minds.clear()
	crew = keep
	avatar_pos = at0
	for n in made:
		ships.erase(n.ship_id)
		n.queue_free()


## A friend's station (SeatSwap): asking moves nobody, giving seats exactly the
## one who asked, away and designing let go at once, a stun stops all of it.
## Crew drones you buy (CrewDrones): an empty gun stays empty unless one sits
## there, friends always get the seat, the rest carry, the dead come back.
func _crew_test_hired(fails: Array) -> void:
	var keep: Dictionary = crew.duplicate(true)
	var made := []
	for k in 2:
		var id: int = _next_ship_id
		_next_ship_id += 1
		_spawner.spawn({"id": id, "team": k, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": 0, "pos": Vector3(0, -3000, 300 * k), "yaw": 0.0})
		made.append(ships[id])
	var s: Node = made[0]
	var foe: Node = made[1]
	crew.clear()
	crew[1] = {"team": 0, "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_put_in_seat(1, s.ship_id, "helm")
	var run := func(secs: float):
		for k in int(secs * 20.0):
			_time += 0.05
			CrewDrones.step(self, s, 0.05)
			BayDrones.step(self, s, 0.05)
	CrewDrones.step(self, s, 0.05)
	CrewDrones.step(self, foe, 0.05)
	if not CrewDrones.on(s) or CrewDrones.on(foe):
		fails.append("no automation: the rule holds on your ship %s, on a ship of NPCs %s" % [CrewDrones.on(s), CrewDrones.on(foe)])
	run.call(0.1)
	_crew_test_empty_seats(fails, s)
	_crew_test_empty_helm(fails, s, foe)
	var rule := Supply.helm_energy
	for on in [false, true]:   # waits behind a switch, checked both ways
		Supply.helm_energy = on
		_crew_test_helm_energy(fails, s)
	Supply.helm_energy = rule
	var guns := CrewDrones.guns(s)
	if guns.size() < 2 or not drone_seats(s).is_empty() or _crew_aboard(s) != 1 or guns.any(func(g): return bot_at(s, g)):
		fails.append("hired: no drone paid for, yet somebody mans %s (guns %s, %d aboard)" % [drone_seats(s), guns, _crew_aboard(s)])
	# A new one is on its feet and carries. It walks to the gun it is given.
	s.crew_drones = 1
	run.call(1.0)
	if not s.hand_seats.is_empty() or CrewDrones._walkers(s) != [-1] or Array(s.crew_jobs) != ["carry"] or CrewDrones.points(s) != CrewDrones.CP or _crew_aboard(s) != 1:
		fails.append("hired: a new one is at %s, on foot %s, told %s, %d points" % [s.hand_seats, CrewDrones._walkers(s), s.crew_jobs, CrewDrones.points(s)])
	var dry := -1
	for i in s.types.size():
		if s.store_max[i] > 0.0 and Supply.kind(s.types[i]) == "energy" and dry < 0:
			dry = i
		elif s.store_max[i] > 0.0:
			s.store[i] = s.store_max[i]
	s.store[dry] = 0.0
	s.reactor_store = 3.0
	run.call(1.0)
	if s.store[dry] > 0.0:
		fails.append("hired: a battery jumped to the %s" % s.types[dry])
	run.call(60.0)
	if s.store[dry] < s.store_max[dry] or s.reactor_store > 2.5:
		fails.append("hired: told to carry it carries nothing (%s %.1f of %.1f, %s)" % [s.types[dry], s.store[dry], s.store_max[dry], s.house_drones])
	if CrewDrones.give(self, s, 0, "helm") == "" or CrewDrones.give(self, s, 1, guns[0]) == "" or CrewDrones.give(self, s, 0, guns[0]) != "":
		fails.append("hired: it takes the helm, one that is not there takes a job, or the first takes none")
	run.call(40.0)
	if Array(s.hand_seats) != [guns[0]] or bot_at(s, "helm") or not CrewDrones._walkers(s).is_empty() or drone_seats(s) != [guns[0]]:
		fails.append("hired: told %s it is at %s, on foot %s" % [guns[0], s.hand_seats, s.house_drones])
	# It shoots at the pilot's lock, not at who shot at us.
	s.target_id = 0
	run.call(0.1)
	if not Bot.think(s, guns[0], self).is_empty() or not CrewDrones.line(self, s).contains("waits"):
		fails.append("hired: it shoots without a lock (%s)" % CrewDrones.line(self, s))
	s.target_id = foe.ship_id
	run.call(0.1)
	if not Bot.think(s, guns[0], self).has("aim") or CrewDrones.line(self, s) != "CREWMATE: shoots at " + foe.display_name():
		fails.append("hired: with a lock it says '%s'" % CrewDrones.line(self, s))
	# Its room burns: it gets out, puts out nothing, and is back when that is over.
	var seat_at := Interior.seat_tile(s, guns[0])
	s.fires = {seat_at: 5.0}
	run.call(8.0)
	var ran := [s.hand_seats.is_empty(), s.fires.has(seat_at), CrewDrones._walkers(s).size()]
	s.fires = {}
	run.call(30.0)
	if ran != [true, true, 1] or Array(s.hand_seats) != [guns[0]]:
		fails.append("hired: its room burns: [gets out, fire left alone, alive] = %s, after it at %s" % [ran, s.hand_seats])
	# A friend takes its gun: it makes room and carries, it takes no other.
	crew[9801] = {"team": 0, "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	_put_in_seat(9801, s.ship_id, guns[0])
	run.call(40.0)
	if not s.hand_seats.is_empty() or CrewDrones._walkers(s).size() != 1 or Array(s.crew_jobs) != ["carry"]:
		fails.append("hired: pushed off its gun it is at %s, told %s" % [s.hand_seats, s.crew_jobs])
	if BayDrones.guards(s) != 1:
		fails.append("hired: one on its feet does not count as crew aboard")
	if CrewDrones.give(self, s, 0, guns[0]) == "":
		fails.append("hired: it is given the gun a friend sits at")
	crew.erase(9801)
	# Two of them, one gun: the second one gets it, the first carries.
	s.crew_drones = 2
	run.call(0.1)
	CrewDrones.give(self, s, 0, guns[0])
	CrewDrones.give(self, s, 1, guns[0])
	if Array(s.crew_jobs) != ["carry", guns[0]]:
		fails.append("hired: two are told the same gun: %s" % [s.crew_jobs])
	s.crew_drones = 1
	run.call(0.1)
	# Shot: one fewer, back out of a fight by the medbay with its job, paid once.
	CrewDrones.give(self, s, 0, guns[1])
	run.call(0.1)
	var foot: int = CrewDrones._walkers(s)[0]
	BayDrones.hurt(self, s, foot, 999.0, 0)
	run.call(0.2)
	if s.drones_lost != 1 or CrewDrones.alive(s) != 0 or not CrewDrones._walkers(s).is_empty():
		fails.append("hired: shot dead, %d alive, %d on foot" % [CrewDrones.alive(s), CrewDrones._walkers(s).size()])
	if not CrewDrones.empty_line(s, guns[1]).contains("dead"):
		fails.append("hired: the bar does not say its crewmate is dead")
	s.last_hit = -999.0
	s.last_fired = -999.0
	s.target_id = 0
	foe.position.y -= 9000.0
	_time += 60.0
	if not Respawn.fighting(self, s) and Respawn.station(s).why == "":
		for k in int(Respawn.queue_time(s) * 20.0) + 40:
			_step_drone_returns(s, 0.05)
			if k == 20 and (CrewDrones.back_in(s) != ceili(Respawn.queue_time(s) - 1.05) or CrewDrones.health(s, 0) > 0.0):
				fails.append("hired: a second in the queue the chip says %d s, health %.1f" % [CrewDrones.back_in(s), CrewDrones.health(s, 0)])
		if s.drones_lost != 0 or s.crew_drones != 1 or CrewDrones.back_in(s) != -1:
			fails.append("hired: the medbay does not bring it back (%d lost)" % s.drones_lost)
	else:
		fails.append("hired: the test ship has no quiet medbay (%s, fighting %s)" % [Respawn.station(s), Respawn.fighting(self, s)])
	# Killed at its gun: the gun is empty, not run by a ghost.
	run.call(60.0)
	if Array(s.hand_seats) != [guns[1]]:
		fails.append("hired: back from the medbay it is at %s, told %s" % [s.hand_seats, s.crew_jobs])
	else:
		drone_down(s, guns[1])
		run.call(0.2)
		if bot_at(s, guns[1]) or s.drones_lost != 1:
			fails.append("hired: dead at %s, yet it is manned" % guns[1])
	# Fewer than three alive: the buyer is told that boarders can take the ship.
	for n in [1, 2, 3]:
		s.crew_drones = n
		s.drones_lost = 0
		if CrewDrones.alone(self, s).is_empty() != (n >= 3):
			fails.append("hired: %d aboard, the yard says '%s' of a ship left alone" % [n, CrewDrones.alone(self, s)])
	s.drones_lost = 1
	if CrewDrones.alone(self, s).size() != 2:
		fails.append("hired: one of three is dead, and nothing says that boarders can take the ship")
	var bay: int = Array(s.types).find_custom(func(t): return Defs.family(t) == "medbay")
	if bay < 0:
		bay = s.types.find("cargo")
	var was: String = s.types[bay]
	s.types[bay] = "drones_watch"
	BayDrones._put(s, bay, {"kind": "watch", "hp": BayDrones.HP.watch, "at": Vector3.ZERO, "yaw": 0.0, "job": ""})
	s.assign_control()
	s.online[bay] = 1
	var stands: Array = CrewDrones.alone(self, s)
	BayDrones._drop(s, bay)
	if not stands.is_empty() or CrewDrones.alone(self, s).is_empty():
		fails.append("hired: with a watch drone up the yard says %s" % [stands])
	s.types[bay] = was
	# More than guns: at most one a station, and nobody else's ship keeps them.
	s.drones_lost = 0
	s.crew_drones = CrewDrones.room(s)
	if CrewDrones.refusal(s) == "":
		fails.append("hired: a full ship sells one more")
	run.call(0.2)
	if s.hand_seats.size() + CrewDrones._walkers(s).size() != s.crew_drones:
		fails.append("hired: %d paid, %d at guns, %d on foot" % [s.crew_drones, s.hand_seats.size(), CrewDrones._walkers(s).size()])
	CrewDrones.taken(s)
	run.call(0.1)
	if s.crew_drones != 0 or not s.hand_seats.is_empty() or not s.house_drones.is_empty():
		fails.append("hired: a taken ship keeps its crewmates")
	for x in made:
		ships.erase(x.ship_id)
		x.queue_free()
	crew = keep


## One person flies a Vanguard, every other station is empty: nothing a person
## could use is off, the guns nobody sits at are off first and go on as soon as
## somebody sits down, and nobody shoots, carries, mends or flies.
func _crew_test_empty_seats(fails: Array, s: Node) -> void:
	var settle := func() -> Dictionary:
		s.manned_seats = PackedStringArray(s.seats().filter(func(q): return seat_taken(s.ship_id, q)))
		s.helm_manned = "helm" in s.manned_seats
		s.crew_aboard = _crew_aboard(s)
		s._ctl_key = []
		s.assign_control()
		var off := {}
		for i in s.types.size():
			if s.hp[i] > 0.0 and s.online[i] != 1:
				off[s.seat_of[i] if Defs.MODULES[s.types[i]].has("weapon") else s.types[i]] = true
		return off
	for prio in Defs.CP_MODES.size():
		s.cp_mode = prio
		var off: Dictionary = settle.call()
		if off.is_empty() or off.keys().any(func(k): return not str(k).begins_with("gun") and k != "control"):   # nobody sits in the control room
			fails.append("empty seats: %s, one person at the helm, off are %s" % [Defs.CP_MODES[prio].name, off.keys()])
		if s.offline_note("helm") != "":
			fails.append("empty seats: a gun nobody sits at reads as a fault (%s)" % s.offline_note("helm"))
	s.cp_mode = 0
	for seat: String in CrewDrones.guns(s):
		crew[9801] = {"team": 0, "ship": 0, "seat": "", "walk": s.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		_put_in_seat(9801, s.ship_id, seat)
		var off: Dictionary = settle.call()
		if off.has(seat):
			fails.append("empty seats: somebody sits at %s and it stays off (%s)" % [seat, off.keys()])
	crew.erase(9801)
	settle.call()
	var id: int = _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": id, "team": 0, "design": "Citadel", "design_data": DesignLib.get_design("Citadel"), "slot": 0, "pos": Vector3(0, -6000, 0), "yaw": 0.0})
	var big: Node = ships[id]
	big.crew_drones = 0
	big.crew_aboard = 3   # = its CREW NEEDED
	big.helm_manned = true
	big.manned_seats = PackedStringArray(["helm", "control"])
	big.assign_control()
	var dark := range(big.types.size()).filter(func(i): return big.hp[i] > 0.0 and big.online[i] != 1 and CrewDrones.worked(big, i))
	if range(big.types.size()).filter(func(i): return Defs.MODULES[big.types[i]].has("weapon") and big.seat_of[i] != "helm" and CrewDrones.worked(big, i)).is_empty() or not dark.is_empty():
		fails.append("control room: with three aboard these are off: %s" % [dark.map(func(i): return big.types[i])])
	ships.erase(id)
	big.queue_free()
	var full: Array = s.store.duplicate()
	var at := range(s.types.size()).find_custom(func(i): return s.store_max[i] > 0.0 and Supply.kind(s.types[i]) == "energy")
	s.store[at] = 0.0
	s.reactor_store = 3.0
	for k in 40 * 20:
		Supply.step(s, 0.05, self)
		BotFix.step(self, s, 0.05)
	if s.store[at] > 0.0 or not s.bot_out.is_empty() or s.seats().any(func(q): return bot_at(s, q)):
		fails.append("empty seats: after 40 s somebody carried (%.1f), left a seat (%s) or sits at one" % [s.store[at], s.bot_out])
	for i in full.size():
		s.store[i] = full[i]


## The pilot stands up: the ship keeps its movement for as long as the cockpit
## has energy, then drifts; the parts the screen names go off when it says so.
## Flying lives off the cockpit's battery (vision, 25 Dec).
func _crew_test_helm_energy(fails: Array, s: Node) -> void:
	var cock := Supply.cockpit_of(s)
	var full: float = s.store_max[cock]
	var was := [s.velocity, s.helm_manned, s.store[cock]]
	s.helm_manned = true
	var uses := func(speed: float) -> float:
		s.store[cock] = full
		s.velocity = Vector3(0, 0, -speed)
		for k in 100:
			Supply._helm_drain(s, 0.1)
		return full - s.store[cock]
	var flown: float = uses.call(20.0)
	if not Supply.helm_energy:
		s.store[cock] = full
		var fed: Vector2 = s.turn_limits(s.turn_thrusters(), float(s.total_cells))
		s.store[cock] = 0.0
		if flown != 0.0 or HelmLines.dry(s) != "" or s.turn_limits(s.turn_thrusters(), float(s.total_cells)) != fed or Supply.last_shot() != 1.0:
			fails.append("helm energy: switched off, and it still uses %.2f or says '%s'" % [flown, HelmLines.dry(s)])
		s.velocity = was[0]
		s.helm_manned = was[1]
		s.store[cock] = was[2]
		return
	var stands: float = uses.call(0.0)
	if absf(flown - full * 10.0 / Supply.HELM_LASTS) > 0.01 or stands != 0.0:
		fails.append("helm energy: 10 s flown take %.2f of %.0f, standing %.2f" % [flown, full, stands])
	if Supply.HELM_LASTS <= Autopilot.LASTS:
		fails.append("helm energy: the autopilot must need more than a pilot")
	var quick: Vector2 = s.turn_limits(s.turn_thrusters(), float(s.total_cells))
	if Supply.helm_dry(s) or HelmLines.dry(s) != "":
		fails.append("helm energy: full and it reads '%s'" % HelmLines.dry(s))
	s.store[cock] = 0.0
	var slow: Vector2 = s.turn_limits(s.turn_thrusters(), float(s.total_cells))
	if not slow.is_equal_approx(quick * Supply.HELM_DRY_TURN) or not HelmLines.dry(s).begins_with("NO ENERGY IN THE "):
		fails.append("helm energy: dry it turns %s of %s and reads '%s'" % [slow, quick, HelmLines.dry(s)])
	s.helm_manned = false
	s.store[cock] = full
	s.velocity = Vector3(0, 0, -20)
	Supply._helm_drain(s, 10.0)
	if s.store[cock] != full or Supply.helm_dry(s):
		fails.append("helm energy: nobody at the helm, and the pilot's share is taken too")
	s.velocity = was[0]
	s.helm_manned = was[1]
	s.store[cock] = was[2]


func _crew_test_empty_helm(fails: Array, s: Node, foe: Node) -> void:
	const DT := 0.05
	var cock := Supply.cockpit_of(s)
	var at: Vector3 = s.global_position
	var fly := func(secs: float):
		for k in int(secs / DT):
			s.manned_seats = PackedStringArray(s.seats().filter(func(q): return seat_taken(s.ship_id, q)))
			s.helm_manned = "helm" in s.manned_seats
			s.crew_aboard = _crew_aboard(s)
			if not s.helm_manned:
				s.inputs["helm"] = Autopilot.input(self, s, DT)
			s.assign_control()
			s.helm_empty_for = minf(s.helm_empty_for, Defs.CP_HOLD_SECONDS + 1.0)
			Supply.charge(s, 1.0) if s.helm_manned else null
			s.simulate(DT, self)
	_put_in_seat(1, s.ship_id, "helm")
	s.target_id = 0
	s.velocity = Vector3(0, 0, -5)
	s.inputs["helm"] = {"pilot": 1, "move": Vector3(0, 0, -1)}
	fly.call(0.2)
	var v: Vector3 = s.velocity
	var sat: PackedByteArray = s.online.duplicate()
	_put_on_foot(1, s.ship_id, Interior.tile_center(Interior.seat_tile(s, "helm")))
	fly.call(DT)
	var says: Array = Autopilot.off_next(s)
	var secs: float = Autopilot.off_in(s)
	var was: PackedByteArray = s.online.duplicate()
	if was != sat:
		fails.append("empty helm: standing up alone switches something: %s" % [range(s.types.size()).filter(func(i): return was[i] != sat[i]).map(func(i): return s.types[i])])
	if says.is_empty() or absf(secs - Defs.CP_HOLD_SECONDS) > 0.2 or Autopilot.state(s) != "course":
		fails.append("empty helm: %s, %s go off in %.1f s" % [Autopilot.state(s), says, secs])
	# Its own clock runs with the engine's: count the ticks it needs.
	var ticks := 0
	while Autopilot.off_in(s) > 0.0 and ticks < 5000:
		if s.online != was:
			fails.append("empty helm: something goes off %.1f s too early" % Autopilot.off_in(s))
			break
		s.assign_control()
		ticks += 1
	s.assign_control()
	var went := range(s.types.size()).filter(func(i): return was[i] == 1 and s.online[i] != 1 and CrewDrones.worked(s, i))
	if went != says:
		fails.append("empty helm: the screen names %s, off go %s" % [says, went])
	var had: float = Autopilot.left(s)
	fly.call(20.0)
	if s.velocity.distance_to(v) > 1.0 or absf(had - Autopilot.left(s) - 20.0) > 0.5:
		fails.append("empty helm: it flew %s, after 20 s %s; %.0f s of energy, then %.0f" % [v, s.velocity, had, Autopilot.left(s)])
	s.store[cock] = 0.0
	fly.call(20.0)
	if s.velocity.distance_to(v) > 1.0 or Autopilot.state(s) != "drifts" or Autopilot.left(s) != 0.0 or Autopilot.why_changed(s) != "no energy":
		fails.append("empty helm: no energy, it %s at %s" % [Autopilot.state(s), s.velocity])
	# Locked on: the distance. The enemy is gone: the movement of that moment.
	Supply.charge(s, 1.0)
	foe.global_position = s.global_position + Vector3(0, 0, -300)
	s.autopilot = {"pilot": 1, "lock": true, "auto": 1, "face": Vector3.ZERO, "move": Vector3.ZERO}
	s.hold_range = 300.0
	s.target_id = foe.ship_id
	fly.call(DT)
	var one := Autopilot.state(s)
	s.target_id = 0
	s.velocity = Vector3(10, 0, 0)
	fly.call(1.0)
	if [one, Autopilot.state(s), Autopilot.why_changed(s)] != ["distance", "course", "target lost"]:
		fails.append("empty helm: locked it holds the %s, with the enemy gone the %s (%s)" % [one, Autopilot.state(s), Autopilot.why_changed(s)])
	# Up from a lock with no distance set, beyond the guns' reach, the enemy
	# closing in: it holds the distance of that moment, not the pilot's number.
	_put_in_seat(1, s.ship_id, "helm")
	s.global_position = at + Vector3(0, 0, 4000)
	s.velocity = Vector3.ZERO
	var far: float = s.weapon_reach() + 60.0
	foe.global_position = s.global_position + Vector3(0, 0, -far)
	s.target_id = foe.ship_id
	s.inputs["helm"] = {"pilot": 1, "lock": true, "face": Vector3.ZERO, "move": Vector3.ZERO}
	fly.call(0.2)
	s.hold_range = far + 240.0
	s.hold_set = false
	_put_on_foot(1, s.ship_id, Interior.tile_center(Interior.seat_tile(s, "helm")))
	fly.call(DT)
	var held: float = s.hold_range
	for k in 100:
		foe.velocity = Vector3(0, 0, 3)
		foe.global_position.z += 3.0 * DT
		fly.call(DT)
	var gap: float = s.global_position.distance_to(foe.global_position)
	if absf(held - far) > 10.0 or s.hold_range != held or absf(gap - held) > 12.0:
		fails.append("empty helm: up at %.0f m, it holds %.0f, then %.0f, and stands at %.0f" % [far, held, s.hold_range, gap])
	_put_in_seat(1, s.ship_id, "helm")
	s.inputs["helm"] = {"pilot": 1, "lock": true, "face": Vector3.ZERO, "move": Vector3(0, 0, 0)}
	foe.velocity = Vector3.ZERO
	fly.call(DT)
	if s.hold_range != far + 240.0 or s.hold_set:
		fails.append("empty helm: the pilot left %.0f m unset and finds %.0f, set %s" % [far + 240.0, s.hold_range, s.hold_set])
	_put_on_foot(1, s.ship_id, Interior.tile_center(Interior.seat_tile(s, "helm")))
	fly.call(DT)
	# It only cloaked: hidden, not destroyed.
	s.target_id = foe.ship_id
	s.autopilot = {"pilot": 1, "lock": true, "auto": 1, "face": Vector3.ZERO, "move": Vector3.ZERO}
	s.hold_range = 300.0
	fly.call(DT)
	s.cloak_lock = foe.ship_id
	s.target_id = 0
	fly.call(DT)
	if Autopilot.why_changed(s) != "target hidden":
		fails.append("empty helm: the enemy cloaked and the pilot reads '%s'" % Autopilot.why_changed(s))
	s.cloak_lock = 0
	# Nobody aboard: it stops.
	crew[1].walk = 0
	fly.call(20.0)
	if s.velocity.length() > 1.0 or Autopilot.state(s) != "still":
		fails.append("empty helm: nobody aboard, it %s at %s" % [Autopilot.state(s), s.velocity])
	Supply.charge(s, 1.0)
	s.velocity = Vector3.ZERO
	s.ang_velocity = Vector3.ZERO
	s.global_position = at
	foe.global_position = at + Vector3(0, 0, 300)
	s.helm_empty_for = 0.0
	s.autopilot = {}
	_put_in_seat(1, s.ship_id, "helm")


## The floor under a drone is shot away: it steps back onto what is left and
## goes on, never through a wall (QA round 31).
func _crew_test_lost_floor(fails: Array) -> void:
	var id: int = _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": id, "team": 0, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": 0, "pos": Vector3(0, -5000, 500), "yaw": 0.0})
	var s: Node = ships[id]
	var tried := 0
	var stuck := 0
	for t: Vector3i in Interior.tiles(s).keys():
		var i: int = Interior.tiles(s)[t][0]
		if not Interior.is_structure(s.types[i]) or not Interior.walkable(s, t) or s.cells_of(i).size() > 1:
			continue
		var beside: Array = Interior.FLAT.filter(func(d): return Interior.connected(s, t, t + d))
		if beside.size() < 2:
			continue
		var g: PackedByteArray = s.ghost
		var l: PackedByteArray = s.lost
		var g2 := g.duplicate()
		var l2 := l.duplicate()
		l2.resize(s.types.size())
		g2[i] = 1
		l2[i] = 1
		s.ghost = g2
		s.lost = l2
		var b := {"at": Interior.tile_center(t), "yaw": 0.0}
		var goal: Vector3i = t + beside[0]
		var w = BayDrones.way(s, b.at, func(_p, u): return u == goal) if Interior.walkable(s, goal) else null
		if w != null and not Interior.walkable(s, t):
			tried += 1
			var m := BayDrones.new_mind()
			m.path = w
			for k in 4000:
				m.wait = 0.0
				if not BayDrones._walk(s, b, m, 0.1):
					break
			stuck += int(Interior.tile_of(b.at) != goal)
		s.ghost = g
		s.lost = l
	if tried < 3 or stuck > 0:
		fails.append("drones: %d of %d never leave the spot whose floor is gone" % [stuck, tried])
	ships.erase(id)
	s.queue_free()


## One hold of R, one job (vision 24 Dec, QA round 28): however long it is
## held, exactly one thing is done, for each kind of job; the next press goes on.
func _crew_test_hold(fails: Array) -> void:
	var keep: Dictionary = crew.duplicate(true)
	var was = avatar_pos.get(1)
	var no := 100000
	var seen := {}
	for mine in [true, false]:
		var id: int = _next_ship_id
		_next_ship_id += 1
		_spawner.spawn({"id": id, "team": 0 if mine else 1, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": 0, "pos": Vector3(0, -4000, 500), "yaw": 0.0})
		var s: Node = ships[id]
		crew[1] = {"team": 0, "ship": 0, "seat": "", "walk": id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
		# Where the most can be done: a door and two machines in reach.
		var at := Vector3.ZERO
		var near := []
		var door := Vector4i.ZERO
		for k: Vector4i in Interior.door_edges(s):
			for t: Vector3i in Interior.door_tiles(k):
				var p := Interior.tile_center(t)
				var can: Array = range(s.types.size()).filter(func(i): return Interior.in_reach(s, p, i))
				if not Interior.is_hatch(k) and can.size() > near.size():
					near = can
					at = p
					door = k
		if near.size() < 2:
			fails.append("one hold: no spot with a door and two parts")
			continue
		for k in Interior.door_edges(s):
			_set_door(s, k, Interior.DOOR_OPEN)
		var tile := Interior.tile_of(at)
		if mine:
			_set_door(s, door, Interior.DOOR_BROKEN)
			s.fires = {tile: 1.0, tile + Vector3i(1, 0, 0): 1.0, tile + Vector3i(0, 0, 1): 1.0}
			s.breaches = {tile: 0.0}
			s.hacks = {7: [tile, 0.0, 0.0, near[0], 0, [], 0.0, 0]}
			for i in near:
				s.hp[i] = s.max_hp[i] * 0.5
		else:
			_set_door(s, door, Interior.DOOR_CLOSED)
			s.types[near[0]] = "charge"
		avatar_pos[1] = [id, at, 0.0, ""]
		var left := func() -> Dictionary:
			var out := {}
			if mine:
				if s.fires.keys().any(func(q): return Vector2(Interior.tile_center(q).x - at.x, Interior.tile_center(q).z - at.z).length() <= Interior.REACH):
					out["fire"] = 1
				if not s.breaches.is_empty():
					out["breach"] = 1
				if not s.hacks.is_empty():
					out["probe"] = 1
				if s.doors[door] == Interior.DOOR_BROKEN:
					out["door"] = 1
			elif s.doors[door] == Interior.DOOR_CLOSED:
				out["door"] = 1
			for i in near:
				if s.hp[i] < s.max_hp[i] * Interior.REPAIRED_FRAC if mine else s.hp[i] > 0.0:
					out["charge" if s.types[i] == "charge" else "part %d" % i] = 1
			return out
		for press in 5:
			var before: Dictionary = left.call()
			if before.is_empty():
				break
			no += 1
			for k in 3000:   # 5 minutes
				_time += 0.1
				work(id, Interior.work_target(s, at, mine, false, 0.0), 0.1, no)
			var after: Dictionary = left.call()
			var gone: Array = before.keys().filter(func(q): return not after.has(q))
			if gone.size() != 1:
				fails.append("one hold on %s ship did %s of %s" % ["your" if mine else "an enemy", gone, before.keys()])
				break
			seen[str(gone[0]).get_slice(" ", 0)] = true
		s.array_locked = false
		s.array_heat = 50.0
		if FixHold.over(s, ["array", 0], true):
			fails.append("one hold: a hot array counts as cooled")
		s.array_heat = 20.0
		if not FixHold.over(s, ["array", 0], true):
			fails.append("one hold: a cooled array goes on")
		ships.erase(id)
		s.queue_free()
	for kind in ["fire", "breach", "probe", "door", "part", "charge"]:
		if not seen.has(kind):
			fails.append("one hold: %s not tried" % kind)
	crew = keep
	_fix_hold.clear()
	if was == null:
		avatar_pos.erase(1)
	else:
		avatar_pos[1] = was


func _crew_test_seats(fails: Array) -> void:
	var keep: Dictionary = crew.duplicate(true)
	var sid: int = _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": sid, "team": 0, "design": "Ranger", "design_data": DesignLib.get_design("Ranger"), "slot": 0, "pos": Vector3(0, -1500, 0), "yaw": 0.0})
	var s = ships[sid]
	crew.clear()
	for p in [1, 9701, 9702]:
		crew[p] = {"team": 0, "ship": 0, "seat": "", "walk": sid, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0, "item": {}}
	var t := Interior.seat_tile(s, "gun1")
	var at := Interior.open_spot(s, t, Interior.tile_center(t) + Vector3(0.8, 0, 0.8))
	var again := func():
		crew[9701].erase("asked")
		crew[1].erase("stun")
		seat_asks = {}
		_put_in_seat(9701, sid, "gun1")
		_put_on_foot(1, sid, at)
		_put_on_foot(9702, sid, at)
		last_input = {1: _time, 9701: _time, 9702: _time}
		SeatSwap.step(self)
	again.call()
	if nearest_free_seat(s, at) != "":
		fails.append("seats: the test stands at a free station (%s)" % nearest_free_seat(s, at))
	request_sit()
	SeatSwap.step(self)
	if crew[9701].seat != "gun1" or crew[1].seat != "" or crew[9701].get("asked", {}).get("by", 0) != 1:
		fails.append("seats: asking did more or less than ask (%s)" % crew[9701])
	SeatSwap.ask(self, 9702, s, at)
	if crew[9701].asked.by != 1:
		fails.append("seats: a second one took over the question")
	if not SeatSwap.answer(self, 9701) or crew[1].seat != "gun1" or crew[9701].seat != "" or crew[9701].walk != sid or crew[9702].seat != "":
		fails.append("seats: giving it seats %s / %s / %s" % [crew[1].seat, crew[9701].seat, crew[9702].seat])
	# Not answered: it stays theirs, and no second question for 20 s.
	again.call()
	request_sit()
	_time += SeatSwap.ASK + 0.1
	SeatSwap.step(self)
	request_sit()
	if crew[9701].has("asked") or crew[9701].seat != "gun1":
		fails.append("seats: an unanswered question does not end, or is asked again at once (%s)" % crew[9701])
	_time += SeatSwap.AGAIN
	last_input[9701] = _time
	request_sit()
	if not crew[9701].has("asked"):
		fails.append("seats: can't ask again after %d s" % roundi(SeatSwap.AGAIN))
	# Who walks off asks no more.
	avatar_pos[1] = [sid, Interior.tile_center(Interior.seat_tile(s, "helm")), 0.0]
	SeatSwap.step(self)
	if crew[9701].has("asked"):
		fails.append("seats: still asked by somebody who walked off")
	# Away after 60 s, not at 59; any input brings them back.
	again.call()
	last_input[9701] = _time - SeatSwap.AWAY + 1.0
	SeatSwap.step(self)
	if crew[9701].has("away"):
		fails.append("seats: away after 59 s")
	last_input[9701] = _time - SeatSwap.AWAY
	SeatSwap.step(self)
	if not crew[9701].get("away", false) or not SeatSwap.row(self, 1, s, at).begins_with("{man}: take"):
		fails.append("seats: 60 s without input is not away (%s)" % SeatSwap.row(self, 1, s, at))
	crew[1]["stun"] = 2.0
	request_sit()
	if crew[9701].seat != "gun1":
		fails.append("seats: a stunned person took a seat")
	crew[1].erase("stun")
	request_sit()
	if crew[1].seat != "gun1" or crew[9701].seat != "" or crew[9701].hp < Defs.CREW_HP:
		fails.append("seats: could not take the seat of somebody away")
	again.call()
	crew[9701]["designing"] = true
	request_sit()
	if crew[1].seat != "gun1":
		fails.append("seats: could not take the seat of somebody designing")
	crew[9701].erase("designing")
	# The Core on a carrier's back.
	var body := Node3D.new()
	var pile := Node3D.new()
	body.add_child(pile)
	body.set_meta("av", {"pile": pile})
	_wear_core(body, 1)
	var worn: bool = body.has_node("CorePack")
	_wear_core(body, -1)
	if not worn or body.has_node("CorePack"):
		fails.append("core: not worn while carried, or still worn after")
	body.free()
	crew = keep
	for p in [9701, 9702]:
		avatar_pos.erase(p)
	s.queue_free()
	ships.erase(sid)
	last_input = {}


func _crew_test_races(fails: Array) -> void:
	# A shot through a Rock's shoulder 1.5 m away hits, one past it does not.
	var pc: GDScript = load("res://scripts/combat/player_controller.gd")
	for side in [[0.6, true], [1.0, false]]:
		var fwd := Vector3(side[0], 0.0, -1.5).normalized()
		if (pc.aim_on(Vector3.ZERO, fwd, Vector3(0, 0, -1.5), Vector3.UP, pc.shoulder("rock")) > 0.97) != side[1]:
			fails.append("races: a hand shot %.2f m beside a Rock's middle: hit should be %s" % side)
	var keep: Dictionary = crew[1].duplicate(true)
	var at0 = avatar_pos.get(1)
	var c: Dictionary = crew[1]
	var want := {   # health, walking (free, with batteries), FIX, FIGHT, arms
		"human": [100, 1.0, 1.0, 1.25, 1.25, 4], "engi": [100, 1.0, 1.25, 2.0, 0.5, 4],
		"mantis": [100, 1.25, 1.0, 0.5, 2.0, 4], "zoltan": [50, 1.0, 1.0, 1.0, 1.0, 8],
		"slug": [100, 1.0, 1.0, 1.0, 1.0, 4], "lanius": [100, 1.0, 1.0, 1.0, 1.0, 4],
		"rock": [175, 0.67, 0.67, 1.0, 1.0, 4], "crystal": [150, 0.67, 0.67, 1.0, 1.0, 4]}
	for r in want:
		c["race"] = "-"
		Skill.become(self, 1, r)
		c.carry = 0
		var free := Skill.pace(c)
		c.carry = 1
		var got := [roundi(c.hp), free, Skill.pace(c), Skill.rate(c, "fix"), Skill.rate(c, "fight"), Skill.arms(c)]
		c.carry = 0
		for k in 6:
			if not is_equal_approx(float(got[k]), float(want[r][k])):
				fails.append("race %s: %s, wanted %s" % [r, got, want[r]])
				break
		c.skill = {"fix": [4, 0.0], "fight": [4, 0.0], "carry": [4, 0.0]}
		var top: float = {"engi": 3.0, "mantis": 1.5}.get(r, 2.0)
		if not is_equal_approx(Skill.rate(c, "fix"), top):
			fails.append("race %s: FIX 4 is %.2f, wanted %.2f" % [r, Skill.rate(c, "fix"), top])
	var s: Node = null
	for id in ships:
		if ships[id].team == c.team and ships[id].alive and not ships[id].has_meta("covered"):
			s = ships[id]
			break
	s.fires = {}
	s.breaches = {}
	var laser := -1
	var spot := Vector3.ZERO
	for i in s.types.size():
		var t: Vector3i = s.cells[i]
		if Supply.kind(s.types[i]) == "energy" and s.hp[i] > 0.0 and Interior.walkable(s, t) and Supply.source_of(s, i) == i:
			laser = i
			spot = Interior.tile_center(t)
	if laser < 0:
		fails.append("race: no system with a battery to stand in")
		return
	_put_on_foot(1, s.ship_id, spot)
	c = crew[1]
	c.dead = 0.0
	# Zoltan: half the energy where it stands, a second one changes nothing.
	var spent := []
	for r in ["human", "zoltan"]:
		c["race"] = r
		crew[9401] = c.duplicate(true)
		avatar_pos[9401] = avatar_pos[1].duplicate()
		Skill.step_races(self)
		s.store[laser] = s.store_max[laser]
		Supply.use(s, laser)
		spent.append(s.store_max[laser] - s.store[laser])
	crew.erase(9401)
	avatar_pos.erase(9401)
	if absf(spent[1] - spent[0] * 0.5) > 0.01 or spent[0] <= 0.0:
		fails.append("race: a system with a Zoltan spends %.2f, without %.2f" % [spent[1], spent[0]])
	# ... and it bursts: an enemy beside it is hurt, a friend is not.
	for t in [1 - int(c.team), int(c.team)]:
		crew[9402 + t] = {"team": t, "ship": 0, "seat": "", "walk": s.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
		avatar_pos[9402 + t] = [s.ship_id, spot, 0.0, ""]
	_kill(1)
	if crew[9402 + 1 - int(c.team)].hp != 60.0 or crew[9402 + int(c.team)].hp != 100.0:
		fails.append("race: a Zoltan's burst left the enemy at %d and the friend at %d" % [crew[9402 + 1 - int(c.team)].hp, crew[9402 + int(c.team)].hp])
	for t in 2:
		crew.erase(9402 + t)
		avatar_pos.erase(9402 + t)
	# Lanius: takes the air of its room faster than a breach, needs none.
	c.dead = 0.0
	_put_on_foot(1, s.ship_id, spot)
	c = crew[1]
	var tile := Interior.tile_of(spot)
	var lost := []
	for how in ["breach", "lanius"]:
		c["race"] = "lanius" if how == "lanius" else "human"
		s.breaches = {tile: 0.0} if how == "breach" else {}
		var full := {}
		for t in Interior.tiles(s):
			full[t] = 100.0
		s.air = full
		Skill.step_races(self)
		Hazards._step_air(s, 0.5)
		lost.append(100.0 - s.air.get(tile, 100.0))
	s.breaches = {}
	if lost[1] <= lost[0]:
		fails.append("race: a Lanius takes %.1f %% of the air, a breach %.1f" % [lost[1], lost[0]])
	# The biggest room of the ship loses it as fast as a small one.
	var most := []
	for t: Vector3i in Interior.tiles(s):
		var room: Array = Interior.tiles(s).keys().filter(func(q): return Interior.walkable(s, q) and Hazards.same_room(s, t, q))
		if Interior.walkable(s, t) and room.size() > most.size() and not Interior.tiles(s)[t].any(func(i): return Defs.family(s.types[i]) == "medbay"):
			most = room
	_put_on_foot(1, s.ship_id, Interior.tile_center(most[0]))
	crew[1]["race"] = "lanius"
	for t in Interior.tiles(s):
		s.air[t] = 100.0
	Skill.step_races(self)
	for k in 6:
		Hazards._step_air(s, 0.5)
	# The whole room: by its open hatch the air of the deck below flows in.
	var left: float = most.reduce(func(sum, q): return sum + s.air.get(q, 100.0), 0.0) / most.size()
	if left > 45.0:
		fails.append("race: 3 s of a Lanius leave %.0f %% air in a room of %d tiles" % [left, most.size()])
	_put_on_foot(1, s.ship_id, spot)
	c = crew[1]
	s.air[tile] = 0.0
	s.breaches = {tile: 0.0}
	s.air_low[tile] = -99.0
	for r in [["lanius", 0.0, 8.0], ["rock", 175.0 / 30.0, 0.0], ["human", 100.0 / 30.0, 8.0]]:
		c["race"] = r[0]
		var none: float = Hazards.crew_damage(s, spot, false, false, c)
		s.fires = {tile: 1.0}
		var burnt: float = Hazards.crew_damage(s, spot, false, true, c)
		s.fires = {}
		if absf(none - r[1]) > 0.1 or absf(burnt - r[2]) > 0.1:
			fails.append("race %s: no air hurts %.1f, fire %.1f" % [r[0], none, burnt])
	s.breaches = {}
	s.air[tile] = 100.0
	# Slug: a stun passes its seat by.
	var seat: String = s.seats()[0]
	for r in ["slug", "human"]:
		c["race"] = r
		c.walk = 0
		c.ship = s.ship_id
		c.seat = seat
		s.stun = {}
		for i in s.types.size():
			if s.seat_of[i] == seat or (seat == "helm" and s.types[i] in Defs.BRAINS):
				ShipSystems._stun_near(s, ShipSystems._c(s, i))
		if s.stun.has(seat) == (r == "slug") or (person_stun(1) > 0.0) == (r == "slug"):
			fails.append("race: a stun on a %s at the %s: %s, the person %.1f s" % [r, seat, s.stun, person_stun(1)])
		if controller and (controller.plates.aside.get("text", "") == Skill.STEADY_LINE) != (r == "slug"):
			fails.append("race: a stun on a %s, the small line says %s" % [r, controller.plates.aside])
		if controller:
			controller.plates.aside = {}
		c.erase("stun")
	s.stun = {}
	# Slug: its ship knows the room of an enemy aboard another ship, not more.
	var far: Node = null
	for id in ships:
		if ships[id].team != crew[1].team and ships[id].alive:
			far = ships[id]
	if far:
		var den := Interior.nearest_walkable(far, far.cells[0])
		crew[9404] = {"team": far.team, "ship": 0, "seat": "", "walk": far.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
		avatar_pos[9404] = [far.ship_id, Interior.tile_center(den), 0.0, ""]
		var bought: int = far.crew_drones
		far.crew_drones = 0
		far.set_meta("dev_people", Array(far.seats()))
		for r in ["slug", "human"]:
			c["race"] = r
			var saw: Dictionary = Skill.sensed(self, 1).get(far.ship_id, {})
			var room: int = Interior.tiles(far)[den][0]
			if (int(saw.get(room, 0)) > 0) != (r == "slug"):
				fails.append("race: with a %s aboard the sight shows %s" % [r, saw])
			# Its bot crew too: every manned station's room, and nothing without a Slug.
			var manned: Array = drone_seats(far)
			var bots_seen: bool = not manned.is_empty() and manned.all(func(q): return int(saw.get(Interior.tiles(far)[Interior.seat_tile(far, q)][0], 0)) > 0)
			if manned.is_empty() or bots_seen != (r == "slug") or r != "slug" and not saw.is_empty():
				fails.append("race: with a %s aboard the bots at %s show as %s" % [r, manned, saw])
			# Steps inside the room change nothing: the mark never glides with
			# them (vision, 23 Dec). It is a room and a count, no place.
			avatar_pos[9404][1] = Interior.tile_center(den) + Vector3(0.6, 0, -0.5)
			if Skill.sensed(self, 1).get(far.ship_id, {}) != saw or saw.values().any(func(v): return typeof(v) != TYPE_INT):
				fails.append("race: the Slug's sight follows a step inside the room")
			avatar_pos[9404][1] = Interior.tile_center(den)
		far.remove_meta("dev_people")
		far.crew_drones = bought
		# The same enemy aboard us, on another deck or behind walls: hidden
		# until cameras, a Slug or one of ours has them (PeopleSeen).
		var hide := Interior.nearest_walkable(s, s.cells[0])
		for t in Interior.tiles(s):
			if Interior.walkable(s, t) and RoomSeal.room_at(s, t) >= 0 and not Interior.line_of_sight(s, spot, Interior.tile_center(t)):
				hide = t
		crew[9404].walk = s.ship_id
		avatar_pos[9404] = [s.ship_id, Interior.tile_center(hide), 0.0, ""]
		c = crew[1]
		for how in ["none", "slug", "camera", "same"]:
			c["race"] = "slug" if how == "slug" else "human"
			_put_on_foot(1, s.ship_id, Interior.tile_center(hide) if how == "same" else spot)
			c = crew[1]
			c.dead = 0.0
			if how == "camera":
				if not s.types.has("control") and not s.types.has("control_l"):
					continue
				c.walk = 0
				c.ship = s.ship_id
				c.seat = "control"
			sensed = Skill.sensed(self, 1)
			var got := PeopleSeen.level(self, s, int(c.team), 9404)
			var need: int = {"none": PeopleSeen.NOT, "slug": PeopleSeen.ROOM}.get(how, PeopleSeen.SPOT)
			if got != need or (PeopleSeen.gap(self, s, int(c.team)) != "") != (how == "none"):
				fails.append("plan: with '%s' a boarder shows at level %d, wanted %d (%s)" % [how, got, need, PeopleSeen.gap(self, s, int(c.team))])
		sensed = {}
		c.seat = ""
		c.ship = 0
		_put_on_foot(1, s.ship_id, spot)
		c = crew[1]
		crew.erase(9404)
		avatar_pos.erase(9404)
	else:
		fails.append("race: no enemy ship to look into")
	_crew_test_seal(fails, s)
	c = crew[1]
	# Its friends are told which room a Lanius empties; enemies are not.
	_put_on_foot(1, s.ship_id, spot)
	c = crew[1]
	c.dead = 0.0
	for r in ["lanius", "human"]:
		c["race"] = r
		var told := Skill.breathless(self, s, int(c.team))
		if told.has(laser) != (r == "lanius") or not Skill.breathless(self, s, int(c.team) + 1).is_empty():
			fails.append("race: with a %s in the room the NO AIR marks are %s" % [r, told])
	# The pick: a line for each race; no change away from your own base.
	for r in Skill.RACES:
		if not RacePanel.LINE.has(r):
			fails.append("race: %s has no line in the pick" % r)
	c["race"] = "human"
	change_race("rock")
	if c.race != "human" or Skill.change_block(self, 1) == "":
		fails.append("race: changed away from the own base")
	# The quiet farm: what a star's heat takes pays nothing, a hit pays.
	c.ship = 0
	c.seat = ""
	_put_on_foot(1, s.ship_id, spot)
	c = crew[1]
	c["race"] = "engi"
	for idle in [true, false]:
		c.skill = {"fix": [0, 0.0], "fight": [0, 0.0], "carry": [0, 0.0]}
		s.set_module_hp(laser, s.max_hp[laser])
		s.worn = {}
		for i in 120:
			if i % 15 == 0:
				s.wearing = idle
				s._hurt(laser, 10.0, self)
				s.wearing = false
			var had: float = s.hp[laser]
			s.heal_module(laser, 1.0, s.team)
			Skill.earn_mend(self, 1, s, laser, had, 1.0, 1.0 / 60.0)
		var pts: float = c.skill.fix[1]
		if (idle and pts > 0.01) or (not idle and absf(pts - 80.0 / 60.0) > 0.05):
			fails.append("skill: mending %s paid %.2f" % ["a star's heat" if idle else "hits", pts])
	s.set_module_hp(laser, s.max_hp[laser])
	Skill.step_races(self)
	crew[1] = keep
	Skill.step_races(self)
	if at0 == null:
		avatar_pos.erase(1)
	else:
		avatar_pos[1] = at0


## The Crystal's closed room: nobody in, everybody may leave, 8 s, then
## again only after 90; a beam or pod comes out beside it.
func _crew_test_seal(fails: Array, s: Node) -> void:
	var locks: Dictionary = s.locked_doors
	s.locked_doors = {}   # an earlier part of the test left them on
	_seal_checks(fails, s)
	s.locked_doors = locks


func _seal_checks(fails: Array, s: Node) -> void:
	for p in s.types.size():
		if s.hp[p] <= 0.0:
			continue
		var t: Vector3i = Interior.nearest_walkable(s, s.cells[p])
		if RoomSeal.room_at(s, t) != p:
			continue
		s.sealed = {t: p}
		for q in Interior.tiles(s):
			if p in Interior.tiles(s)[q]:
				s.sealed[q] = p
		var ways := RoomSeal.ways(s, p)
		s.sealed = {}
		if ways.is_empty():
			continue
		var c: Dictionary = crew[1]
		c.ship = 0
		c.seat = ""
		_put_on_foot(1, s.ship_id, Interior.tile_center(ways[0][0]))
		c = crew[1]
		c.dead = 0.0
		_seal_ready.erase(1)
		c["race"] = "human"
		close_room()
		if not s.sealed.is_empty():
			fails.append("seal: a Human closed a room")
		c["race"] = "crystal"
		close_room()
		if s.sealed.get(ways[0][0], -1) != p:
			fails.append("seal: the Crystal's room did not close")
			return
		var a := Interior.tile_center(ways[0][0])
		var b := Interior.tile_center(ways[0][1])
		var walk := func(from: Vector3, to: Vector3) -> bool:
			var at := from
			for i in 200:
				at = Interior.move(s, at, (to - at).limit_length(0.05))
			return Interior.tile_of(at) == Interior.tile_of(to)
		if walk.call(b, a):
			fails.append("seal: someone walked into the closed room")
		if not walk.call(a, b):
			fails.append("seal: someone inside could not leave")
		avatar_pos[1] = [s.ship_id, a, 0.0, ""]
		RoomSeal.note(self, s)
		avatar_pos[1] = [s.ship_id, b, 0.0, ""]
		RoomSeal.note(self, s)
		if not s.seal_out.has(Interior.door_key(ways[0][0], ways[0][1])):
			fails.append("seal: nobody was noted walking out (%s)" % [s.seal_out])
		avatar_pos[1] = [s.ship_id, b, 0.0, ""]
		avatar_state(s.ship_id, a, 0.0)
		if Interior.tile_of(avatar_pos[1][1]) != ways[0][1]:
			fails.append("seal: the host took a position inside the closed room")
		if s.sealed.has(RoomSeal.beside(s, ways[0][0])):
			fails.append("seal: a beam comes out inside the closed room")
		RoomSeal.step(s, RoomSeal.SECS - 0.5)
		var held: bool = not s.sealed.is_empty()
		RoomSeal.step(s, 0.6)
		if not held or not s.sealed.is_empty() or not walk.call(b, a):
			fails.append("seal: it did not hold 8 s and then open")
		avatar_pos[1] = [s.ship_id, a, 0.0, ""]
		close_room()
		if not s.sealed.is_empty():
			fails.append("seal: closed again before 90 s")
		_seal_ready.erase(1)
		seal_wait = 0.0
		return
	fails.append("seal: no room to close")


## Mending from outside (EvaMend): plating three times as fast as inside,
## machines not at all, not in a star's heat, holding on to a moving hull.
func _crew_test_outside(fails: Array) -> void:
	# A door for R: an open one never hides a shut one a step farther.
	var w: Node = ships[crew[1].home] if ships.has(crew[1].get("home", 0)) else ships.values()[0]
	var was: Dictionary = w.doors.duplicate()
	var tried := 0
	for k: Vector4i in Interior.door_edges(w):
		var at := Interior.door_mid(k)
		var others: Array = Interior.door_edges(w).filter(func(o): return o != k and o.y == k.y and Interior.door_mid(o).distance_to(at) < 1.5)
		if others.is_empty():
			continue
		tried += 1
		var d: Dictionary = was.duplicate()
		for o in Interior.door_edges(w):
			d[o] = Interior.DOOR_OPEN
		d[others[0]] = Interior.DOOR_CLOSED
		w.doors = d
		if Interior.work_door(w, at) != [others[0]]:
			fails.append("door: R at an open door does not find the shut one beside it")
			break
		# Two shut ones in reach: the one you look at, though the other is nearer.
		d[k] = Interior.DOOR_CLOSED
		w.doors = d
		var far := Interior.door_mid(others[0])
		var stand := at + (far - at) * 0.4
		var look := atan2(-(far - stand).x, -(far - stand).z)
		if Interior.work_door(w, stand, look) != [others[0]] or Interior.work_door(w, stand, look + PI) != [k] or Interior.work_door(w, stand) != [k]:
			fails.append("door: R does not take the door you face")
			break
	# Two shut doors in reach: the one you face, never just the nearest; the host
	# breaks that one and the prompt names it (vision 24 Dec, QA r24).
	var pairs := 0
	var through := 0
	for k: Vector4i in Interior.door_edges(w):
		for o: Vector4i in Interior.door_edges(w):
			if o == k or o.y != k.y or pairs >= 6 and through > 0 or pairs >= 40:
				continue
			var a := Interior.door_mid(k)
			var b := Interior.door_mid(o)
			var at := a.lerp(b, 0.4)   # nearer to a
			if a.distance_to(b) < 0.8 or at.distance_to(b) > 1.5 or Interior.tile_of(at).y != k.y:
				continue
			pairs += 1
			var d: Dictionary = {}
			for e in Interior.door_edges(w):
				d[e] = Interior.DOOR_OPEN
			d[k] = Interior.DOOR_CLOSED
			d[o] = Interior.DOOR_CLOSED
			w.doors = d
			for pick in [[a, k], [b, o]]:
				var to: Vector3 = pick[0] - at
				var yaw := atan2(-to.x, -to.z)
				if not Interior.at_hand(w, Interior.tile_of(at), pick[1]):   # behind a wall or the other shut door
					if Interior.work_door(w, at, yaw) == [pick[1]] or Interior.use_door(w, at, yaw) == [pick[1]]:
						fails.append("door: R or E takes a door in another room (%s from %s)" % [pick[1], at])
					through += 1
					continue
				if Interior.work_door(w, at, yaw) != [pick[1]] or Interior.fix_job(w, at, yaw, false).get("door") != pick[1]:
					fails.append("door: R does not take the shut door you face (%s, %s)" % [Interior.work_door(w, at, yaw), pick[1]])
				if Interior.use_door(w, at, yaw) != [pick[1]]:
					fails.append("door: E does not take the door you face (%s, %s)" % [Interior.use_door(w, at, yaw), pick[1]])
				d[pick[1]] = Interior.DOOR_BROKEN
				w.doors = d
				if Interior.work_door(w, at, yaw, true) != [pick[1]]:
					fails.append("door: the crew does not mend the broken door they face")
				d[pick[1]] = Interior.DOOR_CLOSED
				w.doors = d
	if pairs == 0 or through == 0:
		fails.append("door: no two doors in reach of one spot to test")
	w.doors = was
	# Two fires, two holes: the one you face.
	var ft: Vector3i = Interior.seat_tile(w, "helm")
	var had := [w.fires, w.breaches]
	var corner := Interior.tile_center(ft) + Vector3(0.7, 0, 0.7)
	for side: Vector3i in [Vector3i(1, 0, 0), Vector3i(0, 0, 1)]:
		var all := {ft + Vector3i(1, 0, 0): 0.5, ft + Vector3i(0, 0, 1): 0.5}
		var to := Interior.tile_center(ft + side) - corner
		for kind in ["fire", "breach"]:
			w.fires = all if kind == "fire" else {}
			w.breaches = all if kind == "breach" else {}
			var got := Hazards.at_hand(w, corner, atan2(-to.x, -to.z))
			if got != {"kind": kind, "tile": ft + side}:
				fails.append("R: not the %s you face (%s)" % [kind, got])
	w.fires = had[0]
	w.breaches = had[1]
	if tried == 0:
		print("[crew-test] no two doors near each other on %s" % w.display_name())
	var mine: int = crew[1].team
	var id: int = _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": id, "team": mine, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": 0, "pos": Vector3(0, 1900, 5000), "yaw": 0.4})
	var s: Node = ships[id]
	# A plate on the rim and a spot beside it with no machine in reach, and a
	# machine with a spot outside of it.
	var plate := -1
	var spot := Vector3.ZERO
	var machine := -1
	var by_machine := Vector3.ZERO
	for i in s.types.size():
		for d: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK, Vector3.UP]:
			var at: Vector3 = s.cell_pos(i) + d * (Vector3(s.sizes[i]).dot(d.abs()) * Unit.CELL * 0.5 + 1.5)
			if range(s.types.size()).any(func(j): return EvaMend._off(s, j, at) < 1.0):
				continue
			if Interior.is_structure(s.types[i]) and plate < 0:
				plate = i
				spot = at
			elif Defs.family(s.types[i]) == "thruster" and machine < 0:
				machine = i
				by_machine = at
	crew[77] = {"team": mine, "ship": 0, "seat": "", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "eva": true, "carry": 0, "item": {}}
	var go := func(local: Vector3, secs: float) -> Dictionary:
		evas[77] = {"pos": s.global_transform * local, "vel": Vector3.ZERO, "want": Vector3.RIGHT, "air": 90.0, "team": mine, "sys": -1, "from": 0}
		for i in int(secs * 60.0):
			evas[77]["mend_t"] = _time
			Eva.step(self, 1.0 / 60.0)
		return evas[77]
	s.set_module_hp(plate, 1.0)
	go.call(spot, 0.5)
	var rate: float = (s.hp[plate] - 1.0) / 0.5
	if absf(rate - Defs.REPAIR_RATE * 3.0) > 4.0:
		fails.append("outside: a plate mends at %.0f a second, inside it is %.0f" % [rate, Defs.REPAIR_RATE])
	# It holds on while the ship turns and flies, and does not work under boost.
	s.set_module_hp(plate, 1.0)
	var e: Dictionary = go.call(spot, 0.1)
	for i in 30:
		s.global_transform = Transform3D(s.global_basis * Basis(Vector3.UP, 0.05), s.global_position + Vector3(1, 0, 0))
		s.boosting = i >= 15
		if i == 15:
			rate = s.hp[plate]
		e["mend_t"] = _time
		Eva.step(self, 1.0 / 60.0)
	s.boosting = false
	if (s.global_transform.affine_inverse() * (e.pos as Vector3)).distance_to(spot) > 0.1:
		fails.append("outside: thrown off a turning ship while working")
	if s.hp[plate] > rate + 0.01 or e.get("mend", {}).get("why", "") != "moving":
		fails.append("outside: mends while the ship boosts")
	_time += 1.0
	e["want"] = Vector3.UP
	for i in 30:
		Eva.step(self, 1.0 / 60.0)
	if e.has("mend") or (s.global_transform.affine_inverse() * (e.pos as Vector3)).distance_to(spot) < 0.2:
		fails.append("outside: cannot let go of the hull")
	# Machines are an inside job, an enemy's hull is nobody's to mend.
	s.set_module_hp(plate, s.max_hp[plate])
	s.set_module_hp(machine, 1.0)
	e = go.call(by_machine, 0.5)
	var job := EvaMend.find(self, e.pos, mine, -1)
	if s.hp[machine] != 1.0 or job.get("why", "") != "inside" or not EvaMend.line(job, false).begins_with("INSIDE JOB"):
		fails.append("outside: a thruster was mended from outside (%s)" % [job])
	s.set_module_hp(machine, s.max_hp[machine])
	s.set_module_hp(plate, 1.0)
	s.team = 1 - mine
	go.call(spot, 0.3)
	if s.hp[plate] != 1.0:
		fails.append("outside: an enemy's plate was mended")
	s.team = mine
	# A star burns whoever has no shield arc before it.
	var at: Vector3 = s.global_transform * spot
	var sun: Vector3 = at + s.global_basis * (spot - s.cell_pos(plate)).normalized() * 9000.0
	for a in s.shield_arc_hp.size():
		s.shield_arc_hp[a] = 0.0
	if not EvaMend.burns(s, at, [sun, true]) or EvaMend.burns(s, at, []):
		fails.append("outside: the heat of a star is not felt")
	var held := false
	for a in s.shield_arc_hp.size():
		s.shield_arc_hp[a] = 500.0
	for i in s.types.size():
		var top: Vector3 = s.global_transform * (s.cell_pos(i) + Vector3(0, Unit.CELL, 0))
		for far: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
			var from: Vector3 = top + s.global_basis * far * 9000.0
			if not EvaMend.burns(s, top, [from, true]):
				held = true
				if not EvaMend.burns(s, top, [from, false]):
					fails.append("outside: a shield holds what no shield can")
	if not held:
		fails.append("outside: no shield arc gives shade anywhere")
	evas.erase(77)
	crew.erase(77)
	ships.erase(id)
	s.queue_free()


## Wrecks (Hulk, capture route A step 1): which deaths leave one, the reactor's
## clock, shutting it down, suit air, and what ends it.
func _crew_test_wrecks(fails: Array) -> void:
	var kill := func(design: String, families: Array, at: float) -> Node:
		var id: int = _next_ship_id
		_next_ship_id += 1
		_spawner.spawn({"id": id, "team": 1, "design": design, "design_data": DesignLib.get_design(design), "slot": 0, "pos": Vector3(at, 1900, 0), "yaw": 0.0})
		var sh = ships[id]
		for i in sh.types.size():
			if Defs.family(sh.types[i]) in families:
				sh._hurt(i, 99999.0, self)
		sh._check_destroyed(self)
		return sh
	var tick := func(sh: Node, secs: float) -> void:
		for i in int(secs * 20.0):
			if sh.wreck >= 0.0:
				Hulk.step(self, sh, 0.05)
	crew[1].dead = 0.0
	crew[1].erase("suit")
	# No reactor, no wreck; a dead cockpit leaves one, and left alone it blows.
	if kill.call("Ranger", ["reactor"], 0.0).wreck >= 0.0:
		fails.append("wreck: a ship without a reactor stayed as a wreck")
	var a: Node = kill.call("Ranger", Defs.BRAINS, 400.0)
	if a.alive or a.wreck != Hulk.MELT or a.count_alive("reactor") == 0:
		fails.append("wreck: a cockpit kill does not leave a wreck running hot (alive %s, clock %.1f)" % [a.alive, a.wreck])
	Hulk.look(a, 0.0)
	# What outsiders are told: the clock first, what can be done with it after.
	if StationMark.line(self, a, false) != "WAY IN AT THE LIGHT" or not "60 s" in Hulk.clock_text(a):
		fails.append("wreck: its reactor's clock is not told (%s)" % StationMark.line(self, a, false))
	# A shuttle's wreck names its power core, and the plate holds the longer name.
	var tiny: Node = kill.call("Gleaner", Defs.BRAINS, 1200.0)
	var hot_sub := Keybinds.fmt("Hold {use} at the power core for %d s, or it blows with everyone aboard" % roundi(Hulk.SHUT))
	if Hulk.source(tiny) != "POWER CORE" or Hulk.source(a) != "REACTOR" or not "blows in 60 s" in Hulk.clock_text(tiny) \
			or ThemeDB.fallback_font.get_string_size(hot_sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > preload("res://scripts/interior/capture_hud.gd").PLATE_W - 32.0:
		fails.append("wreck: a shuttle's calls it %s: '%s'" % [Hulk.source(tiny), Hulk.clock_text(tiny)])
	Hulk.scrap(self, tiny)
	tick.call(a, Hulk.MELT - 1.0)
	if a.wreck <= 0.0 or a.count_alive("reactor") == 0:
		fails.append("wreck: blew before its time")
	tick.call(a, 2.0)
	if a.wreck >= 0.0 or a.count_alive("reactor") > 0:
		fails.append("wreck: nobody shut it down and it did not blow (clock %.1f)" % a.wreck)
	_crew_test_scrap(fails, kill)
	# Shut down from inside, by an enemy of its owners: safe for good.
	var b: Node = kill.call("Ranger", Defs.BRAINS, 800.0)
	var r := -1
	for i in b.types.size():
		if Defs.family(b.types[i]) == "reactor":
			r = i
	var hatch: Variant = null
	for k in b.doors:
		if Interior.is_hatch(k):
			hatch = k
	if crew[1].team == b.team or Eva.entries(self, crew[1].team, Eva.hatch_outside(b, hatch), Eva.ENTER_DIST).is_empty():
		fails.append("wreck: no way in by its hatch")
	# The nose between its two gun bays is shot away too: that hole opens only
	# into them and is no way in.
	for i in Interior.tiles(b).get(Vector3i(0, 0, -4), []):
		b._hurt(i, 99999.0, self)
	if not Interior.severed_tiles(b).has(Vector3i(0, 0, -4)):
		fails.append("wreck: the nose does not break off (test)")
	# In by the hole where the cockpit was: you land where the reactor can be
	# walked to, not in a closed gun bay beside the hole.
	var holes: Array = Eva.entries(self, crew[1].team, b.global_transform * (b.interior.transform * Interior.tile_center(Vector3i(b.cells[Hulk.brain(b)]))), 12.0).filter(func(w): return w.ship == b and not w.hatch)
	if holes.is_empty():
		fails.append("wreck: no hole where its cockpit was")
	else:
		for w in holes:
			crew[1]["eva_in_at"] = -99.0
			eva_start(1, w.pos, Vector3.ZERO)
			eva_enter()
			var land := Interior.tile_of(avatar_pos[1][1]) if crew[1].walk == b.ship_id else Vector3i(99, 99, 99)
			if not Interior.reachable(b, land).has(Interior.nearest_walkable(b, b.cells[r])):
				fails.append("wreck: in by a hole at %s you stand at %s, cut off from the reactor" % [w.pos.snapped(Vector3.ONE), land])
		print("[crew-test] wreck: %d usable holes of %s" % [holes.size(), str(Interior.severed_tiles(b))])
	_put_on_foot(1, b.ship_id, Interior.tile_center(Interior.nearest_walkable(b, b.cells[r])))
	for i in 30 * 4:
		use_item(b.ship_id, 1.0 / 30.0, i == 0)
	if b.wreck <= 0.0:
		fails.append("wreck: shut down in under %d s" % roundi(Hulk.SHUT))
	use_item(b.ship_id, 1.0 / 30.0, true)   # let go and pressed again: from the start
	for i in 30 * 4:
		use_item(b.ship_id, 1.0 / 30.0, false)
	if b.wreck <= 0.0:
		fails.append("wreck: a broken-off hold counted on")
	for i in 40:
		use_item(b.ship_id, 1.0 / 30.0, false)
	Hulk.look(b, 0.0)
	if Hulk.clock_text(b) != "" or not StationMark.line(self, b, false).begins_with("TAKEABLE"):
		fails.append("wreck: a safe one still shows a clock (%s)" % StationMark.line(self, b, false))
	if b.wreck != 0.0:
		fails.append("wreck: holding use at the reactor did not shut it down (clock %.1f)" % b.wreck)
	tick.call(b, Hulk.MELT + 5.0)
	if b.wreck != 0.0 or b.count_alive("reactor") == 0:
		fails.append("wreck: a safe wreck did not stay")
	# No air aboard: the suit lasts, health holds, then it does not.
	var none := {}
	for t in Interior.tiles(b):
		none[t] = 0.0
	b.air = none
	for t in none:
		b.air_low[t] = -99.0
	crew[1].hp = Defs.CREW_HP
	for i in 200:
		_hurt_crew_inside(0.1)
	if crew[1].hp < Defs.CREW_HP or absf(Hulk.suit(crew[1]) - (Eva.AIR_SECS - 20.0)) > 1.0:
		fails.append("wreck: 20 s without air: health %d, suit %.0f s" % [crew[1].hp, Hulk.suit(crew[1])])
	crew[1]["suit"] = 0.0
	_hurt_crew_inside(1.0)
	if crew[1].hp >= Defs.CREW_HP:
		fails.append("wreck: an empty suit does not hurt")
	b.wreck = -1.0   # the same room on a ship: no suit, it hurts at once
	crew[1].hp = Defs.CREW_HP
	_hurt_crew_inside(1.0)
	if crew[1].hp >= Defs.CREW_HP or crew[1].has("suit"):
		fails.append("wreck: suit air works aboard a ship too")
	b.wreck = 0.0
	# Its reactor shot: scrap, with whoever is aboard.
	b._hurt(r, 99999.0, self)
	tick.call(b, 0.1)
	if b.wreck >= 0.0 or crew[1].dead <= 0.0:
		fails.append("wreck: a shot reactor did not end it")
	# Never more than MAX.
	var many := []
	for i in Hulk.MAX + 1:
		many.append(kill.call("Dart", Defs.BRAINS, 1200.0 + 200.0 * i))
	var left: int = many.filter(func(o): return o.wreck >= 0.0).size()
	if left != Hulk.MAX or many[0].wreck >= 0.0:
		fails.append("wreck: %d stay at once, the oldest %s" % [left, "stayed" if many[0].wreck >= 0.0 else "went"])
	for o in many:
		if o.wreck >= 0.0:
			Hulk.scrap(self, o)
	var lid: int = _next_ship_id
	_next_ship_id += 1
	_spawner.spawn({"id": lid, "team": 1, "design": "Ranger", "design_data": DesignLib.get_design("Ranger"), "slot": 0, "pos": Vector3(0, 2300, 0), "yaw": 0.0})
	_crew_test_locks(fails, ships[lid])
	ships[lid].queue_free()
	ships.erase(lid)
	var t: Node = kill.call("Ranger", Defs.BRAINS, 600.0)
	_crew_test_take_wreck(fails, t)
	Hulk.scrap(self, t)
	_crew_test_wreck_reach(fails, kill)
	crew[1].dead = 0.0
	crew[1].hp = Defs.CREW_HP


## A take seen from outside: the colours follow the hold, come back when it
## stops, and none of the old ones is left after it (TakeLook, TakeWords).
func _crew_test_take_look(s: Node, fails: Array) -> void:
	var n: int = s._worn.size()
	var worn := func(t: int) -> int: return Array(s._worn).count(t)
	var old: int = s.team
	var new := 1 if old == 0 else 0
	TakeLook.hold(s, 0.5)
	s._take.step(0.0)
	if n < 4 or absi(worn.call(Art.BARE) - n / 2) > 1 or worn.call(old) != n - worn.call(Art.BARE):
		fails.append("take look: half a take leaves %d of %d parts without colours" % [worn.call(Art.BARE), n])
	var brain := -1
	for i in s.types.size():
		if Defs.family(s.types[i]) in Defs.BRAINS:
			brain = i
			break
	if s._worn[brain] != Art.BARE:
		fails.append("take look: the colours do not go out from the cockpit")
	s._take._held = -100   # stopped
	s._take.step(TakeLook.BACK * 0.25)
	if worn.call(Art.BARE) >= n / 2 or worn.call(Art.BARE) == 0:
		fails.append("take look: a stopped take does not run back")
	s._take.step(TakeLook.BACK)
	if worn.call(old) != n or s._take != null:
		fails.append("take look: a stopped take left %d parts bare" % worn.call(Art.BARE))
	TakeLook.hold(s, 1.0)
	s._take.step(0.0)
	s.set_team(new)
	s.set_view_team(old)
	if worn.call(new) > 0:
		fails.append("take look: the new colours were there at once")
	s._take.step(TakeLook.RUN * 0.5)
	if worn.call(new) == 0 or worn.call(old) > 0:
		fails.append("take look: the new colours do not run in")
	s._take.step(TakeLook.RUN)
	if worn.call(new) != n or s._take != null:
		fails.append("take look: a finished take left %d parts in old or no colours" % (n - worn.call(new)))
	s.set_team(old)
	s.set_view_team(new)
	if worn.call(old) != n:
		fails.append("take look: a ship that changes team without a take keeps its old paint")
	# Who reads what: owner, taker's team, your own people aboard, a third team.
	for c: Array in [[TakeWords.say(1, 1, 0, 0, 9.0, true), []],
			[TakeWords.say(1, 0, 1, 0, 9.0, true), ["YOUR CREW IS TAKING IT · 9 s", TakeWords.WARN]],
			[TakeWords.say(1, 0, 2, -1, -1.0, true), ["YOUR CREW ABOARD", TakeWords.WARN]],
			[TakeWords.say(1, 0, 2, -1, -1.0, false), ["YOUR CREW ABOARD"]],
			[TakeWords.say(1, 0, 0, 2, 9.0, true), ["YELLOW IS TAKING IT · 9 s"]],
			[TakeWords.say(1, 0, 0, -1, -1.0, true), []]]:
		if c[0].lines != c[1]:
			fails.append("take words: reads %s, not %s" % [c[0].lines, c[1]])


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
	# Hand guns by ear: full in your room, 12 dB down at the part farthest from you.
	# Heard from the stern: a cockpit amidships has nothing that far away.
	var stern: Vector3i = cs.cells[0]
	for c: Vector3i in cs.cells:
		if c.y == 0 and c.z > stern.z:
			stern = c
	_put_on_foot(1, cid, Interior.tile_center(Interior.nearest_walkable(cs, stern)))
	var ear := _ear_in(cs)
	var falls := [0.0, 0.0]
	for i in cs.types.size():
		falls[1] = minf(falls[1], Sfx.hull_db(_hand_reach(cs, cs.cell_pos(i))))
	falls[0] = Sfx.hull_db(_hand_reach(cs, ear + Vector3(0, 0, 3)))
	if falls[0] < -0.5 or falls[1] > -11.5:
		fails.append("hand guns by ear: %.1f dB in your room, %.1f at the far end (want 0 and -12)" % falls)
	_put_on_foot(1, cid, Interior.tile_center(ht))
	_update_bots_gone(cs)
	request_sit()
	if _captures.has(1):
		fails.append("capture: started while an owner crewman is aboard")
	var with_player := capture_block(cs, mine)
	crew[9101].dead = 5.0   # the wipe: the crewman...
	if with_player != STILL_ABOARD or not drone_seats(cs).is_empty() and capture_block(cs, mine) != with_player:
		fails.append("capture: the words tell a player from the crew ('%s', '%s')" % [with_player, capture_block(cs, mine)])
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
	if _captures.has(1):   # a stun pauses the take and costs nothing (vision 24 Dec)
		_step_captures(1.0)
		var had: float = _captures[1].t
		crew[1]["stun"] = 3.0
		for i in 60 * 3:
			_step_captures(1.0 / 60.0)
		if not _captures.has(1) or _captures[1].t != had:
			fails.append("capture: a stun does not pause the take (%s, was %.1f)" % [_captures.get(1), had])
		crew[1].erase("stun")
	for i in int(60 * (Defs.CAPTURE_HOLD + 0.5)):
		_step_captures(1.0 / 60.0)
	if cs.team != mine:
		fails.append("capture: the ship did not change team after the hold")
	elif crew[1].ship != cid or crew[1].seat != "helm":
		fails.append("capture: the captor is not in the cockpit")
	if cs.has_meta("bots_gone"):
		fails.append("capture: the new owners' seat bots stay barred")
	# The red plate's title keeps its margin with the longest name there is.
	var hud := load("res://scripts/interior/capture_hud.gd")
	for dn in DesignLib.names():
		for t in 4:
			var title: String = hud.owner_title("%s %s" % [DesignLib.get_design(dn)["class"], dn], t)
			var w: float = ThemeDB.fallback_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, hud.title_size(title)).x
			if w > hud.PLATE_W - 32.0:
				fails.append("capture plate: '%s' runs %d px past its margin" % [title, w - hud.PLATE_W + 32.0])
	# Camping the bed (vision 23 Dec): an owner who wakes and is killed at once
	# sets the take back to the full hold, never beyond it.
	_captures.erase(1)
	crew[1].ship = 0
	crew[1].seat = ""
	cs.team = 1
	cs.set_meta("bots_gone", true)
	crew[9101] = {"team": 1, "ship": 0, "seat": "", "walk": 0, "hp": 1.0, "dead": 5.0, "carry": 0, "item": {}}
	_put_on_foot(1, cid, Interior.tile_center(ht))
	for round in 2:
		request_sit()
		for i in 60 * 15:
			_step_captures(1.0 / 60.0)
		Respawn.wake(self, 9101, cs)
		_step_captures(1.0 / 60.0)
		if _captures.has(1):
			fails.append("capture: went on although an owner woke aboard")
		crew[9101].dead = 5.0
		crew[9101].walk = 0
	request_sit()
	for i in int(60 * (Defs.CAPTURE_HOLD - 1.0)):
		_step_captures(1.0 / 60.0)
	var soon: bool = cs.team != 1
	for i in 90:
		_step_captures(1.0 / 60.0)
	if soon or cs.team != mine:
		fails.append("capture: after two owners woke and fell the take is not one plain hold")
	crew[1].ship = 0
	crew[1].seat = ""
	crew.erase(9101)
	# A take ends the ship's waiting line: its old crew comes back elsewhere.
	crew[9101] = {"team": 1, "ship": 0, "seat": "", "walk": cid, "hp": 1.0, "dead": 0.0, "carry": 0, "item": {}}
	cs.team = 1
	_kill(9101, "shot:1")
	Respawn.step(self, 0.1)
	if crew[9101].rs.to != cid:
		fails.append("capture: an owner killed by a boarder does not wait for the ship's own station")
	cs.team = mine
	Respawn.step(self, 0.1)
	if crew[9101].rs.to == cid or _respawn_lines.has(cid) or Respawn.offers(self, 9101).any(func(o): return o.id == cid):
		fails.append("capture: the old crew still waits for a ship that was taken")
	crew.erase(9101)
	_crew_test_drone_returns(cs, fails)
	_crew_test_hand_los(cs, fails)
	crew[1].ship = 0
	crew[1].seat = ""
	ships.erase(cid)
	cs.queue_free()


## Drones come back out of a fight only, one per station time, after people.
func _crew_test_drone_returns(s: Node, fails: Array) -> void:
	var keep: Dictionary = crew
	crew = {}
	var need: float = Respawn.queue_time(s) + 1.0
	s.drones_down = PackedStringArray(s.seats())
	var n: int = s.drones_down.size()
	s.set_meta("foe_hit_t", Defs.game_time())
	_step_drone_returns(s, need)
	if s.drones_down.size() != n:
		fails.append("drones: one came back in a fight")
	s.set_meta("last_fire", -100.0)
	s.set_meta("foe_hit_t", -100.0)
	if Respawn.fighting(self, s):
		fails.append("drones: the test ship is still in a fight")
	crew = {9102: {"team": s.team, "ship": 0, "seat": "", "walk": 0, "dead": 5.0, "rs": {"to": s.ship_id}}}
	_step_drone_returns(s, need)
	if s.drones_down.size() != n:
		fails.append("drones: one came back before a waiting person")
	crew = {}
	_step_drone_returns(s, need)
	if _bots_allowed(s.team, s) and s.drones_down.size() != n - 1:
		fails.append("drones: none came back out of a fight (%d of %d down)" % [s.drones_down.size(), n])
	for i in s.types.size() if controller != null else 0:   # the last cockpit and the last reactor take you with them
		if s.types[i] in Defs.BRAINS and s.count_brains() == 1 or Defs.family(s.types[i]) == "reactor" and s.count_alive("reactor") == 1:
			var heart: String = controller.sabotage_why(s, i)
			if s.hp[i] > 0.0 and heart != ("" if s.design.get("base", false) else "destroys the ship, and you with it"):
				fails.append("sabotage: the last %s says '%s'" % [s.types[i], heart])
	var hud := preload("res://scripts/clarity/walk_hud.gd")
	var rows: Array = hud.deadly_last([["Hold {fix}", "break the REACTOR (100 % left): destroys the ship, " + hud.DEADLY], ["", "3 ENEMY CREW LEFT"], ["CLICK", "shoot"]])
	if rows.size() != 3 or rows[0][0] != "" or rows[2][0] != "Hold {fix}":
		fails.append("sabotage: what kills you stands at %s" % [rows])
	var med: int = -1
	for i in s.types.size():
		if Defs.family(s.types[i]) in Respawn.STATIONS:
			med = i
	if med >= 0:
		if controller != null and controller.sabotage_why(s, med) != "stops respawns aboard":
			fails.append("sabotage: the last medbay does not say what breaking it does")
		var was: float = s.hp[med]
		s.hp[med] = 0.0
		var left: int = s.drones_down.size()
		_step_drone_returns(s, need)
		if s.drones_down.size() != left:
			fails.append("drones: one came back through a broken medbay")
		s.hp[med] = was
	crew = keep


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


## A room one cell deep must not hide behind the wall next to the camera: it
## sinks while you stand there and comes back when you leave.
func _crew_test_near_wall(own: Node, fails: Array) -> void:
	var inn = own.get("interior")
	if inn == null or not is_instance_valid(inn):
		return
	var tried := 0
	for t: Vector3i in Interior.tiles(own):
		for cam: Vector3 in [Vector3.BACK, Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT]:
			var walls: Array = Interior.near_walls(own, t, cam)
			if DisplayServer.get_name() == "headless":   # no geometry there: a stand-in wall
				for k in walls:
					inn._walls[k] = [Node3D.new(), Node3D.new()]
					for n: Node3D in inn._walls[k]:
						inn.add_child(n)
			walls = walls.filter(func(k): return inn._walls.has(k))
			if walls.is_empty():
				continue
			tried += 1
			inn.show_room(t, cam)
			inn._step_walls(1.0)
			var low: float = inn._walls[walls[0]][0].scale.y
			inn._wall_want.clear()
			inn._step_walls(1.0)
			if low > 0.5 or not is_equal_approx(inn._walls[walls[0]][0].scale.y, 1.0):
				fails.append("near wall: a shallow room's wall did not sink and come back (%.2f)" % low)
				return
	if tried == 0:
		fails.append("near wall: no shallow room's wall found to sink")


func _crew_test_light(own: Node, fails: Array) -> void:
	var inn = own.get("interior")
	if inn == null or not is_instance_valid(inn):
		fails.append("light guard: own ship has no interior")
		return
	for fn in ["_ship_mood", "room_off", "_update_emergency", "_alert_lamp"]:
		if not inn.has_method(fn):
			fails.append("ship-state light is gone (Interior.%s missing)" % fn)
			return
	var was_alert: bool = Interior.DEV_ALERT
	Interior.DEV_ALERT = true
	inn._alert_check = 0.0
	var mood := 1.0
	for k in 80:
		mood = inn._ship_mood(5000.0 + k * 0.05, 0.05)
	if mood > 0.85:
		fails.append("light guard: alert does not dim the lamps (%.2f)" % mood)
	Interior.DEV_ALERT = was_alert
	inn._alert_check = 0.0
	for k in 80:
		mood = inn._ship_mood(6000.0 + k * 0.05, 0.05)
	var calm: float = mood
	var hi: int = 0
	var keep: float = float(own.hit_time[hi])
	own.hit_time[hi] = 6004.0 + 1000.0
	var dipped := calm
	for k in 6:
		dipped = minf(dipped, inn._ship_mood(7004.0 + k * 0.05, 0.05))
	own.hit_time[hi] = keep
	if dipped > calm - 0.05:
		fails.append("light guard: a hit does not dip the lamps (%.2f -> %.2f)" % [calm, dipped])
	var part := -1
	for i in own.types.size():
		if own.hp[i] > 0.0 and own.is_online(i):
			part = i
			break
	# Fight light stays an accent at every ship size (vision, small ships):
	# lines only on room sides, at most ALERT_PER_ROOM per room.
	for room in inn._alert_count:
		if int(inn._alert_count[room]) > Interior.ALERT_PER_ROOM:
			fails.append("light guard: %d fight lines in one room" % int(inn._alert_count[room]))
	if part >= 0:
		inn.dev_off[part] = true
		if not inn.room_off(part):
			fails.append("light guard: an unpowered room does not go dark")
		inn.dev_off.erase(part)


## Windows (vision passed r2, 18 Dec): a room with a window keeps its pane,
## wall-top glass and floor light; an unpowered room keeps the floor light
## (it is sunlight). Fails if the window build is lost in a merge.
func _crew_test_window(fails: Array) -> void:
	var seen := false
	for id in ships:
		var s = ships[id]
		var inn = s.get("interior")
		if inn == null or not is_instance_valid(inn):
			continue
		var wf: Array = Interior.window_faces(s)
		if wf.is_empty():
			continue
		seen = true
		var mine := func(g: String) -> Array:
			return get_tree().get_nodes_in_group(g).filter(func(nd): return inn.is_ancestor_of(nd))
		if DisplayServer.get_name() == "headless" and mine.call("window_pane").is_empty():
			inn._build_windows()   # headless interiors skip visuals; build them here to check
		var panes: int = mine.call("window_pane").size()
		var lights: Array = mine.call("window_light")
		if panes != 2 * wf.size() or lights.size() != wf.size():
			fails.append("window guard: %s has %d windows but %d panes / %d floor lights" % [s.display_name(), wf.size(), panes, lights.size()])
			return
		var part: int = int(wf[0][4])
		inn.dev_off[part] = true
		inn._update_windows(true)
		var lit := true
		for l: MeshInstance3D in lights:
			lit = lit and l.visible and l.material_override != null
		inn.dev_off.erase(part)
		if not lit:
			fails.append("window guard: an unpowered room loses its window light")
		return
	if not seen:
		fails.append("window guard: no ship in the crew test has a window")


## Rooms keep the fight (lift 1): a hurt room carries scars, as many as
## its damage says, and a full repair clears every one.
func _crew_test_scars(own: Node, fails: Array) -> void:
	if ShipInterior.scar_count(1.0) != 0 or ShipInterior.scar_count(0.5) < 1 or ShipInterior.scar_count(0.0) != ShipInterior.SCARS_MAX:
		fails.append("scar guard: scar count does not follow damage")
		return
	var inn = own.get("interior")
	var part := -1
	for i in own.types.size():
		if inn and not Interior.is_structure(own.types[i]) and Interior.walkable(own, own.cells[i]):
			part = i
			break
	if part < 0:
		fails.append("scar guard: no walkable room on the own ship")
		return
	inn._update_scars(part, 0.0)
	var n: int = (inn._scars.get(part, []) as Array).size()
	inn._update_scars(part, 1.0)
	var left: int = (inn._scars.get(part, []) as Array).size()
	if n < 1:
		fails.append("scar guard: a broken room shows no scars")
	if left != 0:
		fails.append("scar guard: repair leaves %d scars" % left)


## Fire-spread guard (lift 1): the creep shows exactly where the real spread
## rule can carry fire through an open door, and goes when the door shuts.
func _crew_test_fire_creep(own: Node, fails: Array) -> void:
	var inn = own.get("interior")
	if inn == null or not is_instance_valid(inn) or own.door_set.is_empty():
		fails.append("fire creep guard: own ship has no interior doors")
		return
	var k: Vector4i = own.door_set.keys()[0]
	var tt: Array = Interior.door_tiles(k)
	var a: Vector3i = tt[0]
	var fires0: Dictionary = own.fires
	var doors0: Dictionary = own.doors
	var f: Dictionary = {}
	f[a] = 1.0
	own.fires = f
	var dd: Dictionary = doors0.duplicate()
	dd[k] = Interior.DOOR_OPEN
	own.doors = dd
	inn._update_spread_warn(1.0)
	if Interior.fire_jumps(own).is_empty() or inn._creep.is_empty():
		fails.append("fire creep guard: no creep at an open door next to a fire")
	dd = dd.duplicate()
	dd[k] = Interior.DOOR_CLOSED
	own.doors = dd
	inn._update_spread_warn(2.0)
	for pr in Interior.fire_jumps(own):
		if Interior.door_key(pr[0], pr[1]) == k:
			fails.append("fire creep guard: the spread rule says fire passes a shut door")
	for key in inn._creep:
		if str(key) == "%s>%s" % [a, tt[1]]:
			fails.append("fire creep guard: the creep stays after the door shuts")
	own.fires = fires0
	own.doors = doors0
	inn._update_spread_warn(3.0)

## Power-return guard (lift 3): a room switched back on rises (not a snap)
## and is fully lit after the rise; in a fight it goes straight on.
## QA r15 guard: a breach a step away (not in reach) outranks a part repair
## in the R row; in reach the progress row speaks; none far away.


## Respawning on the HUD (vision, 23 Dec): the plate, the places, the bar.
func _guard_respawn_hud(fails: Array) -> void:
	var cases_run := 0
	var rp = load("res://scripts/combat/respawn_picker.gd")
	var sb = load("res://scripts/clarity/ship_bar.gd")
	for vs: Vector2 in [Vector2(1280, 720), Vector2(1366, 768), Vector2(1920, 1080), Vector2(2560, 1080)]:
		var plate: Rect2 = rp.plate_rect(vs).merge(rp.key_rect(vs))
		var pick: Rect2 = rp.pick_rect(vs, 9)
		var view := Rect2(Vector2.ZERO, vs)
		if not view.encloses(plate) or not view.encloses(pick) or plate.intersects(pick):
			fails.append("respawn plate and places: off screen or on each other at %s" % vs)
		if pick.end.x > vs.x * 0.5 - 200.0:
			fails.append("respawn places cover the ship you watch at %s" % vs)
	if rp.row_words("in a fight  ·  2nd in line  ·  about 55 s") != ["in a fight, 2nd in line", "55 s"] \
			or rp.row_words("at home, without your ship  ·  ready now") != ["at home, without your ship", "now"] or rp.row_words("6 s") != ["", "6 s"] or rp.row_words("medbay back in 9 s") != ["medbay back in 9 s", ""]:
		fails.append("respawn places: the seconds stand in their own column")
	var font: Font = ThemeDB.fallback_font
	var names := []
	for k in 9:
		names.append(["Bartholomew", k == 6])
	for w in [120.0, 200.0, 300.0]:
		var chips: Array = rp.fit_chips(names, w, font)
		var sum := 0.0
		for c in chips:
			sum += font.get_string_size(c[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 17.0
		if sum > w or not chips.any(func(c): return c[1]):
			fails.append("line of nine: the chips must fit %d px and show you" % w)
	# Whole, never cut, with the longest names: 24 letters each (vision, 25 Dec).
	var long := "Bartholomew Wolfenstein W"
	for pick_ in ["OUTPOST 30 s", "BARTHOLOMEWS BIG CARGO SHIP 30 s", "OUTPOST now"]:
		for w in [340.0, 480.0]:
			var said: String = rp.pick_words({"other": pick_, "other_why": "without your ship"}, w, font)
			if not said.contains("without your ship") or font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > w:
				fails.append("respawn keys, %d px: '%s'" % [w, said])
	if rp.pick_words({"other": "OUTPOST 30 s", "other_why": "without your ship"}, 370.0, font) != "pick another place (OUTPOST 30 s, without your ship)":
		fails.append("respawn keys: %d px for the whole line" % font.get_string_size("pick another place (OUTPOST 30 s, without your ship)", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
	for row_ in ["back aboard your ship, 2nd in line", "at home, without your ship"]:
		if font.get_string_size(row_, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > rp.PICK_W - 50.0 - 26.0 - font.get_string_size("120 s", HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x:
			fails.append("respawn places: '%s' does not fit its row" % row_)
	for c in [[{"n": 2, "secs": 14, "fight": true}, false, "2 IN LINE  14 s"], [{"n": 1, "secs": 38, "fight": true}, true, "CLONE  1 IN LINE  38 s"],
			[{"n": 0, "secs": -1, "fight": false}, true, "CLONE COCKPIT"], [{"n": 0, "secs": -1, "fight": false}, false, ""],
			[{"n": 1, "secs": 6, "fight": false}, false, "1 BACK IN 6 s"], [{"n": 2, "secs": -1, "fight": true}, false, "2 IN LINE"]]:
		if sb.station_words(c[0], c[1]) != c[2]:
			fails.append("ship bar station words: %s, not %s" % [c[2], sb.station_words(c[0], c[1])])
	if not "medbay" in sb.MAIN:
		fails.append("ship bar: MEDBAY has a fixed row")
	# The bar never touches the globe: ten aboard, two boarders, four bots,
	# every row broken, both foot lines (vision, 23 Dec).
	var ctl: Node = Controller.new()
	ctl.arena = self
	var bar: Control = sb.new()
	bar.arena = self
	bar.controller = ctl
	bar.visible = false
	add_child(ctl)
	add_child(bar)
	for n in [ctl, bar]:
		n.set_process(false)
	for id in ships:
		if ships[id].alive:
			bar._ship = ships[id]
	for people in [1, 4, 6, 10, 12, 20]:
		bar._crew = []
		for k in people:
			bar._crew.append({"you": k == 0, "foe": k == 11, "bot": false, "name": "Crew %d" % k, "where": "COMMAND DECK", "job": "", "seat": "", "hp": 1.0, "tile": null, "kind": ""})
		bar._bots = []
		for k in 4:
			bar._bots.append({"where": "GUN 1", "job": "", "seat": "gun1", "tile": null})
		bar._sys = []
		for k in ["helm", "control", "reactor", "thruster", "shield", "gun1", "gun2", "gun3", "gun4", "medbay", "helm_guns", "pd", "o2", "pod", "storage", "jump"]:
			bar._sys.append({"key": k, "name": k.to_upper(), "word": "BROKEN", "parts": [0], "gone": 0, "broken": 1, "fires": 0, "breaches": 0, "low": 0, "supply": [], "you": false, "by": "", "state": 2})
		for vs: Vector2 in [Vector2(1280, 720), Vector2(1366, 768), Vector2(1920, 1080), Vector2(2560, 1080)]:
			bar._scale = clampf(vs.y / 900.0, 0.8, 1.0) * 1.15
			bar._layout_in(vs)
			var globe_end: float = 12.0 + Clarity.top_reserved + minf(300.0 * bar._scale / 1.15, vs.y * 0.34)
			if bar.position.y < globe_end + 4.0:
				fails.append("ship bar, %d aboard: reaches the globe at %s (%d over %d)" % [people, vs, bar.position.y, globe_end])
			var named: int = bar._rects.filter(func(r): return r[1] == "sys" and r[0].size.x >= bar.SYS_W).size()
			var crew_n: int = bar._rects.filter(func(r): return r[1] == "crew").size()
			if named != 16 or crew_n + bar._more != people or (people <= 10 and bar._more > 0):
				fails.append("ship bar, %d aboard at %s: %d rows, %d chips, %d left out" % [people, vs, named, crew_n, bar._more])
			if people == 20 and not bar._rects.any(func(r): return r[1] == "crew" and bar._crew[r[2]].foe):
				fails.append("ship bar: a boarder is never folded into +N")
	ctl.queue_free()
	bar.queue_free()
	# Second in line on a live ship: a number; once the medbay breaks a cross,
	# with your place in line kept.
	var ship: Node = null
	for id in ships:
		if ships[id].alive and not Respawn.is_base(ships[id]):
			ship = ships[id]
	if ship == null:
		fails.append("respawn plate: no ship to measure")
		return
	for p in [9901, 9902]:
		crew[p] = {"team": ship.team, "ship": 0, "seat": "", "walk": 0, "dead": 20.0, "last_ship": ship.ship_id,
			"rs": {"to": ship.ship_id, "st": "queue", "n": p - 9900, "eta": 14.0 + 30.0 * (p - 9901)}}
	var ps: Dictionary = rp.plate_state(self, 9902)
	if ps.secs != 44 or not ps.about or ps.line != "2nd in line, back aboard your ship" or ps.chips.size() != 2 or not ps.chips[1][1]:
		fails.append("respawn plate, second in line: %s" % ps)
	var was_name: String = ship.design.name
	for people in [[], [9903], [9903, 9904]]:   # the pilot, and one more waiting
		for k: int in [9901, 9902]:
			crew[k].rs.n = k - 9900 if people.size() > 1 else 9903 - k
		for nm: String in [was_name, long]:
			ship.design.name = nm
			if not people.is_empty():
				crew[9903] = {"team": ship.team, "ship": ship.ship_id, "seat": "helm", "walk": 0, "dead": 0.0}
				Net.players[9903] = long
			ps = rp.plate_state(self, 9902)
			var said: String = rp.fit_line(ps, rp.W - rp.BIG_W - 22.0, font)
			if not said.contains("back aboard your ") or font.get_string_size(said, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > rp.W - rp.BIG_W - 22.0 - 96.0:
				fails.append("respawn plate, long names: '%s' of %s" % [said, ps.lines])
			if people.is_empty() and nm == was_name and said != "back aboard your %s" % nm:
				fails.append("respawn plate, nobody flies: '%s'" % said)
	ship.design.name = was_name
	crew.erase(9903)
	Net.players.erase(9903)
	crew[9901].rs.n = 1
	crew[9902].rs.n = 2
	crew[9902].rs.st = "broken"
	var wc: Dictionary = sb.waiting_chip(self, ship, 9902, {"team": ship.team})
	if wc.where != "IN LINE" or not wc.stuck:
		fails.append("crew chip with the medbay broken: IN LINE and a cross, as the MEDBAY row says (%s)" % wc.where)
	ps = rp.plate_state(self, 9902)
	if ps.secs != -1 or ps.frac >= 0.0 or not ps.title.begins_with("NO RESPAWN") or ps.line == "" or ps.chips.size() != 2:
		fails.append("respawn plate, medbay broken: %s" % ps)
	# The cross stands only while no place takes you: with the station out it is
	# there in a fight and gone after it, crewmate aboard or not (vision, 23 Dec).
	var hp1: PackedFloat32Array = PackedFloat32Array(ship.hp)
	var saved_crew: Dictionary = crew.duplicate(true)
	var foe_t = ship.get_meta("foe_hit_t", -100.0)
	for i in ship.types.size():
		if Respawn.clone_cockpit(ship) or Defs.family(ship.types[i]) in Respawn.STATIONS:
			ship.hp[i] = 0.0
	for mate in [false, true]:
		for fight in [true, false]:
			crew.clear()
			crew[9902] = {"team": ship.team, "ship": 0, "seat": "", "walk": 0, "dead": 20.0, "last_ship": ship.ship_id, "cool": 0.0}
			if mate:
				crew[9903] = {"team": ship.team, "ship": ship.ship_id, "seat": "helm", "walk": 0, "dead": 0.0}
			ship.set_meta("foe_hit_t", Defs.game_time() if fight else -100.0)
			if Respawn.fighting(self, ship) != fight:
				continue   # a foe is near anyway: nothing to compare
			Respawn.step(self, 0.0)
			ps = rp.plate_state(self, 9902)
			var cross: bool = ps.title.begins_with("NO RESPAWN")
			if cross != (crew[9902].rs.st in ["broken", "unpowered", "closed", "none"]) or (cross and not fight) \
					or (fight and crew[9902].rs.to == ship.ship_id and not cross) or (cross and not mate and not ps.line.begins_with("after the fight you wake at the ")):
				fails.append("respawn cross, fight %s, mate %s: %s / %s" % [fight, mate, ps.title, ps.line])
			cases_run += 1
	if cases_run < 2:
		fails.append("respawn cross: only %d of 4 cases ran" % cases_run)
	ship.set_meta("foe_hit_t", foe_t)
	for blown in [false, true]:
		crew[9902] = {"team": ship.team, "ship": 0, "seat": "", "walk": 0, "dead": 0.0, "hp": 1.0, "last_ship": ship.ship_id, "cool": 0.0}
		evas[9902] = {"pos": Vector3.ZERO, "vel": Vector3.ZERO, "team": ship.team, "air": 1.0, "blown": blown, "from": ship.ship_id}
		eva_dies(9902, "outside_hit")
		if crew[9902].get("cause", "") != ("blown_hit" if blown else "outside_hit"):
			fails.append("death outside, blown out %s: recorded as '%s'" % [blown, crew[9902].get("cause", "")])
	crew.clear()
	crew.merge(saved_crew)
	_respawn_lines.clear()
	for i in ship.types.size():
		ship.hp[i] = hp1[i]
	# No station left and no fight: you come round at the controls, and both
	# the plate and the greeting say so.
	var hp0: PackedFloat32Array = PackedFloat32Array(ship.hp)
	for i in ship.types.size():
		if Respawn.clone_cockpit(ship) or Defs.family(ship.types[i]) in Respawn.STATIONS:
			ship.hp[i] = 0.0
	crew[9902].rs = {"to": ship.ship_id, "st": "cool", "n": 0, "eta": 40.0}
	ps = rp.plate_state(self, 9902)
	var woke: String = load("res://scripts/combat/player_controller.gd").woke_words(ship)
	if ps.title.contains("MEDBAY") or ps.secs != 40 or ps.line == "" or woke.contains("medbay"):
		fails.append("respawn without a station: %s / %s" % [ps.title, woke])
	for i in ship.types.size():
		ship.hp[i] = hp0[i]
	crew.erase(9901)
	crew.erase(9902)


## Respawn stations (G 17 Dec; specs/respawn-stations-rules.md): the line of a
## ship in a fight, the cooldown out of one, broken stations, the clone
## cockpit, who may join, the way out by the Esc menu.
func _crew_test_respawn(own: Node, fails: Array) -> void:
	var saved_crew: Dictionary = crew.duplicate(true)
	var saved_pos: Dictionary = avatar_pos.duplicate(true)
	var saved_hp: PackedFloat32Array = own.hp.duplicate()
	var saved_types = own.types.duplicate()
	var saved_at := {}
	for id in ships:
		saved_at[id] = ships[id].global_position
		if ships[id].team != own.team:
			ships[id].global_position += Vector3(90000, 0, 0)   # out of the fight test's reach
	var fight := func(on: bool):
		own.set_meta("foe_hit_t", Defs.game_time() if on else -100.0)
		own.set_meta("last_fire", -100.0)
	var stations := []
	for i in own.types.size():
		if Defs.family(own.types[i]) in Respawn.STATIONS:
			stations.append(i)
	if stations.is_empty():   # a test ship without one: a hull part stands in
		var h: int = own.types.find("hull")
		own.types[h] = "medbay"
		stations = [h]
	for i in stations:
		own.hp[i] = maxf(own.hp[i], 50.0)
	var a := 901
	var b := 902
	var dead2 := func(ids: Array):
		crew = {}
		_respawn_lines = {}
		for p in ids:
			crew[p] = {"team": own.team, "ship": 0, "seat": "", "walk": own.ship_id, "hp": 1.0, "dead": 0.0, "carry": 0, "item": {}, "home": -1}
			_kill(p, "room_hit")
	var run := func(secs: float) -> void:
		for k in int(round(secs * 10.0)):
			Respawn.step(self, 0.1)
	# In a fight: 30 s each, one at a time, awake on foot aboard.
	fight.call(true)
	dead2.call([a, b])
	run.call(29.0)
	if crew[a].dead <= 0.0 or crew[b].rs.n != 2:
		fails.append("respawn: the line did not hold 30 s with the second waiting")
	var bar := preload("res://scripts/clarity/ship_bar.gd")
	var chip: Dictionary = bar.waiting_chip(self, own, b, {"team": own.team})
	if not str(chip.get("where", "")).begins_with("IN LINE  ") or not bar.waiting_chip(self, own, b, {"team": own.team + 1}).is_empty():
		fails.append("crew chip: a teammate in this ship's line reads '%s'" % chip.get("where", ""))
	run.call(2.0)
	if crew[a].dead > 0.0 or crew[a].walk != own.ship_id or crew[a].seat != "":
		fails.append("respawn: the first in line did not wake on foot aboard after 30 s")
	if crew[b].dead <= 0.0:
		fails.append("respawn: two people came out of the medbay at once")
	run.call(20.0)
	var ss := Respawn.station_state(self, own)
	if ss.kind != "medbay" or ss.waiting != 1 or absf(ss.progress - 0.7) > 0.05 or absf(ss.left - 9.0) > 1.2:
		fails.append("respawn: the station state art and clarity read is wrong: %s" % ss)
	# Clarity: the target window's words follow that state.
	if StationMark.line(self, own, false) != "" or StationMark.line(self, own, true) != "MEDBAY · crew respawn here":
		fails.append("station mark: the medbay line shows too early or not at all")
	var real_types = own.types.duplicate()
	for i in stations:
		own.types[i] = "hull"
	if StationMark.line(self, own, false) != "CLONE COCKPIT · someone is respawning":
		fails.append("station mark: a clone cockpit forming someone reads '%s'" % StationMark.line(self, own, false))
	var hp_now: PackedFloat32Array = own.hp.duplicate()
	for i in own.types.size():
		if own.types[i] in Defs.BRAINS:
			own.hp[i] = 0.0
	if StationMark.line(self, own, false) != "CLONE COCKPIT BROKEN · no respawn":
		fails.append("station mark: a broken clone cockpit reads '%s'" % StationMark.line(self, own, false))
	own.hp = hp_now
	own.types = real_types
	# A wreck says what it is instead (by the same parts: reactor, way in).
	own._hulk = HulkLook.new()
	var ww := StationMark.wreck(own)
	if ww != ("open" if not HulkLook.ways(own).is_empty() else "shut") or not StationMark.line(self, own, false) in [StationMark.WRECK.open, StationMark.WRECK.shut]:
		fails.append("wreck words: a wreck with its reactor alive reads '%s'" % ww)
	if Clarity.target_word(own) != "WRECK" or preload("res://scripts/combat/pilot_hud.gd").hold_words(own, own, 100.0) != "it cannot move":
		fails.append("wreck words: the title or the hold line speaks of a wreck as a live ship")
	for i in own.types.size():
		if Defs.family(own.types[i]) == "reactor":
			own.hp[i] = 0.0
	if StationMark.line(self, own, false) != StationMark.WRECK.scrap:
		fails.append("wreck words: a wreck without a reactor reads as takeable")
	own.hp = hp_now
	own._hulk.free()
	own._hulk = null
	if Clarity.target_word(own) != "TARGET":
		fails.append("wreck words: a live ship reads as a wreck")
	# The medbay breaks: nobody comes, and the head starts over after repair.
	for i in stations:
		own.hp[i] = 0.0
	run.call(60.0)
	if crew[b].dead <= 0.0 or crew[b].rs.st != "broken":
		fails.append("respawn: a broken medbay still took someone in")
	for i in stations:
		own.hp[i] = 50.0
	run.call(25.0)
	if crew[b].dead <= 0.0:
		fails.append("respawn: a repaired medbay kept the old time")
	run.call(6.0)
	if crew[b].dead > 0.0:
		fails.append("respawn: a repaired medbay took nobody")
	# Your last ship first, then the nearest to where you died, whatever its
	# number: a lower one far away must not win.
	var two := []
	for k in 2:
		two.append(_next_ship_id)
		_spawner.spawn({"id": _next_ship_id, "team": own.team, "design": "Vanguard", "design_data": DesignLib.get_design("Vanguard"), "slot": 0,
			"pos": own.global_position + Vector3(0, 17000.0 if k == 0 else 2000.0, 0), "yaw": 0.0})
		_next_ship_id += 1
	dead2.call([a])
	var order: Array = Respawn.places(self, a).map(func(s): return s.ship_id)
	if order[0] != own.ship_id or order.find(two[1]) > order.find(two[0]):
		fails.append("respawn: the order is %s, last ship %d, near %d, far %d" % [order, own.ship_id, two[1], two[0]])
	for id in two:
		ships[id].free()
		ships.erase(id)
	# The fight ends: the whole line drops to its own 10 s.
	dead2.call([a, b])
	run.call(12.0)
	fight.call(false)
	run.call(0.2)
	if crew[a].dead > 0.0 or crew[b].dead > 0.0:
		fails.append("respawn: the line outlived the fight")
	elif (avatar_pos[a][1] as Vector3).distance_to(avatar_pos[b][1]) < 0.8:
		fails.append("respawn: two people woke inside each other")
	dead2.call([a])
	run.call(9.5)
	var early: bool = crew[a].dead <= 0.0
	run.call(1.0)
	if early or crew[a].dead > 0.0:
		fails.append("respawn: out of a fight it is not 10 s")
	# In a fight only for those who were with the ship.
	fight.call(true)
	dead2.call([a])
	crew[a].last_ship = 0
	crew[a]["pick"] = own.ship_id
	run.call(40.0)
	if crew[a].dead <= 0.0 and crew[a].walk == own.ship_id:
		fails.append("respawn: someone who was not aboard joined a ship in a fight")
	# Its ship is rebuilt: the dead one is crew of the new ship, the one who
	# drifted outside comes back with it.
	crew[a]["last_ship"] = 777777
	crew[778] = {"team": own.team, "ship": 0, "seat": "", "walk": 0, "eva": true, "last_ship": 777777, "hp": 50.0, "dead": 0.0, "carry": 0, "item": {}, "home": -1}
	evas[778] = {"pos": own.global_position + Vector3(0, 0, 900)}
	var again: int = _rebuilt({"team": own.team, "design": own.design_name, "slot": 0, "was": 777777})
	if crew[a].last_ship != again:
		fails.append("respawn: a rebuilt ship is a stranger's to who died with the old one")
	if crew[778].has("eva") or evas.has(778) or crew[778].ship == 0 and crew[778].walk == 0:
		fails.append("respawn: who drifted outside does not come back with the rebuilt ship: %s" % crew[778])
	crew.erase(778)
	avatar_pos.erase(778)
	ships[again].queue_free()
	ships.erase(again)
	# Boarders make it a fight too.
	fight.call(false)
	dead2.call([a])
	crew[b] = {"team": 1 - own.team, "ship": 0, "seat": "", "walk": own.ship_id, "hp": 100.0, "dead": 0.0, "carry": 0, "item": {}}
	run.call(12.0)
	if crew[a].dead <= 0.0:
		fails.append("respawn: with an enemy aboard the ship must queue, not take people in 10 s")
	# Designed without a medbay: 60 s in a fight, 30 s out of one.
	crew.erase(b)
	for i in stations:
		own.types[i] = "hull"
	if not Respawn.clone_cockpit(own):
		fails.append("respawn: a ship without a medbay is no clone cockpit")
	var brain := -1
	for i in own.types.size():
		if own.types[i] in Defs.BRAINS:
			brain = i
	var saved_store: PackedFloat32Array = own.store.duplicate()
	if brain < own.store.size():
		own.store[brain] = own.store_max[brain]
	fight.call(true)
	dead2.call([a])
	run.call(58.0)
	early = crew[a].dead <= 0.0
	run.call(3.0)
	if early or crew[a].dead > 0.0:
		fails.append("respawn: the clone cockpit's line is not 60 s")
	fight.call(false)
	dead2.call([a])
	run.call(28.0)
	early = crew[a].dead <= 0.0
	run.call(3.0)
	if early or crew[a].dead > 0.0:
		fails.append("respawn: entering a clone-cockpit ship is not 30 s")
	if brain < own.store.size() and own.store_max[brain] > 0.0:
		var cock := Supply.cockpit_of(own)
		own.store[cock] = own.store_max[cock]
		Supply._clone_drain(own, 10.0, self)
		var took: float = own.store_max[cock] - own.store[cock]
		if took < 10.0 * Defs.CLONE_DRAIN or not is_equal_approx(took, 10.0 * Respawn.drain(own)):
			fails.append("respawn: the clone tank takes %.2f segments in 10 s from the cockpit" % took)
		var was_manned: bool = own.helm_manned
		own.helm_manned = true
		var with_tank: int = own.cp_supply()
		own.types[stations[0]] = "medbay"
		if own.cp_supply() <= with_tank or Respawn.drain(own) != 0.0:
			fails.append("respawn: a clone cockpit gives as many Command Points as a medbay ship, or a medbay ship drains")
		own.types[stations[0]] = "hull"
		own.helm_manned = was_manned
		own.store[brain] = 0.0
		own.store[cock] = 0.0
		if Respawn.station(own).why != "unpowered":
			fails.append("respawn: a clone cockpit with an empty battery still works")
	own.store = saved_store
	own.types = saved_types.duplicate()
	for i in stations:
		own.hp[i] = 0.0
	own.types[stations[0]] = "medbay"
	if Respawn.clone_cockpit(own) or Respawn.station(own).why != "broken":
		fails.append("respawn: broken medbays turned the ship into a clone cockpit")
	# One fight test for all (vision 23 Dec): a long-range opening counts for
	# the ship shot at, a lull in sight does not end it, distance does.
	fight.call(false)
	for id in ships:
		var foe = ships[id]
		if foe.team == own.team or not foe.alive or not ShipSystems.fight_foe(own, foe):
			continue
		var was = foe.get_meta("last_fire", -100.0)
		foe.global_position = own.global_position + Vector3(900, 0, 0)
		foe.set_meta("foe_hit_t", -100.0)
		foe.set_meta("last_fire", Defs.game_time() - 1.0)
		if not ShipSystems.in_fight(own, self):
			fails.append("fight test: shot at from 900 m is no fight")
		foe.set_meta("last_fire", Defs.game_time() - 20.0)
		if not ShipSystems.in_fight(own, self):
			fails.append("fight test: a 20 s lull with the enemy in sight ended the fight")
		foe.set_meta("last_fire", Defs.game_time() - 30.0)
		if ShipSystems.in_fight(own, self):
			fails.append("fight test: an idle ship 900 m off is a fight")
		foe.set_meta("last_fire", Defs.game_time() - 1.0)
		foe.global_position = own.global_position + Vector3(1500, 0, 0)
		if ShipSystems.in_fight(own, self):
			fails.append("fight test: broken off to 1500 m is still a fight")
		var shot = own.get_meta("last_fire", -100.0)
		var aim: int = own.target_id
		own.target_id = 0
		own.set_meta("last_fire", Defs.game_time())
		if ShipSystems.in_fight(own, self):
			fails.append("fight test: a shot into empty space is a fight")
		own.target_id = foe.ship_id
		if not ShipSystems.in_fight(own, self):
			fails.append("fight test: firing at the locked enemy is no fight")
		own.target_id = 0
		foe.global_position = own.global_position + Vector3(900, 0, 0)
		if not ShipSystems.in_fight(own, self):
			fails.append("fight test: firing with an enemy in sight is no fight")
		# Cloaked at 300 m it changes nothing, not even beside a shot of ours;
		# seen, or once it has hit us, it counts at once.
		var hid := [foe.cloak, foe.cloak_seen, own.get_meta("foe_hit_t", -100.0)]
		foe.global_position = own.global_position + Vector3(300, 0, 0)
		foe.cloak = Cloak.HIDDEN
		foe.cloak_seen = 0
		own.target_id = 0
		own.set_meta("foe_hit_t", -100.0)
		if ShipSystems.in_fight(own, self) or Respawn.fighting(self, own) or preload("res://scripts/galaxy/galaxy.gd").fight_foe(own, foe):
			fails.append("fight test: a cloaked enemy nobody sees at 300 m is a fight")
		foe.cloak_seen = 1 << own.team
		if not ShipSystems.in_fight(own, self) or not Respawn.fighting(self, own) or not preload("res://scripts/galaxy/galaxy.gd").fight_foe(own, foe):
			fails.append("fight test: a cloaked enemy we see at 300 m is no fight")
		foe.cloak_seen = 0
		ShipSystems.mark_foe_hit(own, foe.team)
		if not ShipSystems.in_fight(own, self):
			fails.append("fight test: hit by a cloaked enemy, and no fight")
		foe.cloak = hid[0]
		foe.cloak_seen = hid[1]
		own.set_meta("foe_hit_t", hid[2])
		own.target_id = aim
		own.set_meta("last_fire", shot)
		foe.set_meta("last_fire", was)
		foe.global_position = own.global_position + Vector3(90000, 0, 0)
		break
	# The way out by the Esc menu: only out of a fight.
	dead2.call([a])
	crew[a].dead = 0.0
	crew[a].walk = own.ship_id
	if Respawn.leave_block(self, a) != "" and not tutorial:
		fails.append("respawn: 'Respawn elsewhere' refused out of a fight (%s)" % Respawn.leave_block(self, a))
	fight.call(true)
	if Respawn.leave_block(self, a) != "not during a fight":
		fails.append("respawn: 'Respawn elsewhere' offered in a fight")
	fight.call(false)
	_crew_test_change(own, fight, fails)
	crew = saved_crew
	avatar_pos = saved_pos
	own.hp = saved_hp
	own.types = saved_types
	_respawn_lines = {}
	for id in saved_at:
		if ships.has(id):
			ships[id].global_position = saved_at[id]


## Changing ships (Respawn.change): at once in peace, then CHANGE_COOL s; never
## out of a fight nor into one; the end of a fight starts the seconds.
func _crew_test_change(own: Node, fight: Callable, fails: Array) -> void:
	var lesson = tutorial
	tutorial = null
	var past := _change_t
	var two: Node = ships[spawn_design(own.team, "Dart", own.global_position + Vector3(0, 40000, 0), 0.0, 0, {}, int(own.system))]
	var mine := func() -> Dictionary: return {"team": own.team, "ship": own.ship_id, "seat": "helm", "walk": 0, "dead": 0.0, "hp": 1.0, "carry": 0, "item": {}}
	crew = {1: mine.call(), 903: mine.call()}
	crew[903].seat = "gun9"   # aboard, not at the helm
	var ask := func(s: Node) -> bool:
		request_seat(s.ship_id, "helm")
		return int(crew[1].ship) == s.ship_id
	var pass_ := func(secs: float) -> void:
		for k in int(secs * 4.0):
			Respawn.step(self, 0.25)
	fight.call(true)
	pass_.call(1.0)
	if Respawn.change(self, 1, two).st != "you_fight" or ask.call(two):
		fails.append("change ship: out of a ship in a fight (%s)" % Respawn.change(self, 1, two))
	if Respawn.change(self, 1, own).st != "ready":
		fails.append("change ship: another seat of the own ship is not free in a fight")
	crew[1] = mine.call()
	fight.call(false)
	pass_.call(4.0)
	crew[1]["hold"] = 0.0
	var o := {}
	fight.call(true)
	pass_.call(1.0)
	fight.call(false)
	pass_.call(4.0)
	o = Respawn.change(self, 1, two)
	if o.st != "cool" or absf(o.eta - 6.0) > 0.8 or ask.call(two) or not Respawn.change_word(o).begins_with("IN "):
		fails.append("change ship: 4 s after the fight %s" % o)
	pass_.call(7.0)
	if not ask.call(two):
		fails.append("change ship: 11 s after the fight it is still refused (%s)" % Respawn.change(self, 1, two))
	var told := [_left_empty(1, own)]
	crew[903].ship = 0
	told.append(_left_empty(1, own))
	crew[903].ship = own.ship_id
	crew[903].seat = "helm"
	told.append(_left_empty(1, own))
	crew[903].seat = "gun9"
	if told != [own.display_name() + ": nobody at the helm", own.display_name() + ": stands empty", ""]:
		fails.append("change ship: of the ship left the team hears %s" % [told])
	o = Respawn.change(self, 1, own)
	if o.st != "cool" or ask.call(own):
		fails.append("change ship: hopping back at once (%s)" % o)
	pass_.call(11.0)
	fight.call(true)
	pass_.call(1.0)
	o = Respawn.change(self, 1, own)
	if o.st != "it_fights" or ask.call(own):
		fails.append("change ship: into a ship in a fight (%s)" % o)
	fight.call(false)
	pass_.call(1.0)
	if not ask.call(own):
		fails.append("change ship: a fight of the other ship holds me up afterwards (%s)" % Respawn.change(self, 1, own))
	# Waking after a death has paid: no more seconds.
	crew[1]["hold"] = 9.0
	Respawn._clear(crew[1])
	if Respawn.change(self, 1, two).st != "ready":
		fails.append("change ship: seconds left after waking")
	two.alive = false
	ships.erase(two.ship_id)
	two.queue_free()
	tutorial = lesson
	_change_t = past


## HUD death head (23 Dec): a crew-only death keeps its cause on record,
## through the real paths (fire / thin air tick, a hit on your room, suit air).
func _crew_test_death_cause(own: Node, fails: Array) -> void:
	var saved_c: Dictionary = crew[1].duplicate(true)
	var saved_a = avatar_pos.get(1)
	var saved_f: Dictionary = own.fires
	var saved_air: Dictionary = own.air
	var t0 := Vector3i(-999, 0, 0)
	for t: Vector3i in Interior.tiles(own):
		if Interior.walkable(own, t) and not Interior.severed(own, t) and own.cell_owner.has(t):
			t0 = t
			break
	if t0.x == -999:
		fails.append("death cause: no walkable tile to stand on")
		return
	var put := func():
		crew[1] = saved_c.duplicate(true)
		crew[1].walk = own.ship_id
		crew[1].ship = own.ship_id
		crew[1].dead = 0.0
		crew[1].hp = 0.01
		crew[1].erase("covered")
		avatar_pos[1] = [own.ship_id, Interior.tile_center(t0), 0.0, ""]
	var cases := {"fire": {t0: 1.0}, "air": {}}
	for want in cases:
		put.call()
		own.fires = cases[want]
		var a2: Dictionary = saved_air.duplicate()
		a2[t0] = 100.0 if want == "fire" else 0.0
		own.air = a2
		own.breaches = {t0: 0.0} if want == "air" else {}
		own.air_low[t0] = -99.0
		_hurt_crew_inside(0.5)
		own.breaches = {}
		if crew[1].get("cause", "") != want or crew[1].dead <= 0.0:
			fails.append("death cause: died in %s, record says '%s'" % [want, crew[1].get("cause", "")])
	own.fires = saved_f
	own.air = saved_air
	put.call()
	crew_impact(own, own.cell_owner[t0])
	if crew[1].get("cause", "") != "room_hit":
		fails.append("death cause: a hit on your room left '%s'" % crew[1].get("cause", ""))
	# A death with no known cause must clear the last one (never a stale word).
	_kill(1)
	if crew[1].has("cause"):
		fails.append("death cause: an unknown death kept the last cause")
	put.call()
	crew[1]["eva"] = true
	eva_dies(1, "suit_air")
	if crew[1].get("cause", "") != "suit_air":
		fails.append("death cause: suit air death not recorded")
	crew[1] = saved_c
	if saved_a != null:
		avatar_pos[1] = saved_a
	else:
		avatar_pos.erase(1)


func _crew_test_near_hazard(own: Node, fails: Array) -> void:
	var saved_b: Dictionary = own.breaches
	var saved_f: Dictionary = own.fires
	own.fires = {}
	var t0: Vector3i = Vector3i(-999, 0, 0)
	var t2: Vector3i
	for t: Vector3i in Interior.tiles(own):
		for far: Vector3i in Interior.tiles(own):
			if far != t and far.y == t.y and Interior.walkable(own, t) and Interior.walkable(own, far) and Hazards.same_room(own, t, far) \
					and Interior.tile_center(far).distance_to(Interior.tile_center(t)) > 2.0 * Interior.TILE - 0.1:
				t0 = t
				t2 = far
	if t0.x != -999:
		var here := Interior.tile_center(t0)
		own.breaches = {t2: 0.3}
		if not Hazards.near_label(own, here).begins_with("SEAL THE HULL BREACH"):   # no key: here it does not work yet
			fails.append("R row: a breach two tiles away in your room did not outrank the part repair")
		own.breaches = {t0: 0.3}
		if Hazards.near_label(own, here) != "" or not Hazards.work_label(own, here).contains("SEAL"):
			fails.append("R row: a breach in reach must show its progress row, not the step-to-it row")
		# Vision R16: anywhere on your deck the breach names the row ...
		# (24 Dec: in the room itself; from farther off the one arrow names it.)
		own.breaches = {t0 + Vector3i(40, 0, 0): 0.3}
		if Hazards.near_label(own, here) != "":
			fails.append("R row: a breach in another room took the row")
		own.breaches = {t2: 0.3}
		if not Hazards.near_label(own, here, 2.0, false).contains("SEAL"):
			fails.append("R row: a breach in your room lost the row to a job you are not facing")
		# ... unless you are nearer to another job and facing it.
		if Hazards.near_label(own, here, 2.0, true) != "":
			fails.append("R row: the breach kept the row while you faced a nearer job")
		if not Hazards.near_label(own, here, 999.0, true).contains("SEAL"):
			fails.append("R row: a farther job you face took the row from the breach")
		own.breaches = {t0 + Vector3i(0, 9, 0): 0.3}
		if Hazards.near_label(own, here) != "":
			fails.append("R row: a breach on another deck took over the R row")
	own.breaches = saved_b
	own.fires = saved_f


## Lift 2 guard: the repair cue runs only while the job moves forward.
func _crew_test_work_cue(fails: Array) -> void:
	var a := Node.new()
	var job := {"kind": "repair", "label": "REPAIRING THE REACTOR", "frac": 0.5}
	work_moving(a, job, 10.0)
	if work_moving(a, job, 10.1):
		fails.append("repair cue ran while HP stood still (no parts / blocked)")
	job.frac = 0.52
	if not work_moving(a, job, 10.2):
		fails.append("repair cue did not run while HP rose")
	if not work_moving(a, job, 10.3):
		fails.append("repair cue dropped between HP steps")
	if work_moving(a, job, 10.2 + WORK_CUE_HOLD + 0.05):
		fails.append("repair cue kept running after HP stopped rising (done)")
	job.frac = 0.6
	job.label = "REPAIRING THE THRUSTER"
	if work_moving(a, job, 11.0):
		fails.append("repair cue carried over to another job")
	a.free()
	# Repaired = no scars, at the same share where R stops offering the job.
	if Interior.scar_count(Interior.REPAIRED_FRAC) != 0 or Interior.scar_count(Interior.REPAIRED_FRAC - 0.01) == 0:
		fails.append("scars and the R job disagree on when a part is repaired")


func _crew_test_power(own: Node, fails: Array) -> void:
	var inn = own.get("interior")
	if inn == null or not is_instance_valid(inn):
		return
	var part := -1
	for i in own.types.size():
		if not Interior.is_structure(own.types[i]) and own.hp[i] > 0.0 and own.is_online(i):
			part = i
			break
	if part < 0:
		fails.append("power guard: no powered room on the own ship")
		return
	var alert0: bool = inn._alert_on
	inn._alert_on = false
	inn._track_power(part, true)
	inn._track_power(part, false)
	var t: Vector3i = own.cells[part]
	var r0: float = inn.power_rise(part, t)
	var b0: float = inn.power_boot(part)
	inn._clock += 10.0
	inn._track_power(part, false)
	var r1: float = inn.power_rise(part, t)
	if r0 > 0.2 or b0 > 0.0:
		fails.append("power guard: a room snaps on instead of rising (%.2f, boot %.2f)" % [r0, b0])
	if r1 < 0.999:
		fails.append("power guard: a room never finishes coming back on")
	inn._alert_on = true
	inn._track_power(part, true)
	inn._track_power(part, false)
	if inn.power_rise(part, t) < 0.999:
		fails.append("power guard: in a fight a room must go straight on")
	inn._alert_on = alert0
	inn._power_on_at.erase(part)


## Hatch guard (vision passed r2, 18 Dec): the hatch plate tells the three
## states by shape and the air rush stops after VENT_RUSH game seconds.
func _crew_test_hatch(fails: Array) -> void:
	for id in ships:
		var s = ships[id]
		var inn = s.get("interior")
		if inn == null or not is_instance_valid(inn):
			continue
		var hk = null
		for k: Vector4i in Interior.door_edges(s):
			if Interior.is_hatch(k) and Interior.walkable(s, Vector3i(k.x, k.y, k.z)):
				hk = k
				break
		if hk == null:
			continue
		var doors0: Dictionary = s.doors
		var dd: Dictionary = doors0.duplicate()
		dd[hk] = Interior.DOOR_CLOSED
		s.doors = dd
		inn._update_vents(100.0, true)
		var fx: Dictionary = inn._hatch_fx.get(hk, {})
		if fx.is_empty():
			fails.append("hatch guard: %s's hatch has no plate" % s.display_name())
			s.doors = doors0
			return
		var slab: Node3D = fx.slab
		var space: Node3D = fx.space
		if not slab.visible or space.visible or absf(slab.position.x) > 0.01:
			fails.append("hatch guard: a closed hatch does not show a solid slab")
		fx.cycle_at = 100.0
		inn._update_vents(100.0 + ShipInterior.HATCH_CYCLE * 0.5, true)
		if slab.position.x > -0.2 or not (fx.sweep as Node3D).visible:
			fails.append("hatch guard: a cycling hatch's slab does not slide")
		dd = dd.duplicate()
		dd[hk] = Interior.DOOR_OPEN
		s.doors = dd
		inn._update_vents(110.0, true)
		var flow = fx.flow
		if slab.visible or not space.visible:
			fails.append("hatch guard: an open hatch does not show the cut-out to space")
		if flow == null or not flow.emitting:
			fails.append("hatch guard: an opened hatch does not vent the room")
		inn._update_vents(110.0 + ShipInterior.VENT_RUSH + 0.5, true)
		if flow != null and flow.emitting:
			fails.append("hatch guard: venting does not stop after %d s" % int(ShipInterior.VENT_RUSH))
		s.doors = doors0
		inn._update_vents(200.0, true)
		return
	fails.append("hatch guard: no ship with a hatch to check")


func _run_crew_test() -> void:
	Net.settings.bots = 0
	await get_tree().process_frame
	await get_tree().process_frame
	crew[1].erase("skill")   # the plain numbers first; _crew_test_skill has its own
	var fails := []
	# Death view guard (vision r12): own ship's breakup held first, then the
	# killcam, then allies, all on game seconds (the clock is physics delta).
	var PC = load("res://scripts/combat/player_controller.gd")
	if PC.dead_phase(6.0, true, 6.5) != "hold" or PC.dead_phase(7.0, true, 6.5) != "replay" or PC.dead_phase(1.0, true) != "hold" or PC.dead_phase(PC.BREAKUP_HOLD + 0.5, true) != "replay" \
			or PC.dead_phase(PC.BREAKUP_HOLD + PC.KC_SECONDS + 0.1, true) != "watch" or PC.dead_phase(PC.BREAKUP_HOLD + 0.5, false) != "watch":
		fails.append("death view phases wrong (hold, replay, watch)")
	var pc_src: String = PC.source_code
	var dv := pc_src.substr(pc_src.find("func _update_dead_view"), 1600)
	if "Time.get_ticks" in dv.substr(0, dv.find("_kc_start")):
		fails.append("death view clock runs on wall time")
	var own = ships[_sorted_ship_ids()[0]]
	var enemy = null
	for id in ships:
		if ships[id].team != own.team:
			enemy = ships[id]
			break
	# Ship-state light (vision passed 18 Dec; once lost in a merge): the
	# fight dims the lamps, a hit dips them, an unpowered room goes dark.
	_crew_test_light(own, fails)
	_crew_test_near_wall(own, fails)
	# A crewmate's name steps off the OUTSIDE window (vision, respawn r1).
	var card := [Rect2(900, 100, 300, 200)]
	if tag_slide(Rect2(860, 120, 60, 20), card) != -28.0 or tag_slide(Rect2(700, 120, 60, 20), card) != 0.0 or tag_slide(Rect2(1000, 120, 60, 20), card) != INF:
		fails.append("name tag: does not step off the OUTSIDE window")
	_crew_test_window(fails)
	_crew_test_scars(own, fails)
	_crew_test_take_look(own, fails)
	_crew_test_hatch(fails)
	_crew_test_work_cue(fails)
	_crew_test_near_hazard(own, fails)
	_crew_test_fire_creep(own, fails)
	_crew_test_power(own, fails)
	_crew_test_death_cause(own, fails)
	_guard_respawn_hud(fails)
	_crew_test_respawn(own, fails)
	# Vision rule: the job the HUD names is the job the body shows.
	if work_pose("breach") != "seal" or work_pose("repair") != "reach" or work_pose("fire") != "work":
		fails.append("work pose does not follow the HUD's R job")
	var nowhere := Vector3i(99, 0, 99)
	if not fixing_here(own, nowhere, -1, "breach") or not fixing_here(own, nowhere, -1, "fire"):
		fails.append("sealing/fighting a hazard on the next tile shows no work pose")
	if fixing_here(own, nowhere, -1, ""):
		fails.append("work pose with no R job")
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
	# Loading cover guard (vision): a ship with a crew member still under the
	# cover takes no hull or shield damage.
	own.set_meta("covered", true)
	var hp_before: float = own.hp[hull]
	own.damage_module(hull, 50.0, 0.0, self)
	var sh_before: float = own.shield_arc_hp[0] if own.shield_arc_hp.size() > 0 else 0.0
	own.damage_shield(50.0, 0)
	own.remove_meta("covered")
	if own.hp[hull] != hp_before or (own.shield_arc_hp.size() > 0 and own.shield_arc_hp[0] != sh_before):
		fails.append("a covered ship took damage")
	# Mixed case: one human aboard covered, one not -> the ship fights as
	# normal (takes damage) and only the covered body is protected.
	crew[777] = {"team": own.team, "ship": 0, "seat": "", "walk": own.ship_id, "home": own.ship_id, "hp": Defs.CREW_HP, "dead": 0.0}
	_covers_off.erase(777)
	_joined_at[777] = _time
	_covers_off[1] = true
	_test_covered = [777]
	_step_covers()
	if own.has_meta("covered"):
		fails.append("a ship with an uncovered human aboard is protected")
	if not crew[777].get("covered", false):
		fails.append("the covered body is not marked")
	var hp2: float = own.hp[hull]
	var lh = own.last_hit
	var ht_saved = (own.hit_time as Array).duplicate() if "hit_time" in own else []
	own.damage_module(hull, 5.0, 0.0, self)
	if own.hp[hull] == hp2:
		fails.append("mixed ship took no damage")
	own.set_module_hp(hull, hp2)
	own.last_hit = lh   # a test hit must not block the calm-rebuild check below
	if "hit_time" in own:
		own.hit_time = ht_saved
	# Two ships on one fleet slot (yard prints): back into the one you sat in.
	var two: Array = _sorted_ship_ids().slice(0, 2)
	var was_two: Array = two.map(func(i): return [ships[i].team, ships[i].get_meta("slot", 0)])
	for i in two:
		ships[i].team = own.team
		ships[i].set_meta("slot", 0)
	for i in two:
		crew[777]["own"] = i
		crew[777]["home"] = 0
		if _seat_order(777)[0] != i:
			fails.append("a respawn does not put you back into the ship you last sat in")
	# Whose ship is mine: the one I was in; a friend's in the same slot only in
	# a fight with a set fleet, never in a match (QA, 25 Dec).
	var me25 := {"team": own.team, "home": 0, "last_ship": two[1]}
	var rules25 = match_rules
	if Clarity.my_ship(self, me25) != ships[two[1]]:
		fails.append("the ship I was in is not mine")
	me25.last_ship = 999999
	match_rules = null
	if Clarity.my_ship(self, me25) == null:
		fails.append("the ship rebuilt in my slot is not mine")
	match_rules = Node.new()
	if Clarity.my_ship(self, me25) != null:
		fails.append("in a match a friend's ship is called mine")
	match_rules.free()
	match_rules = rules25
	for k in two.size():
		ships[two[k]].team = was_two[k][0]
		ships[two[k]].set_meta("slot", was_two[k][1])
	var save_walk = crew[1].get("walk", 0)
	var save_ship = crew[1].get("ship", 0)
	crew[1]["walk"] = 0
	crew[1]["ship"] = 0
	var save_home = crew[1].get("home", 0)
	crew[1]["home"] = 0
	_step_covers()
	if not own.has_meta("covered"):
		fails.append("a ship with only covered humans aboard is not protected")
	crew[1]["home"] = save_home
	crew[1]["walk"] = save_walk
	crew[1]["ship"] = save_ship
	_test_covered = []
	crew.erase(777)
	_step_covers()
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
			for want in ["locked", "open", "shut"] if st0 == Interior.DOOR_CLOSED else []:
				toggle_door(own.ship_id, dk)   # the panel goes round
				var got: String = "locked" if own.door_locked(dk) else ("open" if own.doors[dk] == Interior.DOOR_OPEN else "shut")
				if got != want:
					fails.append("the control room's click made the door %s, not %s" % [got, want])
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
	var big := float(crew[1].hp) - 40.0
	own.types[mb] = "medbay_s"
	crew[1].hp = 40.0
	_hurt_crew_inside(1.0)
	if crew[1].hp <= 40.0 or crew[1].hp - 40.0 >= big:
		fails.append("Medbay S heals %.1f, a Medbay %.1f: want some, but less" % [crew[1].hp - 40.0, big])
	own.types[mb] = "medbay"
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
	own.load_pods()
	own.remove_meta("pod_back")
	# Closed in on every side it stays (28 Dec); one side open again, it leaves.
	var round_it := []
	for q: Vector3i in own.cells_of(pb):
		for d: Vector3i in [Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK]:
			if not q + d in own.cells_of(pb):
				round_it.append(q + d)
	var kept: Array = own.cells.duplicate()
	var spare := range(own.types.size()).filter(func(j): return own.hp[j] > 0.0 and own.types[j] in ["armor", "hull"] and not own.cells[j] in round_it)
	var free := round_it.filter(func(q): return not range(own.types.size()).any(func(j): return own.hp[j] > 0.0 and q in own.cells_of(j)))
	if spare.size() < free.size():
		fails.append("pod: not enough plates to close its bay in for the test")
	else:
		for k in free.size():
			own.cells[spare[k]] = free[k]
		launch_pod(pod_aim)
		if _pods.has(1) or not own.pod_ready(pb):
			fails.append("a pod closed in on every side left through the hull")
		for j in kept.size():
			own.cells[j] = kept[j]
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
	own.load_pods()
	own.remove_meta("pod_back")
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
	own.load_pods()
	own.remove_meta("pod_back")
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
			eva_start(1, Eva.hatch_outside(enemy, ek), enemy.velocity, enemy)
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
	_put_on_foot(1, own.ship_id, Interior.open_spot(own, Interior.seat_tile(own, "helm"), Interior.tile_center(Interior.seat_tile(own, "helm"))))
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
	# A Rock with its shoulder to a wall is drawn clear of it, in the open it is not moved.
	for t: Vector3i in Interior.tiles(own):
		if not Interior.walkable(own, t) or Interior.connected(own, t, t + Vector3i.RIGHT):
			continue
		var edge: float = Unit.CELL * 0.5 - Interior.WALL_HALF_T
		var by := Interior.tile_center(t) + Vector3(Unit.CELL * 0.5 - Interior.BODY_R, 0, 0)
		var off := Interior.stand_clear(own, by, 0.0, CrewArt.GIRTH.rock)
		var side: float = by.x + off.x - Interior.tile_center(t).x + CrewArt.GIRTH.rock.x
		if side > edge + 0.01 or Interior.stand_clear(own, Interior.tile_center(t), 0.0, CrewArt.GIRTH.human) != Vector3.ZERO:
			fails.append("a Rock beside a wall reaches %.2f m, the wall stands at %.2f" % [side, edge])
		break
	# Every race, with the most each may carry when it is at its best.
	for r: String in Skill.RACES:
		var most := Skill.arms({"race": r, "skill": {"carry": [Skill.TOP, 0.0]}})   # the Zoltan: 8 (G, 23 Dec: "twice as many")
		var seen := AABB()
		for kind in ["", "cell", "shell", "rocket", "ore", "core"]:
			var av: Dictionary = Art.avatar(0, r)
			var root: Node3D = av.root
			if kind == "":
				(av.frame as Node3D).free()   # shown with a load only
			else:
				Art.avatar_hold(av, CrewProps.make_stack(kind, most if kind != "core" else 1), "pile" if av.has("pile") else "shoulder")
			Art.avatar_pose(av, 0.0, 0.0)
			var box := CrewProps._aabb(root, Transform3D.IDENTITY)
			seen = seen.merge(box) if seen.size.y > 0.0 else box
			if kind == "" and box.end.z > Interior.BODY_R + 0.05:
				fails.append("a %s reaches %.2f m back: it would stand through a wall or a closing door" % [r, box.end.z])
			if box.size.y > Unit.CELL * 0.95 or box.size.x > Unit.CELL * 0.6 or box.size.z > Unit.CELL * 0.6:
				fails.append("a %s carrying %d %s is %.2f x %.2f x %.2f m: must fit one 2 m block" % [r, most, kind, box.size.x, box.size.y, box.size.z])
			root.free()
		print("[crew-test] %s with up to %d loads: %.2f m tall, %.2f x %.2f m" % [r, most, seen.size.y, seen.size.x, seen.size.z])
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
		own.last_hit = Defs.game_time()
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
		# Calm runs on GAME time (vision 18 Dec: no rule on the wall clock).
		own.last_hit = Defs.game_time() - 5.0
		own.assign_control()
		if absf(own.battle_left - (Defs.REBUILD_CALM_SECS - 5.0)) > 0.5:
			fails.append("calm timer is not on game time (%.1f s left, expected %.1f)" % [own.battle_left, Defs.REBUILD_CALM_SECS - 5.0])
		own.last_hit = -100.0
		own.assign_control()
	# G: an extra player is never a downside: with every seat taken they
	# still come aboard on foot.
	var was_seat: String = crew[1].seat
	var was_ship: int = crew[1].ship
	_put_on_foot(1, own.ship_id, Interior.open_spot(own, Interior.seat_tile(own, "helm"), Interior.tile_center(Interior.seat_tile(own, "helm"))))
	if crew[1].walk != own.ship_id or crew[1].seat != "" or not Interior.can_stand(own, avatar_pos[1][1]):
		fails.append("joining as crew on foot did not put you aboard standing")
	if was_seat != "":
		_put_in_seat(1, was_ship, was_seat)
	# Every preset: ladders climb both ways; F at a ladder foot never seats you
	# on another deck (QA r4, Ranger).
	var empty_before := {}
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
		for i in ls.types.size():   # rooms are laid tile by tile where one can stand: elsewhere no machinery is built
			if ls.cells_of(i).any(func(t): return Interior.walkable(ls, t)) and not Interior.walkable(ls, Interior.machine_tile(ls, i)):
				fails.append("%s: the %s room %d stays without its machinery" % [dn, ls.types[i], i])
			if Interior.walkable(ls, Interior.machine_tile(ls, i)) and not Interior.walkable(ls, ls.cells[i]):
				empty_before[dn] = empty_before.get(dn, []) + [ls.types[i]]
		for t in Interior.tiles(ls):
			if Interior.has_ladder(ls, t, 1):
				var foot: Vector3 = Interior.tile_center(t) + (Interior.ladder_spot_of(ls, t)[0] as Vector3)
				var st := nearest_free_seat(ls, foot)
				if st != "" and Interior.seat_tile(ls, st).y != t.y:
					fails.append("%s ladder %s: F seats you on another deck (%s)" % [dn, str(t), st])
		ships.erase(lid)
		ls.queue_free()
	print("[crew-test] rooms whose machine fills their first cell: ", empty_before)
	# Guard (HUD thread): on Tab the room names are flat words drawn by
	# crew_overlay from interior.near_flat, and no world-size room label
	# shows (vision batch 3; lost once in a merge).
	if own.interior != null:
		var was_tab: bool = Clarity.informed
		Clarity.informed = true
		own.interior._update_near_labels()
		Clarity.informed = was_tab
		if not ("near_flat" in own.interior):
			fails.append("Tab room names: interior.near_flat is missing (flat room names lost)")
		else:
			if own.interior.near_flat.is_empty() and own.interior._viewer_local() != null:
				fails.append("Tab room names: no flat room name near the player on Tab")
			for e in own.interior._near_labels:
				if is_instance_valid(e[0]) and e[0].visible:
					fails.append("Tab room names: a world-size room label shows on Tab")
					break
		own.interior._update_near_labels()
	else:
		print("[crew-test] no interior built: Tab room name guard skipped")
	# Guard (HUD thread, QA r13): a gun with an empty magazine is never
	# called ready, and a fully lost row is drawn loud. Both are read from
	# the scripts' own rules so the guard fails if a rule is removed.
	var vb_src: String = FileAccess.get_file_as_string("res://scripts/clarity/volley_bar.gd")
	if not vb_src.contains("not can_fire.is_empty()") or not vb_src.contains("mini(99,"):
		fails.append("weapon bar: READY must ignore guns with nothing loaded, and CHARGING must stop at 99%")
	var sb_src: String = FileAccess.get_file_as_string("res://scripts/clarity/ship_bar.gd")
	if not sb_src.contains("var loud := st >= 2\n") or not sb_src.contains("\"NO STATION\" if _seat_lost(s, seat)"):
		fails.append("ship bar: a fully LOST row must be loud, and a bot without a station says NO STATION")
	# Guard (HUD thread, QA r14): beyond every gun's reach the weapon bar is
	# never ready and says OUT OF RANGE; the spacewalk view names your ship
	# when no hatch is near; notices step below the Tab info lines.
	var vb14: String = FileAccess.get_file_as_string("res://scripts/clarity/volley_bar.gd")
	if not vb14.contains("and not far") or not vb14.contains("OUT OF RANGE: %s, reach %s"):
		fails.append("weapon bar: a target beyond reach must read OUT OF RANGE, never ready")
	var pc14: String = FileAccess.get_file_as_string("res://scripts/combat/player_controller.gd")
	if not pc14.contains("eva_home_word = \"YOUR SHIP\"") or not pc14.contains("Clarity.tab_info_rect.grow"):
		fails.append("HUD: the spacewalk must point to YOUR SHIP at any distance, and notices must step below the Tab info lines")
	# Guard (HUD thread, vision 19 Dec): 1280x720 is the smallest layout. The
	# window cannot go below it, and a smaller picture is that layout scaled.
	var net19: String = FileAccess.get_file_as_string("res://scripts/net/net.gd")
	if Net.MIN_UI != Vector2i(1280, 720) or not net19.contains("root.min_size = MIN_UI") or not net19.contains("sz.x / float(MIN_UI.x)"):
		fails.append("window: nothing is laid out below 1280x720 (minimum window size, smaller pictures scale down whole)")
	# Guard (HUD thread, vision 19 Dec, a first test flight): a held fire
	# button never reads HOLDING FIRE; a ship that cannot jump shows no SPACE
	# line until the key is pressed; the lock keeps the same five keys in place.
	var vb19: String = FileAccess.get_file_as_string("res://scripts/clarity/volley_bar.gd")
	var ph19: String = FileAccess.get_file_as_string("res://scripts/combat/pilot_hud.gd")
	if vb19.contains("+= \"    HOLDING FIRE\"") or not vb19.contains("FIRES WHEN CHARGED"):
		fails.append("weapon bar: a held fire button says FIRES WHEN CHARGED, never HOLDING FIRE")
	if not ph19.contains("elif now - _space_flash < 4.0:"):
		fails.append("pilot keys: no SPACE line on a ship that cannot jump, until the key is pressed")
	if not ph19.contains("Clarity.under_hud_row(r, _row_back)") or not ph19.contains("cx = _fly_cx(cx, y)"):
		fails.append("pilot keys: the travel row is placed first (the status line steps clear of it), and the bottom row starts clear of the ship bar")
	var pc19: String = FileAccess.get_file_as_string("res://scripts/combat/player_controller.gd")
	if not vb19.contains("var shows := false") or not pc19.contains("_volley_bar.visible and _volley_bar.shows"):
		fails.append("status line: on a seat without guns it takes the weapon bar's place (bottom centre), not a place above an empty bar")
	# Guard (weapons, cold run 2): a volley's misses are reported a full
	# flight after firing; they join the line their hits opened ("4/6 HIT",
	# never "4/4 HIT" then "0/2 HIT"), and never a later volley's line.
	var fx19 = load("res://scripts/clarity/clarity_fx.gd")
	var lw19 := ""
	for wn in Defs.WEAPONS:
		if Defs.WEAPONS[wn].has("range") and not Defs.WEAPONS[wn].has("homing"):
			lw19 = wn
			break
	var fly19: float = fx19.miss_delay(lw19)
	# fired at t=0, hits land at 0.4..0.5 s, the miss is reported at fly19.
	if lw19 == "" or not fx19.miss_joins({"start": 0.4, "last": 0.5}, fly19, lw19):
		fails.append("LAST VOLLEY: a miss reported after its volley's hits must join that volley's line")
	if lw19 != "" and fx19.miss_joins({"start": 0.4, "last": 0.5}, fly19 + 4.0, lw19):
		fails.append("LAST VOLLEY: a miss from a later volley must not join an old line")
	for c in [[{"hits": 1, "shots": 1, "notes": ["-90 SHIELD"]}, "LAST VOLLEY  1/1 HIT   THEIR SHIELD HELD"],
			[{"hits": 2, "shots": 2, "notes": ["-90 SHIELD", "SHIELD DOWN"]}, "LAST VOLLEY  2/2 HIT   SHIELD DOWN"],
			[{"hits": 2, "shots": 2, "notes": ["-90 SHIELD", "-40 LASER S"]}, "LAST VOLLEY  2/2 HIT"],
			[{"hits": 1, "shots": 1, "notes": ["SPIKE PLATES LOST"], "ram": true}, "YOUR RAM HIT · their SPIKE PLATES lost"]]:
		if fx19.volley_line(c[0], false) != c[1]:
			fails.append("volley line: '%s' instead of '%s'" % [fx19.volley_line(c[0], false), c[1]])
	# Guard (HUD thread, QA r15 + builder cold run 3).
	var gs15: String = FileAccess.get_file_as_string("res://scripts/clarity/gun_sight.gd")
	var gx15: String = FileAccess.get_file_as_string("res://scripts/galaxy/galaxy.gd")
	var gh15: String = FileAccess.get_file_as_string("res://scripts/galaxy/galaxy_hud.gd")
	var pc15: String = FileAccess.get_file_as_string("res://scripts/combat/player_controller.gd")
	if not gs15.contains("Clarity.add_block(to_global_rect(back))") or not gx15.contains("is_compass_letter(str(it[0])) and Clarity.under_hud(box.grow(COMPASS_MARGIN))") \
			or not Galaxy.is_compass_letter("W") or Galaxy.is_compass_letter("STAR"):
		fails.append("compass: a compass letter is never drawn over HUD words (the gun key row is a HUD block)")
	if gh15.contains("_text_c(Vector2(vs.x * 0.5, vs.y * 0.28), g0.text") or not gh15.contains("ctl.notice_idle()"):
		fails.append("Core lines: a new goal waits for the notice line, it has no banner place of its own")
	if not pc15.contains("col_layout = false   # dead") or not pc15.contains("< DEAD_HOLD_FRESH"):
		fails.append("death line: always top left at full size; the breakup hold only when you were aboard")
	if not gh15.contains("Clarity.under_hud(piece.grow(GOAL_MARGIN if"):
		fails.append("goal mark: the arrow and its words step off panels together, as one piece")
	# Guard (HUD thread, vision 19 Dec): a Core goal is written for the person
	# reading it. CARRY when your own ship has it (mark on your Outpost),
	# ESCORT only when a teammate's ship has it.
	var ob19: String = FileAccess.get_file_as_string("res://scripts/galaxy/objectives.gd")
	if not ob19.contains("if cs and cs == me:") or not ob19.contains("CARRY YOUR CORE home to your Outpost") or not ob19.contains("CARRY THE %s CORE to your Outpost") \
			or ob19.count("\"YOUR OUTPOST\"") < 2 or not gh15.contains("g0.get(\"mark\"") or ob19.contains(", RAID,") or ob19.count("\"YOUR CORE\"") < 5:
		fails.append("Core goals: your own carry reads CARRY ... with the mark on YOUR OUTPOST, never ESCORT (carried by your own ship)")
	if not pc15.contains("_show_notice(NO_PILOT_GUN_LINE)"):
		fails.append("pilot fire button: with no pilot gun it must answer, not do nothing")
	# Guard (HUD thread, QA r16).
	var pcs16 = load("res://scripts/combat/player_controller.gd")
	if not pcs16.changed_ship(3, {"ship": 5}) or pcs16.changed_ship(5, {"ship": 5}) or pcs16.changed_ship(0, {"ship": 5}) or not pc15.contains("changed_ship(_aboard_was, me)"):
		fails.append("spawn line: a ship taken from the shipyard is not named, or the one you sat in is")
	if pcs16.spawn_line(false, "Pilot", "Shuttle Dart") != "YOU ARE: PILOT of Shuttle Dart" or not pcs16.spawn_line(true, "Pilot", "X").begins_with("BACK IN THE FIGHT") \
			or not pc15.contains("_greeted = spawn_line(after_death,"):
		fails.append("spawn line: a first seat says YOU ARE: ..., BACK IN THE FIGHT only after a death")
	var vbs16 = load("res://scripts/clarity/volley_bar.gd")
	var w16: String = vbs16.wrap_items(ThemeDB.fallback_font, "LAST VOLLEY  2/2 HIT   COCKPIT LOST   POWER CORE LOST", 330.0, 13)
	if not w16.contains("\n") or w16.contains("POWER\n") or not w16.contains("POWER CORE LOST"):
		fails.append("LAST VOLLEY: a wrapped line must break between items, never inside a name")
	var eh16: String = FileAccess.get_file_as_string("res://scripts/economy/econ_hud.gd")
	if eh16.contains("label, DIM, 13)") or not eh16.contains("PRINT_SIZE + 10.0"):
		fails.append("print line: on a plate at the weight of the other own-side lines, not small grey text")
	# Guard (HUD thread, QA r17).
	if pcs16.death_cause("was sandblasted by dust at 410 m/s") != "sandblasted by dust at 410 m/s" \
			or pcs16.death_cause("Laser S from Dart", "pirate Dart") != "killed by pirate Dart" \
			or pcs16.death_cause("Laser S from Dart") != "killed by Dart" \
			or pcs16.death_cause("", "enemy Wasp") != "killed by enemy Wasp" \
			or not FileAccess.get_file_as_string("res://scripts/combat/player_controller.gd").contains("[side, ship.mark_title()]") \
			or pcs16.death_head(false, "burned up near a star") != "YOUR SHIP WAS DESTROYED: burned up near a star" \
			or pc15.count("death_head(") < 4:
		fails.append("death screen: the head line always names the cause on record (hazard or killer)")
	if pcs16.incoming_shown(true, "INCOMING  2 Laser S   0.0 s") != "" or not pc15.contains("incoming_shown(_dead_since >= 0.0"):
		fails.append("death screen: no INCOMING line at a ship that is gone")
	var win17 := Rect2(880, 60, 380, 240)
	var ip17: Vector2 = pcs16.incoming_place(520.0, 40.0, 1280.0, 150.0, [win17])
	var ip17b: Vector2 = pcs16.incoming_place(520.0, 40.0, 1280.0, 150.0, [Rect2(300, 130, 680, 80)])
	if Rect2(ip17, Vector2(520, 40)).intersects(win17) or ip17b.y < 210.0 \
			or pcs16.incoming_place(520.0, 40.0, 1280.0, 150.0, []) != Vector2(380, 150) or not pc15.contains("\t_place_incoming()") \
			or pcs16.incoming_room(62.0, 1280.0, [win17]) > 456.0 or pcs16.incoming_room(62.0, 1280.0, []) < 1200.0:
		fails.append("INCOMING line: clear of the target window and of HOST NOT RESPONDING")
	# Guard (vision, 2026-12-24): what you can still dodge first, each kind with its
	# own time, none under half a second, never more than three and a count.
	for w24: Array in [
			[[[0.1, "Laser S", "laser_lite"], [0.2, "Laser S", "laser_lite"], [2.4, "Fire bombs", "firebomb"], [2.6, "Fire bombs", "firebomb"], [3.2, "Breach bombs", "breachbomb"]], "INCOMING  2 fire bombs   2.4 s\n1 breach bomb 3.2 s   2 lasers S"],
			[[[0.1, "Laser S", "laser_lite"]], ""],
			[[[0.7, "Rockets S", "rocket"]], "INCOMING  1 rocket S   0.7 s"],
			[[[0.9, "Cheap laser", "laser_lite"], [0.9, "Cheap laser", "laser_lite"]], "INCOMING  2 cheap lasers   0.9 s"],
			[[[0.3, "Laser S", "laser_lite"], [0.8, "Halberd", "halberd"]], "INCOMING  1 halberd   0.8 s\nturn a shield to it"],
			[[[0.1, "A", "laser_lite"], [0.6, "B", "cannon"], [0.7, "C", "cannon_m"], [0.8, "D", "cannon_l"], [0.9, "E", "laser_m"], [1.5, "Cheap rockets", "rocket_lite"]], "INCOMING  1 cheap rocket   1.5 s\n1 B 0.6 s   1 C 0.7 s   1 D 0.8 s   +2 more"]]:
		if fx19.incoming_words(w24[0], true) != w24[1]:
			fails.append("INCOMING reads '%s', should be '%s'" % [fx19.incoming_words(w24[0], true), w24[1]])
	# Guard (vision, 2026-12-24): a new place says one line, then its finds in one.
	var ar := Arrival.new()
	var ar_said: Array = []
	ar.say = func(t: String, _s: float) -> void: ar_said.append(t)
	ar.whisper = func(t: String) -> void: ar_said.append("small " + t)
	var ar_other := func(t: String) -> void: ar_said.append("other " + t)
	ar.step(0.0, 1, 0, "Kera", "Red giant", false)
	ar.holds("FOUND in Vasni: a derelict to salvage. Fly there and have a look", 0.0, ar_other)   # a teammate is there
	for tick in 400:
		var now := 0.1 * tick
		if tick == 30:
			ar.holds("SCOUTING: Discovered Tirsen: Merging black holes · unusual: rogue planet", now, ar_other)
			ar.holds("FOUND in Tirsen: a cache of drifting goods. Fly there and have a look", now, ar_other)
			ar.holds("FOUND in Tirsen: a derelict to salvage. Fly there and have a look", now, ar_other)
		ar.step(now, 1, 0 if tick < 31 or tick >= 200 else 1, "Kera" if tick < 31 or tick >= 200 else "Tirsen", "Merging black holes" if tick < 200 else "Red giant", tick > 199 and tick < 260)
	if ar_said != ["other FOUND in Vasni: a derelict to salvage. Fly there and have a look", "TIRSEN · Merging black holes · unusual: rogue planet",
			"2 FINDS: a cache of drifting goods, a derelict to salvage   [M] map", "small KERA", "KERA · Red giant"]:
		fails.append("arriving says %s" % [ar_said])
	for w26: Array in [[["a derelict to salvage", "a derelict to salvage"], "2 FINDS: derelicts to salvage   [M] map"], [["a derelict to salvage", "an abandoned ship", "a derelict to salvage"], "3 FINDS: 2 derelicts to salvage, an abandoned ship   [M] map"]]:
		if Arrival.finds_line(w26[0]) != w26[1]:
			fails.append("finds read '%s'" % Arrival.finds_line(w26[0]))
	for kind: String in Finds.WORDS.values():
		if not Arrival.MANY.has(kind):
			fails.append("no plural for '%s'" % kind)
	for w25: String in ["KERA · Red giant", "2 FINDS   [M] map", "FOUND: a derelict to salvage   [M] map"]:
		if TopPlates.rank_of(w25) != TopPlates.NEWS:
			fails.append("'%s' is no news" % w25)
	# Guard (vision, 2026-12-24): one order at the top of a fight. Boarders cut
	# news of your own, that comes back; an answer to a key is dropped, not late;
	# a survey waits for the fight's end; your Core never waits over 2 s.
	var tp := TopPlates.new()
	tp.say("CORE: Blue carries your Core", TopPlates.rank_of("CORE: Blue carries your Core"), 0.0, true)
	tp.say("BOARDERS IN THE BRIDGE", TopPlates.rank_of("BOARDERS IN THE BRIDGE"), 1.0, true)
	tp.say("TARGET DESTROYED", TopPlates.rank_of("TARGET DESTROYED"), 1.0, true)
	tp.say("SCOUTING: Survey of Kera complete", TopPlates.rank_of("SCOUTING: Survey of Kera complete"), 1.0, true)
	var told: Array = [tp.now.text.left(4)]
	if tp.aside.get("text", "") != "TARGET DESTROYED":
		fails.append("an answer to a key does not come at once while boarders have the top")
	for ti in 200:
		if tp.step(1.0 + ti * 0.1, ti < 150) and not tp.now.is_empty():
			told.append("%s %d" % [tp.now.text.left(4), roundi(ti * 0.1)])
	if told != ["BOAR", "CORE 2", "BOAR 4", "SCOU 15"]:
		fails.append("notices in a fight come as %s" % [told])
	tp = TopPlates.new()
	for own24: String in ["Dana's Shuttle Mosquito 3", "TEAM Shuttle Mosquito 3"]:
		if TopPlates.rank_of(own24 + " IS A WRECK: go aboard and shut its reactor down, or lose it") != TopPlates.TAKE:
			fails.append("the wreck of %s waits behind other news" % own24)
	var late24 := {"text": "RED Ranger IS A WRECK: go aboard and shut its reactor down to take it", "t0": 5.0}
	if TopPlates._too_late(late24, 30.0) or not TopPlates._too_late(late24, 5.5 + Hulk.MELT - WreckWarn.AHEAD):
		fails.append("\"go aboard\" is said with too little time left, or not at all")
	tp = TopPlates.new()
	tp.hush = true
	tp.say("RED Ranger is CLOAKED: nothing to lock on to", TopPlates.rank_of("RED Ranger is CLOAKED: nothing to lock on to"), 0.0, false)
	tp.step(0.5, false)
	if not tp.now.is_empty() or tp.aside.is_empty():
		fails.append("an answer to a key stands over a danger plate, or nowhere")
	# Small news waits while TAB is held, then comes in its order, each its full time.
	tp = TopPlates.new()
	var news28 := ["SCOUTING: one", "FOUND in Vasni: two", "SCOUTING: three"]
	tp.say(news28[0], TopPlates.NEWS, 0.0, false)
	var stood28 := {}
	for ti in 500:
		var t28 := ti * 0.1
		tp.tab = t28 >= 3.0 and t28 < 28.0   # longer than news lives otherwise
		if ti in [40, 50]:
			tp.say(news28[1 if ti == 40 else 2], TopPlates.NEWS, t28, false)
		tp.step(t28, false)
		if tp.tab and not tp.now.is_empty():
			fails.append("with TAB held '%s' stands at %.1f s" % [tp.now.text, t28])
			break
		if t28 >= 28.0 and not tp.now.is_empty():
			stood28[tp.now.text] = stood28.get(tp.now.text, 0) + 1
	if stood28.keys() != news28 or stood28.values().any(func(n): return absi(n - roundi(TopPlates.STAY * 10.0)) > 1):
		fails.append("news that waited for TAB comes as %s (tenths of a second)" % stood28)
	# A hint about the settings waits while any danger plate is up, then comes.
	tp = TopPlates.new()
	var slow24 := "Running slow (12 FPS). Esc, Settings, Graphics Low makes it smoother."
	tp.say(slow24, TopPlates.rank_of(slow24), 0.0, false)
	var at_first: bool = not tp.now.is_empty()
	tp.busy = true
	tp.step(1.0, false)
	var in_danger: bool = tp.now.is_empty()
	tp.step(60.0, false)
	in_danger = in_danger and tp.now.is_empty()
	tp.busy = false
	tp.step(61.0, false)
	if not (at_first and in_danger and tp.now.get("text", "") == slow24):
		fails.append("the slow hint stands over a danger plate, or never comes")
	tp = TopPlates.new()
	tp.say("BOARDING POD INCOMING", TopPlates.BOARD, 0.0, true)
	tp.say("BOARDERS IN THE BRIDGE", TopPlates.BOARD, 3.0, true)
	if tp.now.text != "BOARDERS IN THE BRIDGE" or not tp.waiting.is_empty():
		fails.append("top plate: they are in, and the pod on its way still waits: %s" % [tp.waiting])
	tp.say("BOARDERS IN THE MEDBAY", TopPlates.BOARD, 3.6, true)
	if tp.now.text != "BOARDERS IN THE MEDBAY" or not tp.waiting.is_empty():
		fails.append("boarders: the plate names a room they have left")
	# Later news of a Core takes out the older; the other Core's news stays (25 Dec).
	tp = TopPlates.new()
	for core25: Array in [["CORE: YOUR CORE breaks in 60 s", 0.0], ["CORE: RED CORE knocked loose (its vault was breached)", 0.5], ["CORE STOLEN: Your team took the RED CORE. It shows on every map.", 0.6], ["THE RED CORE IS IN YOUR VAULT: hold it 5 min and RED is out", 0.7]]:
		tp.say(core25[0], TopPlates.rank_of(core25[0]), core25[1], true)
	var of25: Array = ([tp.now] + tp.waiting).map(func(e: Dictionary) -> String: return str(e.get("text", "")).left(12))
	of25.sort()
	if of25 != ["CORE: YOUR C", "THE RED CORE"]:
		fails.append("old news of a Core still waits: %s" % [of25])
	tp.say("KERA · Red giant", TopPlates.NEWS, 0.8, false)
	if TopPlates.core_of(tp.now.get("text", "")) == "":
		fails.append("the name of a place pushes the Core's order away")
	for core26: Array in [["RED HAS YOUR CORE: take it back within 5 min or your team is out", "YOUR"], ["CORE: Your team has its Core back. It is off enemy maps.", "YOUR"], ["CORE: RED retook their Core. It is off your maps.", "RED"], ["CORE: " + CoreWords.back(1, 0, false), "RED"], ["CORE: " + CoreWords.back(1, 1, false), "YOUR"], ["CORE: The vault is empty: RED hid its Core somewhere else", ""], ["GUN 1 BROKEN", ""]]:
		if TopPlates.core_of(core26[0]) != core26[1]:
			fails.append("'%s' is taken for news of the Core '%s'" % [core26[0], TopPlates.core_of(core26[0])])
	# What ends your ship stands over all of it, in one piece (clarity, 24 Dec).
	var te := TopPlates.new()
	te.say("GUN 1 BROKEN", TopPlates.LOSS, 0.0, true)
	te.say("COCKPIT 53 %: lose it and the ship is lost", TopPlates.rank_of("COCKPIT 53 %: lose it and the ship is lost"), 0.1, true)
	te.say("GUN 2 BROKEN", TopPlates.LOSS, 2.5, true)
	te.step(3.0, true)
	if not NearEnd.is_line(te.now.get("text", "")):
		fails.append("STANDS: the line about your ship's end gives way to '%s'" % te.now.get("text", ""))
	# It stands on while it is true: an answer goes to the key row, a loss is read and
	# it comes back, with the end that near it does not give way (vision, 29 Dec).
	var ts := TopPlates.new()
	ts.standing = "REACTOR 40 %: lose it and the ship is lost"
	ts.my_fight = true
	var got: Array = []
	ts.step(0.0, true)
	got.append(ts.now.get("text", "").left(4))
	ts.say("TARGET WINDOW: on", TopPlates.REPLY, 0.1, true)
	ts.say("TEAM Shuttle Mosquito 1 IS A WRECK: go aboard", TopPlates.TAKE, 0.2, true)
	got.append(ts.now.get("text", "").left(4) + ts.aside.get("text", "").left(4))
	ts.say("GUN 1 BROKEN", TopPlates.LOSS, 0.3, true)
	got.append(ts.now.get("text", "").left(4))
	ts.step(5.0, true)
	got.append(ts.now.get("text", "").left(4))
	ts.standing_red = true
	ts.say("GUN 2 BROKEN", TopPlates.LOSS, 5.1, true)
	got.append(ts.now.get("text", "").left(4))
	ts.say("YOUR STATION IS LOST: GUN 1", TopPlates.LOSS, 5.2, true)
	got.append(ts.now.get("text", "").left(4))
	ts.step(10.0, true)
	got.append(ts.now.get("text", "").left(4))
	ts.standing = ""
	ts.waiting.clear()
	ts.step(11.0, true)
	got.append(ts.now.get("text", "").left(4))
	if got != ["REAC", "REACTARG", "GUN ", "REAC", "REAC", "YOUR", "REAC", ""]:
		fails.append("the last warning stands on as %s" % [got])
	for rk: Array in [["ALARM: an enemy is in your Dart's COCKPIT. It is theirs", TopPlates.TAKE], ["BOARDING POD INCOMING", TopPlates.BOARD], ["GUN 1 BROKEN", TopPlates.LOSS], \
			["YOUR FIELD POST 1 UNDER ATTACK: in Kera", TopPlates.OWN], ["View: near", TopPlates.REPLY], ["Sensor globe: turns with your heading", TopPlates.REPLY], ["GUN VIEW: move the mouse", TopPlates.REPLY], ["Mara marked: Dart", TopPlates.REPLY], ["FOUND in Kera: a derelict to salvage. Fly there and have a look", TopPlates.NEWS]]:
		if TopPlates.rank_of(rk[0]) != rk[1]:
			fails.append("notice '%s' has rank %d, should be %d" % [rk[0], TopPlates.rank_of(rk[0]), rk[1]])
	# Guard (clarity, 2026-12-24): on arrival one danger has its name.
	var gx24 := preload("res://scripts/galaxy/galaxy.gd")
	var star24 := ["STAR · kills on touch", Vector3(0, 0, -90000)]
	var belt24 := ["METEOR FIELD · light ships die here", Vector3(0, 0, -9000)]
	var neb24 := ["GLOWING NEBULA · nobody sees past 600 m", Vector3(0, 0, -300)]
	var ion24 := ["ION STORM · switches parts off", Vector3(2000, 0, 0)]
	for c24: Array in [[[star24, belt24, neb24, ion24], Vector3(0, 0, -1000), belt24[0]], [[star24, neb24, ion24], Vector3.ZERO, star24[0]], [[neb24, ion24], Vector3.ZERO, ion24[0]], [[neb24], Vector3.ZERO, ""]]:
		if gx24.first_danger(c24[0], Vector3.ZERO, c24[1]) != c24[2]:
			fails.append("on arrival the one name is '%s', not '%s'" % [gx24.first_danger(c24[0], Vector3.ZERO, c24[1]), c24[2]])
	if gx24.aimed_danger([star24, belt24, neb24, ion24], Vector3.ZERO, Vector3(0.95, 0, 0.1)) != ion24[0] or gx24.aimed_danger([star24, ion24], Vector3.ZERO, Vector3.UP) != "" or gx24.aimed_danger([neb24], Vector3.ZERO, Vector3.FORWARD) != "":
		fails.append("on arrival the danger under the aim has no name, or another has")
	# Guard (clarity, 2026-12-24): a ship that flies towards a shot meets it with its
	# shield, wherever the shot stood between two ticks.
	for sid24 in ships:
		var s24: Node = ships[sid24]
		if s24.shield_mods.is_empty() or s24.hp[s24.shield_mods[0]] <= 0.0:
			continue
		var was24: float = s24.shield_arc_hp[0]
		var v24: Vector3 = s24.velocity
		var at24: Vector3 = s24.global_position
		var face24: Vector3 = (s24.global_basis * s24.arc_dir(0)).normalized()
		s24.shield_arc_hp[0] = 100.0
		s24.velocity = face24 * 20.0
		var slipped := 0
		var drawn_in := 0   # and its picture ends there too, not on the hull behind
		for k24 in 40:
			s24.global_position = at24
			var shot24: Vector3 = s24.global_transform * s24.cell_pos(s24.shield_mods[0]) + face24 * (s24.shield_reach(0) + 5.0 + k24 * 0.03)
			var met := false
			var seen24 = null
			for t24 in 30:
				s24.global_position += s24.velocity / 60.0
				var next24: Vector3 = shot24 - face24 * 45.0 / 60.0
				met = met or shields_met(s24, shot24, next24, Defs.WEAPONS.rocket, 1.0 / 60.0).any(func(b): return b.arc == 0)
				if seen24 == null:
					seen24 = visual_stop(0, -1, shot24, next24, Defs.WEAPONS.rocket, 1.0 / 60.0)
					if seen24 != null and (seen24 - s24.global_transform * s24.cell_pos(s24.shield_mods[0])).dot(face24) < s24.shield_reach(0) - 0.1:
						drawn_in += 1
				shot24 = next24
			slipped += 0 if met else 1
		s24.global_position = at24
		s24.velocity = v24
		s24.shield_arc_hp[0] = was24
		if slipped > 0:
			fails.append("%d of 40 shots slip past the shield of a ship that flies towards them" % slipped)
		if drawn_in > 0:
			fails.append("%d of 40 shots are drawn past the shield that stops them" % drawn_in)
		break
	# Guard (clarity, 2026-12-23): what an effect weapon did stands beside the
	# ship, never on it, one row each, the same words once.
	var hb := Rect2(600, 300, 80, 80)
	for hcase in 4:
		var hw_taken := func(q: Rect2) -> bool: return hcase > 0 and q.position.x > 680.0 or hcase > 1 and q.end.x < 600.0 or hcase > 2 and q.position.y > 380.0
		if HitWords.place(hb, Vector2(140, 44), Vector2(1280, 720), hw_taken).intersects(hb):
			fails.append("hit words: on the ship they are about (case %d)" % hcase)
	if HitWords.place(hb, Vector2(140, 44), Vector2(1280, 720), func(_q: Rect2) -> bool: return false, false).end.x > 600.0:
		fails.append("hit words: shots from the right, so the plate goes left")
	var hr: Array = HitWords.put(HitWords.put([], "EMP · SYSTEMS OFF\nCREW STUNNED", Color.WHITE, 10.0), "CREW STUNNED", Color.WHITE, 10.5)
	if hr.size() != 2 or HitWords.put(hr, "FIRE", Color.WHITE, 13.0).size() != 1:
		fails.append("hit words: the same words once, old rows gone")
	# Guard (HUD thread, 2026-12-23): a lost O2 generator or jump drive says what
	# it means, once no other one works; parts of a row read "1 of 2 BROKEN".
	for id23 in ships:
		var s23: Node = ships[id23]
		for fam23 in ["o2", "jump"]:
			var own23: Array = range(s23.types.size()).filter(func(q): return Defs.family(s23.types[q]) == fam23 and not s23.ghost[q])
			if own23.is_empty():
				continue
			var hp23: Array = own23.map(func(q): return s23.hp[q])
			for q in own23:
				s23.hp[q] = 1.0
			if pcs16.loss_state(s23, fam23) != "":
				fails.append("loss lines: %s works and reads %s" % [fam23, pcs16.loss_state(s23, fam23)])
			for q in own23:
				s23.hp[q] = 0.0
			if pcs16.loss_state(s23, fam23) != "BROKEN":
				fails.append("loss lines: broken %s reads '%s'" % [fam23, pcs16.loss_state(s23, fam23)])
			for q in own23.size():
				s23.hp[own23[q]] = hp23[q]
	if pcs16.loss_words("o2", "LOST") != "O2 GENERATOR LOST: air runs out, suit up or rebuild" or pcs16.loss_words("jump", "LOST") != "JUMP DRIVE LOST: you cannot jump" or not pc15.contains("\t_loss_alerts(sh)"):
		fails.append("loss lines: vision's words, called every frame")
	var sbs23 := load("res://scripts/clarity/ship_bar.gd")
	if sbs23.off_row("OFF", 1, 8, 3, "EMP") != "1 of 8 OFF 3 s" or sbs23.off_row("OFF", 2, 2, 3, "EMP") != "OFF 3 s · EMP" or FileAccess.get_file_as_string("res://scripts/clarity/ship_bar.gd").contains("%d/%d"):
		fails.append("ship bar: 1 of 8 OFF 3 s, never 1/8")
	if sbs23.ward_words([1, 1, 0, 1.0]) != "READY: stops a fire or breach bomb" or sbs23.ward_words([0, 1, 8, 0.3]) != "BACK IN 8 s":
		fails.append("ship bar: the ward's words")
	# Guard (QA R19): a short line after a long one still stands where it was put.
	var il19 := Label.new()
	il19.add_theme_font_size_override("font_size", 26)
	il19.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	il19.custom_minimum_size = Vector2(700, 0)
	add_child(il19)
	var middle19 := []
	for tx in ["INCOMING  6 Slow roof laser   0.3 s", "INCOMING  2 Cheap cannon  4 Slow roof laser  3 Missile rack M  2 Cheap rockets  1 Shrapnel M   0.3 s", "INCOMING  6 Slow roof laser   0.3 s"]:
		il19.text = tx
		var w19: float = il19.get_theme_font("font").get_string_size(tx, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		pcs16.incoming_put(il19, Vector2(437.0, 150.0), w19)
		middle19.append(il19.position.x + il19.size.x / 2.0 - w19 / 2.0)
		il19.size.x = maxf(il19.size.x, il19.get_combined_minimum_size().x)
	il19.queue_free()
	for m19: float in middle19:
		if absf(m19 - 437.0) > 1.0:
			fails.append("INCOMING line: after a long line the next one stands off its place (%s, should be 437)" % str(middle19))
			break
	# Guard (art, 2026-12-23): a dying ship's far plating (Low and Medium) goes
	# with its hull, or an unharmed ship stands in the middle of its own fire.
	var dying: Node = ships[spawn_design(1, "Ranger", Vector3(0, 0, -9000.0), 0.0)]
	dying._far_hull.visible = true
	dying._destroy_part(dying.types.find("hull"))
	ArtFx.hide_hull(dying)   # ship_death itself does nothing headless
	for d19 in dying.types.size():
		dying._paint(d19)
	if dying._meshes.any(func(n19): return n19.visible) or dying.get_meta("hole_edge").visible:
		fails.append("ship death: plates or torn edges stay standing in the explosion")
	if dying._far_hull.visible:
		fails.append("ship death: the far plating stays standing in the explosion")
	ships.erase(dying.ship_id)
	dying.queue_free()
	# Guard (clarity, 2026-12-23): world labels keep off the INCOMING place for
	# the whole fight, also between volleys, and get it back after.
	var ik: Rect2 = pcs16.incoming_keep(true, Rect2(), Rect2(), 1280.0)
	var ik2: Rect2 = pcs16.incoming_keep(true, ik, Rect2(340, 148, 600, 40), 1280.0)
	if ik.size.x < 400.0 or pcs16.incoming_keep(true, ik2, Rect2(), 1280.0) != ik2 or not ik2.encloses(Rect2(340, 148, 600, 40)) \
			or pcs16.incoming_keep(false, ik2, Rect2(), 1280.0) != Rect2() or not FileAccess.get_file_as_string("res://scripts/galaxy/galaxy.gd").contains("Clarity.incoming_keep.grow"):
		fails.append("world labels: they must keep off INCOMING's place for the whole fight")
	# Guard (clarity, 2026-12-23): nothing is named through a star or a world.
	var gx23 = load("res://scripts/galaxy/galaxy.gd")
	var so23: Array = [[Vector3(0, 0, -1000), 200.0]]
	if not gx23.hidden_behind(Vector3.ZERO, Vector3(0, 0, -3000), so23) or gx23.hidden_behind(Vector3.ZERO, Vector3(900, 0, -3000), so23) \
			or gx23.hidden_behind(Vector3.ZERO, Vector3(0, 0, -500), so23) or gx23.hidden_behind(Vector3.ZERO, Vector3(0, 0, -1000), so23):
		fails.append("world labels: a thing behind a star or world is hidden, one before or beside it is not")
	# Guard (HUD thread, 2026-12-23): crew deaths in vision's words, no guess.
	for k23 in ["air", "fire", "suit_air", "outside_hit", "blown_hit", "room_hit", "charge", "radiation", "pod_shot", "pod_rock", "pod_shield", "pod_missed", "shot:1"]:
		if not pcs16.crew_death(k23) or pcs16.crew_death_words(k23, "RED Dana") == "":
			fails.append("death screen: no words for the crew death '%s'" % k23)
	if pcs16.death_head(true, pcs16.crew_death_words("shot:1", "RED Dana")) != "YOU DIED: shot by RED Dana" \
			or pcs16.death_head(true, pcs16.crew_death_words("air")) != "YOU DIED: ran out of air" \
			or pcs16.crew_death("") or pcs16.crew_death("Laser S from Dart") or not pc15.contains("if record != \"\" else \"\""):
		fails.append("death screen: a crew death reads YOU DIED: <cause>, or only YOU DIED with none on record")
	if pcs16.notice_below(130.0, 300.0, 600.0, 52.0, Rect2(300, 130, 680, 80)) < 210.0 or pcs16.notice_below(40.0, 300.0, 600.0, 52.0, Rect2()) != 40.0 \
			or not pc15.contains("Net.quiet_rect())\n"):
		fails.append("notice: below HOST NOT RESPONDING, never on it")
	# Guard (HUD thread, QA r18b): empty guns never read as a full bar.
	var os18 = null
	for sid in ships:
		if ships[sid].alive and range(ships[sid].types.size()).any(func(g): return ships[sid].hp[g] > 0.0 and ships[sid].seat_of[g] != "" and Defs.MODULES[ships[sid].types[g]].has("weapon") and Supply.shots_left(ships[sid], g).y > 0):
			os18 = ships[sid]
			break
	if os18 == null:
		fails.append("crew volleys guard: no ship with a gun that needs a store to test on")
	else:
		var keep18: PackedFloat32Array = PackedFloat32Array(os18.store)
		var tested18 := 0
		for k18 in os18.store.size():
			os18.store[k18] = os18.store_max[k18]   # full, whatever the tests before spent
		for q18 in os18.seats():
			var needs18 := false
			for g18 in os18.types.size():
				if ControlLinks.gun_seat(os18, g18, os18.control_guns) == q18 and Defs.MODULES[os18.types[g18]].has("weapon") and Supply.shots_left(os18, g18).y > 0:
					needs18 = true
			if not needs18 or vbs16.seat_out(os18, q18) != "":
				continue
			tested18 += 1
			for k18 in os18.store.size():
				os18.store[k18] = 0.0
			if not vbs16.seat_out(os18, q18) in ["NO BATTERY", "NO SHELLS", "NO MISSILES"]:
				fails.append("crew volleys: seat %s with empty stores must say so, not show a full bar" % q18)
			for k18 in os18.store.size():
				os18.store[k18] = os18.store_max[k18]
		for k18 in os18.store.size():
			os18.store[k18] = keep18[k18]
		if tested18 == 0 or not FileAccess.get_file_as_string("res://scripts/clarity/volley_bar.gd").contains("seat_full_charge(st) if out == \"\" else 0.0"):
			fails.append("crew volleys: the strip must read seat_out (seats tested: %d)" % tested18)
		# A bot's failed tractor try tells nobody; a person at the seat is told.
		var seat18 := "guard_seat"
		if not ShipSystems._label_to_seat(self, os18, seat18, "GUARD").is_empty():
			fails.append("tractor notice: an empty or bot seat must tell nobody")
		var me18 := multiplayer.get_unique_id()
		if crew.has(me18):
			var was18 := [crew[me18].get("ship", 0), crew[me18].get("seat", "")]
			crew[me18]["ship"] = os18.ship_id
			crew[me18]["seat"] = seat18
			if ShipSystems._label_to_seat(self, os18, seat18, "GUARD") != [me18]:
				fails.append("tractor notice: the person at the tractor must be told")
			crew[me18]["ship"] = was18[0]
			crew[me18]["seat"] = was18[1]
	var sys18: String = FileAccess.get_file_as_string("res://scripts/combat/systems.gd")
	if sys18.contains("_label_to_crew(arena, s, \"TRACTOR: nothing"):
		fails.append("tractor notice: a failed try goes to its own seat, not to the whole crew")
	var sv18: String = FileAccess.get_file_as_string("res://scripts/clarity/split_view.gd")
	if not sv18.contains("_mark_label(font, p, r + (thick + 2.0 if is_t else 0.0), \"\", Color.WHITE, 15, true, true, _at_you() + controller._fx.fire_more())"):
		fails.append("FIRING AT YOU: placed clear of the TARGET name")
	# Two attackers left and right of the aiming circle, and one inside it: the
	# warning stands beside the circle whenever a place there is on offer.
	var SV = load("res://scripts/clarity/split_view.gd")
	var ring18 := Rect2(586, 303, 108, 108)
	for px in [573.0, 640.0, 707.0]:
		var wide := 110.0
		var first: Vector2 = SV.clear_of_ring_first([Vector2(px - 14, 337), Vector2(px - 14, 404), Vector2(px + 22, 363), Vector2(px - 22 - wide, 363)] + SV.beside_ring(Vector2(px, 357), wide, 15, ring18), wide, 15, ring18)[0]
		var pl := Rect2(first + Vector2(-4, -16), Vector2(wide + 8, 22))
		if Vector2(640, 357).distance_to(Vector2(640, 357).clamp(pl.position, pl.end)) <= 54.0:
			fails.append("FIRING AT YOU lies on the aiming circle (attacker at x %d)" % px)
	# Four teams in one place, as filmed on 28 Dec: the name of the ship at the
	# circle's left edge went to its right side, onto the next ship's bracket.
	var at_edge := Rect2(566, 220, 44, 44)
	var near18 := [Rect2(460, 197, 50, 50), at_edge, Rect2(730, 217, 42, 42)]
	var p18 := at_edge.get_center()
	var spots18: Array = SV.beside_ring(p18, 152.0, 14, Rect2(586, 231, 108, 108)) + [p18 + Vector2(-22, -28), p18 + Vector2(-22, 54), p18 + Vector2(130, 54), p18 + Vector2(-182, 6)]
	var got18: Vector2 = SV.clear_of_ring_first(spots18, 152.0, 14, Rect2(586, 231, 108, 108), near18, at_edge, near18)[0]
	var plate18 := Rect2(got18 + Vector2(-4, -15), Vector2(160, 21))
	if SV.at_another(at_edge, plate18, near18) or SV.across_ring(at_edge, plate18, Rect2(586, 231, 108, 108)):
		fails.append("four ships at the aiming circle: a name stands at another ship (%s)" % plate18)
	if not SV.at_another(at_edge, Rect2(706, 260, 154, 21), near18) or not SV.across_ring(at_edge, Rect2(706, 260, 154, 21), Rect2(586, 231, 108, 108)):
		fails.append("four ships at the aiming circle: the place as filmed is not known as wrong")
	if SV.side_word(Vector3(1, 2, 9)) != "behind" or SV.side_word(Vector3(-9, 2, 1)) != "left" or SV.side_word(Vector3(9, 2, -20)) != "right" or SV.side_word(Vector3(1, 5, -3)) != "above" \
			or SV.side_line([["Ranger", "left"]], false) != "FIRING AT YOU, out of view: Ranger left" \
			or SV.side_line([["Dart", "behind"], ["Ranger", ""], ["Dart", "behind"]], true) != "ALSO FIRING AT YOU, out of view: 2x Dart behind, Ranger":
		fails.append("side line of attackers out of view: words")
	for d18: Array in [["Ranger 1 · 138 m", "138 m"], ["4 SHIPS, 1 frigate · nearest 1,664 m", "nearest 1,664 m"], ["YOUR OUTPOST  2.0 km", "2.0 km"], ["Dart 2 · 90 m · CLOAKING", "90 m"], ["Dart 2", ""]]:
		var found18: Array = Clarity._metres_re.search_all(d18[0])
		if (found18[-1].get_string() if not found18.is_empty() else "") != d18[1]:
			fails.append("name_dist: '%s' has no white '%s'" % d18)
	if not sv18.contains("_label(font, at + Vector2(FIRE_ROOM, 0), words, Color.WHITE, size)"):
		fails.append("FIRING AT YOU: the words do not stand in full white")
	if not sv18.contains("Clarity.add_block(Rect2(global_position + plate.position"):
		fails.append("ALSO FIRING AT YOU: on a plate that other labels step off")
	# The store plate names its coin while Tab is held, inside the plate.
	var eh23 = load("res://scripts/economy/econ_hud.gd")
	if eh23.scrip_text(8600.0, true) != "8,600 Scrip" or eh23.scrip_text(8600.0, false) != "8,600" \
			or 12.0 + 352.0 + ThemeDB.fallback_font.get_string_size(eh23.scrip_text(999999.0, true), HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x > eh23.STORE_W - 8.0:
		fails.append("store plate: Scrip by name on Tab, inside the plate")
	# The money row: the parts add up, names while they fit, never past the plate.
	var f23: Font = ThemeDB.fallback_font
	for c23 in [[110.0, ["Mara"], "+145 a minute:  +110 team, +35 Mara at home"], [110.0, ["Mara", "Kim"], "+180 a minute:  +110 team, +70 Mara and Kim at home"],
			[110.0, ["A", "B", "C"], "+215 a minute:  +110 team, +105 for 3 at home"], [110.0, [], "+110 a minute"], [0.0, ["Mara"], "+0 a minute:  your base has no working dock"]]:
		if eh23.income_words(c23[0], c23[1], 35.0, 400.0, f23)[0] != c23[2]:
			fails.append("store plate, money row: %s, not %s" % [c23[2], eh23.income_words(c23[0], c23[1], 35.0, 400.0, f23)[0]])
	if eh23.waiting_words({"owed": {0: 662.0}}, 0) != "" or eh23.waiting_words({"owed": {0: 662.0}, "lost_income": {0: ""}}, 0) == "":
		fails.append("store plate: start money that waits belongs to the yard, lost income on the plate")
	if eh23.notice_col("HOME: you earn 35 Scrip") == eh23.WARN or eh23.notice_col("NOT ENOUGH") != eh23.WARN:
		fails.append("good news from home shares the warning's yellow")
	var pc23 = load("res://scripts/combat/player_controller.gd")
	for id23 in ships:
		if pc23.helm_row(ships[id23]).contains("fly") == bool(ships[id23].design.get("base", false)):
			fails.append("pilot seat row: %s" % pc23.helm_row(ships[id23]))
	if not FileAccess.get_file_as_string("res://scripts/clarity/ship_bar.gd").contains("\"AT BASE\""):
		fails.append("crew chip: AT BASE when the room is unknown")
	for n23 in [["Bartholomew W"], ["Bartholomew", "Maximilianna"], ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J"]]:
		var at23: float = 12.0 + 18.0 + f23.get_string_size("999999 Scrip", HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 14.0
		for r23 in [110.0, 0.0]:
			var t23: String = eh23.income_words(r23, n23, 35.0, eh23.STORE_W - 10.0 - at23, f23)[0]
			if at23 + f23.get_string_size(t23, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > eh23.STORE_W - 9.0:
				fails.append("store plate, money row past the plate: %s" % t23)
	# Guards (HUD thread, audit 23 Dec): the 15 faults of the audit sheet, at
	# the four sizes it was shot at.
	_guard_hud_audit(fails)
	var ph19s = load("res://scripts/combat/pilot_hud.gd")
	# Guard (HUD thread, QA r18): the greyed boost reasons stay on one line.
	for why18 in ["not while a jump charges", "not while cruising", "not while docked"]:
		var nb18: String = ph19s.no_boost_words(why18)
		if nb18.length() >= ph19s.ROW_ONE_LINE or nb18.contains("not while") or not nb18.begins_with("no boost while "):
			fails.append("travel row: the greyed boost reason must fit one line (%s)" % nb18)
	if ph19s.no_boost_words("not while a jump charges") != "no boost while jump charges":
		fails.append("travel row: vision's words are 'no boost while jump charges'")
	# The hazard plate keeps off the target window and the target's name (QA
	# round 19), in every window size, and comes back to the middle.
	var bw19 := preload("res://scripts/clarity/body_warn.gd")
	for vs19: Vector2 in [Vector2(1280, 720), Vector2(1366, 768), Vector2(1920, 1080)]:
		var none19 := func(_r): return false
		var card19 := Rect2(vs19.x * 0.63, 12.0, vs19.x * 0.36, vs19.y * 0.46)
		var name19 := Rect2(vs19.x * 0.27, vs19.y * 0.34, 322.0, 27.0)
		var at19: Rect2 = bw19.fog_spot(Vector2(478, 29), vs19, [card19, name19], Rect2(), none19)
		if at19.intersects(card19) or at19.intersects(name19) or at19.position.x < 0.0:
			fails.append("hazard plate at %s lies on the target window or its name (%s)" % [at19, vs19])
		if absf(bw19.fog_spot(Vector2(478, 29), vs19, [], at19, none19).get_center().x - vs19.x / 2.0) > 1.0:
			fails.append("hazard plate stays aside with the middle free")
	if ph19s.FLY_ROW.map(func(e): return e[0]) != ph19s.LOCK_ROW.map(func(e): return e[0]):
		fails.append("pilot keys: free and locked rows must hold the same keys in the same order")
	_crew_test_capture(fails)
	_crew_test_outside(fails)
	_crew_test_skill(fails)
	_crew_test_seats(fails)
	_crew_test_hired(fails)
	_crew_test_boarder(fails)
	_crew_test_party(fails)
	_crew_test_lost_room(fails)
	_crew_test_hold(fails)
	_crew_test_lost_floor(fails)
	_crew_test_races(fails)
	_crew_test_breath(fails)
	_crew_test_station(fails)
	_crew_test_bay_hands(fails)
	_crew_test_gives_up(fails)
	var shelf: Array = BayDrones.SHELVED
	BayDrones.SHELVED = []
	_crew_test_drones(fails)
	BayDrones.SHELVED = shelf
	_crew_test_wrecks(fails)
	if fails.is_empty():
		print("CREW TEST PASS")
		get_tree().quit(0)
	else:
		print("CREW TEST FAIL: ", fails)
		get_tree().quit(1)


## Dev aid: saves screenshots of a running game so changes can be looked at
## without a person at the screen. --shot=prefix  (writes prefix_1.png ...)
## Dev (lift 3): the ship's first hatch. PEER >= 0: that crew member just came
## through it (airlock cycle); -1: it stands open to space.
func _dev_hatch(sh: Node, peer: int) -> void:
	for kh: Vector4i in Interior.door_edges(sh):
		if Interior.is_hatch(kh) and Interior.walkable(sh, Vector3i(kh.x, kh.y, kh.z)):
			if peer >= 0:
				crew[peer]["hatch_at"] = [sh.ship_id, kh, _time]
			else:
				var dd: Dictionary = sh.doors.duplicate()
				dd[kh] = Interior.DOOR_OPEN
				sh.doors = dd
			return


func _take_screenshots(prefix: String) -> void:
	var shot_died := ""
	for sa in OS.get_cmdline_user_args():
		if sa.begins_with("--shot-died="):
			shot_died = sa.trim_prefix("--shot-died=")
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
		if a.begins_with("--bright-sky"):
			# Worst-case backdrop for label stills (clarity): a flat bright
			# sky like a star disc or glowing nebula filling the view.
			var bright := Color(a.trim_prefix("--bright-sky=")) if "=" in a else Color("ffc0cb")
			for we in find_children("*", "WorldEnvironment", true, false):
				if we.environment:
					we.environment.background_mode = Environment.BG_COLOR
					we.environment.background_color = bright
					we.environment.background_energy_multiplier = 1.0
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
		for oa in OS.get_cmdline_user_args():
			if oa == "--shot-stun-foot" and crew[multiplayer.get_unique_id()].seat == "":   # everybody aboard, once you stand
				for sp in crew:
					if int(crew[sp].get("ship", 0)) == int(crew[multiplayer.get_unique_id()].ship):
						stun_person(sp, 4.0)
			# --shot-off=target|own|both[:ion|emp|stunner]: a hit of that
			# kind on every shot, 1.2 s before the picture.
			if oa.begins_with("--shot-off="):
				var ow := oa.trim_prefix("--shot-off=").split(":")
				var om = ships.get(int(crew.get(multiplayer.get_unique_id(), {}).get("ship", 0)))
				if om == null:
					continue
				var ot = ships.get(om.target_id)
				if ot == null:
					om.target_id = _nearest_enemy(om.team, om.global_position)
					ot = ships.get(om.target_id)
				for ov in ([ot] if ow[0] == "target" else ([om] if ow[0] == "own" else [ot, om])):
					if ov == null:
						continue
					var wk: String = ow[1] if ow.size() > 1 else "emp"
					var op := {"weapon": wk, "team": 1 - int(ov.team), "owner": -1, "seat": "gun1"}
					var at0 := -1
					for ok in ov.types.size():
						if ov.hp[ok] > 0.0 and (Defs.MODULES[ov.types[ok]].has("weapon") if ov == ot else ov.types[ok] in Defs.BRAINS):
							at0 = ok
							break
					if ov == om:
						for ok in ov.types.size():
							if ov.hp[ok] > 0.0 and ov.seat_of[ok] == str(crew[multiplayer.get_unique_id()].seat) and ov.seat_of[ok] != "":
								at0 = ok   # your own station
					if at0 >= 0 and ow.size() > 2:
						# ":real" = a real shot of the other ship, 25 m out, through
						# a shield that is down.
						var by = ot if ov == om else om
						ov.shield_arc_hp.fill(0.0)
						ov._arc_delay.fill(2.0)
						var goal: Vector3 = ov.global_transform * ov.cell_pos(at0)
						var from: Vector3 = goal + ((by.global_position - goal).normalized() + ov.global_basis.y * 1.5).normalized() * 25.0
						fire(by, wk, from, (goal - from).normalized() * float(Defs.WEAPONS[wk].speed) + ov.velocity, "gun1")
					elif at0 >= 0:
						ShipSystems.on_hull_hit(self, op, ov, at0)
				await get_tree().create_timer(2.0 if ow.size() > 2 else 1.2).timeout
		if "--hits" in OS.get_cmdline_user_args() and i >= 4 and i <= 6:
			# Dev (rooms-alive): three hits in a row on your ship (flash check).
			var mh := multiplayer.get_unique_id()
			var hid = crew[mh].get("ship", 0) if crew.has(mh) else 0
			if not ships.has(hid) and not ships.is_empty():
				hid = _sorted_ship_ids()[0]   # on foot before the crew entry names a ship
			if ships.has(hid):
				var hs: Node = ships[hid]
				var hk: int = (i * 7) % hs.types.size()
				for a12 in OS.get_cmdline_user_args():
					if a12.begins_with("--stand-room="):
						for k12 in hs.types.size():
							if Defs.family(hs.types[k12]) == a12.trim_prefix("--stand-room="):
								hk = k12
								break
				hs.hit_time[hk] = Time.get_ticks_msec() / 1000.0
				# --hits-damage: the hits really hurt (lasting scars appear fresh).
				if "--hits-damage" in OS.get_cmdline_user_args() and i <= 5:
					hs.set_module_hp(hk, maxf(0.0, hs.hp[hk] - hs.max_hp[hk] * 0.45))
				# --hits-repair: the third beat repairs it fully (scars must clear).
				if "--hits-repair" in OS.get_cmdline_user_args() and i == 6:
					hs.set_module_hp(hk, hs.max_hp[hk])
		# Dev (fire spread warning): --fire-doors-open opens every door next to a
		# fire from shot 1; --fire-doors-shut=N shuts them again at shot N.
		for a15 in OS.get_cmdline_user_args():
			var fd_open := a15 == "--fire-doors-open" and i == 1
			var fd_shut := a15.begins_with("--fire-doors-shut=") and i == int(a15.get_slice("=", 1))
			if not (fd_open or fd_shut):
				continue
			for id15 in ships:
				var s15: Node = ships[id15]
				var dd15: Dictionary = s15.doors.duplicate()
				for t15: Vector3i in s15.fires.keys():
					for d15: Vector3i in Interior.FLAT:
						var k15: Vector4i = Interior.door_key(t15, t15 + d15)
						if s15.door_set.has(k15):
							dd15[k15] = Interior.DOOR_OPEN if fd_open else Interior.DOOR_CLOSED
				s15.doors = dd15
		if "--shot-plates-under" in OS.get_cmdline_user_args():
			# QA r16 repro (clarity): two enemies parked where the view puts
			# them right under the weapon bar, side by side.
			var cam16: Camera3D = controller._split._cams[0] if controller and controller._split_on() else get_viewport().get_camera_3d()
			var me16 := multiplayer.get_unique_id()
			if cam16 and crew.has(me16) and ships.has(crew[me16].ship):
				var own16: Node3D = ships[crew[me16].ship]
				var depth16: float = cam16.global_position.distance_to(own16.global_position) + 90.0
				var k16 := 0
				for id16 in ships:
					var e16 = ships[id16]
					if e16.team == own16.team or not e16.alive or k16 >= 2:
						continue
					var vs16 := get_viewport().get_visible_rect().size
					e16.global_position = cam16.project_position(Vector2(vs16.x * 0.42 + k16 * 46.0, vs16.y * 1.12), depth16)   # just below the screen
					e16.velocity = Vector3.ZERO
					e16.set_meta("shot_hold", e16.global_position)
					k16 += 1
		if i == count - 1 and "--label-guard" in OS.get_cmdline_user_args():
			# Windowed guard (QA r16, clarity): every name plate this frame is
			# whole, apart from the others and clear of every HUD panel; the
			# economy notice is a HUD block.
			var bad16 := ""
			var names16: Array = controller._split._names_placed if controller and controller._split else []
			for a16i in names16.size():
				var ra: Rect2 = names16[a16i]
				if Clarity.under_hud(ra):
					bad16 = "name plate %s under a HUD panel" % ra
				for b16i in range(a16i + 1, names16.size()):
					if ra.intersects(names16[b16i]):
						bad16 = "name plates %s and %s overlap" % [ra, names16[b16i]]
			if "--shot-plates-under" in OS.get_cmdline_user_args() and names16.size() < 3:
				bad16 = "an attacker was left unnamed (%d plates/arrows)" % names16.size()
			if "--shot-notice" in OS.get_cmdline_user_args() and economy and economy.view and economy.view.hud:
				var nr: Array = economy.view.hud._notice_rects
				if nr.is_empty() or not Clarity.under_hud(nr[0]):
					bad16 = "the yard notice is not a HUD block"
			print("LABEL GUARD %s" % ("PASS" if bad16 == "" else "FAIL: " + bad16))
		if i == 1 and "--shot-ship-dies" in OS.get_cmdline_user_args():
			# Death view test (vision r12): your own ship is destroyed (its
			# reactor goes), so the view holds on the breakup first.
			var me2 := multiplayer.get_unique_id()
			if crew.has(me2) and ships.has(crew[me2].ship):
				var os2 = ships[crew[me2].ship]
				if controller and controller._fx:
					controller._fx.last_shooter = _nearest_enemy(crew[me2].team, os2.global_position)
				for k2 in os2.types.size():
					if Defs.family(os2.types[k2]) == "reactor":
						os2.damage_module(k2, os2.max_hp[k2] * 5.0, 0.0, self)

		# Dev (power coming back): --power-back-at=N switches every room the
		# dev --room-state=FAM:off turned off back on at shot N.
		for a16 in OS.get_cmdline_user_args():
			if a16.begins_with("--power-back-at=") and i == int(a16.get_slice("=", 1)):
				for id16 in ships:
					var in16 = ships[id16].get("interior")
					if in16 != null and is_instance_valid(in16):
						in16.dev_off.clear()
		# Dev (lift 3): --hatch-cycle-at=N = you come in through the first
		# hatch at shot N (the real crew path); --hatch-open[=N] = it stands
		# open to space from shot N on (bare --hatch-open: at once, above).
		for a14 in OS.get_cmdline_user_args():
			if not (a14.begins_with("--hatch-cycle-at=") or a14.begins_with("--hatch-open=")):
				continue
			var me14 := multiplayer.get_unique_id()
			var id14 = crew[me14].get("ship", 0) if crew.has(me14) else 0
			if not ships.has(id14) and not ships.is_empty():
				id14 = _sorted_ship_ids()[0]   # on foot before the crew entry names a ship
			if not ships.has(id14) or not crew.has(me14):
				continue
			var sh14: Node = ships[id14]
			if a14.begins_with("--hatch-cycle-at=") and i == int(a14.get_slice("=", 1)):
				_dev_hatch(sh14, me14)
			if a14.begins_with("--hatch-open=") and i == int(a14.get_slice("=", 1)):
				_dev_hatch(sh14, -1)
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
				if controller and not "--shot-no-fire" in OS.get_cmdline_user_args():
					controller._autofire[crew[me].seat] = true
				if controller and "--shot-lock" in OS.get_cmdline_user_args():
					controller._lock_on = true   # dev still: the pilot's lock key row
				# --shot-backdrop=star|nebula: a bright wall far behind your
				# target (do white marks hold against a bright sky?).
				for bd in OS.get_cmdline_user_args():
					if bd.begins_with("--shot-backdrop="):
						var bme = ships[crew[me].ship]
						var bt = ships.get(bme.target_id)
						if bt != null:
							var wall := MeshInstance3D.new()
							var qm := SphereMesh.new()
							qm.radius = 900.0
							qm.height = 1800.0
							wall.mesh = qm
							var wm := StandardMaterial3D.new()
							wm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
							wm.albedo_color = Color("ffc46a") if bd.ends_with("star") else Color("ff9aa6")
							wall.material_override = wm
							add_child(wall)
							var away: Vector3 = (bt.global_position - bme.global_position).normalized()
							wall.global_position = bt.global_position + away * 1500.0
				# --shot-loading-in: every other ship reads as still loading in.
				if "--shot-loading-in" in OS.get_cmdline_user_args():
					for lid in ships:
						if lid != crew[me].ship:
							ships[lid].loading_in = true
				# --shot-aim-yaw=DEG: turn your aim away (target off screen).
				for ay in OS.get_cmdline_user_args():
					if ay.begins_with("--shot-aim-yaw=") and controller:
						controller._aim_yaw += deg_to_rad(float(ay.trim_prefix("--shot-aim-yaw=")))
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
				# --shot-lost=FAMILY: every part of that family on your ship is
				# lost (a hole); --shot-empty=FAMILY: their stores are empty
				# (HUD stills of the LOST and NO MISSILES words).
				for larg in OS.get_cmdline_user_args():
					if larg.begins_with("--shot-lost=") or larg.begins_with("--shot-empty="):
						var lme = ships[crew[me].ship]
						for k in lme.types.size():
							if Defs.family(lme.types[k]) != larg.get_slice("=", 1):
								continue
							if larg.begins_with("--shot-empty="):
								if k < lme.store.size():
									lme.store[k] = 0.0
							else:
								lme.set_module_hp(k, 0.0)
								lme.ghost[k] = 1
								lme._mark_lost(k)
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
				elif "--shot-dead=hazard" in OS.get_cmdline_user_args():
					# Dev still: our ship dies to a hazard, cause on record.
					var hs = ships[crew[me].ship]
					hs.set_meta("last_harm", "was sandblasted by dust at 412 m/s")
					for hi in hs.hp.size():
						hs.hp[hi] = 0.0
					hs._check_destroyed(self)
				elif shot_died != "":
					_kill(me, shot_died)   # dev still: --shot-died=KEY (crew death causes)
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
					if "--shot-carry" in OS.get_cmdline_user_args():
						# Dev (art carry frame): two teammates on foot beside you,
						# one empty-handed, one carrying 3 batteries on the frame.
						get_tree().create_timer(8.0).timeout.connect(func():
							var mp: Array = avatar_pos.get(me, [sh.ship_id, Vector3.ZERO, 0.0])
							for k in 2:
								var fake := 9101 + k
								Net.players[fake] = ["Ana", "Ben"][k]
								crew[fake] = {"team": crew[me].team, "ship": 0, "seat": "", "walk": sh.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 3 * k, "item": {}}
								var off: Vector3 = [Vector3(0.0, 0, 1.1), Vector3(1.3, 0, 0.3)][k]
								_put_on_foot(fake, sh.ship_id, Interior.open_spot(sh, Interior.tile_of(mp[1] + off), mp[1] + off))
								avatar_pos[fake][2] = 0.7 - 1.4 * k   # three-quarter back to the camera: the frame shows
							_sync_crew.rpc(crew))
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
					if not "--calm" in OS.get_cmdline_user_args():
						sh.fires = {Interior.nearest_walkable(sh, st + Vector3i(1, 0, 1)): 1.0}
						sh.breaches = {Interior.nearest_walkable(sh, st + Vector3i(-1, 0, 1)): 0.3}
						if _dev_work in ["breach", "fire"] and controller:
							# Dev (review): one breach in the pilot room, you beside it
							# in the same room, facing it, really holding R (no fire,
							# so the prompt can only name the breach).
							sh.fires = {}
							var done14 := false
							for b14 in [st + Vector3i(0, 0, 1), st + Vector3i(-1, 0, 1), st + Vector3i(1, 0, 1), st + Vector3i(0, 0, 2), st + Vector3i(-1, 0, 0), st + Vector3i(1, 0, 0)]:
								if done14 or not Interior.walkable(sh, b14):
									continue
								for d14 in Interior.FLAT:
									var n14: Vector3i = b14 + d14
									if n14 == st or not Interior.walkable(sh, n14) or not Interior.edge_open(sh, n14, b14):
										continue
									if _dev_work == "fire":
										sh.breaches = {}
										sh.fires = {b14: 1.0}
									else:
										sh.breaches = {b14: 0.15}
									var to14 := Interior.tile_center(b14) - Interior.tile_center(n14)
									var at14 := Interior.tile_center(n14) + to14 * 0.4   # at the hole's edge, in reach
									get_tree().create_timer(1.0).timeout.connect(func():
										_put_on_foot(me, sh.ship_id, at14)
										controller.teleport(at14)
										controller._face_yaw = atan2(-to14.x, -to14.z)
										controller.bot_keys[Keybinds.key("fix")] = true)   # really hold R
									done14 = true
									break
					for a10 in OS.get_cmdline_user_args():
						if a10.begins_with("--stand-room="):
							# Dev (room look rounds): stand in the first room of that
							# family, at its walkable spot nearest the middle.
							var fam10 := a10.trim_prefix("--stand-room=")
							get_tree().create_timer(7.0).timeout.connect(func():
								for i10 in sh.types.size():
									if Defs.family(sh.types[i10]) == fam10 or sh.types[i10] == fam10:
										# The part's middle cell, so the room is framed whole.
										var cs10: Array = sh.cells_of(i10)
										var mid10 := Vector3.ZERO
										for c10: Vector3i in cs10:
											mid10 += Vector3(c10)
										mid10 /= maxf(1.0, cs10.size())
										for a11 in OS.get_cmdline_user_args():
											if a11.begins_with("--stand-off="):
												var o11 := a11.trim_prefix("--stand-off=").split(",")
												mid10 += Vector3(float(o11[0]), 0, float(o11[1]))
										var t10 := Interior.nearest_walkable(sh, Vector3i(roundi(mid10.x), roundi(mid10.y), roundi(mid10.z)))
										var at10: Vector3 = Interior.open_spot(sh, t10, Interior.tile_center(t10))
										# --stand-window: in the first room with a window, a
										# step back from it (rooms-alive viewports review).
										# --stand-shift=X,Z: metres off that spot (clips of a
										# seated crewmate, so you don't stand in front of them).
										# --stand-hatch: in front of the ship's first hatch (lift 3 review).
										if "--stand-hatch" in OS.get_cmdline_user_args():
											for kh: Vector4i in Interior.door_edges(sh):
												if Interior.is_hatch(kh) and Interior.walkable(sh, Vector3i(kh.x, kh.y, kh.z)):
													var dh := Vector3(Interior.hatch_dir(kh))
													# in the next room in, looking at the hatch: the floor gauge stays in view
													at10 = Interior.tile_center(Interior.nearest_walkable(sh, Vector3i(kh.x, kh.y, kh.z) - Vector3i(dh))) - Vector3(0, 0, 0)
													break
										if "--stand-window" in OS.get_cmdline_user_args():
											var wf10: Array = Interior.window_faces(sh)
											if not wf10.is_empty():
												var dn: Vector3i = HullSkin.DIRS[int(wf10[0][1])]
												at10 = Interior.tile_center(wf10[0][3]) - Vector3(dn.x, 0, dn.z) * 0.4
										for a13 in OS.get_cmdline_user_args():
											if a13.begins_with("--stand-shift="):
												var o13 := a13.trim_prefix("--stand-shift=").split(",")
												at10 += Vector3(float(o13[0]), 0, float(o13[1]))
										_put_on_foot(me, sh.ship_id, at10)
										if controller and controller.has_method("teleport"):
											controller.teleport(at10)
										_sync_crew.rpc(crew)
										break)
					# --shot-doom=FAMILY: break that part and wear it 3/4 of the way to
					# destruction (G: parts about to go must look it).
					for a6 in OS.get_cmdline_user_args():
						if a6.begins_with("--shot-doom="):
							for k6 in sh.types.size():
								if Defs.family(sh.types[k6]) == a6.trim_prefix("--shot-doom="):
									# --doom-hp=F: worn to F of max instead of broken
									# (lift 2 clip: the repair finishes on screen).
									var hp6 := 0.0
									for a14 in OS.get_cmdline_user_args():
										if a14.begins_with("--doom-hp="):
											hp6 = sh.max_hp[k6] * float(a14.trim_prefix("--doom-hp="))
									sh.set_module_hp(k6, hp6)
									if sh.ruin_shown.size() != sh.types.size():
										sh.ruin_shown.resize(sh.types.size())
									if hp6 <= 0.0:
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
										var mid6 := Vector3.ZERO
										for c6 in sh.cells_of(k6):
											mid6 += Interior.tile_center(Vector3i(c6))
										mid6 /= float(sh.cells_of(k6).size())
										var to6 := mid6 - at6
										controller._face_yaw = atan2(-to6.x, -to6.z)
										if _dev_work == "repair":
											controller.bot_keys[Keybinds.key("fix")] = true   # really hold R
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
										eva_start(me, Eva.hatch_outside(en9, k9), en9.velocity, en9)
										eva_enter_as(me)
										break
								break
					# --shot-eva: float outside the first hatch (going-outside shots).
					if "--shot-eva" in OS.get_cmdline_user_args():
						for k5 in sh.doors:
							if Interior.is_hatch(k5):
								# --shot-eva-far=M: that many metres out (way-home mark).
								var far := Vector3(0, 0.5, 0)
								for fa in OS.get_cmdline_user_args():
									if fa.begins_with("--shot-eva-far="):
										var ho: Vector3 = Eva.hatch_outside(sh, k5)
										far = (ho - sh.global_position).normalized() * float(fa.trim_prefix("--shot-eva-far="))
								eva_start(me, Eva.hatch_outside(sh, k5) + far, sh.velocity, sh)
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
						# --shot-fire-part=TYPE: a fire in that room (trouble on
						# another deck, for the arrows).
						if arg.begins_with("--shot-fire-part="):
							var fi: int = sh.types.find(arg.trim_prefix("--shot-fire-part="))
							var ft: Dictionary = Interior.tiles(sh)
							for tk in ft:
								if not ft[tk].is_empty() and ft[tk][0] == fi:
									sh.fires[tk] = 1.0
									break
						# --shot-hurt: the parts worn from whole to nearly gone, nose to stern (the ramp).
						if arg == "--shot-hurt":
							for k in sh.types.size():
								sh.set_module_hp(k, sh.max_hp[k] * lerpf(1.0, 0.08, float(k) / sh.types.size()))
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
						if arg.begins_with("--crew-playtest=") or arg.begins_with("--feed-walk="):
							var pt: Node = load("res://scripts/dev/%s.gd" % arg.get_slice("=", 0).trim_prefix("--").replace("-", "_")).new()
							pt.arena = self
							pt.seconds = float(arg.get_slice("=", 1))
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
						if arg == "--hatch-open":
							_dev_hatch(sh, -1)
						if arg.begins_with("--fight-damage=") and not sh.has_meta("dev_fight"):
							# Dev (scars roll-out): the ship after a real fight. "all0" =
							# every room broken (cost check), else a seed: rooms hurt at random.
							sh.set_meta("dev_fight", true)
							var fv := arg.trim_prefix("--fight-damage=")
							var rng := RandomNumberGenerator.new()
							rng.seed = 0 if fv == "all0" else int(fv)
							for k in sh.types.size():
								if Interior.is_structure(sh.types[k]):
									continue
								var fr: float = 0.0 if fv == "all0" else [1.0, 1.0, 0.6, 0.3, 0.0][rng.randi() % 5]
								if fr < 1.0:
									sh.set_module_hp(k, sh.max_hp[k] * fr)
						if arg.begins_with("--room-state=") and sh.interior:
							# Dev (rooms-alive): FAMILY:off|broken|damaged|ion|air|air0|fire|breach for state stills.
							var rv := arg.trim_prefix("--room-state=").split(":")
							var lay := Interior.tiles(sh)
							for k in sh.types.size():
								if Defs.family(sh.types[k]) != rv[0]:
									continue
								match rv[1]:
									"broken":
										sh.hp[k] = 0.0
									"damaged":
										sh.hp[k] = sh.max_hp[k] * 0.3
									"off":
										sh.interior.dev_off[k] = true
									"ion":
										# A real off state (ion hit): ship bar and room switch together.
										ShipSystems.ion(sh, k, 120.0)
									"fire":
										sh.fires[sh.cells[k]] = 1.0
									"fireall":
										# every tile of the room burns (roll-out sheet: all its doors)
										for t in lay:
											if k in (lay[t] as Array):
												sh.fires[t] = 1.0
									"breach":
										sh.breaches[sh.cells[k]] = 0.15
									"air", "air0":
										for t in lay:
											if k in (lay[t] as Array):
												sh.air[t] = 15.0 if rv[1] == "air" else 0.0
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
		print("SHOT %d draws %d prims %d objects %d" % [i + 1, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
	get_tree().quit(0)


@rpc("any_peer", "reliable")
func _peer_cover_off() -> void:
	var peer := multiplayer.get_remote_sender_id()
	_covers_off[peer] = true
	wakes(peer)


## Their cover is off: the team stands, and now the others hear of them (WhoPlays).
func wakes(peer: int) -> void:
	if crew.has(peer):
		crew[peer]["asleep"] = false
		_sync_crew.rpc(crew)


func peers_ready() -> bool:
	return covered_peers().is_empty()


## Players still under their loading cover (connected, no _peer_cover_off
## yet, joined less than COVER_MAX s ago).
var _test_covered := []   # crew test only: peers treated as covered


func covered_peers() -> Array:
	if not _test_covered.is_empty():
		return _test_covered
	var out := []
	for p in multiplayer.get_peers():
		if not _covers_off.has(p) and _time - float(_joined_at.get(p, _time)) < COVER_MAX:
			out.append(p)
	return out


func covered_names() -> String:
	var names := []
	for p in covered_peers():
		names.append(str(Net.players.get(p, "player %d" % p)))
	return ", ".join(names)


## Host: a ship whose crew includes a player still under the cover cannot be
## hit (vision: nobody is ever shot under a cover; the match may start
## without a slow client only after the cap).
func _step_covers() -> void:
	var covered := {}
	for p in covered_peers():
		covered[p] = true
	# Humans aboard each ship (seated or walking inside); a lone joiner who is
	# not aboard anything yet counts on their home ship.
	var aboard := {}
	for p in crew:
		var c: Dictionary = crew[p]
		c["covered"] = covered.has(p)
		var sid := int(c.get("ship", 0))
		if sid == 0:
			sid = int(c.get("walk", 0))
		if sid == 0 and covered.has(p):
			sid = int(c.get("home", 0))
		if sid != 0:
			if not aboard.has(sid):
				aboard[sid] = []
			aboard[sid].append(p)
	for id in ships:
		var s = ships[id]
		var on: bool = aboard.has(id) and not covered.is_empty()
		if on:
			for p in aboard[id]:
				if not covered.has(p):
					on = false
					break
		if on:
			# Protected only while EVERY human aboard is covered (vision): it
			# cannot be hit, fly or fire, so protection is never an advantage.
			s.set_meta("covered", true)
			s.loading_in = true
			for seat in s.seats():
				s.inputs[seat] = {}
		elif s.has_meta("covered"):
			s.remove_meta("covered")
			s.loading_in = false
	# A covered player aboard a fighting ship cannot act from a seat.
	for p in covered:
		var c: Dictionary = crew.get(p, {})
		var sid := int(c.get("ship", 0))
		if sid != 0 and ships.has(sid) and str(c.get("seat", "")) != "":
			ships[sid].inputs[c.seat] = {}


## A client with no cover (headless, --no-loading) says so at once.
func _report_no_cover() -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		for a in OS.get_cmdline_user_args():   # the guard's friends click first (tools/team_pick_lan.sh)
			if a.begins_with("--pick-teams="):
				await _pick_like(a.trim_prefix("--pick-teams=").split(","))
		_peer_cover_off.rpc_id(1)


func _pick_like(teams: PackedStringArray) -> void:
	while not crew.has(multiplayer.get_unique_id()):
		await get_tree().create_timer(0.1).timeout
	for t in teams:
		choose_team.rpc_id(1, int(t))
		await get_tree().create_timer(0.7).timeout
