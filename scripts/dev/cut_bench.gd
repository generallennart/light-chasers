extends Node
## Dev: what a gunner who cuts ore adds (GunCut). A bot flies a miner out of
## its home system's own yard, into the rocks it finds there, and home again,
## with bots alone, and with a person at the gun who aims at the nearest rock and
## keeps the button down whenever one is in reach.
##   --headless --fixed-fps 30 -- --offline --galaxy --spectate --pirates=0 --no-bot-teams --seed=N --cut-bench=MINUTES [--cut-ship=Prospector] [--cut-who=gunner]

const WHO := 900

var arena: Node
var econ: Node
var ship: Node
var minutes := 12.0
var who := "nobody"
var _t0 := 0.0
var _shots := 0


func _ready() -> void:
	var design := "Prospector"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cut-bench="):
			minutes = float(a.get_slice("=", 1))
		elif a.begins_with("--cut-ship="):
			design = a.get_slice("=", 1)
		elif a.begins_with("--cut-who="):
			who = a.get_slice("=", 1)
	set_physics_process(false)
	await get_tree().create_timer(2.0).timeout
	econ = arena.economy
	var base: Node = econ.team_bases(0)[0]
	ship = arena.ships[arena.spawn_ship_at(0, design, DesignLib.get_design(design), base.global_position + Vector3(0, 0, base.radius + 60.0), 0.0, int(base.system))]
	if who == "gunner":
		arena.crew[WHO] = {"team": 0, "ship": ship.ship_id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	_t0 = econ.time
	set_physics_process(true)


func _physics_process(_dt: float) -> void:
	if not is_instance_valid(ship) or not ship.alive:
		print("CUT BENCH the ship is lost at %.1f min" % ((econ.time - _t0) / 60.0))
		get_tree().quit(1)
		return
	if who == "gunner":
		var k := GunCut.rock_near(arena, ship)
		var aim: Vector3 = (arena.rocks[k][0] - ship.global_position).normalized() if k >= 0 else -ship.global_basis.z
		ship.aim_gun1 = aim
		ship.inputs["gun1"] = {"aim": aim, "fire": k >= 0, "pilot": WHO}
	if econ.time - _t0 >= minutes * 60.0:
		var st: Dictionary = econ.stats[0]
		print("CUT BENCH %s %s: mined %d, taken aboard %d, refined at home %s, in %.0f min; rocks hit %d, fight clock %s" % [ship.design.name, who,
			int(st.get("mined", 0)), int(st.get("collected", 0)), econ.team_refined(0), minutes, arena.sim_rock_hits, ship.battle_left > 0.0])
		get_tree().quit()
