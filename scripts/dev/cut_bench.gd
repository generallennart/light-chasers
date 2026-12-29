extends Node
## Dev: what a gunner who cuts ore adds (GunCut). A bot flies a miner through the
## rocks nearest to its home, from 200 m off, with bots alone, and with a person at the gun who keeps the button down whenever a rock is in
## reach: "gunner" hunts the bright pieces it can see, "lazy" aims at the middle.
## "hand": a person at the control room with the lasers worked by hand (HandCut), half a second to find
## each new piece; it also counts how often the own hull hides every bright piece, or the piece looked at.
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
var _cutting := 0      # ticks with ore in the lasers' reach
var _hidden := 0       # ... of them with no piece the eye can see past the own hull
var _gun_shut := 0     # ... and with the gun's own way to the piece looked at shut
var _held := 0
var _look: Array = []
var _find := 0.0
var _wait := 0.0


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
		elif a == "--cut-less":   # trial: the second person has one laser less
			for k in range(plan.cells.size() - 1, -1, -1):
				if plan.cells[k][0] == "mining" and int(plan.cells[k][2]) == -1:
					plan.cells[k][0] = "hull"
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
		arena.crew[WHO] = {"team": 0, "ship": ship.ship_id, "seat": "control" if who == "hand" else "none" if who == "alone" else "gun1", "walk": 0, "hp": Defs.CREW_HP, "dead": 0.0, "carry": 0}
	_t0 = econ.time
	_told = _t0
	print("CUT SHIP %s: %d lasers, %d of them worked by hand, hold %d" % [design, ship.types.count("mining"), HandCut.lasers(ship).size(), int(econ.capacity(ship) * 10)])
	set_physics_process(true)


func _physics_process(_dt: float) -> void:
	if not is_instance_valid(ship) or not ship.alive:
		print("CUT BENCH the ship is lost at %.1f min" % ((econ.time - _t0) / 60.0))
		get_tree().quit(1)
		return
	if who == "hand":
		_hand(_dt)
	elif not who in ["nobody", "alone"]:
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
	var now := "at the dock" if econ.docked_base(ship) != null and st1 == "home" else "way home" if st1 == "home" else "cutting" if not HandCut.rock(arena, ship).is_empty() else "way out"
	if now != _phase:
		print("CUT TRIP %.0f s: %s after %.0f s of %s (mined %d, %.0f of %.0f squares)" % [econ.time - _t0, now, econ.time - _since, _phase, int(econ.stats[0].get("mined", 0)), econ.used(ship.ship_id), econ.capacity(ship)])
		_phase = now
		_since = econ.time
	var home: Node = econ.team_bases(0)[0]
	if econ.store().squares_used(home) > econ.store().squares_total(home) / 2:
		econ.clear_materials(home)   # the team spends: a full store lets nobody unload
	if econ.time - _told >= 60.0:
		if who == "hand":
			print("CUT HAND %d ticks beside ore: button down %d %%, every piece hidden by the own hull %d %%, the gun's way shut %d %%" % [_cutting, 100 * _held / maxi(_cutting, 1), 100 * _hidden / maxi(_cutting, 1), 100 * _gun_shut / maxi(_cutting, 1)])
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


## The eye over the control room's gun, as the player controller puts it.
func _eye(dir: Vector3) -> Vector3:
	var guns := ControlLinks.guns_at(ship, "control")
	var at: int = guns[0] if not guns.is_empty() else HandCut.lasers(ship)[0]
	var u: float = ship.CELL / 3.0
	return ship.global_transform * ship.cell_pos(at) - dir * 6.0 * u + ship.global_basis.y * 1.6 * u


## Whether a live part of the own ship stands between the eye and a point.
func _covered(from: Vector3, to: Vector3) -> bool:
	var a: Vector3 = ship.global_transform.affine_inverse() * from
	var b: Vector3 = ship.global_transform.affine_inverse() * to
	var way := b - a
	var guns := ControlLinks.guns_at(ship, "control")
	for k in range(int(6.5 * ship.CELL / 3.0 / 0.5), int(minf(way.length(), ship.radius * 2.0) / 0.5)):   # from the gun on: behind it the eye is inside the roof, which is not drawn
		var i: int = ship.cell_owner.get(Vector3i(((a + way.normalized() * (k * 0.5)) / ship.CELL).round()), -1)
		if i >= 0 and ship.hp[i] > 0.0 and not ship.ghost[i] and not i in guns:
			return true
	return false


func _hand(dt: float) -> void:
	var input := {"aim": -ship.global_basis.z, "volley": 0}
	ship.inputs["control"] = input
	var rock := HandCut.rock(arena, ship)
	if rock.is_empty():
		_look = []
		return
	_cutting += 1
	_find -= dt
	_wait -= dt
	if _wait <= 0.0 and (_look.is_empty() or not econ.asteroids.open(_look[0], _look[1]) or not HandCut.reach(ship, HandCut.lasers(ship), econ.asteroids.world_of(_look[0], _look[1]))):
		_wait = 0.2
		if not _look.is_empty():
			_find = 0.5
		_look = _next(rock[0])
	if _look.is_empty():
		_hidden += 1
		return
	if not econ.asteroids.open(_look[0], _look[1]):
		return
	var at: Vector3 = econ.asteroids.world_of(_look[0], _look[1])
	var dir: Vector3 = (at - ship.global_position).normalized()
	var guns := ControlLinks.guns_at(ship, "control")
	if not guns.is_empty() and Gunnery.can_bear(ship, guns[0], (at - ship.global_transform * ship.cell_pos(guns[0])).normalized()) != "":
		_gun_shut += 1
	if _find > 0.0:
		return
	_held += 1
	input["aim"] = dir
	input["cut"] = _look


## The bright piece nearest to the eye that it can see, else the grey one that
## lies before the nearest bright one; [] = the own hull hides them all.
func _next(k: int) -> Array:
	var m: Dictionary = econ.asteroids.model(k)
	var best := []
	var least := INF
	for bright in [true, false]:
		for j in m.pts.size():
			if m.alive[j] == 0 or (m.ore[j] == 1) != bright and bright or not econ.asteroids.open(k, j):
				continue
			var at: Vector3 = econ.asteroids.world_of(k, j)
			var eye := _eye((at - ship.global_position).normalized())
			var d := eye.distance_to(at)
			if d < least and HandCut.reach(ship, HandCut.lasers(ship), at) and econ.asteroids.struck(k, eye, (at - eye).normalized(), true) == j and not _covered(eye, at):
				least = d
				best = [k, j]
		if not best.is_empty():
			break
	return best
