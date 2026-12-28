extends Node
## Dev: what a gunner who cuts ore adds (GunCut). A bot flies a miner through the
## rocks nearest to its home, from 200 m off, with bots alone, and with a person at the gun who keeps the button down whenever a rock is in
## reach: "gunner" hunts the bright pieces it can see, "lazy" aims at the middle.
##   --headless --fixed-fps 30 -- --offline --galaxy --spectate --pirates=0 --bots=1 --no-bot-teams --seed=N --cut-bench=MINUTES [--cut-ship=Prospector] [--cut-who=gunner]

const WHO := 900

var arena: Node
var econ: Node
var ship: Node
var minutes := 4.0
var who := "nobody"
var _t0 := 0.0
var _shots := 0
var _told := 0.0
var _near := 0
var _phase := "start"
var _since := 0.0
var _mined_was := 0
var _bears := 0


func _ready() -> void:
	var design := "Prospector"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cut-bench="):
			minutes = float(a.get_slice("=", 1))
		elif a.begins_with("--cut-gather="):   # trial: 90 = every mining laser counts for two
			Net.settings["econ_gather"] = float(a.get_slice("=", 1))
		elif a.begins_with("--cut-share="):   # trial: what a gunner's seat cuts, in mining lasers
			GunCut.SHARE = float(a.get_slice("=", 1))
		elif a.begins_with("--cut-ship="):
			design = a.get_slice("=", 1)
		elif a.begins_with("--cut-who="):
			who = a.get_slice("=", 1)
	set_physics_process(false)
	await get_tree().create_timer(2.0).timeout
	econ = arena.economy
	var base: Node = econ.team_bases(0)[0]
	for a in OS.get_cmdline_user_args():
		if a == "--rare-count":
			_rare_count(int(base.system))
			return
		if a.begins_with("--dock-mend="):
			await _dock_mend(base, a.get_slice("=", 1))
			return
	var near := Vector3.ZERO
	var least := INF
	for i in econ.rock_info.size():
		if econ.asteroids.minable(i) and econ.same_sys(econ.rock_sys(i), int(base.system)):
			var d: float = arena.rocks[i][0].distance_to(base.global_position)
			if d < least:
				least = d
				near = arena.rocks[i][0]
	var plan: Dictionary = DesignLib.get_design(design).duplicate(true)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cut-hold="):   # trial: so many cargo cells more, under the belly
			for k in int(a.get_slice("=", 1)):
				plan.cells.append(["cargo", k % 4 - 2, -1, k / 4 - 1, "zt", ""])
		elif a.begins_with("--cut-drop="):   # trial: only so many mining lasers for the pilot
			var gone := 0
			for k in range(plan.cells.size() - 1, -1, -1):
				if plan.cells[k][0] == "mining" and gone < int(a.get_slice("=", 1)):
					plan.cells[k][0] = "hull"
					gone += 1
	ship = arena.ships[arena.spawn_ship_at(0, design, plan, near + Vector3(0, 0, 200), 0.0, int(base.system))]
	# Nobody flies for free any more: here a bot plays the pilot.
	ship.set_meta("dev_people", ["helm"])
	# Somebody of the team who is not aboard.
	arena.crew[WHO + 1] = {"team": 0, "ship": 0, "seat": "", "walk": base.ship_id, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	if who != "nobody":
		arena.crew[WHO] = {"team": 0, "ship": ship.ship_id, "seat": "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	_t0 = econ.time
	_told = _t0
	set_physics_process(true)


func _physics_process(_dt: float) -> void:
	if not is_instance_valid(ship) or not ship.alive:
		print("CUT BENCH the ship is lost at %.1f min" % ((econ.time - _t0) / 60.0))
		get_tree().quit(1)
		return
	if who != "nobody":
		var k := GunCut.rock_near(arena, ship)
		var aim: Vector3 = (arena.rocks[k][0] - ship.global_position).normalized() if k >= 0 else -ship.global_basis.z
		if who == "gunner" and k >= 0 and ship.seat_full_charge("gun1") < 1.0:
			aim = ship.aim_gun1   # looks again when it can shoot
		elif who == "gunner" and k >= 0:
			var m: Dictionary = econ.asteroids.model(k)
			var from: Vector3 = ship.global_transform * ship.cell_pos(GunCut.guns(ship, "gun1")[0])
			var far := INF
			for j in m.pts.size():
				var at: Vector3 = econ.asteroids.world_of(k, j)
				if m.alive[j] == 1 and m.ore[j] == 1 and from.distance_to(at) < far and econ.asteroids.struck(k, from, (at - from).normalized()) == j:
					far = from.distance_to(at)
					aim = (at - from).normalized()
		if k >= 0 and arena.rocks[k][0].distance_to(ship.global_position) < arena.rocks[k][1] + FarmBot.HOVER + 15.0:
			_near += 1
			var to: Vector3 = arena.rocks[k][0] - ship.global_transform * ship.cell_pos(GunCut.guns(ship, "gun1")[0])
			_bears += 1 if Gunnery.can_bear(ship, GunCut.guns(ship, "gun1")[0], to.normalized()) == "" else 0
		ship.aim_gun1 = aim
		if k >= 0 and ship.seat_full_charge("gun1") >= 1.0:
			_shots += 1
		ship.inputs["gun1"] = {"aim": aim, "volley": _shots}
	var st1: String = ship.get_meta("farm_state", "-")
	var docked: bool = econ.docked_base(ship) != null
	var now := "home, unloading" if docked and st1 == "home" else "on the way home" if st1 == "home" \
		else "cutting" if int(econ.stats[0].get("mined", 0)) > _mined_was else "looking for a rock"
	if st1 != "home" and _phase == "cutting":
		now = "cutting"
	if now != _phase:
		print("CUT TRIP %.0f s: %s after %.0f s of %s (mined %d, aboard %d, %.0f of %.0f squares)" % [econ.time - _t0, now, econ.time - _since, _phase, int(econ.stats[0].get("mined", 0)), int(econ.stats[0].get("collected", 0)), econ.used(ship.ship_id), econ.capacity(ship)])
		_phase = now
		_since = econ.time
		_mined_was = int(econ.stats[0].get("mined", 0))
	if econ.time - _told >= 60.0:
		_told = econ.time
		print("CUT gun reaches the middle of the rock %d of %d looks" % [_bears, _near])
		print("CUT min %d: mined %d, aboard %d, state %s, %d m off, %.0f m/s" % [roundi((econ.time - _t0) / 60.0), int(econ.stats[0].get("mined", 0)), int(econ.stats[0].get("collected", 0)), ship.get_meta("farm_state", "-"),
			(arena.rocks[maxi(ship.get_meta("farm_rock", 0), 0)][0] as Vector3).distance_to(ship.global_position), ship.velocity.length()])
	if econ.time - _t0 >= minutes * 60.0:
		var st: Dictionary = econ.stats[0]
		print("CUT BENCH %s %s: mined %d, taken aboard %d, refined at home %s, in %.0f min; rocks hit %d, fight clock %s" % [ship.design.name, who,
			int(st.get("mined", 0)), int(st.get("collected", 0)), econ.team_refined(0), minutes, arena.sim_rock_hits, ship.battle_left > 0.0])
		get_tree().quit()


## --cut-bench=1 --dock-mend=Vanguard: half of every part's hit points gone, docked
## with nobody aboard, first in peace, then as in a fight (its fight clock runs).
func _dock_mend(base: Node, design: String) -> void:
	for fight in [false, true]:
		var s: Node = arena.ships[arena.spawn_ship_at(0, design, DesignLib.get_design(design), base.global_position + Vector3(0, base.radius + 60.0, 0), 0.0, int(base.system))]
		await get_tree().create_timer(1.0).timeout
		for i in s.types.size():
			if s.hp[i] > 0.0:
				s.set_module_hp.rpc(i, s.max_hp[i] * 0.5)
		var t0: float = econ.time
		var full := 0.0
		for i in s.types.size():
			full += s.max_hp[i]
		var said := -1
		while true:
			if fight:
				s.battle_left = 5.0
				base.battle_left = 5.0
			var now := 0.0
			for i in s.types.size():
				now += s.hp[i]
			var t := int(econ.time - t0)
			if t % 5 == 0 and t != said or now >= full - 1.0:
				said = t
				print("DOCK MEND %s %s: %d s, %d of %d hit points" % [design, "in a fight" if fight else "in peace", t, int(now), int(full)])
			if now >= full - 1.0 or t > 120:
				break
			await get_tree().physics_frame
		s.queue_free()
		arena.ships.erase(s.ship_id)
	get_tree().quit()


## --cut-bench=1 --rare-count: rocks with rare matter among those a laser cuts,
## in team 0's home system and in the whole galaxy.
func _rare_count(home: int) -> void:
	var n := {"home": 0, "home rare": 0, "all": 0, "all rare": 0}
	for i in econ.rock_info.size():
		if not econ.asteroids.minable(i):
			continue
		var rare := " rare" if Items.is_rare(econ.rock_info[i].material) else ""
		for where in (["home", "all"] if econ.rock_sys(i) == home else ["all"]):
			n[where + rare] += 1
	print("RARE ROCKS seed %s: %s" % [arena.galaxy.data.get("seed", "?"), n])
	get_tree().quit()
